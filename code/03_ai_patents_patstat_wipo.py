# Generated from 03_ai_patents_patstat_wipo.ipynb: edit the notebook, not this file.

"""
AI Patent Extraction from PATSTAT using the WIPO Technology Trends Methodology
===============================================================================

Run this notebook inside EPO's Technology Intelligence Platform (TIP),
which provides JupyterLab access to PATSTAT Global.

Source: WIPO (2019), Technology Trends 2019: Artificial Intelligence,
data collection method, section 7 (search strings):
  https://www.wipo.int/documents/d/technology-trends/docs-en-techtrends_ai_methodology.pdf

The WIPO query is the union of three blocks, counted by patent family:
  Block 1: AI-specific CPC codes (no keywords needed)
  Block 2: AI-specific keywords (K1) on their own
  Block 3: broader CPC/IPC codes AND AI-related keywords (K2)

Codes retired since 2019 are replaced using the official CPC and IPC
concordances (PART 1d, 1e). One representative application is kept per
DOCDB family, with titles, abstracts, applicants and inventor country,
exported as a CSV for the similarity pipeline.

The previous version (simplified PATENTSCOPE website list, application-level)
is kept in archive/03_ai_patents_patstat_wipo_website_list.ipynb.
"""


import os
import pandas as pd
from sqlalchemy import text
from epo.tipdata.patstat import PatstatClient


ENV = "PROD"
OUTDIR = f"patstat_ai_{ENV.lower()}"
os.makedirs(OUTDIR, exist_ok=True)

client = PatstatClient(env=ENV)
session = client.orm()

# Sanity check
n = session.execute(text(
    "SELECT COUNT(*) FROM tls201_appln WHERE appln_filing_year = 2020"
)).scalar()
print(f"{ENV}: {n:,} applications filed in 2020")


def run_query(sql):
    result = session.execute(text(sql))
    return pd.DataFrame(result.fetchall(), columns=result.keys())


# ============================================================================
# PART 1: The WIPO 2019 AI query (codes and keywords as in the report)
# ============================================================================
#
# Code notation, translated from the report's Orbit syntax:
#   "G06N3/*"              whole main group           (Orbit: G06N-003)
#   "G06V*"                whole subclass
#   "G06F9/44+"            the code and every code starting with it
#   "G06N5/003:G06N5/027"  range in scheme order, including the upper code's
#                          subdivisions               (Orbit: A:B)
#   "G06T3/4046"           that code only
#
# The report also used Japanese FI codes (C3) and F-terms (C4) in Block 3.
# PATSTAT has neither, so they are left out.

# --- PART 1a: Block 1 — AI-specific CPC codes (report, section 7) ----------
BLOCK1_CPC = [
    "Y10S706/*", "G06N3/*", "G06N5/003:G06N5/027", "G06N7/005:G06N7/06",
    "G06N99/005", "G06T2207/20081", "G06T2207/20084", "G06T3/4046",
    "G06T9/002", "G06F17/16",
    "G05B13/027", "G05B13/0275", "G05B13/028", "G05B13/0285",
    "G05B13/029", "G05B13/0295", "G05B2219/33002", "G05D1/0088",
    "G06K9/*", "G10L15/*", "G10L17/*",
    "G06F17/27:G06F17/2795", "G06F17/28:G06F17/289",
    "G06F17/30029:G06F17/30035", "G06F17/30247:G06F17/30262",
    "G06F17/30401", "G06F17/3043", "G06F17/30522:G06F17/3053",
    "G06F17/30654", "G06F17/30663", "G06F17/30666", "G06F17/30669",
    "G06F17/30672", "G06F17/30684", "G06F17/30687", "G06F17/3069",
    "G06F17/30702", "G06F17/30705:G06F17/30713",
    "G06F17/30731:G06F17/30737", "G06F17/30743:G06F17/30746",
    "G06F17/30784:G06F17/30814",
    "G06F19/24", "G06F19/707", "G01R31/2846:G01R31/2848",
    "G01N2201/1296", "G01N29/4481", "G01N33/0034", "G01R31/3651",
    "G01S7/417", "G06N3/004:G06N3/008", "G06F11/1476", "G06F11/2257",
    "G06F11/2263", "G06F15/18", "G06F2207/4824", "G06K7/1482",
    "G06N7/046", "G11B20/10518", "G10H2250/151", "G10H2250/311",
    "G10K2210/3024", "H01J2237/30427", "H01M8/04992", "H02H1/0092",
    "H02P21/0014", "H02P23/0018", "H03H2017/0208", "H03H2222/04",
    "H04L2012/5686", "H04L2025/03464", "H04L2025/03554", "H04L25/0254",
    "H04L25/03165", "H04L41/16", "H04L45/08", "H04N21/4662:H04N21/4666",
    "H04Q2213/054", "H04Q2213/13343", "H04Q2213/343", "H04R25/507",
    "G08B29/186", "B60G2600/1876", "B60G2600/1878", "B60G2600/1879",
    "B64G2001/247", "E21B2041/0028", "B23K31/006", "B29C2945/76979",
    "B29C66/965", "B25J9/161", "A61B5/7264:A61B5/7267", "Y10S128/924",
    "Y10S128/925", "F02D41/1405", "F03D7/046", "F05B2270/707",
    "F05B2270/709", "F16H2061/0081", "F16H2061/0084", "B60W30/06",
    "B60W30/10:B60W30/12", "B60W30/14:B60W30/17", "B62D15/0285",
    "G06T2207/30248:G06T2207/30268", "G06T2207/30236", "G05D1/*",
    "A61B5/7267", "F05D2270/709", "G10K2210/3038", "G10L25/30",
    "H04N21/4666", "A63F13/67", "G06F17/2282",
]


# --- PART 1b: Block 2 — AI-specific keywords K1 (report, section 7) --------
#
# The report searched title, abstract, objective and claims (BI/OBJ/CLMS) in
# Questel Orbit. PATSTAT has titles and abstracts; both are searched,
# lower-cased, for every application in the family. Orbit operators become
# regular expressions:
#   +      any number of characters     network+   -> networks
#   ?      zero or one character        model?     -> model, models
#   #      exactly one character        connectionis#
#   nW     up to n words between, in this order
#   nD     up to n words between, either order
#   _ / -  joined or hyphenated forms   deep_learning+ -> deeplearning
#   words next to each other (no operator) must be adjacent
# Words match whole: "supervised learning" does not match "unsupervised
# learning" (which has its own entry).

WORD = "[a-z0-9]"
GAP = "[^a-z0-9]+"          # spaces, hyphens or punctuation between words


class Rx(str):
    """A string that is already a regular expression."""


def term(word):
    """One Orbit word, with its truncation symbols, as a regex."""
    out = ""
    for ch in word.lower():
        if ch == "+":
            out += WORD + "*"
        elif ch == "?":
            out += WORD + "?"
        elif ch == "#":
            out += WORD
        elif ch in "_-":
            out += "[^a-z0-9]?"
        else:
            out += ch
    return out


def rx(x):
    """Orbit words separated by spaces (adjacent words) -> regex."""
    return x if isinstance(x, Rx) else Rx(GAP.join(term(w) for w in x.split()))


def any_of(*xs):
    return Rx("(" + "|".join(rx(x) for x in xs) + ")")


def near(a, b, n):
    """Orbit 'a nW b': b after a, with at most n words between."""
    return Rx(f"{rx(a)}({GAP}{WORD}+){{0,{n}}}{GAP}{rx(b)}")


def near_any_order(a, b, n):
    """Orbit 'a nD b': as near(), in either order."""
    return any_of(near(a, b, n), near(b, a, n))


def keyword_regex(entries):
    """One regex matching any entry as whole words."""
    body = "|".join(rx(e) for e in entries)
    return f"(^|[^a-z0-9])({body})([^a-z0-9]|$)"


K1 = [
    near(any_of("artific+", "computation+"), "intelligen+", 1),
    near("neural", "network+", 1), "neural_network+",
    near("bayes+", "network+", 1), "bayesian-network+", "bayesian_network+",
    "chatbot?",
    near("data", "mining+", 1),
    near("decision", "model?", 1),
    near("deep", "learning+", 1), "deep-learning+", "deep_learning+",
    near("genetic", "algorithm?", 1),
    near_any_order(near("inductive", "logic", 1), "programm+", 1),
    near("machine", "learning+", 1), "machine_learning+", "machine-learning+",
    near(near_any_order("natural", "language", 1),
         any_of("generation", "processing"), 1),
    near("reinforcement", "learning", 1),
    near("supervised", any_of("learning+", "training"), 1),
    "supervised-learning+", "supervised_learning+",
    near("swarm", "intelligen+", 1), "swarm-intelligen+", "swarm_intelligen+",
    near("unsupervised", any_of("learning+", "training"), 1),
    "unsupervised-learning+", "unsupervised_learning+",
    near("semi-supervised", any_of("learning+", "training"), 1),
    "semi-supervised-learning", "semi_supervised_learning+",
    "connectionis#",
    near("expert", "system?", 1),
    near("fuzzy", "logic?", 1),
    "transfer-learning", "transfer_learning", near("transfer", "learning", 1),
    near("learning", "algorithm?", 3),
    near("learning", "model?", 1),
    "support vector machine?", "random forest?", "decision tree?",
    "gradient tree boosting", "xgboost", "adaboost", "rankboost",
    "logistic regression", "stochastic gradient descent",
    "multilayer perceptron?", "latent semantic analysis",
    "latent dirichlet allocation", "multi-agent system?",
    "hidden markov model?",
]

K1_REGEX = keyword_regex(K1)
print(f"K1: {len(K1)} entries, regex {len(K1_REGEX):,} characters")


# --- PART 1c: Block 3 — broader codes, used only with K2 keywords ----------

# C1: CPC codes (report, section 7)
BLOCK3_CPC = [
    "G06T7/*", "G06T1/20", "G10L13/*", "G10L25/*", "G10L99/*",
    "G06F17/14:G06F17/148", "G06F17/153", "G10H2250/005:G10H2250/021",
    "G06F17/50", "G06Q30/02:G06Q30/0284", "G07C9/*", "G06F21/*",
]

# C2: IPC codes (report, section 7)
BLOCK3_IPC = [
    "A61B5/*", "A63F13/67", "B23K31/*", "B25J9/16:B25J9/20", "B29C65/*",
    "B60W30/06", "B60W30/10:B60W30/12", "B60W30/14:B60W30/17",
    "B62D15/02:B62D15/0295", "B64G1/24:B64G1/38", "E21B41/*",
    "F02D41/14:F02D41/16", "F03D7/04:F03D7/048", "F16H61/*",
    "G01N29/44:G01N29/52", "G01N33/*", "G01R31/28:G01R31/31937",
    "G01R31/36:G01R31/3696", "G01S7/41:G01S7/418", "G05B13/02:G05B13/048",
    "G05D1/*", "G06F9/44+", "G06F11/14:G06F11/1497", "G06F11/22:G06F11/277",
    "G06F15/18", "G06F17/14", "G06F17/15", "G06F17/16", "G06F17/20",
    "G06F17/27", "G06F17/28", "G06F19/24", "G06K7/14:G06K7/1495",
    "G06K9/*", "G06N3/*", "G06N5/*", "G06N7/*", "G06N99/*", "G06T1/20",
    "G06T1/40+", "G06T3/40:G06T3/4092", "G06T7/*", "G06T9/*",
    "G08B29/18:G08B29/28", "G10L13/*", "G10L15/*", "G10L17/*", "G10L25/*",
    "G10L99/*", "G11B20/10:G11B20/18", "G16H50/20", "H01M8/04992",
    "H02H1/*", "H02P21/*", "H02P23/*", "H03H17/02:H03H17/06",
    "H04L12/24+", "H04L12/70+", "H04L12/751+", "H04L25/02:H04L25/26",
    "H04L25/03:H04L25/03993", "H04N21/466:H04N21/4668", "H04R25/*",
    "G07C9/*", "G06F21/*",
]


# K2: AI-related keywords that must co-occur with a C1 or C2 code
# (report, section 7; same Orbit notation as K1)
K2 = [
    "clustering",
    "comput+ creativity",
    "descriptive model?",
    "inductive reasoning",
    "overfitting",
    near("predictive", any_of("analytics", "model?"), 1),
    near("target", "function?", 1),
    near_any_order(
        near_any_order(any_of("test", "training", "validation"), "data", 1),
        "set?", 1),
    "backpropagation?",
    "self-learning", "self_learning",
    "objective function?",
    "feature? selection",
    "embedding?",
    "active learning",
    "regression model?",
    near_any_order(any_of("stochastic", "probabilist+"),
                   any_of("approach+", "technique?", "method?", "algorithm?"), 2),
    "recommend+ system?",
    near(any_of("text", "speech", "hand_writing", "facial", "face?", "character?"),
         any_of("analysis", "analytic?", "recognition"), 1),
]

K2_REGEX = keyword_regex(K2)
print(f"K2: {len(K2)} entries, regex {len(K2_REGEX):,} characters")


# ============================================================================
# PART 1d: CPC codes that replaced retired codes from the 2019 query
# ============================================================================
#
# PATSTAT reclassifies old patents when CPC codes are retired, so retired
# codes in the report's query match little or nothing today.
# Sources (USPTO, accessed December 2026):
#   - List of Deleted Symbols, which names the Notice of Changes (NoC) for
#     every retired code
#   - the Revision Concordance List in each NoC, saying where the patents of a
#     retired code went
#   - the Symbol Origin List, giving the date each current code was created
#   https://www.uspto.gov/web/patents/classification/cpc/html/deleted-symbols-list.html
#
# Rule, to avoid overcounting recent years: a replacement code is included
# only if it was created in 2018 or later AND every code its patents came from
# is in the 2019 query (or is itself an included replacement). Indexing codes
# G06K2009/*, G06K2209/* and G05D2201/* are treated as part of G06K9 and G05D1,
# which they accompany. Each replacement goes into the block of the codes it
# came from.
#
# Not included because the new code also took patents from codes outside the
# query: G16B40 (also from G16B99, G16H50/80), G16C20/70 (G16C99),
# G16H50/50 (other G06F19 codes), E21B2200/22, B64G1/244, G06F30/12-30/398 and
# G06F2111-2119 (other G06F17/50 subgroups and G06F2217).

BLOCK1_CPC_NEW = [
    # G06K9/* -> all of G06V (NoC 1250, 2022.01)
    "G06V*",
    # G06K9/* -> G06F18 and G06F2218 (NoC 1382, 2023.01)
    "G06F18/*", "G06F2218/*",
    # G06N99/005, G06F15/18 -> G06N20 (NoC 574, 2019.01)
    "G06N20/*",
    # G05D1/* -> new indexing codes (NoC 1587, 2024.01)
    "G05D2101/*", "G05D2103/*", "G05D2105/*", "G05D2107/*", "G05D2109/*",
    "G05D2111/*",
    # B64G2001/247 -> B64G1/247 (NoC 1517); G01R31/3651 -> G01R31/367 (NoC 578)
    "B64G1/247", "G01R31/367",
    # G06F17/2282, G06F17/27*, G06F17/28* -> G06F40 (NoC 764, 2020.01)
    "G06F40/16", "G06F40/20", "G06F40/205", "G06F40/211", "G06F40/216",
    "G06F40/221", "G06F40/226", "G06F40/232", "G06F40/237", "G06F40/242",
    "G06F40/247", "G06F40/253", "G06F40/258", "G06F40/263", "G06F40/268",
    "G06F40/274", "G06F40/279", "G06F40/284", "G06F40/289", "G06F40/295",
    "G06F40/30", "G06F40/35", "G06F40/40", "G06F40/42", "G06F40/44",
    "G06F40/45", "G06F40/47", "G06F40/49", "G06F40/51", "G06F40/53",
    "G06F40/55", "G06F40/56", "G06F40/58",
    # G06F17/30xxx -> G06F16 (NoC 597, 2019.01). G06F16/3329+ also covers
    # G06F16/33295, split off G06F16/3329 in 2025.
    "G06F16/243", "G06F16/24522", "G06F16/2457", "G06F16/24573",
    "G06F16/24575", "G06F16/24578", "G06F16/3329+", "G06F16/3334",
    "G06F16/3335", "G06F16/3337", "G06F16/3338", "G06F16/3344",
    "G06F16/3346", "G06F16/3347", "G06F16/337", "G06F16/35", "G06F16/353",
    "G06F16/355", "G06F16/358", "G06F16/36", "G06F16/367", "G06F16/374",
    "G06F16/435", "G06F16/436", "G06F16/437", "G06F16/583", "G06F16/5838",
    "G06F16/5846", "G06F16/5854", "G06F16/5862", "G06F16/683", "G06F16/685",
    "G06F16/783", "G06F16/7834", "G06F16/7837", "G06F16/784", "G06F16/7844",
    "G06F16/7847", "G06F16/785", "G06F16/7854", "G06F16/7857", "G06F16/786",
    "G06F16/7864",
]

BLOCK3_CPC_NEW = [
    # G06F17/50 -> G06F30/00, G06F30/10 (NoC 770, 2020.01)
    "G06F30/00", "G06F30/10",
]


# ============================================================================
# PART 1e: IPC codes that replaced retired codes from the 2019 query (C2)
# ============================================================================
#
# Source: WIPO's IPC concordance lists, editions 2019.01-2026.01:
#   https://www.wipo.int/classifications/data/ipc/ITSupport_and_download_area/
# Same rule as PART 1d: a new code is included only if all its patents came
# from codes in the report's C2 list. Older patents can keep retired IPC
# codes, so the original codes stay in BLOCK3_IPC.
#
# Not included because they also took patents from other codes: G06F40/10-40/197
# (from G06F17/21-17/26), H04L45/00, H04L45/02, H04L47/00, G16B40, B60W60, H04B5.
# G06N10 (quantum computing, from G06N99/00) is left out as not AI.
# New G05D1 subgroups (2024) are already covered by "G05D1/*".

BLOCK3_IPC_NEW = [
    "G06V*",                         # G06K9 (2022.01), all of G06V
    "G06F18/*",                      # G06K9/00, G06K9/62 (2023.01)
    "G06N20/*",                      # G06N99/00, G06F15/18 (2019.01)
    "H04L41/*",                      # H04L12/24 (2022.01)
    "H04L45/18", "H04L45/24", "H04L45/243", "H04L45/28", "H04L45/76",
                                     # H04L12/70, H04L12/751 (2022.01)
    "G01R31/367+", "G01R31/37+", "G01R31/38+", "G01R31/39+",
                                     # G01R31/36 (2020.01)
    "G05D101/*", "G05D103/*", "G05D105/*", "G05D107/*", "G05D109/*",
    "G05D111/*",                     # G05D1 (2024.01)
    # G06F17/20 -> G06F40/00; G06F17/27 -> G06F40/20-40/35;
    # G06F17/28 -> G06F40/40-40/58 (2020.01)
    "G06F40/00", "G06F40/20", "G06F40/205", "G06F40/211", "G06F40/216",
    "G06F40/221", "G06F40/226", "G06F40/232", "G06F40/237", "G06F40/242",
    "G06F40/247", "G06F40/253", "G06F40/258", "G06F40/263", "G06F40/268",
    "G06F40/274", "G06F40/279", "G06F40/284", "G06F40/289", "G06F40/295",
    "G06F40/30", "G06F40/35", "G06F40/40", "G06F40/42", "G06F40/44",
    "G06F40/45", "G06F40/47", "G06F40/49", "G06F40/51", "G06F40/53",
    "G06F40/55", "G06F40/56", "G06F40/58",
]


# ============================================================================
# PART 2: Build SQL for PATSTAT Global
# ============================================================================
#
# Tables used:
#   tls201_appln          applications (appln_id, docdb_family_id, dates, ...)
#   tls202_appln_title    titles (appln_title, appln_title_lg)
#   tls203_appln_abstr    abstracts (appln_abstract, appln_abstract_lg)
#   tls206_person         persons
#   tls207_pers_appln     person-application link (applicants, inventors)
#   tls209_appln_ipc      IPC codes
#   tls224_appln_cpc      CPC codes
#
# Every block is evaluated over all applications in a DOCDB family, as in
# the report (which counted FamPat families): a family is in Block 3 if one
# member has a C1/C2 code and any member's title or abstract has a K2 word.
# ============================================================================


def sql_list(codes):
    """Format a Python list as a SQL IN clause string."""
    return ", ".join(f"'{c}'" for c in codes)


def pad_symbol(code):
    """Convert a CPC/IPC code to PATSTAT's layout, where the main group is
    right-aligned to 4 characters: 'G06N3/00' -> 'G06N   3/00'."""
    subclass, rest = code[:4], code[4:]
    if not rest:
        return code
    group, slash, subgroup = rest.partition("/")
    return f"{subclass}{group:>4}{slash}{subgroup}"


def parse_spec(spec):
    """('prefix', p) | ('range', lo, hi) | ('exact', c), all padded."""
    if spec.endswith(("*", "+")):
        return ("prefix", pad_symbol(spec.rstrip("*+")))
    if ":" in spec:
        lo, hi = spec.split(":")
        return ("range", pad_symbol(lo), pad_symbol(hi))
    return ("exact", pad_symbol(spec))


def code_sql(specs, column):
    """SQL condition: the code in `column` matches any of the specs."""
    prefixes, ranges, exact = set(), set(), set()
    for s in specs:
        kind, *v = parse_spec(s)
        {"prefix": prefixes, "range": ranges, "exact": exact}[kind].add(tuple(v))
    parts = [f"{column} LIKE '{p}%'" for (p,) in sorted(prefixes)]
    parts += [f"(RTRIM({column}) BETWEEN '{lo}' AND '{hi}' "
              f"OR {column} LIKE '{hi}%')" for lo, hi in sorted(ranges)]
    if exact:
        parts.append(f"RTRIM({column}) IN "
                     f"({sql_list(sorted(c for (c,) in exact))})")
    return "(" + " OR ".join(parts) + ")"


def code_matches(code, specs):
    """Python version of code_sql, for the self-tests."""
    c = pad_symbol(code)
    for s in specs:
        kind, *v = parse_spec(s)
        if kind == "prefix" and c.startswith(v[0]):
            return True
        if kind == "range" and (v[0] <= c <= v[1] or c.startswith(v[1])):
            return True
        if kind == "exact" and c == v[0]:
            return True
    return False


# --- Regular expressions: PATSTAT on TIP may be BigQuery or PostgreSQL -----
def detect_dialect():
    tests = {"bigquery": "SELECT REGEXP_CONTAINS('abc', 'b')",
             "postgres": "SELECT 'abc' ~ 'b'"}
    for name, sql in tests.items():
        try:
            if session.execute(text(sql)).scalar():
                return name
        except Exception:
            session.rollback()
    raise RuntimeError("No regular-expression function found in this database")


DIALECT = detect_dialect()
print(f"SQL dialect: {DIALECT}")


def regex_sql(column, pattern):
    # No quotes, backslashes or colons: SQLAlchemy text() reads ':name' as a
    # parameter, and backslashes are handled differently by the two dialects.
    assert not set(pattern) & set("'\\:"), "unsafe character in pattern"
    if DIALECT == "bigquery":
        return f"REGEXP_CONTAINS({column}, '{pattern}')"
    return f"({column} ~ '{pattern}')"


def run_chunked(query, ids, placeholder, chunk=20000, label="Chunk"):
    """Run a query with an IN ({placeholder}) list, in chunks of ids."""
    ids = list(ids)
    n = (len(ids) + chunk - 1) // chunk
    frames = []
    for i in range(0, len(ids), chunk):
        part = ", ".join(str(int(x)) for x in ids[i:i + chunk])
        frames.append(run_query(query.format(**{placeholder: part})))
        print(f"  {label} {i // chunk + 1}/{n} done")
    return pd.concat(frames, ignore_index=True)


# --- The family query: which DOCDB families are in Blocks 1, 2, 3 ---------

CPC = "cpc.cpc_class_symbol"
IPC = "ipc.ipc_class_symbol"

B1_COND      = code_sql(BLOCK1_CPC + BLOCK1_CPC_NEW, CPC)
B1_COND_2019 = code_sql(BLOCK1_CPC, CPC)
C1_COND      = code_sql(BLOCK3_CPC + BLOCK3_CPC_NEW, CPC)
C1_COND_2019 = code_sql(BLOCK3_CPC, CPC)
C2_COND      = code_sql(BLOCK3_IPC + BLOCK3_IPC_NEW, IPC)
C2_COND_2019 = code_sql(BLOCK3_IPC, IPC)

TEXT = ("LOWER(CONCAT(COALESCE(t.appln_title, ''), ' ', "
        "COALESCE(ab.appln_abstract, '')))")
K1_COND = regex_sql(TEXT, K1_REGEX)
K2_COND = regex_sql(TEXT, K2_REGEX)

# The *_2019 flags repeat the query with the report's codes only, to show
# how much the replacement codes add. They do not change the selection.
FAMILIES_SQL = f"""
WITH
cpc_fam AS (
  SELECT a.docdb_family_id,
         MAX(CASE WHEN {B1_COND} THEN 1 ELSE 0 END)      AS b1,
         MAX(CASE WHEN {B1_COND_2019} THEN 1 ELSE 0 END) AS b1_2019,
         MAX(CASE WHEN {C1_COND} THEN 1 ELSE 0 END)      AS c,
         MAX(CASE WHEN {C1_COND_2019} THEN 1 ELSE 0 END) AS c_2019
  FROM   tls201_appln a
  JOIN   tls224_appln_cpc cpc ON a.appln_id = cpc.appln_id
  WHERE  {B1_COND} OR {C1_COND}
  GROUP BY a.docdb_family_id
),
ipc_fam AS (
  SELECT a.docdb_family_id,
         1                                               AS c,
         MAX(CASE WHEN {C2_COND_2019} THEN 1 ELSE 0 END) AS c_2019
  FROM   tls201_appln a
  JOIN   tls209_appln_ipc ipc ON a.appln_id = ipc.appln_id
  WHERE  {C2_COND}
  GROUP BY a.docdb_family_id
),
kw_fam AS (
  SELECT docdb_family_id, MAX(k1_hit) AS k1, MAX(k2_hit) AS k2
  FROM (
    SELECT a.docdb_family_id,
           CASE WHEN {K1_COND} THEN 1 ELSE 0 END AS k1_hit,
           CASE WHEN {K2_COND} THEN 1 ELSE 0 END AS k2_hit
    FROM   tls201_appln a
    LEFT JOIN tls202_appln_title t  ON a.appln_id = t.appln_id
    LEFT JOIN tls203_appln_abstr ab ON a.appln_id = ab.appln_id
    WHERE  t.appln_id IS NOT NULL OR ab.appln_id IS NOT NULL
  ) x
  GROUP BY docdb_family_id
  HAVING MAX(k1_hit) = 1 OR MAX(k2_hit) = 1
),
flags AS (
  SELECT docdb_family_id,
         MAX(b1) AS b1, MAX(b1_2019) AS b1_2019,
         MAX(c)  AS c,  MAX(c_2019)  AS c_2019,
         MAX(k1) AS k1, MAX(k2) AS k2
  FROM (
    SELECT docdb_family_id, b1, b1_2019, c, c_2019, 0 AS k1, 0 AS k2 FROM cpc_fam
    UNION ALL
    SELECT docdb_family_id, 0, 0, c, c_2019, 0, 0 FROM ipc_fam
    UNION ALL
    SELECT docdb_family_id, 0, 0, 0, 0, k1, k2 FROM kw_fam
  ) u
  GROUP BY docdb_family_id
),
years AS (
  SELECT docdb_family_id,
         MIN(earliest_filing_year) AS family_filing_year,
         COUNT(*)                  AS family_size
  FROM   tls201_appln
  WHERE  earliest_filing_year BETWEEN 1 AND 9998
  GROUP BY docdb_family_id
)
SELECT f.docdb_family_id,
       y.family_filing_year,
       y.family_size,
       f.b1 AS block1,
       f.k1 AS block2,
       CASE WHEN f.c = 1 AND f.k2 = 1 THEN 1 ELSE 0 END AS block3,
       CASE WHEN f.b1_2019 = 1 OR f.k1 = 1 OR (f.c_2019 = 1 AND f.k2 = 1)
            THEN 1 ELSE 0 END AS in_2019_codes_query
FROM   flags f
JOIN   years y ON f.docdb_family_id = y.docdb_family_id
WHERE  f.b1 = 1 OR f.k1 = 1 OR (f.c = 1 AND f.k2 = 1)
"""
print(f"Family query: {len(FAMILIES_SQL):,} characters")


# --- Self-tests: run these before the big query --------------------------
import re

# Keywords: (text, expected K1, expected K2)
KEYWORD_TESTS = [
    ("method using artificial intelligence",          1, 0),
    ("computational intelligence for routing",        1, 0),
    ("a convolutional neural network",                1, 0),
    ("neural-networks and neuralnetwork",             1, 0),
    ("trained by machine-learning",                   1, 0),
    ("machinelearning platform",                      1, 0),
    ("deeplearning accelerator",                      1, 0),
    ("bayesian networks",                             1, 0),
    ("natural language processing unit",              1, 0),
    ("learning the optimal control algorithm",        1, 0),
    ("support vector machines",                       1, 0),
    ("semi-supervised training",                      1, 0),
    ("connectionism",                                 1, 0),
    ("multi-agent systems",                           1, 0),
    ("hidden markov models",                          1, 0),
    ("artificial sweetener",                          0, 0),
    ("neural tube defect",                            0, 0),
    ("machinery learning curve",                      0, 0),
    ("random access memory",                          0, 0),
    ("supervisor training",                           0, 0),
    ("image clustering",                              0, 1),
    ("a training data set",                           0, 1),
    ("set of validation data",                        0, 1),
    ("speech recognition",                            0, 1),
    ("faces recognition",                             0, 1),
    ("handwriting recognition",                       0, 1),
    ("word embeddings",                               0, 1),
    ("recommender systems",                           0, 1),
    ("a stochastic optimisation method",              0, 1),
    ("probabilistic algorithms",                      0, 1),
    ("computational creativity",                      0, 1),
    ("predictive models",                             0, 1),
    ("selflearning controller",                       0, 1),
    ("clusters of servers",                           0, 0),
    ("embedded processor",                            0, 0),
    ("the test data",                                 0, 0),
    ("objective lens",                                0, 0),
]
k1_re, k2_re = re.compile(K1_REGEX), re.compile(K2_REGEX)
bad = [(s, e1, e2) for s, e1, e2 in KEYWORD_TESTS
       if (bool(k1_re.search(s)), bool(k2_re.search(s))) != (bool(e1), bool(e2))]
assert not bad, f"Keyword tests failed in Python: {bad}"

# Same tests inside the database, to check its regex engine agrees
sql = " UNION ALL ".join(
    f"SELECT '{s}' AS s, "
    f"CASE WHEN {regex_sql(repr(s), K1_REGEX)} THEN 1 ELSE 0 END AS k1, "
    f"CASE WHEN {regex_sql(repr(s), K2_REGEX)} THEN 1 ELSE 0 END AS k2"
    for s, _, _ in KEYWORD_TESTS)
db = run_query(sql).set_index("s")
bad = [s for s, e1, e2 in KEYWORD_TESTS
       if (int(db.loc[s, "k1"]), int(db.loc[s, "k2"])) != (e1, e2)]
assert not bad, f"Keyword tests failed in the database: {bad}"
print(f"Keyword tests passed ({len(KEYWORD_TESTS)}, Python and {DIALECT})")

# Codes: (code, expected Block 1 CPC, expected C1 CPC, expected C2 IPC)
CODE_TESTS = [
    ("G06N3/08",      1, 0, 1),   # whole main group G06N3
    ("G06N3/0464",    1, 0, 1),
    ("G06N5/01",      1, 0, 1),   # inside range G06N5/003:5/027
    ("G06N5/04",      0, 0, 1),   # outside the Block 1 range
    ("G06N10/00",     0, 0, 0),   # quantum computing, left out
    ("G06N20/00",     1, 0, 1),
    ("G06V40/16",     1, 0, 1),
    ("G06F18/24",     1, 0, 1),
    ("G06F40/30",     1, 0, 1),
    ("G06F40/16",     1, 0, 0),   # CPC only (IPC 40/16 came from G06F17/22)
    ("G06F40/00",     0, 0, 1),   # IPC only
    ("G06F40/166",    0, 0, 0),   # text editing
    ("G06F16/33295",  1, 0, 0),
    ("G06F16/30",     0, 0, 0),
    ("G06F17/2795",   1, 0, 0),   # upper end of a range
    ("G06F17/28",     1, 0, 1),
    ("G05D1/0212",    1, 0, 1),
    ("G05D16/00",     0, 0, 0),   # must not match G05D1
    ("G05D2105/20",   1, 0, 0),
    ("G05D105/20",    0, 0, 1),
    ("Y10S706/12",    1, 0, 0),
    ("G06T7/70",      0, 1, 1),
    ("G06F30/10",     0, 1, 0),
    ("G06F30/12",     0, 0, 0),
    ("G06F9/4488",    0, 0, 1),   # G06F9/44+
    ("B64G1/38",      0, 0, 1),   # upper end of a range
    ("H04L41/16",     1, 0, 1),
    ("H04L45/00",     0, 0, 0),
]
SPECS = [BLOCK1_CPC + BLOCK1_CPC_NEW, BLOCK3_CPC + BLOCK3_CPC_NEW,
         BLOCK3_IPC + BLOCK3_IPC_NEW]
bad = [c for c, *exp in CODE_TESTS
       if [int(code_matches(c, sp)) for sp in SPECS] != exp]
assert not bad, f"Code tests failed in Python: {bad}"

sql = " UNION ALL ".join(
    f"SELECT '{c}' AS code, " + ", ".join(
        f"CASE WHEN {code_sql(sp, repr(pad_symbol(c)))} THEN 1 ELSE 0 END AS m{i}"
        for i, sp in enumerate(SPECS))
    for c, *_ in CODE_TESTS)
db = run_query(sql).set_index("code")
bad = [c for c, *exp in CODE_TESTS
       if [int(db.loc[c, f"m{i}"]) for i in range(3)] != exp]
assert not bad, f"Code tests failed in the database: {bad}"
print(f"Code tests passed ({len(CODE_TESTS)}, Python and {DIALECT})")


# ============================================================================
# PART 2b: Find the AI families and count them — check before downloading
# ============================================================================
# The heavy step: scans all CPC/IPC codes and every title and abstract once.
# The result (one row per family, no text) is saved, so a restart can reload
# it instead of running the query again.

FAMILIES_PATH = "ai_families_wipo2019.csv"

if os.path.exists(FAMILIES_PATH):
    fams = pd.read_csv(FAMILIES_PATH)
    print(f"Loaded {len(fams):,} families from {FAMILIES_PATH}")
else:
    print("Running the family query (this can take a while)...")
    fams = run_query(FAMILIES_SQL)
    fams = fams.astype({c: int for c in fams.columns})
    fams.to_csv(FAMILIES_PATH, index=False)
    print(f"Saved {len(fams):,} families to {FAMILIES_PATH}")

fams["only_block3"] = ((fams.block3 == 1) & (fams.block1 == 0)
                       & (fams.block2 == 0)).astype(int)
counts = (fams.groupby("family_filing_year")
          .agg(families=("docdb_family_id", "size"),
               block1=("block1", "sum"),
               block2=("block2", "sum"),
               block3=("block3", "sum"),
               only_block3=("only_block3", "sum"),
               with_2019_codes_only=("in_2019_codes_query", "sum")))

with pd.option_context("display.max_rows", None):
    print(counts.to_string())   # all years, to see the pre-1975 tail
print("\nAll years:")
print(counts.sum().to_string())
print(f"\nReport (2019) for comparison: 339,828 families up to its cut-off.")


# ============================================================================
# PART 2c: Which codes do the matching? (check before downloading)
# ============================================================================
# For each code list: the main groups that match, with the number of DOCDB
# families having at least one such code. A wrong or mistyped code shows up
# as an unexpected group or an implausible count.
#   via_replacements: families matched only by a replacement code (PART 1d/1e),
#                     not by the report's original codes
# Some IPC records hold only a subclass (e.g. 'G06V', no group); they are
# listed under the subclass.
# Block 1 codes select families on their own. C1/C2 counts are all PATSTAT
# families with the code; Block 3 then also requires a K2 keyword.

def code_groups(cond, cond_2019, table, column):
    sql = f"""
    SELECT REPLACE(CASE WHEN STRPOS(sym, '/') > 0
                        THEN SUBSTR(sym, 1, STRPOS(sym, '/') - 1)
                        ELSE sym END, ' ', '') AS main_group,
           COUNT(DISTINCT docdb_family_id)                         AS families,
           COUNT(DISTINCT CASE WHEN new_only = 1
                               THEN docdb_family_id END)           AS via_replacements,
           COUNT(DISTINCT sym)                                     AS codes
    FROM (
      SELECT a.docdb_family_id,
             RTRIM({column}) AS sym,
             CASE WHEN {cond_2019} THEN 0 ELSE 1 END AS new_only
      FROM   tls201_appln a
      JOIN   {table} ON a.appln_id = {table.split()[-1]}.appln_id
      WHERE  {cond}
    ) x
    GROUP BY 1
    ORDER BY families DESC
    """
    return run_query(sql)


checks = {
    "Block 1 (CPC)": (B1_COND, B1_COND_2019, "tls224_appln_cpc cpc", CPC),
    "Block 3 C1 (CPC)": (C1_COND, C1_COND_2019, "tls224_appln_cpc cpc", CPC),
    "Block 3 C2 (IPC)": (C2_COND, C2_COND_2019, "tls209_appln_ipc ipc", IPC),
}
code_check = {}
for name, args in checks.items():
    code_check[name] = code_groups(*args)
    with pd.option_context("display.max_rows", None, "display.width", 120):
        print(f"\n=== {name}: {len(code_check[name])} main groups ===")
        print(code_check[name].to_string(index=False))

# Keep a copy to send back for review
pd.concat([df.assign(code_list=name) for name, df in code_check.items()]
          ).to_csv("code_check_main_groups.csv", index=False)
print("\nSaved code_check_main_groups.csv")


# ============================================================================
# PART 3: Choose the years to download
# ============================================================================
# Families are dated by their earliest priority year, as in the report.
# All years are downloaded, as in the report (no time limit). WIPO found
# most noise in families filed before 1975 (automation picked up by broad
# codes); any start year is applied in the analysis, not here.

FIRST_YEAR, LAST_YEAR = 1, 2025

download = (fams[fams.family_filing_year.between(FIRST_YEAR, LAST_YEAR)]
            .drop(columns="only_block3")
            .sort_values("docdb_family_id")
            .reset_index(drop=True))
print(f"Families to download ({FIRST_YEAR}-{LAST_YEAR}): {len(download):,}")


# ============================================================================
# PART 4: Queries for the download (one representative application per family)
# ============================================================================
# The representative is the family member with an English abstract (if any),
# then an English title, then any abstract, then the earliest filing.
# English text avoids translation in step 05.

QUERY_REPRESENTATIVE = """
SELECT * FROM (
  SELECT a.appln_id, a.docdb_family_id, a.appln_filing_date,
         a.appln_filing_year, a.appln_auth, a.appln_kind, a.appln_nr,
         a.earliest_filing_date, a.earliest_filing_year, a.nb_applicants,
         a.granted, a.nb_citing_docdb_fam,
         t.appln_title, t.appln_title_lg,
         ab.appln_abstract, ab.appln_abstract_lg,
         ROW_NUMBER() OVER (
           PARTITION BY a.docdb_family_id
           ORDER BY CASE WHEN ab.appln_abstract_lg = 'en' THEN 0 ELSE 1 END,
                    CASE WHEN t.appln_title_lg = 'en' THEN 0 ELSE 1 END,
                    CASE WHEN ab.appln_abstract IS NOT NULL THEN 0 ELSE 1 END,
                    a.earliest_filing_date, a.appln_filing_date, a.appln_id
         ) AS rn
  FROM   tls201_appln a
  LEFT JOIN tls202_appln_title t  ON a.appln_id = t.appln_id
  LEFT JOIN tls203_appln_abstr ab ON a.appln_id = ab.appln_id
  WHERE  a.docdb_family_id IN ({family_ids})
) x
WHERE rn = 1
"""

# All applicants of the representative, one row each
QUERY_APPLICANTS = """
SELECT pa.appln_id,
       pa.applt_seq_nr,
       p.person_id,
       p.person_name      AS applicant_name,
       p.person_ctry_code AS applicant_country,
       p.doc_std_name     AS applicant_std_name,
       p.psn_sector       AS applicant_psn_sector
FROM   tls207_pers_appln pa
JOIN   tls206_person p ON pa.person_id = p.person_id
WHERE  pa.appln_id IN ({appln_ids})
  AND  pa.applt_seq_nr > 0
"""

# Inventors of the representative (for the country fallback in step 04)
QUERY_INVENTORS = """
SELECT pa.appln_id,
       pa.invt_seq_nr,
       p.person_id,
       p.person_ctry_code AS inventor_country
FROM   tls207_pers_appln pa
JOIN   tls206_person p ON pa.person_id = p.person_id
WHERE  pa.appln_id IN ({appln_ids})
  AND  pa.invt_seq_nr > 0
"""


# ============================================================================
# PART 5: Download in chunks and append to the CSV
# ============================================================================
# One row per representative application and applicant (as before), so a
# family with three applicants has three rows. Each chunk is written straight
# to disk; rerunning this cell starts the file again.

output_path = "ai_patents_patstat_wipo.csv"
CHUNK = 20000                     # families per query
if os.path.exists(output_path):
    os.remove(output_path)

fam_ids = download["docdb_family_id"].tolist()
n_chunks = (len(fam_ids) + CHUNK - 1) // CHUNK
rep_parts, inv_parts = [], []

for k in range(0, len(fam_ids), CHUNK):
    ids = ", ".join(str(int(x)) for x in fam_ids[k:k + CHUNK])
    reps = (run_query(QUERY_REPRESENTATIVE.format(family_ids=ids))
            .drop(columns="rn")
            .merge(download, on="docdb_family_id", how="left"))
    reps["appln_abstract"] = (reps["appln_abstract"]
                              .str.replace(r"<[^>]+>", "", regex=True)
                              .str.replace("#CMT#", "", regex=False)
                              .str.strip())
    appln_ids = ", ".join(str(int(x)) for x in reps["appln_id"])

    apps = run_query(QUERY_APPLICANTS.format(appln_ids=appln_ids))
    invs = run_query(QUERY_INVENTORS.format(appln_ids=appln_ids))
    inv_parts.append(invs)

    # First inventor (in inventor order) with a country code
    inv_ctry = (invs[invs["inventor_country"].fillna("").str.strip() != ""]
                .sort_values(["appln_id", "invt_seq_nr"])
                .drop_duplicates("appln_id")[["appln_id", "inventor_country"]])

    chunk_df = (reps.merge(apps.sort_values(["appln_id", "applt_seq_nr"]),
                           on="appln_id", how="left")
                    .merge(inv_ctry, on="appln_id", how="left"))
    chunk_df.to_csv(output_path, mode="a", header=(k == 0), index=False)
    rep_parts.append(reps[["appln_id", "docdb_family_id",
                           "nb_citing_docdb_fam"]])
    print(f"  Chunk {k // CHUNK + 1}/{n_chunks}: {len(reps):,} families, "
          f"{len(chunk_df):,} rows")

rep_map = pd.concat(rep_parts, ignore_index=True)
inventors = pd.concat(inv_parts, ignore_index=True)
id_list = rep_map["appln_id"].tolist()


# ============================================================================
# PART 5b: Check the download is complete
# ============================================================================

missing = set(download["docdb_family_id"]) - set(rep_map["docdb_family_id"])
dupes = rep_map["docdb_family_id"].duplicated().sum()
print(f"Families requested:  {len(download):,}")
print(f"Families downloaded: {rep_map['docdb_family_id'].nunique():,}")
print(f"Missing: {len(missing):,}   Duplicated: {dupes:,}")
assert not missing and not dupes, "Download incomplete: rerun PART 5"


# ============================================================================
# PART 6: Summary of the saved file
# ============================================================================

ai_patents = pd.read_csv(output_path, low_memory=False)
first = ai_patents.drop_duplicates("appln_id")

print(f"--- {output_path} ---")
print(f"Rows (application x applicant): {len(ai_patents):,}")
print(f"Families (one application each): {first['appln_id'].nunique():,}")
print(f"Family years: {first['family_filing_year'].min()} - "
      f"{first['family_filing_year'].max()}")
print(f"With abstract: {first['appln_abstract'].notna().sum():,}")
print(f"English abstract: {(first['appln_abstract_lg'] == 'en').sum():,}")
print(f"Blocks: 1 = {first['block1'].sum():,}, 2 = {first['block2'].sum():,}, "
      f"3 = {first['block3'].sum():,}")

print("\nTop 15 offices of the representative application:")
print(first["appln_auth"].value_counts().head(15).to_string())

print("\nTop 15 applicant countries (blank = missing, imputed in step 04):")
print(ai_patents["applicant_country"].fillna("").value_counts()
      .head(15).to_string())


# # PART 7: Extra variables (codes, citations, inventors, sector)
#
# One row per representative application (`appln_id`), saved as
# `ai_patents_extra_vars.csv` for downstream merging. CPC and IPC codes are
# collected from **all** applications in the family.


# ============================================================================
# PART 7a: CPC and IPC codes of the whole family
# ============================================================================

QUERY_FAMILY_CPC = """
SELECT DISTINCT a.docdb_family_id, cpc.cpc_class_symbol
FROM   tls201_appln a
JOIN   tls224_appln_cpc cpc ON a.appln_id = cpc.appln_id
WHERE  a.docdb_family_id IN ({family_ids})
"""

QUERY_FAMILY_IPC = """
SELECT DISTINCT a.docdb_family_id, ipc.ipc_class_symbol
FROM   tls201_appln a
JOIN   tls209_appln_ipc ipc ON a.appln_id = ipc.appln_id
WHERE  a.docdb_family_id IN ({family_ids})
"""

print("--- Query: CPC codes ---")
df_cpc = (run_chunked(QUERY_FAMILY_CPC, fam_ids, "family_ids", label="CPC chunk")
          .merge(rep_map[["docdb_family_id", "appln_id"]], on="docdb_family_id"))
print(f"  {len(df_cpc):,} CPC rows, {df_cpc['appln_id'].nunique():,} families")

print("--- Query: IPC codes ---")
df_ipc = (run_chunked(QUERY_FAMILY_IPC, fam_ids, "family_ids", label="IPC chunk")
          .merge(rep_map[["docdb_family_id", "appln_id"]], on="docdb_family_id"))
print(f"  {len(df_ipc):,} IPC rows, {df_ipc['appln_id'].nunique():,} families")

ipc_agg = (df_ipc.groupby("appln_id")
           .agg(ipc_codes=("ipc_class_symbol",
                           lambda x: ";".join(sorted(set(x)))))
           .reset_index())


# ============================================================================
# PART 7b: Forward citations
# ============================================================================
# PATSTAT's nb_citing_docdb_fam: the number of DOCDB families citing this
# family. (Counting tls212 rows by cited_appln_id misses citations made to
# publications only, so it undercounts.)

df_cite = (rep_map[["appln_id", "nb_citing_docdb_fam"]]
           .rename(columns={"nb_citing_docdb_fam": "forward_citations"}))
print(f"  Families cited at least once: {(df_cite.forward_citations > 0).sum():,}")
print(f"  Median citations: {df_cite['forward_citations'].median():.0f}")
print(f"  Max citations: {df_cite['forward_citations'].max()}")


# ============================================================================
# PART 7c: Number of inventors (of the representative application)
# ============================================================================
# Uses the inventor rows already downloaded in PART 5.

df_inv = (inventors.groupby("appln_id")["person_id"].nunique()
          .rename("n_inventors").reset_index())
print(f"  Applications with inventors: {len(df_inv):,}")
print(f"  Median inventors: {df_inv['n_inventors'].median():.0f}")


# ============================================================================
# PART 7d: Applicant sector (company, university, individual, gov)
# ============================================================================
# Sector of the first applicant (lowest applt_seq_nr), from the main file.

df_sec_primary = (ai_patents.sort_values(["appln_id", "applt_seq_nr"])
                  .drop_duplicates("appln_id")
                  [["appln_id", "applicant_psn_sector"]]
                  .rename(columns={"applicant_psn_sector": "psn_sector"}))
print("  Sector distribution:")
print(df_sec_primary["psn_sector"].value_counts(dropna=False).to_string())


# ============================================================================
# PART 7e: Map CPC codes to AI sub-domains
# ============================================================================

print("--- Mapping CPC codes to AI sub-domains ---")

AI_SUBDOMAIN_MAP = {
    "G06N3":  "neural_networks",
    "G06N5":  "knowledge_systems",
    "G06N7":  "probabilistic",
    "G06N20": "other_ml",               # replaced G06N99/005 and G06F15/18
    "G06N99": "other_ml",
    "G06F15/18": "other_ml",
    "G06F18": "other_ml",               # general pattern recognition (ex G06K9)
    "G06F2218": "other_ml",             # signal pattern recognition (ex G06K9)
    "G06K9":  "computer_vision",
    "G06T":   "computer_vision",
    "G06V":   "computer_vision",
    "G06F17/27": "nlp",
    "G06F17/28": "nlp",
    "G06F40": "nlp",
    "G10L":   "speech",
    "G05B13": "control_systems",
    "G05D1":  "autonomous_systems",
    "B25J9":  "robotics",
    "B60W":   "autonomous_vehicles",
    "B60G2600": "autonomous_vehicles",
    "B62D15": "autonomous_vehicles",
    "A61B5":  "medical_ai",
    "G16H":   "medical_ai",
    "G06F19": "medical_ai",
    "G16B40": "medical_ai",             # replaced G06F19/24
    "G16C20/70": "medical_ai",          # replaced G06F19/707
    "H04L":   "telecom_ai",
    "H04N21": "telecom_ai",
    "H04Q":   "telecom_ai",
    "H04R25": "telecom_ai",
    "G06Q":   "business_ai",
    "G06F16": "information_retrieval",  # replaced G06F17/30
    "G06F17/30": "information_retrieval",
    "G06F17/16": "information_retrieval",
}

# Pad the keys to PATSTAT's layout. This also keeps main groups apart:
# 'G05D   1' matches G05D1/02 but not G05D16/00.
AI_SUBDOMAIN_MAP = {pad_symbol(k): v for k, v in AI_SUBDOMAIN_MAP.items()}


def map_subdomain(cpc_code):
    cpc = str(cpc_code).strip()
    for length in range(len(cpc), 3, -1):
        prefix = cpc[:length]
        if prefix in AI_SUBDOMAIN_MAP:
            return AI_SUBDOMAIN_MAP[prefix]
    return None


df_cpc["ai_subdomain"] = df_cpc["cpc_class_symbol"].apply(map_subdomain)

# Aggregate per patent
cpc_agg = (df_cpc.groupby("appln_id")
           .agg(cpc_codes=("cpc_class_symbol", lambda x: ";".join(sorted(set(x)))),
                ai_subdomains=("ai_subdomain",
                               lambda x: ";".join(sorted(set(s for s in x if s)))))
           .reset_index())

cpc_agg["primary_subdomain"] = cpc_agg["ai_subdomains"].apply(
    lambda x: x.split(";")[0] if x else None)

print(f"  Patents with AI subdomain: {(cpc_agg['primary_subdomain'].notna()).sum():,}")
print(f"\n  Subdomain distribution:")
sub_counts = (df_cpc[df_cpc["ai_subdomain"].notna()]
              .drop_duplicates(["appln_id", "ai_subdomain"])
              .groupby("ai_subdomain").size()
              .sort_values(ascending=False))
print(sub_counts.to_string())


# ============================================================================
# PART 7f: Merge extra variables and save
# ============================================================================

print("--- Merging extra variables ---")

extra = pd.DataFrame({"appln_id": id_list})

extra = extra.merge(cpc_agg[["appln_id", "cpc_codes", "ai_subdomains",
                              "primary_subdomain"]],
                     on="appln_id", how="left")

extra = extra.merge(ipc_agg[["appln_id", "ipc_codes"]],
                     on="appln_id", how="left")

extra = extra.merge(df_cite, on="appln_id", how="left")
extra["forward_citations"] = extra["forward_citations"].fillna(0).astype(int)

extra = extra.merge(df_inv, on="appln_id", how="left")

extra = extra.merge(
    df_sec_primary[["appln_id", "psn_sector"]].rename(
        columns={"psn_sector": "applicant_sector"}),
    on="appln_id", how="left")

print(f"  Final rows: {len(extra):,}")
print(f"  Columns: {extra.columns.tolist()}")

# Summary
print(f"\n--- Extra variables summary ---")
print(f"  Unique patents: {extra['appln_id'].nunique():,}")
print(f"  With CPC codes: {extra['cpc_codes'].notna().sum():,}")
print(f"  With IPC codes: {extra['ipc_codes'].notna().sum():,}")
print(f"  With AI subdomain: {extra['primary_subdomain'].notna().sum():,}")
print(f"  With citations: {(extra['forward_citations'] > 0).sum():,}")
print(f"  Median citations: {extra['forward_citations'].median():.0f}")
print(f"  Median inventors: {extra['n_inventors'].median():.0f}")

print(f"\n  Applicant sector:")
print(extra["applicant_sector"].value_counts(dropna=False).to_string())

print(f"\n  Primary AI subdomain:")
print(extra["primary_subdomain"].value_counts(dropna=False).head(15).to_string())

# Save
extra_path = "ai_patents_extra_vars.csv"
extra.to_csv(extra_path, index=False)
print(f"\nSaved to {extra_path}")


# ============================================================================
# PART 8: Applicant country from the other applications in the family
# ============================================================================
# PATSTAT has no applicant country for most CN and JP national filings, and
# those are the representative application for ~70% of families. The same
# applicant often appears with a country on another member of the family
# (a US, EP or WO filing). This part collects the applicants and inventors of
# every application in each family that have a country, and saves, for each
# applicant row of the main file:
#   same_applicant_country:   country of the same applicant (same PATSTAT
#                             standardised name, psn_id, else doc_std_name_id)
#                             on another application in the family
#   family_applicant_country: most common country among the family's applicants
#   family_inventor_country:  most common country among the family's inventors
# "Most common" = most distinct people, then most applications, then
# alphabetical. Step 04 uses these before falling back on the patent office.
#
# Can be run on its own after the imports, connection and PART 2 helper
# cells: it reads the main file back from disk.

main = pd.read_csv("ai_patents_patstat_wipo.csv",
                   usecols=["appln_id", "docdb_family_id", "applt_seq_nr",
                            "person_id", "applicant_country"])
main["person_id"] = main["person_id"].astype("Int64")
fam_ids8 = main["docdb_family_id"].drop_duplicates().tolist()
print(f"Families: {len(fam_ids8):,}")

QUERY_FAMILY_PEOPLE = """
SELECT a.docdb_family_id,
       p.psn_id,
       p.doc_std_name_id,
       TRIM(p.person_ctry_code)                              AS ctry,
       MAX(CASE WHEN pa.applt_seq_nr > 0 THEN 1 ELSE 0 END)  AS is_applicant,
       MAX(CASE WHEN pa.invt_seq_nr  > 0 THEN 1 ELSE 0 END)  AS is_inventor,
       COUNT(DISTINCT a.appln_id)                            AS n_appln
FROM   tls201_appln a
JOIN   tls207_pers_appln pa ON a.appln_id = pa.appln_id
JOIN   tls206_person p      ON pa.person_id = p.person_id
WHERE  a.docdb_family_id IN ({family_ids})
  AND  p.person_ctry_code IS NOT NULL
  AND  TRIM(p.person_ctry_code) <> ''
GROUP BY 1, 2, 3, 4
"""

QUERY_PSN = """
SELECT person_id, psn_id, doc_std_name_id
FROM   tls206_person
WHERE  person_id IN ({person_ids})
"""

print("--- Query: people with a country, all family members ---")
people = run_chunked(QUERY_FAMILY_PEOPLE, fam_ids8, "family_ids", label="People chunk")
for c in ["psn_id", "doc_std_name_id"]:
    people[c] = people[c].astype("Int64")
print(f"  {len(people):,} rows, {people['docdb_family_id'].nunique():,} families")

print("--- Query: standardised names of the main file's applicants ---")
pids = main["person_id"].dropna().astype("int64").drop_duplicates().tolist()
psn = run_chunked(QUERY_PSN, pids, "person_ids", label="Person chunk")
for c in ["person_id", "psn_id", "doc_std_name_id"]:
    psn[c] = psn[c].astype("Int64")


def pick_country(df, keys):
    """One country per key: most distinct people, then most applications,
    then alphabetical. Rows with a missing key are dropped by groupby."""
    g = (df.groupby(keys + ["ctry"])
           .agg(n_people=("ctry", "size"), n_app=("n_appln", "sum"))
           .reset_index()
           .sort_values(keys + ["n_people", "n_app", "ctry"],
                        ascending=[True] * len(keys) + [False, False, True]))
    return g.drop_duplicates(keys)[keys + ["ctry"]]


appl = people[people["is_applicant"] == 1]
invt = people[people["is_inventor"] == 1]

rows = main.merge(psn, on="person_id", how="left")
rows = (rows
        .merge(pick_country(appl, ["docdb_family_id", "psn_id"])
               .rename(columns={"ctry": "ctry_psn"}),
               on=["docdb_family_id", "psn_id"], how="left")
        .merge(pick_country(appl, ["docdb_family_id", "doc_std_name_id"])
               .rename(columns={"ctry": "ctry_doc"}),
               on=["docdb_family_id", "doc_std_name_id"], how="left")
        .merge(pick_country(appl, ["docdb_family_id"])
               .rename(columns={"ctry": "family_applicant_country"}),
               on="docdb_family_id", how="left")
        .merge(pick_country(invt, ["docdb_family_id"])
               .rename(columns={"ctry": "family_inventor_country"}),
               on="docdb_family_id", how="left"))
rows["same_applicant_country"] = rows["ctry_psn"].fillna(rows["ctry_doc"])
assert len(rows) == len(main), "merge changed the number of rows"

# --- Report ---
miss = rows["applicant_country"].isna()
print(f"\nApplicant rows without a country: {miss.sum():,} of {len(rows):,}")
for c in ["same_applicant_country", "family_applicant_country", "family_inventor_country"]:
    print(f"  {c} available: {(miss & rows[c].notna()).sum():,}")

first = rows.sort_values(["appln_id", "applt_seq_nr"]).drop_duplicates("appln_id")
f_miss = first["applicant_country"].isna()
from_family = (first["same_applicant_country"]
               .fillna(first["family_applicant_country"])
               .fillna(first["family_inventor_country"]))
print(f"\nFamilies whose first applicant has no country: {f_miss.sum():,}")
print(f"  of these, country found in the family: {(f_miss & from_family.notna()).sum():,}")
print("  countries found:")
print(from_family[f_miss].value_counts().head(15).to_string())

out = rows[["appln_id", "applt_seq_nr", "person_id", "same_applicant_country",
            "family_applicant_country", "family_inventor_country"]]
out.to_csv("ai_patents_family_country.csv", index=False)
print(f"\nSaved ai_patents_family_country.csv ({len(out):,} rows)")


# ============================================================================
# PART 9: Offices, classification codes and English text of the whole family
# ============================================================================
# Three small downloads for the families in ai_families_wipo2019.csv:
#
#   ai_patents_family_offices.csv  one row per family:
#     has_wo, has_ep        1 if any family member is a PCT (WO) or EP filing
#     n_offices             number of distinct patent offices (WO, EP counted)
#     n_national_offices    number of distinct offices other than WO and EP
#     n_appln               number of applications in the family
#     Used for the robustness check on international families.
#
#   ai_patents_family_codes.csv    one row per family, scheme and code:
#     CPC and IPC codes of ALL applications in the family, but only codes
#     used by the subdomain and application-field mapping (plus the WIPO
#     Block 1 codes), so the file stays small. The current subdomains use
#     only the representative application's CPC codes, which leaves many
#     Japanese and Taiwanese families without a subdomain.
#
#   ai_patents_family_english.csv  one row per family that has English text
#     on another member when its representative has none: title_en and/or
#     abstract_en (preferring EP, then WO, then US). Step 05 can skip
#     translating these.
#
# Artificial applications (appln_id 900,000,000 and above, created by
# PATSTAT for priorities it has no real application for) are left out.
#
# HOW TO RUN ON ITS OWN: run the cells up to and including PART 2 (imports,
# connection, PART 1 code lists, PART 2 helper functions), then this cell.
# Do NOT run PART 5: it deletes and re-downloads the main file.
# Needs ai_families_wipo2019.csv and ai_patents_patstat_wipo.csv in the
# working folder (upload them from data/ if the TIP workspace no longer
# has them; 9c reads only four columns of the main file).

FAMILIES_PATH = "ai_families_wipo2019.csv"
if not os.path.exists(FAMILIES_PATH):
    raise FileNotFoundError(
        f"{FAMILIES_PATH} not found in {os.getcwd()}. "
        "Upload it from data/ and run this cell again.")

fam_ids9 = (pd.read_csv(FAMILIES_PATH, usecols=["docdb_family_id"])
            ["docdb_family_id"].drop_duplicates().astype("int64").tolist())
print(f"Families: {len(fam_ids9):,}")

# --- 9a: offices per family -------------------------------------------------
QUERY_OFFICES = """
SELECT docdb_family_id,
       MAX(CASE WHEN appln_auth = 'WO' THEN 1 ELSE 0 END)                 AS has_wo,
       MAX(CASE WHEN appln_auth = 'EP' THEN 1 ELSE 0 END)                 AS has_ep,
       COUNT(DISTINCT appln_auth)                                          AS n_offices,
       COUNT(DISTINCT CASE WHEN appln_auth NOT IN ('WO', 'EP')
                           THEN appln_auth END)                            AS n_national_offices,
       COUNT(*)                                                            AS n_appln
FROM   tls201_appln
WHERE  docdb_family_id IN ({family_ids})
  AND  appln_id < 900000000
GROUP BY docdb_family_id
"""

print("--- Query: offices per family ---")
offices = run_chunked(QUERY_OFFICES, fam_ids9, "family_ids", label="Offices chunk")
offices = offices.astype({c: "int64" for c in offices.columns})
assert offices["docdb_family_id"].is_unique, "a family appears twice"

intl = (offices["has_wo"] == 1) | (offices["has_ep"] == 1) | (offices["n_offices"] > 1)
print(f"  Families found: {len(offices):,} of {len(fam_ids9):,}")
print(f"  With a PCT filing: {offices['has_wo'].mean():.1%}")
print(f"  With an EP filing: {offices['has_ep'].mean():.1%}")
print(f"  International (PCT, EP or more than one office): {intl.mean():.1%}")
offices.to_csv("ai_patents_family_offices.csv", index=False)
print(f"Saved ai_patents_family_offices.csv ({len(offices):,} rows)")

# --- 9b: subdomain and field codes of all family members --------------------
# Prefixes of the subdomain map (PART 7e) and the application fields, plus
# the WIPO Block 1 list (BLOCK1_CPC, PART 1a), which has AI-specific
# subgroups inside field classes (e.g. A61B5/7264, H04L41/16, B60W30/06).
FAMILY_CODE_SPECS = [
    # functional groups
    "G06T*", "G06V*", "G06K9/*",                       # computer vision
    "G06F40/*", "G06F17/2+",                           # NLP (incl. old G06F17/27, 17/28)
    "G10L*",                                           # speech
    "G06F16/*", "G06F17/30+", "G06F17/16+",            # information retrieval
    "B25J9/*", "G05D1/*", "G05B13/*",                  # robotics, autonomous, control
    # AI methods
    "G06N*", "G06F15/18+", "G06F18/*", "G06F2218/*",
    # application fields
    "A61B5/*", "G16H*", "G06F19/*", "G16B40/*", "G16C20/70+",   # medical
    "B60W*", "B62D15/*", "B60G2600/*",                          # vehicles
    "H04L*", "H04N21/*", "H04Q*", "H04R25/*",                   # telecom
    "G06Q*",                                                    # business
] + BLOCK1_CPC

QUERY_FAMILY_CPC = f"""
SELECT DISTINCT a.docdb_family_id, c.cpc_class_symbol AS symbol
FROM   tls201_appln a
JOIN   tls224_appln_cpc c ON a.appln_id = c.appln_id
WHERE  a.docdb_family_id IN ({{family_ids}})
  AND  a.appln_id < 900000000
  AND  {code_sql(FAMILY_CODE_SPECS, "c.cpc_class_symbol")}
"""

QUERY_FAMILY_IPC = f"""
SELECT DISTINCT a.docdb_family_id, i.ipc_class_symbol AS symbol
FROM   tls201_appln a
JOIN   tls209_appln_ipc i ON a.appln_id = i.appln_id
WHERE  a.docdb_family_id IN ({{family_ids}})
  AND  a.appln_id < 900000000
  AND  {code_sql(FAMILY_CODE_SPECS, "i.ipc_class_symbol")}
"""

CODES_PATH = "ai_patents_family_codes.csv"
tmp_path = CODES_PATH + ".partial"
if os.path.exists(tmp_path):
    os.remove(tmp_path)

CHUNK9 = 20000
n_chunks9 = (len(fam_ids9) + CHUNK9 - 1) // CHUNK9
n_rows9 = 0
fams_cpc, fams_ipc = set(), set()
print("--- Query: CPC and IPC codes of all family members ---")
for k in range(0, len(fam_ids9), CHUNK9):
    ids = ", ".join(str(x) for x in fam_ids9[k:k + CHUNK9])
    cpc = run_query(QUERY_FAMILY_CPC.format(family_ids=ids)).assign(scheme="CPC")
    ipc = run_query(QUERY_FAMILY_IPC.format(family_ids=ids)).assign(scheme="IPC")
    fams_cpc.update(cpc["docdb_family_id"].tolist())
    fams_ipc.update(ipc["docdb_family_id"].tolist())
    part = pd.concat([cpc, ipc], ignore_index=True)[["docdb_family_id", "scheme", "symbol"]]
    part.to_csv(tmp_path, mode="a", header=(k == 0), index=False)
    n_rows9 += len(part)
    print(f"  Codes chunk {k // CHUNK9 + 1}/{n_chunks9}: {len(part):,} rows")

os.replace(tmp_path, CODES_PATH)    # only a finished file gets the real name
print(f"  Families with a mapped CPC code: {len(fams_cpc):,} "
      f"({len(fams_cpc) / len(fam_ids9):.1%})")
print(f"  Families with a mapped IPC code: {len(fams_ipc):,} "
      f"({len(fams_ipc) / len(fam_ids9):.1%})")
print(f"  Families with either: {len(fams_cpc | fams_ipc):,} "
      f"({len(fams_cpc | fams_ipc) / len(fam_ids9):.1%})")
print(f"Saved {CODES_PATH} ({n_rows9:,} rows)")

# --- 9c: English title and abstract from another family member -------------
# PART 5 already picks a representative with an English abstract when the
# family has one, then one with an English title. So this mainly adds English
# TITLES for families whose representative has an English abstract but a
# title in another language. For abstracts it should find (almost) nothing;
# the count printed below checks that. Step 05 uses this file to skip
# translations. Reads the main file's language columns from disk.
main9 = pd.read_csv("ai_patents_patstat_wipo.csv",
                    usecols=["appln_id", "docdb_family_id",
                             "appln_title_lg", "appln_abstract_lg"],
                    low_memory=False).drop_duplicates("appln_id")
need_title = main9["appln_title_lg"].fillna("") != "en"
need_abstr = main9["appln_abstract_lg"].fillna("") != "en"
need9 = main9[need_title | need_abstr]
print(f"Representatives without an English title: {need_title.sum():,}, "
      f"without an English abstract: {need_abstr.sum():,}")

QUERY_EN_TITLE = """
SELECT * FROM (
  SELECT a.docdb_family_id, a.appln_id AS title_en_appln_id,
         a.appln_auth AS title_en_auth, t.appln_title AS title_en,
         ROW_NUMBER() OVER (PARTITION BY a.docdb_family_id
           ORDER BY CASE a.appln_auth WHEN 'EP' THEN 0 WHEN 'WO' THEN 1
                                      WHEN 'US' THEN 2 ELSE 3 END,
                    a.appln_id) AS rn
  FROM   tls201_appln a
  JOIN   tls202_appln_title t ON a.appln_id = t.appln_id
  WHERE  a.docdb_family_id IN ({family_ids})
    AND  t.appln_title_lg = 'en'
) x WHERE rn = 1
"""

QUERY_EN_ABSTR = """
SELECT * FROM (
  SELECT a.docdb_family_id, a.appln_id AS abstract_en_appln_id,
         a.appln_auth AS abstract_en_auth, ab.appln_abstract AS abstract_en,
         ROW_NUMBER() OVER (PARTITION BY a.docdb_family_id
           ORDER BY CASE a.appln_auth WHEN 'EP' THEN 0 WHEN 'WO' THEN 1
                                      WHEN 'US' THEN 2 ELSE 3 END,
                    a.appln_id) AS rn
  FROM   tls201_appln a
  JOIN   tls203_appln_abstr ab ON a.appln_id = ab.appln_id
  WHERE  a.docdb_family_id IN ({family_ids})
    AND  ab.appln_abstract_lg = 'en'
) x WHERE rn = 1
"""

fam_t = need9.loc[need_title[need9.index], "docdb_family_id"].drop_duplicates().astype("int64").tolist()
fam_a = need9.loc[need_abstr[need9.index], "docdb_family_id"].drop_duplicates().astype("int64").tolist()

print("--- Query: English titles in the family ---")
en_t = (run_chunked(QUERY_EN_TITLE, fam_t, "family_ids", label="Title chunk")
        .drop(columns="rn") if fam_t else
        pd.DataFrame(columns=["docdb_family_id", "title_en_appln_id", "title_en_auth", "title_en"]))
print("--- Query: English abstracts in the family ---")
en_a = (run_chunked(QUERY_EN_ABSTR, fam_a, "family_ids", label="Abstract chunk")
        .drop(columns="rn") if fam_a else
        pd.DataFrame(columns=["docdb_family_id", "abstract_en_appln_id", "abstract_en_auth", "abstract_en"]))
if len(en_a):
    en_a["abstract_en"] = (en_a["abstract_en"]
                           .str.replace(r"<[^>]+>", "", regex=True)
                           .str.replace("#CMT#", "", regex=False)
                           .str.strip())

fam_en = (need9[["appln_id", "docdb_family_id"]]
          .merge(en_t, on="docdb_family_id", how="left")
          .merge(en_a, on="docdb_family_id", how="left"))
fam_en = fam_en[fam_en["title_en"].notna() | fam_en["abstract_en"].notna()]
print(f"  English title found for {fam_en['title_en'].notna().sum():,} "
      f"of {len(fam_t):,} families without one")
print(f"  English abstract found for {fam_en['abstract_en'].notna().sum():,} "
      f"of {len(fam_a):,} families without one")
fam_en.to_csv("ai_patents_family_english.csv", index=False)
print(f"Saved ai_patents_family_english.csv ({len(fam_en):,} rows)")


session.close()
print("Done! Six output files:")
print(f"  1. ai_patents_patstat_wipo.csv    — main patent data with applicants")
print(f"  2. ai_patents_extra_vars.csv      — CPC codes, citations, inventors, sector")
print(f"  3. ai_patents_family_country.csv  — applicant countries from the whole family")
print(f"  4. ai_patents_family_offices.csv  — PCT/EP filings and offices per family")
print(f"  5. ai_patents_family_codes.csv    — CPC/IPC codes of all family members")
print(f"  6. ai_patents_family_english.csv  — English title/abstract from another family member")
print(f"\nDownload them and place in data/")
