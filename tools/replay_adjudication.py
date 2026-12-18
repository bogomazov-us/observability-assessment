# SPDX-License-Identifier: Apache-2.0
"""Replay 4.3a. Pure human review for the sheet adapter (#155).

Call adjudicate once per assessment and completed run, separately for each
type in a combined engagement. Pass group_findings output, reference verdicts
by original ID and the manifest's supplied IDs (including any dropped IDs).
Eligibility stays with the caller and never filters cells.

First call with no decisions to render cells. Use cell.group to locate each
row, cell.key as its identity and cell.choices as the accepted values. On
readback pass an iterable of Decision records, preserving duplicate rows for
validation. Omit blank answers (value None in the result). An explicit
not_reviewed differs from a blank and from a negative answer. Refuted claims
have only the two substantive choices and may be left blank.

Pass sample as an iterable of Keys selected by the reviewer. None selects
the whole sheet, () an empty sample. Selection includes unanswered cells.
The caller owns file access, frozen metadata checks and publication.
"""
from collections.abc import Iterable, Mapping, Set
from dataclasses import dataclass

from replay_grouping import Group


@dataclass(frozen=True, order=True)
class Key:
    assessment: str
    run: str
    side: str
    finding: str

    def __post_init__(self):
        if (self.assessment not in ("observability", "sre") or self.side not in ("reference", "replay")
                or not all(isinstance(s, str) and s.strip() for s in (self.run, self.finding))):
            raise ValueError("invalid adjudication key")


@dataclass(frozen=True)
class Decision:
    key: Key
    value: str


_CHOICES = {
    "reference": ("equivalent", "partial", "different", "not_reviewed"),
    "refuted": ("claim_repeated", "claim_not_repeated"),
    "new": ("supported", "unsupported", "not_reviewed"),
}


@dataclass(frozen=True)
class Cell:
    key: Key
    group: Group
    kind: str
    supplied: bool
    value: str | None
    selected: bool

    @property
    def choices(self):
        return _CHOICES[self.kind]


@dataclass(frozen=True)
class Review:
    cells: tuple[Cell, ...]

    @property
    def sample(self):
        return tuple(cell.key for cell in self.cells if cell.selected)

    @property
    def sample_count(self):
        return len(self.sample)


def adjudicate(assessment: str, run: str, groups: Iterable[Group], verdicts: Mapping[str, str],
               supplied_ids: Set[str], *, decisions: Iterable[Decision] = (),
               sample: Iterable[Key] | None = None) -> Review:
    """Return cells in stable key order or raise ValueError before returning any results."""
    if assessment not in ("observability", "sre") or not isinstance(run, str) or not run.strip():
        raise ValueError("expected one assessment and run")
    if not isinstance(supplied_ids, Set):
        raise ValueError("expected a set of supplied IDs")

    rows = {}
    seen = set()
    for group in groups:
        for side in ("reference", "replay"):
            for fid in getattr(group, side):
                key = Key(assessment, run, side, fid)
                if key in seen:
                    raise ValueError(f"duplicate grouped finding: {key}")
                seen.add(key)
                if side == "reference":
                    verdict = verdicts.get(fid)
                    if verdict not in ("confirmed", "resolved", "refuted", "disputed", "inconclusive"):
                        raise ValueError(f"missing or unknown verdict: {key}")
                    kind = "refuted" if verdict == "refuted" else "reference"
                elif group.shape == "new" and fid not in supplied_ids:
                    kind = "new"
                else:
                    continue
                rows[key] = (group, kind)
    if set(verdicts) != {k.finding for k in seen if k.side == "reference"}:
        raise ValueError("verdict outside reference groups")

    selected = set()
    for key in rows if sample is None else sample:
        if not isinstance(key, Key) or key not in rows or key in selected:
            raise ValueError(f"unknown or duplicate sample member: {key}")
        selected.add(key)

    answers = {}
    for decision in decisions:
        if not isinstance(decision, Decision) or not isinstance(decision.key, Key):
            raise ValueError("expected a keyed decision")
        key = decision.key
        if key not in selected or key in answers:
            raise ValueError(f"unselected, unknown or duplicate decision: {key}")
        kind = rows[key][1]
        if not isinstance(decision.value, str) or decision.value not in _CHOICES[kind]:
            raise ValueError(f"invalid {kind} decision: {key}")
        answers[key] = decision.value

    return Review(tuple(Cell(key, group, kind, key.finding in supplied_ids, answers.get(key), key in selected)
                        for key, (group, kind) in sorted(rows.items())))
