##############################################################################
# 07b: How similar are the countries' AI patents to later AI standards?
# Multilevel model, for firms and public research separately
#
# Needs country_similarity.parquet (step 06)
# Saves models/similarity_countries.csv, one row per country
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

# =========================================================================
# 1. The data
# =========================================================================

similarity <- read_parquet(file.path(data_dir, "country_level",
                                     "country_similarity.parquet"))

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

# =========================================================================
# 2. The models
# =========================================================================

# The model compares patents from the same year and domain, with the same mix of
# application fields. The parts with (1 | ...) let the similarity differ between
# countries, and between years and domains within a country.
# "cell" is the real difference between single rows. What is left is noise, which is
# smaller in rows with many patents (the weights)

# Each row has its own effect ("cell"), which lmer does not allow unless we say so
settings <- lmerControl(optimizer = "bobyqa",
                        check.nobs.vs.nlev = "ignore",
                        check.nobs.vs.nRE  = "ignore")

model_firms <- lmer(
  similarity ~ year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_domain) + (1 | cell),
  data = firms, weights = n_effective, control = settings
)

model_research <- lmer(
  similarity ~ year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_domain) + (1 | cell),
  data = public_research, weights = n_effective, control = settings
)

# How large are the differences between countries, years and domains? (Std.Dev.)
print(VarCorr(model_firms))
print(VarCorr(model_research))

# =========================================================================
# 3. Which countries are above and below the average?
#    Countries with few patents are pulled towards the average (0)
# =========================================================================

get_countries <- function(model) {
  as_tibble(ranef(model)) %>%
    filter(grpvar == "country") %>%
    transmute(
      country = as.character(grp),
      effect  = condval,
      low     = condval - 1.96 * condsd,
      high    = condval + 1.96 * condsd
    ) %>%
    arrange(desc(effect)) %>%
    mutate(rank = row_number())
}

n_families <- patents %>%
  group_by(actor, country) %>%
  summarise(n_families = round(sum(n_families)), .groups = "drop")

countries <- bind_rows(
  "firms"           = get_countries(model_firms),
  "public_research" = get_countries(model_research),
  .id = "actor"
) %>%
  left_join(n_families, by = c("actor", "country"))

write_csv(countries, file.path(data_dir, "models", "similarity_countries.csv"))

cat("\nFirms, difference from the average country (similarity times 100):\n")
countries %>%
  filter(actor == "firms") %>%
  mutate(across(c(effect, low, high), ~ round(.x, 2))) %>%
  as.data.frame() %>%
  print()

cat("\nPublic research, difference from the average country:\n")
countries %>%
  filter(actor == "public_research") %>%
  mutate(across(c(effect, low, high), ~ round(.x, 2))) %>%
  as.data.frame() %>%
  print()

# =========================================================================
# 4. Check: firms and public research in one model
#    Shows whether public research is more or less similar than firms
# =========================================================================

patents <- patents %>%
  mutate(country_actor = paste(country, actor))

model_together <- lmer(
  similarity ~ actor + year_domain + fields +
    (1 | country) + (1 | country_year) + (1 | country_actor) +
    (1 | country_domain) + (1 | cell),
  data = patents, weights = n_effective, control = settings
)

cat("\nPublic research compared with firms:\n")
print(round(coef(summary(model_together))["actorpublic_research", ], 2))
