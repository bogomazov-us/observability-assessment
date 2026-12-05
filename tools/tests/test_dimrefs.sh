#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# The dimension-reference checker (tools/tests/dimrefs.py) on a table of cases: correct references,
# stale ones, deliberate version 1 ones, SRE ones, comparisons and text that is not a reference.
# Each stale case names the form that must report it, and with all forms on, it is reported by
# that form only. Then each form is turned off in turn: every case named for it must go
# unreported, so no other form covers for it, and a form that stops matching fails here.
# Also: the CHANGELOG section rule, the fixture exclusion, a tracked non-UTF-8 file of another
# kind (never read), and the walk outside a git checkout.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
python3 - "$here" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import dimrefs

# The current observability count, from the table (15 since 0.21.0): ordinary current-count cases
# follow the model; historical and stale examples stay literal
CUR = dimrefs.COUNT[2]
CUR_WORD = {v: k for k, v in dimrefs.WORDS.items()}[CUR]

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
    (f"## Observability model, {CUR} dimensions (model version 2)", "", None),
    (f"| {CUR} dimensions × 5 levels |", "", None),
    (f"{CUR} dimensions, 5 levels, each score justified", "", None),
    ("In version 1 the model had 12 dimensions.", "", None),
    ("## SRE model, 10 dimensions", "", None),
    (f"| Model | [{CUR} dimensions](../method/maturity-model.md) | [10 dimensions](maturity-model.md) |", "sre/README.md", None),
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
    # line-local: a reference does not run across a line break
    ("dimension 6\nSLOs are defined", "", None),
    ("SLOs\n(dimension 6)", "", None),
    ("| 6\nSLOs |", "", None),
    ("Data governance\nand cost", "", None),
    ("version 1\ndimension 7, SLOs", "", None),
    # comparisons: the qualifier attached to the count or the name wins; both versions or both
    # models in one clause with none attached is reported
    (f"Unlike version 1, the version 2 model has {CUR} dimensions.", "", None),
    ("Unlike version 1, the version 2 model has 12 dimensions.", "", "count"),
    ("Unlike version 2, the version 1 model had 12 dimensions.", "", None),
    (f"The current model has {CUR} dimensions.", "", None),
    ("Unlike version 1, version 2 uses Data governance and cost.", "", "retired"),
    ("Unlike version 2, version 1 used Data governance and cost.", "", None),
    ("Version 1 and version 2: the model has 14 dimensions.", "", "count"),
    (f"Unlike SRE, the observability model has {CUR} dimensions.", "", None),
    ("Unlike SRE, the observability model has 10 dimensions.", "", "count"),
    ("Unlike the observability model, the SRE model has 10 dimensions.", "", None),
    ("Unlike the observability model, the SRE model has 14 dimensions.", "", "count"),
    # a count as of a named release is history, not checked against the current catalog
    ("Before release 0.21.0, the version 2 model had 14 dimensions.", "", None),
    ("Until 0.19.0 the model had 12 dimensions.", "", None),
    ("Before release 0.21.0, the model had 14 dimensions.", "", None),
    ("The current model has 14 dimensions.", "", "count"),
    # dimension 15 (added in 0.21.0): its name under its number, and under another
    ("dimension 15, AI and LLM system observability", "", None),
    ("AI and LLM system observability (dimension 15)", "", None),
    ("dimension 14, AI and LLM system observability", "", "dimension"),
    ("| 13 AI and LLM system observability | 2 |", "", "list"),
    # a release named without dating the count earlier, or "current", is not history
    ("Release 0.21.0 introduces a model with 12 dimensions.", "", "count"),
    ("After release 0.21.0, the current model has 12 dimensions.", "", "count"),
    ("Before release 0.21.0 and still today, the current model has 12 dimensions.", "", "count"),
    # a qualifier right after the count is its own
    (f"Unlike version 1, the model has {CUR} dimensions (version 2).", "", None),
    ("Unlike version 1, the model has 12 dimensions (version 2).", "", "count"),
    # model qualifiers in any case
    ("The sre model has 10 dimensions.", "", None),
    ("The sre model has 12 dimensions.", "", "count"),
    # spelled-out counts
    (f"The observability model has {CUR_WORD} dimensions.", "", None),
    ("The observability model has twelve dimensions.", "", "count"),
    ("The SRE model has ten dimensions.", "", None),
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
    # the topic: the row's first cell; in prose, the clause up to the number
    ("Alerts were reviewed separately. See observability 7 for the error-budget policy.", None),
    ("Alerts were reviewed; see observability 7 for the error budget.", None),
    ("For alerts see observability 7.", "overlap"),
    ("| SLOs | alerts are elsewhere; see observability 7 |", None),
    ("| SLOs | see observability 8 |", "overlap"),
]

fail = 0
for text, path, want in CASES:
    got = dimrefs.check_dimension_references(text, path)
    forms = {f for _, f, _, _ in got}
    if (want is None and got) or (want is not None and forms != {want}):
        print(f"✗ {text!r}: expected {want or 'nothing'}, got {got or 'nothing'}"); fail = 1
# Each form off in turn: its cases go unreported
for form in dimrefs.ALL_FORMS:
    mine = [(t, p) for t, p, w in CASES if w == form]
    if not mine:
        print(f"✗ no case for the form {form}"); fail = 1
    others = tuple(f for f in dimrefs.ALL_FORMS if f != form)
    for t, p in mine:
        left = dimrefs.check_dimension_references(t, p, forms=others)
        if left:
            print(f"✗ with {form} off, {t!r} is still reported: {left}"); fail = 1
for text, want in OVERLAP:
    got = dimrefs.check_overlap_references(text)
    if (want is None and got) or (want is not None and {f for _, f, _, _ in got} != {want}):
        print(f"✗ overlap {text!r}: expected {want or 'nothing'}, got {got or 'nothing'}"); fail = 1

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
if dimrefs.scanned_text("schemas/maturity.schema.yml", "") is not None \
        or dimrefs.scanned_text("schemas/maturity.schema.yml.backup.yml", "") is None \
        or dimrefs.scanned_text("schemas/engagement-state.schema.yml", "") is None:
    print("✗ the generated-schema exclusion is not exactly that one file"); fail = 1
# The repository walk: a tracked non-UTF-8 file of another kind is never read; outside a git
# checkout every file is read but .git and node_modules, and the walk says so
import os, subprocess, tempfile, contextlib, io
with tempfile.TemporaryDirectory() as tmp:
    os.makedirs(f"{tmp}/node_modules")
    open(f"{tmp}/image.png", "wb").write(b"\x89PNG\xff\xfe not utf-8")
    open(f"{tmp}/doc.md", "w").write("Moves dimension 6, SLOs.\n")
    open(f"{tmp}/node_modules/dep.md", "w").write("Moves dimension 6, SLOs.\n")
    err = io.StringIO()
    with contextlib.redirect_stderr(err):
        n, found = dimrefs.check_repository(tmp)
    if (n, [x[0] for x in found]) != (1, ["doc.md"]) or "not a git checkout" not in err.getvalue():
        print(f"✗ walk outside git: {n} files, {found}, stderr {err.getvalue()!r}"); fail = 1
    git = ["git", "-C", tmp, "-c", "user.name=t", "-c", "user.email=tester"]
    subprocess.run(git + ["init", "-q"], check=True)
    subprocess.run(git + ["add", "image.png", "doc.md"], check=True)
    subprocess.run(git + ["commit", "-qm", "t"], check=True)
    open(f"{tmp}/untracked.md", "w").write("Moves dimension 6, SLOs.\n")
    err = io.StringIO()
    with contextlib.redirect_stderr(err):
        n, found = dimrefs.check_repository(tmp)
    if (n, [x[0] for x in found]) != (1, ["doc.md"]) or err.getvalue():
        print(f"✗ git checkout: {n} files, {found}, stderr {err.getvalue()!r}"); fail = 1
# An unexpected git failure is an error, not a walk: a root git cannot enter, and a .git directory
for bad in (f"{sys.argv[1]}/no-such-directory", None):
    with tempfile.TemporaryDirectory() as tmp:
        if bad is None:
            subprocess.run(["git", "-C", tmp, "init", "-q"], check=True)
            bad = f"{tmp}/.git"
        try:
            dimrefs.repository_files(bad)
            print(f"✗ git failure in {bad}: walked instead of failing"); fail = 1
        except (RuntimeError, subprocess.CalledProcessError):
            pass
if not fail:
    print(f"✓ dimension references: {len(CASES) + len(OVERLAP)} cases; each form, turned off, leaves its own cases "
          "unreported; CHANGELOG read in its Unreleased section; the fixture exclusion stops at the directory; "
          "tracked files only, a non-UTF-8 file of another kind not read; the walk outside git says so; "
          "another git failure is an error")
sys.exit(fail)
PY
