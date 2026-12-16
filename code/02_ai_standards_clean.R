##############################################################################
# 02: Clean the AI standards: fix names, titles and years, drop drafts and
# bodies we do not use, and build the text to embed
#
# Needs ai_standards_itu_landscape.csv (step 01)
# Saves ai_standards_cleaned.csv
##############################################################################

library(dplyr)
library(stringr)
library(readr)
library(here)

# --- Load data ---
# Where the data is: the folder named in data_path.txt, or data/ in the project
data_dir <- if (file.exists(here("data_path.txt"))) {
  trimws(readLines(here("data_path.txt"), n = 1, warn = FALSE))
} else {
  here("data")
}

standards <- read_csv(file.path(data_dir, "ai_standards_itu_landscape.csv"),
                      show_col_types = FALSE)

cat("=== RAW DATA ===\n")
cat("Total standards:", nrow(standards), "\n\n")

# =========================================================================
# 1. Harmonize study group names
#    "ITU-T SG13" and "ITU-T SG 13" should be the same
# =========================================================================

standards <- standards %>%
  mutate(
    group_clean = str_replace(group, "ITU-T SG(\\d)", "ITU-T SG \\1")
  )

cat("Study group harmonization:\n")
standards %>%
  filter(group != group_clean) %>%
  count(group, group_clean) %>%
  print(n = 20)

# =========================================================================
# 2. Harmonize status field
#    "In force" vs "In Force" (case inconsistency)
# =========================================================================

standards <- standards %>%
  mutate(
    status_clean = case_when(
      str_to_lower(status) == "in force"                  ~ "In force",
      str_to_lower(status) == "published"                 ~ "Published",
      str_to_lower(status) == "under development/draft"   ~ "Draft",
      str_to_lower(status) == "pre-published"             ~ "Pre-published",
      # Superseded ISO/IEC drafts (AWI, CD, DIS, PWI, ...): dropped with
      # the drafts in section 8
      str_to_lower(status) == "obsolete"                  ~ "Obsolete",
      TRUE                                                ~ status
    )
  )

cat("\nStatus after harmonization:\n")
standards %>% count(status_clean, sort = TRUE) %>% print()

# =========================================================================
# 2b. Clean the titles of ITU-T focus group reports
#     12 have stray question marks in the ITU data ("Autonomous Netwo?rks?"),
#     one also a stray quotation mark, and one repeats its own title
# =========================================================================

standards <- standards %>%
  mutate(
    title = if_else(str_detect(standard_name, "^ITU-T FG"),
                    str_squish(str_remove_all(title, "\\?|\"$")), title),
    title = str_replace(title,
                        "^(Standardization gaps and roadmap for AI )+(?=and)",
                        "\\1")
  )

# =========================================================================
# 3. Handle missing/stub summaries
#    72 standards have summary = "-" (no text)
#    8 of those have usable application text — use that as fallback
# =========================================================================

standards <- standards %>%
  mutate(
    summary_clean = case_when(
      !is.na(summary) & summary != "-"                       ~ summary,
      !is.na(application) & application != "-"               ~ application,
      TRUE                                                   ~ NA_character_
    )
  )

cat("\nSummary recovery:\n")
cat("  Originally usable:", sum(!is.na(standards$summary) & standards$summary != "-"), "\n")
no_summary <- is.na(standards$summary) | standards$summary == "-"
recovered <- no_summary & !is.na(standards$summary_clean)
cat("  Recovered from application:", sum(recovered), "\n")
cat("  Still missing:", sum(is.na(standards$summary_clean)), "\n")

# =========================================================================
# 4. Build a combined text field for embedding
#    Title + summary (+ application if different from summary)
# =========================================================================

standards <- standards %>%
  mutate(
    text_for_embedding = case_when(
      !is.na(summary_clean) & !is.na(application) & application != "-" &
        summary_clean != application ~
        paste(title, summary_clean, application, sep = ". "),
      !is.na(summary_clean) ~
        paste(title, summary_clean, sep = ". "),
      TRUE ~ title
    ),
    text_quality = case_when(
      !is.na(summary_clean) & !is.na(application) & application != "-" &
        summary_clean != application ~ "full",
      !is.na(summary_clean)          ~ "summary_only",
      TRUE                           ~ "title_only"
    )
  )

cat("\nEmbedding text coverage:\n")
cat("  Has summary + application:", sum(!is.na(standards$summary_clean) &
    !is.na(standards$application) & standards$application != "-" &
    standards$summary_clean != standards$application), "\n")
cat("  Has summary only:", sum(!is.na(standards$summary_clean) &
    (is.na(standards$application) | standards$application == "-" |
     standards$summary_clean == standards$application)), "\n")
cat("  Title only:", sum(is.na(standards$summary_clean)), "\n")

# =========================================================================
# 5. Extract organization from group_clean
# =========================================================================

standards <- standards %>%
  mutate(
    organization = case_when(
      str_detect(group_clean, "^ITU-T")      ~ "ITU-T",
      str_detect(group_clean, "^ITU-R")      ~ "ITU-R",
      str_detect(group_clean, "^ISO|^JTC")   ~ "ISO/IEC",
      str_detect(group_clean, "^IEEE")        ~ "IEEE",
      str_detect(group_clean, "^TTA")         ~ "TTA",
      str_detect(group_clean, "^ETSI")        ~ "ETSI",
      str_detect(group_clean, "^FG-")         ~ "ITU-T",
      str_detect(group_clean, "^U4SSC")       ~ "U4SSC",
      str_detect(group_clean, "^IETF")        ~ "IETF",
      # Focus-group reports whose group is "FG ML5G" (no hyphen) or empty
      str_detect(standard_name, "^ITU-T")     ~ "ITU-T",
      TRUE                                    ~ "Other"
    )
  )

cat("\nOrganization breakdown:\n")
standards %>% count(organization, sort = TRUE) %>% print()

# =========================================================================
# 6. Extract publication year from standard_name
#    ITU-T "(MM/YYYY)" or "(YYYY)", IEEE "-YYYY" at the end, ISO/IEC
#    ":YYYY". For ITU-T the LAST date in the name is used, so an amendment
#    such as "M.3364 (2020) Amd. 1 (10/2025)" gets 2025, not 2020.
#    Published standards with no year in the name get a hand-coded year
#    (looked up 11 and 14 December 2026, see year_manual below).
# =========================================================================

# ETSI: date of the PDF in the etsi.org "deliver" directory listing of
# each version (upload date; the cover date was not checked).
# FG AN PoC part 1: creation date in the PDF's metadata (22 March 2023),
# https://www.itu.int/en/ITU-T/focusgroups/an/Documents/PoC.pdf
# IETF RFCs: month and year on https://www.rfc-editor.org/info/rfcNNNN
# (looked up 14 December 2026).
# ISO/IEC TS 42119-3: genorma.com, which mirrors ISO's stage codes
# (looked up 14 December 2026). ISO/IEC 24970, 42105, TR 18988 and
# TS 22443 were still "under publication" (stage 60.00) on that date, so
# they have no year and are dropped. Add them here once published.
# original_id is the number from ITU. It is used here and in the later scripts,
# because `id` is only the row number in one download.
year_manual <- tribble(
  ~original_id, ~year_manual,
  12486, 2025L,  # ETSI EN 304 223 V2.1.1  (12 Dec 2025)
  12489, 2025L,  # ETSI GR PDL 032 V1.1.1  (22 Apr 2025)
  12482, 2026L,  # ETSI GR ZSM 020 V1.1.1  (28 Jan 2026)
  12484, 2026L,  # ETSI GS ENI 005 V4.1.1  (15 Jan 2026)
  12906, 2025L,  # ETSI TR 103 910 V1.1.1  (14 Feb 2025)
  12490, 2025L,  # ETSI TR 104 027 V1.1.1  (31 Oct 2025)
  12483, 2026L,  # ETSI TR 104 159 V1.1.1  (15 Jan 2026)
  12485, 2026L,  # ETSI TS 104 008 V1.1.1  (7 Jan 2026)
  12488, 2025L,  # ETSI TS 104 224 V1.1.1  (4 Mar 2025)
  12753, 2026L,  # ETSI TS 104 275 V1.1.1  (29 Sep 2026)
  12073, 2023L,  # ITU-T FG AN specification - Part 1 (22 Mar 2023)
  12803, 2003L,  # IETF RFC 3629  (Nov 2003)
  12795, 2005L,  # IETF RFC 3986  (Jan 2005)
  12804, 2012L,  # IETF RFC 6585  (Apr 2012)
  12805, 2015L,  # IETF RFC 7662  (Oct 2015)
  12806, 2017L,  # IETF RFC 8037  (Jan 2017)
  12807, 2017L,  # IETF RFC 8259  (Dec 2017)
  12808, 2017L,  # IETF RFC 8288  (Oct 2017)
  12799, 2018L,  # IETF RFC 8414  (Jun 2018)
  12809, 2019L,  # IETF RFC 8615  (May 2019)
  12810, 2020L,  # IETF RFC 8693  (Jan 2020)
  12811, 2020L,  # IETF RFC 8705  (Feb 2020)
  12812, 2020L,  # IETF RFC 8707  (Feb 2020)
  12829, 2021L,  # IETF RFC 9000  (May 2021)
  12813, 2021L,  # IETF RFC 9068  (Oct 2021)
  12796, 2022L,  # IETF RFC 9110  (Jun 2022)
  12797, 2022L,  # IETF RFC 9111  (Jun 2022)
  12814, 2022L,  # IETF RFC 9113  (Jun 2022)
  12815, 2022L,  # IETF RFC 9207  (Mar 2022)
  12785, 2022L,  # IETF RFC 9309  (Sep 2022)
  12800, 2024L,  # IETF RFC 9421  (Feb 2024)
  12816, 2023L,  # IETF RFC 9449  (Sep 2023)
  12817, 2024L,  # IETF RFC 9530  (Feb 2024)
  12798, 2024L,  # IETF RFC 9651  (Sep 2024)
  12660, 2025L,  # IETF RFC 9700  (Jan 2025)
  12801, 2025L,  # IETF RFC 9728  (Apr 2025)
  12818, 2026L,  # IETF RFC 9846  (Jul 2026)
  12830, 2025L,  # IETF RFC 9901  (Nov 2025)
  12786, 2026L,  # IETF RFC 9969  (May 2026)
  12889, 2026L   # ISO/IEC TS 42119-3  (2 Dec 2026)
)

standards <- standards %>%
  mutate(
    year_from_name = as.integer(coalesce(
      stringi::stri_match_last_regex(standard_name,
                                     "\\((?:\\d{2}/)?(\\d{4})\\)")[, 2],
      str_match(standard_name, "-(\\d{4})$")[, 2],
      str_match(standard_name, ":(\\d{4})")[, 2]
    ))
  ) %>%
  left_join(year_manual, by = "original_id") %>%
  mutate(year = coalesce(year_from_name, year_manual)) %>%
  select(-year_from_name, -year_manual)

# ITU sometimes gives a standard a new number, and then the year is not found
not_found <- setdiff(year_manual$original_id, standards$original_id)
if (length(not_found) > 0) {
  warning("Hand-coded years for numbers not in the download: ",
          paste(not_found, collapse = ", "), ". Check if they have new numbers.")
}

cat("\nYear extracted:", sum(!is.na(standards$year)), "/", nrow(standards),
    "(", sum(standards$original_id %in% year_manual$original_id),
    "hand-coded )\n")
cat("Missing year by status:\n")
standards %>% filter(is.na(year)) %>% count(status_clean, sort = TRUE) %>% print()

# =========================================================================
# 7. Summary diagnostics
# =========================================================================

# Document class: normative documents need consensus or approval;
# informative ones (reports, supplements, other publications) do not.
# All types are kept; doc_class allows a normative-only check later.
standards <- standards %>%
  mutate(
    doc_class = case_when(
      type %in% c("International Standard/Recommendation",
                  "Technical specification")                ~ "normative",
      # IEEE 2842-2021 and 2986-2023: type "Other", but both are IEEE
      # Recommended Practices, which are otherwise listed as standards
      original_id %in% c(10563, 10624)                      ~ "normative",
      type %in% c("Technical report", "Supplement",
                  "Other publication", "Guide",
                  "Technical paper")                        ~ "informative",
      TRUE                                                  ~ NA_character_
    )
  )

cat("\n=== TYPE BREAKDOWN ===\n")
standards %>% count(doc_class, type, sort = TRUE) %>% print()

cat("\n=== TYPE x ORGANIZATION ===\n")
standards %>% count(organization, type, sort = TRUE) %>% print(n = 30)

# =========================================================================
# 8. Filter: exclude drafts (not yet published)
#    Pre-published standards count as published. Standards still without
#    a year after section 6 cannot enter a lag window and are dropped.
# =========================================================================

cat("\n=== FILTERING ===\n")
cat("Before filter:", nrow(standards), "\n")

standards <- standards %>%
  filter(!status_clean %in% c("Draft", "Obsolete"))

cat("After excluding drafts and obsolete drafts:", nrow(standards), "\n")

cat("\nPublished standards without a year (dropped):\n")
standards %>%
  filter(is.na(year)) %>%
  select(original_id, standard_name, status_clean, organization) %>%
  print(n = Inf)

standards <- standards %>%
  filter(!is.na(year))

cat("After excluding standards without a year:", nrow(standards), "\n")

# No title and no summary, so there is nothing to code or compare.
# In December 2026 only ITU-T L.1421 Amd. 1.
no_text <- (is.na(standards$title) | standards$title == "-") &
  is.na(standards$summary_clean)

cat("No title or summary (dropped):", standards$standard_name[no_text], "\n")

standards <- standards[!no_text, ]

# National bodies: only international and regional bodies are kept.
# TTA (Korea) is the only national body in the ITU Landscape download
# (CCSA, ATIS, TSDSI, ARIB and TTC do not appear). Its standards have no
# year and are already gone; the filter guards later downloads.
national_bodies <- c("TTA")

cat("National bodies (dropped):",
    sum(standards$organization %in% national_bodies), "\n")

standards <- standards %>%
  filter(!organization %in% national_bodies)

cat("After excluding national bodies:", nrow(standards), "\n")

# U4SSC: city case studies and guiding principles from a UN-led
# initiative, not standardisation content. Dropped for simplicity.
cat("U4SSC (dropped):", sum(standards$organization == "U4SSC"), "\n")

standards <- standards %>%
  filter(organization != "U4SSC")

cat("After excluding U4SSC:", nrow(standards), "\n")

cat("\n=== KEPT SET ===\n")
standards %>% count(organization, sort = TRUE) %>% print()
standards %>% count(status_clean, sort = TRUE) %>% print()
standards %>% count(doc_class, sort = TRUE) %>% print()
standards %>% count(doc_class, type, sort = TRUE) %>% print()
standards %>% count(text_quality, sort = TRUE) %>% print()

# --- Save cleaned version ---
out <- standards %>%
  select(id, original_id, standard_name, year, title, summary_clean, application,
         status_clean, type, doc_class, url, group_clean, organization, topics,
         text_for_embedding, text_quality)

write_csv(out, file.path(data_dir, "ai_standards_cleaned.csv"))
cat("\nSaved ai_standards_cleaned.csv\n")
