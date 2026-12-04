# SPDX-License-Identifier: Apache-2.0
"""Maturity dimension references in prose, checked against the model tables of tools/maturity.py.

Used by tools/tests/test_records.sh (on the repository) and tools/tests/test_dimrefs.sh (on a
table of cases). Pure functions: text in, findings out.

Supported reference forms, where N is a number and Name a dimension's name:

  dimension   "dimension N, Name", "dimension N: Name", "dimension N (Name)", "dimension N — Name",
              "dimension N–Name", "dimension N - Name"
  list        "N Name" at the start of a line, a bullet or a table cell, or after ";", ":", ",";
              optionally in emphasis ("**N Name**") and with a dash ("N – Name")
  table       "| N | Name |"
  paren       "Name (dimension N)", "Name (N)", "Name (observability N)"; the singular "SLO" too
  count       a statement of a model's total: "model, N dimensions", "N dimensions × 5 levels",
              "N dimensions, 5 levels", "[N dimensions](…/maturity-model.md)"
  retired     version 1's name "Data governance and cost"
  overlap     "observability N" or "observability dimension N" on the SRE side: an overlap
              dimension, and where the context names one overlap topic, that topic's number

Not read: "6. SLOs" (a numbered list item), "dimensions 6 and 7: …", `refers_to: observability/6`
(tools/maturity.py checks those in maturity files), and a bare number with no name.

Qualifiers. "SRE" before "dimension" reads the SRE table; "observability" reads the
observability table even when the name is an SRE one. A number is a version 1 one when
"version 1" stands right before "dimension" ("version 1 dimension 11") or right after the number
or the name ("dimension 6 in version 1", "SLOs (dimension 6) in version 1"); it is then checked
against version 1, not let through. For the retired name and a count, "version 1" must be in the
same clause (between ". ", "; ", "|" or a line break). An unqualified SRE name is read as SRE.
"""
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import maturity  # noqa: E402

OBS = {1: {name.lower(): n for n, name in maturity.DIMENSIONS_V1.items()},
       2: {name.lower(): n for n, (name, _) in maturity.DIMENSIONS_V2.items()}}
OBS[2]["data governance and protection"] = 12
SRE = {name.lower(): n for n, name in maturity.SRE_DIMENSIONS.items()}
COUNT = {1: len(maturity.DIMENSIONS_V1), 2: len(maturity.DIMENSIONS_V2), "sre": len(maturity.SRE_DIMENSIONS)}
# The singular, only where a count cannot be read ("1 SLO" is a count)
SINGULAR = {1: {"slo": 6}, 2: {"slo": 7}}
OVERLAPS = {1: maturity.OVERLAPS_V1, 2: maturity.OVERLAPS}
TOPIC_WORDS = {"SLOs": r"\bSLOs?\b", "Alerts": r"\balert", "Incidents": r"\bincident", "Releases": r"\breleases?\b"}
assert all({t for t, *_ in o} == set(TOPIC_WORDS) for o in OVERLAPS.values()), "TOPIC_WORDS must name every overlap topic"


def _alt(names):
    return "|".join(re.escape(x).replace(r"\ ", r"\s+") for x in sorted(names, key=len, reverse=True))


_ALL = set(OBS[1]) | set(OBS[2]) | set(SRE)
ALT = _alt(_ALL)
ALT_SINGULAR = _alt(_ALL | {"slo"})
QUAL = r"(?P<pre>(?:\b(?:model\s+version\s+1|version\s+1|SRE|observability(?:'s)?|maturity)\s+){0,3})"
SEP = r"(?:\s*[,:]\s*|\s*\(\s*|\s*[—–]\s*|\s+-\s+|\s+)"
V1_AFTER = re.compile(r"[^\w\n]{0,3}(?:in |of )?(?:the )?(?:model )?version 1\b", re.I)
FORMS = (
    ("dimension", re.compile(rf"{QUAL}\bdimensions?\s+(?P<n>\d{{1,2}})\b{SEP}(?P<name>{ALT_SINGULAR})\b", re.I)),
    ("list", re.compile(rf"(?:^[ \t]*(?:[-*+][ \t]+)?|\|[ \t]*|[;:,](?:\*\*|\*|_)?[ \t]+)(?:\*\*|\*|_)?(?P<n>\d{{1,2}})"
                        rf"(?:[ \t]*[—–-])?[ \t]+(?P<name>{ALT})\b", re.I | re.M)),
    ("table", re.compile(rf"^\|[ \t]*(?P<n>\d{{1,2}})[ \t]*\|[ \t]*(?P<name>{ALT})[ \t]*(?:\(|\|)", re.I | re.M)),
    ("paren", re.compile(rf"(?P<name>{ALT_SINGULAR})\s*\(\s*{QUAL}(?:dimensions?\s+)?(?P<n>\d{{1,2}})(?=\s*[),;]|\s+in\b)",
                         re.I)),
)
RETIRED = re.compile(r"data\s+governance\s+and\s+cost", re.I)
COUNT_RE = re.compile(r"(?P<pre>\bmodel\b[^.;\n|]{0,30}?)?(?P<lb>\[)?\b(?P<n>\d+) dimensions\b"
                      r"(?P<post>\]\((?P<link>[^)\n]*maturity-model\.md[^)\n]*)\)| ×| x \d|,? \d+ levels)?", re.I)
OVERLAP_RE = re.compile(r"(?P<pre>\bversion\s+1\s+)?\bobservability (?:dimension )?(?P<n>\d+)(?![\d–-])", re.I)


def clause(text, start, end):
    """The clause around [start, end): between '. ', '; ', '|' or a line break."""
    b = max(text.rfind("\n", 0, start), text.rfind("|", 0, start))
    for m in re.finditer(r"[.;!?](?=\s)", text[:start]):
        b = max(b, m.end())
    e = len(text)
    for m in re.compile(r"[.;!?](?=\s|$)|\||\n").finditer(text, end):
        e = m.start()
        break
    return text[b + 1:e]


def says_v1(text, pre, after_number, after_match):
    return bool(re.search(r"version\s+1\b", pre or "", re.I) or V1_AFTER.match(text, after_number)
                or V1_AFTER.match(text, after_match))


def judge(n, name, pre, v1):
    """None if dimension n carries this name under the qualifiers; else what is wrong."""
    key = re.sub(r"\s+", " ", name).lower()
    pre_l = (pre or "").lower()
    ver = 1 if v1 else 2
    obs_n = OBS[ver].get(key, SINGULAR[ver].get(key))
    sre_n = SRE.get(key)
    model = "sre" if re.search(r"\bsre\b", pre_l) else "observability" if "observability" in pre_l else None
    if model == "sre":
        if sre_n is None:
            return f"{name} is not an SRE dimension"
        return None if sre_n == n else f"{name} is SRE dimension {sre_n}"
    if model == "observability" or sre_n is None:
        if obs_n is None:
            return f"{name} is not an observability dimension in version {ver}"
        return None if obs_n == n else f"{name} is dimension {obs_n} in version {ver}"
    return None if sre_n == n else f"{name} is SRE dimension {sre_n}"


def check_dimension_references(text, path=""):
    """Findings [(offset, form, what was said, why)] for the forms above. path: its repository-relative
    path, which tells an SRE page's link to its own model from one to the observability model."""
    out, seen = [], set()
    for form, pat in FORMS:
        for m in pat.finditer(text):
            n = int(m.group("n"))
            pre = m.groupdict().get("pre") or ""
            why = judge(n, m.group("name"), pre, says_v1(text, pre, m.end("n"), m.end()))
            if why and m.start("n") not in seen:
                seen.add(m.start("n"))
                out.append((m.start(), form, re.sub(r"\s+", " ", m.group(0).strip(" |*")), why))
    for m in RETIRED.finditer(text):
        if not re.search(r"version\s+1\b", clause(text, m.start(), m.end()), re.I):
            out.append((m.start(), "retired", m.group(0), "version 1's name of dimension 11, not labelled version 1 in its clause"))
    for m in COUNT_RE.finditer(text):
        if not (m.group("pre") or m.group("post")):
            continue  # not a statement of the model's total ("12 dimensions were scored")
        n = int(m.group("n"))
        link = m.group("link") or ""
        sre = bool(re.search(r"\bSRE\b", clause(text, m.start(), m.end()))) or (
            bool(link) and "method/" not in link and path.startswith("sre/"))
        if sre:
            want, label = COUNT["sre"], "the SRE model"
        else:
            ver = 1 if re.search(r"version\s+1\b", clause(text, m.start("n"), m.end()), re.I) else 2
            want, label = COUNT[ver], f"observability version {ver}"
        if n != want:
            out.append((m.start("n"), "count", m.group(0).strip(), f"{label} has {want} dimensions"))
    return sorted(out)


def check_overlap_references(text):
    """Findings for "observability N" on the SRE side: N is an overlap dimension of the version the
    text names (2 unless "version 1" qualifies the number), and where its context (80 characters
    before it, a table row's name cell) names one overlap topic, that topic's number."""
    out = []
    for m in OVERLAP_RE.finditer(text):
        n = int(m.group("n"))
        ver = 1 if says_v1(text, m.group("pre"), m.end("n"), m.end()) else 2
        over = OVERLAPS[ver]
        ls = text.rfind("\n", 0, m.start()) + 1
        le = text.find("\n", m.end())
        line = text[ls:le if le >= 0 else len(text)]
        cells = line.split("|")
        context = text[max(ls, m.start() - 80):m.start()] + (" " + cells[2] if line.startswith("|") and len(cells) > 2 else "")
        named = {o for t, o, _, _ in over if re.search(TOPIC_WORDS[t], context, re.I)}
        numbers = {o for _, o, _, _ in over}
        if n not in numbers:
            out.append((m.start(), "overlap", m.group(0), f"not an overlap dimension of observability version {ver} {sorted(numbers)}"))
        elif len(named) == 1 and n not in named:
            out.append((m.start(), "overlap", m.group(0), f"the topic named is observability {next(iter(named))} in version {ver}"))
    return out


EXCLUDED_DIRS = ("tools/tests/fixtures/maturity/",)  # test data; v1-model.yml is frozen


def repository_files(root):
    """Tracked files (git ls-files); every file under root when it is not a git checkout."""
    try:
        raw = subprocess.run(["git", "-C", root, "ls-files", "-z"], capture_output=True, check=True).stdout
        files = [f for f in raw.decode().split("\0") if f]
    except (OSError, subprocess.CalledProcessError):
        files = []
        for d, subdirs, names in os.walk(root):
            subdirs[:] = [x for x in subdirs if x != ".git"]
            files += [os.path.relpath(os.path.join(d, f), root).replace(os.sep, "/") for f in names]
    return sorted(files)


def scanned_text(rel, text):
    """The text a file is checked on; None when it is not checked. CHANGELOG.md: the Unreleased
    section only (the released ones are history), with inline code spans blanked: an example
    quoted in backticks is not a reference. Offsets and line numbers are kept."""
    if any(rel.startswith(d) for d in EXCLUDED_DIRS) or not rel.endswith((".md", ".yml", ".yaml")):
        return None
    if rel != "CHANGELOG.md":
        return text
    m = re.search(r"^## Unreleased\b.*?(?=^## |\Z)", text, re.M | re.S)
    if not m:
        return ""
    keep = re.sub(r"`[^`\n]*`", lambda c: " " * len(c.group(0)), m.group(0))
    blank = lambda s: re.sub(r"[^\n]", " ", s)  # noqa: E731
    return blank(text[:m.start()]) + keep + blank(text[m.end():])


def line_of(text, pos):
    return text.count("\n", 0, pos) + 1
