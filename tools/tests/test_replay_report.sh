#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
PYTHONPATH=tools python3 -B - <<'PY'
from dataclasses import replace

from replay_adjudication import Decision, Key, adjudicate
from replay_comparison import QuestionEvent
from replay_grouping import Group
from replay_report import Frozen, Run, report


def group(shape, left="", right=""):
    return Group(shape, tuple(left.split()), tuple(right.split()), (), ())


def completed(name, frozen, groups, answers, sample=None, assessment="observability"):
    def key(fid):
        return Key(assessment, name, "reference" if fid in frozen.verdicts else "replay", fid)
    review = adjudicate(assessment, name, groups, frozen.verdicts, frozen.supplied,
                        decisions=[Decision(key(fid), value) for fid, value in answers.items()],
                        sample=None if sample is None else map(key, sample))
    return Run("completed", review, groups)


def single(frozen, run, assessment="observability"):
    return report(assessment, frozen, {"candidate": {"r": run}})["arms"]["candidate"]["runs"]["r"]


verdicts = dict.fromkeys("abcdefghijklm", "confirmed")
verdicts.update(b="resolved", e="refuted", f="refuted", g="disputed", h="inconclusive")
eligibility = dict.fromkeys(verdicts, "eligible")
eligibility.update(i="uncertain", j="unavailable")
frozen = Frozen(eligibility, verdicts, frozenset("klm"), frozenset("pqu"), frozenset("uv"),
                {"a": "X", "k": "X", "l": "Y"})
groups = (group("merge", "a b e", "x"), group("missing", "c d f g h i j l m"),
          group("one_to_one", "k", "k"), group("new", "", "l"),
          group("new", "", "y"), group("new", "", "z"), group("new", "", "w"))
answers = dict.fromkeys("a b g h i j k l m".split(), "equivalent")
answers.update(c="partial", d="not_reviewed", e="claim_repeated", f="claim_not_repeated",
               y="supported", z="unsupported")
run = replace(completed("r", frozen, groups, answers), context_present=frozenset("pu"),
              changes={"l": "severity", "p": "Model"}, models={"l": "X", "x": "Y", "y": "Y"},
              asks=(QuestionEvent("Q-01", "again", True), QuestionEvent("Q-02", "why", False)),
              checks=("new", "not new", "comparability unknown", "new"))
score = single(frozen, run)
assert (score["N_C"], score["N_R"], score["N_G"]) == (13, 6, 7)
assert score["reference"] == dict(eligible=4, uncertain=1, unavailable=1, refuted=2, left_out=2, supplied=3)
assert score["agreement"] == .5 and score["sample"] is None
assert score["decisions"] == dict(equivalent=2, partial=1, different=0, not_reviewed=1)
assert score["supplied"] == dict(kept=["k"], changed={"l": "severity"}, dropped=["m"])
assert score["context"] == dict(kept=["u"], changed={"p": "Model"}, dropped=["q"])
assert score["provenance_unresolved"] == ["u", "v"]
assert score["provenance_unresolved_count"] == 2
assert score["models"] == {"reference": {"X": 2, "Y": 1}, "replay": {"X": 1, "Y": 2}}
assert score["new"] == dict(y="supported", z="unsupported", w="not_reviewed")
assert score["new_count"] == 3 and score["new_decisions"] == dict(supported=1, unsupported=1, not_reviewed=1)
assert score["refuted_repeated"] == ["e"] and score["refuted_repeated_count"] == 1
for status in ("uncertain", "unavailable"):
    excluded = single(replace(frozen, eligibility=dict(eligibility, e=status)), run)
    assert excluded["reference"]["refuted"] == 2
    assert excluded["refuted_repeated"] == [] and excluded["refuted_repeated_count"] == 0
    assert excluded["agreement"] == score["agreement"]
assert score["would_ask"] == 2 and score["asked_again"] == 1
assert score["would_check"] == {"new": 2, "not new": 1, "comparability unknown": 1}

sampled = completed("r", frozen, groups, {"a": "equivalent", "y": "supported"}, "abky")
s = single(frozen, sampled)
assert s["sample"] == dict(keys=sampled.review.sample, count=4, eligible=2, share=.5, lower_bound=.25)
assert s["decisions"]["not_reviewed"] == 3
assert single(frozen, completed("r", frozen, groups, {}, ()))["sample"]["share"] is None


def measured(name, count):
    return completed(name, frozen, groups, dict.fromkeys("abcd"[:count], "equivalent"))


arms = {"candidate": {"r": sampled, "s": measured("s", 4), "t": measured("t", 3),
                      "b": Run("blocked"), "f": Run("failed"), "x": Run("stopped")},
        "baseline": {"j": measured("j", 0), "k": measured("k", 2)}}
result = report("observability", frozen, arms)
candidate = result["arms"]["candidate"]
assert candidate["outcomes"] == dict(completed=3, blocked=1, failed=1, stopped=1)
assert [r["agreement"] for r in candidate["runs"].values()] == [.25, 1, .75]
assert candidate["median"] == .75 and candidate["range"] == (.25, 1)
assert result["arms"]["baseline"]["median"] == .25 and result["difference_of_medians"] == .5

empty = Frozen({"a": "eligible"}, {"a": "disputed"}, frozenset())
sre = completed("r", empty, (group("missing", "a"),), {}, assessment="sre")
historical = report("sre", empty, {"candidate": {"r": sre}})
assert historical["assessment"] == "sre" and result["assessment"] == "observability"
assert historical["title"] == "historical agreement under restricted evidence"
assert historical["difference_of_medians"] is None
arm = historical["arms"]["candidate"]
assert arm["runs"]["r"]["agreement"] is arm["median"] is arm["range"] is None

# A reference-only unresolved ID was free when the run started.
collision = Frozen({}, {}, frozenset(), unresolved=frozenset({"F-01"}))
discovery = completed("r", collision, (group("new", "", "F-01"),), {"F-01": "supported"})
both = single(collision, discovery)
assert both["new"] == {"F-01": "supported"} and both["new_count"] == 1
assert both["provenance_unresolved"] == ["F-01"] and both["provenance_unresolved_count"] == 1
assert both["agreement"] is None

# An unresolved ID already present at input remains context.
for invalid, data in [(replace(collision, context=collision.unresolved), discovery),
                      (empty, sre), (replace(frozen, context=frozenset("xpqu")), run),
                      (replace(frozen, unresolved=frozenset("e")), run),
                      (replace(frozen, supplied=frozenset("km")), run)]:
    try:
        single(invalid, data)
    except ValueError:
        continue
    raise AssertionError("accepted mismatched review or excluded discovery")
print("Replay report checks passed")
PY
