##############################################################################
# 03b_subdomains_fields.R
# AI subdomain (what the AI does) and application field (where it is used)
# of each patent family, from the CPC and IPC codes of the whole family
#
# Needs  ai_families_wipo2019.csv, ai_patents_family_codes.csv (step 03)
#        ai_patents_with_country.csv (step 04, only for the check at the end)
# Saves  ai_patents_family_subdomains.csv, one row per family:
#   family_filing_year  earliest priority year
#   n_subdomains        number of subdomains (0 = unassigned)
#   sub_...             share in each subdomain; the seven columns sum to 1
#   field_...           0/1; a family can have several fields, or none
##############################################################################

library(dplyr)
library(stringr)
library(readr)
library(here)

# Where the data is: the folder named in data_path.txt, or data/ in the project
data_dir <- if (file.exists(here("data_path.txt"))) {
  trimws(readLines(here("data_path.txt"), n = 1, warn = FALSE))
} else {
  here("data")
}

# --- Codes ------------------------------------------------------------------
# Patterns match the start of a code written without spaces, e.g. G06N3/08.

# Functional groups
functional <- c(
  computer_vision       = "^(G06T|G06V|G06K9/)",
  nlp                   = "^(G06F40/|G06F17/2[78])",
  speech                = "^G10L",
  information_retrieval = "^(G06F16/|G06F17/30|G06F17/16)",
  robotics_control      = "^(B25J9/|G05D1/|G05B13/)"
)

# AI methods: used only when no functional group applies
methods <- "^(G06N(3|5|7|20|99)/|G06F15/18|G06F18/|G06F2218/)"

# Application fields
fields <- c(
  medical  = "^(A61B5/|G16H|G06F19/|G16B40/|G16C20/70)",
  vehicles = "^(B60W|B62D15/|B60G2600/)",
  telecom  = "^(H04L|H04N21/|H04Q|H04R25/)",
  business = "^G06Q"
)

# AI-specific codes (WIPO 2019, block 1; BLOCK1_CPC in step 03) inside the
# field classes. Vehicle-control codes count as robotics_control, the others
# as AI methods.
block1_vehicles <- paste0("^(B60W30/(06|1[0-2]|1[4-7])|B62D15/0285$|",
                          "B60G2600/187[689]$)")
block1_fields <- paste0(
  "^(A61B5/726[4-7]|G06F19/(24|707)$|H04N21/466[2-6]|H04R25/507$|",
  "H04L(2012/5686|2025/03464|2025/03554|25/0254|25/03165|41/16|45/08)$|",
  "H04Q2213/(054|13343|343)$)"
)

# In the download only because step 03 asked for whole subclasses or a wider
# prefix; no subdomain or field uses them
not_used <- "^(G06N$|G06N10/|G06F17/2)"

# --- Map each code once -----------------------------------------------------
families <- read_csv(file.path(data_dir, "ai_families_wipo2019.csv"),
                     show_col_types = FALSE) %>%
  select(docdb_family_id, family_filing_year)
codes <- read_csv(file.path(data_dir, "ai_patents_family_codes.csv"),
                  show_col_types = FALSE)
stopifnot(!anyDuplicated(families$docdb_family_id),
          all(codes$docdb_family_id %in% families$docdb_family_id))

map <- tibble(symbol = unique(codes$symbol)) %>%
  mutate(code = str_remove_all(symbol, "\\s"))
for (g in names(functional)) {
  map[[g]] <- str_detect(map$code, functional[[g]])
}
for (f in names(fields)) {
  map[[paste0("field_", f)]] <- str_detect(map$code, fields[[f]])
}
map <- map %>%
  mutate(
    robotics_control = robotics_control | str_detect(code, block1_vehicles),
    # Every other code in the file is there because it is a block 1 code
    other_block1 = !if_any(where(is.logical)) &
      !str_detect(code, methods) & !str_detect(code, not_used),
    ai_methods = str_detect(code, methods) | str_detect(code, block1_fields) |
      other_block1
  )

cat("Block 1 codes outside all groups and fields (counted as AI methods):\n",
    paste(sort(map$code[map$other_block1]), collapse = ", "), "\n\n")

# TRUE for families with at least one code marked in column `col` of the map
has_code <- function(col) {
  ids <- codes$docdb_family_id[codes$symbol %in% map$symbol[map[[col]]]]
  families$docdb_family_id %in% ids
}

# --- Subdomain shares and fields per family ---------------------------------
in_group <- sapply(names(functional), has_code)
n_functional <- rowSums(in_group)
methods_only <- n_functional == 0 & has_code("ai_methods")

out <- families %>%
  mutate(n_subdomains = as.integer(n_functional + methods_only))
for (g in names(functional)) {
  out[[paste0("sub_", g)]] <- in_group[, g] / pmax(n_functional, 1)
}
out$sub_ai_methods <- as.numeric(methods_only)
out$sub_unassigned <- as.numeric(out$n_subdomains == 0)
for (f in names(fields)) {
  out[[paste0("field_", f)]] <- as.integer(has_code(paste0("field_", f)))
}
out <- out %>% mutate(across(starts_with("sub_"), ~ round(.x, 6)))

stopifnot(nrow(out) == nrow(families),
          all(abs(rowSums(select(out, starts_with("sub_"))) - 1) < 1e-4))

write_csv(out, file.path(data_dir, "ai_patents_family_subdomains.csv"))
cat("Saved ai_patents_family_subdomains.csv -", nrow(out), "families\n")

# --- Check: shares overall, 2015-2022 and by country ------------------------
pct <- function(d) {
  d %>% summarise(families = n(),
                  across(starts_with(c("sub_", "field_")),
                         ~ round(100 * mean(.x), 1)))
}
period <- out %>% filter(between(family_filing_year, 2015, 2022))

cat("\nShare of families (%), all years and 2015-2022:\n")
print(as.data.frame(t(bind_rows(all_years = pct(out),
                                y2015_2022 = pct(period), .id = "years"))))
cat("\nNumber of subdomains per family (%), 2015-2022:\n")
print(round(100 * prop.table(table(period$n_subdomains)), 1))

# First-named applicant's country, families from all years
country <- read_csv(file.path(data_dir, "ai_patents_with_country.csv"),
                    col_select = c(docdb_family_id, applt_seq_nr,
                                   applicant_country_final),
                    show_col_types = FALSE) %>%
  arrange(docdb_family_id, applt_seq_nr) %>%
  distinct(docdb_family_id, .keep_all = TRUE) %>%
  select(docdb_family_id, country = applicant_country_final)

cat("\nShare of families (%) in the 15 largest countries, all years:\n")
out %>%
  inner_join(country, by = "docdb_family_id") %>%
  filter(!is.na(country)) %>%
  group_by(country) %>%
  pct() %>%
  slice_max(families, n = 15) %>%
  rename_with(~ str_remove(.x, "^(sub|field)_")) %>%
  as.data.frame() %>%
  print()
