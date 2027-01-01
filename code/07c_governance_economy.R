##############################################################################
# 07c: Do governance and economic strength explain the similarity?
# Multilevel model (main) and fixed effects, for firms and public research
# separately
#   governance:        ai_bills, the number of AI bills passed that year
#   economic strength: log_investment, private investment in AI
#   controls:          log_population and log_gdp (per capita)
# All are from the year before the patents
#
# Needs country_similarity.parquet (step 06) and country_variables.csv (06a)
# Saves models/governance_economy.csv
##############################################################################

library(dplyr)
library(readr)
library(arrow)
library(lme4)
library(fixest)
library(modelsummary)
library(here)

# Where the data is: the folder named in data_path.txt, or data/ in the project
data_dir <- if (file.exists(here("data_path.txt"))) {
  trimws(readLines(here("data_path.txt"), n = 1, warn = FALSE))
} else {
  here("data")
}
dir.create(file.path(data_dir, "models"), showWarnings = FALSE)

# =========================================================================
# 1. The data
#    Bills and investment start in 2017, so the patents are from 2018-2022
# =========================================================================

similarity <- read_parquet(file.path(data_dir, "country_level",
                                     "country_similarity.parquet"))

country_variables <- read_csv(file.path(data_dir, "country_variables.csv"), na = "",
                              show_col_types = FALSE)

# One row is a country, actor, year and domain. To try something else, change the
# filter or the similarity measure here
#   window:     "lag1" to "lag4", "years1-2" or "years3-4" after the patent
#   similarity: times 100, to get readable numbers
#   fields:     the share of the patents in each application field
patents <- similarity %>%
  filter(
    in_country_list,
    actor != "both",
    domain != "all",
    sample == "main",
    standards == "all technical",
    window == "lag1"
  ) %>%
  left_join(country_variables, by = c("country", "year")) %>%
  filter(
    !is.na(ai_bills),
    !is.na(log_investment),
    !is.na(log_population),
    !is.na(log_gdp)
  ) %>%
  mutate(
    similarity     = 100 * sim_top5_separate_office,
    year_domain    = paste(year, domain),
    country_year   = paste(country, year),
    country_domain = paste(country, domain),
    cell           = row_number(),
    fields         = as.matrix(pick(starts_with("field_")))
  )

firms           <- patents %>% filter(actor == "firms")
public_research <- patents %>% filter(actor == "public_research")

cat("Firms:", n_distinct(firms$country), "countries\n")
cat("Public research:", n_distinct(public_research$country), "countries\n")

# =========================================================================
# 2. Multilevel models (main): compare countries and years
#    The parts with (1 | ...) are explained in 07b
# =========================================================================

# Each row has its own effect ("cell"), which lmer does not allow unless we say so
settings <- lmerControl(optimizer = "bobyqa",
                        check.nobs.vs.nlev = "ignore",
                        check.nobs.vs.nRE  = "ignore")

model_firms <- lmer(
  similarity ~ ai_bills + log_investment + log_population + log_gdp +
    year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_domain) + (1 | cell),
  data = firms, weights = n_effective, control = settings
)

model_research <- lmer(
  similarity ~ ai_bills + log_investment + log_population + log_gdp +
    year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_domain) + (1 | cell),
  data = public_research, weights = n_effective, control = settings
)

# =========================================================================
# 3. Fixed effects: only changes within each country
# =========================================================================

# Rows with many patents count more, but only up to a point, because rows also
# differ for real ("cell" above). About 0.6 is that difference and 6.3 the
# difference between patents (see print(VarCorr(model_together)) below). With
# n_effective as the weight, China would have most of the weight
firms <- firms %>%
  mutate(weight = 1 / (0.6^2 + 6.3^2 / n_effective))

public_research <- public_research %>%
  mutate(weight = 1 / (0.6^2 + 6.3^2 / n_effective))

# cluster: rows from the same country are not independent
model_firms_fixed <- feols(
  similarity ~ ai_bills + log_investment + log_population + log_gdp + fields |
    country + year_domain,
  data = firms, weights = ~weight, cluster = ~country
)

model_research_fixed <- feols(
  similarity ~ ai_bills + log_investment + log_population + log_gdp + fields |
    country + year_domain,
  data = public_research, weights = ~weight, cluster = ~country
)

# =========================================================================
# 4. Check: is the effect different for firms and public research?
#    Both in one model. The terms with ":" are public research minus firms
# =========================================================================

patents <- patents %>%
  mutate(country_actor = paste(country, actor))

model_together <- lmer(
  similarity ~ (ai_bills + log_investment) * actor + log_population + log_gdp +
    year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_actor) +
    (1 | country_domain) + (1 | cell),
  data = patents, weights = n_effective, control = settings
)

print(VarCorr(model_together))

# =========================================================================
# 5. The table
#    Effects on similarity times 100. Bills: of one more bill. The others: of a doubling
# =========================================================================

models <- list(
  "Firms"                          = model_firms,
  "Public research"                = model_research,
  "Firms, fixed effects"           = model_firms_fixed,
  "Public research, fixed effects" = model_research_fixed,
  "Together"                       = model_together
)

# The variables to show, in this order. All others are left out
variable_names <- c(
  "ai_bills"                            = "AI bills passed",
  "log_investment"                      = "Private AI investment (log2)",
  "log_population"                      = "Population (log2)",
  "log_gdp"                             = "GDP per capita (log2)",
  "ai_bills:actorpublic_research"       = "AI bills passed × public research",
  "log_investment:actorpublic_research" = "AI investment × public research"
)

n_countries <- tibble(
  term                             = "Num.Countries",
  "Firms"                          = as.character(n_distinct(firms$country)),
  "Public research"                = as.character(n_distinct(public_research$country)),
  "Firms, fixed effects"           = as.character(n_distinct(firms$country)),
  "Public research, fixed effects" = as.character(n_distinct(public_research$country)),
  "Together"                       = as.character(n_distinct(patents$country))
)

# The text under the table. Change it if you change the models
table_notes <- c(
  "Outcome: similarity between patents and the five most similar AI standards published at least one year later, adjusted for patent office, times 100. One row in the data is a country, actor, year and domain.",
  "Firms, Public research and Together: multilevel linear models with random effects for country, country-year, country-domain and cell (one row in the data). Together also has random effects for country-actor. Standard errors are not clustered, because the random effects allow rows from the same country to be related. Weighted by the effective number of patents.",
  "Fixed effects columns: linear models with fixed effects for country and for year × domain. Standard errors are clustered by country. The weights increase with the effective number of patents, but only up to a point.",
  "All models control for the application fields of the patents, and the multilevel models also have fixed effects for year × domain. Together also controls for actor.",
  "AI bills, investment, population and GDP per capita are from the year before the patents. Log2 means that the effect is of a doubling.",
  "+ p < 0.1, * p < 0.05, ** p < 0.01, *** p < 0.001"
)

modelsummary(
  models,
  stars = TRUE,
  coef_map  = variable_names,
  estimate  = "{estimate}{stars}", #[{conf.low}, {conf.high}]",
  statistic = "p = {p.value}",
  gof_map   = "nobs",
  add_rows  = n_countries,
  notes     = table_notes,
  effects   = "fixed",
  pretty_names = FALSE   # avoids a warning about the names of the fields
)

# =========================================================================
# 6. Save the effects
# =========================================================================

#results <- lapply(models, get_estimates, effects = "fixed",
#                  pretty_names = FALSE) %>%
#  bind_rows(.id = "model") %>%
#  filter(term %in% names(variable_names)) %>%
#  select(model, term, effect = estimate, se = std.error,
#         low = conf.low, high = conf.high, p = p.value)

#write_csv(results, file.path(data_dir, "models", "governance_economy.csv"))
