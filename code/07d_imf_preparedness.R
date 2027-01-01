##############################################################################
# 07d: Do countries that are better prepared for AI have more similar patents?
# As 07c, but with the IMF's AI Preparedness Index instead of AI bills and
# investment. Multilevel model, for firms and public research separately
#
# The index is from 2023, after the patents, and has one value per country. So the
# model compares countries only (no fixed effects), and says nothing about what
# came first
#
# Needs country_similarity.parquet (step 06) and country_variables.csv (06a)
# Saves models/imf_preparedness.csv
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
    !is.na(imf_preparedness),
    !is.na(log_population),
    !is.na(log_gdp)
  ) %>%
  mutate(
    similarity     = 100 * sim_top5_separate_office,
    # The index goes from 0 to 1 and the innovation part from 0 to 0.25. An effect
    # is for a tenth of that scale
    preparedness   = imf_preparedness / 0.1,
    innovation     = imf_innovation / 0.025,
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

# Rich countries are also better prepared. The closer this is to 1, the harder it is
# to tell the two apart
cat("Correlation between the index and GDP per capita:\n")
countries <- patents %>%
  distinct(country, .keep_all = TRUE)
print(round(cor(countries$imf_preparedness, countries$log_gdp), 2))

# =========================================================================
# 2. The full index
#    The parts with (1 | ...) are explained in 07b
# =========================================================================

# Each row has its own effect ("cell"), which lmer does not allow unless we say so
settings <- lmerControl(optimizer = "bobyqa",
                        check.nobs.vs.nlev = "ignore",
                        check.nobs.vs.nRE  = "ignore")

model_firms <- lmer(
  similarity ~ preparedness + log_population + log_gdp +
    year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_domain) + (1 | cell),
  data = firms, weights = n_effective, control = settings
)

model_research <- lmer(
  similarity ~ preparedness + log_population + log_gdp +
    year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_domain) + (1 | cell),
  data = public_research, weights = n_effective, control = settings
)

# =========================================================================
# 3. Only the part about innovation and economic integration
#    This is what the earlier project used, under the name of the full index
# =========================================================================

model_firms_innovation <- lmer(
  similarity ~ innovation + log_population + log_gdp +
    year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_domain) + (1 | cell),
  data = firms, weights = n_effective, control = settings
)

model_research_innovation <- lmer(
  similarity ~ innovation + log_population + log_gdp +
    year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_domain) + (1 | cell),
  data = public_research, weights = n_effective, control = settings
)

# =========================================================================
# 4. Check: is the effect different for firms and public research?
#    Both in one model. The term with ":" is public research minus firms
# =========================================================================

patents <- patents %>%
  mutate(country_actor = paste(country, actor))

model_together <- lmer(
  similarity ~ preparedness * actor + log_population + log_gdp +
    year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_actor) +
    (1 | country_domain) + (1 | cell),
  data = patents, weights = n_effective, control = settings
)

# =========================================================================
# 5. The table
#    Effects on similarity times 100. The index: 0.1 higher, or a tenth of the scale
#    for the innovation part. The others: of a doubling
# =========================================================================

models <- list(
  "Firms"                            = model_firms,
  "Public research"                  = model_research,
  "Firms, innovation part"           = model_firms_innovation,
  "Public research, innovation part" = model_research_innovation,
  "Together"                         = model_together
)

# The variables to show, in this order. All others are left out
variable_names <- c(
  "preparedness"                      = "AI Preparedness Index (IMF)",
  "innovation"                        = "Innovation and economic integration (IMF)",
  "log_population"                    = "Population (log2)",
  "log_gdp"                           = "GDP per capita (log2)",
  "preparedness:actorpublic_research" = "AI Preparedness Index × public research"
)

n_countries <- tibble(
  term                               = "Num.Countries",
  "Firms"                            = as.character(n_distinct(firms$country)),
  "Public research"                  = as.character(n_distinct(public_research$country)),
  "Firms, innovation part"           = as.character(n_distinct(firms$country)),
  "Public research, innovation part" = as.character(n_distinct(public_research$country)),
  "Together"                         = as.character(n_distinct(patents$country))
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
# 6. Save the effects
# =========================================================================

results <- lapply(models, get_estimates, effects = "fixed",
                  pretty_names = FALSE) %>%
  bind_rows(.id = "model") %>%
  filter(term %in% names(variable_names)) %>%
  select(model, term, effect = estimate, se = std.error,
         low = conf.low, high = conf.high, p = p.value)

write_csv(results, file.path(data_dir, "models", "imf_preparedness.csv"))
