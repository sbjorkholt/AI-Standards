"""
06: Generate SPECTER2 embeddings for standards and patents.

Input text follows SPECTER2's training format: title + [SEP] + abstract,
where [SEP] is the tokenizer's separator token.
  - Patents:   title_final + [SEP] + abstract_final (English where step 05
               has translated them)
  - Standards: title + [SEP] + summary (+ ". " + application), the same parts
               step 02 joins into text_for_embedding, but with [SEP] after
               the title

Reads:
  - data/ai_standards_cleaned.csv     (title, summary_clean, application)
  - data/ai_patents_translated.parquet (title_final, abstract_final;
    step 05). Stops if it is missing. The old ai_patents_translated.csv
    (November 2026, older data) is never read.
  - data/ai_patents_with_country.csv  (applicant_country_final; step 04)

Saves (memory-mapped, resumable):
  - data/embeddings/std_embeddings.npy
  - data/embeddings/pat_embeddings.npy
  - data/embeddings/standards_meta.csv  (id, year, text_quality)
  - data/embeddings/patents_meta.csv    (appln_id, year, country)

Row order in the .npy files matches the meta CSVs exactly. A half-finished
run is resumed from its .mmap file only if the texts are exactly the same
(checked with a fingerprint saved next to it); otherwise the script stops
and asks for the .mmap file to be removed.

Needs pyarrow (pip install pyarrow) to read the parquet file.
"""

import os
import re
import gc
import time
import hashlib
import numpy as np
import pandas as pd
import torch
from transformers import AutoTokenizer
from adapters import AutoAdapterModel, Stack

# Where the data is: the folder named in data_path.txt, or data/ in the project
PROJECT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA_DIR = os.path.join(PROJECT_DIR, "data")
PATH_FILE = os.path.join(PROJECT_DIR, "data_path.txt")
if os.path.exists(PATH_FILE):
    with open(PATH_FILE, encoding="utf-8-sig") as f:
        DATA_DIR = f.readline().strip()
EMB_DIR = os.path.join(DATA_DIR, "embeddings")
os.makedirs(EMB_DIR, exist_ok=True)

BATCH_SIZE = 8

# The tokenizer is needed early: its separator token goes into the texts
tokenizer = AutoTokenizer.from_pretrained("allenai/specter2_base")
SEP = tokenizer.sep_token


def join_title_text(title, text):
    """title + [SEP] + text; title alone if there is no text."""
    title = "" if pd.isna(title) else str(title).strip()
    text = "" if pd.isna(text) else str(text).strip()
    return title + SEP + text if text else title

# =============================================================================
# PART 1: Load and prepare standards
# =============================================================================
print("Loading standards...")
std = pd.read_csv(os.path.join(DATA_DIR, "ai_standards_cleaned.csv"))
print(f"  {len(std)} standards loaded")

# Year comes from step 02 (from the standard's name, or hand-coded where
# the name has none); step 02 drops standards without a year.
print(f"  Year range: {int(std['year'].min())}-{int(std['year'].max())}")
print(f"  Missing year: {std['year'].isna().sum()} (should be 0)")

# Same parts as text_for_embedding in step 02, with [SEP] after the title
def std_body(row):
    summ, appl = row.get("summary_clean"), row.get("application")
    has_summ = not pd.isna(summ) and str(summ).strip() != ""
    has_appl = (not pd.isna(appl) and str(appl).strip() not in ("", "-")
                and appl != summ)
    if has_summ and has_appl:
        return f"{summ}. {appl}"
    return summ if has_summ else None

std_texts = [join_title_text(r["title"], std_body(r)) for _, r in std.iterrows()]
print(f"  Example: {std_texts[0][:150]}")

meta_cols = ["id", "standard_name", "year", "organization"]
if "text_quality" in std.columns:
    meta_cols.append("text_quality")
std_meta = std[meta_cols].copy()
std_meta.to_csv(os.path.join(EMB_DIR, "standards_meta.csv"), index=False)

# =============================================================================
# PART 2: Load and prepare patents (one row per patent)
# =============================================================================
print("\nLoading patents...")
YEAR_COLS = ["family_filing_year", "appln_filing_year", "earliest_filing_year"]
pat_file = os.path.join(DATA_DIR, "ai_patents_translated.parquet")
if not os.path.exists(pat_file):
    raise SystemExit(f"{pat_file} not found: run step 05 first.")
import pyarrow.parquet as pq
available = pq.read_schema(pat_file).names
missing = [c for c in ["appln_id", "title_final", "abstract_final"] if c not in available]
if missing:
    raise SystemExit(f"{pat_file} lacks {missing}: run step 05 again.")
wanted = ["appln_id", "title_final", "abstract_final",
          "appln_title_lg", "appln_abstract_lg",
          "title_translated", "abstract_translated"] + YEAR_COLS
pat = pd.read_parquet(pat_file, columns=[c for c in wanted if c in available])
title_col, abs_col = "title_final", "abstract_final"

print(f"  {len(pat)} rows loaded from {os.path.basename(pat_file)}")

# Deduplicate to one row per patent
pat = (pat.drop_duplicates(subset=["appln_id"])
         .sort_values("appln_id")
         .reset_index(drop=True))
print(f"  {len(pat)} unique patents after dedup")

# Join imputed country from country file (script 04 output)
country_file = os.path.join(DATA_DIR, "ai_patents_with_country.csv")
if os.path.exists(country_file):
    country_df = pd.read_csv(country_file,
                             usecols=["appln_id", "applicant_country_final"])
    country_df = country_df.drop_duplicates("appln_id")
    pat = pat.merge(country_df, on="appln_id", how="left")
    print(f"  Country coverage: {pat['applicant_country_final'].notna().sum()}"
          f" / {len(pat)}")
    country_col = "applicant_country_final"
else:
    print("  Country file not found, using raw applicant_country")
    country_col = "applicant_country"

# Drop patents with no abstract (as before: a title alone is too thin)
pat = pat[pat[abs_col].notna() & (pat[abs_col] != "")].reset_index(drop=True)
print(f"  {len(pat)} patents with abstracts")

# Report text still in another language (not yet translated by step 05)
for field, lg_col, done_col in [("titles", "appln_title_lg", "title_translated"),
                                ("abstracts", "appln_abstract_lg", "abstract_translated")]:
    if lg_col in pat.columns:
        foreign = pat[lg_col].notna() & (pat[lg_col] != "en")
        if done_col in pat.columns:
            foreign &= ~pat[done_col].fillna(False).astype(bool)
        if foreign.sum() > 0:
            print(f"  WARNING: {foreign.sum():,} {field} not in English "
                  f"(embedded in the original language)")

pat_texts = [join_title_text(t, a) for t, a in zip(pat[title_col], pat[abs_col])]
print(f"  Example: {pat_texts[0][:150]}")

# Family priority year (step 03, one application per family); older files
# without it fall back to the application's own filing year.
year_col = next((c for c in ["family_filing_year", "appln_filing_year",
                             "earliest_filing_year"] if c in pat.columns),
                None)
print(f"  Year column: {year_col}")

pat_meta = pat[["appln_id"]].copy()
pat_meta["year"] = pat[year_col].values if year_col in pat.columns else None
pat_meta["country"] = pat[country_col].values if country_col in pat.columns else None
pat_meta.to_csv(os.path.join(EMB_DIR, "patents_meta.csv"), index=False)

del std, pat
gc.collect()

# =============================================================================
# PART 3: Load SPECTER2 model
# =============================================================================
print("\nLoading SPECTER2 model...")
model = AutoAdapterModel.from_pretrained("allenai/specter2_base")
adapter_name = model.load_adapter("allenai/specter2", source="hf")
model.set_active_adapters(Stack(adapter_name))
model.eval()

sample = tokenizer(["test"], padding=True, truncation=True,
                   return_tensors="pt", max_length=512)
with torch.no_grad():
    out = model(**sample)
EMB_DIM = out.last_hidden_state.shape[-1]
del sample, out
print(f"  Model loaded. Embedding dim: {EMB_DIM}")

# =============================================================================
# PART 4: Encoding function (memory-mapped, resumable)
# =============================================================================
def fingerprint(texts):
    """Number of texts and a hash of all of them, to tie a .mmap to its input."""
    h = hashlib.md5()
    for t in texts:
        h.update(str(t).encode("utf-8"))
        h.update(b"\x00")
    return f"{len(texts)} {h.hexdigest()}"


def encode_to_disk(texts, output_path, batch_size=BATCH_SIZE):
    n = len(texts)
    mmap_path = output_path + ".mmap"
    fp_path = mmap_path + ".fingerprint"
    fp_now = fingerprint(texts)

    start_idx = 0
    if os.path.exists(mmap_path):
        saved = open(fp_path).read().strip() if os.path.exists(fp_path) else None
        if saved != fp_now:
            raise SystemExit(
                f"{mmap_path} is from a run with different texts (or has no "
                f"fingerprint). Remove it to start this encoding from scratch.")
        existing = np.memmap(mmap_path, dtype="float32", mode="r",
                             shape=(n, EMB_DIM))
        # Vectorized: compute row norms in chunks to find last non-zero row
        SCAN_CHUNK = 10000
        for chunk_end in range(n, 0, -SCAN_CHUNK):
            chunk_start = max(0, chunk_end - SCAN_CHUNK)
            norms = np.linalg.norm(existing[chunk_start:chunk_end], axis=1)
            nonzero = np.where(norms > 0)[0]
            if len(nonzero) > 0:
                start_idx = chunk_start + nonzero[-1] + 1
                break
        del existing
        print(f"  Resuming from row {start_idx}/{n}")
        fp = np.memmap(mmap_path, dtype="float32", mode="r+",
                       shape=(n, EMB_DIM))
    else:
        fp = np.memmap(mmap_path, dtype="float32", mode="w+",
                       shape=(n, EMB_DIM))
        with open(fp_path, "w") as f:
            f.write(fp_now)

    if start_idx >= n:
        print("  Already complete, skipping encoding.")
    else:
        total_batches = (n + batch_size - 1) // batch_size
        t0 = time.time()
        for i in range(start_idx, n, batch_size):
            batch_num = i // batch_size
            if batch_num % 100 == 0:
                elapsed = time.time() - t0
                rate = max(i - start_idx, 1) / max(elapsed, 1)
                remaining = (n - i) / max(rate, 0.01)
                print(f"  Batch {batch_num + 1}/{total_batches} "
                      f"({rate:.1f} doc/s, ~{remaining / 60:.0f} min left)")
                gc.collect()

            batch = texts[i : i + batch_size]
            # Replace None/NaN with empty string
            batch = [str(t) if t and str(t) != "nan" else "" for t in batch]
            inputs = tokenizer(batch, padding=True, truncation=True,
                               return_tensors="pt", max_length=512)
            with torch.no_grad():
                output = model(**inputs)
            embeddings = output.last_hidden_state[:, 0, :].numpy()
            fp[i : i + len(batch)] = embeddings
            fp.flush()
            del inputs, output, embeddings

        print(f"  Encoded {n} texts in {time.time() - t0:.1f}s")

    arr = np.array(fp)
    del fp
    np.save(output_path, arr)
    print(f"  Saved {output_path}  shape: {arr.shape}")
    if os.path.exists(mmap_path):
        os.remove(mmap_path)
    if os.path.exists(fp_path):
        os.remove(fp_path)
    del arr
    gc.collect()

# =============================================================================
# PART 5: Encode
# =============================================================================
print(f"\nEncoding {len(std_texts)} standards...")
encode_to_disk(std_texts, os.path.join(EMB_DIR, "std_embeddings.npy"))
del std_texts
gc.collect()

print(f"\nEncoding {len(pat_texts)} patents...")
encode_to_disk(pat_texts, os.path.join(EMB_DIR, "pat_embeddings.npy"))
del pat_texts
gc.collect()

print("\nDone! Now run 07_similarity.py.")
