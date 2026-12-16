##############################################################################
# 01: Download the AI standards from the ITU AI Standards Landscape
# (https://www.itu.int/itu-t/landscape, topic "AI"). No key is needed.
#
# Running it again replaces the data with the newest version. New standards
# then have to be coded in 02a and 02b, which costs a little.
#
# Saves ai_standards_itu_landscape.csv and .rds
##############################################################################

library(httr2)
library(jsonlite)
library(dplyr)
library(tidyr)
library(tibble)
library(stringr)
library(readr)
library(purrr)

# Where the data is: the folder named in data_path.txt, or data/ in the project
output_dir <- if (file.exists(here::here("data_path.txt"))) {
  trimws(readLines(here::here("data_path.txt"), n = 1, warn = FALSE))
} else {
  here::here("data")
}
dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)

# =============================================================================
# PART 1: Query the API
# =============================================================================

base_url <- "https://www.itu.int/itu-t/landscape/api/Standards/GetStandardsList"

resp <- request(base_url) |>
  req_url_query(
    topic       = "tx518",
    group       = "g",
    search_text = "",
    exact_match = "False",
    index       = 0,
    take        = 2000
  ) |>
  req_headers(`Accept` = "application/json") |>
  req_timeout(120) |>
  req_perform()

raw <- resp_body_json(resp)

cat("Total AI standards reported by API:", raw$totalCount, "\n")
cat("Records returned:", length(raw$standards), "\n")

# =============================================================================
# PART 2: Parse JSON into a data frame
# =============================================================================

standards_df <- raw$standards |>
  map_dfr(function(s) {
    tibble(
      original_id            = s$id_value,
      standard_name = s$standard_name   %||% NA_character_,
      title         = s$standard_title  %||% NA_character_,
      summary       = s$standard_summary     %||% NA_character_,
      application   = s$standard_application %||% NA_character_,
      status        = s$standard_status %||% NA_character_,
      type          = s$standard_type   %||% NA_character_,
      url           = s$standard_url    %||% NA_character_,
      landscape_json = s$landscape_json %||% NA_character_
    )
  }) %>%
  rownames_to_column(var = "id")

# =============================================================================
# PART 3: Extract group and topics from the nested landscape_json field
# =============================================================================

standards_df <- standards_df |>
  rowwise() |>
  mutate(
    parsed = list(tryCatch(fromJSON(landscape_json), error = function(e) NULL))
  ) |>
  ungroup()

standards_df <- standards_df |>
  mutate(
    group = map_chr(parsed, function(p) {
      val <- tryCatch(p$Standard$Group$name, error = function(e) NULL)
      if (is.null(val) || length(val) == 0) NA_character_ else val[[1]]
    }),
    topics = map_chr(parsed, function(p) {
      val <- tryCatch(p$Standard$Topics[[1]]$Topic$name, error = function(e) NULL)
      if (is.null(val) || length(val) == 0) NA_character_ else paste(val, collapse = "; ")
    })
  ) |>
  select(-parsed, -landscape_json)

# =============================================================================
# PART 4: Clean text fields
# =============================================================================

standards_df <- standards_df |>
  mutate(
    across(c(summary, application, title), ~ str_squish(str_remove_all(.x, "<[^>]+>")))
  )

# =============================================================================
# PART 5: Save
# =============================================================================

write_csv(standards_df, file.path(output_dir, "ai_standards_itu_landscape.csv"))
saveRDS(standards_df, file.path(output_dir, "ai_standards_itu_landscape.rds"))

cat("\nSaved", nrow(standards_df), "AI standards to:\n")
cat("  ", file.path(output_dir, "ai_standards_itu_landscape.csv"), "\n")
cat("  ", file.path(output_dir, "ai_standards_itu_landscape.rds"), "\n")

# =============================================================================
# PART 6: Quick summary
# =============================================================================

cat("\n--- Standards by group ---\n")
standards_df |>
  count(group, sort = TRUE) |>
  print(n = 30)

cat("\n--- Standards by status ---\n")
standards_df |>
  count(status, sort = TRUE) |>
  print(n = 10)

cat("\n--- Standards with non-empty summary ---\n")
cat(sum(!is.na(standards_df$summary) & nchar(standards_df$summary) > 0),
    "of", nrow(standards_df), "\n")
