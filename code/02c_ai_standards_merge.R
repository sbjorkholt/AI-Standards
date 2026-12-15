##############################################################################
# 02c_ai_standards_merge.R
# Put everything we know about each standard in one file, one row per standard:
# ai_standards_final.csv. Later steps that need the codes read this file.
#
# Run it after 02, 02a and 02b, and again whenever one of them has changed.
# It is free and takes a few seconds.
#
# Claude's original codes, its reasons and the notes on corrections are not
# included. They are in ai_standards_technical_governance.csv and
# ai_standards_domains_fields.csv.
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
check_ids <- function(x, file, script) {
  if (anyDuplicated(x$id)) stop("Same id more than once in ", file)
  if (!setequal(x$id, cleaned$id)) {
    stop(file, " does not have the same standards as ai_standards_cleaned.csv (",
         length(setdiff(cleaned$id, x$id)), " missing, ",
         length(setdiff(x$id, cleaned$id)), " extra). Run ", script, " again.")
  }
}
check_ids(cleaned, "ai_standards_cleaned.csv", "02_ai_standards_clean.R")
check_ids(codes, "ai_standards_technical_governance.csv",
          "02a_llm_coding_technical_governance.R")
check_ids(domains, "ai_standards_domains_fields.csv",
          "02b_llm_coding_domain_field.R")

# --- Merge ------------------------------------------------------------------
# technical, governance, ...      1 = yes, 0 = no (corrected)
# compare_with_patents            TRUE for the standards step 07 uses
# domain_group_1, domain_group_2  domains after small ones are merged
# domain_1, domain_2              detailed domains
# field_1, field_2                where it is used
# The second domain or field is "none" when there is only one
final <- cleaned %>%
  left_join(codes %>% select(id, technical, governance, foundational, about_ai,
                             compare_with_patents), by = "id") %>%
  left_join(domains %>% select(id, domain_group_1, domain_group_2,
                               domain_1, domain_2, field_1, field_2), by = "id")

new_columns <- setdiff(names(final), names(cleaned))
stopifnot(nrow(final) == nrow(cleaned), !anyNA(final[new_columns]))

write_excel_csv(final, file.path(data_dir, "ai_standards_final.csv"))
cat("Saved ai_standards_final.csv:", nrow(final), "standards,",
    sum(final$compare_with_patents), "compared with patents\n")
