##############################################################################
# 08: Validation. Does the similarity measure what it should?
#
# If it does, countries that take part in making AI standards should have patents
# closer to them. Compares full members and observers of the ISO/IEC committee for
# AI (JTC 1/SC 42) with countries that are neither.
#
# Uses the members in 2022, because the first years of the data show when a country
# was first recorded, not when it joined (Germany is missing until 2021)
#
# Needs country_similarity.parquet (step 06) and country_variables.csv (06a)
# Saves models/validation_sc42.csv
##############################################################################

library(dplyr)
library(readr)
library(arrow)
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
# 1. The data
# =========================================================================

similarity <- read_parquet(file.path(data_dir, "country_level",
                                     "country_similarity.parquet"))

country_variables <- read_csv(file.path(data_dir, "country_variables.csv"), na = "",
                              show_col_types = FALSE)

# The same rows as in 07b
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
  filter(!is.na(log_population), !is.na(log_gdp)) %>%
  mutate(
    full_member    = if_else(sc42 == "full", 1, 0),
    observer       = if_else(sc42 == "observer", 1, 0),
    similarity     = 100 * sim_top5_separate_office,
    year_domain    = paste(year, domain),
    country_year   = paste(country, year),
    country_domain = paste(country, domain),
    cell           = row_number(),
    fields         = as.matrix(pick(starts_with("field_")))
  )

firms           <- patents %>% filter(actor == "firms")
public_research <- patents %>% filter(actor == "public_research")

cat("Number of countries:\n")
patents %>%
  distinct(actor, country, sc42) %>%
  count(actor, sc42) %>%
  print()

# =========================================================================
# 2. Are the members more similar?
#    The parts with (1 | ...) are explained in 07b
# =========================================================================

# Each row has its own effect ("cell"), which lmer does not allow unless we say so
settings <- lmerControl(optimizer = "bobyqa",
                        check.nobs.vs.nlev = "ignore",
                        check.nobs.vs.nRE  = "ignore")

model_firms <- lmer(
  similarity ~ full_member + observer + log_population + log_gdp +
    year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_domain) + (1 | cell),
  data = firms, weights = n_effective, control = settings
)

model_research <- lmer(
  similarity ~ full_member + observer + log_population + log_gdp +
    year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_domain) + (1 | cell),
  data = public_research, weights = n_effective, control = settings
)

# =========================================================================
# 3. Were they different already before the committee?
#    It was set up at the end of 2017. full_member is the difference in 2015-2017,
#    and full_member_later is the change from 2018
# =========================================================================

firms <- firms %>%
  mutate(
    full_member_later = if_else(year >= 2018, full_member, 0),
    observer_later    = if_else(year >= 2018, observer, 0)
  )

public_research <- public_research %>%
  mutate(
    full_member_later = if_else(year >= 2018, full_member, 0),
    observer_later    = if_else(year >= 2018, observer, 0)
  )

model_firms_before <- lmer(
  similarity ~ full_member + observer + full_member_later + observer_later +
    log_population + log_gdp + year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_domain) + (1 | cell),
  data = firms, weights = n_effective, control = settings
)

model_research_before <- lmer(
  similarity ~ full_member + observer + full_member_later + observer_later +
    log_population + log_gdp + year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_domain) + (1 | cell),
  data = public_research, weights = n_effective, control = settings
)

# =========================================================================
# 4. The table
#    Similarity times 100, compared with countries that are not in SC 42
# =========================================================================

models <- list(
  "Firms"                             = model_firms,
  "Public research"                   = model_research,
  "Firms, before and after"           = model_firms_before,
  "Public research, before and after" = model_research_before
)

# The variables to show, in this order. All others are left out
variable_names <- c(
  "full_member"       = "Full member",
  "observer"          = "Observer",
  "full_member_later" = "Full member × from 2018",
  "observer_later"    = "Observer × from 2018"
)

n_countries <- tibble(
  term                                = "Num.Countries",
  "Firms"                             = as.character(n_distinct(firms$country)),
  "Public research"                   = as.character(n_distinct(public_research$country)),
  "Firms, before and after"           = as.character(n_distinct(firms$country)),
  "Public research, before and after" = as.character(n_distinct(public_research$country))
)

modelsummary(
  models,
  stars = TRUE,
  coef_map  = variable_names,
  estimate  = "{estimate}{stars}", #[{conf.low}, {conf.high}]",
  statistic = "p = {p.value}",
  gof_map   = "nobs",
  add_rows  = n_countries,
  effects   = "fixed",
  pretty_names = FALSE   # avoids a warning about the names of the fields
)

# =========================================================================
# 5. Save the effects
# =========================================================================

results <- lapply(models, get_estimates, effects = "fixed",
                  pretty_names = FALSE) %>%
  bind_rows(.id = "model") %>%
  filter(term %in% names(variable_names)) %>%
  select(model, term, effect = estimate, se = std.error,
         low = conf.low, high = conf.high, p = p.value)

write_csv(results, file.path(data_dir, "models", "validation_sc42.csv"))
