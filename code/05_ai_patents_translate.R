##############################################################################
# 05_ai_patents_translate.R
# Translate non-English patent titles and abstracts to English (Azure
# Translator) and save the main file with English text as parquet.
#
# What is translated
#   Each title and each abstract by its OWN language (appln_title_lg,
#   appln_abstract_lg): anything not English. Texts with no language code
#   are left as they are.
#   Order: texts of patents with priority year (earliest_filing_year)
#   first_from_year or later are sent first, then the rest. A text shared by
#   several applications counts with the earliest of their years.
#
# Safe to stop and restart at any time
#   All progress is on disk in data/translations/: every batch that
#   Azure returns is saved at once as its own parquet file (written under a
#   temporary name, then renamed, so a stop never leaves a broken file).
#   Each file holds the ORIGINAL text next to the translation, so a text that
#   is already translated is never sent again, whatever its appln_id; the
#   translations carry over to new downloads of the data. Nothing is saved
#   for a failed request. Stopping during a request loses at most that one
#   batch (<= batch_chars characters), which is sent again next run.
#
# Keys and costs
#   Keys come from AZURE_TRANSLATE_KEY, _KEY2, _KEY3, _KEY4 (regions from
#   AZURE_TRANSLATE_REGION...). Every batch file records which key (by its
#   number 1-4) sent it, how many characters and in which month, so after a
#   restart the script knows how much of each key's monthly quota is used.
#   A key is not used past monthly_limit_per_key characters in a calendar
#   month (the free tier is 2 million). Keep the keys in the same order in
#   .Renviron, or the record no longer matches the key.
#   Speed: each key sends at most chars_per_minute characters a minute
#   (counted over the last 60 seconds); the script uses the next key or waits
#   when a key is at that pace. A key Azure finds too fast anyway (HTTP 429)
#   is paused for a minute and the next key is tried.
#   A key Azure rejects (401/403, e.g. quota used up) is skipped for the rest
#   of the run; any other failure stops the run.
#
# First run
#   Seeds the folder with the translations that worked in the November 2026
#   run (patent_translate_patstat/*.rds, source text from
#   ai_patents_patstat_wipo_old.csv). Its empty files from failed requests
#   are ignored. The old folder is not changed.
#
# Output
#   data/ai_patents_translated.parquet: the main file (one row per
#   applicant, as from step 03) plus title_final, abstract_final,
#   title_translated, abstract_translated. Written every run from whatever is
#   translated so far; untranslated non-English text is kept in its original
#   language and counted in the report.
#
# Needs the arrow package: install.packages("arrow")
##############################################################################

library(httr2)
library(dplyr)
library(readr)
library(arrow)
library(here)

# --- Settings ---------------------------------------------------------------
dry_run               <- FALSE   # TRUE: count and seed only, no Azure requests
monthly_limit_per_key <- 2e6     # characters per key per calendar month
batch_chars           <- 10000   # per request (Azure max 50,000, but see below)
batch_items           <- 50      # texts per request
chars_per_minute      <- 30000   # per key. The free tier allows 2M characters
                                 # per hour, enforced at about 33,300 per minute;
                                 # a request above that is refused (HTTP 429)
max_429_per_batch     <- 8       # stop if one batch is refused this often
first_from_year       <- 2015    # texts with priority year (earliest_filing_year)
                                 # from this year on are translated first

# Where the data is: the folder named in data_path.txt, or data/ in the project
data_dir <- if (file.exists(here("data_path.txt"))) {
  trimws(readLines(here("data_path.txt"), n = 1, warn = FALSE))
} else {
  here("data")
}
tr_dir   <- file.path(data_dir, "translations")
out_path <- file.path(data_dir, "ai_patents_translated.parquet")
dir.create(tr_dir, showWarnings = FALSE, recursive = TRUE)

# Write a parquet file under a temporary name, then rename it into place
write_parquet_safely <- function(df, path) {
  tmp <- paste0(path, ".tmp")
  write_parquet(df, tmp, compression = "zstd")
  if (file.exists(path)) file.remove(path)
  if (!file.rename(tmp, path)) stop("Could not rename ", tmp, " to ", path)
}

empty_batch <- function() tibble(
  field = character(), source_lang = character(), source_text = character(),
  text_en = character(), appln_id = double(), key_nr = integer(),
  n_chars = double(), month = character(), translated_at = character())

read_translations <- function() {
  files <- list.files(tr_dir, pattern = "\\.parquet$", full.names = TRUE)
  if (length(files) == 0) return(empty_batch())
  bind_rows(lapply(files, read_parquet))
}

# =============================================================================
# PART 1: Load patents and list the texts that need translation
# =============================================================================

patents <- read_csv(file.path(data_dir, "ai_patents_patstat_wipo.csv"),
                    col_types = cols(appln_kind = col_character(),
                                     appln_nr = col_character()),
                    show_col_types = FALSE)
reps <- patents %>% distinct(appln_id, .keep_all = TRUE)
cat("Applications (one per family):", nrow(reps), "\n")

needed <- bind_rows(
  reps %>% transmute(appln_id, earliest_filing_year, field = "title",
                     source_lang = appln_title_lg, source_text = appln_title),
  reps %>% transmute(appln_id, earliest_filing_year, field = "abstract",
                     source_lang = appln_abstract_lg, source_text = appln_abstract)
) %>%
  filter(!is.na(source_text), source_text != "",
         !is.na(source_lang), source_lang != "en")

# =============================================================================
# PART 2: Seed with the November 2026 translations (first run only)
# =============================================================================

seed_path <- file.path(tr_dir, "batch_00000000_seed_2026-11.parquet")
old_dir   <- file.path(data_dir, "patent_translate_patstat")
old_main  <- file.path(data_dir, "ai_patents_patstat_wipo_old.csv")

if (!file.exists(seed_path) && dir.exists(old_dir) && file.exists(old_main)) {
  cat("\nSeeding with the November 2026 translations...\n")
  old <- bind_rows(lapply(list.files(old_dir, pattern = "\\.rds$",
                                     full.names = TRUE), readRDS))
  src <- read_csv(old_main, col_select = c(appln_id, appln_title, appln_abstract),
                  show_col_types = FALSE) %>%
    distinct(appln_id, .keep_all = TRUE)
  old <- old %>% inner_join(src, by = "appln_id")
  seed <- bind_rows(
    old %>% transmute(field = "title", source_lang, source_text = appln_title,
                      text_en = title_en, appln_id),
    old %>% transmute(field = "abstract", source_lang, source_text = appln_abstract,
                      text_en = abstract_en, appln_id)
  ) %>%
    filter(!is.na(text_en), text_en != "", !is.na(source_text), source_text != "") %>%
    distinct(field, source_text, .keep_all = TRUE) %>%
    mutate(key_nr = NA_integer_, n_chars = 0,   # not counted against this month
           month = "2026-11", translated_at = "2026-11 (old run)")
  write_parquet_safely(seed, seed_path)
  cat("  Saved", nrow(seed), "old translations (titles and abstracts)\n")
}

# =============================================================================
# PART 3: What is left to translate
# =============================================================================

done <- read_translations()
# A text used by several applications gets the earliest of their priority years
todo <- needed %>%
  anti_join(done %>% select(field, source_text), by = c("field", "source_text")) %>%
  group_by(field, source_text) %>%
  mutate(year = suppressWarnings(min(earliest_filing_year, na.rm = TRUE))) %>%
  ungroup() %>%
  mutate(year = ifelse(is.finite(year), year, NA),
         first = !is.na(year) & year >= first_from_year) %>%
  distinct(field, source_text, .keep_all = TRUE)

cat("\n=== TRANSLATION OVERVIEW ===\n")
overview <- needed %>%
  mutate(is_left = paste(field, source_text) %in% paste(todo$field, todo$source_text)) %>%
  group_by(field) %>%
  summarise(needed = n(), done = sum(!is_left), left = sum(is_left), .groups = "drop")
print(overview)
cat("Characters left:", format(sum(nchar(todo$source_text)), big.mark = ","), "\n")
cat(sprintf("  of which priority year %d or later (sent first): %s\n", first_from_year,
            format(sum(nchar(todo$source_text[todo$first])), big.mark = ",")))
cat("Left by language:\n")
print(todo %>% count(source_lang, sort = TRUE), n = 15)

# =============================================================================
# PART 4: Translate in batches
# =============================================================================

key_envs    <- c("AZURE_TRANSLATE_KEY", "AZURE_TRANSLATE_KEY2",
                 "AZURE_TRANSLATE_KEY3", "AZURE_TRANSLATE_KEY4")
region_envs <- c("AZURE_TRANSLATE_REGION", "AZURE_TRANSLATE_REGION2",
                 "AZURE_TRANSLATE_REGION3", "AZURE_TRANSLATE_REGION4")
keys    <- vapply(key_envs, Sys.getenv, "", USE.NAMES = FALSE)
regions <- vapply(region_envs, Sys.getenv, "", USE.NAMES = FALSE)
regions[regions == ""] <- "norwayeast"
usable  <- keys != ""          # keys not set are never used
this_month <- format(Sys.Date(), "%Y-%m")

used_this_month <- function(done) {
  u <- done %>% filter(month == this_month, !is.na(key_nr)) %>%
    group_by(key_nr) %>% summarise(n = sum(n_chars), .groups = "drop")
  out <- rep(0, length(keys)); out[u$key_nr] <- u$n; out
}

# PATSTAT language code -> Azure language code, where they differ
azure_lang <- function(lg) {
  map <- c(zh = "zh-Hans", no = "nb")
  ifelse(lg %in% names(map), map[lg], lg)
}

send_batch <- function(texts, from, key, region) {
  q <- list(`api-version` = "3.0", to = "en")
  if (!is.na(from)) q$from <- from
  request("https://api.cognitive.microsofttranslator.com/translate") |>
    req_url_query(!!!q) |>
    req_headers(`Ocp-Apim-Subscription-Key` = key,
                `Ocp-Apim-Subscription-Region` = region) |>
    req_body_json(lapply(texts, function(t) list(Text = t))) |>
    req_retry(max_tries = 4,               # server hiccups only; 429 is
              is_transient = \(r) resp_status(r) %in% c(500, 502, 503),
              backoff = \(i) 15 * i) |>       # handled in the loop below
    req_error(is_error = \(r) FALSE) |>
    req_perform()
}

# Group texts of one field and language into batches
make_batches <- function(n_chars) {
  b <- integer(length(n_chars)); cur <- 1L; acc <- 0; k <- 0L
  for (i in seq_along(n_chars)) {
    if (k > 0 && (k >= batch_items || acc + n_chars[i] > batch_chars)) {
      cur <- cur + 1L; acc <- 0; k <- 0L
    }
    b[i] <- cur; acc <- acc + n_chars[i]; k <- k + 1L
  }
  b
}

if (nrow(todo) == 0) {
  cat("\nNothing left to translate.\n")
} else if (dry_run) {
  cat("\nDry run: no requests sent.\n")
} else if (!any(usable)) {
  cat("\nNo AZURE_TRANSLATE_KEY set: skipping translation.\n")
} else {
  # Priority year first_from_year and later goes first; batches keep one field
  # and one language each (Azure is told the source language per request)
  todo <- todo %>%
    arrange(desc(first), field, source_lang) %>%
    group_by(first, field, source_lang) %>%
    mutate(batch = make_batches(nchar(source_text))) %>%
    ungroup() %>%
    mutate(batch = paste(first, field, source_lang, batch))
  batches <- unique(todo$batch)

  used       <- used_this_month(done)
  rejected   <- rep(FALSE, length(keys))
  cool_until <- rep(Sys.time() - 1, length(keys))   # paused after a 429
  sent_run   <- 0
  stop_reason <- NULL
  cat(sprintf("\nKeys set: %s | used this month: %s\n",
              paste(which(usable), collapse = ", "),
              paste(format(used[usable], big.mark = ","), collapse = " / ")))

  # Characters each key sent, with the time, for the per-minute pacing.
  # Starts from batches saved in the last minute (e.g. just before a restart).
  recent <- done %>%
    filter(!is.na(key_nr)) %>%
    mutate(at = as.POSIXct(translated_at, format = "%Y-%m-%d %H:%M:%S")) %>%
    filter(!is.na(at), at > Sys.time() - 60) %>%
    group_by(key_nr, at) %>%
    summarise(n = sum(n_chars), .groups = "drop") %>%
    transmute(key = key_nr, at, n)
  last_minute <- function(k) sum(recent$n[recent$key == k & recent$at > Sys.time() - 60])

  for (bi in seq_along(batches)) {
    rows <- todo[todo$batch == batches[bi], ]
    n <- sum(nchar(rows$source_text))
    from <- azure_lang(rows$source_lang[1])
    n429 <- 0

    repeat {
      month_ok <- which(usable & !rejected & used + n <= monthly_limit_per_key)
      if (length(month_ok) == 0) {
        stop_reason <- "every key has reached its monthly limit or was rejected"
        break
      }
      # Keys free to send now: not paused, and within the per-minute pace
      # (a single batch larger than the pace may go on its own)
      pace_ok <- vapply(month_ok, function(k) {
        lm <- last_minute(k)
        lm == 0 || lm + n <= chars_per_minute
      }, logical(1))
      ready <- month_ok[pace_ok & cool_until[month_ok] <= Sys.time()]
      if (length(ready) == 0) {
        Sys.sleep(5)          # all keys at their pace: wait and look again
        next
      }
      k <- ready[1]
      resp <- tryCatch(send_batch(rows$source_text, from, keys[k], regions[k]),
                       error = function(e) e)
      if (inherits(resp, "error")) {
        stop_reason <- paste("request failed:", conditionMessage(resp))
        break
      }
      st <- resp_status(resp)
      if (st == 200) break
      if (st == 429) {
        n429 <- n429 + 1
        message(sprintf("Key %d too fast for Azure (HTTP 429): paused for a minute", k))
        cool_until[k] <- Sys.time() + 60
        if (n429 >= max_429_per_batch) {
          stop_reason <- sprintf("HTTP 429 %d times for one batch: %s", n429,
                                 substr(resp_body_string(resp), 1, 200))
          break
        }
        next
      }
      if (st %in% c(401, 403)) {
        message(sprintf("Key %d rejected (HTTP %d): %s", k, st,
                        substr(resp_body_string(resp), 1, 200)))
        rejected[k] <- TRUE
        next
      }
      if (st == 400 && !is.na(from)) {   # language code Azure does not know:
        from <- NA                       # let Azure detect the language
        next
      }
      stop_reason <- sprintf("HTTP %d: %s", st, substr(resp_body_string(resp), 1, 300))
      break
    }
    if (!is.null(stop_reason)) break

    en <- vapply(resp_body_json(resp), function(r) {
      t <- r$translations[[1]]$text
      if (is.null(t)) NA_character_ else t
    }, "")
    if (length(en) != nrow(rows) || any(is.na(en) | en == "")) {
      stop_reason <- "Azure returned an incomplete batch"
      break
    }

    batch_out <- rows %>%
      transmute(field, source_lang, source_text, text_en = en, appln_id,
                key_nr = k, n_chars = nchar(source_text), month = this_month,
                translated_at = format(Sys.time(), "%Y-%m-%d %H:%M:%S"))
    write_parquet_safely(batch_out, file.path(tr_dir, sprintf(
      "batch_%s_%04d.parquet", format(Sys.time(), "%Y%m%d%H%M%S"), bi)))

    used[k] <- used[k] + n
    recent <- bind_rows(recent, tibble(key = k, at = Sys.time(), n = n))
    sent_run <- sent_run + n
    if (bi %% 20 == 0 || bi == length(batches))
      message(sprintf("Batch %d/%d | key %d | sent this run: %s chars | used this month: %s",
                      bi, length(batches), k, format(sent_run, big.mark = ","),
                      paste(format(used[usable], big.mark = ","), collapse = " / ")))
  }

  cat(sprintf("\nSent this run: %s characters\n", format(sent_run, big.mark = ",")))
  if (!is.null(stop_reason)) {
    cat("Stopped:", stop_reason, "\n")
    cat("Everything translated so far is saved; run again to continue.\n")
  }
}

# =============================================================================
# PART 5: Main file with English text, saved as parquet
# =============================================================================

cat("\n=== ASSEMBLING ===\n")
tr <- read_translations() %>%
  distinct(field, source_text, .keep_all = TRUE) %>%
  select(field, source_text, text_en)

en_title <- needed %>% filter(field == "title") %>%
  inner_join(tr, by = c("field", "source_text")) %>%
  select(appln_id, title_en = text_en)
en_abs <- needed %>% filter(field == "abstract") %>%
  inner_join(tr, by = c("field", "source_text")) %>%
  select(appln_id, abstract_en = text_en)

patents_out <- patents %>%
  left_join(en_title, by = "appln_id") %>%
  left_join(en_abs, by = "appln_id") %>%
  mutate(title_translated    = !is.na(title_en),
         abstract_translated = !is.na(abstract_en),
         title_final    = coalesce(title_en, appln_title),
         abstract_final = coalesce(abstract_en, appln_abstract)) %>%
  select(-title_en, -abstract_en)
stopifnot(nrow(patents_out) == nrow(patents))

left <- needed %>%
  anti_join(bind_rows(en_title %>% transmute(appln_id, field = "title"),
                      en_abs %>% transmute(appln_id, field = "abstract")),
            by = c("appln_id", "field"))
cat("Titles translated:   ", nrow(en_title), "of", sum(needed$field == "title"), "\n")
cat("Abstracts translated:", nrow(en_abs), "of", sum(needed$field == "abstract"), "\n")
if (nrow(left) > 0) {
  cat("NOT YET TRANSLATED (kept in the original language):\n")
  print(left %>% count(field, source_lang, sort = TRUE), n = 15)
}

write_parquet_safely(patents_out, out_path)
cat("\nSaved", out_path, sprintf("(%.0f MB)\n", file.size(out_path) / 1e6))
