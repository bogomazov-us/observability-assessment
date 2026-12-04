#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check an engagement state file: may a stage start, and is the file itself sound.

    tools/stagegate.py check engagement-state.yml N [--decisions FILE]
    tools/stagegate.py lint engagement-state.yml [--since REV] [--decisions FILE] [--summary FILE]
                                                              with --since, also against the file at a git
                                                              revision and the review files it named there.
                                                              --decisions reads Decided by when answered_by
                                                              is absent. It never guesses an actor.

Exit: 0 clean (warnings allowed) or stage may start, 1 rule violations or stage blocked,
2 usage or parse error. Gates: tools/agent/README.md, "Gates"; rule IDs: tools/stagegate.md.
The tool only reads: a person sets a stage to confirmed by editing the file.
"""
import argparse
import datetime
import math
import os
import re
import subprocess
import sys

try:
    import yaml
except ImportError:
    print("stagegate.py: PyYAML is required (pip install pyyaml)", file=sys.stderr)
    sys.exit(2)

STAGES = {
    1: "Inventory",
    2: "Target model",
    3: "Gap",
    4: "Findings",
    5: "Maturity",
    6: "Recommendations",
}
STATUSES = ("not_started", "draft", "handed_over", "returned", "confirmed")
CONFIRMATION = ("confirmed_by", "confirmed_on", "decision_ref")
# Recorded with a confirmation when known: the lead's hours reworking the stage's output.
# Absent means not measured, never zero; set once, with the confirmation (G12).
CONFIRMATION_OPTIONAL = ("rework_hours",)
# Set with the confirmation when the lead confirmed in the client's place. Part of the
# confirmation, so G12 treats a later edit as a rewrite. Absent means the lead confirmed
# as lead, which is the lead's role and is not a warning.
OWNER_MARK = ("acting_as_owner",)
# answered_by is the lead when it is one of these roles, or equal to scope.lead.
LEAD_ROLES = ("lead", "engagement lead", "the lead", "the engagement lead")
# "answering for the sponsor", "acting for DevOps": an answer given in the owner's place.
# An answer given on someone else's behalf: "answering for the sponsor", "acting as owner". "not acting
# for" is not one. It says nothing about who the actor is (is_lead), only that the owner did not answer.
PROXY = re.compile(r"(?<!\bnot )\b(answering|acting|answered|acted) (for|as)\b")
RECHECK = ("done", "not_done")  # optional: the sample re-check by another path
ASSESSMENTS = ("observability", "sre")  # absent: observability
# Who prepared a review: a person alone, or a person working with an assistant (an AI tool),
# which the review then names in assistant. Read by harness-metrics.py to split the shares.
PREPARED = ("person", "person_with_assistant")
# What drafted a stage: the kit version its prompts were assembled from (harness) and the
# agent's tool and model (agent). Set by the agent with draft; kept with the confirmation (G12).
DRAFTED = ("harness", "agent", "mixed_harness")
# A kit version, with optional build metadata: 0.18.0, v0.18.0, 0.18.0+1a2b3c4, 0.18.0+1a2b3c4.dirty.
HARNESS = re.compile(r"^v?\d+\.\d+\.\d+(\+[0-9A-Za-z.-]+)?$")
# The report's state after the six stages. Not inferred from a confirmed stage or from
# scope.access_granted_on. validated and later name a client's decision.
ACCEPTANCE = ("technically_complete", "validated", "ready_for_delivery", "accepted")
ACCEPTANCE_CLIENT = ("validated", "ready_for_delivery", "accepted")


class Report:
    def __init__(self, path):
        self.path = path
        self.errors = []
        self.warnings = []

    def error(self, where, rule, msg):
        self.errors.append(f"{self.path}: {where}: {rule} {msg}")

    def warn(self, where, rule, msg):
        self.warnings.append(f"{self.path}: {where}: {rule} {msg}")


def is_text(v):
    return isinstance(v, str) and v.strip() != ""


def is_placeholder(v):
    """A template placeholder: the whole value is still in square brackets."""
    if not is_text(v):
        return False
    s = v.strip()
    return len(s) >= 2 and s.startswith("[") and s.endswith("]")


def party(v):
    """A role or a name, compared with case and surrounding space ignored."""
    if not is_text(v):
        return ""
    return " ".join(v.strip().lower().split())


def is_lead(v, scope):
    """True when v is the lead: v is scope.lead as a whole ("Ada Smith, architect" for that same
    lead), or one whole comma-separated part of v is a lead role or scope.lead ("Name, engagement
    lead"). Identity only: an answer for someone else
    is provisional() without making its actor the lead.

    A scope.lead still in square brackets is unfilled and matches nobody. The lead
    confirming a stage as lead is a separate mark (acting_as_owner), not this.
    """
    name = party(v)
    if not name:
        return False
    named = party(scope.get("lead") if isinstance(scope, dict) else None)
    if named and named.startswith("[") and named.endswith("]"):
        named = ""
    if named and name == named:
        return True
    parts = [party(x) for x in name.split(",")]
    return any(x in LEAD_ROLES or (named and x == named) for x in parts)


def on_behalf(v):
    """True when v answers or acts for someone else ("Bo, acting for DevOps")."""
    return bool(PROXY.search(party(v)))


def provisional(v, scope):
    """An answer that is not the owner's: given by the lead, or on an owner's behalf."""
    return is_lead(v, scope) or on_behalf(v)


def lead_named(scope):
    """True when scope.lead holds a name, not a placeholder."""
    v = scope.get("lead") if isinstance(scope, dict) else None
    return is_text(v) and not is_placeholder(v)


def as_date(v):
    if isinstance(v, datetime.date):
        return v
    if isinstance(v, str):
        try:
            return datetime.date.fromisoformat(v.strip())
        except ValueError:
            return None
    return None


def is_stage(v):
    """A stage number: the integer 1-6. True and 1.0 compare equal to 1 in a dict, and are not one."""
    return isinstance(v, int) and not isinstance(v, bool) and v in STAGES


def is_hours(v):
    """Hours: a finite, non-negative number. Absent is checked by the caller."""
    return isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v) and v >= 0


def records_hours(doc):
    """True when the file records hours anywhere: then a missing value is worth a warning."""
    for s in doc.get("stages") or [] if isinstance(doc, dict) else []:
        if not isinstance(s, dict):
            continue
        if "rework_hours" in s:
            return True
        if any(isinstance(r, dict) and "review_hours" in r for r in s.get("reviews") or []):
            return True
    return False


def stages_by_number(doc, rep):
    """Index the stages list by number, reporting malformed and duplicate entries."""
    out = {}
    stages = doc.get("stages") if isinstance(doc, dict) else None
    if not isinstance(stages, list):
        rep.error("stages", "G02", "stages must be a list of the six stages")
        return out
    for i, s in enumerate(stages):
        n = s.get("number") if isinstance(s, dict) else None
        if not is_stage(n):
            rep.error(f"stages[{i}]", "G02", f"number must be the integer 1–6, got {n!r}")
            continue
        if n in out:
            rep.error(f"stage {n}", "G03", "listed twice")
            continue
        out[n] = s
    for n in STAGES:
        if n not in out:
            rep.error(f"stage {n}", "G02", "missing; list every stage, not_started if it has not begun")
    return out


def split_row(line):
    """Cells of a Markdown table row. A pipe escaped as \\| stays inside its cell."""
    s = line.strip()
    if s.startswith("|"):
        s = s[1:]
    if s.endswith("|") and not s.endswith("\\|"):
        s = s[:-1]
    cells, buf, escaped = [], [], False
    for ch in s:
        if escaped:
            buf.append(ch)
            escaped = False
        elif ch == "\\":
            escaped = True
        elif ch == "|":
            cells.append("".join(buf).strip())
            buf = []
        else:
            buf.append(ch)
    if escaped:
        buf.append("\\")
    cells.append("".join(buf).strip())
    return cells


def markdown_tables(text):
    """Each run of table lines. A blank or other line ends the table, so a later table is not more rows of the first."""
    block = []
    for line in text.splitlines():
        if line.lstrip().startswith("|"):
            block.append(line)
        elif block:
            yield block
            block = []
    if block:
        yield block


def is_rule(cells):
    return bool(cells) and set("".join(cells)) <= set("-: ")


def load_decisions(path):
    """Map each decision id to its Decided by cell, and the ids whose actors disagree.

    Only a table whose header has both ID and Decided by is a decision table. A later table
    with another header is not read as more rows of it. An id with two different actors is a
    conflict and is left out of the map: the check does not pick one. The same actor twice is
    one row. An empty cell is stored as "".
    """
    try:
        with open(path, encoding="utf-8") as f:
            text = f.read()
    except OSError as e:
        print(f"stagegate.py: cannot read decisions {path}: {e}", file=sys.stderr)
        sys.exit(2)
    out, conflicts, found = {}, set(), False
    for table in markdown_tables(text):
        header = split_row(table[0])
        low = [c.lower() for c in header]
        if "id" not in low or "decided by" not in low:
            continue
        found = True
        id_col, decided = low.index("id"), low.index("decided by")
        for line in table[1:]:
            cells = split_row(line)
            if is_rule(cells):
                continue
            ident = cells[id_col].strip("`") if id_col < len(cells) else ""
            if not ident or ident.lower() == "id":
                continue
            who = cells[decided].strip() if decided < len(cells) else ""
            if ident in conflicts:
                continue
            if ident in out and party(out[ident]) != party(who):
                conflicts.add(ident)
                del out[ident]
                continue
            out[ident] = who
    if not found:
        print(f"stagegate.py: {path} has no Decided by column", file=sys.stderr)
        sys.exit(2)
    return out, conflicts


def lint_prepared(r, where, measuring, rep):
    """G19: prepared is person or person_with_assistant; assistant names the tool and model, and is
    there only with an assistant. W05: hours are recorded and prepared is not."""
    if "prepared" not in r:
        if "assistant" in r:
            rep.error(where, "G19", "assistant without prepared: person_with_assistant")
        elif measuring:
            rep.warn(where, "W05", "no prepared: who reviewed is not recorded, and the harness target is not read")
        return
    p, a = r.get("prepared"), r.get("assistant")
    if p not in PREPARED:
        rep.error(where, "G19", f"prepared must be one of {', '.join(PREPARED)}; got {p!r}")
    elif p == "person_with_assistant" and (not is_text(a) or is_placeholder(a)):
        rep.error(where, "G19", "prepared with an assistant: assistant names the tool and model, with its version; "
                                f"got {a!r}")
    elif p == "person" and "assistant" in r:
        rep.error(where, "G19", "assistant set while prepared is person; a review with an assistant is "
                                "person_with_assistant")


def lint(doc, rep, decisions=None, conflicts=None):
    kind = doc.get("assessment", "observability") if isinstance(doc, dict) else "observability"
    if kind not in ASSESSMENTS:
        rep.error("assessment", "G13", f"must be one of {', '.join(ASSESSMENTS)}, or absent for observability; got {kind!r}")
    scope = doc.get("scope") if isinstance(doc, dict) else None
    if not isinstance(scope, dict):
        rep.error("scope", "G01", "scope must record the agreement and the access before stage 1")
    stages = stages_by_number(doc, rep)
    measuring = records_hours(doc)

    for n, s in sorted(stages.items()):
        where = f"stage {n}"
        status = s.get("status")
        if status not in STATUSES:
            rep.error(where, "G04", f"status must be one of {', '.join(STATUSES)}, got {status!r}")
            continue
        if status == "confirmed":
            missing = [k for k in CONFIRMATION if not is_text(s.get(k)) and as_date(s.get(k)) is None]
            if missing:
                rep.error(where, "G05", f"confirmed without {', '.join(missing)}")
            elif as_date(s.get("confirmed_on")) is None:
                rep.error(where, "G05", f"confirmed_on is not a date (YYYY-MM-DD): {s.get('confirmed_on')!r}")
            prev = stages.get(n - 1)
            if n > 1 and prev is not None and prev.get("status") != "confirmed":
                rep.error(where, "G06", f"confirmed while stage {n - 1} is {prev.get('status')}")
            elif n > 1 and prev is not None:
                d, p = as_date(s.get("confirmed_on")), as_date(prev.get("confirmed_on"))
                if d and p and d < p:
                    rep.error(where, "G07", f"confirmed on {d}, before stage {n - 1} ({p})")
        elif any(s.get(k) for k in CONFIRMATION) or any(k in s for k in CONFIRMATION_OPTIONAL):
            rep.error(where, "G05", f"carries confirmation fields while {status}; a stage is confirmed or it is not")
        if "rework_hours" in s and not is_hours(s.get("rework_hours")):
            rep.error(where, "G15", f"rework_hours must be a number of hours, 0 or more; got {s.get('rework_hours')!r}")
        elif status == "confirmed" and measuring and "rework_hours" not in s:
            rep.warn(where, "W02", "confirmed without rework_hours: rework not measured")
        if status in ("draft", "handed_over", "returned") and n > 1:
            prev = stages.get(n - 1)
            if prev is not None and prev.get("status") != "confirmed":
                rep.warn(where, "W01", f"{status} while stage {n - 1} is {prev.get('status')}: "
                                      "work started before its gate opened")
        recheck = s.get("recheck")
        if recheck is not None and recheck not in RECHECK:
            rep.error(where, "G14", f"recheck must be done or not_done, got {recheck!r}")
        elif recheck == "not_done" and not is_text(s.get("recheck_reason")):
            rep.error(where, "G14", "recheck not_done without recheck_reason")
        if "acting_as_owner" in s:
            if status != "confirmed":
                rep.error(where, "G05", f"acting_as_owner while {status}; it is set with the confirmation, or not at all")
            elif s.get("acting_as_owner") is not True:
                rep.error(where, "G17", f"acting_as_owner must be true, got {s.get('acting_as_owner')!r}")
            else:
                rep.warn(where, "W03", "confirmed by the lead acting as owner: the mark stays with the confirmation. "
                                      "It does not by itself keep targets provisional once owner questions are answered by the client.")
        if ("harness" in s) != ("agent" in s):
            rep.error(where, "G20", "harness and agent are set together, or neither")
        if "mixed_harness" in s and (s.get("mixed_harness") is not True or "harness" not in s):
            rep.error(where, "G20", f"mixed_harness is true, beside the harness that first drafted the stage; "
                                    f"got {s.get('mixed_harness')!r}")
        for k in DRAFTED[:2]:
            v = s.get(k)
            if k not in s:
                continue
            if not is_text(v) or is_placeholder(v):
                rep.error(where, "G20", f"{k} must name what drafted the stage; got {v!r}")
            elif k == "harness" and not HARNESS.match(str(v).strip()):
                rep.error(where, "G20", f"harness must be the kit version the prompts came from "
                                        f"(e.g. 0.18.0 or 0.18.0+1a2b3c4); got {v!r}")
            elif status == "not_started":
                rep.error(where, "G20", f"{k} set while not_started; the agent sets it with draft")
        if measuring and status in ("draft", "handed_over", "returned", "confirmed") and "harness" not in s:
            rep.warn(where, "W06", "no harness: the kit version that drafted this stage is not recorded")
        reviews = s.get("reviews", [])
        if not isinstance(reviews, list):
            rep.error(where, "G08", "reviews must be a list")
            continue
        for j, r in enumerate(reviews):
            ok = isinstance(r, dict) and as_date(r.get("date")) and is_text(r.get("by")) and is_text(r.get("file"))
            if not ok:
                rep.error(f"{where} review {j + 1}", "G08", "a review needs date (YYYY-MM-DD), by and file")
            elif "review_hours" in r and not is_hours(r.get("review_hours")):
                rep.error(f"{where} review {j + 1}", "G15",
                          f"review_hours must be a number of hours, 0 or more; got {r.get('review_hours')!r}")
            elif measuring and "review_hours" not in r:
                rep.warn(f"{where} review {j + 1}", "W02", "no review_hours: review not measured")
            if ok:
                lint_prepared(r, f"{where} review {j + 1}", measuring, rep)
                if r.get("prepared") == "person" and not is_lead(r.get("by"), scope) and not lead_named(scope):
                    rep.warn(f"{where} review {j + 1}", "W07", "prepared by a person, and scope.lead names no lead: "
                                                            "the review cannot be told from the lead's, is "
                                                            "unrecorded, and the harness target is not read")

    seen_questions = set()
    conflicts = conflicts or set()
    for i, q in enumerate(doc.get("questions") or [] if isinstance(doc, dict) else []):
        where = f"question {q.get('id', i + 1) if isinstance(q, dict) else i + 1}"
        if isinstance(q, dict) and is_text(q.get("id")):
            if q["id"] in seen_questions:
                rep.error(where, "G09", f"question id {q['id']} is listed twice")
            seen_questions.add(q["id"])
        if not isinstance(q, dict) or not is_text(q.get("id")) or not is_text(q.get("question")):
            rep.error(where, "G09", "a question needs id and question")
            continue
        blocks = q.get("blocks", [])
        if not isinstance(blocks, list) or any(not is_stage(b) for b in blocks):
            rep.error(where, "G09", f"blocks must list stage numbers, the integers 1–6, got {blocks!r}")
        if q.get("answer_ref") is not None and not is_text(q.get("answer_ref")):
            rep.error(where, "G09", "answer_ref is the decision-register id, or absent while open")
        scope = doc.get("scope") if isinstance(doc, dict) else {}
        if is_text(q.get("answer_ref")):
            actor = q.get("answered_by")
            if is_text(actor) and is_placeholder(actor):
                rep.error(where, "G17", "answered_by is still a template placeholder. Record who answered. "
                                      "An unfilled scope.lead is allowed; an answered question is not.")
            elif not is_text(actor):
                ref = q.get("answer_ref")
                recovered = decisions.get(ref) if isinstance(decisions, dict) else None
                if ref in conflicts:
                    rep.error(where, "G17", f"{ref} is in the register more than once, with different Decided by "
                                          "values. Reconcile the register. The check does not pick an actor.")
                elif decisions is None:
                    rep.error(where, "G17", "answered (answer_ref set) without answered_by. Resume an existing "
                                          "engagement with --decisions DECISIONS.md, which reads that row's Decided by, "
                                          "or reconcile by hand and set answered_by. The check does not guess an actor.")
                elif recovered is None or not is_text(recovered) or is_placeholder(recovered):
                    rep.error(where, "G17", f"answered_by is absent and {ref} has no Decided by to recover. "
                                          "Reconcile by hand and set answered_by. The check does not guess an actor.")
                elif provisional(recovered, scope):
                    who = "by the lead" if is_lead(recovered, scope) else "on an owner's behalf"
                    rep.warn(where, "W03", f"answered {who} (Decided by on the register; answered_by is not in "
                                          "the state file yet), acting as owner: not the client's answer; "
                                          "the report states that targets and verdicts are not yet the client's")
            elif provisional(actor, scope):
                who = "by the lead" if is_lead(actor, scope) else "on an owner's behalf"
                rep.warn(where, "W03", f"answered {who}, acting as owner: not the client's answer; "
                                      "the report states that targets and verdicts are not yet the client's")
        elif "answered_by" in q:
            rep.error(where, "G17", "answered_by set while the question is open; remove it, or record the answer")
        for b in blocks if isinstance(blocks, list) else []:
            if is_stage(b) and b in stages and stages[b].get("status") == "confirmed" and not is_text(q.get("answer_ref")):
                rep.error(where, "G10", f"still open, but stage {b}, which it blocks, is confirmed")
    lint_acceptance(doc, stages, rep, decisions)
    return stages


def question_actor(q, decisions):
    """Who answered, from the state file or, when that is absent, from the register."""
    actor = q.get("answered_by")
    if is_text(actor) and not is_placeholder(actor):
        return actor
    if not isinstance(decisions, dict) or not is_text(q.get("answer_ref")):
        return None
    recovered = decisions.get(q.get("answer_ref"))
    if is_text(recovered) and not is_placeholder(recovered):
        return recovered
    return None


def outstanding_provisional(doc, decisions):
    """Questions whose current answer is still provisional: given by the lead, or on an owner's
    behalf.

    A superseded answer points at a new decision ref and a client actor, so it is not listed.
    acting_as_owner on a stage is history and is not an outstanding answer.
    """
    scope = doc.get("scope") if isinstance(doc, dict) else {}
    out = []
    for q in doc.get("questions") or [] if isinstance(doc, dict) else []:
        if not isinstance(q, dict) or not is_text(q.get("id")):
            continue
        actor = question_actor(q, decisions)
        if actor and provisional(actor, scope):
            out.append(q["id"])
    return out


ACCEPTANCE_PHRASE = {
    None: "not yet technically complete",
    "technically_complete": "technically complete",
    "validated": "validated by the client's owners",
    "ready_for_delivery": "ready for delivery",
    "accepted": "accepted",
}
SUMMARY_LABELS = ("Stages accepted", "Document status", "Targets and verdicts", "Acceptance")
TARGETS = ("the client's", "not yet the client's")
RANGE = r"(none|1(?:\s*[–-]\s*[1-6])?)"
STAGES_ONE = re.compile(rf"^{RANGE}$", re.I)
STAGES_TWO = re.compile(rf"^observability\s+{RANGE}\s*[,;]\s*sre\s+{RANGE}$", re.I)
PENDING = re.compile(r"<!--\s*pending\s*:(.*?)-->", re.S)
PENDING_BODY = re.compile(r"^(?:(observability|sre)\s+)?stages?\s+([1-6])(?:\s*[–-]\s*([1-6]))?$", re.I)
COMMENT = re.compile(r"<!--.*?(?:-->|\Z)", re.S)
# A fenced block: up to three spaces, three or more backticks or tildes; it closes on a line of
# the same character, at least as many, or runs to the end of the file.
FENCE = re.compile(r"(?ms)^[ \t]{0,3}((`|~)\2{2,})[^\n]*\n.*?(?:^[ \t]{0,3}\1\2*[ \t]*$|\Z)")
SECTION = re.compile(r"(?m)^ {0,3}##[ \t]")
CODE_SPAN = re.compile(r"(`+)[^`].*?\1", re.S)
DOC_ACCEPTED = re.compile(r"^accepted by (.+) on (\d{4}-\d{2}-\d{2}) \(([^()]+)\)$", re.I)
# Brackets that are not a placeholder: a link, image or reference ([x](..), [x][y], [x]:), a
# checkbox ([ ], [x]), a footnote ([^1]), a number, or record ids ([E-101], [J1.1], [D-12, D-14]).
BRACKET = re.compile(r"\[([^\[\]]*)\](?![(\[:])")
REFDEF = re.compile(r"(?m)^[ \t]{0,3}\[([^\]]+)\]:")
ID = r"[A-Za-z][A-Za-z0-9]*[-.]?\d[\w.\-]*"
ID_LIST = re.compile(rf"^{ID}(?:\s*[,;]\s*{ID})*$")


def blank(text, pattern):
    """The text with every match of pattern replaced by spaces, its newlines kept: positions and
    line numbers stay those of the file."""
    return pattern.sub(lambda m: re.sub(r"[^\n]", " ", m.group(0)), text)


def line_of(text, pos):
    return text.count("\n", 0, pos) + 1


def confirmed_through(doc):
    """The last stage confirmed in order: 0 when stage 1 is not confirmed."""
    stages = {s.get("number"): s for s in doc.get("stages") or [] if isinstance(s, dict)}
    done = 0
    while done + 1 in stages and stages[done + 1].get("status") == "confirmed":
        done += 1
    return done


def range_end(v):
    """'none' is 0, '1' is 1, '1–N' is N."""
    v = v.strip().lower()
    if v == "none":
        return 0
    nums = [int(x) for x in re.findall(r"\d", v)]
    return nums[-1]


def state_shape(states, rep, where, rule="G21"):
    """What G21 reads must be there and unambiguous: a mapping, a known assessment type, the six
    stages once each, acceptance absent or a mapping with a state, questions a list of mappings
    with an id. Other findings of the state file are lint's, not this check's."""
    ok = True
    for path, doc in states:
        name = os.path.basename(os.path.dirname(path)) + "/" + os.path.basename(path)
        def bad(msg):
            nonlocal ok
            ok = False
            rep.error(where, rule, f"{name}: {msg}; " + ("the summary cannot be read against it" if rule == "G21"
                                                          else "the acceptance cannot be read from it"))
        if not isinstance(doc, dict) or not doc:
            bad("not an engagement state")
            continue
        if doc.get("assessment", "observability") not in ("observability", "sre"):
            bad(f"assessment is observability or sre, not {doc.get('assessment')!r}")
        if "scope" in doc and not isinstance(doc["scope"], dict):
            bad("scope is not a mapping")
        shape = Report(name)
        for n, st in stages_by_number(doc, shape).items():
            if st.get("status") not in STATUSES:
                bad(f"stage {n} status is one of {', '.join(STATUSES)}, not {st.get('status')!r}")
        for e in shape.errors:
            bad(e.split(": ", 1)[1])
        acc = doc.get("acceptance", None)
        if acc is not None and not (isinstance(acc, dict) and "state" in acc
                                    and (acc["state"] is None or is_text(acc["state"]))):
            bad("acceptance is a mapping with a state, the state a word")
        qs = doc.get("questions", [])
        if qs is not None and not (isinstance(qs, list) and all(isinstance(q, dict) and is_text(q.get("id")) for q in qs)):
            bad("questions is a list, each with an id")
        elif isinstance(qs, list):
            for q in qs:
                for k in ("answer_ref", "answered_by"):
                    if k in q and q[k] is not None and not is_text(q[k]):
                        bad(f"question {q['id']}: {k} is text, not {q[k]!r}")
    return ok


def check_summary(path, states, rep, decisions=None):
    """G21: the summary says what the engagement state says.

    states is a list of (path, doc): one state file, or both in a combined engagement. The four
    header lines are read in the visible text only (not in a comment or a code block), each once:
    Stages accepted ("none", "1" or "1–N"; in a combined engagement "observability 1–N, SRE
    1–M"), the last stage confirmed in order; Document status, "draft" until acceptance.state is
    accepted, then "accepted by NAME, ROLE on DATE (REF)" with acceptance's by, date and ref;
    Targets and verdicts, "not yet the client's" while any owner answer in either file is still
    provisional (the lead's, or given on an owner's behalf), else "the client's", which a question with no recorded actor leaves
    unconfirmed; Acceptance, the phrase for acceptance.state, read from the observability file.
    In the body a section not yet written is marked "<!-- pending: stage N -->" (or stages N–M,
    with "observability" or "SRE" first in a combined engagement); the mark is an error once
    that stage is confirmed. From ready_for_delivery on, no comment and no placeholder is left.
    Prose is not read.
    """
    where = "summary"
    try:
        with open(path, encoding="utf-8") as f:
            text = f.read()
    except OSError as e:
        rep.error(where, "G21", f"cannot read the summary: {e}")
        return
    if not state_shape(states, rep, where):
        return
    docs = [d for _, d in states]
    obs = [d for d in docs if d.get("assessment", "observability") != "sre"]
    sre = [d for d in docs if d.get("assessment") == "sre"]
    combined = any((d.get("scope") or {}).get("combined") is True for d in docs)
    if len(obs) > 1 or len(sre) > 1:
        rep.error(where, "G21", "give one state file per assessment type")
        return
    if combined and not (obs and sre):
        rep.error(where, "G21", "a combined engagement's summary is read against both state files: "
                                "engagement-state.yml and sre/engagement-state.yml")
        return
    if obs and sre and not all((d.get("scope") or {}).get("combined") is True for d in docs):
        rep.error(where, "G21", "an observability and an SRE state file together are a combined engagement: "
                                "both carry scope.combined: true")
        return
    combined = bool(obs and sre)
    authority = obs[0] if obs else sre[0]
    code = blank(blank(text, FENCE), CODE_SPAN)     # the text with code blocks and spans blanked
    visible = blank(code, COMMENT)                  # and comments
    first = SECTION.search(visible)
    header = visible[:first.start()] if first else visible

    values = {}
    for k in SUMMARY_LABELS:
        found = re.findall(rf"(?m)(?:^ {{0,3}}|(?<=\S) · ){re.escape(k)}:[ \t]*([^·\n]*)", header)
        if not found:
            rep.error(where, "G21", f"the header has no '{k}:' line (templates/report.md)")
            continue
        if len(found) > 1:
            rep.error(where, "G21", f"the header has '{k}:' {len(found)} times; it has one")
            continue
        v = " ".join(found[0].split()).replace("’", "'")
        if not v or "[" in v or "|" in v:
            rep.error(where, "G21", f"'{k}: {v}' is not a value; write the one value that holds")
            continue
        values[k] = v

    v = values.get("Stages accepted")
    if v is not None:
        if combined:
            m = STAGES_TWO.match(v)
            if not m:
                rep.error(where, "G21", f"Stages accepted reads '{v}'; a combined engagement writes "
                                        "'observability 1–N, SRE 1–M' (or none)")
            else:
                for label, said, doc in (("observability", m.group(1), obs[0]), ("SRE", m.group(2), sre[0])):
                    done = confirmed_through(doc)
                    if range_end(said) != done:
                        rep.error(where, "G21", f"Stages accepted reads {label} '{said}', and the {label} state "
                                                f"file has " + (f"stages 1–{done} confirmed" if done else "no stage confirmed"))
        elif not STAGES_ONE.match(v):
            rep.error(where, "G21", f"Stages accepted reads '{v}'; it reads none, 1 or 1–N")
        else:
            done = confirmed_through(authority)
            if range_end(v) != done:
                rep.error(where, "G21", f"Stages accepted reads '{v}', and the state file has "
                                        + (f"stages 1–{done} confirmed" if done else "no stage confirmed"))

    acc = authority.get("acceptance") if isinstance(authority.get("acceptance"), dict) else {}
    state = acc.get("state")
    known_state = state in ACCEPTANCE_PHRASE
    if not known_state:
        rep.error(where, "G21", f"acceptance.state {state!r} is not a state (G18); the summary cannot be read against it")

    v = values.get("Document status")
    if v is not None and known_state:
        if state != "accepted":
            if v.lower() != "draft":
                rep.error(where, "G21", f"Document status reads '{v}'; it reads 'draft' until acceptance.state is "
                                        f"accepted (it is {state or 'unset'})")
        else:
            m = DOC_ACCEPTED.match(v)
            if not m:
                rep.error(where, "G21", f"Document status reads '{v}'; at accepted it reads "
                                        "'accepted by NAME, ROLE on YYYY-MM-DD (REF)'")
            else:
                who, on, ref = m.group(1), m.group(2), m.group(3).strip()
                diff = []
                by = party(acc.get("by")) if is_text(acc.get("by")) else ""
                if not by or (by != party(who) and by not in [party(x) for x in who.split(",")]):
                    diff.append(f"by {acc.get('by')!r}")
                if on != str(acc.get("on")):
                    diff.append(f"on {acc.get('on')}")
                if ref != str(acc.get("decision_ref")):
                    diff.append(f"decision_ref {acc.get('decision_ref')}")
                if diff:
                    rep.error(where, "G21", f"Document status reads '{v}'; acceptance has {', '.join(diff)}")

    v = values.get("Targets and verdicts")
    if v is not None:
        lead, unknown = [], []
        for doc in docs:
            tag = f"{doc.get('assessment', 'observability')} " if combined else ""
            lead += [tag + q for q in outstanding_provisional(doc, decisions)]
            unknown += [tag + q["id"] for q in doc.get("questions") or [] if isinstance(q, dict)
                        and is_text(q.get("id")) and is_text(q.get("answer_ref"))
                        and question_actor(q, decisions) is None]
        if v.lower() not in TARGETS:
            rep.error(where, "G21", f"Targets and verdicts reads '{v}'; it reads one of: {', '.join(TARGETS)}")
        elif lead and v.lower() != TARGETS[1]:
            rep.error(where, "G21", f"Targets and verdicts reads '{v}'; it reads '{TARGETS[1]}' "
                                    f"({', '.join(lead)} still provisional: the lead's, or given on an owner's behalf)")
        elif not lead and unknown and v.lower() == TARGETS[0]:
            rep.error(where, "G21", f"Targets and verdicts reads '{v}', and {', '.join(unknown)} has no recorded "
                                    "actor: record answered_by, or give the decision register (--decisions)")
        elif not lead and not unknown and v.lower() != TARGETS[0]:
            rep.error(where, "G21", f"Targets and verdicts reads '{v}'; it reads '{TARGETS[0]}' "
                                    "(no owner answer is still provisional)")

    v = values.get("Acceptance")
    if v is not None and known_state and v.lower() != ACCEPTANCE_PHRASE[state]:
        rep.error(where, "G21", f"Acceptance reads '{v}'; acceptance.state says '{ACCEPTANCE_PHRASE[state]}'")

    for m in PENDING.finditer(code):
        at = f"line {line_of(text, m.start())}"
        p = PENDING_BODY.match(" ".join(m.group(1).split()))
        if not p:
            rep.error(where, "G21", f"{at}: a pending mark reads 'pending: stage N' or 'pending: stages N–M'")
            continue
        kind, first, last = (p.group(1) or "").lower(), int(p.group(2)), int(p.group(3) or p.group(2))
        if last < first:
            rep.error(where, "G21", f"{at}: a pending range runs upwards, {last}–{first}")
            continue
        if combined and not kind:
            rep.error(where, "G21", f"{at}: in a combined engagement a pending mark names observability or SRE")
            continue
        doc = (sre[0] if kind == "sre" else obs[0]) if combined else authority
        if kind and not combined and kind != authority.get("assessment", "observability"):
            rep.error(where, "G21", f"{at}: the pending mark names {kind}, and the engagement is "
                                    f"{authority.get('assessment', 'observability')}")
            continue
        if first <= confirmed_through(doc):
            rep.error(where, "G21", f"{at}: a section is pending on {kind + ' ' if kind else ''}stage {first}, "
                                    "which is confirmed; write it from the stage")

    if state in ("ready_for_delivery", "accepted"):
        for m in COMMENT.finditer(code):
            rep.error(where, "G21", f"line {line_of(text, m.start())}: a comment or pending mark is left at "
                                    f"{state}; the delivered summary has none")
        refs = {r.strip().lower() for r in REFDEF.findall(visible)}
        for m in BRACKET.finditer(visible):
            inner = " ".join(m.group(1).split())
            if inner.lower() in ("", "x") or inner.startswith("^") or inner.isdigit() \
                    or ID_LIST.match(inner) or inner.lower() in refs:
                continue
            rep.error(where, "G21", f"line {line_of(text, m.start())}: '[{inner[:60]}]' is a placeholder left at {state}")


def check_acceptance(states, rep, decisions=None):
    """G18 for a package: the acceptance record holds, read from the commit's state files.

    The record is the observability file's, or the SRE file's when the SRE assessment is alone. It
    passes G18 as lint reads it. In a combined engagement both files are given, each has its six
    stages confirmed, and from validated on neither has an answer that is still provisional: the
    record's dates that say the other type was checked are not taken in place of that file, and
    the SRE file carries no acceptance of its own. From validated on, every recorded answer in
    either file has a known actor (answered_by, or Decided by in the register): an answer whose
    actor is unknown cannot be told from a provisional one.
    Returns the state ("unset" when there is none), or None when the record does not hold.
    """
    where = "acceptance"
    if not state_shape(states, rep, where, "G18"):
        return None
    docs = [d for _, d in states]
    obs = [d for d in docs if d.get("assessment", "observability") != "sre"]
    sre = [d for d in docs if d.get("assessment") == "sre"]
    combined = any((d.get("scope") or {}).get("combined") is True for d in docs)
    if len(obs) > 1 or len(sre) > 1:
        rep.error(where, "G18", "give one state file per assessment type")
        return None
    if (combined or (obs and sre)) and not (obs and sre and all((d.get("scope") or {}).get("combined") is True
                                                               for d in docs)):
        rep.error(where, "G18", "a combined engagement gives both state files, each with scope.combined: true")
        return None
    authority = obs[0] if obs else sre[0]
    inner = Report("state")
    lint_acceptance(authority, stages_by_number(authority, Report("state")), inner, decisions)
    for e in inner.errors:
        rep.error(where, "G18", e.split(" G18 ", 1)[-1])
    acc = authority.get("acceptance") if isinstance(authority.get("acceptance"), dict) else {}
    state = acc.get("state")
    if obs and sre and sre[0].get("acceptance") is not None:
        rep.error(where, "G18", "the SRE file of a combined engagement carries an acceptance record; "
                                "acceptance is recorded on the observability file only")
    if state in ACCEPTANCE_CLIENT:
        for doc in docs:
            kind = f"{doc.get('assessment', 'observability')} " if obs and sre else ""
            unknown = [q["id"] for q in doc.get("questions") or [] if isinstance(q, dict)
                       and is_text(q.get("id")) and is_text(q.get("answer_ref"))
                       and question_actor(q, decisions) is None]
            if unknown:
                rep.error(where, "G18", f"{state}, and {kind}{', '.join(unknown)} has no recorded actor: "
                                        "record answered_by, or give the decision register")
    if obs and sre:
        for doc in docs:
            kind = doc.get("assessment", "observability")
            done = confirmed_through(doc)
            if state in ACCEPTANCE and done < 6:
                rep.error(where, "G18", f"{state}, and the {kind} file has " +
                          (f"stages 1–{done} confirmed" if done else "no stage confirmed") + ", not six")
            pending = outstanding_provisional(doc, decisions)
            if state in ACCEPTANCE_CLIENT and pending:
                rep.error(where, "G18", f"{state}, and {kind} {pending[0]} is still provisional")
    return None if rep.errors else (state or "unset")


def lint_acceptance(doc, stages, rep, decisions=None):
    """The report's acceptance is its own state. Six confirmed stages do not set it, and
    access granted does not either. Absent is allowed until the stages are all confirmed,
    and then it is a warning (W04), not a closed gate.

    For a combined engagement the observability file is authoritative. The person lints the
    SRE file and records that date; this check does not open the other file.
    """
    if not isinstance(doc, dict):
        return
    kind = doc.get("assessment", "observability")
    scope = doc.get("scope") if isinstance(doc.get("scope"), dict) else {}
    combined = scope.get("combined") is True
    if kind == "sre" and combined:
        if doc.get("acceptance"):
            rep.error("acceptance", "G18",
                      "a combined assessment records acceptance on the observability state file. "
                      "Lint this SRE file, and when all six stages are confirmed record that date as "
                      "acceptance.other_type_checked on the observability file. This file does not carry the state.")
        elif all(n in stages and stages[n].get("status") == "confirmed" for n in STAGES):
            rep.warn("acceptance", "W04",
                     "six stages are confirmed. Record acceptance on the observability state file, not on this one.")
        return
    if "acceptance" not in doc or doc.get("acceptance") is None:
        if all(n in stages and stages[n].get("status") == "confirmed" for n in STAGES):
            rep.warn("acceptance", "W04",
                     "six stages are confirmed and acceptance is unset: confirming the stages does not "
                     "accept the report, and access granted does not either; set acceptance.state")
        return
    acc = doc.get("acceptance")
    if not isinstance(acc, dict):
        rep.error("acceptance", "G18", "acceptance must record the report's state, after the six stages")
        return
    state = acc.get("state")
    if state not in ACCEPTANCE:
        rep.error("acceptance", "G18",
                  f"state must be one of {', '.join(ACCEPTANCE)}, got {state!r}; "
                  "access granted and a confirmed stage are not this state. "
                  "\"not yet technically complete\" is what the report says when this field is absent, not a state.")
        return
    for key in ("by", "decision_ref"):
        if state not in ACCEPTANCE_CLIENT and is_placeholder(acc.get(key)):
            rep.error("acceptance", "G18", f"{key} is still a template placeholder. Record the value. "
                                          "A decision ref is not checked against a numeric pattern.")
    confirmed6 = as_date((stages.get(6) or {}).get("confirmed_on"))
    if not all(n in stages and stages[n].get("status") == "confirmed" for n in STAGES):
        missing = next(n for n in STAGES if stages.get(n, {}).get("status") != "confirmed")
        got = stages.get(missing, {}).get("status", "missing")
        rep.error("acceptance", "G18",
                  f"{state} while stage {missing} is {got}; six confirmed stages are required, "
                  "and confirming them does not set this state")
    on = None
    if state in ACCEPTANCE_CLIENT:
        missing_fields = []
        for key in ("by", "decision_ref"):
            if is_placeholder(acc.get(key)):
                rep.error("acceptance", "G18", f"{key} is still a template placeholder. Record the value. "
                                              "A decision ref is not checked against a numeric pattern.")
            elif not is_text(acc.get(key)):
                missing_fields.append(key)
        if "on" not in acc or acc.get("on") is None:
            missing_fields.insert(0, "on")
        elif as_date(acc.get("on")) is None:
            rep.error("acceptance", "G18", f"on is not a date (YYYY-MM-DD): {acc.get('on')!r}")
        else:
            on = as_date(acc.get("on"))
        if missing_fields:
            rep.error("acceptance", "G18",
                      f"{state} without {', '.join(missing_fields)}: the date, who set it, and the decision-register id")
        pending = outstanding_provisional(doc, decisions)
        if pending:
            rep.error("acceptance", "G18",
                      f"outstanding provisional answer {pending[0]} is still the lead's, or given on an owner's behalf. "
                      f"Supersede it with a new decision ref before {state}. technically_complete may stand while it does. "
                      "A past acting_as_owner mark does not block this state.")
        # validated and accepted are the client's authorization. ready_for_delivery is the lead's
        # record that the package is ready to hand over; the same `by` field means who authorized
        # the first two and who recorded the third.
        if state in ("validated", "accepted") and is_text(acc.get("by")) and is_lead(acc.get("by"), scope):
            rep.error("acceptance", "G18",
                      f"by is the lead. {state} is authorized by the client. "
                      "ready_for_delivery is the record that the package is ready, and the lead may record it.")
    elif "on" in acc and acc.get("on") is not None:
        if as_date(acc.get("on")) is None:
            rep.error("acceptance", "G18", f"on is not a date (YYYY-MM-DD): {acc.get('on')!r}")
        else:
            on = as_date(acc.get("on"))
    if on and confirmed6 and on < confirmed6:
        rep.error("acceptance", "G18", f"on {on} is before stage 6 was confirmed ({confirmed6})")
    if combined:
        checked = acc.get("other_type_checked")
        checked_on = as_date(checked)
        if checked_on is None:
            rep.error("acceptance", "G18",
                      "combined assessment: other_type_checked is the date the other type's state file was linted "
                      "with all six stages confirmed. The check does not open that file.")
        elif confirmed6 and checked_on < confirmed6:
            rep.error("acceptance", "G18",
                      f"other_type_checked {checked_on} is before stage 6 was confirmed ({confirmed6})")
        elif on and checked_on > on:
            rep.error("acceptance", "G18",
                      f"other_type_checked {checked_on} is after acceptance.on ({on})")
        if state in ("validated", "ready_for_delivery", "accepted"):
            provisional_on = as_date(acc.get("other_type_provisional_checked"))
            if provisional_on is None:
                rep.error("acceptance", "G18",
                          "combined assessment: other_type_provisional_checked is the date outstanding provisional "
                          "answers were reconciled on both types. It is not other_type_checked. "
                          "The check does not open the other file.")
            elif on and provisional_on > on:
                rep.error("acceptance", "G18",
                          f"other_type_provisional_checked {provisional_on} is after acceptance.on ({on})")


def gate(doc, n, rep, decisions=None, conflicts=None):
    """Reasons stage n may not start; empty when it may."""
    stages = lint(doc, rep, decisions, conflicts)
    blocked = []
    if n == 1:
        scope = doc.get("scope") or {}
        if not is_text(scope.get("decision_ref")):
            blocked.append("scope not agreed: scope.decision_ref is empty")
        if as_date(scope.get("access_granted_on")) is None:
            blocked.append("read-only access not recorded: scope.access_granted_on is empty")
    else:
        prev = stages.get(n - 1, {})
        if prev.get("status") != "confirmed":
            blocked.append(f"stage {n - 1} ({STAGES[n - 1]}) is {prev.get('status', 'missing')}, not confirmed")
        elif any(not is_text(prev.get(k)) and as_date(prev.get(k)) is None for k in CONFIRMATION):
            blocked.append(f"stage {n - 1} ({STAGES[n - 1]}) is marked confirmed, but its confirmation "
                           f"lacks one of {', '.join(CONFIRMATION)}")
    for q in doc.get("questions") or []:
        if isinstance(q, dict) and isinstance(q.get("blocks"), list) and n in q["blocks"] and not is_text(q.get("answer_ref")):
            blocked.append(f"question {q.get('id')} is open and blocks stage {n}")
    return blocked


def questions_by_id(doc):
    """The first question of each id. Lint rejects a repeated id (G09); this does not merge the copies."""
    out = {}
    for q in doc.get("questions") or [] if isinstance(doc, dict) else []:
        if isinstance(q, dict) and is_text(q.get("id")) and q["id"] not in out:
            out[q["id"]] = q
    return out


def since_answers(old_doc, new_doc, rev, rep, decisions):
    """answered_by stays with its answer_ref. A new decision ref is how it is superseded.

    The legacy exception is the first time answered_by is written for an answer_ref that had
    none. With --decisions that value must be the register's Decided by. Without it, the write
    is the person's reconciliation and is not checked against a register the command did not get.
    """
    for qid, old in questions_by_id(old_doc).items():
        new = questions_by_id(new_doc).get(qid)
        if not isinstance(new, dict):
            continue
        old_ref, new_ref = old.get("answer_ref"), new.get("answer_ref")
        if not is_text(old_ref) or old_ref != new_ref:
            continue
        old_by, new_by = old.get("answered_by"), new.get("answered_by")
        where = f"question {qid}"
        if is_text(old_by):
            if party(old_by) != party(new_by):
                rep.error(where, "G12", f"answered_by rewritten since {rev} while answer_ref is {old_ref}. "
                                      "Supersede it with a new decision ref.")
        elif is_text(new_by) and isinstance(decisions, dict):
            recovered = decisions.get(old_ref)
            if recovered is None or not is_text(recovered) or is_placeholder(recovered):
                rep.error(where, "G17", f"adding answered_by for {old_ref} cannot be checked: the register has no "
                                      "Decided by. Reconcile by hand. The check does not guess an actor.")
            elif party(recovered) != party(new_by):
                rep.error(where, "G12", f"answered_by added since {rev} does not match Decided by on {old_ref}. "
                                      "The migration copies that cell. It does not accept a different actor.")


def since_acceptance(old_doc, new_doc, rev, rep):
    """Acceptance moves one step at a time. A new decision ref reopens or corrects it.

    Deleting the block is not a transition. The new date is not before the previous one.
    """
    old = old_doc.get("acceptance") if isinstance(old_doc, dict) else None
    new = new_doc.get("acceptance") if isinstance(new_doc, dict) else None
    if not isinstance(old, dict) and not isinstance(new, dict):
        return
    if isinstance(old, dict) and not isinstance(new, dict):
        rep.error("acceptance", "G18", f"acceptance removed since {rev}. Reopen by setting an earlier state "
                                      "with a new decision ref, not by deleting it.")
        return
    if not isinstance(new, dict):
        return
    old_state = old.get("state") if isinstance(old, dict) else None
    new_state = new.get("state")
    if new_state not in ACCEPTANCE:
        return
    try:
        oi = -1 if old_state is None else ACCEPTANCE.index(old_state)
    except ValueError:
        return
    ni = ACCEPTANCE.index(new_state)
    old_ref = old.get("decision_ref") if isinstance(old, dict) else None
    new_ref = new.get("decision_ref")
    old_by = old.get("by") if isinstance(old, dict) else None
    ref_changed = is_text(new_ref) and new_ref != old_ref
    old_on = as_date(old.get("on")) if isinstance(old, dict) else None
    new_on = as_date(new.get("on"))
    if old_on and new_on and new_on < old_on:
        rep.error("acceptance", "G18", f"on {new_on} is before the previous acceptance decision ({old_on})")
    if old_on and new_on is None and (ni < oi or (ni == oi and ref_changed)):
        rep.error("acceptance", "G18",
                  f"a dated acceptance cannot be reopened or corrected since {rev} without a date "
                  f"that is not before {old_on}. The first technically complete state may be undated.")
    if (is_text(old_by) and is_text(new.get("by")) and party(old_by) != party(new.get("by")) and not ref_changed):
        rep.error("acceptance", "G18",
                  f"by changed since {rev} on the same decision ref. A different approver is a new decision, "
                  "including on a forward step.")
    if new_state == "accepted" and old_state != "accepted" and isinstance(old, dict) and not ref_changed:
        rep.error("acceptance", "G18",
                  f"accepted since {rev} needs a new decision ref: the sponsor's decision, not the previous state's.")
    if ni == oi + 1:
        return
    if ni == oi:
        if is_text(new_ref) and new_ref != old_ref:
            return
        changed = []
        old_by = old.get("by") if isinstance(old, dict) else None
        if party(old_by) != party(new.get("by")):
            changed.append("by")
        if (old_ref or None) != (new_ref or None) and not (not is_text(old_ref) and not is_text(new_ref)):
            changed.append("decision_ref")
        if old_on != new_on:
            changed.append("on")
        if changed:
            rep.error("acceptance", "G18",
                      f"{new_state} rewritten since {rev} ({', '.join(changed)}) on the same decision ref. "
                      "Correct it with a new decision ref.")
        return
    if ni < oi and is_text(new_ref) and new_ref != old_ref:
        return
    previous = "absent" if oi < 0 else old_state
    if ni > oi + 1:
        rep.error("acceptance", "G18",
                  f"{previous} to {new_state} skips a state since {rev}. Move one step at a time.")
    else:
        rep.error("acceptance", "G18",
                  f"{previous} to {new_state} since {rev} needs a new decision ref. "
                  "The same ref does not reopen or correct the record.")


def since(doc, path, rev, rep, decisions=None):
    """Compare with the file at a git revision: reviews only grow, confirmations stay as written,
    recorded review files stay as they were (G16), and an answer's actor stays with its decision ref."""
    d, name = os.path.split(os.path.abspath(path))
    git = lambda *args: subprocess.run(["git", "-C", d, *args], capture_output=True, text=True)
    try:
        if git("rev-parse", "--verify", "--quiet", f"{rev}^{{commit}}").returncode != 0:
            print(f"stagegate.py: --since {rev}: no such revision, or {path} is not in a git repository", file=sys.stderr)
            sys.exit(2)
        shown = git("show", f"{rev}:./{name}")
    except FileNotFoundError as e:
        print(f"stagegate.py: --since needs git: {e}", file=sys.stderr)
        sys.exit(2)
    if shown.returncode != 0:
        print(f"stagegate.py: {name} did not exist at {rev}. On the first confirmation, pass the commit "
              f"that added it: git log --diff-filter=A --format=%h -- {name}", file=sys.stderr)
        sys.exit(2)
    old_text = shown.stdout
    old_doc = yaml.safe_load(old_text) or {}
    old = stages_by_number(old_doc, Report(f"{path}@{rev}"))
    new = stages_by_number(doc, Report(path))
    for n, o in sorted(old.items()):
        s = new.get(n, {})
        old_r, new_r = o.get("reviews") or [], s.get("reviews") or []
        if new_r[:len(old_r)] != old_r:
            rep.error(f"stage {n}", "G11", f"reviews changed since {rev}: a review is appended, never edited or removed")
        for k in DRAFTED[:2]:
            if k in o and s.get(k) != o.get(k):
                rep.error(f"stage {n}", "G20", f"{k} changed since {rev}: a stage keeps the {k} that first drafted it; "
                                               "a later round on another one leaves it and sets mixed_harness: true")
        if o.get("mixed_harness") is True and s.get("mixed_harness") is not True:
            rep.error(f"stage {n}", "G20", f"mixed_harness removed since {rev}")
        if o.get("status") == "confirmed" and s.get("status") == "confirmed":
            changed = [k for k in CONFIRMATION + CONFIRMATION_OPTIONAL + OWNER_MARK + DRAFTED if o.get(k) != s.get(k)]
            if changed:
                rep.error(f"stage {n}", "G12", f"confirmation rewritten since {rev}: {', '.join(changed)}")
    since_answers(old_doc, doc, rev, rep, decisions)
    since_acceptance(old_doc, doc, rev, rep)
    recorded_reviews(old, d, rev, rep)


def recorded_reviews(old, d, rev, rep):
    """G16: a review file the state named at REV is, byte for byte, what it was at REV.

    The path is read beside the state file, or one folder up (sre/ inside a report), as
    harness-metrics.py reads it. A file named at REV that git cannot show at REV is an error, never
    taken for a new review: the record it should hold cannot be compared."""
    seen = set()
    for n, o in sorted(old.items()):
        for r in o.get("reviews") or []:
            rel = r.get("file") if isinstance(r, dict) else None
            if not is_text(rel) or rel in seen:
                continue
            seen.add(rel)
            where = f"stage {n} review {rel}"
            if os.path.isabs(rel):
                rep.error(where, "G16", "a review file is named relative to the state file")
                continue
            for cand in (rel, os.path.join("..", rel)):
                shown = subprocess.run(["git", "-C", d, "show", f"{rev}:./{cand}"], capture_output=True)
                if shown.returncode == 0:
                    break
            else:
                rep.error(where, "G16", f"named at {rev}, but git cannot show it at {rev}: commit review "
                          "files with the state file that names them; a recorded review cannot be checked")
                continue
            try:
                with open(os.path.join(d, cand), "rb") as f:
                    now = f.read()
            except OSError:
                rep.error(where, "G16", f"recorded at {rev} and since deleted: a recorded review is kept")
                continue
            if now != shown.stdout:
                rep.error(where, "G16", f"recorded at {rev} and since edited: a later change goes in a new "
                          f"round's file (git diff {rev} -- {cand})")


def load(path):
    try:
        with open(path) as f:
            return yaml.safe_load(f) or {}
    except (OSError, yaml.YAMLError) as e:
        print(f"stagegate.py: cannot read {path}: {e}", file=sys.stderr)
        sys.exit(2)


def main():
    ap = argparse.ArgumentParser(description="Check an engagement state file.")
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("check", help="may stage N start?")
    c.add_argument("state")
    c.add_argument("stage", type=int, choices=sorted(STAGES))
    c.add_argument("--decisions", metavar="FILE",
                   help="decision register; Decided by supplies a missing answered_by")
    li = sub.add_parser("lint", help="check the state file")
    li.add_argument("state")
    li.add_argument("--since", metavar="REV", help="also compare with the file at this git revision")
    li.add_argument("--decisions", metavar="FILE",
                    help="decision register; Decided by supplies a missing answered_by")
    ac = sub.add_parser("acceptance", help="does the acceptance record hold? (G18, for a package)")
    ac.add_argument("state", nargs="+", help="the state file; in a combined engagement both")
    ac.add_argument("--decisions", metavar="FILE",
                    help="decision register; Decided by supplies a missing answered_by")
    su = sub.add_parser("summary", help="does summary.md say what the state says? (G21)")
    su.add_argument("summary")
    su.add_argument("state", nargs="+", help="the state file; in a combined engagement both")
    su.add_argument("--decisions", metavar="FILE",
                    help="decision register; Decided by supplies a missing answered_by")
    a = ap.parse_args()

    if a.cmd == "acceptance":
        rep = Report(", ".join(a.state))
        decisions, _ = load_decisions(a.decisions) if a.decisions else (None, None)
        state = check_acceptance([(p, load(p)) for p in a.state], rep, decisions)
        for line in rep.errors:
            print(line, file=sys.stderr)
        if rep.errors or state is None:
            return 1
        print(f"acceptance ok: {state}")
        return 0

    if a.cmd == "summary":
        try:
            with open(a.summary, encoding="utf-8") as f:
                f.read()
        except (OSError, UnicodeError) as e:
            print(f"stagegate.py: cannot read {a.summary}: {e}", file=sys.stderr)
            return 2
        rep = Report(a.summary)
        decisions, _ = load_decisions(a.decisions) if a.decisions else (None, None)
        check_summary(a.summary, [(p, load(p)) for p in a.state], rep, decisions)
        for line in rep.errors:
            print(line, file=sys.stderr)
        if rep.errors:
            return 1
        print(f"G21 ok: {a.summary} says what {', '.join(a.state)} says")
        return 0

    doc = load(a.state)
    rep = Report(a.state)
    decisions, conflicts = load_decisions(a.decisions) if a.decisions else (None, None)
    if a.cmd == "check":
        blocked = gate(doc, a.stage, rep, decisions, conflicts)
        for line in rep.errors + rep.warnings:
            print(line, file=sys.stderr)
        if blocked or rep.errors:
            for b in blocked:
                print(f"stage {a.stage} blocked: {b}")
            if rep.errors and not blocked:
                print(f"stage {a.stage} blocked: the state file has errors")
            return 1
        print(f"stage {a.stage} ({STAGES[a.stage]}) may start")
        return 0

    lint(doc, rep, decisions, conflicts)
    if a.since:
        since(doc, a.state, a.since, rep, decisions)
    for line in rep.errors + rep.warnings:
        print(line, file=sys.stderr)
    return 1 if rep.errors else 0


if __name__ == "__main__":
    sys.exit(main())
