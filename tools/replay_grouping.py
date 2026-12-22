# SPDX-License-Identifier: Apache-2.0
"""Pure Replay grouping (4.2a). Call once per assessment and completed run.

For 4.2b, pass FindingReader.reference(load) and FindingReader.run(outputs),
plus three sets of defined evidence ids: the assessment's frozen input catalogs,
the reference stage 4 catalog and this run's stage 4 catalog. Supply definitions,
never citations. The caller handles verification, file access, and publication.
Group ids are original finding ids, scoped to their respective sides. Evidence
identity is local to this comparison. No agreement or adjudication is inferred.
"""
from collections import Counter
from collections.abc import Mapping, Set
from dataclasses import dataclass
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from replay_findings import Finding


@dataclass(frozen=True)
class Group:
    shape: str
    reference: tuple[str, ...]
    replay: tuple[str, ...]
    flags: tuple[str, ...]
    unknown_services: tuple[str, ...]


def qualify(citations, inputs, local, side):
    """Only input evidence can match across sides. Keep unresolved ids in the union."""
    def identity(e):
        if (e in inputs) == (e in local):  # neither defines it, or both do
            return f"unresolved:{side}:{e}"
        return f"input:{e}" if e in inputs else f"{side}:{e}"

    return frozenset(identity(e) for e in citations)


def _gap_status(assessment, left, right, gap_ids):
    if assessment != "sre":
        return "not_applicable"
    if not left or not right:
        return "missing"
    if len(left) != 1 or len(right) != 1:
        return "ambiguous"
    if left != right:
        return "different"
    return "shared" if left <= gap_ids else "unknown"


@dataclass(frozen=True)
class _Checks:
    shared: frozenset[str]
    union: frozenset[str]
    units: frozenset[str]
    gap_status: str

    @property
    def threshold_met(self):
        # Jaccard >= 1/2, including ties. An empty union has no overlap.
        return bool(self.union) and 2 * len(self.shared) >= len(self.union)

    @property
    def accepted(self):
        # A common unit or unambiguous stage 3 gap still requires input evidence.
        return bool(self.shared) and (bool(self.units) or self.gap_status == "shared" or self.threshold_met)


def _checks(assessment, reference, replay, left, right, gap_ids):
    return _Checks(left & right, left | right, reference.units & replay.units,
                   _gap_status(assessment, reference.gaps, replay.gaps, gap_ids))


def explain_link(assessment: str, reference: "Finding", replay: "Finding",
                 *, input_ids: Set[str], reference_ids: Set[str], run_ids: Set[str],
                 gap_ids: Set[str] = frozenset()) -> dict:
    """Trace one direct edge, independent of transitive component membership.

    Pass two strict findings and the same catalogues as group_findings. Gaps
    come only from What we see, never from supplemental review hints. The
    shared and union lists give the exact Jaccard numerator and denominator
    by length. Reasons list failed checks only for a rejected edge.
    """
    if assessment not in ("observability", "sre"):
        raise ValueError("unknown assessment")

    def details(finding, qualified, local):
        return {
            "malformed": finding.malformed,
            "evidence": sorted(qualified),
            "undefined_evidence": sorted(finding.evidence - input_ids - local),
            "ambiguous_evidence": sorted(finding.evidence & input_ids & local),
            "units": sorted(finding.units),
            "unknown_services": sorted(finding.unknown_services),
            "gaps": sorted(finding.gaps),
            "unknown_gaps": sorted(finding.gaps - gap_ids) if assessment == "sre" else [],
        }

    left = qualify(reference.evidence, input_ids, reference_ids, "reference")
    right = qualify(replay.evidence, input_ids, run_ids, "run")
    checks = _checks(assessment, reference, replay, left, right, gap_ids)
    reasons = []
    if not checks.accepted:
        if reference.malformed:
            reasons.append("malformed_reference")
        if replay.malformed:
            reasons.append("malformed_replay")
        if not checks.shared:
            reasons.append("no_shared_input_evidence")
        if not checks.units:
            reasons.append("no_shared_unit")
        if checks.gap_status not in ("shared", "not_applicable"):
            reasons.append(f"gap_{checks.gap_status}")
        if not checks.threshold_met:
            reasons.append("insufficient_overlap")
    return {
        "accepted": checks.accepted,
        "reasons": reasons,
        "reference": details(reference, left, reference_ids),
        "replay": details(replay, right, run_ids),
        "shared_evidence": sorted(checks.shared),
        "union_evidence": sorted(checks.union),
        "shared_units": sorted(checks.units),
        "gap_status": checks.gap_status,
        "same_gap": checks.gap_status == "shared",
        "threshold_met": checks.threshold_met,
    }


def _shape(left, right, malformed):
    if malformed:
        return "malformed"
    if not left:
        return "new"
    if not right:
        return "missing"
    # A connected bipartite component with a singleton side is necessarily a star.
    if len(left) == 1:
        return "one_to_one" if len(right) == 1 else "split"
    return "merge" if len(right) == 1 else "ambiguous"


def _component(nodes, findings, evidence, assessment):
    left = sorted(node for node in nodes if node[0] == "reference")
    right = sorted(node for node in nodes if node[0] == "run")
    members = [findings[node] for node in nodes]
    shape = _shape(left, right, any(f.malformed for f in members))
    flags = []
    if left and right:
        for key in ("severity", "dimension", "model"):
            if len({getattr(f, key) for f in members}) > 1:
                flags.append(f"{key}_differs")
        if set().union(*(findings[n].units for n in left)) != set().union(*(findings[n].units for n in right)):
            flags.append("unit_differs" if assessment == "sre" else "function_differs")
        before = set().union(*(evidence[n] for n in left))
        after = set().union(*(evidence[n] for n in right))
        if before - after:
            flags.append("evidence_missing")
        if after - before:
            flags.append("evidence_added")
    if any(e.startswith("unresolved:") for n in nodes for e in evidence[n]):
        flags.append("unresolved_evidence")
    unknown = {s for f in members for s in f.unknown_services}
    return Group(shape, tuple(i for _, i in left), tuple(i for _, i in right), tuple(flags), tuple(sorted(unknown)))


def check_accounting(groups, reference, replay):
    """Check multiplicity as well as membership, including isolated and malformed findings."""
    for side, expected in (("reference", reference), ("replay", replay)):
        actual = Counter(fid for group in groups for fid in getattr(group, side))
        if actual != Counter(expected.keys()):
            raise ValueError(f"{side}: each finding must occur exactly once")


def group_findings(assessment: str, reference: Mapping[str, "Finding"], replay: Mapping[str, "Finding"],
                   *, input_ids: Set[str], reference_ids: Set[str], run_ids: Set[str],
                   gap_ids: Set[str] = frozenset()) -> tuple[Group, ...]:
    """Build the entire graph before classifying components, in stable finding-id order."""
    if assessment not in ("observability", "sre"):
        raise ValueError("unknown assessment")
    findings, evidence = {}, {}
    for side, entries, local in (("reference", reference, reference_ids), ("run", replay, run_ids)):
        for fid, finding in entries.items():
            node = (side, fid)
            findings[node] = finding
            evidence[node] = qualify(finding.evidence, input_ids, local, side)

    edges = {node: set() for node in findings}
    for cid, c in reference.items():
        left = ("reference", cid)
        for rid, r in replay.items():
            right = ("run", rid)
            # Preserve competing edges for review, including splits.
            if _checks(assessment, c, r, evidence[left], evidence[right], gap_ids).accepted:
                edges[left].add(right)
                edges[right].add(left)

    groups = []
    seen = set()
    for start in sorted(findings):
        if start in seen:
            continue
        component, pending = {start}, [start]
        while pending:
            for neighbor in edges[pending.pop()]:
                if neighbor not in component:
                    component.add(neighbor)
                    pending.append(neighbor)
        seen.update(component)
        groups.append(_component(component, findings, evidence, assessment))
    check_accounting(groups, reference, replay)
    return tuple(groups)
