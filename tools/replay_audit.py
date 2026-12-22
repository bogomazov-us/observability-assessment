# SPDX-License-Identifier: Apache-2.0
"""Private, in-memory review audit. See planning/replay/audit.md before use."""
import hashlib
import json
import math
import re
import secrets
from copy import deepcopy

_FIELDS = {"decision", "novelty", "peers", "rationale", "uncertain"}
_DECISIONS = ("equivalent", "partial", "different", "not_reviewed", "supported",
              "unsupported", "claim_repeated", "claim_not_repeated", "format")


def blind_ids(count):
    """Independent random aliases only. This boundary takes no task metadata."""
    if type(count) is not int or count < 0:
        raise ValueError("expected a nonnegative task count")
    ids = [secrets.token_hex(16) for _ in range(count)]
    if len(set(ids)) != count:
        raise ValueError("retry alias generation")
    return ids


def _ids(values):
    if isinstance(values, (str, bytes)):
        raise ValueError("expected task IDs")
    items = list(values)
    if any(not isinstance(v, str) or not re.fullmatch(r"[a-zA-Z0-9_-]{1,128}", v)
           or re.search("baseline|candidate", v, re.I) for v in items):
        raise ValueError("expected opaque task IDs")
    if len(set(items)) != len(items):
        raise ValueError("duplicate task ID")
    return set(items)


def _text(value):
    return isinstance(value, str) and value.strip()


def _comparison(answer):
    if (not isinstance(answer, dict) or answer.keys() != _FIELDS
            or answer["decision"] not in _DECISIONS
            or answer["novelty"] not in (None, "duplicate", "overlap", "new", "unclear")
            or not isinstance(answer["peers"], (list, tuple))
            or not all(_text(v) for v in answer["peers"])
            or type(answer["uncertain"]) is not bool or not _text(answer["rationale"])):
        raise ValueError("invalid review answer")
    return answer["decision"], answer["novelty"], frozenset(answer["peers"])


def selection(task_ids, controls, a, b, *, seed, per_stratum):
    """Derive the mandatory inspection set from the two independent answers."""
    ids, control = _ids(task_ids), _ids(controls)
    if not control <= ids or not isinstance(a, dict) or not isinstance(b, dict) or (
            a.keys() != ids or b.keys() != ids):
        raise ValueError("expected two complete reviews of the same tasks")
    if not _text(seed) or type(per_stratum) is not int or per_stratum < 1:
        raise ValueError("expected a seed and positive sample size per stratum")

    def rank(task):
        payload = json.dumps([seed, task], separators=(",", ":")).encode()
        return hashlib.sha256(payload).digest(), task

    disagreements = []
    strata = {"uncertain": [], "confident": []}
    for task in sorted(ids):
        if _comparison(a[task]) != _comparison(b[task]):
            disagreements.append(task)
        elif task not in control:
            uncertain = a[task]["uncertain"] or b[task]["uncertain"]
            strata["uncertain" if uncertain else "confident"].append(task)

    required = control.union(disagreements)
    sample = {}
    for label, population in strata.items():
        chosen = sorted(population, key=rank)[:per_stratum]
        required.update(chosen)
        sample[label] = {"population": len(population), "selected": chosen}
    return {
        "rule": "sha256-v1", "seed": seed, "per_stratum": per_stratum,
        "population": len(ids), "controls": sorted(control),
        "disagreements": disagreements, "strata": sample, "required": sorted(required),
    }


def _duration(n):
    return type(n) is int and n >= 0 or type(n) is float and math.isfinite(n) and n >= 0


def audit(task_ids, controls, a, b, resolutions, *, seed, per_stratum,
          signed_off, minutes, budget_minutes):
    """Finalize only after required human inspection and explicit sign-off."""
    sample = selection(task_ids, controls, a, b, seed=seed, per_stratum=per_stratum)
    required = sample["required"]
    if signed_off is not True:
        raise ValueError("human sign-off required")
    if (not isinstance(resolutions, dict)
            or not set(required) <= resolutions.keys() <= a.keys()):
        raise ValueError("missing mandatory resolutions or unknown tasks")
    if (not _duration(budget_minutes) or budget_minutes == 0
            or (minutes is not None and not _duration(minutes))):
        raise ValueError("invalid review time or budget")

    records, decisions = {}, {}
    for task in sorted(a):
        inspected = task in resolutions
        if inspected:
            _comparison(resolutions[task])
        records[task] = {
            "a": deepcopy(a[task]), "b": deepcopy(b[task]),
            "resolution": deepcopy(resolutions.get(task)),
            "source": "inspected" if inspected else "accepted_consensus",
        }
        decisions[task] = deepcopy(resolutions[task] if inspected else a[task])
        if not inspected:
            decisions[task]["uncertain"] = a[task]["uncertain"] or b[task]["uncertain"]
    return {
        "decisions": decisions, "records": records, "sample": sample,
        "required": required.copy(), "signed_off": signed_off,
        "reviewed": len(resolutions), "reviewed_share": len(resolutions) / len(a) if a else None,
        "minutes": minutes, "budget_minutes": budget_minutes,
        "within_budget": None if minutes is None else minutes < budget_minutes,
    }
