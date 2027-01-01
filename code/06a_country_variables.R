##############################################################################
# 06a: Make one file with the variables that describe the countries: population,
# GDP, research spending, the Stanford AI Index, the IMF's AI Preparedness Index
# and membership of the ISO/IEC committee for AI (SC 42)
#
# Needs stanford_hai.csv (Stanford AI Index, the version of 24 September 2025)
# and sc42_members_2022.csv. Downloads world_bank.csv and imf_aipi.csv if they are
# not there
# Saves country_variables.csv, one row per country and year
##############################################################################

library(dplyr)
library(readr)
library(purrr)
library(jsonlite)
library(here)

# Where the data is: the folder named in data_path.txt, or data/ in the project
data_dir <- if (file.exists(here("data_path.txt"))) {
  trimws(readLines(here("data_path.txt"), n = 1, warn = FALSE))
} else {
  here("data")
}

years <- 2015:2022

# =========================================================================
# 1. World Bank: population, GDP and research spending
#    Open data, no key needed. Delete world_bank.csv to download it again
# =========================================================================

world_bank_path <- file.path(data_dir, "world_bank.csv")

if (!file.exists(world_bank_path)) {

  api <- "https://api.worldbank.org/v2/country"

  get_indicator <- function(indicator, name) {
    url <- paste0(api, "/all/indicator/", indicator,
                  "?date=2010:2022&format=json&per_page=20000")
    fromJSON(url, flatten = TRUE)[[2]] %>%
      transmute(country = country.id, year = as.integer(date), "{name}" := value)
  }

  # All countries and territories, without groups such as "Euro area"
  countries <- fromJSON(paste0(api, "?format=json&per_page=1000"),
                        flatten = TRUE)[[2]] %>%
    filter(region.value != "Aggregates") %>%
    select(country = iso2Code, name)

  population <- get_indicator("SP.POP.TOTL", "population")
  gdp        <- get_indicator("NY.GDP.PCAP.PP.KD", "gdp_per_capita")
  research   <- get_indicator("GB.XPD.RSDV.GD.ZS", "research_spending")

  countries %>%
    cross_join(tibble(year = 2010:2022)) %>%
    left_join(population, by = c("country", "year")) %>%
    left_join(gdp, by = c("country", "year")) %>%
    left_join(research, by = c("country", "year")) %>%
    write_csv(world_bank_path, na = "")
}

# na = "" because "NA" is the country code of Namibia
world_bank <- read_csv(world_bank_path, na = "", show_col_types = FALSE)

# Values from the year before the patents. log2, so an effect is the effect of a
# doubling
population_gdp <- world_bank %>%
  transmute(
    country,
    year           = year + 1,
    log_population = log2(population),
    log_gdp        = log2(gdp_per_capita)
  )

# Research spending is missing in many years, so we use the mean of 2010-2022
research <- world_bank %>%
  filter(!is.na(research_spending)) %>%
  group_by(country) %>%
  summarise(research_spending = mean(research_spending))

# =========================================================================
# 2. Stanford AI Index
#    Also from the year before the patents. stanford_hai_vars.csv describes what
#    the variables are
# =========================================================================

# All the original variables, with the names Stanford uses. Not the same variables
# per person (pc_) or normalised (norm_)
stanford <- read_csv(file.path(data_dir, "stanford_hai.csv"), na = "",
                     col_types = cols(.default = "c")) %>%
  select(-CountryName, -CountryGroup, -Code, -Region, -IncomeGroup, -Population,
         -starts_with("pc_"), -starts_with("norm_"), -starts_with("...")) %>%
  rename(country = Country, year = PublishYear) %>%
  mutate(across(-country, ~ as.numeric(na_if(.x, "NA"))),
         year = year + 1)

# The ones in the models get shorter names, and investment and mentions are also in
# log2. Mentions are plus one, because some countries have none
stanford <- stanford %>%
  rename(ai_bills = num_ai_related_bills_passed,
         strategy = national_ai_strategy_is_released) %>%
  mutate(
    log_investment = if_else(private_investment > 0, log2(private_investment), NA),
    log_mentions   = log2(ai_mentions_in_legislative_proceedings + 1)
  )

countries_with_strategy_data <- stanford %>%
  filter(!is.na(strategy)) %>%
  distinct(country) %>%
  pull(country)

# =========================================================================
# 3. IMF: AI Preparedness Index
#    From 0 to 1, and only for 2023, so it is the same for all years. The full
#    index is the sum of its four parts
#    Open data, no key needed. Delete imf_aipi.csv to download it again
# =========================================================================

imf_path <- file.path(data_dir, "imf_aipi.csv")

if (!file.exists(imf_path)) {

  get_imf <- function(code, name) {
    url <- paste0("https://www.imf.org/external/datamapper/api/v1/", code)
    values <- fromJSON(url)$values[[code]]
    tibble(country_3 = names(values), "{name}" := map_dbl(values, "2023"))
  }

  # The IMF uses country codes with three letters. Taiwan is not in the World
  # Bank's list
  country_codes <- fromJSON(
    "https://api.worldbank.org/v2/country?format=json&per_page=1000",
    flatten = TRUE)[[2]] %>%
    filter(region.value != "Aggregates") %>%
    select(country = iso2Code, country_3 = id) %>%
    bind_rows(tibble(country = "TW", country_3 = "TWN"))

  country_codes %>%
    left_join(get_imf("AI_PI", "imf_preparedness"), by = "country_3") %>%
    left_join(get_imf("DI", "imf_digital_infrastructure"), by = "country_3") %>%
    left_join(get_imf("IEI", "imf_innovation"), by = "country_3") %>%
    left_join(get_imf("HCLMP", "imf_human_capital"), by = "country_3") %>%
    left_join(get_imf("RE", "imf_regulation"), by = "country_3") %>%
    select(-country_3) %>%
    write_csv(imf_path, na = "")
}

imf <- read_csv(imf_path, na = "", show_col_types = FALSE)

# =========================================================================
# 4. SC 42: full member, observer or not a member in 2022
# =========================================================================

sc42 <- read_csv(file.path(data_dir, "sc42_members_2022.csv"), na = "",
                 show_col_types = FALSE) %>%
  select(country, sc42 = membership)

# =========================================================================
# 5. Put it together and save
# =========================================================================

# All countries in the World Bank's list, and those with many patents that are not
# in it (Taiwan)
patent_countries <- read_csv(file.path(data_dir, "country_level",
                                       "country_patents.csv"),
                             na = "", show_col_types = FALSE)

country_variables <- bind_rows(world_bank, patent_countries) %>%
  distinct(country) %>%
  cross_join(tibble(year = years)) %>%
  left_join(population_gdp, by = c("country", "year")) %>%
  left_join(research, by = "country") %>%
  left_join(stanford, by = c("country", "year")) %>%
  left_join(imf, by = "country") %>%
  left_join(sc42, by = "country") %>%
  mutate(
    sc42 = coalesce(sc42, "not member"),
    # The data starts in 2017, the year of the first national strategy (Canada's).
    # So no country had one in the years before
    strategy = if_else(year < 2018 & country %in% countries_with_strategy_data,
                       0, strategy)
  ) %>%
  arrange(country, year)

write_csv(country_variables, file.path(data_dir, "country_variables.csv"), na = "")

cat("Saved country_variables.csv:", n_distinct(country_variables$country),
    "countries\n\nCountries with data, per year:\n")
country_variables %>%
  group_by(year) %>%
  summarise(across(c(log_population, log_gdp, research_spending, ai_bills, strategy,
                     log_investment, imf_preparedness), ~ sum(!is.na(.x)))) %>%
  print()
