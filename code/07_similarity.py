"""
07: Cosine similarity between patent and standard embeddings (SPECTER2).

For each patent, computes similarity against standards published at least
LAG years after the patent's filing year.

Only technical standards are used: those with compare_with_patents = TRUE in
data/ai_standards_final.csv (made by 02c_ai_standards_merge.R).

Produces both raw and mean-centered similarity measures. Mean-centering
removes embedding anisotropy (the "narrow cone" effect in BERT-family
models), giving wider spread and more discriminative cross-country
variation.

Usage:
  python 07_similarity.py                   # default lags 1,2,3,5
  python 07_similarity.py --lag 2
  python 07_similarity.py --lag 1 2 3 5     # explicit

Output:
  data/similarity/patent_similarity_lag{N}.csv

Each file contains one row per patent with:
  appln_id, year, country,
  sim_max, sim_mean,                     (raw cosine)
  sim_max_centered, sim_mean_centered,   (mean-centered cosine)
  n_standards
"""

import argparse
import os
import time
import numpy as np
import pandas as pd

# Where the data is: the folder named in data_path.txt, or data/ in the project
PROJECT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA_DIR = os.path.join(PROJECT_DIR, "data")
PATH_FILE = os.path.join(PROJECT_DIR, "data_path.txt")
if os.path.exists(PATH_FILE):
    with open(PATH_FILE, encoding="utf-8-sig") as f:
        DATA_DIR = f.readline().strip()
EMB_DIR = os.path.join(DATA_DIR, "embeddings")
SIM_DIR = os.path.join(DATA_DIR, "similarity")
STANDARDS_PATH = os.path.join(DATA_DIR, "ai_standards_final.csv")
os.makedirs(SIM_DIR, exist_ok=True)

CHUNK_SIZE = 5000

def norm_rows(mat):
    norms = np.linalg.norm(mat, axis=1, keepdims=True)
    norms[norms == 0] = 1
    return mat / norms

# =============================================================================
# PART 1: Load embeddings and metadata
# =============================================================================
def load_data():
    print("Loading embeddings...")
    pat_emb = np.load(os.path.join(EMB_DIR, "pat_embeddings.npy"), mmap_mode="r")
    std_emb = np.load(os.path.join(EMB_DIR, "std_embeddings.npy"), mmap_mode="r")
    print(f"  Patents:   {pat_emb.shape[0]} x {pat_emb.shape[1]}")
    print(f"  Standards: {std_emb.shape[0]} x {std_emb.shape[1]}")

    pat_meta = pd.read_csv(os.path.join(EMB_DIR, "patents_meta.csv"))
    std_meta = pd.read_csv(os.path.join(EMB_DIR, "standards_meta.csv"))

    assert len(pat_meta) == pat_emb.shape[0], "Patent count mismatch"
    assert len(std_meta) == std_emb.shape[0], "Standards count mismatch"

    pat_raw = np.array(pat_emb)
    std_raw = np.array(std_emb)
    del pat_emb, std_emb

    # Keep only the technical standards
    if not os.path.exists(STANDARDS_PATH):
        raise SystemExit("ai_standards_final.csv not found. "
                         "Run 02c_ai_standards_merge.R first.")
    standards = pd.read_csv(STANDARDS_PATH)
    assert standards["id"].is_unique, "Same id twice in ai_standards_final.csv"
    if set(std_meta["id"]) != set(standards["id"]):
        raise SystemExit(
            "The embedded standards are not the same as in "
            "ai_standards_final.csv. "
            "Run 06_embeddings_specter.py again on the current "
            "ai_standards_cleaned.csv.")
    keep = std_meta["id"].isin(
        standards.loc[standards["compare_with_patents"], "id"]).to_numpy()
    std_raw = std_raw[keep]
    std_meta = std_meta[keep].reset_index(drop=True)
    print(f"  Compared with patents: {keep.sum()} technical standards")

    # Raw: L2-normalise for cosine similarity via dot product
    print("Normalising (raw)...")
    pat_norm = norm_rows(pat_raw)
    std_norm = norm_rows(std_raw)

    # Mean-centered: subtract shared centroid, then normalise
    print("Normalising (mean-centered)...")
    n_pat, n_std = len(pat_raw), len(std_raw)
    centroid = (pat_raw.sum(axis=0) + std_raw.sum(axis=0)) / (n_pat + n_std)
    pat_centered = norm_rows(pat_raw - centroid)
    std_centered = norm_rows(std_raw - centroid)
    del pat_raw, std_raw

    return (pat_norm, std_norm, pat_centered, std_centered,
            pat_meta, std_meta)

# =============================================================================
# PART 2: Compute similarity for a given lag
# =============================================================================
def compute_similarity(pat_norm, std_norm, pat_centered, std_centered,
                       pat_meta, std_meta, lag):
    pat_years = pat_meta["year"].values
    std_years = std_meta["year"].values

    std_has_year = ~np.isnan(std_years)
    n_no_year = (~std_has_year).sum()
    if n_no_year > 0:
        print(f"  Note: {n_no_year} standards have no year — excluded from "
              f"time-lagged matching")

    n_patents = len(pat_norm)
    sim_sum = np.zeros(n_patents)
    sim_max = np.full(n_patents, -np.inf)
    csim_sum = np.zeros(n_patents)
    csim_max = np.full(n_patents, -np.inf)
    sim_count = np.zeros(n_patents, dtype=np.int64)

    t0 = time.time()
    unique_std_years = sorted(set(std_years[std_has_year].astype(int)))

    for s_year in unique_std_years:
        std_idx = np.where((std_years == s_year) & std_has_year)[0]
        pat_idx = np.where(pat_years <= s_year - lag)[0]

        if len(pat_idx) == 0 or len(std_idx) == 0:
            continue

        std_block = std_norm[std_idx]
        cstd_block = std_centered[std_idx]

        for start in range(0, len(pat_idx), CHUNK_SIZE):
            idx = pat_idx[start : start + CHUNK_SIZE]

            # Raw similarity
            sim_mat = pat_norm[idx] @ std_block.T
            sim_sum[idx] += sim_mat.sum(axis=1)
            sim_max[idx] = np.maximum(sim_max[idx], sim_mat.max(axis=1))

            # Centered similarity
            csim_mat = pat_centered[idx] @ cstd_block.T
            csim_sum[idx] += csim_mat.sum(axis=1)
            csim_max[idx] = np.maximum(csim_max[idx], csim_mat.max(axis=1))

            sim_count[idx] += sim_mat.shape[1]

    elapsed = time.time() - t0
    print(f"  Computed in {elapsed:.1f}s")

    mask = sim_count > 0
    safe_count = np.where(mask, sim_count, 1)
    result = pat_meta.copy()
    result["sim_max"] = np.where(mask, sim_max, np.nan)
    result["sim_mean"] = np.where(mask, sim_sum / safe_count, np.nan)
    result["sim_max_centered"] = np.where(mask, csim_max, np.nan)
    result["sim_mean_centered"] = np.where(mask, csim_sum / safe_count, np.nan)
    result["n_standards"] = sim_count

    n_matched = mask.sum()
    n_dropped = (~mask).sum()
    print(f"  {n_matched} patents matched, {n_dropped} had no eligible standards")

    return result

# =============================================================================
# PART 3: Main
# =============================================================================
def main():
    parser = argparse.ArgumentParser(
        description="Compute patent-standard cosine similarity with time lag")
    parser.add_argument("--lag", type=int, nargs="+", default=[1, 2, 3, 5],
                        help="Lag(s) in years (default: 1 2 3 5). "
                             "E.g. --lag 1 2 3 5")
    args = parser.parse_args()

    (pat_norm, std_norm, pat_centered, std_centered,
     pat_meta, std_meta) = load_data()

    for lag in args.lag:
        print(f"\n=== LAG = {lag} year(s) ===")
        print(f"  Matching patents filed >= {lag} year(s) before standard "
              f"publication")
        result = compute_similarity(
            pat_norm, std_norm, pat_centered, std_centered,
            pat_meta, std_meta, lag)

        outfile = os.path.join(SIM_DIR, f"patent_similarity_lag{lag}.csv")
        result.to_csv(outfile, index=False)
        print(f"  Saved to {outfile}")

    print("\nDone!")

if __name__ == "__main__":
    main()
