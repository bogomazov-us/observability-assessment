# SPDX-License-Identifier: Apache-2.0
"""Reference-side second review. See planning/replay/coverage.md for the rubric."""
from collections import Counter
from collections.abc import Mapping
from statistics import median

from replay_report import Frozen


def _counts(ids, answers):
    counts = Counter(answers.get(fid) for fid in ids)
    return {
        "total": len(ids),
        "equivalent": counts["equivalent"],
        "partial": counts["partial"],
        "different": counts["different"],
        "not_reviewed": counts[None] + counts["not_reviewed"],
        "detected": counts["equivalent"] + counts["partial"],
    }


def _summary(values):
    if not values:
        return {"median": None, "range": None}
    return {"median": median(values), "range": (min(values), max(values))}


def coverage(frozen: Frozen, runs: Mapping[str, Mapping[str, str | None]]) -> dict:
    """Score one arm of completed runs, keyed by run and then original reference ID.

    Each value is one adjudication across all matching peers. A missing value
    means unreviewed. Rates on incomplete reviews are all-eligible lower bounds.
    """
    eligibility = frozen.eligibility
    verdicts = frozen.verdicts
    if (eligibility.keys() != verdicts.keys()
            or set(eligibility.values()) - {"eligible", "uncertain", "unavailable"}
            or set(verdicts.values()) - {"confirmed", "resolved", "refuted", "disputed", "inconclusive"}
            or (frozen.context | frozen.unresolved) & (verdicts.keys() | frozen.supplied)):
        raise ValueError("inconsistent frozen reference metadata")

    references = {fid for fid in verdicts.keys() - frozen.supplied
                  if verdicts[fid] in ("confirmed", "resolved")}
    eligible = {fid for fid in references if eligibility[fid] == "eligible"}
    controls = {fid for fid in references if eligibility[fid] == "uncertain"}

    scores = {}
    for name, answers in runs.items():
        if (answers.keys() - verdicts.keys()
                or set(answers.values()) - {None, "equivalent", "partial", "different", "not_reviewed"}):
            raise ValueError("unknown reference or coverage decision")
        counts = _counts(eligible, answers)
        scores[name] = {
            "eligible": counts,
            "controls": _counts(controls, answers),
            "agreement": counts["equivalent"] / len(eligible) if eligible else None,
            "detection": counts["detected"] / len(eligible) if eligible else None,
        }

    return {
        "runs": scores,
        "incomplete_runs": sorted(name for name, score in scores.items()
                                  if score["eligible"]["not_reviewed"]),
        "agreement": _summary([s["agreement"] for s in scores.values()] if eligible else []),
        "detection": _summary([s["detection"] for s in scores.values()] if eligible else []),
    }
