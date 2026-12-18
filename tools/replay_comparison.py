# SPDX-License-Identifier: Apache-2.0
"""Pure D6 comparison for Replay collect (#152), once per run.

The caller reads and validates files, tracks context and publishes results.
For compare_questions pass the entire frozen shared owner-questions index
(Q-id -> is open), then only asks made during this run, in allocation order.
Pass any additional run-state mentions last, without importing other-type
state. Use None for an unnumbered new ask. Repeated mentions must cite
the same id. Events retain first mention order and wording, so the run's
question text takes precedence over state. An unreadable index must not
be passed as an empty one.

For compare_checks pass complete run rows and a mapping keyed by assessment.
Each value combines that type's frozen E- entries (SRE inventory and stage-3
gap for sre). Use an empty sequence for valid empty catalogs and None or an
absent key if the catalogs cannot be read. Supply only explicit fields:
Source, command block or Method path, kind stated in Method, stated purpose.
Leave unstated values as None. The caller normalizes presentation markup.
Results follow run row order, including repeated checks.
"""
import re
from collections.abc import Iterable, Mapping, Sequence
from dataclasses import dataclass
from typing import NamedTuple, Optional


@dataclass(frozen=True)
class Ask:
    qid: Optional[str]
    wording: str


@dataclass(frozen=True)
class QuestionEvent:
    qid: str
    wording: str
    asked_again: bool


def _number(qid):
    if not re.fullmatch(r"Q-[0-9]+", qid):
        raise ValueError(f"Invalid question id {qid!r}")
    return int(qid[2:])


def compare_questions(
    shared: Mapping[str, bool], asks: Iterable[Ask], state: Iterable[Ask] = ()
) -> tuple[QuestionEvent, ...]:
    """Reject reuse of closed ids and out-of-sequence allocations."""
    next_number = max(map(_number, shared), default=0) + 1
    events = {}
    for mentions in (asks, state):
        for ask in mentions:
            expected = f"Q-{next_number:02d}"
            qid = expected if ask.qid is None else ask.qid
            if qid in events:
                continue
            if qid in shared:
                if not shared[qid]:
                    raise ValueError(f"Question {qid} is already closed")
            else:
                if qid != expected:
                    raise ValueError(f"Expected new question {expected}, got {qid}")
                next_number += 1
            events[qid] = QuestionEvent(qid, ask.wording, qid in shared)
    return tuple(events.values())


class Check(NamedTuple):
    kind: Optional[str] = None
    source: Optional[str] = None
    query_or_path: Optional[str] = None
    purpose: Optional[str] = None


def _classify(check, entries):
    if not all(value and value.strip() for value in check):
        raise ValueError("A run check requires all four fields")
    if entries is None:
        return "comparability unknown"
    result = "new"
    for entry in entries:
        if entry == check:
            return "not new"
        if all(not known or not known.strip() or known == actual
               for known, actual in zip(entry, check)):
            # A later exact match can still settle this check.
            result = "comparability unknown"
    return result


def compare_checks(
    assessment: str,
    checks: Iterable[Check],
    catalogs: Mapping[str, Optional[Sequence[Check]]],
) -> tuple[str, ...]:
    """Compare exact field values within one assessment, even in combined runs."""
    if assessment not in ("observability", "sre"):
        raise ValueError(f"Unknown assessment {assessment!r}")
    entries = catalogs.get(assessment)
    return tuple(_classify(check, entries) for check in checks)
