"""
04: Make SPECTER2 embeddings of the standards and patents

The text is title + [SEP] + abstract (for standards: summary and application).
Only patents from priority years 2015-2022 are embedded, since step 05 uses no
other years. All standards are embedded.

Needs ai_standards_cleaned.csv (step 02), ai_patents_translated.parquet
(step 03c) and the pyarrow package. Countries are added at step 06.

Saves in data/embeddings/:
  std_embeddings.npy, pat_embeddings.npy   the embeddings
  standards_meta.csv, patents_meta.csv     numbers and year, in the same row order

Uses the graphics card if PyTorch can (see Practical notes in the README),
otherwise the processor.

Can be stopped and started again. The half-finished file is kept in
data/embeddings_unfinished/ in the project folder, not in the shared folder, so
OneDrive does not upload it again and again. If the texts have changed since, the
script stops and asks you to delete that file.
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
WORK_DIR = os.path.join(PROJECT_DIR, "data", "embeddings_unfinished")
os.makedirs(EMB_DIR, exist_ok=True)
os.makedirs(WORK_DIR, exist_ok=True)

DEVICE = "cuda" if torch.cuda.is_available() else "cpu"
BATCH_SIZE = 32 if DEVICE == "cuda" else 8
YEARS = range(2015, 2023)   # priority years of the patents, same as in step 05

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

meta_cols = ["original_id", "standard_name", "year", "organization"]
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
    raise SystemExit(f"{pat_file} not found: run step 03c first.")
import pyarrow.parquet as pq
available = pq.read_schema(pat_file).names
missing = [c for c in ["appln_id", "docdb_family_id", "title_final", "abstract_final"] if c not in available]
if missing:
    raise SystemExit(f"{pat_file} lacks {missing}: run step 03c again.")
wanted = ["appln_id", "docdb_family_id", "title_final", "abstract_final",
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

# Family priority year (step 03, one application per family); older files
# without it fall back to the application's own filing year.
year_col = next((c for c in YEAR_COLS if c in pat.columns), None)
if year_col is None:
    raise SystemExit(f"{pat_file} has no year column: run step 03c again.")
print(f"  Year column: {year_col}")
pat = pat[pat[year_col].isin(YEARS)].reset_index(drop=True)
print(f"  {len(pat)} patents from {YEARS[0]}-{YEARS[-1]}")

# Drop patents with no abstract (as before: a title alone is too thin)
pat = pat[pat[abs_col].notna() & (pat[abs_col] != "")].reset_index(drop=True)
print(f"  {len(pat)} patents with abstracts")

# Report text still in another language (not yet translated by step 03c)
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

pat_meta = pat[["appln_id", "docdb_family_id"]].copy()
pat_meta["year"] = pat[year_col].values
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
model.to(DEVICE)
print("  Runs on: " + (torch.cuda.get_device_name(0) if DEVICE == "cuda"
                       else "the processor (slow: days for all patents)"))

sample = tokenizer(["test"], padding=True, truncation=True,
                   return_tensors="pt", max_length=512).to(DEVICE)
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


def finished_rows(mat, chunk=10000):
    """True for rows with real numbers. A row that is not written, or only partly,
    has at least 256 zeros; a finished one can have a single 0 by chance."""
    parts = [mat[i : i + chunk] for i in range(0, len(mat), chunk)]
    return np.concatenate([((m == 0).sum(axis=1) < 10) & np.isfinite(m).all(axis=1)
                           for m in parts])


def encode_to_disk(texts, output_path, batch_size=BATCH_SIZE):
    n = len(texts)
    mmap_path = os.path.join(WORK_DIR, os.path.basename(output_path) + ".mmap")
    fp_path = mmap_path + ".fingerprint"
    fp_now = fingerprint(texts)

    # Texts of similar length go together, since a batch takes as long as its
    # longest text. Longest first. Each embedding is saved in the text's own row.
    length = np.array([len(t) for t in texts])
    todo = np.argsort(-length, kind="stable")

    if os.path.exists(mmap_path):
        saved = open(fp_path).read().strip() if os.path.exists(fp_path) else None
        if saved != fp_now:
            raise SystemExit(
                f"{mmap_path} is from a run with different texts (or has no "
                f"fingerprint). Remove it to start this encoding from scratch.")
        fp = np.memmap(mmap_path, dtype="float32", mode="r+", shape=(n, EMB_DIM))
        todo = todo[~finished_rows(fp)[todo]]
        print(f"  Continues: {n - len(todo):,} of {n:,} are already done")
    else:
        with open(fp_path, "w") as f:
            f.write(fp_now)
        fp = np.memmap(mmap_path, dtype="float32", mode="w+", shape=(n, EMB_DIM))

    t0 = last_print = time.time()
    chars_left = chars_total = length[todo].sum()
    for i in range(0, len(todo), batch_size):
        rows = todo[i : i + batch_size]
        inputs = tokenizer([texts[j] for j in rows], padding=True, truncation=True,
                           return_tensors="pt", max_length=512).to(DEVICE)
        with torch.no_grad():
            output = model(**inputs)
        fp[rows] = output.last_hidden_state[:, 0, :].cpu().numpy()
        chars_left -= length[rows].sum()

        if time.time() - last_print > 60:
            fp.flush()
            last_print = time.time()
            speed = (chars_total - chars_left) / (last_print - t0)
            print(f"  {n - len(todo) + i + len(rows):,} of {n:,} done, about "
                  f"{chars_left / speed / 3600:.1f} hours left", flush=True)
    fp.flush()
    print(f"  Encoded {len(todo):,} texts in {(time.time() - t0) / 60:.1f} minutes")

    # Every row must be written, with real numbers
    ok = finished_rows(fp)
    if not ok.all():
        raise SystemExit(f"{(~ok).sum()} embeddings are empty or broken. "
                         "Run the script again: it redoes only those.")
    np.save(output_path, fp)
    print(f"  Saved {output_path}  shape: {fp.shape}")
    del fp
    gc.collect()
    os.remove(mmap_path)
    os.remove(fp_path)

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

print("\nDone! Now run 05_similarity.py.")
