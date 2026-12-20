# SPDX-License-Identifier: Apache-2.0
"""Render and read groups/RUN-ID.md in memory.

Call render_group_sheet once per verified completed run and assessment, including
each type separately in a combined engagement. Pass group_findings output and
the original Markdown texts keyed by exactly the IDs used for grouping on each
side (exclude context). Pass frozen eligibility and verdicts by reference ID
and the manifest's supplied IDs, including dropped findings.

The caller owns verification, reading and publication. Each Decision
column belongs to the assessment and run above and the side and ID in its row.
Only rows returned by adjudicate get a decision. No answer is preselected.
"""
from collections.abc import Iterable, Mapping, Set
import re

from replay_adjudication import Decision, Review, adjudicate
from replay_grouping import Group, check_accounting


def _literal(text):
    # A finding may itself contain fences, headings or decision tables.
    longest = max((len(match[0]) for match in re.finditer(r"`+", text)), default=0)
    fence = "`" * max(3, longest + 1)
    return fence + "\n" + text + ("" if text.endswith("\n") else "\n") + fence


def _token(value):
    # Group metadata and identifiers appear inline, also inside table cells.
    if not re.fullmatch(r"[A-Za-z\d._-]+", value):
        raise ValueError("invalid sheet identifier")
    return f"`{value}`"


def render_group_sheet(assessment: str, run: str, arm: str, groups: Iterable[Group],
                       reference: Mapping[str, str], replay: Mapping[str, str],
                       eligibility: Mapping[str, str], verdicts: Mapping[str, str],
                       supplied_ids: Set[str]) -> str:
    """Return deterministic Markdown or raise ValueError on inconsistent membership or metadata."""
    lines, _ = _template(assessment, run, arm, groups, reference, replay, eligibility, verdicts, supplied_ids)
    return "\n".join(lines)


_HEADER = "| Side | Finding | Choices | Decision |"
_RULE = "| --- | --- | --- | --- |"


def _template(assessment, run, arm, groups, reference, replay, eligibility, verdicts, supplied_ids):
    # Only renderer-owned positions can be edited. Even a complete table inside
    # a fenced finding remains literal text.
    positions = {}
    groups = tuple(groups)
    check_accounting(groups, reference, replay)
    if (arm not in ("baseline", "candidate") or not isinstance(run, str)
            or not re.fullmatch(arm + r"-[1-9][0-9]{0,8}", run)):
        raise ValueError("inconsistent run and arm")
    if eligibility.keys() != reference.keys() or set(eligibility.values()) - {
            "eligible", "unavailable", "uncertain"}:
        raise ValueError("expected eligibility for each reference")
    review = adjudicate(assessment, run, groups, verdicts, supplied_ids)
    cells = {(c.key.side, c.key.finding): c for c in review.cells}
    lines = ["# Replay groups", "", f"Assessment: {_token(assessment)} · Run: {_token(run)} · Arm: {_token(arm)}", ""]

    def order(group):
        return (not group.reference, sorted(group.reference), sorted(group.replay))

    for number, group in enumerate(sorted(groups, key=order), 1):
        if not group.reference and not group.replay:
            raise ValueError("empty group")
        lines.extend([f"## Group {number} · {_token(group.shape)}", "",
                      "Flags: " + (", ".join(map(_token, sorted(group.flags))) or "none"), ""])
        if group.unknown_services:
            lines.extend(["Unknown services: " + ", ".join(map(_token, sorted(group.unknown_services))), ""])
        rows = []
        for side, texts in (("reference", reference), ("replay", replay)):
            for fid in sorted(getattr(group, side)):
                lines.extend([f"### {side} {_token(fid)}", ""])
                metadata = ["Supplied: " + ("yes" if fid in supplied_ids else "no")]
                if side == "reference":
                    metadata.extend([f"Eligibility: {_token(eligibility[fid])}", f"Verdict: {_token(verdicts[fid])}"])
                lines.extend([" · ".join(metadata), "", *_literal(texts[fid]).split("\n"), ""])
                cell = cells.get((side, fid))
                if cell:
                    choices = ", ".join(map(_token, cell.choices))
                    rows.append((cell.key, f"| {side} | {_token(fid)} | {choices} |"))
        if rows:
            lines.extend([_HEADER + " Sample |", _RULE + " --- |"])
            for key, prefix in rows:
                positions[len(lines)] = key, prefix
                lines.append(prefix + "  | yes |")
            lines.append("")
    return lines, positions


def parse_group_sheet(text: str, *, assessment, run, arm, groups, reference, replay,
                      eligibility, verdicts, supplied_ids) -> Review:
    """Use verified render arguments. Reject all changes outside decision and sample cells."""
    groups = tuple(groups)
    expected, positions = _template(assessment, run, arm, groups, reference, replay,
                                    eligibility, verdicts, supplied_ids)
    actual = text.split("\n")
    if len(actual) != len(expected):
        raise ValueError("missing or extra group sheet lines")
    # Original #209 sheets have no Sample column. Check the first real
    # header and require a consistent layout across the entire sheet.
    legacy = positions and actual[min(positions) - 2] == _HEADER
    decisions, sample = [], []
    for index, (key, prefix) in positions.items():
        if legacy and expected[index - 2] == _HEADER + " Sample |":
            expected[index - 2:index] = [_HEADER, _RULE]
        row = actual[index]
        fields = row[len(prefix):].split("|")
        if not row.startswith(prefix) or len(fields) != (2 if legacy else 3) or fields[-1]:
            raise ValueError(f"invalid decision row at line {index + 1}")
        selected = "yes" if legacy else fields[1].strip()
        if selected not in ("yes", "no"):
            raise ValueError(f"invalid sample choice at line {index + 1}")
        if selected == "yes":
            sample.append(key)
        value = fields[0].strip()
        if value:
            decisions.append(Decision(key, value))
        expected[index] = row
    if actual != expected:
        raise ValueError("group sheet differs from verified run")
    return adjudicate(assessment, run, groups, verdicts, supplied_ids, decisions=decisions, sample=sample)
