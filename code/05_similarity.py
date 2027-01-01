"""
05: Cosine similarity between each patent and the technical standards
published after it

Needs the embeddings (step 04) and ai_standards_final.csv (step 02c). Uses
patents from priority years 2015-2022 and standards with
compare_with_patents = TRUE. Countries and actors come in at step 06.

Saves in data/similarity/:
  patent_similarity.parquet   one row per patent, window and set of standards
  patent_placebo.parquet      the same patents (2020-2022) compared with standards
                              before and after them

Columns in both:
  n_standards             number of standards in the window
  sim_top1, _top5, _top10 mean of the 1, 5 or 10 most similar standards. Empty if
                          the window has fewer standards than that
  sim_top1_separate, ...  the same after subtracting the patents' mean from the
                          patents and the standards' mean from the standards.
                          Takes away the general technical language they share.
                          sim_top5_separate is the main measure
  sim_top5_centered       top 5 after subtracting one mean for both. Almost only
                          the patents' mean (first file only)
"""

import os
import time
from math import comb
import numpy as np
import pandas as pd
import pyarrow as pa
import pyarrow.parquet as pq

# --- Settings ---------------------------------------------------------------
YEARS = range(2015, 2023)             # priority years of the patents
TOP = (1, 5, 10)

# Standards published from year t + first to year t + last (None = no end),
# where t is the priority year of the patent
WINDOWS = {
    "lag1": (1, None), "lag2": (2, None), "lag3": (3, None), "lag4": (4, None),
    "years1-2": (1, 2), "years3-4": (3, 4),       # robustness: fixed windows
}
LEAVE_OUT = ["IEEE", "ETSI"]          # robustness: without these organisations

PLACEBO_YEARS = range(2020, 2023)
PLACEBO_WIDTHS = (1, 2)               # years before and after
PLACEBO_ORGS = ["all", "ITU-T", "IEEE", "ISO/IEC"]

CHUNK_SIZE = 20000                    # patents at a time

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


# =============================================================================
# PART 1: Load embeddings and metadata
# =============================================================================
def norm_rows(mat):
    norms = np.linalg.norm(mat, axis=1, keepdims=True)
    if (norms == 0).any() or not np.isfinite(norms).all():
        raise SystemExit("Empty or broken embeddings: run step 04 again.")
    return mat / norms


def load_standards():
    emb = np.load(os.path.join(EMB_DIR, "std_embeddings.npy"))
    meta = pd.read_csv(os.path.join(EMB_DIR, "standards_meta.csv"))
    assert len(meta) == len(emb), "Standards count mismatch"

    if not os.path.exists(STANDARDS_PATH):
        raise SystemExit("ai_standards_final.csv not found. "
                         "Run 02c_ai_standards_merge.R first.")
    final = pd.read_csv(STANDARDS_PATH)
    # A standard is identified by the number from ITU and the name, because two
    # standards can have the same number
    key = ["original_id", "standard_name"]
    meta_keys = pd.MultiIndex.from_frame(meta[key])
    final_keys = pd.MultiIndex.from_frame(final[key])
    assert final_keys.is_unique, "Same standard twice in ai_standards_final.csv"
    if set(meta_keys) != set(final_keys):
        raise SystemExit(
            "The embedded standards are not the same as in "
            "ai_standards_final.csv. Run 04_embeddings_specter.py again on the "
            "current ai_standards_cleaned.csv.")
    # Year and organisation from the final file, in the order of the embeddings
    final = final.set_index(final_keys).loc[meta_keys].reset_index(drop=True)
    assert final["year"].notna().all(), "Standard without a year"
    keep = final["compare_with_patents"].to_numpy(dtype=bool)
    print(f"Standards: {keep.sum()} technical of {len(final)}")
    return emb[keep].astype("float32"), final[keep].reset_index(drop=True)


def load_patents():
    # Read from disk piece by piece, since the file is several GB
    emb = np.load(os.path.join(EMB_DIR, "pat_embeddings.npy"), mmap_mode="r")
    meta = pd.read_csv(os.path.join(EMB_DIR, "patents_meta.csv"))
    assert len(meta) == len(emb), "Patent count mismatch"
    if "docdb_family_id" not in meta.columns:
        raise SystemExit("patents_meta.csv has no docdb_family_id: run step 04 again.")
    assert meta["docdb_family_id"].is_unique, "Same family twice in patents_meta.csv"
    n = meta["year"].isin(YEARS).sum()
    print(f"Patents:   {n:,} from {YEARS[0]}-{YEARS[-1]} of {len(meta):,}")
    return emb, meta


def chunks(meta, year):
    rows = np.flatnonzero(meta["year"].to_numpy() == year)
    for start in range(0, len(rows), CHUNK_SIZE):
        yield rows[start:start + CHUNK_SIZE]


def mean_embedding(emb, meta, std):
    """Mean of the patents and standards that are compared."""
    total, n = std.sum(axis=0, dtype="float64"), len(std)
    for year in YEARS:
        for rows in chunks(meta, year):
            total += np.asarray(emb[rows]).sum(axis=0, dtype="float64")
            n += len(rows)
    return (total / n).astype("float32")


def separate_means(emb, meta, std):
    """Mean of the patents and mean of the standards, all with length 1."""
    total, n = np.zeros(emb.shape[1]), 0
    for year in YEARS:
        for rows in chunks(meta, year):
            total += norm_rows(np.asarray(emb[rows], dtype="float32")).sum(
                axis=0, dtype="float64")
            n += len(rows)
    return (total / n).astype("float32"), norm_rows(std).mean(axis=0)


# =============================================================================
# PART 2: From similarities to one number per patent
# =============================================================================
def sort_desc(sim):
    return -np.sort(-sim, axis=1)


def top_mean(sim_sorted, n):
    """Mean of the n highest; empty if there are fewer than n standards."""
    if sim_sorted.shape[1] < n:
        return np.full(len(sim_sorted), np.nan, dtype="float32")
    return sim_sorted[:, :n].mean(axis=1)


def top_mean_equal(sim_sorted, n, m):
    """What top_mean would be on average if only m of the standards, drawn at
    random, were in the window. Calculated exactly, without drawing."""
    N = sim_sorted.shape[1]
    if m < n:
        return np.full(len(sim_sorted), np.nan, dtype="float32")
    # Probability that the standard with rank i is drawn and is among the n highest
    weights = [sum(comb(i, j) * comb(N - 1 - i, m - 1 - j)
                   for j in range(min(n, m, i + 1))) / comb(N, m)
               for i in range(N)]
    return (sim_sorted @ np.array(weights)).astype("float32") / n


def save_parts(path, parts):
    """Write one table at a time, under a temporary name until it is complete."""
    writer, n = None, 0
    for df in parts:
        table = pa.Table.from_pandas(df, preserve_index=False)
        if writer is None:
            writer = pq.ParquetWriter(path + ".tmp", table.schema, compression="zstd")
        writer.write_table(table)
        n += len(df)
    if writer is None:
        raise SystemExit("No patents from these years.")
    writer.close()
    os.replace(path + ".tmp", path)
    print(f"Saved {path} ({n:,} rows)")


# =============================================================================
# PART 3: Main file
# =============================================================================
def similarity_parts(emb, meta, std, std_info):
    center = mean_embedding(emb, meta, std)
    std_norm, std_centered = norm_rows(std), norm_rows(std - center)
    pat_mean, std_mean = separate_means(emb, meta, std)
    std_separate = norm_rows(std_norm - std_mean)
    std_year = std_info["year"].to_numpy()
    sets = {
        "all technical": np.ones(len(std), dtype=bool),
        "without " + " and ".join(LEAVE_OUT):
            ~std_info["organization"].isin(LEAVE_OUT).to_numpy(),
    }

    for year in YEARS:
        t0 = time.time()
        in_window = {
            w: (std_year >= year + first) &
               (std_year <= (year + last if last else np.inf))
            for w, (first, last) in WINDOWS.items()}
        print(f"  {year}: standards " + ", ".join(
            f"{w} {m.sum()}" for w, m in in_window.items()), end="", flush=True)

        for rows in chunks(meta, year):
            pat = np.asarray(emb[rows], dtype="float32")
            pat_norm = norm_rows(pat)
            sim = pat_norm @ std_norm.T
            sim_separate = norm_rows(pat_norm - pat_mean) @ std_separate.T
            sim_centered = norm_rows(pat - center) @ std_centered.T
            for set_name, in_set in sets.items():
                for w, in_w in in_window.items():
                    cols = in_set & in_w
                    s = sort_desc(sim[:, cols])
                    s_separate = sort_desc(sim_separate[:, cols])
                    out = meta.loc[rows, ["docdb_family_id", "appln_id", "year"]].copy()
                    out["standards"] = set_name
                    out["window"] = w
                    out["n_standards"] = int(cols.sum())
                    for n in TOP:
                        out[f"sim_top{n}"] = top_mean(s, n)
                        out[f"sim_top{n}_separate"] = top_mean(s_separate, n)
                    out["sim_top5_centered"] = top_mean(
                        sort_desc(sim_centered[:, cols]), 5)
                    yield out
        print(f" ({time.time() - t0:.0f}s)")


# =============================================================================
# PART 4: Placebo
# Forward = standards from the years after the patent, backward = before it.
# There are more standards after than before, and the top 5 of many is higher
# than the top 5 of few. So sim_top1_equal and sim_top5_equal show what the two
# sides would be with the same number of standards (n_equal, the smaller side).
# Use these to compare forward with backward.
# =============================================================================
def placebo_parts(emb, meta, std, std_info):
    std_norm = norm_rows(std)
    pat_mean, std_mean = separate_means(emb, meta, std)
    std_separate = norm_rows(std_norm - std_mean)
    std_year = std_info["year"].to_numpy()
    std_org = std_info["organization"].to_numpy()

    for year in PLACEBO_YEARS:
        for rows in chunks(meta, year):
            pat_norm = norm_rows(np.asarray(emb[rows], dtype="float32"))
            sim = pat_norm @ std_norm.T
            sim_separate = norm_rows(pat_norm - pat_mean) @ std_separate.T
            for org in PLACEBO_ORGS:
                in_org = np.ones(len(std), dtype=bool) if org == "all" else std_org == org
                for width in PLACEBO_WIDTHS:
                    side = {
                        "forward": in_org & (std_year > year) & (std_year <= year + width),
                        "backward": in_org & (std_year < year) & (std_year >= year - width)}
                    n_equal = int(min(c.sum() for c in side.values()))
                    for direction, cols in side.items():
                        s = sort_desc(sim[:, cols])
                        s_separate = sort_desc(sim_separate[:, cols])
                        out = meta.loc[rows, ["docdb_family_id", "appln_id", "year"]].copy()
                        out["organization"] = org
                        out["width"] = width
                        out["direction"] = direction
                        out["n_standards"] = int(cols.sum())
                        out["n_equal"] = n_equal
                        for n in TOP:
                            out[f"sim_top{n}"] = top_mean(s, n)
                            out[f"sim_top{n}_separate"] = top_mean(s_separate, n)
                        for n in (1, 5):
                            out[f"sim_top{n}_equal"] = top_mean_equal(s, n, n_equal)
                            out[f"sim_top{n}_separate_equal"] = top_mean_equal(
                                s_separate, n, n_equal)
                        yield out


def main():
    std, std_info = load_standards()
    emb, meta = load_patents()
    os.makedirs(SIM_DIR, exist_ok=True)

    print("\nSimilarity to later standards...")
    save_parts(os.path.join(SIM_DIR, "patent_similarity.parquet"),
               similarity_parts(emb, meta, std, std_info))
    print("\nPlacebo...")
    save_parts(os.path.join(SIM_DIR, "patent_placebo.parquet"),
               placebo_parts(emb, meta, std, std_info))
    print("\nDone!")


if __name__ == "__main__":
    main()
