#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Pure grouping cases. test_replay_findings.sh also checks every completed
# stub run on the actual manifests against the fixture's expected groups.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 - <<'PY'
from dataclasses import replace
from pathlib import Path
import sys

import yaml

sys.path.insert(0, "tools")
from replay_findings import parse_finding
from replay_grouping import Group, check_accounting, group_findings, qualify

fixture = yaml.safe_load(Path("tools/tests/fixtures/replay/collision-run.yml").read_text())
assert fixture["reference_catalog"]["E-401"] == fixture["run_catalog"]["E-401"]
assert fixture["reference_catalog"]["E-402"] == fixture["run_catalog"]["E-403"]


from replay_comparison_inputs import sre_gap_ids

gaps = sre_gap_ids("""## Gap rows
| ID | Dimension |
|---|---|
| G-01 | availability |
### G-02 Recovery
See G-03
```
### G-04 Example
```
""")
assert gaps == {"G-01", "G-02"}
assert sre_gap_ids(r"""| ID | Dimension | Current |
|---|---|---|
| G-05 | recovery | east \| west |
| G-06 | recovery | east | west |
""") == {"G-05"}


def rejects(groups, left, right):
    try:
        check_accounting(groups, left, right)
    except ValueError:
        return
    raise AssertionError("accounting accepted a duplicate, missing or foreign finding")


def exercise(t):
    services = {"S-01", "S-02", "S-03"} if t == "sre" else None
    unit_flag = "unit_differs" if services else "function_differs"

    def parse(text):
        return parse_finding(text, services)

    def group(left, right, inputs=(), ref=(), run=()):
        return group_findings(t, left, right, input_ids=set(inputs), reference_ids=set(ref), run_ids=set(run))

    left = {k: parse(v) for k, v in fixture["reference"].items()}
    right = {k: parse(v) for k, v in fixture["replay"].items()}
    groups = group(left, right, fixture["input"], fixture["reference_catalog"], fixture["run_catalog"])
    assert groups == (
        Group("missing", ("F-001",), (), (), ()),
        Group("missing", ("F-002",), (), (), ()),
        Group("one_to_one", ("F-003",), ("F-003",), ("evidence_missing", "evidence_added"), ()),
        Group("new", (), ("F-001",), (), ()),
        Group("new", (), ("F-002",), (), ()),
    ), groups
    rejects(groups + groups[:1], left, right)
    rejects(groups[:-1], left, right)
    rejects((replace(groups[0], reference=("F-999",)),) + groups[1:], left, right)
    assert group({}, {}) == ()

    # Equal ids on the two sides are separate vertices. A finding without
    # evidence is malformed on either side, even if both have the same unit.
    bad = {"F-001": parse("**What we see.** J1.1 S-01 B-01")}
    assert [g.shape for g in group(bad, bad)] == ["malformed", "malformed"]
    for side in ("reference", "run"):
        assert qualify({"E-100", "E-101", "E-402", "E-999"}, {"E-100", "E-101"},
                       {"E-101", "E-402"}, side) == {
            "input:E-100", f"unresolved:{side}:E-101", f"{side}:E-402", f"unresolved:{side}:E-999"}
    # A weak service match must not hide a second candidate for the same frozen gap.
    source = {"F-001": parse("**What we see.** J1.1 S-01 G-01 E-101 E-102")}
    def anchored(body, extra=None):
        right = {"F-002": parse("**What we see.** " + body), **(extra or {})}
        return group_findings(t, source, right, input_ids={"E-101", "E-102"}, reference_ids=set(),
                              run_ids={"E-401"}, gap_ids=gaps)
    claim = "G-01 E-101 E-401"
    assert anchored(claim)[0].shape == ("one_to_one" if services else "missing")
    rival = {"F-003": parse("**What we see.** J1.1 S-01 E-102 E-401")}
    assert anchored(claim, rival)[0].shape == ("split" if services else "one_to_one")
    for other in ("G-01 E-401", "G-02 E-101 E-401", "G-01 G-02 E-101 E-401",
                  "E-101 E-401\n\n**Links.** G-01"):
        assert anchored(other)[0].shape == "missing"
    # Redefining an input in the run catalogue makes it unresolved even for an exact gap.
    collision = group_findings(t, source, {"F-002": parse("**What we see.** G-01 E-101")},
                               input_ids={"E-101", "E-102"}, reference_ids=set(), run_ids={"E-101"},
                               gap_ids=gaps)
    assert [g.shape for g in collision] == ["missing", "new"]
    assert collision[1].flags == ("unresolved_evidence",)
    assert group(source, {"F-002": parse("**What we see.** " + claim)}, ["E-101", "E-102"],
                 run=["E-401"])[0].shape == "missing"

    own = {"F-001": parse("**What we see.** J1.1 S-01 E-101")}
    collision = group(own, own, ["E-101"], run=["E-101"])
    assert [(g.shape, g.flags) for g in collision] == [("missing", ()), ("new", ("unresolved_evidence",))]
    foreign = group(own, own)
    assert [g.shape for g in foreign] == ["missing", "new"]
    assert all(g.flags == ("unresolved_evidence",) for g in foreign)

    # Rule 2 at precisely 1/2, then at 1/3 with an unresolved citation.
    other = {"F-002": parse("**What we see.** J1.2 S-02 S-99 E-101 E-102")}
    exact = group(own, other, ["E-101", "E-102"])
    assert len(exact) == 1 and exact[0].flags == (unit_flag, "evidence_added")
    assert exact[0].unknown_services == (("S-99",) if services else ())
    other["F-002"] = parse("**What we see.** J1.2 S-02 E-101 E-102 E-999")
    below = group(own, other, ["E-101", "E-102"])
    assert [g.shape for g in below] == ["missing", "new"]
    assert below[1].flags == ("unresolved_evidence",)

    # Two independent matches connected by a bridge form one ambiguous group.
    a = parse("**What we see.** E-101")
    b = parse("**What we see.** E-102")
    bridge = parse("**What we see.** E-101 E-102")
    pair = {"F-001": a, "F-002": b}
    single = {"F-003": bridge}
    inputs = ["E-101", "E-102"]
    assert [g.shape for g in group(pair, single, inputs)] == ["merge"]
    assert [g.shape for g in group(single, pair, inputs)] == ["split"]
    joined = group(pair, {**pair, **single}, inputs)
    assert len(joined) == 1 and joined[0].shape == "ambiguous" and not joined[0].flags
    changed = replace(a, model="sre", severity="P1", dimension="dimension 6")
    assert group({"F-001": a}, {"F-001": changed}, inputs)[0].flags == (
        "severity_differs", "dimension_differs", "model_differs")
    print("✓", t, "collision run, grouping rules, shapes, flags and accounting")


for assessment in ("observability", "sre"):
    exercise(assessment)
PY
