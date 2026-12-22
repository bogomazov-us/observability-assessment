# SPDX-License-Identifier: Apache-2.0
"""Review-only SRE gap citations, isolated from strict grouping and scoring.

    from replay_comparison_inputs import sre_gap_ids
    hints = sre_gap_hints("**Links.** G-07", sre_gap_ids("### G-07 Availability"))
    assert hints == (GapHint("G-07", "Links", 1, False),)

Pass one finding and the gap IDs verified in its frozen stage 3 report.
Keep the caller's run, side and finding ID with the result. A hint is
neither shared evidence nor a reason to change a group or decision.
"""
from collections.abc import Set
from dataclasses import dataclass
import re

import recordcheck


@dataclass(frozen=True)
class GapHint:
    gap_id: str
    section: str
    line: int
    strict: bool


_SECTIONS = ("Severity", "What we see", "Confidence and limits", "Why it matters",
             "What follows", "Closing criterion", "Links", "Gaps")
_LABEL = re.compile(r"^\*\*([^*]+?)\*\*")
_COMPACT = re.compile(r"(?<!\*)\*(" + "|".join(_SECTIONS) + r"|Limits):\*(?!\*)")
_LIST = re.compile(r"^(?:[-*+]|\d+[.)])\s+")
_HEADING = re.compile(r"^(#{1,6})\s+(.+)")
_GAP = re.compile(r"(?<![\w-])G-[0-9]{2,4}(?![\w-]|\.\d)")
_EXAMPLE = re.compile(r"^\*{0,2}(?:examples?\b|for example\b|e\.g\.)", re.I)


def _prose(lines):
    """Mask examples and HTML comments without shifting source locations."""
    fence, comment = None, False
    for number, line in enumerate(lines, 1):
        indented = line.startswith(("    ", "\t"))
        marker = None if indented else recordcheck.FENCE.match(line)
        if fence:
            if marker and marker[1].startswith(fence) and not marker[2].strip():
                fence = None
            continue
        if marker and not comment:
            fence = marker[1]
            continue
        if not comment and (indented or line.lstrip().startswith(">")):
            continue
        parts = []
        while line:
            before, sep, line = line.partition("-->" if comment else "<!--")
            if not comment:
                parts.append(before)
            if sep:
                comment = not comment
        prose = " ".join(parts)
        yield number, len(prose) - len(prose.lstrip()), prose.strip()


def sre_gap_hints(text: str, gap_ids: Set[str]) -> tuple[GapHint, ...]:
    """Return one hit per ID and one-based line, in reading order.

    Read labelled finding sections, compact italic labels, wrapped paragraphs and lists.
    Skip fenced, indented and quoted examples. An unknown heading or bold
    label ends the current section. A repeated ID retains each source line.
    strict marks citations in the first What we see paragraph consumed by
    recordcheck.section. A later paragraph can be in the same section.
    """
    lines = text.splitlines()
    start, seen = recordcheck.section(lines, "What we see")
    stop = start or 0
    if start:
        stop = next((n for n, line in enumerate(lines[start:], start + 1)
                     if not line.strip() or line.startswith("**")), len(lines) + 1)
    strict_ids = set(_GAP.findall(seen or ""))
    example_level = None
    example_indent = None
    result, section = [], None
    for number, indent, line in _prose(lines):
        # Nested labels, headings and lists belong to the example. A sibling
        # item uses the section that was active before the example.
        if example_indent is not None:
            if not line or indent > example_indent:
                continue
            example_indent = None
        heading = _HEADING.match(line)
        if example_level:
            if not heading or len(heading[1]) > example_level:
                continue
            example_level = None
        item = _LIST.match(line)
        if item and _EXAMPLE.match(line[item.end():]):
            example_indent = indent
            continue
        if heading:
            name = heading[2].strip().rstrip(".:")
            section = name if name in _SECTIONS else None
            if _EXAMPLE.match(name):
                example_level = len(heading[1])
            continue
        label = _LABEL.match(line)
        if label:
            name = label[1].strip().rstrip(".:")
            if _EXAMPLE.match(name):
                section = None
                continue
            section = name if name in _SECTIONS else None
            line = line[label.end():].strip()
        if _EXAMPLE.match(line):
            section = None
            continue
        # A compact record can put multiple fields on the same line.
        emitted = set()
        for index, part in enumerate(_COMPACT.split(line)):
            if index % 2:
                section = "Confidence and limits" if part == "Limits" else part
            elif section and not _EXAMPLE.match(part.strip()):
                for gap in _GAP.findall(part):
                    if gap in gap_ids and gap not in emitted:
                        strict = bool(start and start <= number < stop and gap in strict_ids)
                        result.append(GapHint(gap, section, number, strict))
                        emitted.add(gap)
    return tuple(result)
