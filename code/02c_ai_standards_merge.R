##############################################################################
# 02c: Merge the cleaned standards with the codes, domains and fields, one row
# per standard. Run it again whenever 02, 02a or 02b has changed.
#
# Saves ai_standards_final.csv, the file to use in the analysis
##############################################################################

library(dplyr)
library(readr)
library(here)

# Where the data is: the folder named in data_path.txt, or data/ in the project
data_dir <- if (file.exists(here("data_path.txt"))) {
  trimws(readLines(here("data_path.txt"), n = 1, warn = FALSE))
} else {
  here("data")
}

# --- Read the three files ---------------------------------------------------
read_step <- function(file, script) {
  path <- file.path(data_dir, file)
  if (!file.exists(path)) stop(file, " not found. Run ", script, " first.")
  read_csv(path, show_col_types = FALSE, guess_max = Inf)
}
cleaned <- read_step("ai_standards_cleaned.csv", "02_ai_standards_clean.R")
codes   <- read_step("ai_standards_technical_governance.csv",
                     "02a_llm_coding_technical_governance.R")
domains <- read_step("ai_standards_domains_fields.csv",
                     "02b_llm_coding_domain_field.R")

# --- The same standards in all three? ---------------------------------------
# What identifies a standard: the number from ITU and the name, because two
# standards can have the same number
key <- c("original_id", "standard_name")

check_standards <- function(x, file, script) {
  if (!all(key %in% names(x))) {
    stop(file, " has no original_id. Run ", script, " again.")
  }
  if (anyDuplicated(x[key])) stop("Same standard more than once in ", file)
  n_missing <- nrow(anti_join(cleaned, x, by = key))
  n_extra   <- nrow(anti_join(x, cleaned, by = key))
  if (n_missing + n_extra > 0) {
    stop(file, " does not have the same standards as ai_standards_cleaned.csv (",
         n_missing, " missing, ", n_extra, " extra). Run ", script, " again.")
  }
}
check_standards(cleaned, "ai_standards_cleaned.csv", "02_ai_standards_clean.R")
check_standards(codes, "ai_standards_technical_governance.csv",
                "02a_llm_coding_technical_governance.R")
check_standards(domains, "ai_standards_domains_fields.csv",
                "02b_llm_coding_domain_field.R")

# --- Merge ------------------------------------------------------------------
# technical, governance, ...      1 = yes, 0 = no (corrected)
# compare_with_patents            TRUE for the standards step 07 uses
# domain_group_1, domain_group_2  domains after small ones are merged
# domain_1, domain_2              detailed domains
# field_1, field_2                where it is used
# The second domain or field is "none" when there is only one
final <- cleaned %>%
  left_join(codes %>% select(all_of(key), technical, governance, foundational,
                             about_ai, compare_with_patents), by = key) %>%
  left_join(domains %>% select(all_of(key), domain_group_1, domain_group_2,
                               domain_1, domain_2, field_1, field_2), by = key)

new_columns <- setdiff(names(final), names(cleaned))
stopifnot(nrow(final) == nrow(cleaned), !anyNA(final[new_columns]))

write_excel_csv(final, file.path(data_dir, "ai_standards_final.csv"))
cat("Saved ai_standards_final.csv:", nrow(final), "standards,",
    sum(final$compare_with_patents), "compared with patents\n")
