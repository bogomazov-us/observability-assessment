#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
PYTHONPATH=tools python3 -B - <<'PY'
from replay_adjudication import Decision, Key, adjudicate
from replay_comparison import QuestionEvent
from replay_grouping import Group
from replay_report import Frozen, Run, report
from replay_report_markdown import render_report


text = 'Δ ```\r\n# Heading | <img> \u2028'
verdicts = dict.fromkeys("abefghijk", "confirmed")
verdicts.update(e="refuted", f="disputed")
eligibility = dict.fromkeys(verdicts, "eligible")
eligibility.update(g="uncertain", h="unavailable")
frozen = Frozen(eligibility, verdicts, frozenset("ijk"), frozenset("pq"),
                frozenset("q"), {"a": "X", "b": "X"})
groups = (Group("missing", tuple("abefghjk"), (), (), ()),
          Group("one_to_one", ("i",), ("i",), (), ()),
          Group("new", (), ("j",), (), ()), Group("new", (), ("z",), (), ()))


def completed(name, answers, sampled=False):
    decisions = [Decision(Key("observability", name, "replay" if fid == "z" else "reference", fid), value)
                 for fid, value in answers.items()]
    review = adjudicate("observability", name, groups, verdicts, frozen.supplied,
                        decisions=decisions, sample=[d.key for d in decisions] if sampled else None)
    return Run("completed", review, groups, frozenset("p"), {"j": text, "p": "Model"},
               {"z": text, "i": "X"}, (QuestionEvent("Q", "again", True),),
               ("new", "not new", "comparability unknown"))


candidate = {"s": completed("s", dict(a="equivalent", z="supported", e="claim_repeated"), True),
             "r": completed("r", dict(a="equivalent", b="equivalent")),
             "x": Run("blocked"), "y": Run("failed"), "w": Run("stopped")}
baseline = {text: completed(text, dict(a="partial", b="different"))}
md = render_report(report("observability", frozen, {"candidate": candidate, "baseline": baseline}))
reordered = {"baseline": baseline, "candidate": dict(reversed(candidate.items()))}
assert md == render_report(report("observability", frozen, reordered))
assert md.endswith("\n") and not md.endswith("\n\n")
assert "\n# Heading" not in md and "\r" not in md and "\u2028" not in md
assert "significan" not in md and "sre" not in md
for expected in (
    "Assessment type — observability", "threshold 0.5", "candidate minus baseline) — +75.00 percentage points",
    "blocked 1, completed 2, failed 1, stopped 1", "Median agreement 75.00%", "Agreement range 50.00% to 100.00%",
    "Agreement 0.00%", "different 1, equivalent 0, not reviewed 0, partial 1",
    '#### Supplied findings\n\n- Kept `"i"`\n- Dropped `"k"`\n- Changed `"j"`',
    r'````"Δ ```\r\n# Heading | <img> \u2028"````',
    '#### Context findings\n\n- Kept none\n- Dropped `"q"`\n- Changed `"p"` — `"Model"`',
    'provenance unresolved 1 — `"q"`', 'Model line counts (reference, descriptive only) — `"X"` 2',
    'Model line counts (replay, descriptive only) — `"X"` 1,',
):
    assert expected in md, expected
sample = md.split('### Run `"s"`')[1]
for expected in (
    "Reference (N_C) 9, replay (N_R) 3, groups (N_G) 4",
    "eligible 2, left out 1, refuted 1, supplied 3, unavailable 1, uncertain 1",
    "Agreement lower bound over all eligible 50.00%", "Sample share 100.00% among 1 eligible",
    'Sample size 3\n  - reference `"a"`\n  - reference `"e"`\n  - replay `"z"`',
    'New findings 1 — not reviewed 0, supported 1, unsupported 0\n  - `"z"` — supported',
    'Refuted claims repeated (person-checked) 1 — `"e"`', "Would ask 1, asked again 1",
    "Would check — comparability unknown 1, new 1, not new 1",
):
    assert expected in sample, expected

empty = Frozen({}, {}, frozenset())
run = Run("completed", adjudicate("sre", "r", (), {}, frozenset()))
arms = {"candidate": {"r": run}}
history = render_report(report("sre", empty, arms), threshold=0.7)
assert history.startswith("# historical agreement under restricted evidence\n")
assert "Assessment type — sre" in history and "observability" not in history
assert "threshold 0.7" in history and "No version effect" in history
assert "Difference of medians" not in history and "Agreement not measured" in history
arms["baseline"] = {"x": Run("failed")}
both = render_report(report("sre", empty, arms))
assert both.count("Median agreement not measured") == both.count("Agreement range not measured") == 2
assert "candidate minus baseline) — not measured" in both
sample = render_report(report("observability", frozen, {"candidate": {"t": completed("t", {}, True)}}))
assert "Sample share not measured" in sample and "lower bound over all eligible 0.00%" in sample
print("Replay report Markdown checks passed")
PY
