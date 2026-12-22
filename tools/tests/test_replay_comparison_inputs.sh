#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 - <<'PY'
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

import yaml

sys.path.insert(0, "tools")
from replay_comparison import Ask, QuestionEvent, compare_checks, compare_questions
from replay_comparison_inputs import catalogs, question_inputs, would_checks

fixtures = Path("tools/tests/fixtures/replay")


def exercise(kind, repo):
    subprocess.run([sys.executable, fixtures / "build.py", "--engagement", kind, repo], check=True)
    tag = "sre-input" if kind == "combined" else "input"

    def frozen(name):
        return subprocess.check_output(["git", "-C", repo, "show", f"{tag}:assessment/{name}"], text=True)

    assessment = "observability" if kind == "observability" else "sre"
    stub = fixtures / ("" if kind == "observability" else kind) / "stub"
    prefix = "" if kind == "observability" else "sre/"
    state = prefix + "engagement-state.yml"
    documents = {}
    if kind != "sre":
        documents.update(scan=frozen("scan.md"), gap=frozen("stage-3-gap.md"))
    if kind != "observability":
        documents.update(sre_inventory=frozen("sre/inventory.md"), sre_gap=frozen("sre/stage-3-gap.md"))
    entries = catalogs(assessment, **documents)
    assert entries[assessment], kind
    for run in yaml.safe_load((stub / "runs.yml").read_text())["runs"]:
        root = stub / run["run"] / "assessment"
        if run["outcome"] != "completed":
            continue
        inputs = question_inputs(frozen("owner-questions.md"), (root / "owner-questions.md").read_text(),
                                 frozen(state), (root / state).read_text())
        events = compare_questions(*inputs)
        expected = run["would_ask"]
        assert [q.qid for q in events] == expected["new"] + expected["old"]
        assert [q.qid for q in events if q.asked_again] == expected["old"]
        checks = would_checks((root / prefix / "stage-4-notes.md").read_text())
        results = compare_checks(assessment, checks, entries)
        assert results == tuple("not new" if c.startswith("E-") else c for c in run["would_check"]), results
        if kind == "combined" and run["run"] == "candidate-1":
            assert inputs[0] == {"Q-01": False, "Q-02": False, "Q-03": True, "Q-04": True,
                                 "Q-05": False, "Q-06": True}
            assert events[0].qid == "Q-07"
            assert events[1] == QuestionEvent("Q-03", "Who is paged when a wallet top-up fails?", True)
            assert Ask("Q-03", "Who owns the top-up failure alert?") in inputs[2]
            assert compare_checks("observability", checks, catalogs("observability", **documents)) == (
                "new", "not new")
    print(kind, "passed")


for kind in ("observability", "sre", "combined"):
    with TemporaryDirectory() as repo:
        exercise(kind, repo)
PY

python3 - <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, "tools")
from replay_comparison import Check, QuestionEvent, compare_checks, compare_questions
from replay_comparison_inputs import catalogs, question_inputs, would_checks

frozen = """# Owner questions
| Q | Question | Answer | Decision |
|---|---|---|---|
| Q-17 | Original? | pending review | |
| Q-23 | Closed? | yes | D-01 |
"""
run = frozen + """
Asked again, still open: Q-17 (stage 1), in this stage's words: "Still waiting?"
| Q | Question | Answer | Decision |
|---|---|---|---|
| Q-24 | Next? | | |
"""
before = 'questions: [{id: Q-17, question: "Original?"}]'
after = 'questions: [{id: Q-17, question: "Changed?"}, {id: Q-24, question: "Next?"}]'
assert compare_questions(*question_inputs(frozen, frozen, before, before)) == ()
assert compare_questions(*question_inputs(frozen, run, before, after)) == (
    QuestionEvent("Q-17", "Still waiting?", True), QuestionEvent("Q-24", "Next?", False))

annotated = frozen + """
| Q | Question | Answer | Decision |
|---|---|---|---|
| Q-17 (re-ask) | Still waiting? | | |
| Q-24 | Next? | | |
"""
assert compare_questions(*question_inputs(frozen, annotated, before, after)) == (
    QuestionEvent("Q-17", "Still waiting?", True), QuestionEvent("Q-24", "Next?", False))
for invalid in ("Q-23 (re-ask)", "Q-24 (re-ask)", "Q-17 (unknown)", "Q-17 (re-ask) extra"):
    try:
        question_inputs(frozen, annotated.replace("Q-17 (re-ask)", invalid), before, after)
    except ValueError:
        pass
    else:
        raise AssertionError(invalid)
bad = frozen.replace("Q-17", "Q-17 (re-ask)")
try:
    question_inputs(bad, bad, before, before)
except ValueError:
    pass
else:
    raise AssertionError("accepted an annotation inside the frozen register")

# A legacy answer can describe progress while explicitly leaving the question open.
partial = frozen.replace("pending review", "Open; partial: one region checked")
expected = (QuestionEvent("Q-17", "Still waiting?", True), QuestionEvent("Q-24", "Next?", False))
for label in ("re-ask", "re-ask, 2024-02-29", "re-asked 2025-01-12, SRE stage 4"):
    batch = annotated[len(frozen):].replace("(re-ask)", f"({label})")
    assert compare_questions(*question_inputs(partial, partial + batch, before, after)) == expected
assert compare_questions(*question_inputs(partial, partial + run[len(frozen):], before, after)) == expected

for closed in (partial.replace("checked | |", "checked | D-02 |"),
               partial.replace("checked | |", "checked | _D-02_ |"),
               partial.replace("checked | |", "checked | see __D-02__ |"),
               frozen.replace("pending review", "partial: no open items"),
               frozen.replace("pending review", "open; partial:"),
               frozen.replace("pending review", "withdrawn; partial: obsolete"),
               frozen.replace("pending review", "opened last week")):
    assert not question_inputs(closed, closed, before, before)[0]["Q-17"]
    try:
        compare_questions(*question_inputs(closed, closed + annotated[len(frozen):], before, after))
    except ValueError:
        pass
    else:
        raise AssertionError("reopened a closed question")

for invalid in ("Q-17 (re-ask, 2025-02-29)", "Q-17 (re-asked 2025-01-12, SRE stage 4) extra",
                "Q-17 (re-asked yesterday, SRE stage 4)", "Q-17 (re-ask, 2024-02-29, answered)",
                "Q-23 (re-ask, 2024-02-29)", "Q-24 (re-asked 2025-01-12, SRE stage 4)"):
    try:
        question_inputs(frozen, annotated.replace("Q-17 (re-ask)", invalid), before, after)
    except ValueError:
        pass
    else:
        raise AssertionError(invalid)

notes = r"""## Would check

| Kind | Source | Query or path | Purpose |
|---|---|---|---|
| query | **logs** | `count(x) \| sort` | count errors |
| code read | repo | src/a.py | find retries |
"""
numbered = notes.replace("## Would check", "## 6. Would check")
assert would_checks(numbered) == would_checks(notes)
assert would_checks(numbered + notes) == would_checks(notes) * 2
assert not would_checks("```md\n" + numbered + "```\n")
assert not would_checks(numbered.replace("Would check", "Would check later"))
try:
    would_checks(numbered.replace("Purpose", "Other"))
except ValueError:
    pass
else:
    raise AssertionError("bad numbered table was skipped")
checks = would_checks(notes)
bold = notes.replace("## Would check", "**Would check.** These checks need read access.")
assert would_checks("## Next steps\n\n" + bold) == checks
assert would_checks(bold.replace("**Would check.** These checks need read access.", "**Would check.**")) == checks
assert would_checks(bold + numbered + bold) == checks * 3
assert not would_checks(bold, legacy=True)
assert would_checks(numbered, legacy=True) == checks
assert not would_checks("  " + numbered, legacy=True)
assert would_checks(bold.replace("| query |", "| **query** |")) == checks
assert would_checks("\n".join(line.strip("|") for line in bold.splitlines())) == checks
assert not would_checks("See " + bold)
assert not would_checks(bold.replace("Would check.", "Would check later."))
assert not would_checks("~~~md\n" + bold + "~~~\n")
assert not would_checks("**Would check.**\n## Other\n" + notes.partition("\n")[2])
assert would_checks(bold + "\n**Other.** More notes.\n" + notes.partition("\n")[2]) == checks
for indent in ("", " ", "  ", "   "):
    for boundary in ("## Other", "**Other**: details", "**Example.** Use `a | b` for the following."):
        assert would_checks(indent + bold + "\n" + indent + boundary + "\n" + notes.partition("\n")[2]) == checks
    assert would_checks(indent + numbered + "\n" + indent + "## Other\n" + notes.partition("\n")[2]) == checks
bare = "\n".join(line.strip("|") for line in bold.splitlines())
assert would_checks(bare.replace(" query |", " **query** |").replace(" Kind |", " **Kind** |")) == checks
for bad in (bold.replace("Purpose", "Other"), bold.replace("count errors |", "|"),
            bold.replace("|---|---|---|---|", "|---|---|---|")):
    try:
        would_checks(bad)
    except ValueError:
        pass
    else:
        raise AssertionError("malformed bold Would check table was skipped")
assert would_checks(notes.replace("count errors |", "count errors")) == checks
assert would_checks("\n".join(line.strip("|") for line in notes.splitlines())) == checks
assert checks == (Check("query", "logs", "count(x) | sort", "count errors"),
                  Check("code read", "repo", "src/a.py", "find retries"))
empty = "## Evidence catalog\n"
partial = empty + """### E-101 — query count(x) | sort to count errors
- Source: logs · Checked at: yesterday
- Method: export
- Result: count errors
"""
exact = empty + """### E-201 — logs
- **Source:** `logs`
- Method: query
- Purpose: count errors

```text
count(x) | sort
```

### E-202 — retries
- Source: repo
- Method: code read of `src/a.py`
- Purpose: find retries
"""
table = """| E | Source | Method | Purpose |
|---|---|---|---|
| E-501 | repo | code read of src/a.py | find retries |
"""
unknown = "comparability unknown"
for kind in ("observability", "sre"):
    def compare(one, three):
        docs = dict(scan=one, gap=three) if kind == "observability" else dict(sre_inventory=one, sre_gap=three)
        return compare_checks(kind, checks, catalogs(kind, **docs))

    assert compare(empty, empty) == ("new", "new")
    assert compare(partial, empty) == (unknown, "new")
    assert compare(partial, exact) == ("not new", "not new")
    assert compare(table, empty) == ("new", "not new")
    assert compare(empty, table) == ("new", "not new")
    assert compare(partial.replace("export", "query over 1/2 of requests"), empty) == (unknown, "new")
    for method in ("code read in `src/a.py`", "code read of `src/a.py`.", "code read of src/a.py."):
        assert compare(table.replace("code read of src/a.py", method), empty) == ("new", "not new")
    for bad_id in ("E001", "E-abc", "E 001", "E_001", "E–001", "broken"):
        assert compare(partial.replace("E-101", bad_id), empty) == (unknown, unknown)
    metrics = "| ID | Number | Value | n | Method | Window | Source |\n|---|---|---|---|---|---|---|"
    for broken in (None, "", "not a catalog", table.replace("| repo |", "|"), metrics,
                   table.replace("E-501", "broken"), empty + table.replace("E-501", "broken").replace("| E |", "| ID |")):
        assert compare(exact, broken) == (unknown, unknown)

    for operand in ("README.md", "`README.md`", "Dockerfile", "`Dockerfile`",
                    "src/hires/end.ts:88", "`src/hires/end.ts:88`",
                    "src/hires/unlock.ts:140", "`src/hires/unlock.ts:140`"):
        filename = operand.strip("`")
        root_file = table.replace("src/a.py", operand)
        docs = dict(scan=root_file, gap=empty) if kind == "observability" else dict(sre_inventory=root_file, sre_gap=empty)
        root_check = Check("code read", "repo", filename, "find retries")
        assert compare_checks(kind, [root_check], catalogs(kind, **docs)) == ("not new",)

assert catalogs("sre", sre_inventory=partial, sre_gap=empty)["sre"] == (Check(source="logs"),)
assert catalogs("sre", sre_inventory=empty, sre_gap=empty, scan=exact, gap=exact) == {"sre": ()}
example = Path("example/agent/stage-3-gap.md").read_text()
assert catalogs("observability", scan=empty, gap=example)["observability"] == (
    Check("query", "trace store, production"), Check(source="the monitoring tool's trace view, by the lead"))
print("D6 synthetic and Appendix A checks passed")
PY
