# AI standards and AI patents

This repository replaces `AI-Standards-Patents`, which holds the older Lens.org
pipeline and old versions of these scripts.

The idea in one sentence: we embed AI standards and AI patent families with the
same language model (SPECTER2) and measure how similar each country's patents
are to the technical standards that came **after** them.

Last updated: 16 December 2026.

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
| 03a | `03a_ai_patents_find_country.R` | Fills in missing applicant countries, and shares each family between countries and actors (firms, public research) | `ai_patents_with_country.csv`, `ai_patents_country_actor.csv`, `ai_countries_actors.csv` |
| 03b | `03b_subdomains_fields.R` | Gives each family its domains and fields, in detail and with the same groups as the standards, and shows which patent topics the standards do not cover. Run after steps 03a and 02c. Takes about 4 minutes | `ai_patents_domains_fields.csv`, `patent_topics_vs_standards.csv` |
| 03c | `03c_ai_patents_translate.R` | Translates non-English titles and abstracts to English (Azure) | `translations/` folder, `ai_patents_translated.parquet` |
| 04 | `04_embeddings_specter.py` | Turns every standard, and every patent from 2015-2022, into a SPECTER2 vector | `embeddings/` folder |
| 05 | `05_similarity.py` | Cosine similarity between patents (2015-2022) and later technical standards (501 of 595), with lags of 1 to 4 years, and a placebo with earlier standards. Takes about 3 minutes | `similarity/` folder |
| 06 | `06_aggregate_countries.R` | Joins the similarities with countries, actors, domains and fields, and takes the mean per country, actor, year, window and domain. Takes about a minute | `country_level/` folder |
| 06a | `06a_country_variables.R` | Makes one file with population, GDP, research spending, the Stanford AI Index, the IMF's AI Preparedness Index and SC 42 membership per country and year. Downloads the World Bank and IMF data the first time | `country_variables.csv` |
| 07a | `07a_have_ai_patents.R` | Model: which countries have AI patents at all? | `models/have_ai_patents.csv` |
| 07b | `07b_similarity_countries.R` | Model: how similar are each country's patents to later standards? | `models/similarity_countries.csv` |
| 07c | `07c_governance_economy.R` | Model: do AI bills and AI investment explain the similarity? Multilevel (main) and fixed effects | `models/governance_economy.csv` |
| 07d | `07d_imf_preparedness.R` | Model: as 07c, but with the IMF's AI Preparedness Index | `models/imf_preparedness.csv` |
| 07e | `07e_robustness.R` | Runs 07b and 07c again with one thing changed at a time. Takes about 2 minutes | `models/robustness_countries.csv`, `models/robustness_governance_economy.csv` |
| 08 | `08_validation.R` | Are members of the ISO/IEC committee for AI (SC 42) more similar to the standards? | `models/validation_sc42.csv` |

`03_ai_patents_patstat_wipo.py` is a plain-text copy of the step 03 notebook,
made for reading. Edit the notebook, not the `.py`.

The models are a first version.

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

### Countries (steps 03 and 03a)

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

### Countries and actors (step 03a)

- `ai_patents_country_actor.csv` has one row per family, country and actor, with
  a share. The shares sum to 1 per family, and each applicant counts equally.
- Companies are firms. Universities, hospitals and public research organisations
  (GOV NON-PROFIT) are public research. An applicant that is both counts half to
  each. Individuals are left out.
- PATSTAT has no type for 14% of the 2015-2022 applicants: 1% in 2015, but 25% in
  2021 and 32% in 2022. Their type is taken from:
  1. the same name in the same country on other patents, if at least 90% of them
     have the same type
  2. words in the name, for example Ltd or GmbH, University or Hospital
  3. a list coded by hand: the 25 organisations that still have no type and at
     least 20 patents in 2015-2022. "City Laboratory" in China (24 patents) is
     left out, since the name does not show what it is.
- The word list covers the main languages and is the same for all countries. Each
  word was tested on names with a known type in PATSTAT, each name counted once.
  It is kept if at least 90% are right overall, and at least 75% in every country
  with 20 or more such names. Words with fewer than 10 known names are kept if
  the meaning is clear, such as the Bulgarian EOOD. "College" is kept although it
  fails in South Korea, where PATSTAT codes many colleges as companies.
- The words agree with PATSTAT for 99.6% of the names coded as firms and 95.3% of
  those coded as public research. PATSTAT's types are partly based on names too,
  so this is not a fully independent test.
- Applicants still without a type are left out. Most are persons, but in France
  many are firms with no Ltd or similar in the name.
- `ai_countries_actors.csv` shows the families per country in 2015-2022, and how
  many are lost because of this.

### Translation (step 03c)

- **Titles and abstracts are translated if their own language is not
  English** (about 15,000 titles and 29,000 abstracts, about 20 million
  characters, mostly German and Korean).
- We do not drop non-English patents, because that would make some countries
  look smaller (27% of German and 11% of Korean families have a non-English
  abstract only).
- Translations are saved as soon as they come back, so the script can be
  stopped and started again at any time. Each text is only translated once.
- Order: (1) patents in the main analysis, (2) the other patents from 2015-2022,
  which are needed to check the patents left out, and (3) other years, as long as
  there is room in the free limit. **Run 03a first**, since it says which patents
  are in the main analysis.
- The free Azure keys allow 2 million characters a month each. The script keeps
  each key below the monthly limit and below the speed limit (about 30,000
  characters a minute).
- **All titles and abstracts from 2015-2022 are translated** (27 December 2026).
  Other years are mostly not (about 10 million characters left). The analysis
  does not need them.
- Always run the whole script (Source), not parts of it. Otherwise texts can be
  sent twice.
- The 267 translations from the November 2026 run that still fit the new data
  are reused.

### Embeddings (step 04)

- **Model: SPECTER2** (`allenai/specter2_base` with the `allenai/specter2`
  adapter), made for scientific and technical text.
- **Text: title + [SEP] + abstract**, the format SPECTER2 was trained on.
  Standards get the same format: title + [SEP] + summary (+ scope).
- Only patents from priority years 2015-2022 are embedded (957,662 families),
  since the analysis uses no other years. All 595 standards are embedded.
- Patents without an abstract are left out.

### Codes for the standards (steps 02a and 02b)

- Claude codes every standard from its title and summary. We read through the
  output and correct it; there is no separate validation by two coders.
- The corrections are written in the scripts, under "Corrections". Claude's
  original codes are kept in their own columns.
- `ai_standards_final.csv` (step 02c) has the corrected codes only, and is the
  file to use in the analysis. `ai_standards_technical_governance.csv` and
  `ai_standards_domains_fields.csv` also have Claude's original codes and reasons.

### Domains and fields of the patents (step 03b)

- The patents are first put in detailed groups by their CPC and IPC codes
  (`patent_groups.csv`). Each group is then linked to the closest domain or
  field of the standards, or to none (`patent_standards_link.csv`). To change
  the grouping, edit these two files, not the script.
- A family can have several domains, which are split equally, and several fields.
- Do not use the subdomain columns in `ai_patents_extra_vars.csv`; they follow an
  older map.

### Similarity (step 05)

- Patents from priority years 2015-2022 are compared with standards published at
  least 1, 2, 3 or 4 years later (the lag).
- **Main measure: the mean of the 5 most similar standards, after subtracting the
  patents' mean from the patents and the standards' mean from the standards**
  (`sim_top5_separate`). In step 06 it is adjusted for patent office. Top 1
  and top 10 are saved too. The value is empty if there are too few standards.
- Robustness, in the same file: fixed windows (years 1-2 and 3-4 after the patent),
  without IEEE and ETSI.
- **Three versions of the similarity** are saved:

  | Columns | What it is |
  |---|---|
  | `sim_top1_separate`, `sim_top5_separate`, `sim_top10_separate` | Main version. Takes away the general technical language, and depends least on the patent office |
  | `sim_top1`, `sim_top5`, `sim_top10` | Raw similarity, for robustness |
  | `sim_top5_centered` | After subtracting one mean for both. Mostly shows distance from Chinese office abstracts, so not suited as the main measure |

  The versions have different scales, so do not compare their sizes directly.
- **Placebo**, in its own file: patents from 2020-2022 compared with standards 1
  and 2 years before and after them, for all standards and for ITU-T, IEEE and
  ISO/IEC separately.
- There are more standards after than before, and the 5 best of many are closer than
  the 5 best of few. Forward would be higher than backward even with random data.
  `sim_top5_separate_equal` and `sim_top1_separate_equal` show what the two sides would be with the
  same number of standards. Use these in the placebo (also saved for raw similarity).
- Only technical standards are used: those with `compare_with_patents` = TRUE in
  `ai_standards_final.csv`. The script stops if the embedded standards are not
  the same as the ones in that file; then step 04 has to be run again.
- Countries and actors are added at step 06.

### Countries (step 06)

- `country_similarity.parquet` has one row per country, actor (firms, public
  research, both), year, window and domain (`all` = without domains).
- For the main analysis, use `sample` = main and `standards` = all technical. The
  others are robustness checks.
- A family counts as its share for each country, actor and domain, so `n_families`
  can have decimals. Cells with few families are kept; check `n_families`.
- **Main measure, used in the models: `sim_top5_separate_office`**, the country mean
  adjusted for patent office (decided 28 December 2026).
  `sim_top5_separate_office_relative` is the mean minus
  the unweighted mean of the countries with at least 10 families in the same year,
  window and domain, for descriptives.
- `sim_top5_separate_office_relative_within` (only for domain `all`) is the relative measure within
  the domains the country works in. The difference from
  `sim_top5_separate_office_relative` is what
  comes from the country's specialisation.
- For robustness: the same without the adjustment (`sim_top5_separate`), raw
  similarity (`sim_top5_office`, `sim_top5`), and top 1 and top 10
  (`sim_top1_separate_office`, `sim_top10_separate_office`).
- **Why adjust for patent office?** Each office has its own way of writing abstracts,
  which affects the similarity. Country effects in a model do not solve this: the
  office style would become part of the country effect. The differences between
  offices are estimated for each year and lag among applicants from the same country,
  so they rest on countries that use several offices.
- `office_CN`, `office_US`, ...: share of the families whose abstract comes from that
  office. Offices with fewer than 1,000 families are in `office_other`.
- `country_patents.csv` has the zeros: the 49 countries with at least 50 families in
  2015-2022, all years and actors.
- `country_placebo.parquet` compares standards after and before the patents.
- The standard errors cover the patents only, not that all patents are compared
  with the same few standards.

### Models (steps 07a-07e) and validation (step 08)

All models are run separately for firms and public research. The scripts do not
depend on each other, only on 06 and 06a. They need the R package
`lme4` and `modelsummary`, and 07c also `fixest`.

**07a: which countries have AI patents at all?**

- All countries and territories in the World Bank's list with data on population and
  GDP (199 of 217). Taiwan is not in that list.

**07b: how similar are the patents to later standards?**

- One row in the data is a country, actor, year and domain. The model compares
  countries with the same year and domain, and the same mix of application fields.
- The result is the difference from the average country, with similarity times 100.
  Countries with few patents are pulled towards the average.
- At the end, one model with both groups shows whether public research is more or less
  similar than firms.

**07c: what explains the similarity?**

- One variable for governance (the number of AI bills passed) and one for economic
  strength (private investment in AI), both from the year before the
  patents. Population and GDP per capita are controls.
- The fixed effects models (`fixest`) have standard errors clustered by country, and
  weights that let rows with many patents count more, but only up to a point.
- Bills and investment come from the Stanford AI Index (`stanford_hai.csv`), which
  starts in 2017. So the model covers patents from 2018-2022 in 42 countries.
- `country_variables.csv` also has the other original Stanford variables, described in
  `stanford_hai_vars.csv`. Only AI strategy and AI mentions in
  parliament are used, in 07e.

**07d: the IMF's AI Preparedness Index**

- The index goes from 0 to 1, and is the sum of four parts (`imf_aipi.csv`). It is only
  for 2023, after the patents, so it can only compare countries.
- The IMF file in the earlier project had only one of the parts (innovation and
  economic integration), under the name of the full index. 07d runs both.

**07e: robustness**

- Each version is one line in a table at the top of the script. The last two have AI
  strategy and AI mentions in parliament instead of AI bills.
- Each lag has its own model, because the lags have the same patents and mostly the
  same standards.

**08: validation with the ISO/IEC committee for AI (SC 42)**

- Compares countries that were full members or observers in 2022 with countries that
  were neither. The members are in `sc42_members_2022.csv`, taken from the ISO data in
  the earlier project.
- Members do not have more similar patents, so this test does not support the measure.
  But nearly all large AI countries are members, so the comparison group is small.

The first version, with everything in one script and firms and public research
together, is in `code/old/07_models.R`, with its results in `models/old/`.

---

## What is left

1. **Translation (03c)**: done for 2015-2022. The other years are optional.
2. **Embeddings (04)** and **similarity (05)**: done (28 December 2026).
3. **Aggregation (06)**: done (28 December 2026). **The models (07)**: a first version is done. Later: the same in
   `brms`, and more explanatory variables.

The plans have the details and the open decisions.

---

## Practical notes

- **R**: version 4.6.2. Packages: dplyr, readr, here, httr2, arrow,
  data.table, stringr, purrr, jsonlite, lme4, fixest, modelsummary.
- **Python**: version 3.15.
  Packages: pandas, numpy, pyarrow, torch, transformers, adapters.
- **Step 04 on the graphics card**: Sol's PC has a separate Python for this, in
  `C:\Users\solsh\envs\ai-standards-gpu`, with PyTorch 2.14.1 for CUDA 12.6. Run
  step 04 with that one (about 5 hours). With the normal Python it uses the
  processor and takes days. The results are the same.
- Step 04 can be stopped and started again. The unfinished file is in
  `data/embeddings_unfinished/` in the project folder.
- **Open the `AI-Standards` folder** in Positron or RStudio, not the folder
  above it. Otherwise the scripts look for the data in the wrong place.
- **Claude key**: goes in `.Renviron` as `ANTHROPIC_API_KEY=` followed by the
  key; restart R afterwards. Only needed to code standards again. `.Renviron` is not on GitHub; never share it.
- **Azure keys** go in `.Renviron` as `AZURE_TRANSLATE_KEY`, `_KEY2`, `_KEY3`,
  `_KEY4`, `_KEY5`, `_KEY6`, with regions in `AZURE_TRANSLATE_REGION`, `_REGION2`, ...
  A key without a region uses norwayeast. Keep the
  keys in the same order, because the translation files record keys by number.
- **Old files are kept**, with their date in the name, for example
  `ai_patents_with_country_2026-11-23.csv`. The November translation
  folder `patent_translate_patstat/` is kept but no longer used.
