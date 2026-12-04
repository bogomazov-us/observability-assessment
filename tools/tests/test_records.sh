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

# Cross-model references: where the SRE side names an observability dimension by number, the
# number is an overlap dimension of version 2 (7, 8, 9, 11), unless the text says version 1.
# Where its context (80 characters before it, a table row's name cell) names one overlap topic,
# the number is that topic's counterpart.
import glob
over_v2 = {o for _, o, _, _ in c.get("OVERLAPS")}
topic_words = {7: r"\bSLOs?\b", 8: r"\balert", 9: r"\bincident", 11: r"\breleases?\b"}
assert set(topic_words) == over_v2, "topic_words must name every version 2 overlap dimension"
files = glob.glob(f"{root}/sre/**/*.md", recursive=True) + [f"{root}/method/traceability.md"]
stale = []
for f in files:
    for i, line in enumerate(open(f).read().splitlines(), 1):
        for m in re.finditer(r"observability (?:dimension )?(\d+)(?![\d–-])", line):
            tail = line[m.end():m.end() + 40]
            if re.match(r"\W{0,3}(?:in |of )?(?:model )?version 1\b", tail):  # the number itself is a version 1 one
                continue
            n = int(m.group(1))
            # the topic: the 80 characters before the number, and in a table row its name cell
            cells = line.split("|")
            context = line[max(0, m.start() - 80):m.start()] + (" " + cells[2] if line.startswith("|") and len(cells) > 2 else "")
            named = {o for _, o, _, _ in c.get("OVERLAPS")
                     if re.search(topic_words[o], context, re.I)}
            if n not in over_v2 or (len(named) == 1 and n not in named):
                stale.append(f"{os.path.relpath(f, root)}:{i}: {m.group(0)}")
if stale:
    print("✗ observability numbers outside the version 2 overlaps, or not their topic's counterpart:\n  " + "\n  ".join(stale)); fail = 1
else:
    print(f"✓ SRE pages and traceability: observability numbers are version 2 overlap dimensions; where one topic is named, its counterpart ({len(files)} files)")
sys.exit(fail)
PY
