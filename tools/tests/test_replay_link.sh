#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
PYTHONPATH=tools python3 - <<'PY'
import json
from replay_findings import parse_finding
from replay_gap_hints import sre_gap_hints
from replay_grouping import explain_link, group_findings

catalogues = dict(input_ids={"E-01", "E-02", "E-03"}, reference_ids={"E-04", "E-03"},
                  run_ids={"E-04"}, gap_ids={"G-01", "G-02"})


def check(assessment, left, right, accepted):
    services = {"S-01", "S-02"} if assessment == "sre" else None
    reference, replay = [parse_finding("**What we see.** " + text, services)
                         for text in (left, right)]
    trace = explain_link(assessment, reference, replay, **catalogues)
    groups = group_findings(assessment, {"F-01": reference}, {"F-01": replay}, **catalogues)
    assert trace["accepted"] == accepted == (groups[0].shape == "one_to_one"), trace
    assert bool(trace["reasons"]) != accepted
    assert json.loads(json.dumps(trace)) == trace
    return trace


for kind, unit, other in (("sre", "S-01", "S-02"), ("observability", "J1.1", "J1.2")):
    tie = check(kind, "E-01 E-02", "E-01", True)
    assert tie["threshold_met"] and tie["shared_evidence"] == ["input:E-01"]
    assert tie["union_evidence"] == ["input:E-01", "input:E-02"]

    weak = check(kind, f"E-01 E-02 {unit}", f"E-01 E-99 {other}", False)
    assert not weak["threshold_met"] and "insufficient_overlap" in weak["reasons"]
    assert "no_shared_unit" in weak["reasons"]
    assert weak["replay"]["undefined_evidence"] == ["E-99"]
    same = check(kind, f"E-01 E-02 {unit}", f"E-01 E-99 {unit}", True)
    assert same["shared_units"] == [unit] and not same["threshold_met"]

    collision = check(kind, f"E-03 E-04 E-99 {unit}", f"E-03 E-04 E-99 {unit}", False)
    assert collision["reference"]["ambiguous_evidence"] == ["E-03"]
    assert collision["reference"]["evidence"] == [
        "reference:E-04", "unresolved:reference:E-03", "unresolved:reference:E-99"]
    assert collision["replay"]["evidence"] == ["input:E-03", "run:E-04", "unresolved:run:E-99"]
    assert not collision["shared_evidence"] and "no_shared_input_evidence" in collision["reasons"]

    empty = check(kind, unit, unit, False)
    assert not empty["union_evidence"] and not empty["threshold_met"]
    assert empty["reference"]["malformed"] and empty["replay"]["malformed"]
    assert empty["reasons"][:2] == ["malformed_reference", "malformed_replay"]
    assert "malformed_replay" in check(kind, "E-01", unit, False)["reasons"]

left = "E-01 E-02 G-01 S-99"
right = "E-01 E-99 S-99 "
assert check("sre", left, right + "G-01", True)["same_gap"]
assert check("observability", left, right + "G-01", False)["gap_status"] == "not_applicable"
assert check("sre", "E-01 G-01", "E-02 G-01", False)["same_gap"]
assert check("sre", left, right + "G-02", False)["gap_status"] == "different"
assert check("sre", left, right + "G-01 G-02", False)["gap_status"] == "ambiguous"
unknown = check("sre", "E-01 E-02 G-99", right + "G-99", False)
assert unknown["reference"]["unknown_gaps"] == ["G-99"] and "gap_unknown" in unknown["reasons"]

outside = right + "\n\n**Links.** G-01"
hint, = sre_gap_hints("**What we see.** " + outside, catalogues["gap_ids"])
assert not hint.strict
missing = check("sre", left, outside, False)
assert missing["replay"]["unknown_services"] == ["S-99"] and not missing["shared_units"]
assert not missing["replay"]["gaps"] and "gap_missing" in missing["reasons"]
print("OK: strict link diagnostics")
PY
