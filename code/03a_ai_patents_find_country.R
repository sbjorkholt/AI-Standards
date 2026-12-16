##############################################################################
# 03a: Fill in missing applicant countries, and share each patent family between
# countries and actors (firms and public research). For the countries, the first
# source that has one is used:
#   0. the same applicant on another application in the family
#   1. the applicant's name
#   2. the inventor's country
#   3. the most common applicant country in the family
#   4. the most common inventor country in the family
#   5. the patent office
#
# Needs ai_patents_patstat_wipo.csv and ai_patents_family_country.csv (step 03)
# Saves ai_patents_with_country.csv
#       ai_patents_country_actor.csv   one row per family, country and actor
#       ai_countries_actors.csv        families per country, and how many are lost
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

patents <- read_csv(file.path(data_dir, "ai_patents_patstat_wipo.csv"),
                    show_col_types = FALSE)

family_path <- file.path(data_dir, "ai_patents_family_country.csv")
has_family_country <- file.exists(family_path)
if (has_family_country) {
  family_country <- read_csv(family_path, show_col_types = FALSE,
                             col_types = cols(.default = col_character(),
                                              appln_id = col_double(),
                                              applt_seq_nr = col_double(),
                                              person_id = col_double()))
  n_before <- nrow(patents)
  patents <- patents %>%
    left_join(family_country, by = c("appln_id", "applt_seq_nr", "person_id"))
  stopifnot(nrow(patents) == n_before)
}

# Fill missing countries from `value`, recording `method`
fill_country <- function(df, value, method) {
  use <- df$country_missing & !is.na(value) & value != ""
  df$imputed_country[use] <- value[use]
  df$imputation_method[use] <- method
  df$country_missing <- df$country_missing & !use
  cat(sprintf("After %-28s still missing = %d\n", paste0(method, ":"),
              sum(df$country_missing)))
  df
}

cat("=== MISSING COUNTRY DIAGNOSIS ===\n")
cat("Total rows:", nrow(patents), "\n")
cat("Unique patents:", n_distinct(patents$appln_id), "\n")
cat("Missing applicant_country:",
    sum(is.na(patents$applicant_country) | patents$applicant_country == ""),
    sprintf("(%.1f%%)\n",
            100 * mean(is.na(patents$applicant_country) | patents$applicant_country == "")))

has_inventor_country <- "inventor_country" %in% names(patents)
cat("inventor_country column present:", has_inventor_country, "\n\n")

# --- Flag rows that need imputation ---
patents <- patents %>%
  mutate(
    country_missing = is.na(applicant_country) | applicant_country == "",
    imputed_country = NA_character_,
    imputation_method = NA_character_
  )

# =========================================================================
# STEP 0: Same applicant, with a country, elsewhere in the family
# =========================================================================

if (has_family_country) {
  patents <- fill_country(patents, patents$same_applicant_country,
                          "family_same_applicant")
} else {
  cat("Skipping family steps: ai_patents_family_country.csv not found.\n")
  cat("  Run PART 8 of 03_ai_patents_patstat_wipo on TIP first.\n\n")
}

# =========================================================================
# STEP 1: Name-based rules (adapted from classify_country_residence.R)
# Uses applicant_name / applicant_std_name from PATSTAT
# =========================================================================

patents <- patents %>%
  mutate(
    name_upper = toupper(coalesce(applicant_std_name, applicant_name)),

    country_from_name = case_when(
      !country_missing ~ NA_character_,

      # --- Explicit country / city references ---
      str_detect(name_upper, "\\bCHINESE\\b|\\bCHINA\\b|\\bBEIJING\\b|\\bSHANGHAI\\b|\\bSHENZHEN\\b|\\bGUANGZHOU\\b|\\bHANGZHOU\\b|\\bNANJING\\b|\\bWUHAN\\b|\\bCHENGDU\\b|\\bTIANJIN\\b|\\bXIAN\\b|\\bCHONGQING\\b|\\bHARBIN\\b|\\bJILIN\\b|\\bFUZHOU\\b|\\bXIAMEN\\b|\\bKUNMING\\b|\\bZHEJIANG\\b|\\bJIANGSU\\b|\\bGUANGDONG\\b|\\bSICHUAN\\b|\\bHUBEI\\b|\\bHUNAN\\b|\\bHEBEI\\b|\\bHENAN\\b|\\bSHAANXI\\b|\\bSHANDONG\\b|\\bFUJIAN\\b|\\bANHUI\\b|\\bLIAONING\\b|\\bHEILONGJIANG\\b|\\bYUNNAN\\b|\\bGUIZHOU\\b|\\bGANSU\\b|\\bQINGHAI\\b") ~ "CN",
      str_detect(name_upper, "\\bKOREA[N]?\\b|\\bSEOUL\\b|\\bBUSAN\\b|\\bDAEJEON\\b|\\bDAEGU\\b|\\bINCHEON\\b|\\bGWANGJU\\b") ~ "KR",
      str_detect(name_upper, "\\bJAPAN[ESE]*\\b|\\bTOKYO\\b|\\bOSAKA\\b|\\bNAGOYA\\b|\\bKYOTO\\b|\\bYOKOHAMA\\b|\\bKOBE\\b|\\bSAPPORO\\b|\\bFUKUOKA\\b") ~ "JP",
      str_detect(name_upper, "\\bINDIA[N]*\\b|\\bMUMBAI\\b|\\bDELHI\\b|\\bBANGALORE\\b|\\bBENGALURU\\b|\\bHYDERABAD\\b|\\bCHENNAI\\b|\\bPUNE\\b|\\bKOLKATA\\b") ~ "IN",
      str_detect(name_upper, "\\bISRAEL[I]*\\b|\\bTEL AVIV\\b|\\bJERUSALEM\\b|\\bHAIFA\\b") ~ "IL",
      str_detect(name_upper, "\\bIRAN[I]*\\b|\\bTEHRAN\\b") ~ "IR",
      str_detect(name_upper, "\\bTURK(EY|ISH|IYE)\\b|\\bANKARA\\b|\\bISTANBUL\\b") ~ "TR",
      str_detect(name_upper, "\\bRUSSIA[N]*\\b|\\bMOSCOW\\b|\\bMOSKVA\\b|\\bSAINT PETERSBURG\\b") ~ "RU",
      str_detect(name_upper, "\\bBRAZIL[IAN]*\\b|\\bSAO PAULO\\b|\\bRIO DE JANEIRO\\b") ~ "BR",
      str_detect(name_upper, "\\bCANAD[IAN]*\\b|\\bTORONTO\\b|\\bMONTREAL\\b|\\bVANCOUVER\\b|\\bOTTAWA\\b") ~ "CA",
      str_detect(name_upper, "\\bAUSTRALIA[N]*\\b|\\bSYDNEY\\b|\\bMELBOURNE\\b|\\bBRISBANE\\b") ~ "AU",
      str_detect(name_upper, "\\bSINGAPORE\\b") ~ "SG",
      str_detect(name_upper, "\\bTAIWAN[ESE]*\\b|\\bTAIPEI\\b|\\bTAICHUNG\\b|\\bKAOHSIUNG\\b") ~ "TW",
      str_detect(name_upper, "\\bSWISS\\b|\\bSWITZERLAND\\b|\\bZURICH\\b|\\bGENEVA\\b|\\bBASEL\\b|\\bLAUSANNE\\b") ~ "CH",
      str_detect(name_upper, "\\bITAL(Y|IAN)\\b|\\bMILAN[O]*\\b|\\bROM[AE]\\b|\\bTURIN[O]*\\b|\\bBOLOGNA\\b") ~ "IT",
      str_detect(name_upper, "\\bSPAIN\\b|\\bSPANISH\\b|\\bMADRID\\b|\\bBARCELONA\\b") ~ "ES",
      str_detect(name_upper, "\\bNORWAY\\b|\\bNORWEGIAN\\b|\\bOSLO\\b|\\bBERGEN\\b|\\bTRONDHEIM\\b|\\bSTAVANGER\\b") ~ "NO",
      str_detect(name_upper, "\\bSWEDEN\\b|\\bSWEDISH\\b|\\bSTOCKHOLM\\b|\\bGOTHENBURG\\b") ~ "SE",
      str_detect(name_upper, "\\bFINLAND\\b|\\bFINNISH\\b|\\bHELSINKI\\b") ~ "FI",
      str_detect(name_upper, "\\bNETHERLANDS\\b|\\bDUTCH\\b|\\bAMSTERDAM\\b|\\bROTTERDAM\\b|\\bEINDHOVEN\\b") ~ "NL",
      str_detect(name_upper, "\\bBELGI(UM|AN|QUE)\\b|\\bBRUSSELS\\b|\\bBRUXELLES\\b") ~ "BE",
      str_detect(name_upper, "\\bDENMARK\\b|\\bDANISH\\b|\\bCOPENHAGEN\\b") ~ "DK",
      str_detect(name_upper, "\\bPOLAND\\b|\\bPOLISH\\b|\\bWARSAW\\b|\\bKRAKOW\\b") ~ "PL",
      str_detect(name_upper, "\\bAUSTRIA[N]*\\b|\\bVIENNA\\b|\\bWIEN\\b|\\bGRAZ\\b") ~ "AT",
      str_detect(name_upper, "\\bHONG KONG\\b") ~ "HK",

      # --- Known companies (top AI patent filers) ---
      # Whole words only: a bare "INTEL" also matches "INTELLIGENT", "AUDI"
      # matches "AUDIO", "CANON" matches "CANONICAL"
      str_detect(name_upper, "HUAWEI|\\bZTE\\b|\\bOPPO\\b|\\bVIVO\\b|\\bXIAOMI\\b|\\bBAIDU\\b|\\bALIBABA\\b|\\bTENCENT\\b|\\bBYD\\b|\\bLENOVO\\b|\\bHAIER\\b|\\bMIDEA\\b|\\bGREE\\b|\\bCATL\\b|\\bDJI\\b|\\bHIKVISION\\b|\\bDAHUA\\b|\\bBOE\\b|\\bTCL\\b|\\bMEITUAN\\b|\\bNIO\\b|\\bXPENG\\b|\\bGEELY\\b") ~ "CN",
      str_detect(name_upper, "TSINGHUA|PEKING UNIV|ZHEJIANG UNIV|FUDAN|WUHAN UNIV|NANJING UNIV|HARBIN INST|XIDIAN|TONGJI|BEIHANG|TIANJIN UNIV|HUAZHONG|ZHONGSHAN") ~ "CN",
      str_detect(name_upper, "UNIV.*(BEIJING|SHANGHAI|GUANGZHOU|SHENZHEN|HANGZHOU|NANJING|WUHAN|CHENGDU|TIANJIN|XIAN|CHONGQING|HARBIN|DALIAN|HEFEI|CHANGSHA|ZHENGZHOU|JINAN|QINGDAO|SUZHOU)") ~ "CN",
      str_detect(name_upper, "(BEIJING|SHANGHAI|GUANGZHOU|SHENZHEN|HANGZHOU|NANJING|WUHAN|CHENGDU|TIANJIN|XIAN|CHONGQING|HARBIN).*(UNIV|INST|ACADEMY|TECH|COLLEGE)") ~ "CN",
      str_detect(name_upper, "STATE GRID.*(CHINA|CORP)|CHINA STATE|CHINA NATIONAL|CHINA RAILWAY|CHINA CONSTRUCTION") ~ "CN",
      str_detect(name_upper, "\\bCETC\\b|CHINA ELECTRONICS|CHINA TELECOM|CHINA MOBILE|CHINA UNICOM") ~ "CN",

      str_detect(name_upper, "\\bSAMSUNG\\b|\\bHYUNDAI\\b|\\bLG\\b|\\bSK\\b|\\bKIA\\b|\\bPOSCO\\b|\\bNAVER\\b|\\bKAKAO\\b") ~ "KR",
      str_detect(name_upper, "\\bKAIST\\b|\\bETRI\\b|\\bKOREA INST|\\bKOREA UNIV|\\bKOREA ADVANCED|\\bKOREA ELECTRON") ~ "KR",
      str_detect(name_upper, "\\bYONSEI\\b|\\bHANYANG\\b|\\bSUNGKYUNKWAN\\b|\\bSEOUL NAT|\\bPOHANG\\b") ~ "KR",

      str_detect(name_upper, "\\bTOYOTA\\b|\\bHONDA\\b|\\bNISSAN\\b|\\bMITSUBISHI\\b|\\bHITACHI\\b|\\bPANASONIC\\b|\\bSONY\\b|\\bTOSHIBA\\b|\\bFUJITSU\\b|\\bNEC\\b|\\bRICOH\\b|\\bCANON\\b|\\bNIKON\\b|\\bDENSO\\b|\\bFANUC\\b|\\bYASKAWA\\b|\\bOMRON\\b|\\bFUJIFILM\\b") ~ "JP",
      str_detect(name_upper, "\\bRIKEN\\b|\\bAIST\\b|\\bJAXA\\b|\\bKABUSHIKI KAISHA") ~ "JP",

      str_detect(name_upper, "\\bGOOGLE\\b|\\bALPHABET\\b|\\bMICROSOFT\\b|\\bAPPLE\\b|\\bAMAZON\\b|\\bMETA PLATFORMS|\\bFACEBOOK\\b|\\bNVIDIA\\b|\\bINTEL\\b|\\bIBM\\b|\\bQUALCOMM\\b|\\bBROADCOM\\b|\\bORACLE\\b|\\bCISCO\\b|\\bSALESFORCE\\b|\\bADOBE\\b|\\bUBER\\b|\\bTESLA\\b|\\bPALANTIR\\b|\\bOPENAI\\b|\\bANTHROPIC\\b") ~ "US",
      str_detect(name_upper, "\\bMASSACHUSETTS INST|\\bCALTECH\\b|\\bSTANFORD\\b|\\bHARVARD\\b|\\bYALE\\b|\\bPRINCETON\\b|\\bCARNEGIE MELLON|\\bGEORGIA TECH|\\bUC BERKELEY|\\bUCLA\\b") ~ "US",
      str_detect(name_upper, "\\bBOEING\\b|\\bLOCKHEED\\b|\\bRAYTHEON\\b|\\bNORTHROP\\b|\\bGENERAL ELECTRIC|\\bGENERAL MOTORS|\\bHONEYWELL\\b") ~ "US",

      str_detect(name_upper, "\\bSIEMENS\\b|\\bBMW\\b|\\bVOLKSWAGEN\\b|\\bVW\\b|\\bDAIMLER\\b|\\bMERCEDES\\b|\\bPORSCHE\\b|\\bAUDI\\b|\\bSAP\\b|\\bBASF\\b|\\bBAYER\\b|\\bBOSCH\\b|\\bTHYSSENKRUPP\\b|\\bZEISS\\b|\\bFRAUNHOFER\\b|\\bMAX.PLANCK") ~ "DE",
      str_detect(name_upper, "\\bCNRS\\b|\\bINRIA\\b|\\bTHALES\\b|\\bSAFRAN\\b|\\bAIRBUS\\b|\\bDASSAULT\\b|\\bSANOFI\\b|\\bVALEO\\b") ~ "FR",
      str_detect(name_upper, "\\bASML\\b|\\bPHILIPS\\b|\\bNXP\\b") ~ "NL",
      str_detect(name_upper, "\\bERICSSON\\b|\\bVOLVO\\b|\\bSCANIA\\b|\\bSKF\\b|\\bSPOTIFY\\b") ~ "SE",
      str_detect(name_upper, "\\bNOKIA\\b|\\bVTT\\b") ~ "FI",
      str_detect(name_upper, "\\bNOVO NORDISK|\\bVESTAS\\b|\\bDANFOSS\\b|\\bGRUNDFOS\\b|\\bMAERSK\\b") ~ "DK",
      str_detect(name_upper, "\\bEQUINOR\\b|\\bSTATOIL\\b|\\bYARA\\b|\\bKONGSBERG\\b|\\bTELENOR\\b") ~ "NO",
      str_detect(name_upper, "\\bETH\\b|\\bEPFL\\b|\\bABB\\b|\\bNOVARTIS\\b|\\bROCHE\\b|\\bNESTLE\\b") ~ "CH",
      str_detect(name_upper, "\\bTSMC\\b|\\bHON HAI|\\bFOXCONN\\b|\\bMEDIATEK\\b") ~ "TW",
      str_detect(name_upper, "\\bDEEPMIND\\b|\\bASTRAZENECA\\b|\\bROLLS.ROYCE|\\bBAE\\b.*SYSTEMS|\\bUNILEVER\\b|\\bARM\\b.*HOLD") ~ "GB",
      str_detect(name_upper, "\\bOXFORD\\b.*UNIV|\\bCAMBRIDGE\\b.*UNIV|\\bIMPERIAL COLLEGE|\\bUCL\\b|\\bUNIV.*COLLEGE LONDON") ~ "GB",
      str_detect(name_upper, "\\bCSIRO\\b") ~ "AU",

      # --- Legal suffix patterns ---
      str_detect(name_upper, "\\bGMBH\\b|\\bE\\.V\\.\\b|\\bE V\\b|\\bKGAA\\b") ~ "DE",
      str_detect(name_upper, "\\bAG\\b$|\\bAG\\b ") ~ "DE",
      str_detect(name_upper, "\\bKK\\b$|\\bKABUSHIKI\\b|\\bYUGEN\\b|\\bGODO\\b") ~ "JP",
      str_detect(name_upper, "\\bB\\.?V\\.?\\b$|\\bN\\.?V\\.?\\b$") ~ "NL",
      str_detect(name_upper, "\\bSPA\\b$|\\bS\\.P\\.A\\.?\\b|\\bSRL\\b$|\\bS\\.R\\.L\\.?\\b") ~ "IT",
      str_detect(name_upper, "\\bSAS\\b|\\bSARL\\b") ~ "FR",
      str_detect(name_upper, "\\bAB\\b$|\\bAB\\b ") ~ "SE",
      str_detect(name_upper, "\\bOY\\b$|\\bOYJ\\b$") ~ "FI",
      str_detect(name_upper, "\\bLTDA\\b") ~ "BR",
      str_detect(name_upper, "\\bPTY\\b.*\\bLTD\\b") ~ "AU",
      str_detect(name_upper, "\\bPVT\\b.*\\bLTD\\b|\\bPRIVATE LIMITED\\b") ~ "IN",
      str_detect(name_upper, "\\bPTE\\b.*\\bLTD\\b") ~ "SG",
      str_detect(name_upper, "\\bSDN\\b.*\\bBHD\\b") ~ "MY",
      str_detect(name_upper, "\\bSA DE CV\\b") ~ "MX",
      # Not at the CN/JP/KR/TW offices: there INC/CORP is common for domestic
      # firms (Neusoft Corp, SoftBank Corp), and foreign applicants usually
      # get their country from elsewhere in the family (Step 0)
      str_detect(name_upper, "\\bINC\\b\\.?$|\\bINC\\b\\.? |\\bLLC\\b|\\bCORP\\b\\.?$|\\bCORP\\b\\.? |\\bCORPORATION\\b|\\bINCORPORATED\\b") &
        !appln_auth %in% c("CN", "JP", "KR", "TW") ~ "US",

      # LTD + patent office disambiguation
      str_detect(name_upper, "\\bLTD\\b") & !str_detect(name_upper, "\\bPTY\\b|\\bPVT\\b|\\bPTE\\b") & appln_auth == "CN" ~ "CN",
      str_detect(name_upper, "\\bLTD\\b") & !str_detect(name_upper, "\\bPTY\\b|\\bPVT\\b|\\bPTE\\b") & appln_auth == "JP" ~ "JP",
      str_detect(name_upper, "\\bLTD\\b") & !str_detect(name_upper, "\\bPTY\\b|\\bPVT\\b|\\bPTE\\b") & appln_auth == "KR" ~ "KR",
      str_detect(name_upper, "\\bLTD\\b") & !str_detect(name_upper, "\\bPTY\\b|\\bPVT\\b|\\bPTE\\b") & appln_auth == "GB" ~ "GB",
      str_detect(name_upper, "\\bLTD\\b") & !str_detect(name_upper, "\\bPTY\\b|\\bPVT\\b|\\bPTE\\b") & appln_auth == "AU" ~ "AU",
      str_detect(name_upper, "\\bLTD\\b") & !str_detect(name_upper, "\\bPTY\\b|\\bPVT\\b|\\bPTE\\b") & appln_auth == "CA" ~ "CA",

      TRUE ~ NA_character_
    )
  )

# Apply Step 1
patents <- patents %>%
  mutate(
    imputed_country = if_else(
      country_missing & !is.na(country_from_name),
      country_from_name,
      imputed_country
    ),
    imputation_method = if_else(
      country_missing & !is.na(country_from_name),
      "name_rules",
      imputation_method
    ),
    country_missing = (is.na(applicant_country) | applicant_country == "") & is.na(imputed_country)
  )

cat("After Step 1 (name-based rules): still missing =",
    sum(patents$country_missing), "\n")

# =========================================================================
# STEP 2: Inventor country of the representative application
# =========================================================================

if (has_inventor_country) {
  patents <- fill_country(patents, patents$inventor_country, "inventor_country")
} else {
  cat("Skipping Step 2: inventor_country column not in data.\n")
}

# =========================================================================
# STEPS 3-4: Most common applicant, then inventor, country in the family
# =========================================================================

if (has_family_country) {
  patents <- fill_country(patents, patents$family_applicant_country,
                          "family_applicants")
  patents <- fill_country(patents, patents$family_inventor_country,
                          "family_inventors")
}

# =========================================================================
# STEP 5: Patent office fallback (appln_auth)
# Skip WO (WIPO), EP and the other regional offices
# =========================================================================

office <- if_else(patents$appln_auth %in% c("WO", "EP", "EA", "OA", "AP", "GC"),
                  NA_character_, patents$appln_auth)
patents <- fill_country(patents, office, "patent_office")

# =========================================================================
# FINAL: Merge imputed values and report
# =========================================================================

patents <- patents %>%
  mutate(
    applicant_country_final = coalesce(applicant_country, imputed_country),
    # Clean up: treat empty strings as NA
    applicant_country_final = if_else(
      applicant_country_final == "", NA_character_, applicant_country_final
    )
  )

cat("\n=== IMPUTATION SUMMARY ===\n")
cat("Original non-missing:", sum(!is.na(patents$applicant_country) & patents$applicant_country != ""), "\n")

method_counts <- patents %>%
  filter(!is.na(imputation_method)) %>%
  count(imputation_method, sort = TRUE)
cat("\nImputed by method:\n")
print(method_counts)

cat("\nStill missing after all steps:",
    sum(is.na(patents$applicant_country_final)), "\n")

# Country distribution after imputation
cat("\n=== TOP 20 COUNTRIES (after imputation) ===\n")
patents %>%
  filter(!is.na(applicant_country_final)) %>%
  count(applicant_country_final, sort = TRUE) %>%
  head(20) %>%
  print(n = 20)

# --- Save ---
out <- patents %>%
  select(-name_upper, -country_from_name, -country_missing)

write_csv(out, file.path(data_dir, "ai_patents_with_country.csv"))
cat("\nSaved ai_patents_with_country.csv\n")
cat("Columns added: imputed_country, imputation_method, applicant_country_final\n")

# =========================================================================
# COUNTRY AND ACTOR SHARES
# Companies are firms. Universities, hospitals and GOV NON-PROFIT are public
# research. An applicant that is both counts half to each. If PATSTAT has no
# type, it is taken from:
#   1. the same name in the same country on other patents
#   2. words in the name, such as Ltd or University
#   3. a short list coded by hand
# Individuals, and applicants still without a type, are left out. The other
# applicants count equally, so the shares sum to 1 per family.
# =========================================================================

# The words, by language and the same for all countries. Each was tested on names
# with a known type in PATSTAT, and kept if at least 90% were right. Words with
# fewer than 10 known names are kept if the meaning is clear.
whole_word <- function(...) paste0("\\b(", paste(c(...), collapse = "|"), ")\\b")
last_word  <- function(...) paste0("\\b(", paste(c(...), collapse = "|"), ")$")

# Checked first: legal forms. Those in last_word() only count at the end of the
# name, since they can also be part of a person's name
firm_words <- paste(sep = "|",
  whole_word(
    # English
    "CO", "COMPANY", "COMPANIES", "COLTD", "LTD", "LIMITED", "UNLIMITED", "INC",
    "INCORPORATED", "CORP", "LLC", "L L C", "LLP", "PLC", "PBC", "PTY", "PTE",
    "PVT", "PRIVATE", "HOLDINGS?", "BANK", "JOINT STOCK", "DMCC", "FZ", "FZE", "FZCO",
    # German
    "GMBH", "MBH", "AG", "KG", "KGAA", "OHG", "GBR", "UG", "\\p{L}*GESELLSCHAFT",
    "HAFTUNGSBESCHR(AE|Ä)NKT",
    # French
    "SARL", "SA", "SAS", "SASU", "EURL", "SOC", "SOCI[EÉ]T[EÉ]", "CIE", "ETABLISSEMENTS",
    # Spanish and Portuguese
    "LTDA", "LDA", "SLU", "SLL", "EIRELI", "SAPI", "SOCIEDADE?",
    # Italian
    "SRL", "SRLS", "S R L", "SPA", "SAGL", "SOCIET[AÀ]",
    # Dutch
    "BV", "B V", "NV", "BVBA", "CVBA", "VOF", "SPRL",
    # Nordic and Baltic
    "AB", "AKTIEBOLAG", "OY", "OSAKEYHTI\\p{L}*", "IVS", "O(UE|Ü)", "SIA", "UAB",
    # Polish, Czech and Slovak
    "SP(O|Ó)(L|Ł)KA", "Z O O", "S R O", "SRO",
    # Russian
    "OBSHCHESTVO", "OBSCHESTVO", "OOO", "AKTSIONERNOE", "KORPORATSIYA",
    # Hungarian, Bulgarian and Greek
    "KFT", "ZRT", "NYRT", "OOD", "EOOD", "ETAIRE?IA", "EPE", "ANONYMI",
    # Turkish
    "[SŞ]IRKET[Iİ]", "ANONIM",
    # Asian
    "BHD", "BERHAD", "TBK", "KAISHA"
  ),
  last_word(
    "LP", "L P", "P C", "EG", "SCA", "SNC", "S A", "S A S", "S P A", "SL", "S L",
    "SAU", "CV", "C V", "N V", "OYJ", "AS", "ASA", "APS", "A S", "KK"
  ),
  "株式会社|公司|주식회사|㈜"
)

# Checked second
public_words <- paste(sep = "|",
  whole_word(
    # English
    "UNIV", "UNIVERSIT\\p{L}*", "COLLEGE", "SCHOOL", "POLYTECHNIC", "INST",
    "INSTITUTES?", "ACAD", "ACADEMY", "SCIENCES", "IND ACAD COOP", "UESTC",
    "HOSPITAL", "CLINIC", "NHS", "CENTER", "CENTRE", "FOUND", "FOUNDATION", "TRUST",
    "TRUSTEES", "REGENTS", "COUNCIL", "MUSEUM", "OBSERVATORY", "MINISTRY", "AGENCY",
    "DEPARTMENT", "ADMINISTRATION", "ARMY", "NAVY", "MILITARY",
    # German
    "\\p{L}*HOCHSCHULE", "INSTITUT", "AKADEMIE", "FORSCHUNG", "FORSCHUNGSZENTRUM",
    "FRAUNHOFER", "STIFTUNG", "OEFFENTLICHEN RECHTS",
    # French
    "[EÉ]COLE", "ACAD[EÉ]MIE", "H[OÔ]PITA(L|UX)", "CNRS", "INRIA", "COMMISSARIAT",
    # Spanish, Portuguese and Italian
    "UNIVERSIDAD\\p{L}*", "INSTITUTO", "ISTITUTO", "CENTRO", "ESCUELA", "SCUOLA",
    "POLITECNIC[OA]", "FUNDACI[OÓ]N?", "FUNDA[CÇ][AÃ]O", "FONDAZIONE", "FOND",
    "CONSEJO", "CONSIGLIO", "OSPEDALE", "LABORATORIO", "INVESTIG\\p{L}*", "PESQUISA",
    "SERVICO NAC",
    # Dutch and Nordic
    "HOGESCHOOL", "STICHTING", "ZIEKENHUIS", "H(OE|Ö|O)GSKOL\\p{L}*", "YLIOPISTO",
    "STIFTELSEN", "SYGEHUS", "SYKEHUS", "TUTKIMUS\\p{L}*",
    # Polish, Czech and Slovak
    "UNIWERSYTET", "POLITECHNIKA", "AKADEMIA", "INSTYTUT", "UNIVERZITA", "VYSOKE",
    # Russian and Ukrainian
    "UCHREZHDENIE", "GOSUDARSTVENNOE", "OBRAZOVATELNOE", "AKADEMI\\p{L}*", "NAUKI",
    "UNIVERSYTET",
    # Hungarian, Romanian and Greek
    "EGYETEM", "INT[EÉ]ZET", "INSTITUTUL", "POLITEHNICA", "PANEPISTIMIO", "IDRYMA",
    # Turkish
    "(UE|Ü|U)NIVERSITES[Iİ]", "REKT(OE|Ö)R\\p{L}*", "ENSTIT\\p{L}*", "ARASTIRMA",
    # Asian
    "DAIGAKU"
  ),
  "大学|学院|学校法人|研究院|医院|대학교|산학협력단|연구원"
)

# Checked last: business words that a university or agency can also have in its name
business_words <- whole_word(
  "CORPORATION", "GROUP", "ENTERPRISES?", "INDUSTRIES", "FACTORY", "VENTURES",
  "PARTNERS", "LABS", "TECHNOLOGIES", "SOLUTIONS", "SYSTEMS", "SOFTWARE",
  "CONSULTING", "ROBOTICS", "TICARET", "SANAYI"
)

# Coded by hand: organisations that still have no type and at least 20 patents in
# 2015-2022, in any country. UNIVERSITY = public research
types_by_hand <- tribble(
  ~country, ~words, ~hand_type,
  "CN", "ZHEJIANG LAB", "UNIVERSITY",
  "CN", "PENG CHENG LAB", "UNIVERSITY",
  "CN", "LABORATORY IN JIANJIANG RIVER", "UNIVERSITY",
  "CN", "JI HUA LABORATORY", "UNIVERSITY",
  "CN", "PURPLE MOUNTAIN LABORATORIES FOR NETWORK COMMUNICATION SECURITY", "UNIVERSITY",
  "CN", "SEASON HUA LABORATORY", "UNIVERSITY",
  "CN", "GUANGDONG PROVINCIAL LABORATORY OF SOUTHERN MARINE SCIENCE AND ENG GUANGZHOU", "UNIVERSITY",
  "CN", "SOUTHERN MARINE SCIENCE AND ENG GUANGDONG LABORATORY GUANGZHOU", "UNIVERSITY",
  "CN", "GUANGZHOU MARINE GEOLOGICAL SURVEY", "UNIVERSITY",
  "CN", "ZOOMLION HEAVY IND SCI TECH DEV", "COMPANY",
  "KR", "MEDICAL AI", "COMPANY",
  "KR", "SAMSUNG ELECTRONIC JOINT BASED CONSULTATION", "COMPANY",
  "KR", "CNAI", "COMPANY",
  "KR", "P C SOLUTION", "COMPANY",
  "US", "ADRENALINEIP", "COMPANY",
  "US", "TUSIMPLE", "COMPANY",
  "US", "TECHTRONIC CORDLESS GP", "COMPANY",
  "US", "UNITY TECH SF", "COMPANY",
  "FR", "MYSCRIPT", "COMPANY",
  "FR", "ISORG", "COMPANY",
  "FR", "SAFRAN IDENTITY SECURITY", "COMPANY",
  "FR", "TOTALENERGIES ONETECH", "COMPANY",
  "DE", "CARIAD SE", "COMPANY",
  "DE", "MAN TRUCK BUS SE", "COMPANY",
  "LU", "GENPACT LUXEMBOURG S A R L II", "COMPANY"
)

applicants <- out %>%
  filter(!is.na(applt_seq_nr), !is.na(applicant_country_final)) %>%
  transmute(
    docdb_family_id, family_filing_year,
    country = applicant_country_final,
    name = str_to_upper(coalesce(applicant_std_name, applicant_name)),
    sector = coalesce(applicant_psn_sector, "UNKNOWN"),
    # Punctuation becomes spaces, so that "INC." and "S.R.L." are found
    words = str_squish(str_replace_all(coalesce(name, ""), "[^\\p{L}0-9㈜]+", " "))
  )

# Each name is looked up once
type_by_words <- applicants %>%
  distinct(words) %>%
  mutate(words_type = case_when(
    str_detect(words, firm_words) ~ "COMPANY",
    str_detect(words, public_words) ~ "UNIVERSITY",
    str_detect(words, business_words) ~ "COMPANY"
  ))

# The type of each name in PATSTAT, if at least 90% of its patents agree
known_types <- applicants %>%
  filter(sector != "UNKNOWN", words != "") %>%
  count(country, words, sector, name = "n_patents") %>%
  group_by(country, words) %>%
  mutate(agree = n_patents / sum(n_patents)) %>%
  ungroup() %>%
  filter(agree >= 0.9) %>%
  select(country, words, known_type = sector)

applicants <- applicants %>%
  left_join(known_types, by = c("country", "words")) %>%
  left_join(type_by_words, by = "words") %>%
  left_join(types_by_hand, by = c("country", "words")) %>%
  mutate(
    type_from = case_when(
      sector != "UNKNOWN" ~ "PATSTAT",
      !is.na(known_type) ~ "same name on other patents",
      !is.na(words_type) ~ "words in the name",
      !is.na(hand_type) ~ "coded by hand",
      TRUE ~ "no type"
    ),
    sector = case_when(
      type_from == "same name on other patents" ~ known_type,
      type_from == "words in the name" ~ words_type,
      type_from == "coded by hand" ~ hand_type,
      TRUE ~ sector
    ),
    firms = str_detect(sector, "COMPANY"),
    public_research = str_detect(sector, "UNIVERSITY|HOSPITAL|GOV NON-PROFIT")
  )

shares <- applicants %>%
  filter(firms | public_research) %>%
  # The same applicant is sometimes listed twice
  distinct(docdb_family_id, country, name, .keep_all = TRUE) %>%
  add_count(docdb_family_id, name = "n_applicants") %>%
  mutate(share = 1 / n_applicants / (firms + public_research))

shares <- bind_rows(
  shares %>% filter(firms) %>% mutate(actor = "firms"),
  shares %>% filter(public_research) %>% mutate(actor = "public_research")
) %>%
  group_by(docdb_family_id, family_filing_year, country, actor) %>%
  summarise(share = sum(share), .groups = "drop")

stopifnot(abs(sum(shares$share) - n_distinct(shares$docdb_family_id)) < 1e-3)
write_csv(shares, file.path(data_dir, "ai_patents_country_actor.csv"))

# Families per country, 2015-2022. Lost = no applicant from the country is a
# firm or public research
in_period <- function(df) filter(df, between(family_filing_year, 2015, 2022))

countries <- in_period(applicants) %>%
  group_by(country) %>%
  summarise(families = n_distinct(docdb_family_id)) %>%
  left_join(
    in_period(shares) %>%
      group_by(country) %>%
      summarise(families_kept = n_distinct(docdb_family_id),
                firms = sum(share[actor == "firms"]),
                public_research = sum(share[actor == "public_research"])),
    by = "country"
  ) %>%
  mutate(across(c(families_kept, firms, public_research), ~ coalesce(.x, 0)),
         percent_lost = 100 * (1 - families_kept / families)) %>%
  arrange(desc(families))
write_csv(countries, file.path(data_dir, "ai_countries_actors.csv"))

n_all <- n_distinct(in_period(out)$docdb_family_id)
n_kept <- n_distinct(in_period(shares)$docdb_family_id)
cat(sprintf("\n=== COUNTRIES AND ACTORS, 2015-2022 ===\n%d of %d families kept (%.1f%%)\n",
            n_kept, n_all, 100 * n_kept / n_all))
cat("\nWhere the applicant's type comes from:\n")
print(count(in_period(applicants), type_from, sort = TRUE))
print(countries, n = 20)
cat("Saved ai_patents_country_actor.csv and ai_countries_actors.csv\n")
