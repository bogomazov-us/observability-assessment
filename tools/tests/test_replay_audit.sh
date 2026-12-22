#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
PYTHONPATH=tools python3 -B - <<'PY'
import re
from copy import deepcopy
from replay_audit import audit, blind_ids, selection


def rejects(fn, *args, **kwargs):
    try:
        fn(*args, **kwargs)
    except ValueError:
        return
    raise AssertionError("invalid audit input accepted")


aliases = blind_ids(8)
assert len(set(aliases)) == 8 and all(re.fullmatch("[0-9a-f]{32}", x) for x in aliases)
rejects(blind_ids, {"previous": "partial", "key": "hidden"})
rejects(blind_ids, True)
ids = list("abcdefgh")
policy = dict(seed="locked", per_stratum=1)
base = dict(decision="partial", novelty=None, peers=["F-001", "F-002"],
            rationale="Missing alarm test", uncertain=False)
a = {k: deepcopy(base) for k in ids}
a["d"].update(decision="supported", novelty="duplicate")
b = deepcopy(a)
b["a"].update(decision="equivalent")
b["c"]["peers"] = []
b["d"]["novelty"] = "overlap"
for k in "ef":
    b[k]["uncertain"] = True
for k in "gh":
    b[k]["peers"].reverse()
    b[k]["rationale"] = "Delivery untested"

s = selection(ids, ["b"], a, b, **policy)
assert s == selection(reversed(ids), ["b"], b, a, **policy)
assert s["disagreements"] == ["a", "c", "d"] and s["controls"] == ["b"]
assert s["population"] == 8 and len(s["required"]) == 6
for name, group in (("confident", "gh"), ("uncertain", "ef")):
    row = s["strata"][name]
    assert row["population"] == 2 and len(row["selected"]) == 1 and row["selected"][0] in group
answers = {k: deepcopy(a[k]) for k in s["required"]}
answers["a"].update(decision="different", rationale="Different risk")
args = dict(task_ids=ids, controls=["b"], a=a, b=b, resolutions=answers,
            signed_off=True, minutes=None, budget_minutes=120, **policy)
r = audit(**args)
assert r["within_budget"] is None and r["reviewed_share"] == .75
assert r["records"]["a"] == dict(a=a["a"], b=b["a"], resolution=answers["a"], source="inspected")
assert r["decisions"]["a"]["decision"] == "different"
for k in set(ids) - set(answers):
    assert r["records"][k]["source"] == "accepted_consensus"
    assert r["decisions"][k]["uncertain"] == (k in "ef")
assert audit(**dict(args, minutes=120))["within_budget"] is False
assert audit(**dict(args, minutes=119.5, resolutions=a))["reviewed_share"] == 1
assert audit(**dict(args, minutes=119.5))["within_budget"] is True
assert audit([], [], {}, {}, {}, signed_off=True, minutes=None,
             budget_minutes=120, **policy)["reviewed_share"] is None
all_controls = selection(ids, ids, a, b, **policy)
assert all_controls["required"] == ids
assert not any(x["population"] for x in all_controls["strata"].values())
for k in s["required"]:
    rejects(audit, **dict(args, resolutions={i:v for i,v in answers.items() if i != k}))
for change in (dict(a={}), dict(b={}), dict(controls=["x"]), dict(task_ids=ids+ids),
               dict(task_ids=["candidate-1"]), dict(task_ids=["v1.2.3"]),
               dict(signed_off=1), dict(per_stratum=0), dict(seed=" "),
               dict(minutes=float("nan")), dict(minutes=-1), dict(minutes=True),
               dict(budget_minutes=0), dict(budget_minutes=float("inf")),
               dict(resolutions=dict(answers, x=base)),
               dict(resolutions=dict(answers, a=None)),
               dict(a=dict(a, a=dict(base, previous="partial"))),
               dict(b=dict(b, a=dict(base, rationale=" ")))):
    rejects(audit, **dict(args, **change))
answers["a"]["peers"].clear()
a["a"]["peers"].clear()
assert len(r["records"]["a"]["a"]["peers"]) == len(r["decisions"]["a"]["peers"]) == 2
PY
