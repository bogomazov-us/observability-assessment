#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
PYTHONPATH=tools python3 - <<'PY'
from dataclasses import replace
from pathlib import Path

import yaml

from replay_adjudication import Decision, Key, adjudicate
from replay_grouping import Group


def rejects(*args, **kwargs):
    try:
        adjudicate(*args, **kwargs)
    except ValueError:
        return
    raise AssertionError(f"unexpectedly accepted {kwargs}")


root = Path("tools/tests/fixtures/replay")
shapes = set()
for assessment, folder in (("observability", root), ("sre", root / "sre")):
    metadata = yaml.safe_load((folder / "reference.yml").read_text())["findings"]
    verdicts = {k: v["verdict"] for k, v in metadata.items()}
    supplied = {k for k, v in metadata.items() if v["supplied"]}
    for run in yaml.safe_load((folder / "stub/runs.yml").read_text())["runs"]:
        if run["outcome"] != "completed":
            continue
        groups = [Group(g["shape"], tuple(g["reference"]), tuple(g["replay"]), tuple(g["flags"]), ())
                  for g in run["groups"]]
        shapes.update(g.shape for g in groups)
        args = assessment, run["run"], groups, verdicts, supplied
        blank = adjudicate(*args)
        assert all(c.value is None for c in blank.cells)
        assert blank.sample_count == len(blank.cells)
        assert blank == adjudicate(assessment, run["run"], reversed(groups), verdicts, supplied)
        assert {c.key.finding for c in blank.cells if c.supplied} == supplied
        assert {c.key.finding for c in blank.cells if c.key.side == "reference"} == set(verdicts)
        assert {c.key.finding for c in blank.cells if c.kind == "new"} == {
            fid for g in groups if g.shape == "new" for fid in g.replay if fid not in supplied}
        claims = [Decision(c.key, run["adjudication"][c.key.finding]) for c in blank.cells if c.kind == "refuted"]
        filled = adjudicate(*args, decisions=claims)
        assert {c.key.finding: c.value for c in filled.cells if c.value} == run["adjudication"]
        if assessment == "observability" and run["run"] == "candidate-1":
            merge = [c for c in blank.cells if c.group.shape == "merge"]
            assert [(c.key.finding, c.kind) for c in merge] == [
                ("F-003", "reference"), ("F-004", "reference"), ("F-005", "refuted")]
            answers = [Decision(merge[0].key, "equivalent"), Decision(merge[1].key, "partial"), *claims]
            result = adjudicate(*args, decisions=answers)
            assert [c.value for c in result.cells if c.group.shape == "merge"] == [
                "equivalent", "partial", "claim_repeated"]
assert shapes == {"one_to_one", "split", "merge", "ambiguous", "missing", "new", "malformed"}

# Combined engagement with colliding original IDs across sides, types and runs.
groups = [
    Group("missing", ("A",), (), (), ()),
    Group("missing", ("B",), (), (), ()),
    Group("malformed", ("C",), (), (), ()),
    Group("new", (), ("A",), (), ()),
    Group("new", (), ("B",), (), ()),  # supplied, isolated after a change
    Group("malformed", (), ("D",), (), ()),
]
args = "observability", "baseline-1", groups, {"A": "resolved", "B": "refuted", "C": "disputed"}, {"B"}
blank = adjudicate(*args)
a, b, c, new = blank.sample
assert a == Key(*args[:2], "reference", "A") and new == replace(a, side="replay")
assert [x.supplied for x in blank.cells] == [False, True, False, False]
assert [x.kind for x in blank.cells] == ["reference", "refuted", "reference", "new"]
answers = [Decision(a, "not_reviewed"), Decision(new, "unsupported")]
review = adjudicate(*args, sample=[new, b, a], decisions=answers)
assert review.sample == (a, b, new) and review.sample_count == 3
assert [(x.selected, x.value) for x in review.cells] == [
    (True, "not_reviewed"), (True, None), (False, None), (True, "unsupported")]
assert review == adjudicate(*args, sample=review.sample, decisions=reversed(answers))
assert adjudicate(*args, sample=[]).sample_count == 0
assert adjudicate("sre", "baseline-1", *args[2:]).cells[0].value is None
assert adjudicate("sre", "baseline-1", [], {}, set()).cells == ()
for key, values in [(a, ("different", "partial", "equivalent", "not_reviewed")),
                    (b, ("claim_repeated", "claim_not_repeated")),
                    (new, ("supported", "unsupported", "not_reviewed"))]:
    for value in values:
        assert any(x.key == key and x.value == value for x in
                   adjudicate(*args, decisions=[Decision(key, value)]).cells)
for key in (replace(a, run="candidate-1"), replace(a, assessment="sre"), replace(a, finding="X"),
            replace(new, finding="B"), replace(new, finding="D")):
    rejects(*args, sample=[key])
    rejects(*args, decisions=[Decision(key, "not_reviewed")])
for bad in (None, {}, Decision(None, "partial"), Decision(a, []), Decision(a, ""), Decision(a, None),
            Decision(a, "supported"), Decision(b, "different"), Decision(b, "not_reviewed"),
            Decision(new, "equivalent")):
    rejects(*args, decisions=[bad])
rejects(*args, decisions=answers * 2)
rejects(*args, decisions=[answers[0], Decision(a, "different")])
rejects(*args, sample=[a, a])
rejects(*args, sample=[a], decisions=answers)
rejects(*args[:2], groups * 2, *args[3:])
rejects(*args[:3], {}, args[4])
rejects(*args[:3], dict(args[3], X="confirmed"), args[4])
rejects("combined", *args[1:])
rejects(args[0], "", *args[2:])
print("Replay adjudication passed")
PY
