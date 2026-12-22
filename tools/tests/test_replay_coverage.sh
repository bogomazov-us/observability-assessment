#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
PYTHONPATH=tools python3 -B - <<'PY'
from dataclasses import replace

from replay_coverage import coverage
from replay_report import Frozen

verdicts = dict.fromkeys("abcdefghij", "confirmed")
verdicts.update(b="resolved", h="refuted", i="disputed", j="inconclusive")
eligibility = dict.fromkeys(verdicts, "eligible")
eligibility.update(e="uncertain", f="unavailable")
frozen = Frozen(eligibility, verdicts, frozenset("g"))

# Joint coverage and repeated links produce a single human answer per reference.
links = [("a", "p1"), ("a", "p2"), ("a", "p1"), ("b", "p2")]
answers = {fid: "equivalent" for fid, _ in links}
answers.update(c="partial", d="different", e="partial", f="equivalent",
               g="equivalent", h="different", i="different", j="different")
result = coverage(frozen, {"one": answers, "two": {}, "three": {"a": "partial",
                   "b": None, "c": "not_reviewed", "e": "equivalent"}})
one = result["runs"]["one"]
assert one["eligible"] == dict(total=4, equivalent=2, partial=1, detected=3,
                               different=1, not_reviewed=0)
assert one["controls"] == dict(total=1, equivalent=0, partial=1, detected=1,
                               different=0, not_reviewed=0)
assert one["agreement"] == .5 and one["detection"] == .75
assert result["runs"]["two"]["controls"]["not_reviewed"] == 1
assert result["runs"]["two"]["eligible"]["not_reviewed"] == 4
assert result["runs"]["three"]["eligible"]["different"] == 0
assert result["runs"]["three"]["eligible"]["not_reviewed"] == 3
assert result["incomplete_runs"] == ["three", "two"]
assert result["agreement"] == dict(median=0, range=(0, .5))
assert result["detection"] == dict(median=.25, range=(0, .75))
even = coverage(frozen, {"one": answers, "two": dict.fromkeys("abcd", "equivalent")})
assert even["agreement"]["median"] == .75 and even["detection"]["median"] == .875

empty = coverage(replace(frozen, supplied=frozenset("abcdg")), {"one": answers})
assert empty["runs"]["one"]["controls"]["total"] == 1
for key in ("agreement", "detection"):
    assert empty["runs"]["one"][key] is None
    assert empty[key] == coverage(frozen, {})[key] == dict(median=None, range=None)

for meta, bad in [(frozen, {"unknown": None}), (frozen, {"a": "matched"}),
                  (frozen, {"a": ""}), (replace(frozen, verdicts={}), {}),
                  (replace(frozen, eligibility=dict(eligibility, a="typo")), {}),
                  (replace(frozen, verdicts=dict(verdicts, b="typo")), {}),
                  (replace(frozen, context=frozenset("a")), {})]:
    try:
        coverage(meta, {"run": bad})
    except ValueError:
        continue
    raise AssertionError("invalid input accepted")
PY
