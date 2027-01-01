##############################################################################
# 07e: Do the results in 07b and 07c change with other choices?
# Runs the same models again with one thing changed at a time. Takes some minutes
#
# Needs country_similarity.parquet (step 06) and country_variables.csv (06a)
# Saves in models/
#   robustness_countries.csv           as 07b, the effect of each country
#   robustness_governance_economy.csv  as 07c, AI bills and investment
##############################################################################

library(dplyr)
library(readr)
library(arrow)
library(lme4)
library(here)

# Where the data is: the folder named in data_path.txt, or data/ in the project
data_dir <- if (file.exists(here("data_path.txt"))) {
  trimws(readLines(here("data_path.txt"), n = 1, warn = FALSE))
} else {
  here("data")
}
dir.create(file.path(data_dir, "models"), showWarnings = FALSE)

similarity <- read_parquet(file.path(data_dir, "country_level",
                                     "country_similarity.parquet"))

country_variables <- read_csv(file.path(data_dir, "country_variables.csv"), na = "",
                              show_col_types = FALSE)

# =========================================================================
# 1. The versions. Add a line to try something new
#    The last two have another governance variable than AI bills, so they only
#    change the models in 07c
# =========================================================================

versions <- tribble(
  ~version,                  ~sample,                  ~standards,              ~window,    ~measure,                    ~governance,
  "main",                    "main",                   "all technical",         "lag1",     "sim_top5_separate_office",  "ai_bills",
  "lag 2",                   "main",                   "all technical",         "lag2",     "sim_top5_separate_office",  "ai_bills",
  "lag 3",                   "main",                   "all technical",         "lag3",     "sim_top5_separate_office",  "ai_bills",
  "lag 4",                   "main",                   "all technical",         "lag4",     "sim_top5_separate_office",  "ai_bills",
  "years 1-2",               "main",                   "all technical",         "years1-2", "sim_top5_separate_office",  "ai_bills",
  "years 3-4",               "main",                   "all technical",         "years3-4", "sim_top5_separate_office",  "ai_bills",
  "top 1",                   "main",                   "all technical",         "lag1",     "sim_top1_separate_office",  "ai_bills",
  "top 10",                  "main",                   "all technical",         "lag1",     "sim_top10_separate_office", "ai_bills",
  "not adjusted for office", "main",                   "all technical",         "lag1",     "sim_top5_separate",         "ai_bills",
  "raw similarity",          "main",                   "all technical",         "lag1",     "sim_top5_office",           "ai_bills",
  "without IEEE and ETSI",   "main",                   "without IEEE and ETSI", "lag1",     "sim_top5_separate_office",  "ai_bills",
  "without block 3 only",    "without block 3 only",   "all technical",         "lag1",     "sim_top5_separate_office",  "ai_bills",
  "international families",  "international families", "all technical",         "lag1",     "sim_top5_separate_office",  "ai_bills",
  "without thin domains",    "main",                   "all technical",         "lag1",     "sim_top5_separate_office",  "ai_bills",
  "without fields",          "main",                   "all technical",         "lag1",     "sim_top5_separate_office",  "ai_bills",
  "without domains",         "main",                   "all technical",         "lag1",     "sim_top5_separate_office",  "ai_bills",
  "AI strategy",             "main",                   "all technical",         "lag1",     "sim_top5_separate_office",  "strategy",
  "AI mentions",             "main",                   "all technical",         "lag1",     "sim_top5_separate_office",  "log_mentions"
)

thin_domains <- c("generative_models", "distributed_ai")

# Each row has its own effect ("cell"), which lmer does not allow unless we say so
settings <- lmerControl(optimizer = "bobyqa",
                        check.nobs.vs.nlev = "ignore",
                        check.nobs.vs.nRE  = "ignore")

# =========================================================================
# 2. Run each version, for firms and public research
# =========================================================================

all_countries <- tibble()
all_effects   <- tibble()

for (i in 1:nrow(versions)) {
  for (which_actor in c("firms", "public_research")) {

    this <- versions[i, ]
    cat(this$version, "-", which_actor, "\n")

    # --- The data for this version ---
    patents <- similarity %>%
      filter(
        in_country_list,
        actor     == which_actor,
        sample    == this$sample,
        standards == this$standards,
        window    == this$window
      )

    if (this$version == "without domains") {
      patents <- patents %>% filter(domain == "all")
    } else {
      patents <- patents %>% filter(domain != "all")
    }
    if (this$version == "without thin domains") {
      patents <- patents %>% filter(!domain %in% thin_domains)
    }

    patents <- patents %>%
      left_join(country_variables, by = c("country", "year")) %>%
      mutate(
        similarity     = 100 * .data[[this$measure]],
        year_domain    = paste(year, domain),
        country_year   = paste(country, year),
        country_domain = paste(country, domain),
        cell           = row_number(),
        fields         = as.matrix(pick(starts_with("field_")))
      )

    # --- The model ---
    formula_countries <- similarity ~ year_domain + fields +
      (1 | country) + (1 | country_year) + (1 | country_domain) + (1 | cell)

    if (this$version == "without fields") {
      formula_countries <- similarity ~ year_domain +
        (1 | country) + (1 | country_year) + (1 | country_domain) + (1 | cell)
    }
    if (this$version == "without domains") {
      formula_countries <- similarity ~ year_domain + fields +
        (1 | country) + (1 | country_year) + (1 | cell)
    }

    # --- As 07b: the effect of each country ---
    if (this$governance == "ai_bills") {
      model <- lmer(formula_countries, data = patents, weights = n_effective,
                    control = settings)

      countries <- as_tibble(ranef(model)) %>%
        filter(grpvar == "country") %>%
        transmute(
          version = this$version,
          actor   = which_actor,
          country = as.character(grp),
          effect  = condval,
          low     = condval - 1.96 * condsd,
          high    = condval + 1.96 * condsd
        )
      all_countries <- bind_rows(all_countries, countries)
    }

    # --- As 07c: governance and investment ---
    patents$governance <- patents[[this$governance]]

    formula_effects <- update(
      formula_countries,
      . ~ . + governance + log_investment + log_population + log_gdp
    )
    model <- lmer(formula_effects, data = patents, weights = n_effective,
                  control = settings)

    effects <- coef(summary(model)) %>%
      as_tibble(rownames = "term") %>%
      filter(term %in% c("governance", "log_investment")) %>%
      transmute(
        version = this$version,
        actor   = which_actor,
        term,
        effect  = Estimate,
        low     = Estimate - 1.96 * `Std. Error`,
        high    = Estimate + 1.96 * `Std. Error`,
        p       = 2 * pnorm(-abs(Estimate / `Std. Error`))
      )
    all_effects <- bind_rows(all_effects, effects)
  }
}

# =========================================================================
# 3. Save and show
# =========================================================================

write_csv(all_countries, file.path(data_dir, "models", "robustness_countries.csv"))
write_csv(all_effects,
          file.path(data_dir, "models", "robustness_governance_economy.csv"))

# Do the countries come in the same order as in the main version? (1 = the same)
main_countries <- all_countries %>%
  filter(version == "main") %>%
  select(actor, country, main_effect = effect)

cat("\nCorrelation with the order of countries in the main version:\n")
all_countries %>%
  left_join(main_countries, by = c("actor", "country")) %>%
  group_by(actor, version) %>%
  summarise(same_order = round(cor(effect, main_effect, method = "spearman"), 2),
            .groups = "drop") %>%
  as.data.frame() %>%
  print()

cat("\nIn how many versions is the country clearly above or below the average?\n")
all_countries %>%
  group_by(actor, country) %>%
  summarise(above = sum(low > 0), below = sum(high < 0), .groups = "drop") %>%
  filter(above + below > 0) %>%
  arrange(actor, desc(above), below) %>%
  as.data.frame() %>%
  print()

cat("\nAI bills (governance) and investment:\n")
all_effects %>%
  mutate(across(c(effect, low, high), ~ round(.x, 2)), p = signif(p, 2)) %>%
  arrange(term, actor) %>%
  as.data.frame() %>%
  print()
