#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -eu
cd "$(dirname "$0")/.."
python3 -B - <<'PY'
from copy import deepcopy
import json
from replay_novelty import targets, validate
from replay_queue import _packet

case = dict(findings={"reference": {"F-001": "", "F-002": ""}},
            groups=[{"shape": "malformed", "replay": ["F-005", "F-006"]}],
            tasks=[dict(side="replay", finding=f"F-{i:03}", supplied=False,
                        decision=None, check_novelty=False) for i in range(1, 5)],
            composites=[{"shape": "split", "pairs": [["F-001","F-001"],["F-001","F-002"]]}])
_, packet = _packet({"baseline-1": case, "candidate-1": case}, "sre", "current", None)
assert "baseline" not in packet and "candidate" not in packet
cases = json.loads(packet)["cases"]
code, other = cases
case = cases[code]
original = deepcopy(case)
supplied = {"F-006"}
assert len(targets(case, supplied)) == 5

def row(n, text, peers, decision="supported"):
    return dict(novelty=n, rationale=text, peers=[code+"/"+p for p in peers], decision=decision)

answers = {
    "F-001": row("duplicate", "Same risk with weaker remedy", ["F-001"]),
    "F-002": row("overlap", "Adds a delivery test", ["F-001","F-002"]),
    "F-003": row("new", "Distinct risk after checking all references", []),
    "F-004": row("unclear", "Missing source", [], "not_reviewed"),
    "F-005": row("duplicate", "Broken citation, same risk", ["F-001"], "format"),
}
score = validate(code, case, supplied, answers)
assert score["support"] == {"supported": 3, "unsupported": 0, "not_reviewed": 1}
assert set(score["novelty"].values()) == {1}
assert sum(score["format"].values()) == score["format"]["duplicate"] == 1
assert case == original
answers["F-001"]["decision"] = "unsupported"
assert validate(code, case, supplied, answers)["novelty"] == score["novelty"]
for patch in [dict(peers=[other+"/F-001"]), dict(peers=[]), dict(peers=[code+"/F-009"]),
              dict(peers=[code+"/F-001"]*2), dict(decision="format"), dict(novelty="new"),
              dict(rationale="  "), dict(novelty=None)]:
    try:
        validate(code, case, supplied, {**answers, "F-001": {**answers["F-001"], **patch}})
    except ValueError:
        continue
    raise AssertionError(patch)
PY
