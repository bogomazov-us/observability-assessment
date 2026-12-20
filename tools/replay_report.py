# SPDX-License-Identifier: Apache-2.0
"""Pure FR15 report for #156. Call report once per assessment type.

Pass one Frozen snapshot for both arms. Key all metadata by original ID.
eligibility and verdicts cover exactly the grouped reference. supplied and
context are manifest IDs, including drops. Include unresolved inputs in
context too. unresolved also lists unresolved reference IDs outside groups.
models maps grouped IDs to Model line names (omit missing lines).

Pass arms as {"candidate": {run_id: Run, ...}, "baseline": {...}}. Omit
baseline only for a historical comparison. For a completed run supply all
groups (even those without review cells), its adjudicate result, retained
context IDs and collect's change descriptions keyed by changed supplied
or context ID. Pass compare_questions and compare_checks results directly.
For other outcomes pass Run(outcome) alone. Caller verifies inputs and
handles files, rendering and publication.

Results use fractions in [0, 1], None for "not measured". Arm summaries
use equivalent / all eligible (a lower bound for samples), never extrapolate
a sample share. Unselected and blank eligible answers count as not reviewed.
Reference status counts describe independent dimensions and can overlap.
"""
from collections import Counter
from collections.abc import Mapping
from dataclasses import dataclass, field
from statistics import median

from replay_adjudication import Decision, Review, adjudicate
from replay_comparison import QuestionEvent
from replay_grouping import Group


@dataclass(frozen=True)
class Frozen:
    eligibility: Mapping[str, str]
    verdicts: Mapping[str, str]
    supplied: frozenset[str]
    context: frozenset[str] = frozenset()
    unresolved: frozenset[str] = frozenset()
    models: Mapping[str, str] = field(default_factory=dict)


@dataclass(frozen=True)
class Run:
    outcome: str
    review: Review | None = None
    groups: tuple[Group, ...] = ()
    context_present: frozenset[str] = frozenset()
    changes: Mapping[str, str] = field(default_factory=dict)
    models: Mapping[str, str] = field(default_factory=dict)
    asks: tuple[QuestionEvent, ...] = ()
    checks: tuple[str, ...] = ()


def _inputs(ids, present, changes):
    return {
        "kept": sorted((ids & present) - changes.keys()),
        "changed": {fid: changes[fid] for fid in sorted(ids & changes.keys())},
        "dropped": sorted(ids - present),
    }


def _counts(values, choices):
    counts = Counter(values)
    if counts.keys() - set(choices):
        raise ValueError("unknown report category")
    return {name: counts[name] for name in choices}


def _score(assessment, name, frozen, run):
    if run.review is None:
        raise ValueError("completed run requires review")
    reference = set(frozen.verdicts)
    replay = {fid for group in run.groups for fid in group.replay}
    supplied = frozen.supplied
    present = replay | run.context_present
    # Only input context reserves IDs. A reference-only unresolved ID can recur in a run.
    if (replay & frozen.context or not run.context_present <= frozen.context
            or not run.changes.keys() <= (supplied | frozen.context) & present
            or not run.models.keys() <= replay):
        raise ValueError("inconsistent run metadata")

    # Reconstruct expected cells even for a run with only supplied replay IDs.
    decisions = (Decision(c.key, c.value) for c in run.review.cells if c.value is not None)
    expected = adjudicate(assessment, name, run.groups, frozen.verdicts, supplied,
                          decisions=decisions, sample=run.review.sample)
    if expected != run.review:
        raise ValueError("review does not match frozen reference, groups or run")

    eligible = {fid for fid in reference - supplied
                if frozen.eligibility[fid] == "eligible"
                and frozen.verdicts[fid] in ("confirmed", "resolved")}
    answers = []
    selected = 0
    new = {}
    repeated = []
    for cell in run.review.cells:
        fid = cell.key.finding
        if cell.supplied:
            continue
        if cell.kind == "new":
            new[fid] = cell.value or "not_reviewed"
        elif cell.kind == "refuted":
            if frozen.eligibility[fid] == "eligible" and cell.value == "claim_repeated":
                repeated.append(fid)
        elif fid in eligible:
            selected += cell.selected
            answers.append(cell.value or "not_reviewed")

    decisions = _counts(answers, ("equivalent", "partial", "different", "not_reviewed"))
    agreement = decisions["equivalent"] / len(eligible) if eligible else None
    eligibility = Counter(frozen.eligibility.values())
    verdicts = Counter(frozen.verdicts.values())
    return {
        "N_C": len(reference), "N_R": len(replay), "N_G": len(run.groups),
        "reference": {
            "eligible": len(eligible), "unavailable": eligibility["unavailable"],
            "uncertain": eligibility["uncertain"], "refuted": verdicts["refuted"],
            "left_out": verdicts["disputed"] + verdicts["inconclusive"],
            "supplied": len(supplied),
        },
        "supplied": _inputs(supplied, replay, run.changes),
        "context": _inputs(frozen.context, run.context_present, run.changes),
        "provenance_unresolved": sorted(frozen.unresolved),
        "provenance_unresolved_count": len(frozen.unresolved),
        "models": {"reference": dict(Counter(frozen.models.values())),
                   "replay": dict(Counter(run.models.values()))},
        "decisions": decisions, "agreement": agreement,
        "sample": {
            "keys": run.review.sample, "count": run.review.sample_count,
            "eligible": selected,
            "share": decisions["equivalent"] / selected if selected else None,
            "lower_bound": agreement,
        } if run.review.sample_count < len(run.review.cells) else None,
        "new": new, "new_count": len(new),
        "new_decisions": _counts(new.values(), ("supported", "unsupported", "not_reviewed")),
        "refuted_repeated": repeated, "refuted_repeated_count": len(repeated),
        "would_ask": len(run.asks), "asked_again": sum(q.asked_again for q in run.asks),
        "would_check": _counts(run.checks, ("not new", "comparability unknown", "new")),
    }


def report(assessment: str, frozen: Frozen, arms: Mapping[str, Mapping[str, Run]]) -> dict:
    """Return completed run details by arm, outcome counts and descriptive summaries."""
    if assessment not in ("observability", "sre") or arms.keys() not in (
            {"candidate"}, {"candidate", "baseline"}):
        raise ValueError("expected one assessment and candidate with optional baseline")
    if (frozen.eligibility.keys() != frozen.verdicts.keys()
            or set(frozen.eligibility.values()) - {"eligible", "unavailable", "uncertain"}
            or not frozen.models.keys() <= frozen.verdicts.keys()
            or (frozen.context | frozen.unresolved) & (frozen.verdicts.keys() | frozen.supplied)):
        raise ValueError("inconsistent frozen metadata")

    summaries = {}
    for arm, runs in arms.items():
        counts = _counts((r.outcome for r in runs.values()), ("completed", "blocked", "failed", "stopped"))
        scores = {name: _score(assessment, name, frozen, run)
                  for name, run in runs.items() if run.outcome == "completed"}
        values = [s["agreement"] for s in scores.values() if s["agreement"] is not None]
        summaries[arm] = {
            "outcomes": counts, "runs": scores,
            "median": median(values) if values else None,
            "range": (min(values), max(values)) if values else None,
        }
    candidate = summaries["candidate"]["median"]
    baseline = summaries.get("baseline", {}).get("median")
    return {
        "assessment": assessment, "arms": summaries,
        "title": ("historical agreement under restricted evidence" if "baseline" not in arms
                  else "candidate and baseline agreement"),
        "difference_of_medians": (candidate - baseline
                                  if candidate is not None and baseline is not None else None),
    }
