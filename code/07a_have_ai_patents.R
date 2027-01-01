##############################################################################
# 07a: Which countries have AI patents at all?
# Logit with a country effect, for firms and public research separately
#
# Needs ai_patents_country_actor.csv (step 03a) and country_variables.csv (06a)
# Saves models/have_ai_patents.csv
##############################################################################

library(dplyr)
library(readr)
library(lme4)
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
# 1. The data: one row per country and year, for firms and public research
# =========================================================================

# na = "" because "NA" is the country code of Namibia
country_variables <- read_csv(file.path(data_dir, "country_variables.csv"), na = "",
                              show_col_types = FALSE)

patents <- read_csv(file.path(data_dir, "ai_patents_country_actor.csv"), na = "",
                    show_col_types = FALSE) %>%
  filter(share > 0) %>%
  distinct(country, actor, year = family_filing_year)

firm_patents     <- patents %>% filter(actor == "firms")
research_patents <- patents %>% filter(actor == "public_research")

# Only countries with data on population and GDP. The variables are centred (minus
# their mean), which makes the model easier to estimate and changes no effects
countries <- country_variables %>%
  filter(!is.na(log_population), !is.na(log_gdp)) %>%
  mutate(
    log_population = log_population - mean(log_population),
    log_gdp        = log_gdp - mean(log_gdp)
  )

# 1 if the country has at least one AI patent that year, otherwise 0
firms <- countries %>%
  mutate(any_patents = if_else(
    paste(country, year) %in% paste(firm_patents$country, firm_patents$year), 1, 0))

public_research <- countries %>%
  mutate(any_patents = if_else(
    paste(country, year) %in% paste(research_patents$country, research_patents$year),
    1, 0))

cat("Countries:", n_distinct(countries$country), "\n")
cat("Share of rows with AI patents, firms:", round(mean(firms$any_patents), 2), "\n")
cat("Share of rows with AI patents, public research:",
    round(mean(public_research$any_patents), 2), "\n")

# =========================================================================
# 2. The models
# =========================================================================

settings <- glmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 100000))

# --- Main: population and GDP per capita ---
model_firms <- glmer(
  any_patents ~ log_population + log_gdp + factor(year) + (1 | country),
  data = firms, family = binomial, nAGQ = 15, control = settings
)

model_research <- glmer(
  any_patents ~ log_population + log_gdp + factor(year) + (1 | country),
  data = public_research, family = binomial, nAGQ = 15, control = settings
)

# --- With research spending (% of GDP), which fewer countries have ---
firms_spending           <- firms %>% filter(!is.na(research_spending))
public_research_spending <- public_research %>% filter(!is.na(research_spending))

model_firms_spending <- glmer(
  any_patents ~ log_population + log_gdp + research_spending + factor(year) + (1 | country),
  data = firms_spending, family = binomial, nAGQ = 15, control = settings
)

model_research_spending <- glmer(
  any_patents ~ log_population + log_gdp + research_spending + factor(year) + (1 | country),
  data = public_research_spending, family = binomial, nAGQ = 15, control = settings
)

# Everything about the two main models
print(summary(model_firms), correlation = FALSE)
print(summary(model_research), correlation = FALSE)

# =========================================================================
# 3. The table
#    Effects on having AI patents (logit), of a doubling or, for research spending,
#    of one percentage point
# =========================================================================

models <- list(
  "Firms"                                   = model_firms,
  "Public research"                         = model_research,
  "Firms, with research spending"           = model_firms_spending,
  "Public research, with research spending" = model_research_spending
)

# The variables to show, in this order. All others are left out
variable_names <- c(
  "log_population"    = "Population (log2)",
  "log_gdp"           = "GDP per capita (log2)",
  "research_spending" = "Research spending (% of GDP)"
)

n_countries <- tibble(
  term                                      = "Num.Countries",
  "Firms"                                   = as.character(n_distinct(firms$country)),
  "Public research"                         = as.character(n_distinct(public_research$country)),
  "Firms, with research spending"           = as.character(n_distinct(firms_spending$country)),
  "Public research, with research spending" = as.character(n_distinct(public_research_spending$country))
)

modelsummary(
  models,
  stars = TRUE,
  coef_map  = variable_names,
  estimate  = "{estimate}{stars}", #[{conf.low}, {conf.high}]",
  statistic = "p = {p.value}",
  gof_map   = "nobs",
  add_rows  = n_countries,
  effects   = "fixed"
)

# =========================================================================
# 4. Save the effects
# =========================================================================

results <- lapply(models, get_estimates, effects = "fixed") %>%
  bind_rows(.id = "model") %>%
  filter(term %in% names(variable_names)) %>%
  select(model, term, effect = estimate, se = std.error,
         low = conf.low, high = conf.high, p = p.value)

write_csv(results, file.path(data_dir, "models", "have_ai_patents.csv"))
