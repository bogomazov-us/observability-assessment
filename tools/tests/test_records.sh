#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# The status table in method/records.md lists, for each set a tool enforces, exactly the values
# the tool accepts. Reads the table and the tools' constants (by parsing, not importing).
# Also: maturity.py's SRE_DIMENSIONS and OVERLAPS match the tables of sre/maturity-model.md
# (until that page exists, tools/tests/fixtures/maturity/sre-model.md, the PRD and brief tables),
# and DIMENSIONS_V2, V1_TO_V2 and CHANGED_FROM match the dimension and model-version tables of
# method/maturity-model.md.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
python3 - "$here/../.." <<'PY'
import ast, re, sys
root = sys.argv[1]

# set name in the table -> (tool, constant)
ENFORCED = {
    "Stage status": ("stagegate.py", "STATUSES"),
    "Signal state": ("speclint.py", "SIGNAL_STATES"),
    "Spec row status": ("speclint.py", "SPEC_ROW_STATUSES"),
    "Alert state": ("speclint.py", "ALERT_STATES"),
    "Error class": ("speclint.py", "CLASSES"),
    "User impact": ("speclint.py", "USER_IMPACTS"),
    "Severity": ("speclint.py", "SEVERITIES"),
    "Confidence": ("maturity.py", "CONFIDENCE"),
    "Maturity score": ("maturity.py", "STATUSES"),
    "Report acceptance": ("stagegate.py", "ACCEPTANCE"),
}

def constants(tool, raw=False):
    tree = ast.parse(open(f"{root}/tools/{tool}").read())
    out = {}
    for node in tree.body:
        if isinstance(node, ast.Assign) and len(node.targets) == 1 and isinstance(node.targets[0], ast.Name):
            try:
                v = ast.literal_eval(node.value)
                out[node.targets[0].id] = v if raw else set(v)
            except (ValueError, TypeError):
                pass
    return out

text = open(f"{root}/method/records.md").read()
section = text.split("## Status sets", 1)[1].split("\n## ", 1)[0]
rows = {}
for line in section.splitlines():
    cells = [c.strip() for c in line.strip().strip("|").split("|")]
    if len(cells) >= 2 and cells[0] not in ("Set", "") and not set(cells[0]) <= set("-"):
        rows[cells[0]] = set(re.findall(r"`([^`]+)`", cells[1]))

fail = 0
for name, (tool, const) in ENFORCED.items():
    tool_values = constants(tool).get(const)
    if tool_values is None:
        print(f"✗ {tool}: no constant {const}"); fail = 1; continue
    if name not in rows:
        print(f"✗ records.md: no row '{name}'"); fail = 1; continue
    if rows[name] != tool_values:
        print(f"✗ {name}: records.md {sorted(rows[name])} != {tool} {const} {sorted(tool_values)}"); fail = 1
    else:
        print(f"✓ {name} = {tool} {const}")
for name, values in rows.items():
    if values and name not in ENFORCED:
        print(f"✗ {name}: values in code but no tool mapped in this test"); fail = 1

# SRE model: dimension table ("| # | Dimension |") and overlap table ("| Topic | Observability | SRE | Combined |")
import os
page = f"{root}/sre/maturity-model.md"
if not os.path.exists(page):
    page = f"{root}/tools/tests/fixtures/maturity/sre-model.md"
tables, cur = [], None
for line in open(page).read().splitlines():
    if line.startswith("|"):
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if cur is None:
            cur = {"head": cells, "rows": []}; tables.append(cur)
        elif not set("".join(cells)) <= set("-: "):
            cur["rows"].append(cells)
    else:
        cur = None

def where_scored(text):
    t = text.lower()
    if "both scored" in t:
        return "both"
    m = re.search(r"scored in (observability|sre)", t) or re.search(r"refers to (observability|sre)", t)
    return m.group(1) if m else None

def first_int(text):
    m = re.match(r"\s*(\d+)", text)
    return int(m.group(1)) if m else None

rel = os.path.relpath(page, root)
c = constants("maturity.py", raw=True)
dims = {int(r[0]): r[1] for t in tables if t["head"][:2] == ["#", "Dimension"] for r in t["rows"] if r[0].isdigit()}
over = tuple((r[0], first_int(r[1]), first_int(r[2]), where_scored(r[3]))
             for t in tables if t["head"][:4] == ["Topic", "Observability", "SRE", "Combined"] for r in t["rows"])
for name, doc_value, const in (("SRE dimensions", dims, "SRE_DIMENSIONS"), ("Overlap table", over, "OVERLAPS")):
    if not doc_value:
        print(f"✗ {rel}: no {name} table"); fail = 1
    elif doc_value != c.get(const):
        print(f"✗ {name}: {rel} {doc_value} != maturity.py {const} {c.get(const)}"); fail = 1
    else:
        print(f"✓ {name} = maturity.py {const} ({rel})")
# Observability model: the dimension table and the model-version table of method/maturity-model.md
obs = open(f"{root}/method/maturity-model.md").read()
def md_rows(text, head0):
    out, on = [], False
    for line in text.splitlines():
        if line.startswith("|"):
            cells = [x.strip() for x in line.strip().strip("|").split("|")]
            if cells[0] == head0:
                on = True; continue
            if on and not set("".join(cells)) <= set("-: "):
                out.append(cells)
        else:
            on = False
    return out
names = {int(r[0]): re.sub(r" \(optional.*\)$", "", r[1]) for r in md_rows(obs, "#") if r[0].isdigit()}
vers = md_rows(obs, "Id")
ids = {int(r[1]): r[0].strip("`") for r in vers}
v1 = {}
for r in vers:
    for m in re.findall(r"\d+", r[2]):
        v1.setdefault(int(m), []).append(int(r[1]))
changed = {int(r[1]): int(re.search(r"from (\d)", r[3]).group(1)) for r in vers if "re-scored" in r[3]}
c = constants("maturity.py", raw=True)
want_v2 = {n: (names.get(n), ids.get(n)) for n in names}
for label, doc_value, code in (("Observability dimensions and ids", want_v2, c.get("DIMENSIONS_V2")),
                               ("Version 1 -> 2 map", {k: tuple(v) for k, v in v1.items()}, c.get("V1_TO_V2")),
                               ("Re-scored from level", changed, c.get("CHANGED_FROM"))):
    if doc_value != code:
        print(f"✗ {label}: method/maturity-model.md {doc_value} != maturity.py {code}"); fail = 1
    else:
        print(f"✓ {label} = maturity.py (method/maturity-model.md)")
# Version 1 is frozen: DIMENSIONS_V1 and OVERLAPS_V1 against a fixture that is never edited
import yaml
frozen = yaml.safe_load(open(f"{root}/tools/tests/fixtures/maturity/v1-model.yml"))
fd = {int(k): v for k, v in frozen["dimensions"].items()}
fo = tuple(tuple(x) for x in frozen["overlaps"])
for label, want, got in (("Version 1 dimensions", fd, c.get("DIMENSIONS_V1")), ("Version 1 overlaps", fo, c.get("OVERLAPS_V1"))):
    if want != got:
        print(f"✗ {label}: frozen fixture {want} != maturity.py {got}"); fail = 1
    else:
        print(f"✓ {label} = the frozen fixture")

# Dimension references in prose (tools/tests/dimrefs.py; its cases: tools/tests/test_dimrefs.sh).
# Cross-model: on the SRE side and in traceability, "observability N" is an overlap dimension of
# the version it names, and where its context names one overlap topic, that topic's number.
sys.path.insert(0, f"{root}/tools/tests")
import dimrefs
files = dimrefs.repository_files(root)
cross = [f for f in files if f.endswith(".md") and (f.startswith("sre/") or f == "method/traceability.md"
         or re.fullmatch(r"tools/tests/fixtures/prompts/sre-[^/]*\.md", f))]
stale = []
for f in cross:
    text = open(f"{root}/{f}", encoding="utf-8").read()
    stale += [f"{f}:{dimrefs.line_of(text, o)}: '{said}': {why}" for o, _, said, why in dimrefs.check_overlap_references(text)]
if stale:
    print("✗ observability numbers outside the overlaps, or not their topic's counterpart:\n  " + "\n  ".join(stale)); fail = 1
else:
    print(f"✓ SRE pages, SRE prompts and traceability: observability numbers are overlap dimensions of the version they name; where one topic is named, its counterpart ({len(cross)} files)")
# Everywhere (tracked Markdown and YAML; CHANGELOG.md: the Unreleased section; not the maturity
# fixtures): a number that stands with a dimension's name in a supported form is that name's number
# in the model and version the text names; version 1's retired name and counts say version 1.
wrong, scanned = [], 0
for f in files:
    if not os.path.isfile(f"{root}/{f}"):
        continue
    text = dimrefs.scanned_text(f, open(f"{root}/{f}", encoding="utf-8").read())
    if text is None:
        continue
    scanned += 1
    wrong += [f"{f}:{dimrefs.line_of(text, o)}: {form}: '{said}': {why}"
              for o, form, said, why in dimrefs.check_dimension_references(text, f)]
if wrong:
    print("✗ dimension references that do not match the model tables (supported forms: tools/tests/dimrefs.py):\n  " + "\n  ".join(wrong)); fail = 1
else:
    print(f"✓ Dimension references in the supported forms match the model tables of the version they name ({scanned} files)")
sys.exit(fail)
PY
