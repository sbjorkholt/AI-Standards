##############################################################################
# 03b: Give each patent family its domains (what the AI does) and fields (where
# it is used), and show which patent topics the AI standards do not cover
#
# Run after step 03a and step 02c. Change the groups in patent_groups.csv and
# their link to the standards in patent_standards_link.csv, not here.
#
# Saves
#   ai_patents_domains_fields.csv   one row per family
#   patent_topics_vs_standards.csv  one row per patent topic
##############################################################################

library(data.table)
library(here)

# Where the data is: the folder named in data_path.txt, or data/ in the project
data_dir <- if (file.exists(here("data_path.txt"))) {
  trimws(readLines(here("data_path.txt"), n = 1, warn = FALSE))
} else {
  here("data")
}
path <- function(file) file.path(data_dir, file)

period <- 2015:2022     # years used in the analysis and in the summaries
few_standards <- 5      # a topic with fewer standards than this is marked "few"

# --- Read the groups and the link -------------------------------------------
read_table <- function(file) {
  fread(path(file), colClasses = "character", na.strings = NULL,
        encoding = "UTF-8")
}
groups <- read_table("patent_groups.csv")
link   <- read_table("patent_standards_link.csv")

# Same groups in both files, and every code in the link is used by the standards
stopifnot(!anyDuplicated(groups$patent_group), !anyDuplicated(link$patent_group),
          setequal(paste(groups$kind, groups$patent_group),
                   paste(link$kind, link$patent_group)))
groups <- merge(groups, link, by = c("kind", "patent_group"), sort = FALSE)

standards <- fread(path("ai_standards_final.csv"), encoding = "UTF-8")
standards <- standards[compare_with_patents == TRUE]
count_standards <- function(kind, code) {
  col <- paste0(kind, c("_1", "_2"))
  sum(standards[[col[1]]] == code | standards[[col[2]]] == code)
}
groups[, n_standards := mapply(count_standards, kind, standards_code)]
groups[standards_code == "none", n_standards := 0L]
wrong <- groups[standards_code != "none" & n_standards == 0, patent_group]
if (length(wrong) > 0) {
  stop("No standards have the code these groups are linked to: ",
       paste(wrong, collapse = ", "))
}

# --- Read the patents -------------------------------------------------------
# One application represents each family; its title and abstract are used
text <- fread(path("ai_patents_patstat_wipo.csv"), encoding = "UTF-8",
              select = c("appln_id", "docdb_family_id", "family_filing_year",
                         "appln_title", "appln_abstract"))
text <- unique(text, by = "docdb_family_id")
families <- text[, .(docdb_family_id, family_filing_year)]
n <- nrow(families)

# Codes: all codes of that application, plus the AI-related codes of the rest of
# the family. Written without spaces, e.g. G06N3/08.
own <- fread(path("ai_patents_extra_vars.csv"),
             select = c("appln_id", "cpc_codes", "ipc_codes"))
own <- own[match(text$appln_id, appln_id)]
split_codes <- function(x) {
  parts <- strsplit(x, ";", fixed = TRUE)
  data.table(family = rep(seq_len(n), lengths(parts)), symbol = unlist(parts))
}
other <- fread(path("ai_patents_family_codes.csv"),
               select = c("docdb_family_id", "symbol"))
other <- other[, .(family = match(docdb_family_id, families$docdb_family_id),
                   symbol)]
other <- other[!is.na(family)]    # families from 2026 are not downloaded
codes <- rbind(split_codes(own$cpc_codes), split_codes(own$ipc_codes), other)
codes <- codes[!is.na(symbol) & symbol != ""]
rm(own, other)

symbols <- data.table(symbol = unique(codes$symbol))
symbols[, code := gsub("\\s", "", symbol)]
codes[, symbol := match(symbol, symbols$symbol)]
codes <- unique(codes)

# --- Find the families in each group ----------------------------------------
# A code belongs to a group if it starts with one of the group's codes and not
# with one of its exceptions. A few groups are also found by words.
starts_with_any <- function(x, prefixes) {
  prefixes <- trimws(strsplit(prefixes, ";", fixed = TRUE)[[1]])
  Reduce(`|`, lapply(prefixes[prefixes != ""], function(p) startsWith(x, p)),
         rep(FALSE, length(x)))
}
find_families <- function(codes_in, codes_out, words, words_in) {
  hit <- starts_with_any(symbols$code, codes_in) &
    !starts_with_any(symbols$code, codes_out)
  found <- rep(FALSE, n)
  found[codes$family[hit[codes$symbol]]] <- TRUE
  if (words != "") {
    found <- found | grepl(words, text$appln_title, ignore.case = TRUE, perl = TRUE)
    if (words_in == "title and abstract") {
      found <- found |
        grepl(words, text$appln_abstract, ignore.case = TRUE, perl = TRUE)
    }
  }
  which(found)
}
members <- Map(find_families, groups$codes, groups$except, groups$words,
               groups$words_in)
names(members) <- groups$patent_group
rm(text, codes)

# Broad groups (fallback = yes) only count when nothing more specific fits:
#   machine_learning  when the family has no other domain
#   other domains     when no other group with the same parent fits
#   fields            when the family has no other field
raw <- members
in_any <- function(which_groups) unique(unlist(raw[which_groups]))
for (g in groups[fallback == "yes", patent_group]) {
  this <- groups[patent_group == g]
  specific <- if (this$kind == "field") {
    groups[kind == "field" & fallback != "yes", patent_group]
  } else if (this$parent == "machine_learning") {
    groups[kind == "domain" & parent != "machine_learning", patent_group]
  } else {
    groups[kind == "domain" & parent == this$parent & fallback != "yes",
           patent_group]
  }
  members[[g]] <- setdiff(raw[[g]], in_any(specific))
}
rm(raw)
in_any <- function(which_groups) unique(unlist(members[which_groups]))

# --- One row per family -----------------------------------------------------
# patent_domains, patent_fields  all patent groups, separated by ;
# domain_...  share in each standards domain (domain_group in the standards).
#             Split equally, and the shares sum to 1
#   domain_no_standards  only has domains that no standards match
#   domain_unassigned    no domain found
# field_...   1 = in this standards field; a family can have several, or none
list_groups <- function(k) {
  g <- groups[kind == k, patent_group]
  long <- data.table(family = unlist(members[g]),
                     group = rep(g, lengths(members[g])))
  long <- long[, .(all = paste(group, collapse = "; ")), by = family]
  long$all[match(seq_len(n), long$family)]
}
out <- copy(families)
out[, patent_domains := list_groups("domain")]
out[, patent_fields := list_groups("field")]

in_standards_group <- function(k) {
  used <- sort(setdiff(unique(groups[kind == k, standards_group]), "none"))
  sapply(used, function(s) {
    seq_len(n) %in% in_any(groups[kind == k & standards_group == s, patent_group])
  })
}
domain <- in_standards_group("domain")
n_domains <- rowSums(domain)
for (d in colnames(domain)) {
  set(out, j = paste0("domain_", d),
      value = round(domain[, d] / pmax(n_domains, 1), 6))
}
out[, domain_no_standards := as.integer(n_domains == 0 & !is.na(patent_domains))]
out[, domain_unassigned := as.integer(is.na(patent_domains))]
field <- in_standards_group("field")
for (f in colnames(field)) {
  set(out, j = paste0("field_", f), value = as.integer(field[, f]))
}

domain_cols <- grep("^domain_", names(out), value = TRUE)
field_cols  <- grep("^field_", names(out), value = TRUE)
stopifnot(all(abs(rowSums(out[, ..domain_cols]) - 1) < 1e-4))
fwrite(out, path("ai_patents_domains_fields.csv"))
cat("Saved ai_patents_domains_fields.csv:", n, "families\n")

# --- Which patent topics do the AI standards not cover? ---------------------
# not covered     the topic has no matching standards (none in the link)
# loosely covered the closest standards are only a partial match
# few             fewer than `few_standards` standards match
# Standards are coded less finely than patents, so a topic can be "covered" by
# its broader standards domain without any standard on that exact topic.
in_period <- families$family_filing_year %in% period
n_period <- sum(in_period)
topics <- groups[, .(kind, patent_group, covers,
                     families = vapply(members, function(m) sum(in_period[m]), 0L),
                     standards_code, n_standards, match, note)]
topics[, pct_families := round(100 * families / n_period, 1)]
topics[, coverage := fcase(standards_code == "none", "not covered",
                           match == "partial", "loosely covered",
                           n_standards < few_standards, "few",
                           default = "covered")]
topics[, coverage := factor(coverage, c("not covered", "loosely covered", "few",
                                        "covered"))]
setorder(topics, kind, coverage, -families)
setcolorder(topics, c("kind", "patent_group", "covers", "coverage", "families",
                      "pct_families"))
fwrite(topics, path("patent_topics_vs_standards.csv"))

years <- paste0(min(period), "-", max(period))
cat("\n=== PATENT TOPICS AND THE", nrow(standards), "TECHNICAL AI STANDARDS ===\n")
cat("Families from ", years, ": ", n_period,
    ". A family can be in several topics.\n", sep = "")
for (level in setdiff(levels(topics$coverage), "covered")) {
  cat("\n", toupper(level), "\n", sep = "")
  print(topics[coverage == level,
               .(kind, patent_group, families, `%` = pct_families, n_standards)],
        row.names = FALSE)
}
pct <- function(x) paste0(round(100 * mean(x[in_period]), 1), "%")
for (k in c("domain", "field")) {
  none <- groups[kind == k & standards_code == "none", patent_group]
  rest <- groups[kind == k & standards_code != "none", patent_group]
  has_none <- seq_len(n) %in% in_any(none)
  has_rest <- seq_len(n) %in% in_any(rest)
  cat("\nFamilies in a ", k, " that is not covered: ", pct(has_none),
      " (", pct(has_none & !has_rest), " have no other ", k, "). No ", k,
      " found: ", pct(!has_none & !has_rest), "\n", sep = "")
}

# --- Check: share of families per domain and field --------------------------
shares <- function(d) {
  round(100 * colMeans(d[, c(..domain_cols, ..field_cols)]), 1)
}
cat("\nShare of families (%):\n")
print(cbind(all_years = shares(out), period = shares(out[in_period])))

# By country of the first-named applicant, if step 03a has been run
if (file.exists(path("ai_patents_with_country.csv"))) {
  country <- fread(path("ai_patents_with_country.csv"),
                   select = c("docdb_family_id", "applt_seq_nr",
                              "applicant_country_final"))
  setorder(country, docdb_family_id, applt_seq_nr)
  country <- unique(country, by = "docdb_family_id")
  country <- country$applicant_country_final[match(out$docdb_family_id,
                                                   country$docdb_family_id)]
  largest <- names(sort(table(country[in_period]), decreasing = TRUE))[1:12]
  cat("\nThe 12 largest countries, ", years, " (%):\n", sep = "")
  print(sapply(largest, function(x) shares(out[in_period & country %in% x])))
}
