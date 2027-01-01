##############################################################################
# 06: From patents to countries. Joins the similarities (step 05) with the
# countries and actors (step 03a) and the domains and fields (step 03b)
#
# Saves in data/country_level/
#   country_similarity.parquet  mean similarity per country, actor, year, window
#                               and domain, with robustness versions
#   country_patents.csv         AI patents per country, actor and year, with zeros
#   country_placebo.parquet     standards after against before the patents
#
# A family counts as its share for each country, actor and domain. So n_families
# can have decimals.
##############################################################################

library(data.table)
library(arrow)
library(here)

# --- Settings ---------------------------------------------------------------
years          <- 2015:2022
min_families   <- 10    # a country needs this many in a cell to be in the reference
min_in_period  <- 50    # countries with this many families are in the country list
# Main measure: sim_top5_separate, adjusted for patent office (made below as
# sim_top5_separate_office). The others are for robustness (see step 05)
measures       <- c("sim_top5_separate", "sim_top1_separate", "sim_top10_separate",
                    "sim_top5", "sim_top1", "sim_top10", "sim_top5_centered")
# These are also saved after taking away differences between patent offices
office_for     <- c("sim_top5_separate", "sim_top1_separate", "sim_top10_separate",
                    "sim_top5")
office_measures <- paste0(office_for, "_office")
measures       <- c(measures, office_measures)
# Also relative within domains
within_for     <- c("sim_top5_separate_office", "sim_top5_separate", "sim_top5",
                    "sim_top5_office")
min_office     <- 1000  # patent offices with fewer families are put together as "other"

# Where the data is: the folder named in data_path.txt, or data/ in the project
data_dir <- if (file.exists(here("data_path.txt"))) {
  trimws(readLines(here("data_path.txt"), n = 1, warn = FALSE))
} else {
  here("data")
}
path    <- function(...) file.path(data_dir, ...)
out_dir <- path("country_level")
dir.create(out_dir, showWarnings = FALSE)

# =============================================================================
# PART 1: Who owns each family, and what it is about
# =============================================================================

# One row per family x country x actor. na.strings: "NA" is also Namibia's code
owners <- fread(path("ai_patents_country_actor.csv"), na.strings = "")
owners <- owners[family_filing_year %in% years]
setnames(owners, "family_filing_year", "year")

# Add the two actors together as "both"
owners <- rbind(owners, owners[, .(actor = "both", share = sum(share)),
                               by = .(docdb_family_id, year, country)],
                use.names = TRUE)
stopifnot(!anyNA(owners),
          all(abs(owners[actor == "both", sum(share), docdb_family_id]$V1 - 1) < 1e-6))

n_country <- owners[actor == "both", .(n = uniqueN(docdb_family_id)), country]
country_list <- sort(n_country[n >= min_in_period, country])
cat(length(country_list), "of", nrow(n_country), "countries have at least",
    min_in_period, "families in", min(years), "to", max(years), "\n")

topics <- fread(path("ai_patents_domains_fields.csv"))
topics <- topics[docdb_family_id %in% owners$docdb_family_id]
domain_cols <- grep("^domain_", names(topics), value = TRUE)
field_cols  <- grep("^field_", names(topics), value = TRUE)
stopifnot(!anyDuplicated(topics$docdb_family_id),
          all(owners$docdb_family_id %in% topics$docdb_family_id),
          all(abs(rowSums(topics[, ..domain_cols]) - 1) < 1e-5))

# The domain columns are rounded shares: a family with several domains is split
# equally, so the exact share is 1 / number of domains.
# "all" = without domains
topics[, (domain_cols) := lapply(.SD, as.numeric), .SDcols = domain_cols]
domains <- melt(topics, id.vars = "docdb_family_id", measure.vars = domain_cols,
                variable.name = "domain", variable.factor = FALSE,
                value.name = "domain_share")[domain_share > 0]
domains[, domain := sub("^domain_", "", domain)]
domains[, domain_share := 1 / .N, by = docdb_family_id]
domains <- rbind(domains,
                 topics[, .(docdb_family_id, domain = "all", domain_share = 1)])

# The patent office that supplied the abstract. Each has its own way of writing
# them, which affects the similarity
patent_office <- unique(as.data.table(read_parquet(
  path("ai_patents_translated.parquet"),
  col_select = c("docdb_family_id", "appln_auth"))))
patent_office <- patent_office[docdb_family_id %in% owners$docdb_family_id]
stopifnot(!anyDuplicated(patent_office$docdb_family_id), !anyNA(patent_office),
          all(owners$docdb_family_id %in% patent_office$docdb_family_id))
patent_office[, n := .N, by = appln_auth]
patent_office[, office := fifelse(n >= min_office, appln_auth, "other")]
owners[patent_office, office := i.office, on = "docdb_family_id"]
cat("Patent offices:", sort(unique(owners$office)), "\n")

# One row per family x country x actor x domain, with the weight
weights <- merge(owners, domains, by = "docdb_family_id", allow.cartesian = TRUE)
weights[, w := share * domain_share]

# Patents used in the robustness checks
blocks  <- fread(path("ai_families_wipo2019.csv"),
                 select = c("docdb_family_id", "block1", "block2"))
offices <- fread(path("ai_patents_family_offices.csv"),
                 select = c("docdb_family_id", "has_wo", "has_ep", "n_offices"))
samples <- list(
  "main" = unique(owners$docdb_family_id),
  "without block 3 only" = blocks[block1 == 1 | block2 == 1, docdb_family_id],
  "international families" =
    offices[has_wo == 1 | has_ep == 1 | n_offices > 1, docdb_family_id])

# =============================================================================
# PART 2: Mean similarity per country, actor, year, window and domain
# =============================================================================

similarity <- open_dataset(path("similarity", "patent_similarity.parquet"))
versions <- as.data.table(dplyr::collect(dplyr::distinct(
  similarity, standards, window)))
setorder(versions, standards, window)

# Weighted mean and its standard error. n_effective is the number of families
# that would say as much if all had the same weight. The standard error covers
# the patents only, not that all of them are compared with the same few standards
summarise_cells <- function(cells, x, w, name) {
  s <- data.table(cell = cells, w = w, wx = w * x, wxx = w * x^2)[
    , .(sw = sum(w), sww = sum(w^2), swx = sum(wx), swxx = sum(wxx)), keyby = cell]
  s[, n_eff := sw^2 / sww]
  s[, mean := swx / sw]
  s[, se := fifelse(n_eff > 1.000001,
                    sqrt(pmax(swxx / sw - mean^2, 0) / (n_eff - 1)), NA_real_)]
  setnames(s[, .(cell, mean, se)], c("cell", name, paste0(name, "_se")))[]
}

# Differences between patent offices, for applicants from the same country in the
# same year (regression with country and office). Main sample, all domains.
# Returns the similarity after they are taken away
adjust_office <- function(sim, m) {
  d <- owners[actor == "both"]
  d[, x := sim[[m]][match(docdb_family_id, sim$docdb_family_id)]]
  d <- d[!is.na(x), .(w = sum(share), x = sum(share * x) / sum(share)),
         by = .(year, country, office)]
  if (nrow(d) == 0) return(sim[[m]])      # too few standards in all years
  effects <- d[, {
    b <- coef(lm(x ~ country + office, weights = w))
    offices <- sort(unique(office))
    e <- c(0, b[paste0("office", offices[-1])])
    if (anyNA(e)) stop("An office cannot be compared with the others in ", year)
    # Mean 0 over the patents, so the level of the similarity stays the same
    e <- e - sum(e[match(office, offices)] * w) / sum(w)
    .(office = offices, effect = unname(e))
  }, by = year]
  patents <- data.table(year = sim$year, office = patent_office$office[
    match(sim$docdb_family_id, patent_office$docdb_family_id)])
  adjusted <- sim[[m]] - effects[patents, on = c("year", "office")]$effect
  stopifnot(!anyNA(adjusted[!is.na(sim[[m]]) &
                              sim$docdb_family_id %in% owners$docdb_family_id]))
  adjusted
}

results <- list()
for (sample_name in names(samples)) {
  part <- weights[docdb_family_id %in% samples[[sample_name]]]
  part[, cell := .GRP, by = .(country, actor, year, domain)]
  part_fields <- as.matrix(topics[match(part$docdb_family_id, docdb_family_id),
                                  ..field_cols])
  cell_info <- NULL

  for (i in seq_len(nrow(versions))) {
    v <- versions[i]
    # One change at a time: the robustness samples use all technical standards
    if (sample_name != "main" && v$standards != "all technical") next

    sim <- as.data.table(dplyr::collect(dplyr::filter(
      similarity, standards == !!v$standards, window == !!v$window)))
    for (m in office_for) set(sim, j = paste0(m, "_office"), value = adjust_office(sim, m))
    row <- match(part$docdb_family_id, sim$docdb_family_id)
    has <- !is.na(row)      # families without an abstract have no similarity
    stopifnot(all(sim$year[row[has]] == part$year[has]))

    # The same for all windows: number of families, share in each field and share
    # from each patent office
    if (is.null(cell_info)) {
      first_has <- has
      cell_info <- part[has, .(n_families = sum(w), n_effective = sum(w)^2 / sum(w^2)),
                        keyby = .(cell, country, actor, year, domain)]
      field_sums <- rowsum(part_fields[has, ] * part$w[has], part$cell[has])
      stopifnot(identical(as.integer(rownames(field_sums)), cell_info$cell))
      cell_info <- cbind(cell_info, field_sums / cell_info$n_families)
      office_share <- dcast(part[has, .(w = sum(w)), by = .(cell, office)],
                            cell ~ paste0("office_", office), value.var = "w", fill = 0)
      stopifnot(identical(office_share$cell, cell_info$cell))
      cell_info <- cbind(cell_info, office_share[, !"cell"] / cell_info$n_families)
    }
    stopifnot(identical(has, first_has))

    out <- copy(cell_info)
    for (m in measures) {
      out <- merge(out, summarise_cells(part$cell[has], sim[[m]][row[has]],
                                        part$w[has], m), by = "cell")
    }
    out <- merge(out, unique(sim[, .(year, n_standards)]), by = "year")
    out[, `:=`(sample = sample_name, standards = v$standards, window = v$window)]
    results[[length(results) + 1]] <- out[, cell := NULL]
  }
  cat("Done:", sample_name, "\n")
}
panel <- rbindlist(results, use.names = TRUE, fill = TRUE)
office_cols <- sort(grep("^office_", names(panel), value = TRUE))
for (col in office_cols) set(panel, which(is.na(panel[[col]])), col, 0)

# Too few standards for the top 1, 5 or 10 gives an empty value
num <- names(panel)[vapply(panel, is.numeric, TRUE)]
for (col in num) set(panel, which(is.nan(panel[[col]])), col, NA)

# =============================================================================
# PART 3: Relative measure
# =============================================================================

# Country mean minus the unweighted mean of the countries in the same year,
# window and domain. The reference is the countries with enough families, firms
# and public research together, so both actors are compared with the same number
version <- c("sample", "standards", "window", "year", "domain")
reference <- panel[actor == "both" & n_families >= min_families,
                   c(.(n_countries_reference = .N), lapply(.SD, mean)),
                   by = version, .SDcols = measures]
setnames(reference, measures, paste0(measures, "_reference"))
panel <- merge(panel, reference, by = version, all.x = TRUE)
for (m in measures) {
  panel[, (paste0(m, "_relative")) := get(m) - get(paste0(m, "_reference"))]
  panel[, (paste0(m, "_reference")) := NULL]
}

# For "all": the relative measure within domains, averaged over the country's own
# domains. The difference from the overall relative measure is what comes from the
# domains the country works in
for (m in within_for) {
  within <- panel[domain != "all"]
  within[, x := get(paste0(m, "_relative"))]
  within <- within[!is.na(x), .(domain = "all", x = sum(n_families * x) / sum(n_families)),
                   by = .(sample, standards, window, year, country, actor)]
  setnames(within, "x", paste0(m, "_relative_within"))
  panel <- merge(panel, within, by = c(version, "country", "actor"), all.x = TRUE)
}

panel[, in_country_list := country %in% country_list]
first_cols <- c("sample", "standards", "window", "year", "domain", "country", "actor",
                "in_country_list", "n_families", "n_effective", "n_standards",
                "n_countries_reference")
setcolorder(panel, c(first_cols, sort(grep("^sim_", names(panel), value = TRUE)),
                     field_cols, office_cols))
setorderv(panel, c("sample", "standards", "window", "domain", "country", "actor", "year"))
stopifnot(!anyDuplicated(panel, by = c(version, "country", "actor")))
write_parquet(panel, file.path(out_dir, "country_similarity.parquet"))
cat("Saved country_similarity.parquet:", nrow(panel), "rows\n")

# =============================================================================
# PART 4: Patents per country, actor and year, with zeros
# =============================================================================

counts <- owners[country %in% country_list,
                 .(n_families = sum(share)), by = .(country, actor, year)]
counts <- merge(CJ(country = country_list, actor = unique(owners$actor), year = years),
                counts, by = c("country", "actor", "year"), all.x = TRUE)
counts[is.na(n_families), n_families := 0]
counts[, any_patents := as.integer(n_families > 0)]
fwrite(counts, file.path(out_dir, "country_patents.csv"))
cat("Saved country_patents.csv:", nrow(counts), "rows,",
    sum(counts$any_patents == 0), "without patents\n")

# =============================================================================
# PART 5: Placebo, standards after (forward) against before (backward)
# =============================================================================

# Not split by domain, since each patent is compared with itself. "_equal" = the
# same number of standards on both sides
placebo_data <- open_dataset(path("similarity", "patent_placebo.parquet"))
placebo_measures <- c("sim_top5_equal", "sim_top1_equal", "sim_top5", "sim_top1",
                      "sim_top5_separate_equal", "sim_top1_separate_equal",
                      "sim_top5_separate", "sim_top1_separate")
placebo_versions <- as.data.table(dplyr::collect(dplyr::distinct(
  placebo_data, organization, width)))
setorder(placebo_versions, organization, width)

placebo <- list()
for (i in seq_len(nrow(placebo_versions))) {
  v <- placebo_versions[i]
  p <- as.data.table(dplyr::collect(dplyr::filter(
    placebo_data, organization == !!v$organization, width == !!v$width)))
  p <- merge(p[direction == "forward"], p[direction == "backward"],
             by = c("docdb_family_id", "year"), suffixes = c("_forward", "_backward"))
  part <- merge(owners, p, by = c("docdb_family_id", "year"))
  part[, cell := .GRP, by = .(country, actor, year)]
  out <- part[, .(n_families = sum(share), n_effective = sum(share)^2 / sum(share^2),
                  n_standards_forward = n_standards_forward[1],
                  n_standards_backward = n_standards_backward[1]),
              keyby = .(cell, country, actor, year)]
  for (m in placebo_measures) {
    forward  <- part[[paste0(m, "_forward")]]
    backward <- part[[paste0(m, "_backward")]]
    out <- merge(out, summarise_cells(part$cell, forward, part$share,
                                      paste0(m, "_forward"))[, 1:2], by = "cell")
    out <- merge(out, summarise_cells(part$cell, backward, part$share,
                                      paste0(m, "_backward"))[, 1:2], by = "cell")
    out <- merge(out, summarise_cells(part$cell, forward - backward, part$share,
                                      paste0(m, "_difference")), by = "cell")
  }
  out[, `:=`(organization = v$organization, width = v$width, cell = NULL)]
  placebo[[i]] <- out
}
placebo <- rbindlist(placebo, use.names = TRUE)
num <- names(placebo)[vapply(placebo, is.numeric, TRUE)]
for (col in num) set(placebo, which(is.nan(placebo[[col]])), col, NA)
placebo[, in_country_list := country %in% country_list]
setcolorder(placebo, c("organization", "width", "year", "country", "actor",
                       "in_country_list"))
write_parquet(placebo, file.path(out_dir, "country_placebo.parquet"))
cat("Saved country_placebo.parquet:", nrow(placebo), "rows\n")

# =============================================================================
# PART 6: A first look
# =============================================================================

# Mean over the years of the relative measure, countries with enough patents
# in every year
look <- panel[sample == "main" & standards == "all technical" & window == "lag1" &
                domain == "all" & actor == "both" & n_families >= min_families]
look <- look[, .(n_years = .N, families = round(sum(n_families)),
                 main = round(mean(sim_top5_separate_office_relative), 4),
                 not_adjusted = round(mean(sim_top5_separate_relative), 4),
                 raw = round(mean(sim_top5_relative), 4),
                 raw_office = round(mean(sim_top5_office_relative), 4)),
             by = country][n_years == length(years)][order(-main)]
cat("\nRelative similarity, lag 1, mean of", length(years), "years:\n")
print(look[, !"n_years"], nrows = 100)
