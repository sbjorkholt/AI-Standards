##############################################################################
# 07: Models
#   Part 1: which countries have AI patents at all?
#   Part 2: for those that do, how similar are they to later standards?
#   Part 3: do governance and economic strength explain the similarity?
#   Part 4: validation, are members of the ISO/IEC committee for AI more similar?
# Needs ai_patents_country_actor.csv (step 03a), country_similarity.parquet
# (step 06), stanford_hai.csv (Stanford AI Index, the version of 24 September 2025)
# and sc42_members_2022.csv (members of ISO/IEC JTC 1/SC 42 in 2022)
#
# Saves in data/models/
#   any_patents_model.csv      part 1: effect of population, GDP and research
#   any_patents_data.csv       part 1: the data, one row per country, actor and year
#   model_summary.csv          part 2: one row per model, main numbers
#   model_country_effects.csv  part 2: the effect of each country in each model
#   explain_models.csv         part 3: the effects of strategy, investment and controls
#   validation_sc42.csv        part 4: members compared with other countries
# and data/world_bank.csv, downloaded the first time and then reused
##############################################################################

library(data.table)
library(arrow)
library(here)
library(lme4)
library(parallel)

# --- Settings ---------------------------------------------------------------
years        <- 2015:2022
n_cores      <- 4
thin_domains <- c("generative_models", "distributed_ai")

# Where the data is: the folder named in data_path.txt, or data/ in the project
data_dir <- if (file.exists(here("data_path.txt"))) {
  trimws(readLines(here("data_path.txt"), n = 1, warn = FALSE))
} else {
  here("data")
}
out_dir <- file.path(data_dir, "models")
dir.create(out_dir, showWarnings = FALSE)

# =============================================================================
# PART 1: Which countries have AI patents at all?
# =============================================================================

# --- Country data from the World Bank (open data, no key needed) ---
wb_path <- file.path(data_dir, "world_bank.csv")
if (!file.exists(wb_path)) {
  wb_get <- function(what) {
    url <- paste0("https://api.worldbank.org/v2/country", what,
                  if (grepl("?", what, fixed = TRUE)) "&" else "?",
                  "format=json&per_page=20000")
    x <- jsonlite::fromJSON(url, flatten = TRUE)
    if (x[[1]]$pages != 1) stop("The World Bank sent only part of the data")
    as.data.table(x[[2]])
  }
  # All countries and territories in the World Bank's list, without groups such as
  # "Euro area"
  wb <- wb_get("")[region.value != "Aggregates", .(country = iso2Code, name)]
  wb <- wb[, .(year = 2010:2022), by = .(country, name)]
  indicators <- c(population = "SP.POP.TOTL",
                  gdp_per_capita = "NY.GDP.PCAP.PP.KD",      # PPP, fixed prices
                  research_spending = "GB.XPD.RSDV.GD.ZS")   # % of GDP
  for (i in names(indicators)) {
    x <- wb_get(paste0("/all/indicator/", indicators[[i]], "?date=2010:2022"))
    x <- x[, .(country = country.id, year = as.integer(date), value)]
    wb[x, (i) := i.value, on = c("country", "year")]
  }
  fwrite(wb, wb_path)
}
wb <- fread(wb_path, na.strings = "")      # "NA" is Namibia

# --- One row per country, actor and year ---
owners <- fread(file.path(data_dir, "ai_patents_country_actor.csv"), na.strings = "")
owners <- owners[family_filing_year %in% years]
has_patents <- unique(owners[share > 0, .(country, actor, year = family_filing_year)])
not_in_list <- owners[!country %in% wb$country, .(families = sum(share)), by = country]
cat("With patents, but not in the World Bank's list:",
    not_in_list[order(-families), paste0(country, " (", round(families), ")")], "\n")

world <- CJ(country = unique(wb$country), actor = c("firms", "public_research"),
            year = years)
world[, any_patents := 0L]
world[has_patents, any_patents := 1L, on = c("country", "actor", "year")]

# Population and GDP from the year before. Research spending is missing in many
# years, so it is the mean of 2010-2022. log2: the effect of a doubling
world[, year_before := year - 1L]
world[wb, `:=`(log_population = log2(i.population), log_gdp = log2(i.gdp_per_capita)),
      on = c("country", year_before = "year")]
research <- wb[, .(research = mean(research_spending, na.rm = TRUE)), by = country]
research[is.nan(research), research := NA]
world[research, research_spending := i.research, on = "country"]
world[, year_before := NULL]
fwrite(world, file.path(out_dir, "any_patents_data.csv"))

# --- Logit with a country effect, for firms and public research separately ---
# With research spending there are fewer countries. "same countries" is the simple
# model for those countries, to see what research spending itself changes
simple <- c("log_population", "log_gdp")
run_logit <- function(which_actor, version) {
  terms <- if (version == "with research spending") c(simple, "research_spending") else simple
  d <- world[actor == which_actor & !is.na(log_population) & !is.na(log_gdp)]
  if (version != "main") d <- d[!is.na(research_spending)]
  # Centred, so the model is easier to estimate. The effects stay the same
  d[, (terms) := lapply(.SD, function(x) x - mean(x)), .SDcols = terms]
  m <- glmer(reformulate(c(terms, "factor(year)", "(1 | country)"), "any_patents"),
             data = d, family = binomial, nAGQ = 15,
             control = glmerControl(optimizer = "bobyqa",
                                    optCtrl = list(maxfun = 1e5)))
  b <- coef(summary(m))[terms, , drop = FALSE]
  data.table(actor = which_actor, version, term = terms, effect = b[, 1], se = b[, 2],
             p = b[, 4], odds_ratio = exp(b[, 1]),
             n_rows = nrow(d), n_countries = uniqueN(d$country),
             share_with_patents = mean(d$any_patents),
             sd_country = sqrt(VarCorr(m)$country[1]),
             problems = paste(m@optinfo$conv$lme4$messages, collapse = "; "))
}
logits <- CJ(version = c("main", "with research spending", "same countries"),
             actor = c("firms", "public_research"), sorted = FALSE)
logits <- rbindlist(Map(run_logit, logits$actor, logits$version))
fwrite(logits, file.path(out_dir, "any_patents_model.csv"))

cat("\nPart 1: effect on having AI patents (logit, per doubling or percentage point)\n")
print(logits[, .(actor, version, term, effect = round(effect, 2), se = round(se, 2),
                 p = signif(p, 2), n_countries,
                 with_patents = round(share_with_patents, 2), problems)])

# =============================================================================
# PART 2: How similar are the patents to later standards? The models to run
# =============================================================================

# The main model, and versions of it with one thing changed. Each lag has its own
# model, because the lags have the same patents and mostly the same standards
main <- list(sample = "main", standards = "all technical", window = "lag1",
             outcome = "sim_top5_separate_office", domains = TRUE, fields = TRUE,
             leave_out = NULL)
change <- function(...) modifyList(main, list(...))
specs <- list(
  "main"                          = main,
  "without domains"               = change(domains = FALSE),
  "without application fields"    = change(fields = FALSE),
  "lag 2"                         = change(window = "lag2"),
  "lag 3"                         = change(window = "lag3"),
  "lag 4"                         = change(window = "lag4"),
  "years 1-2"                     = change(window = "years1-2"),
  "years 3-4"                     = change(window = "years3-4"),
  "top 1"                         = change(outcome = "sim_top1_separate_office"),
  "top 10"                        = change(outcome = "sim_top10_separate_office"),
  "not adjusted for office"       = change(outcome = "sim_top5_separate"),
  "raw similarity"                = change(outcome = "sim_top5_office"),
  "without IEEE and ETSI"         = change(standards = "without IEEE and ETSI"),
  "without block 3 only"          = change(sample = "without block 3 only"),
  "international families"        = change(sample = "international families"),
  "without thin domains"          = change(leave_out = thin_domains))

# =============================================================================
# PART 2b: One model
# =============================================================================

panel <- as.data.table(read_parquet(
  file.path(data_dir, "country_level", "country_similarity.parquet")))
panel <- panel[actor != "both" & in_country_list == TRUE]
field_cols <- grep("^field_", names(panel), value = TRUE)

# The rows for one model
model_data <- function(spec) {
  d <- panel[sample == spec$sample & standards == spec$standards &
               window == spec$window & (domain != "all") == spec$domains &
               !domain %in% spec$leave_out]
  d[, y := 100 * get(spec$outcome)]       # times 100, to get readable numbers
  d <- d[!is.na(y)]
  d[, `:=`(year_domain = interaction(year, domain, drop = TRUE), cell = .I,
           country_year = paste(country, year), country_actor = paste(country, actor),
           country_domain = paste(country, domain))]
  d
}

# Same comparison for all: firms or public research, year and domain, and the
# share of patents in each field. What is left can differ between countries, and
# between years, actors and domains within a country.
# "cell" is the real difference between single cells. The weights then make the
# rest patent noise, which is smaller in cells with many patents
model_terms <- function(spec) {
  c("actor", "year_domain", if (spec$fields) field_cols,
    "(1 | country)", "(1 | country_year)", "(1 | country_actor)",
    if (spec$domains) "(1 | country_domain)", "(1 | cell)")
}

fit_model <- function(d, terms) {
  lmer(reformulate(terms, "y"), data = d, weights = n_effective,
       control = lmerControl(optimizer = "bobyqa", check.nobs.vs.nlev = "ignore",
                             check.nobs.vs.nRE = "ignore",
                             check.nobs.vs.rankZ = "ignore"))
}

model_problems <- function(m) {
  paste(c(m@optinfo$conv$lme4$messages, if (isSingular(m)) "a variance is 0"),
        collapse = "; ")
}

run_model <- function(name) {
  spec <- specs[[name]]
  d <- model_data(spec)
  terms <- model_terms(spec)
  m <- fit_model(d, terms)
  # Do countries differ at all? The same model without the country effect
  m0 <- fit_model(d, setdiff(terms, "(1 | country)"))
  chisq <- max(0, 2 * as.numeric(logLik(m) - logLik(m0)))

  b <- coef(summary(m))["actorpublic_research", ]
  sds <- as.data.table(VarCorr(m))[, setNames(sdcor, grp)]
  effects <- ranef(m, condVar = TRUE)$country
  list(
    summary = data.table(
      model = name, n_cells = nrow(d), n_countries = uniqueN(d$country),
      n_families = round(sum(d$n_families)),
      public_minus_firms = b[["Estimate"]], public_minus_firms_se = b[["Std. Error"]],
      sd_country = sds[["country"]], sd_country_year = sds[["country_year"]],
      sd_country_actor = sds[["country_actor"]],
      sd_country_domain = if (spec$domains) sds[["country_domain"]] else NA_real_,
      sd_cell = sds[["cell"]], sd_patent = sds[["Residual"]],
      chisq_country = chisq, p_country = pchisq(chisq, 1, lower.tail = FALSE),
      problems = model_problems(m)),
    effects = data.table(model = name, country = rownames(effects),
                         effect = effects[, 1],
                         se = sqrt(c(attr(effects, "postVar")))))
}

# =============================================================================
# PART 2c: Run all and save
# =============================================================================

cluster <- makeCluster(min(n_cores, detectCores()))
clusterExport(cluster, c("panel", "specs", "field_cols", "model_data", "model_terms",
                         "fit_model", "model_problems"))
invisible(clusterEvalQ(cluster, {
  library(data.table); library(lme4)
  setDTthreads(1)
}))
results <- tryCatch(parLapplyLB(cluster, names(specs), run_model),
                    finally = stopCluster(cluster))

summary_table <- rbindlist(lapply(results, `[[`, "summary"))
effects <- rbindlist(lapply(results, `[[`, "effects"))
effects[, `:=`(low = effect - 1.96 * se, high = effect + 1.96 * se)]
setorder(effects, country)
effects[, rank := frank(-effect), by = model]

# Is the order of countries the same as in the main model?
main_effects <- effects[model == "main", .(country, main_effect = effect)]
same_order <- effects[main_effects, on = "country"][!is.na(effect),
  .(rank_correlation_main = cor(effect, main_effect, method = "spearman")), by = model]
summary_table <- merge(summary_table, same_order, by = "model", sort = FALSE)

effects <- effects[order(match(model, names(specs)), rank)]
fwrite(summary_table, file.path(out_dir, "model_summary.csv"))
fwrite(effects, file.path(out_dir, "model_country_effects.csv"))

cat("\nPart 2: all models (similarity times 100):\n")
print(summary_table[, .(model, n_cells,
                        public_minus_firms = round(public_minus_firms, 2),
                        se = round(public_minus_firms_se, 2),
                        sd_country = round(sd_country, 2), p_country = signif(p_country, 2),
                        same_order = round(rank_correlation_main, 2), problems)])
cat("\nMain model, effect of each country:\n")
print(effects[model == "main", .(country, effect = round(effect, 2),
                                 low = round(low, 2), high = round(high, 2))], nrows = 60)

# =============================================================================
# PART 3: Do governance and economic strength explain the similarity?
# One variable for each, for now. All values are from the year before the patents
#   governance:        does the country have a national AI strategy? (0/1)
#   economic strength: private investment in AI (log2: the effect of a doubling)
#   controls:          population and GDP per capita (log2)
# =============================================================================

hai <- fread(file.path(data_dir, "stanford_hai.csv"), na.strings = "",
             select = c("Country", "PublishYear", "national_ai_strategy_is_released",
                        "private_investment"),
             colClasses = c(national_ai_strategy_is_released = "character",
                            private_investment = "character"))
setnames(hai, c("country", "year", "strategy", "investment"))
to_number <- function(x) as.numeric(fifelse(x == "NA", NA_character_, x))
hai[, `:=`(strategy = to_number(strategy), investment = to_number(investment))]

explain <- CJ(country = unique(panel$country), year = years)
explain[, year_before := year - 1L]
explain[hai, `:=`(strategy = i.strategy, investment = log2(i.investment)),
        on = c("country", year_before = "year")]
explain[is.infinite(investment), investment := NA]
# The data starts in 2017. The first national strategy (Canada's) is from 2017, so
# the years before are 0 for the countries that are in the data
explain[year_before < 2017 & country %in% hai[!is.na(strategy), country], strategy := 0]
explain[wb, `:=`(log_population = log2(i.population), log_gdp = log2(i.gdp_per_capita)),
        on = c("country", year_before = "year")]
panel[explain, `:=`(strategy = i.strategy, investment = i.investment,
                    log_population = i.log_population, log_gdp = i.log_gdp),
      on = c("country", "year")]

# "multilevel" compares countries and years (main). "fixed effects" only uses changes
# within each country. Both keep the country-year effect, since the variables have one
# value per country and year however many patents there are
both     <- c("strategy", "investment")
controls <- c("log_population", "log_gdp")
one <- function(vars, method = "multilevel", spec = "main", with_controls = TRUE,
                same_rows = FALSE) {
  list(vars = vars, method = method, spec = spec, with_controls = with_controls,
       same_rows = same_rows)
}
explain_specs <- c(
  list("both" = one(both), "both, fixed effects" = one(both, "fixed effects"),
       "strategy, all years" = one("strategy"),
       "strategy, all years, fixed effects" = one("strategy", "fixed effects"),
       "strategy, same rows as both" = one("strategy", same_rows = TRUE),
       "investment, same rows as both" = one("investment", same_rows = TRUE),
       "both, no controls" = one(both, with_controls = FALSE)),
  # The robustness versions from part 2
  setNames(lapply(setdiff(names(specs), "main"), function(x) one(both, spec = x)),
           paste0("both, ", setdiff(names(specs), "main"))))

run_explain <- function(name) {
  e <- explain_specs[[name]]
  spec <- specs[[e$spec]]
  d <- model_data(spec)
  needed <- c(if (e$same_rows) both else e$vars, controls)
  d <- d[complete.cases(d[, ..needed])]
  d[, year_domain := droplevels(year_domain)]
  x <- c(e$vars, if (e$with_controls) controls)
  d[, (controls) := lapply(.SD, function(v) v - mean(v)), .SDcols = controls]
  terms <- c(x, model_terms(spec))
  if (e$method == "fixed effects") {
    terms <- c(setdiff(terms, "(1 | country)"), "country")
  }
  m <- fit_model(d, terms)
  b <- coef(summary(m))[x, , drop = FALSE]
  data.table(model = name, method = e$method, term = x, effect = b[, 1], se = b[, 2],
             low = b[, 1] - 1.96 * b[, 2], high = b[, 1] + 1.96 * b[, 2],
             p = 2 * pnorm(-abs(b[, 1] / b[, 2])),
             n_cells = nrow(d), n_countries = uniqueN(d$country),
             n_country_years = uniqueN(d$country_year),
             first_year = min(d$year), last_year = max(d$year),
             problems = model_problems(m))
}

cluster <- makeCluster(min(n_cores, detectCores()))
clusterExport(cluster, c("panel", "specs", "field_cols", "model_data", "model_terms",
                         "fit_model", "model_problems", "explain_specs", "both", "controls"))
invisible(clusterEvalQ(cluster, {
  library(data.table); library(lme4)
  setDTthreads(1)
}))
explained <- rbindlist(tryCatch(parLapplyLB(cluster, names(explain_specs), run_explain),
                                finally = stopCluster(cluster)))
fwrite(explained, file.path(out_dir, "explain_models.csv"))

cat("\nPart 3: effects on similarity times 100 (strategy: 0 to 1, others: a doubling)\n")
print(explained[!term %in% controls | model %in% c("both", "both, fixed effects"),
                .(model, term, effect = round(effect, 2), low = round(low, 2),
                  high = round(high, 2), p = signif(p, 2), n_countries, n_country_years,
                  first_year, problems)], nrows = 100)

# =============================================================================
# PART 4: Validation with the ISO/IEC committee for AI (JTC 1/SC 42)
# If the measure works, countries that take part in making AI standards should have
# patents closer to them. Compares full members and observers with countries that
# are neither. Uses the members in 2022, because the first years of the data show
# when a country was first recorded, not when it joined (Germany is missing until
# 2021). The committee was set up at the end of 2017, so patents from 2015-2017 show
# whether the members were already different before it
# =============================================================================

sc42 <- fread(file.path(data_dir, "sc42_members_2022.csv"), na.strings = "")
panel[, `:=`(full_member = as.integer(country %in% sc42[membership == "full", country]),
             observer = as.integer(country %in% sc42[membership == "observer", country]))]
panel[, full_member_later := full_member * (year >= 2018)]
panel[, observer_later := observer * (year >= 2018)]
members <- c("full_member", "observer")

validation_specs <- c(
  list("main" = list(vars = members, spec = "main", with_controls = TRUE),
       "no controls" = list(vars = members, spec = "main", with_controls = FALSE),
       "2015-2017 and the change after" =
         list(vars = c(members, "full_member_later", "observer_later"), spec = "main",
              with_controls = TRUE)),
  setNames(lapply(setdiff(names(specs), "main"),
                  function(x) list(vars = members, spec = x, with_controls = TRUE)),
           setdiff(names(specs), "main")))

run_validation <- function(name) {
  v <- validation_specs[[name]]
  d <- model_data(specs[[v$spec]])
  x <- c(v$vars, if (v$with_controls) controls)
  d <- d[complete.cases(d[, ..x])]
  d[, year_domain := droplevels(year_domain)]
  d[, (controls) := lapply(.SD, function(k) k - mean(k, na.rm = TRUE)), .SDcols = controls]
  m <- fit_model(d, c(x, model_terms(specs[[v$spec]])))
  b <- coef(summary(m))[v$vars, , drop = FALSE]
  data.table(model = name, term = v$vars, effect = b[, 1], se = b[, 2],
             low = b[, 1] - 1.96 * b[, 2], high = b[, 1] + 1.96 * b[, 2],
             p = 2 * pnorm(-abs(b[, 1] / b[, 2])), n_cells = nrow(d),
             n_full = uniqueN(d[full_member == 1, country]),
             n_observer = uniqueN(d[observer == 1, country]),
             n_neither = uniqueN(d[full_member + observer == 0, country]),
             problems = model_problems(m))
}

cluster <- makeCluster(min(n_cores, detectCores()))
clusterExport(cluster, c("panel", "specs", "field_cols", "model_data", "model_terms",
                         "fit_model", "model_problems", "validation_specs", "controls"))
invisible(clusterEvalQ(cluster, {
  library(data.table); library(lme4)
  setDTthreads(1)
}))
validation <- rbindlist(tryCatch(
  parLapplyLB(cluster, names(validation_specs), run_validation),
  finally = stopCluster(cluster)))
fwrite(validation, file.path(out_dir, "validation_sc42.csv"))

cat("\nPart 4: similarity times 100, compared with countries that are not in SC 42\n")
print(validation[, .(model, term, effect = round(effect, 2), low = round(low, 2),
                     high = round(high, 2), p = signif(p, 2), n_full, n_observer,
                     n_neither, problems)], nrows = 100)
