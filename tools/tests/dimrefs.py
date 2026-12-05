# SPDX-License-Identifier: Apache-2.0
"""Maturity dimension references in prose, checked against the model tables of tools/maturity.py.

Used by tools/tests/test_records.sh (on the repository) and tools/tests/test_dimrefs.sh (on a
table of cases). The checks are pure functions, text in and findings out; check_repository
reads the files.

Supported reference forms, where N is a number and Name a dimension's name:

  dimension   "dimension N, Name", "dimension N: Name", "dimension N (Name)", "dimension N — Name",
              "dimension N–Name", "dimension N - Name"
  list        "N Name" at the start of a line, a bullet or a table cell, or after ";", ":", ",";
              optionally in emphasis ("**N Name**") and with a dash ("N – Name")
  table       "| N | Name |"
  paren       "Name (dimension N)", "Name (N)", "Name (observability N)"; the singular "SLO" too
  count       a statement of a model's total: "model, N dimensions", "N dimensions × 5 levels",
              "N dimensions, 5 levels", "[N dimensions](…/maturity-model.md)"; N in digits or as
              ten to fifteen in words. The expected N is the size of that model's table.
  retired     version 1's name "Data governance and cost"
  overlap     "observability N" or "observability dimension N" on the SRE side: an overlap
              dimension, and where the topic is named (a table row's first cell, else the clause
              up to the number), that topic's number

A reference is line-local: it does not run across a line break. Not read: "6. SLOs" (a numbered
list item), "dimensions 6 and 7: …", `refers_to: observability/6` (tools/maturity.py checks those
in maturity files), and a bare number with no name. The check covers these forms, not every
reference.

Qualifiers on a numbered reference. "SRE" before "dimension" reads the SRE table; "observability"
reads the observability table even when the name is an SRE one. A number is a version 1 one when
"version 1" stands right before "dimension" ("version 1 dimension 11") or right after the number
or the name ("dimension 6 in version 1", "SLOs (dimension 6) in version 1"); it is then checked
against version 1, not let through. An unqualified SRE name is read as SRE.

Qualifiers on a count or the retired name: the clause (between ". ", "; ", "|" or a line break)
decides. One version ("version N", "current" for the current one) or one model named in the clause
applies; with several, the one in the reference's own segment (from the last comma before it)
applies ("Unlike version 1, the version 2 model has …"); with none attached, the reference is
reported as ambiguous. The segment runs to the clause end, so a qualifier right after the
reference is its own ("14 dimensions (version 2)"). No version named: the current one. The
retired name needs version 1. A count in a clause that dates it before an earlier release
("before 0.21.0", "until 0.19.0", "up to 0.20.1") is history and is not checked, unless the clause
says "current". Model qualifiers ("SRE", "observability") are read in any case.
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
    return "|".join(re.escape(x).replace(r"\ ", r"[ \t]+") for x in sorted(names, key=len, reverse=True))


_ALL = set(OBS[1]) | set(OBS[2]) | set(SRE)
ALT = _alt(_ALL)
ALT_SINGULAR = _alt(_ALL | {"slo"})
# Line-local: a reference does not run across a line break (horizontal whitespace only)
H = r"[ \t]"
QUAL = rf"(?P<pre>(?:\b(?:model{H}+version{H}+1|version{H}+1|SRE|observability(?:'s)?|maturity){H}+){{0,3}})"
SEP = rf"(?:{H}*[,:]{H}*|{H}*\({H}*|{H}*[—–]{H}*|{H}+-{H}+|{H}+)"
V1_AFTER = re.compile(r"[^\w\n]{0,3}(?:in |of )?(?:the )?(?:model )?version 1\b", re.I)
FORMS = (
    ("dimension", re.compile(rf"{QUAL}\bdimensions?{H}+(?P<n>\d{{1,2}})\b{SEP}(?P<name>{ALT_SINGULAR})\b", re.I)),
    ("list", re.compile(rf"(?:^[ \t]*(?:[-*+][ \t]+)?|\|[ \t]*|[;:,](?:\*\*|\*|_)?[ \t]+)(?:\*\*|\*|_)?(?P<n>\d{{1,2}})"
                        rf"(?:[ \t]*[—–-])?[ \t]+(?P<name>{ALT})\b", re.I | re.M)),
    ("table", re.compile(rf"^\|[ \t]*(?P<n>\d{{1,2}})[ \t]*\|[ \t]*(?P<name>{ALT})[ \t]*(?:\(|\|)", re.I | re.M)),
    ("paren", re.compile(rf"(?P<name>{ALT_SINGULAR}){H}*\({H}*{QUAL}(?:dimensions?{H}+)?(?P<n>\d{{1,2}})(?={H}*[),;]|{H}+in\b)",
                         re.I)),
)
RETIRED = re.compile(r"data[ \t]+governance[ \t]+and[ \t]+cost", re.I)
WORDS = {"ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15}
COUNT_RE = re.compile(rf"(?P<pre>\bmodel\b[^.;\n|]{{0,30}}?)?(?P<lb>\[)?\b(?P<n>\d+|{'|'.join(WORDS)}) dimensions\b"
                      r"(?P<post>\]\((?P<link>[^)\n]*maturity-model\.md[^)\n]*)\)| ×| x \d|,? \d+ levels)?", re.I)
OVERLAP_RE = re.compile(r"(?P<pre>\bversion[ \t]+1[ \t]+)?\bobservability (?:dimension )?(?P<n>\d+)(?![\d–-])", re.I)


def clause_bounds(text, start, end):
    """The clause around [start, end): between '. ', '; ', '|' or a line break."""
    b = max(text.rfind("\n", 0, start), text.rfind("|", 0, start))
    for m in re.finditer(r"[.;!?](?=\s)", text[:start]):
        b = max(b, m.end() - 1)
    e = len(text)
    for m in re.compile(r"[.;!?](?=\s|$)|\||\n").finditer(text, end):
        e = m.start()
        break
    return b + 1, e


VERSION_WORD = re.compile(r"\b(?:model[ \t]+)?version[ \t]+(?P<v>\d+)\b(?!\.\d)|\b(?P<cur>current)\b", re.I)
# A count as of an earlier release: "before", "until" or "up to" a release number
HISTORICAL = re.compile(r"\b(?:before|until|up[ \t]+to)[ \t]+(?:release[ \t]+)?v?\d+\.\d+(?:\.\d+)?\b", re.I)
CURRENT = re.compile(r"\bcurrent\b", re.I)


def _versions(s):
    return {2 if m.group("cur") else int(m.group("v")) for m in VERSION_WORD.finditer(s)}


def _models(s):
    out = set()
    if re.search(r"\bSRE\b", s, re.I):
        out.add("sre")
    if re.search(r"\bobservability\b", s, re.I):
        out.add("observability")
    return out


def resolve(found_in_clause, found_in_segment):
    """The one qualifier that applies: the clause's, when it names one; when it names several, the
    one in the reference's own segment (from the last comma before it); else 'ambiguous'; None
    when the clause names none."""
    if not found_in_clause:
        return None
    if len(found_in_clause) == 1:
        return next(iter(found_in_clause))
    return next(iter(found_in_segment)) if len(found_in_segment) == 1 else "ambiguous"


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


ALL_FORMS = tuple(f for f, _ in FORMS) + ("retired", "count")


def check_dimension_references(text, path="", forms=ALL_FORMS):
    """Findings [(offset, form, what was said, why)] for the forms above. path: its repository-relative
    path, which tells an SRE page's link to its own model from one to the observability model.
    forms: the forms read (all by default; the case table turns each off in turn)."""
    out, seen = [], set()
    for form, pat in FORMS:
        if form not in forms:
            continue
        for m in pat.finditer(text):
            n = int(m.group("n"))
            pre = m.groupdict().get("pre") or ""
            why = judge(n, m.group("name"), pre, says_v1(text, pre, m.end("n"), m.end()))
            if why and m.start("n") not in seen:
                seen.add(m.start("n"))
                out.append((m.start(), form, re.sub(r"\s+", " ", m.group(0).strip(" |*")), why))
    for m in (RETIRED.finditer(text) if "retired" in forms else ()):
        cb, ce = clause_bounds(text, m.start(), m.end())
        segment = text[max(cb, text.rfind(",", cb, m.start()) + 1):ce]
        ver = resolve(_versions(text[cb:ce]), _versions(segment))
        if ver != 1:
            why = ("the clause names more than one version: say which this name is" if ver == "ambiguous"
                   else "version 1's name of dimension 11, attached here to the current version" if ver
                   else "version 1's name of dimension 11, not labelled version 1 in its clause")
            out.append((m.start(), "retired", m.group(0), why))
    for m in (COUNT_RE.finditer(text) if "count" in forms else ()):
        if not (m.group("pre") or m.group("post")):
            continue  # not a statement of the model's total ("12 dimensions were scored")
        cb, ce = clause_bounds(text, m.start("n"), m.end())
        whole = text[cb:ce]
        if HISTORICAL.search(whole) and not CURRENT.search(whole):
            continue  # a count as of an earlier release is history ("Before release 0.21.0, … 14 dimensions")
        # the segment: from the last comma before the count to the clause end, so a qualifier right
        # after it ("14 dimensions (version 2)") is its own
        segment = text[max(cb, text.rfind(",", cb, m.start("n")) + 1):ce]
        raw = m.group("n").lower()
        n = WORDS[raw] if raw in WORDS else int(raw)
        link = m.group("link") or ""
        model = resolve(_models(whole), _models(segment))
        if model is None and link:
            model = "sre" if "method/" not in link and path.startswith("sre/") else "observability"
        if model == "ambiguous":
            out.append((m.start("n"), "count", m.group(0).strip(), "the clause names both models: say which this count is"))
            continue
        if model == "sre":
            want, label = COUNT["sre"], "the SRE model"
        else:
            ver = resolve(_versions(whole), _versions(segment))
            if ver == "ambiguous":
                out.append((m.start("n"), "count", m.group(0).strip(), "the clause names more than one version: say which this count is"))
                continue
            ver = ver or 2
            if ver not in COUNT:
                continue  # a version this tool does not know
            want, label = COUNT[ver], f"observability version {ver}"
        if n != want:
            out.append((m.start("n"), "count", m.group(0).strip(), f"{label} has {want} dimensions"))
    return sorted(out)


def check_overlap_references(text):
    """Findings for "observability N" on the SRE side: N is an overlap dimension of the version the
    text names (2 unless "version 1" qualifies the number), and where the topic is named, that
    topic's number. The topic: in a table row, the row's first cell; else, or when that cell names
    none, the clause up to the number."""
    out = []
    for m in OVERLAP_RE.finditer(text):
        n = int(m.group("n"))
        ver = 1 if says_v1(text, m.group("pre"), m.end("n"), m.end()) else 2
        over = OVERLAPS[ver]
        ls = text.rfind("\n", 0, m.start()) + 1
        le = text.find("\n", m.end())
        line = text[ls:le if le >= 0 else len(text)]

        def topics(s):
            return {o for t, o, _, _ in over if re.search(TOPIC_WORDS[t], s, re.I)}
        named = topics(line.split("|")[1]) if line.startswith("|") and line.count("|") > 2 else set()
        if not named:
            cb, _ = clause_bounds(text, m.start(), m.end())
            named = topics(text[cb:m.start()])
        numbers = {o for _, o, _, _ in over}
        if n not in numbers:
            out.append((m.start(), "overlap", m.group(0), f"not an overlap dimension of observability version {ver} {sorted(numbers)}"))
        elif len(named) == 1 and n not in named:
            out.append((m.start(), "overlap", m.group(0), f"the topic named is observability {next(iter(named))} in version {ver}"))
    return out


EXCLUDED_DIRS = ("tools/tests/fixtures/maturity/",)  # test data; v1-model.yml is frozen
EXCLUDED_FILES = ("schemas/maturity.schema.yml",)  # tables generated from maturity.py; test_schemas.sh checks them


WALK_SKIP = {".git", "node_modules", "__pycache__", ".venv", "venv", ".mypy_cache", ".ruff_cache", ".pytest_cache"}


def repository_files(root):
    """Tracked files (git ls-files). Outside a git repository (git says "not a git repository", or
    git is not installed: an unpacked archive), every file under root but WALK_SKIP, and says so on
    stderr. Any other git failure, here or in ls-files, is an error (RuntimeError,
    CalledProcessError)."""
    try:
        r = subprocess.run(["git", "-C", root, "rev-parse", "--is-inside-work-tree"], capture_output=True, text=True)
        if r.returncode == 0 and r.stdout.strip() == "true":
            inside = True
        elif r.returncode != 0 and "not a git repository" in r.stderr:
            inside = False
        else:
            raise RuntimeError(f"git rev-parse in {root}: exit {r.returncode}, {(r.stdout + r.stderr).strip()!r}")
    except FileNotFoundError:
        inside = False  # no git installed
    if inside:
        raw = subprocess.run(["git", "-C", root, "ls-files", "-z"], capture_output=True, check=True).stdout
        return sorted(f for f in raw.decode("utf-8", "surrogateescape").split("\0") if f)
    print(f"! {root} is not a git checkout: reading every file under it, {sorted(WALK_SKIP)} left out", file=sys.stderr)
    files = []
    for d, subdirs, names in os.walk(root):
        subdirs[:] = sorted(x for x in subdirs if x not in WALK_SKIP)
        files += [os.path.relpath(os.path.join(d, f), root).replace(os.sep, "/") for f in names]
    return sorted(files)


def should_scan(rel):
    """Whether a repository-relative path is checked, decided before the file is read."""
    return (rel.endswith((".md", ".yml", ".yaml")) and rel not in EXCLUDED_FILES
            and not any(rel.startswith(d) for d in EXCLUDED_DIRS))


def scanned_text(rel, text):
    """The text a file is checked on; None when it is not checked. CHANGELOG.md: the Unreleased
    section only (the released ones are history), with inline code spans blanked: an example
    quoted in backticks is not a reference. Offsets and line numbers are kept."""
    if not should_scan(rel):
        return None
    if rel != "CHANGELOG.md":
        return text
    m = re.search(r"^## Unreleased\b.*?(?=^## |\Z)", text, re.M | re.S)
    if not m:
        return ""
    keep = re.sub(r"`[^`\n]*`", lambda c: " " * len(c.group(0)), m.group(0))
    blank = lambda s: re.sub(r"[^\n]", " ", s)  # noqa: E731
    return blank(text[:m.start()]) + keep + blank(text[m.end():])


def check_repository(root, files=None):
    """(files checked, findings [(path, line, form, what was said, why)]) over the repository.
    Paths are filtered before a file is read, so a binary or non-UTF-8 file of another kind is
    never decoded."""
    files = repository_files(root) if files is None else files
    checked, out = 0, []
    for f in files:
        if not should_scan(f) or not os.path.isfile(os.path.join(root, f)):
            continue
        with open(os.path.join(root, f), encoding="utf-8") as fh:
            text = scanned_text(f, fh.read())
        checked += 1
        out += [(f, line_of(text, o), form, said, why) for o, form, said, why in check_dimension_references(text, f)]
    return checked, out


def line_of(text, pos):
    return text.count("\n", 0, pos) + 1
