#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 - <<'PY'
import json
import sys

sys.path.insert(0, "tools")
from replay_adjudication import adjudicate
from replay_findings import parse_finding
from replay_grouping import group_findings
from replay_lifecycle import LifecycleError
from replay_queue import _case, _packet, _mask

assert _mask("_baseline-1_ **candidate-2** _v0.24.3_") == "_[arm]_ **[arm]** _[version]_"
assert _mask("Model version 6, KIT version 1.4") == "Model version [version], KIT version [version]"
assert _mask("S-01 G-002 E-120") == "S-01 G-002 E-120"

ref = {"F-001": "**What we see.** E-001 archive recovery\n**Links.** G-01"}
run = {"F-001": "**What we see.** E-002 archive recovery\n**Links.** G-01",
       "F-002": "**What we see.** archive recovery baseline-1 v1.2.3",
       "F-003": "**What we see.** E-003 latency threshold"}
catalogues = dict(input_ids={"E-001", "E-002", "E-003"}, reference_ids=set(),
                  run_ids=set(), gap_ids={"G-01"})
left = {i: parse_finding(text, set()) for i, text in ref.items()}
right = {i: parse_finding(text, set()) for i, text in run.items()}
groups = group_findings("sre", left, right, **catalogues)
item = dict(reference=ref, replay=run, assessment="sre", groups=groups)
review = adjudicate("sre", "baseline-1", groups, {"F-001": "confirmed"}, set())
case = _case(item, review, left, right, catalogues)
assert [(t["side"], t["finding"]) for t in case["tasks"] if t["check_novelty"]] == [("replay", "F-001")]
assert all(t["decision"] is None for t in case["tasks"])
assert len(case["links"]) == 2
assert [x["review_first"] for x in case["links"]] == [True, False]
assert not any(x["strict_link"]["accepted"] for x in case["links"])
assert case["links"][0]["reference_gaps"][0]["section"] == "Links"
assert "malformed_replay" in case["links"][1]["strict_link"]["reasons"]
assert case["composites"][0]["shape"] == "split"
cases = {"baseline-1": case, "candidate-1": case}
key, packet = _packet(cases, "sre", "current", None)
assert all(label not in packet for label in ("baseline", "candidate", "1.2.3"))
assert len(json.loads(packet)["cases"]) == 2
assert _packet(dict(reversed(list(cases.items()))), "sre", "current", key.encode()) == (key, packet)
for bad in (b'{}', b'{"seed":0}', key.replace("baseline", "renamed").encode()):
    try:
        _packet(cases, "sre", "current", bad)
    except LifecycleError:
        continue
    raise AssertionError("changed mapping accepted")
PY
