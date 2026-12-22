# SPDX-License-Identifier: Apache-2.0
"""Review possible splits and merges within ONE verified assessment run.

    pairs = suggest_fragments(reference_texts, replay_texts, groups, gap_ids=ids)
    composites = composites_from_fragments(pairs)

Keep these hints with the source findings under the same retention policy.
Neither a shared gap nor any combination of hints awards agreement or changes
strict grouping. Compare the actual finding text before judging coverage.
"""
from collections import Counter, defaultdict
from collections.abc import Iterable, Mapping, Set
from dataclasses import dataclass

from replay_alternatives import Alternative, suggest_alternatives
from replay_gap_hints import GapHint, sre_gap_hints
from replay_grouping import Group


@dataclass(frozen=True)
class Fragment:
    """One pair with side-specific provenance, including malformed shapes.

    original means membership in the same strict component, not necessarily
    a direct edge. competing means both endpoints have other possible peers,
    so reviewers should check both directions for alternatives.
    """
    reference: str
    replay: str
    reference_shape: str
    replay_shape: str
    original: bool
    alternative: Alternative | None
    reference_gaps: tuple[GapHint, ...]
    replay_gaps: tuple[GapHint, ...]
    competing: bool


@dataclass(frozen=True)
class Composite:
    shape: str
    fragments: tuple[Fragment, ...]


def _citations(texts, gap_ids):
    result = {}
    for fid, text in texts.items():
        hints = sre_gap_hints(text, gap_ids) if gap_ids else ()
        result[fid] = hints, {hint.gap_id for hint in hints}
    return result


def suggest_fragments(reference: Mapping[str, str], replay: Mapping[str, str],
                      groups: Iterable[Group], *, gap_ids: Set[str] = frozenset(),
                      limit: int = 3) -> tuple[Fragment, ...]:
    """List unique pairs in reference then replay ID order, including singles.

    Supply frozen stage 3 gap definitions for SRE only. Retain each source
    occurrence of shared gaps. The lexical limit (including ties) applies
    only to alternatives. Original members and gap-only hints remain visible.
    """
    groups = tuple(groups)
    # This also validates complete, exactly-once group accounting on each side.
    alternatives = {(a.reference, a.replay): a
                    for a in suggest_alternatives(reference, replay, groups, limit=limit)}
    left = {fid: group for group in groups for fid in group.reference}
    right = {fid: group for group in groups for fid in group.replay}
    before = _citations(reference, gap_ids)
    after = _citations(replay, gap_ids)
    pairs = {}
    for ref in sorted(left):
        for run in sorted(right):
            shared = before[ref][1] & after[run][1]
            if left[ref] is right[run] or (ref, run) in alternatives or shared:
                pairs[ref, run] = shared

    by_reference = Counter(ref for ref, run in pairs)
    by_replay = Counter(run for ref, run in pairs)
    return tuple(
        Fragment(ref, run, left[ref].shape, right[run].shape,
                 left[ref] is right[run], alternatives.get((ref, run)),
                 tuple(h for h in before[ref][0] if h.gap_id in shared),
                 tuple(h for h in after[run][0] if h.gap_id in shared),
                 by_reference[ref] > 1 and by_replay[run] > 1)
        for (ref, run), shared in pairs.items()
    )


def composites_from_fragments(fragments: Iterable[Fragment]) -> tuple[Composite, ...]:
    """Group one suggest_fragments result by each side without choosing a winner.

    Show splits first, then merges, each ordered by anchor and peer IDs.
    Omit unchanged components and single pairs from this composite view.
    """
    splits, merges = defaultdict(list), defaultdict(list)
    for pair in sorted(fragments, key=lambda f: (f.reference, f.replay)):
        splits[pair.reference].append(pair)
        merges[pair.replay].append(pair)
    return tuple(
        Composite(shape, tuple(index[anchor]))
        for shape, index in (("split", splits), ("merge", merges))
        for anchor in sorted(index)
        if len(index[anchor]) > 1 and any(not f.original for f in index[anchor])
    )


def suggest_composites(reference: Mapping[str, str], replay: Mapping[str, str],
                       groups: Iterable[Group], *, gap_ids: Set[str] = frozenset(),
                       limit: int = 3) -> tuple[Composite, ...]:
    """Return just the composite view for one call to suggest_fragments."""
    pairs = suggest_fragments(reference, replay, groups, gap_ids=gap_ids, limit=limit)
    return composites_from_fragments(pairs)
