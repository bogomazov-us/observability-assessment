#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# The dimension-reference checker (tools/tests/dimrefs.py) on a table of cases: correct references,
# stale ones, deliberate version 1 ones, SRE ones and text that is not a reference. Each stale case
# names the form that must catch it, and every form catches at least one case on its own, so a
# form that stops matching, or a checker that finds nothing, fails here.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
python3 - "$here" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import dimrefs

# (text, path, the form expected to report it, or None when nothing is reported)
CASES = [
    # dimension form, every separator: right, then wrong
    ("Moves dimension 7, SLOs.", "", None),
    ("dimension 7: SLOs", "", None),
    ("dimension 7 (SLOs)", "", None),
    ("dimension 7 — SLOs", "", None),
    ("dimension 7—SLOs", "", None),
    ("dimension 7 – SLOs", "", None),
    ("dimension 7 - SLOs", "", None),
    ("maturity dimension 12, telemetry data governance and protection", "", None),
    ("Moves dimension 6, SLOs.", "", "dimension"),
    ("dimension 6: SLOs", "", "dimension"),
    ("dimension 6 (SLOs)", "", "dimension"),
    ("dimension 6 — SLOs", "", "dimension"),
    ("dimension 6—SLOs", "", "dimension"),
    ("dimension 6 – SLOs", "", "dimension"),
    ("dimension 6 - SLOs", "", "dimension"),
    ("maturity dimension 11, telemetry data governance and protection", "", "dimension"),
    # list form: table cell, after a colon or semicolon, emphasis, bullet with a dash
    ("| 7 SLOs | 1 | none |", "", None),
    ("**Block the next step:** 4 Error semantics; 6 Business outcome data; 7 SLOs", "", None),
    ("**7 SLOs**", "", None),
    ("- 8 – Alert quality", "", None),
    ("| 6 SLOs | 1 | none |", "", "list"),
    ("**Block the next step:** 3 Error semantics; 6 Business outcome data", "", "list"),
    ("**6 SLOs**", "", "list"),
    ("- 7 – Alert quality", "", "list"),
    # table form
    ("| 7 | SLOs | None |", "", None),
    ("| 6 | SLOs | None |", "", "table"),
    # parenthesised form, singular included
    ("Alert quality (dimension 8)", "", None),
    ("SLO (dimension 7)", "", None),
    ("Incident response (observability 9)", "", None),
    ("Telemetry data governance and protection (12), telemetry cost (13)", "", None),
    ("SLOs (dimension 6)", "", "paren"),
    ("SLO (dimension 6)", "", "paren"),
    ("telemetry cost (12)", "", "paren"),
    # model qualifiers: an explicit model reads its own table
    ("SRE dimension 2, SLOs and error budgets", "", None),
    ("SRE maturity dimension 9 (Backup and disaster recovery)", "", None),
    ("| 2 SLOs and error budgets | not scored |", "", None),
    ("observability dimension 2, SLOs and error budgets", "", "dimension"),
    ("SRE dimension 7, SLOs", "", "dimension"),
    ("SRE dimension 3, SLOs and error budgets", "", "dimension"),
    ("| 3 SLOs and error budgets | not scored |", "", "list"),
    # version 1: checked against version 1, not let through
    ("SLOs (dimension 6) in version 1", "", None),
    ("version 1 dimension 11, Data governance and cost", "", None),
    ("dimension 6, SLOs, in version 1", "", None),
    ("SLOs (dimension 7) in version 1", "", "paren"),
    ("version 1 dimension 11, Operational analytics", "", "dimension"),
    ("version 1 dimension 7, SLOs", "", "dimension"),
    # the retired name: version 1 in the same clause
    ("Data governance and cost (version 1) became two dimensions.", "", None),
    ("Data governance and cost is scored here.", "", "retired"),
    ("Version 1 is obsolete. Data governance and cost is scored here.", "", "retired"),
    # counts of a model's total, keyed off the tables; other counts left alone
    ("## Observability model, 14 dimensions (model version 2)", "", None),
    ("| 14 dimensions × 5 levels |", "", None),
    ("14 dimensions, 5 levels, each score justified", "", None),
    ("In version 1 the model had 12 dimensions.", "", None),
    ("## SRE model, 10 dimensions", "", None),
    ("| Model | [14 dimensions](../method/maturity-model.md) | [10 dimensions](maturity-model.md) |", "sre/README.md", None),
    ("12 dimensions were scored in the first round.", "", None),
    ("The observability model has 12 dimensions.", "", "count"),
    ("Version 1 is obsolete. The current model has 12 dimensions.", "", "count"),
    ("| 12 dimensions × 5 levels |", "", "count"),
    ("[12 dimensions](../method/maturity-model.md)", "sre/README.md", "count"),
    # not references
    ("| Checked | 4 signal rows, 1 SLO, 1 proposed P1 alert |", "", None),
    ("Rows for dimension 2 cover the error-budget policy only", "", None),
    ("SLO (99.9 % over 28 days)", "", None),
    ("6. SLOs are defined per function", "", None),
]
# check_overlap_references: (text, expected form or None)
OVERLAP = [
    ("| Alerts | No rows for dimension 3: \"see observability 8\" |", None),
    ("| Alerts | No rows for dimension 3: \"see observability 7\" |", "overlap"),
    ("SLOs are scored in observability dimension 7", None),
    ("SLOs are scored in observability 6 in version 1", None),
    ("SLOs are scored in observability 6", "overlap"),
    ("SLOs were scored in observability 7 (version 1)", "overlap"),
    ("see observability 3", "overlap"),
]

fail = 0
caught_alone = set()
for text, path, want in CASES:
    got = dimrefs.check_dimension_references(text, path)
    forms = {f for _, f, _, _ in got}
    if (want is None and got) or (want is not None and forms != {want}):
        print(f"✗ {text!r}: expected {want or 'nothing'}, got {got or 'nothing'}"); fail = 1
    elif want:
        caught_alone.add(want)
for text, want in OVERLAP:
    got = dimrefs.check_overlap_references(text)
    if (want is None and got) or (want is not None and {f for _, f, _, _ in got} != {want}):
        print(f"✗ overlap {text!r}: expected {want or 'nothing'}, got {got or 'nothing'}"); fail = 1
    elif want:
        caught_alone.add(want)
every = {f for f, _ in dimrefs.FORMS} | {"retired", "count", "overlap"}
if caught_alone != every:
    print(f"✗ forms that catch no case on their own: {sorted(every - caught_alone)}"); fail = 1

# CHANGELOG.md: only the Unreleased section is read, and a quoted example in backticks is skipped
log = ("# Changelog\n\n## Unreleased\n\n- `Data governance and cost` was renamed.\n- Data governance and cost.\n\n"
       "## 0.20.0\n\n- Data governance and cost split.\n")
got = dimrefs.check_dimension_references(dimrefs.scanned_text("CHANGELOG.md", log))
if [dimrefs.line_of(log, o) for o, *_ in got] != [6]:
    print(f"✗ CHANGELOG: expected one finding on line 6, got {got}"); fail = 1
# Excluded directory on its boundary only
if dimrefs.scanned_text("tools/tests/fixtures/maturity/x.yml", "") is not None \
        or dimrefs.scanned_text("tools/tests/fixtures/maturity-schema/x.yml", "") is None:
    print("✗ fixture exclusion is not on the directory boundary"); fail = 1
if not fail:
    print(f"✓ dimension references: {len(CASES) + len(OVERLAP)} cases; every form catches a case on its own; "
          "CHANGELOG read in its Unreleased section; the fixture exclusion stops at the directory")
sys.exit(fail)
PY
