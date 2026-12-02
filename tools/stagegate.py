#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check an engagement state file: may a stage start, and is the file itself sound.

    tools/stagegate.py check engagement-state.yml N [--decisions FILE]
    tools/stagegate.py lint engagement-state.yml [--since REV] [--decisions FILE]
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
RECHECK = ("done", "not_done")  # optional: the sample re-check by another path
ASSESSMENTS = ("observability", "sre")  # absent: observability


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
    """True when v is the lead: the role, or the same name as scope.lead.

    A scope.lead still in square brackets is unfilled and matches nobody. The lead
    confirming a stage as lead is a separate mark (acting_as_owner), not this.
    """
    name = party(v)
    if not name:
        return False
    if name in LEAD_ROLES:
        return True
    named = party(scope.get("lead") if isinstance(scope, dict) else None)
    if not named or (named.startswith("[") and named.endswith("]")):
        return False
    return name == named


def as_date(v):
    if isinstance(v, datetime.date):
        return v
    if isinstance(v, str):
        try:
            return datetime.date.fromisoformat(v.strip())
        except ValueError:
            return None
    return None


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
        if n not in STAGES:
            rep.error(f"stages[{i}]", "G02", f"number must be 1–6, got {n!r}")
            continue
        if n in out:
            rep.error(f"stage {n}", "G03", "listed twice")
            continue
        out[n] = s
    for n in STAGES:
        if n not in out:
            rep.error(f"stage {n}", "G02", "missing; list every stage, not_started if it has not begun")
    return out


def load_decisions(path):
    """Map each decision id to its Decided by cell.

    The register is a Markdown table with those headers. A missing row is absent from the map.
    An empty cell is stored as "". The check does not invent an actor for either.
    """
    try:
        with open(path, encoding="utf-8") as f:
            text = f.read()
    except OSError as e:
        print(f"stagegate.py: cannot read decisions {path}: {e}", file=sys.stderr)
        sys.exit(2)
    decided = None
    id_col = 0
    out = {}
    for line in text.splitlines():
        if not line.startswith("|"):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if not cells or set("".join(cells)) <= set("-: "):
            continue
        low = [c.lower() for c in cells]
        if "decided by" in low:
            decided = low.index("decided by")
            id_col = low.index("id") if "id" in low else 0
            continue
        if decided is None:
            continue
        ident = cells[id_col].strip("`") if id_col < len(cells) else ""
        if not ident or ident.lower() == "id":
            continue
        who = cells[decided].strip() if decided < len(cells) else ""
        out[ident] = who
    if decided is None:
        print(f"stagegate.py: {path} has no Decided by column", file=sys.stderr)
        sys.exit(2)
    return out


def lint(doc, rep, decisions=None):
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
                rep.warn(where, "W03", "confirmed by the lead acting as owner: not the client's confirmation; "
                                      "the report states that targets and verdicts are not yet the client's")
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

    for i, q in enumerate(doc.get("questions") or [] if isinstance(doc, dict) else []):
        where = f"question {q.get('id', i + 1) if isinstance(q, dict) else i + 1}"
        if not isinstance(q, dict) or not is_text(q.get("id")) or not is_text(q.get("question")):
            rep.error(where, "G09", "a question needs id and question")
            continue
        blocks = q.get("blocks", [])
        if not isinstance(blocks, list) or any(b not in STAGES for b in blocks):
            rep.error(where, "G09", f"blocks must list stage numbers 1–6, got {blocks!r}")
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
                if decisions is None:
                    rep.error(where, "G17", "answered (answer_ref set) without answered_by. Resume an existing "
                                          "engagement with --decisions DECISIONS.md, which reads that row's Decided by, "
                                          "or reconcile by hand and set answered_by. The check does not guess an actor.")
                elif recovered is None or not is_text(recovered) or is_placeholder(recovered):
                    rep.error(where, "G17", f"answered_by is absent and {ref} has no Decided by to recover. "
                                          "Reconcile by hand and set answered_by. The check does not guess an actor.")
                elif is_lead(recovered, scope):
                    rep.warn(where, "W03", "answered by the lead (Decided by on the register; answered_by is not in "
                                          "the state file yet), acting as owner: not the client's answer; "
                                          "the report states that targets and verdicts are not yet the client's")
            elif is_lead(actor, scope):
                rep.warn(where, "W03", "answered by the lead, acting as owner: not the client's answer; "
                                      "the report states that targets and verdicts are not yet the client's")
        elif "answered_by" in q:
            rep.error(where, "G17", "answered_by set while the question is open; remove it, or record the answer")
        for b in blocks if isinstance(blocks, list) else []:
            if b in stages and stages[b].get("status") == "confirmed" and not is_text(q.get("answer_ref")):
                rep.error(where, "G10", f"still open, but stage {b}, which it blocks, is confirmed")
    return stages


def gate(doc, n, rep, decisions=None):
    """Reasons stage n may not start; empty when it may."""
    stages = lint(doc, rep, decisions)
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
        if isinstance(q, dict) and n in (q.get("blocks") or []) and not is_text(q.get("answer_ref")):
            blocked.append(f"question {q.get('id')} is open and blocks stage {n}")
    return blocked


def questions_by_id(doc):
    out = {}
    for q in doc.get("questions") or [] if isinstance(doc, dict) else []:
        if isinstance(q, dict) and is_text(q.get("id")):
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
        if o.get("status") == "confirmed" and s.get("status") == "confirmed":
            changed = [k for k in CONFIRMATION + CONFIRMATION_OPTIONAL + OWNER_MARK if o.get(k) != s.get(k)]
            if changed:
                rep.error(f"stage {n}", "G12", f"confirmation rewritten since {rev}: {', '.join(changed)}")
    since_answers(old_doc, doc, rev, rep, decisions)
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
    a = ap.parse_args()

    doc = load(a.state)
    rep = Report(a.state)
    decisions = load_decisions(a.decisions) if a.decisions else None
    if a.cmd == "check":
        blocked = gate(doc, a.stage, rep, decisions)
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

    lint(doc, rep, decisions)
    if a.since:
        since(doc, a.state, a.since, rep, decisions)
    for line in rep.errors + rep.warnings:
        print(line, file=sys.stderr)
    return 1 if rep.errors else 0


if __name__ == "__main__":
    sys.exit(main())
