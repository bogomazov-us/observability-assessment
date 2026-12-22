# SPDX-License-Identifier: Apache-2.0
"""In-memory Markdown and YAML inputs for Replay collect (#152).

Pass complete text, including the frozen prefix in the run's shared register.
Supply only the selected assessment's two state versions, even in a combined
engagement. Invalid questions or run tables raise ValueError.

    compare_questions(*question_inputs(frozen_register, run_register,
                                       frozen_state, run_state))
    compare_checks(assessment, would_checks(run_notes),
                   catalogs(assessment, scan=scan, gap=gap,
                            sre_inventory=inventory, sre_gap=sre_gap))

The four catalog arguments are frozen scan.md, stage-3-gap.md and SRE's
inventory.md and stage-3-gap.md respectively. Omit other-type documents.
Use None for unavailable text. Missing or unreadable selected catalogs give
None for that assessment, a present empty Evidence catalog gives ().
"""
import re
from datetime import date
from textwrap import dedent

import yaml

import recordcheck
from replay_comparison import Ask, Check


def _visible(text):
    """Mask fenced examples without changing line numbers."""
    lines = text.splitlines()
    fence = None
    for i, line in enumerate(lines):
        marker = recordcheck.FENCE.match(line)
        if fence:
            if marker and marker[1].startswith(fence) and not marker[2].strip():
                fence = None
        elif marker:
            fence = marker[1]
        else:
            continue
        lines[i] = ""
    if fence:
        raise ValueError("Unclosed Markdown fence")
    return lines


def sre_gap_ids(text):
    """SRE stage 3 headings and gap tables, never free text or examples."""
    lines = _visible(text)
    ids = {m[1] for line in lines if (m := re.match(rf"^#{{2,4}} (G-{recordcheck.ID})\b", line))}
    for head, width, _, rows in recordcheck.batch_tables(lines):
        if head and len(head) == width and head[0] in ("id", "gap") and "dimension" in head:
            ids.update(row[0] for _, row in rows if len(row) == len(head)
                       and re.fullmatch(rf"G-{recordcheck.ID}", row[0]))
    return ids


def _rows(lines, first):
    # Markdown permits either outer pipe to be absent. Normalize before
    # batch_tables so a missing pipe cannot silently terminate the table.
    normalized = []
    for line in lines:
        text = line.strip()
        if re.search(r"(?<!\\)\|", text):
            if not text.startswith("|"):
                text = "|" + text
            if not text.endswith("|") or text.endswith("\\|"):
                text += "|"
        normalized.append(text)
    for head, width, start, rows in recordcheck.batch_tables(normalized):
        head = [_plain(name) for name in head]
        if head[0] not in first:
            continue
        if len(head) != width or len(set(head)) != width:
            raise ValueError(f"Malformed table at line {start}")
        yield start, head, [(n, dict(zip(head, cells, strict=True))) for n, cells in rows]


def _plain(value):
    if not value:
        return None
    value = re.sub(r"`([^`]+)`", r"\1", value.strip())
    value = re.sub(r"^([*]{1,2}|__)(.+)\1$", r"\2", value).strip()
    return None if value in ("", "-", "—", "–", "…") else value


def _state(text):
    try:
        state = yaml.safe_load(text)
        questions = state.get("questions", [])
        asks = [Ask(q["id"], q["question"]) for q in questions]
    except (yaml.YAMLError, AttributeError, TypeError, KeyError) as exc:
        raise ValueError("Unreadable question state") from exc
    if any(not isinstance(a.qid, str) or not isinstance(a.wording, str)
           or not a.wording.strip() for a in asks):
        raise ValueError("Malformed state question")
    return asks


_REASK = re.compile(
    r"(Q-[0-9]+)\s+\((?:re-ask|re-ask, (?P<date>[0-9]{4}-[0-9]{2}-[0-9]{2})"
    r"|re-asked (?P<stage_date>[0-9]{4}-[0-9]{2}-[0-9]{2}), SRE stage 4)\)"
)


def _reask_id(label, line):
    match = _REASK.fullmatch(label or "")
    if not match:
        return None
    stamp = match["date"] or match["stage_date"]
    if stamp:
        try:
            date.fromisoformat(stamp)
        except ValueError as exc:
            raise ValueError(f"Invalid re-ask date at line {line}") from exc
    return match[1]


def question_inputs(frozen_register, run_register, frozen_state, run_state):
    """Return (shared open flags, appended asks, additional state mentions).

    State wording never supersedes a register event. Leave repeated run
    mentions intact for compare_questions to coalesce.
    """
    if not frozen_register.strip() or not run_register.startswith(frozen_register):
        raise ValueError("Expected the complete frozen question register")
    boundary = len(frozen_register.splitlines())
    lines = _visible(run_register)
    shared, asks = {}, {}
    seen = set()
    for start, head, rows in _rows(lines, {"q"}):
        if not set(recordcheck.Q_COLUMNS).issubset(head):
            raise ValueError(f"Malformed question batch at line {start}")
        for n, row in rows:
            qid = _plain(row["q"])
            annotated = _reask_id(qid, n)
            if annotated:
                qid = annotated
                if n <= boundary or not shared.get(qid):
                    raise ValueError(f"Invalid re-ask at line {n}")
            if not re.fullmatch(r"Q-[0-9]+", qid or "") or not row["question"]:
                raise ValueError(f"Malformed question at line {n}")
            seen.add(n)
            if n > boundary:
                asks[n] = Ask(qid, row["question"])
                continue
            if qid in shared:
                raise ValueError(f"Duplicate frozen question {qid}")
            answer = re.sub(r'[*_`"“”]', "", row["answer"]).strip()
            # Markdown emphasis can put a word character (_) next to the decision ID.
            decision = row["decision"].replace("_", " ")
            shared[qid] = bool(
                not re.search(r"\bD-\d+\b", decision)
                and (not answer or recordcheck.is_placeholder(answer)
                     or recordcheck.OPEN_ANSWER.fullmatch(answer)
                     or re.fullmatch(r"open\s*;\s*partial:\s*\S.*", answer, re.I))
            )
    if not shared and not re.search(r"(?im)^#+ .*owner questions", frozen_register):
        raise ValueError("Unreadable frozen question register")
    for n, line in enumerate(lines, 1):
        if n not in seen and re.match(r"^\s*\|\s*[`*]*Q-", line):
            raise ValueError(f"Malformed question row at line {n}")
        if n > boundary and line.startswith("Asked again"):
            match = re.fullmatch(r'Asked again, still open: (Q-\d+)\b.*?words: "(.+)"(?: .*)?', line)
            if not match or match[1] not in shared:
                raise ValueError(f"Invalid re-ask at line {n}")
            asks[n] = Ask(*match.groups())
    previous = set(_state(frozen_state))
    return shared, [asks[n] for n in sorted(asks)], [q for q in _state(run_state) if q not in previous]


def _check(fields, command=None):
    kind, source, query, purpose, method = (
        _plain(fields.get(key)) for key in ("kind", "source", "query or path", "purpose", "method")
    )
    if method:
        explicit = re.search(r"\b(query|code read)\b", method, re.I)
        if explicit and not kind:
            kind = explicit[1].lower()
        # A fraction in a query description is not a path. Require an
        # explicit code read or path label, including for root-level files.
        if not query and not command and kind != "query":
            path = re.search(
                r"\b(?:code read(?: of| in| at| from)?|path)[: ]+"
                r"(?:`([^`]+)`|([^\s`,;)]+))", fields["method"], re.I)
            if path:
                # A code span delimits the exact path, even if it has no
                # extension. Sentence punctuation outside it is not part of it.
                value = path[1] or path[2].rstrip(".:")
                # A single explicit operand can also be a bare filename.
                tail = fields["method"][path.end():].strip()
                explicit_path = path[1] or "/" in value or "." in value or not tail
                if value and explicit_path and not re.fullmatch(r"\d+/\d+", value):
                    query = value
    return Check(kind, source, query or command, purpose)


def _check_sections(notes, legacy):
    """Keep heading sections intact and recognize bold labels in other sections."""
    heading = r"(?m)^#{1,6} +" if legacy else r"(?m)^ {0,3}#{1,6}[ \t]+"
    for section in re.split(heading, "\n".join(_visible(notes))):
        title, _, body = section.partition("\n")
        if re.fullmatch(r"(?:[0-9]+\.[ \t]+)?would check", title.strip(), re.I):
            yield body
            continue
        if legacy:
            continue
        # A bold label starts a paragraph, not a mention inside a sentence.
        # Stop at the next label. Bold first cells in pipe tables are data.
        block = None
        for line in section.splitlines():
            label = re.match(r"^ {0,3}\*\*([^*]+)\*\*(?=[ \t.:]|$)(?![ \t]*\|)", line)
            if label:
                if block is not None:
                    yield "\n".join(block)
                block = [] if label[1].lower() == "would check." else None
            elif block is not None:
                block.append(line)
        if block is not None:
            yield "\n".join(block)


def would_checks(notes, *, legacy=False):
    """Read only the run's Would check sections in row order."""
    checks = []
    for body in _check_sections(notes, legacy):
        columns = {"kind", "source", "query or path", "purpose"}
        tables = list(_rows(body.splitlines(), columns))
        if "|" in body and not tables:
            raise ValueError("Malformed Would check table")
        for _, head, rows in tables:
            if set(head) != columns:
                raise ValueError("Expected four Would check columns")
            for _, row in rows:
                check = _check(row)
                if not all(check):
                    raise ValueError("Incomplete Would check row")
                checks.append(check)
    return tuple(checks)


def _heading(body):
    fields = {}
    command = None
    fence = re.search(r"(?ms)^ *(`{3,}|~{3,})[^\n]*\n(.*?)^ *\1 *$", body)
    if fence:
        command = fence[2].strip()
        body = body[:fence.start()] + body[fence.end():]
    else:
        block = re.search(r"(?m)^(?:    .+(?:\n|$))+", body)
        if block:
            command = dedent(block[0]).strip()
            body = body[:block.start()] + body[block.end():]
    for line in body.splitlines():
        for item in line.split(" · "):
            label, _, value = item.lstrip("-* ").partition(":")
            label = label.strip("* ").lower()
            if label in ("source", "method", "purpose", "kind", "query or path"):
                fields[label] = value.removeprefix("**").strip()
    return _check(fields, command)


def _catalog(text):
    entries = {}
    raw = text.splitlines()
    lines = _visible(text)
    present = False
    for start, head, rows in _rows(lines, {"id", "e", "evidence"}):
        # Generic ID/Source/Method columns also occur in metrics tables.
        # Only count a table identified as evidence, or containing E- rows.
        ids = [_plain(row[head[0]]) or "" for _, row in rows]
        if head[0] == "id" and not any(eid.startswith("E-") for eid in ids):
            heading = next((line for line in reversed(lines[:start - 1]) if line.startswith("#")), "")
            if not re.search(r"\bevidence catalog(?:ue)?\b", heading, re.I):
                continue
        present = True
        for (n, row), eid in zip(rows, ids, strict=True):
            if not re.fullmatch(r"E-[0-9]+", eid):
                raise ValueError(f"Malformed evidence ID at line {n}")
            entries[n] = _check(row)
    catalog_depth = None
    for n, line in enumerate(lines, 1):
        heading = re.match(r"^\s*(#+)\s+(.+)", line)
        if heading:
            depth = len(heading[1])
            if catalog_depth and depth <= catalog_depth:
                catalog_depth = None
            if re.search(r"\bevidence catalog(?:ue)?\b", heading[2], re.I):
                present = True
                catalog_depth = depth
            elif catalog_depth and not re.match(r"^#{2,4} E-\d+(?:\s|$|:)", line):
                raise ValueError(f"Malformed catalog heading at line {n}")
        if re.match(r"^#{2,4} E-\d+(?:\s|$|:)", line):
            end = next((i for i in range(n, len(lines)) if lines[i].startswith("#")), len(lines))
            entries[n] = _heading("\n".join(raw[n:end]))
        if n not in entries and re.match(r"^\s*(?:#+\s+|\|\s*)[`*]*E(?:-|\s*\d)", line, re.I):
            raise ValueError("Malformed evidence entry")
    if not entries and not present:
        raise ValueError("Missing evidence catalog")
    return [entries[n] for n in sorted(entries)]


def catalogs(assessment, *, scan=None, gap=None, sre_inventory=None, sre_gap=None):
    """Return only the selected assessment's entries for compare_checks."""
    if assessment == "observability":
        selected = scan, gap
    elif assessment == "sre":
        selected = sre_inventory, sre_gap
    else:
        raise ValueError(f"Unknown assessment {assessment!r}")
    try:
        if not all(isinstance(text, str) for text in selected):
            return {assessment: None}
        return {assessment: tuple(entry for text in selected for entry in _catalog(text))}
    except ValueError:
        return {assessment: None}
