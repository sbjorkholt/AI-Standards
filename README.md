# AI standards and AI patents

This repository replaces `AI-Standards-Patents`, which holds the older Lens.org
pipeline and old versions of these scripts.

The idea in one sentence: we embed AI standards and AI patent families with the
same language model (SPECTER2) and measure how similar each country's patents
are to the technical standards that came **after** them.

Last updated: 15 December 2026.

---

## The folders

| Folder | What is in it |
| --- | --- |
| `code/` | The scripts |
| `codebooks/` | The two codebooks for the standards. The scripts read the `.md` files; the PDFs are for reading |
| `plans/` | The Concept plan (research design) and the Pipeline plan (technical choices and status), as PDFs |
| `data/` | The data, unless it is in a shared folder (see below). **Not on GitHub** |

### Where the data is

The data is kept in a shared folder, not on GitHub. To tell the scripts where it
is, make a file called `data_path.txt` in the project folder (next to this
README) with the path to the shared folder on one line, without quotes. Everyone
makes their own; Git ignores the file. Without it, the scripts use `data/`.

Claude's saved answers have to be directly in that folder, as
`technical_governance/` and `domains_fields/`. **Without them, 02a and 02b code
all the standards again, which costs money.**

---

## The steps

Run the scripts in number order. Each step reads the files the step before it
wrote. All output is in the data folder.

| Step | Script | What it does | Main output |
| --- | --- | --- | --- |
| 01 | `01_ai_standards_itu_api.R` | Downloads AI standards from the ITU-T AI Standards Landscape (covers ITU, ISO/IEC, IEEE, ETSI and others) | `ai_standards_itu_landscape.csv` |
| 02 | `02_ai_standards_clean.R` | Cleans the standards, drops drafts, builds the text to embed | `ai_standards_cleaned.csv` |
| 02a | `02a_llm_coding_technical_governance.R` | Codes the standards as technical, governance, foundational and about AI with Claude, following `codebooks/codebook_standards_technical_governance.md`. Then corrects the codes and marks which standards the patents are compared with. **Costs about $3; running it again is free** | `ai_standards_technical_governance.csv`, `llm_reasons_coding/technical_governance_llm_codes_and_reasons.csv` |
| 02b | `02b_llm_coding_domain_field.R` | Codes the standards by domain and field with Claude, following `codebooks/codebook_standards_domains_fields.md`. Tests the codebook on a sample first. Then corrects the codes and merges small domains into groups, keeping the detailed and original codes. **Costs about $0.40 for 60 standards, $4 for all; running it again is free** | `ai_standards_domains_fields.csv`, `llm_reasons_coding/domains_fields_llm_codes_and_reasons.csv`, `llm_reasons_coding/domains_fields_llm_codes_to_check.csv` |
| 02c | `02c_ai_standards_merge.R` | Puts the cleaned standards, the final codes and the domains and fields in one file, one row per standard. Run it again whenever 02, 02a or 02b has changed. Free | `ai_standards_final.csv` |
| 03 | `03_ai_patents_patstat_wipo.ipynb` | Finds AI patent families in PATSTAT and downloads them. **Runs on EPO TIP**, not on your own PC | `ai_families_wipo2019.csv`, `ai_patents_patstat_wipo.csv`, `ai_patents_extra_vars.csv`, `ai_patents_family_country.csv` |
| 04 | `04_ai_patents_find_country.R` | Fills in missing applicant countries | `ai_patents_with_country.csv` |
| 03b | `03b_subdomains_fields.R` | Gives each family its AI subdomain shares and application fields, from the CPC and IPC codes of the whole family. Run after step 04 | `ai_patents_family_subdomains.csv` |
| 05 | `05_ai_patents_translate.R` | Translates non-English titles and abstracts to English (Azure) | `translations/` folder, `ai_patents_translated.parquet` |
| 06 | `06_embeddings_specter.py` | Turns every standard and patent into a SPECTER2 vector | `embeddings/` folder |
| 07 | `07_similarity.py` | Cosine similarity between patents and later technical standards (497 of 589), with lags of 1, 2, 3 and 5 years | `similarity/` folder |

`03_ai_patents_patstat_wipo.py` is a plain-text copy of the step 03 notebook,
made for reading. Edit the notebook, not the `.py`.

Steps 08 (aggregation to countries) and the models are not written yet.

---

## Choices made so far

### Which patents count as AI (step 03)

- **We follow the WIPO Technology Trends 2019 report on AI.** Its search has
  three parts: (1) AI patent classes on their own, (2) AI keywords on their
  own, and (3) broader classes, but only together with an AI keyword.
  We use exactly the report's class lists and keywords.
- **Classes that have changed since 2019 are replaced by their new codes.**
  The patent classes were revised after the report (for example, image
  recognition moved to the new class G06V). We add a new code only if it was
  created in 2018 or later and all the old codes it came from are in the
  report's list. Without this, newer patents in those areas would be missed.
- **Two parts of the WIPO search are left out**: Japanese FI codes and
  F-terms. PATSTAT does not have them.
- **We count patent families, not single applications.** A family is one
  invention filed in several countries (DOCDB family). A family is in the
  data if any of its applications matches the search. Each family is
  counted once.
- **All years are downloaded** (1888 to 2025). A start year is chosen in the
  analysis, not when downloading. Families before 1975 are only 0.3% of the
  data.
- **2024 and 2025 are incomplete**: patents are published about 18 months
  after filing, so recent years are still filling up.
- Result: 2,027,409 families up to 2025. For comparison, the report found
  339,828 families up to its cut-off.

### One application per family (step 03)

- Each family is represented by one application, chosen in this order:
  English abstract first, then English title, then any abstract, then the
  earliest filed. This keeps the amount of translation small.
- **The year of a family is its earliest priority year**: the year the
  invention was first filed anywhere (`family_filing_year`). This is the year
  used in the analysis. Years are enough, because standards only have a year.

### Countries (steps 03 and 04)

- **A family's country is the applicant's country** (who owns the invention),
  not the inventor's.
- PATSTAT has no applicant country for most Chinese and Japanese national
  filings. Missing countries are filled in this order:
  1. the same applicant on another application in the same family
  2. rules on the applicant's name (city names, known companies, legal forms
     such as GmbH)
  3. the inventor's country
  4. the most common applicant country in the family
  5. the most common inventor country in the family
  6. the patent office, but not WO, EP or other regional offices
- In the end only 7 applicant rows have no country.
- Two bugs in the name rules were fixed (December 2026): "INC/CORP" counted as
  US also for Chinese and Japanese companies, and "INTEL" matched
  "INTELLIGENT". Company names now match only as whole words.
- **Tax havens are kept as they are.** About 1,700 families (0.08%) have an
  applicant registered in for example the Cayman Islands. They are not moved
  to another country.

### Translation (step 05)

- **Titles and abstracts are translated if their own language is not
  English** (about 15,000 titles and 29,000 abstracts, about 20 million
  characters, mostly German and Korean).
- We do not drop non-English patents, because that would make some countries
  look smaller (27% of German and 11% of Korean families have a non-English
  abstract only).
- Translations are saved as soon as they come back, so the script can be
  stopped and started again at any time. Each text is only translated once.
- The free Azure keys allow 2 million characters a month each. With 4 keys
  the translation takes about 2.5 months. The script keeps each key below
  the monthly limit and below the speed limit (about 30,000 characters a
  minute).
- The 267 translations from the November 2026 run that still fit the new data
  are reused.

### Embeddings (step 06)

- **Model: SPECTER2** (`allenai/specter2_base` with the `allenai/specter2`
  adapter), made for scientific and technical text.
- **Text: title + [SEP] + abstract**, the format SPECTER2 was trained on.
  Standards get the same format: title + [SEP] + summary (+ scope).
- Patents without an abstract are left out (mostly before 1970).

### Codes for the standards (steps 02a and 02b)

- Claude codes every standard from its title and summary. We read through the
  output and correct it; there is no separate validation by two coders.
- The corrections are written in the scripts, under "Corrections". Claude's
  original codes are kept in their own columns.
- `ai_standards_final.csv` (step 02c) has the corrected codes only, and is the
  file to use in the analysis. `ai_standards_technical_governance.csv` and
  `ai_standards_domains_fields.csv` also have Claude's original codes and reasons.

### Similarity (step 07)

- Each standard is compared with patents filed at least 1, 2, 3 or 5 years
  **before** the standard was published (the lag).
- Both raw cosine similarity and a mean-centred version are computed.
- Only technical standards are used: those with `compare_with_patents` = TRUE in
  `ai_standards_final.csv`. The script stops if the embedded standards are not
  the same as the ones in that file; then step 06 has to be run again.
- The plans now say lags of 1 to 4 years and the mean of the 5 most similar
  standards. This is not built yet.

---

## Decided, but not built yet

The Pipeline plan has the details.

- **Period:** priority years 2015 to 2022.
- **Families with applicants from several countries** (1.1%, 22,053 families)
  are counted fractionally: a family with a US and a German applicant counts half
  for each. Right now each family gets the country of its first-named applicant.
  Country totals barely change: most move by less than 2%.
- **Only firms and public research count as applicants.** Individuals are
  removed. This also takes care of US applications from before 16 September 2012,
  which had to name the inventors as applicants.
- **Subdomains and fields of the patents:** `03b_subdomains_fields.R` follows the
  first list and will be rewritten to match the domains of the standards. Do not
  use the subdomain columns in `ai_patents_extra_vars.csv`; they follow an even
  older map.

---

## Practical notes

- **R**: version 4.6.2. Packages: dplyr, readr, here, httr2, arrow,
  data.table, stringr.
- **Python**: version 3.15.
  Packages: pandas, numpy, pyarrow, torch, transformers, adapters. Torch runs
  on the CPU only on Sol's PC, so step 06 is slow there (days for 2 million
  patents).
- **Open the `AI-Standards` folder** in Positron or RStudio, not the folder
  above it. Otherwise the scripts look for the data in the wrong place.
- **Claude key**: goes in `.Renviron` as `ANTHROPIC_API_KEY=` followed by the
  key; restart R afterwards. Only needed to code standards again. `.Renviron` is not on GitHub; never share it.
- **Azure keys** go in `.Renviron` as `AZURE_TRANSLATE_KEY`, `_KEY2`, `_KEY3`,
  `_KEY4`, with regions in `AZURE_TRANSLATE_REGION`, `_REGION2`, ... Keep the
  keys in the same order, because the translation files record keys by number.
- **Old files are kept**, with their date in the name, for example
  `ai_patents_with_country_2026-11-23.csv`. The November translation
  folder `patent_translate_patstat/` is kept but no longer used.
