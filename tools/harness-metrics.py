#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Compute the harness measures of one engagement from the records it already keeps.

    tools/harness-metrics.py ENGAGEMENT-STATE.yml [--findings DIR] [--decisions FILE] [--json]
    tools/harness-metrics.py STATE.yml STATE.yml ... [--json]     compare engagements by harness version

Reads, and never writes:
  - the engagement state file (engagement-state.yml, or sre/engagement-state.yml): review
    blocks with review_hours and prepared, confirmations with rework_hours, each stage's
    harness and agent;
  - the review files the review blocks name: the "Finding outcomes" table (stage 4), the
    "Re-checks" table (any stage) and the optional "Second reading" table (stage 4);
  - findings/F-NNN.md: the verdict, from the Status cell of the finding's first table;
  - progress/stage-N.md beside the state file: its rounds, waits, active-time lines and
    harness notes (a log without round lines is one span, first to last time).
  - verified Replay ledgers and reports for a single engagement, when present.

Exit: 0 measured (some values may be "not measured"), 1 a record or Replay verification fails
(the measures are still printed), 2 usage or parse error. Rules and definitions:
tools/harness-metrics.md; the measures: method/agent-harness.md, "Measuring the harness".
"""
import argparse
import datetime
import json
import math
import os
import re
import subprocess
import sys

try:
    import yaml
except ImportError:
    print("harness-metrics.py: PyYAML is required (pip install pyyaml)", file=sys.stderr)
    sys.exit(2)

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import replay_metrics  # noqa: E402
from recordcheck import finding_model  # noqa: E402
from parties import LEAD_ROLES, lead_names, normalize, parts_of, validate_scope  # noqa: E402  (shared with stagegate.py)

STAGES = {1: "Inventory", 2: "Target model", 3: "Gap", 4: "Findings", 5: "Maturity", 6: "Recommendations"}
LABELS = ("unchanged", "bounded", "new_input", "corrected", "severity_changed", "split_merge")
STRICT_OUT = {"bounded", "new_input", "corrected", "severity_changed"}  # any of them: not unchanged
LENIENT_OUT = {"corrected", "severity_changed"}
VERDICTS = ("confirmed", "disputed", "refuted", "inconclusive", "resolved")
PENDING = "assumption"
RECHECK = {"reproduced": True, "not reproduced": False}
FLAGS = ("pass", "needs_revision", "needs_human_review")  # second reading (tools/agent/review-findings.md)
REVIEWER = ("open", "acted", "agreed_no_change", "disagreed")
FID = re.compile(r"^F-\d{2,4}$")
EID = re.compile(r"^E-\d{2,4}$")
# Who reviewed a finding (method/agent-harness.md, "Measuring the harness"). The target is read on
# an engagement from the weakest class that reviewed its findings, independent being the strongest;
# an unrecorded review leaves it unread. The class read is always reported with the share.
CLASSES = ("independent", "self", "assisted", "unrecorded")
READ_ORDER = ("independent", "self", "assisted")  # strongest first
HARNESS = re.compile(r"^v?\d+\.\d+\.\d+(\+[0-9A-Za-z.-]+)?$")  # as in stagegate.py


def party(v):
    return normalize(v)


def is_placeholder(v):
    t = party(v)
    return t.startswith("[") and t.endswith("]")


def lead_name(scope):
    """scope.lead when it holds a name; None when absent or still a placeholder."""
    named = party(scope.get("lead") if isinstance(scope, dict) else None)
    return named if named and not is_placeholder(named) else None


def is_lead_reviewer(by, scope):
    """by is the lead, as stagegate.py reads it (parties.py): a lead name (scope.lead or
    scope.former_leads) as a whole, or one part, split at commas and brackets, that is a lead
    role or a lead name."""
    named = lead_names(scope)
    return by in named or any(x in LEAD_ROLES or x in named for x in parts_of(by))


def review_class(r, scope, broken=False):
    """independent: prepared by a person alone, scope.lead names the lead, and by is neither a lead
    role nor that name. self: by is the lead. assisted: a person with an assistant the review names.
    unrecorded: anything else, including a lead whose name is not recorded, since then the lead
    cannot be told from another reviewer. Conservative: doubt is never independent."""
    p, by, a = r.get("prepared"), party(r.get("by")), r.get("assistant")
    if p == "person_with_assistant":
        return "assisted" if isinstance(a, str) and a.strip() and not is_placeholder(a) else "unrecorded"
    if p != "person" or "assistant" in r or not by or is_placeholder(by):
        return "unrecorded"
    if broken or validate_scope(scope):
        return "unrecorded"  # the lead's names cannot be read (H10): doubt is never independent
    lead = lead_name(scope)
    if is_lead_reviewer(by, scope):
        return "self"
    return "independent" if lead else "unrecorded"


def check_review(r, where, rep):
    """H08: the review's prepared and assistant as stagegate G19 reads them."""
    if "prepared" not in r and "assistant" not in r:
        return
    p, a = r.get("prepared"), r.get("assistant")
    ok_a = isinstance(a, str) and a.strip() and not is_placeholder(a)
    if p not in ("person", "person_with_assistant") or (p == "person") == ("assistant" in r) or \
            (p == "person_with_assistant" and not ok_a):
        rep.error(where, "H08", f"prepared is person, or person_with_assistant with the assistant named; "
                                f"got prepared {p!r}, assistant {a!r}")


def check_drafted(s, where, rep):
    """H09: harness and agent as stagegate G20 reads them, both or neither."""
    h, a = s.get("harness"), s.get("agent")
    if h is None and a is None:
        return
    if not (isinstance(h, str) and HARNESS.match(h.strip())) or not (isinstance(a, str) and a.strip()) \
            or is_placeholder(a) or ("mixed_harness" in s and s.get("mixed_harness") is not True):
        rep.error(where, "H09", f"harness is a kit version and agent names the tool and model, both set; "
                                f"got harness {h!r}, agent {a!r}")


def norm_harness(h):
    return h.strip()[1:] if isinstance(h, str) and h.strip().startswith("v") else (h.strip() if isinstance(h, str) else h)


def read_class(present):
    """The class the target is read from: the weakest of the classes present, or None when a
    finding's review is unrecorded or nothing was reviewed."""
    if not present or "unrecorded" in present:
        return None
    return max(present, key=READ_ORDER.index)


def finding_class(classes):
    """A finding is independent only when every round that recorded an outcome for it was."""
    for c in ("assisted", "self", "unrecorded"):
        if c in classes:
            return c
    return "independent" if classes else "unrecorded"


class Report:
    def __init__(self):
        self.errors = []
        self.warnings = []

    def error(self, where, rule, msg):
        self.errors.append(f"{where}: {rule} {msg}")

    def warn(self, where, rule, msg):
        self.warnings.append(f"{where}: {rule} warning: {msg}")


def is_hours(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v) and v >= 0


def cells(line):
    """The cells of a Markdown table row, stripped; None for a line that is not a row."""
    s = line.strip()
    if not (s.startswith("|") and s.endswith("|")):
        return None
    return [c.strip().strip("`").strip() for c in s[1:-1].split("|")]


def tables(path):
    """Yield (header cells, [(line number, row cells)]) for each table in a Markdown file."""
    with open(path, encoding="utf-8") as f:
        lines = f.read().splitlines()
    i, fence = 0, False
    while i < len(lines):
        if lines[i].lstrip().startswith("```"):
            fence = not fence
        head = None if fence else cells(lines[i])
        sep = cells(lines[i + 1]) if head and i + 1 < len(lines) else None
        if head and sep and all(re.fullmatch(r":?-{3,}:?", c) for c in sep):
            rows, j = [], i + 2
            while j < len(lines) and cells(lines[j]) is not None:
                rows.append((j + 1, cells(lines[j])))
                j += 1
            yield [h.lower() for h in head], rows
            i = j
            continue
        i += 1


def column(head, *names):
    for k, h in enumerate(head):
        if any(h.startswith(n) for n in names):
            return k
    return None


def read_outcomes(path, rep, found):
    """Outcome labels per finding from the review file's "Finding outcomes" table."""
    for head, rows in tables(path):
        f, o = column(head, "finding"), column(head, "outcome")
        if f is None or o is None:
            continue
        for ln, row in rows:
            where = f"{path}:{ln}"
            fid = row[f] if f < len(row) else ""
            if not FID.match(fid):
                rep.error(where, "H01", f"an outcome row names one finding id (F-NNN), got {fid!r}")
                continue
            labels = [x.strip() for x in (row[o] if o < len(row) else "").split(",") if x.strip()]
            unknown = [x for x in labels if x not in LABELS]
            if not labels or unknown:
                rep.error(where, "H02", f"{fid}: outcome must be one or more of {', '.join(LABELS)}; got "
                                        f"{', '.join(unknown) or 'nothing'}")
                continue
            if "unchanged" in labels and len(set(labels)) > 1:
                rep.error(where, "H03", f"{fid}: unchanged cannot stand with {', '.join(x for x in labels if x != 'unchanged')}")
                continue
            found.setdefault(fid, set()).update(labels)


def read_rechecks(path, rep, out):
    """Selected re-checks from the review file's "Re-checks" table: (E-id, reproduced?)."""
    for head, rows in tables(path):
        e, r = column(head, "evidence", "check"), column(head, "result")
        if e is None or r is None or column(head, "finding") is not None:
            continue
        for ln, row in rows:
            eid, res = (row[e] if e < len(row) else ""), (row[r] if r < len(row) else "").lower()
            if not EID.match(eid) or res not in RECHECK:
                rep.error(f"{path}:{ln}", "H04", f"a re-check row is an E- id and reproduced or not reproduced; got {eid!r}, {res!r}")
                continue
            out.append((eid, RECHECK[res]))


def read_second_reading(path, rep, out):
    """Rows of the optional second reading: (finding, flag, reviewer's disposition)."""
    for head, rows in tables(path):
        f, fl, rv = column(head, "finding"), column(head, "flag"), column(head, "reviewer")
        if None in (f, fl, rv):
            continue
        for ln, row in rows:
            get = lambda k: row[k].lower() if k < len(row) else ""
            if not FID.match(row[f] if f < len(row) else "") or get(fl) not in FLAGS or get(rv) not in REVIEWER:
                rep.error(f"{path}:{ln}", "H07", f"a second-reading row is a finding id, a flag ({', '.join(FLAGS)}) "
                                                f"and the reviewer's disposition ({', '.join(REVIEWER)})")
                continue
            out.append((row[f], get(fl), get(rv)))


def read_verdict(path):
    """The Status cell of the finding's status table (the first table with a Status column),
    lower case; None if there is none."""
    for head, rows in tables(path):
        s = column(head, "status")
        if s is not None and rows:
            return rows[0][1][s].split("(")[0].strip().lower() if s < len(rows[0][1]) else None
    return None


def read_model(path):
    with open(path, encoding="utf-8") as f:
        m = finding_model(f.read())
    return m.group(1).lower() if m else None


CLOCK = re.compile(r"^(\d{2}):(\d{2})\s+(.*)$")
DATE = re.compile(r"^(\d{4}-\d{2}-\d{2})\s*$")
DASH = r"\s+[—–-]+\s+"
ROUND = re.compile(r"^round\s+(\d+)" + DASH + r"(started|resumed)\b")
ROUND_WORD = re.compile(r"^round\b")  # reserved: a line starting with it opens a round, well formed or not
CLOCKISH = re.compile(r"^\s*\d{1,2}\s*[:.h]\s*\d{1,2}\b")  # looks like a clock line
WAITING = re.compile(r"^waiting" + DASH + r"\S")
RESUMED = re.compile(r"^resumed\b")
ACTIVE = re.compile(r"^active" + DASH + r"(\d+)\s*min\b")
OPENING = re.compile(r"^(plan|gate)" + DASH)
NOTE = re.compile(r"^harness note\b")
NO_TIME = {"form": None, "rounds": None, "elapsed": None, "active": None, "active_rounds": None,
           "waiting_for_person": None, "between_rounds": None, "calendar": None, "waiting_open": False,
           "attribution_uncertain": False}


def minutes(a, b):
    return int((b - a).total_seconds() // 60)


def read_log(path, where, rep):
    """The clock lines of a progress log as (time, day, text, line number), and whether one could
    not be read. A YYYY-MM-DD line sets the day of the lines after it."""
    day, lines, bad = None, [], False
    with open(path, encoding="utf-8") as f:
        for no, raw in enumerate(f, 1):
            raw = raw.rstrip("\n")
            m = DATE.match(raw)
            if m:
                try:
                    day = datetime.date.fromisoformat(m.group(1))
                except ValueError:
                    rep.warn(where, "HW03", f"line {no}: {m.group(1)} is not a date; agent time not measured")
                    bad = True
                continue
            m = CLOCK.match(raw)
            if m:
                d = day or datetime.date(2000, 1, 1)
                try:
                    ts = datetime.datetime(d.year, d.month, d.day, int(m.group(1)), int(m.group(2)))
                except ValueError:
                    rep.warn(where, "HW03", f"line {no}: {m.group(1)}:{m.group(2)} is not a time; agent time not measured")
                    bad = True
                    continue
                lines.append((ts, d, m.group(3).strip(), no))
            elif CLOCKISH.match(raw):
                rep.warn(where, "HW03", f"line {no}: {raw.strip()[:20]!r} is not an HH:MM time; agent time not measured")
                bad = True
    return lines, bad


def agent_time(path, where, rep):
    """The agent's time in a progress log, read by the rules in harness-metrics.md, "Agent time".

    A round line (`round N — started|resumed`) opens a round, which runs to its last line other
    than an `active` line. Lines are never moved across a round line; only plan and gate lines
    that open the log, on the round 1 line's day, join round 1 (HW01). Other lines before the
    first round line are an unmarked span (HW05). A log without round lines is one round, the
    single span from its first to its last clock line. None if there is no log."""
    if not os.path.isfile(path):
        return None
    lines, bad = read_log(path, where, rep)
    out = dict(NO_TIME, harness_notes=sum(1 for ln in lines if NOTE.match(ln[2])))
    if len(lines) < 2:
        return out  # one line or none: no time is established
    for a, b in zip(lines, lines[1:]):
        if b[0] < a[0]:
            rep.warn(where, "HW04", f"line {b[3]} ({b[0]:%H:%M}) is earlier than line {a[3]} ({a[0]:%H:%M}): "
                                    "a date line missing or a time wrong; agent time not measured")
            bad = True
            break
    markers = [i for i, ln in enumerate(lines) if ROUND_WORD.match(ln[2])]
    if not markers:
        el = None if bad else minutes(lines[0][0], lines[-1][0])
        return dict(out, form="single span", rounds=1, elapsed=el, calendar=el)
    if bad:
        return dict(out, form="rounds")
    first, m1 = markers[0], ROUND.match(lines[markers[0]][2])
    prefix, segs, unmarked = lines[:first], [], False
    if prefix:
        if (all(OPENING.match(ln[2]) for ln in prefix) and all(ln[1] == lines[first][1] for ln in prefix)
                and m1 and m1.group(1) == "1" and m1.group(2) == "started"):
            rep.warn(where, "HW01", f"line {lines[first][3]}: the round 1 line follows the log's plan or gate "
                                    "line(s); round 1 starts at the first of them")
        else:
            unmarked = True
            rep.warn(where, "HW05", f"{len(prefix)} line(s) before the first round line (line {lines[first][3]}): "
                                    "measured as an unmarked span; its waits and active time not measured")
            segs.append((prefix, False))
            prefix = []
    bounds = markers + [len(lines)]
    for k, (a, b) in enumerate(zip(bounds, bounds[1:])):
        segs.append(((prefix if k == 0 else []) + lines[a:b], True))
    for k, i in enumerate(markers):
        m = ROUND.match(lines[i][2])
        want = k + 1 + unmarked
        verb = "started" if want == 1 else "resumed"
        if not m:
            out["attribution_uncertain"] = True
            rep.warn(where, "HW02", f"line {lines[i][3]}: {lines[i][2][:40]!r} is not a round line by the grammar "
                                    f"(round N — started|resumed); read as opening round {want}, attribution uncertain")
        elif int(m.group(1)) != want or m.group(2) != verb:
            rep.warn(where, "HW02", f"line {lines[i][3]}: round {m.group(1)} — {m.group(2)}, where round {want} — "
                                    f"{verb} is expected; measured as the log's round {want}")
        if k and OPENING.match(lines[i - 1][2]):
            out["attribution_uncertain"] = True
            rep.warn(where, "HW01", f"line {lines[i - 1][3]}: a plan or gate line just before the round {want} "
                                    f"line is counted in round {want - 1}, where it is written; attribution uncertain")
    rounds = []
    for n, (seg, marked) in enumerate(segs, 1):
        act = [ln for ln in seg if not ACTIVE.match(ln[2])] or seg
        start, end = act[0][0], act[-1][0]
        el, inside, active, wait_from = minutes(start, end), 0, None, None
        for ts, _, body, _ in act:
            if NOTE.match(body):
                continue  # a note during a wait does not end it
            if WAITING.match(body):
                wait_from = wait_from or ts
            elif wait_from is not None:  # `resumed`, or any other line of work
                inside += minutes(wait_from, ts)
                wait_from = None
        if wait_from is not None:  # still waiting at the round's last line
            inside += minutes(wait_from, end)
            if n == len(segs):
                out["waiting_open"] = True
        given = [int(ACTIVE.match(ln[2]).group(1)) for ln in seg if ACTIVE.match(ln[2])]
        if marked and len(given) == 1 and given[0] + inside <= el:
            active = given[0]
        elif len(given) > 1:
            rep.warn(where, "HW06", f"round {n} has {len(given)} active lines, one is read; its active time not measured")
        elif given and marked:
            rep.warn(where, "HW06", f"round {n}: active {given[0]} min and waiting for a person {inside} min are "
                                    f"more than its elapsed {el} min; its active time not measured")
        rounds.append({"start": start, "end": end, "elapsed": el,
                       "inside": inside if marked else None, "active": active})
    measured = [r["active"] for r in rounds if r["active"] is not None]
    elapsed = sum(r["elapsed"] for r in rounds)
    between = sum(minutes(a["end"], b["start"]) for a, b in zip(rounds, rounds[1:]))
    return dict(out, form="unmarked span and rounds" if unmarked else "rounds", rounds=len(rounds),
                elapsed=elapsed, between_rounds=between, calendar=elapsed + between,
                waiting_for_person=None if unmarked else sum(r["inside"] for r in rounds),
                active=sum(measured) if len(measured) == len(rounds) else None, active_rounds=len(measured))


def revision(paths):
    """The git commit the inputs were read at, and whether any input differs from it."""
    d = os.path.dirname(os.path.abspath(paths[0]))
    try:
        head = subprocess.run(["git", "-C", d, "rev-parse", "--short", "HEAD"], capture_output=True, text=True)
        if head.returncode != 0:
            return "not under git"
        dirty = subprocess.run(["git", "-C", d, "status", "--porcelain", "--", *[os.path.abspath(p) for p in paths]],
                               capture_output=True, text=True).stdout.strip()
    except FileNotFoundError:
        return "not under git"
    return head.stdout.strip() + (" with uncommitted changes" if dirty else "")


def locate(base, rel):
    """A path a record names: beside the state file, or one folder up (sre/ inside a report)."""
    for root in (base, os.path.dirname(base)):
        p = os.path.join(root, rel)
        if os.path.exists(p):
            return p
    return None


def measure(state_path, findings_dir=None):
    rep = Report()
    try:
        with open(state_path, encoding="utf-8") as f:
            doc = yaml.safe_load(f) or {}
    except (OSError, yaml.YAMLError) as e:
        print(f"harness-metrics.py: cannot read {state_path}: {e}", file=sys.stderr)
        sys.exit(2)
    base = os.path.dirname(os.path.abspath(state_path))
    kind = doc.get("assessment", "observability")
    inputs = [state_path]
    scope_problems = validate_scope(doc.get("scope"))  # the value as written: a malformed container too
    scope = doc.get("scope") if isinstance(doc.get("scope"), dict) else {}
    for msg in scope_problems:
        rep.error("scope", "H10", msg + "; reviews a person prepared are read as unrecorded, and the target "
                                        "is not read, until it is fixed")
    outcomes, stages, second = {}, [], []
    touched, rounds = {}, []  # finding -> classes of the rounds that recorded it; stage 4 rounds

    for s in sorted((x for x in doc.get("stages") or [] if isinstance(x, dict) and x.get("number") in STAGES),
                    key=lambda x: x["number"]):
        n = s["number"]
        reviews = [r for r in s.get("reviews") or [] if isinstance(r, dict)]
        hours = [r.get("review_hours") for r in reviews if "review_hours" in r]
        bad = [h for h in hours if not is_hours(h)]
        if bad:
            rep.error(f"{state_path}: stage {n}", "H05", f"review_hours must be hours, 0 or more; got {bad[0]!r}")
        rework = s.get("rework_hours")
        if "rework_hours" in s and not is_hours(rework):
            rep.error(f"{state_path}: stage {n}", "H05", f"rework_hours must be hours, 0 or more; got {rework!r}")
            rework = None
        check_drafted(s, f"{state_path}: stage {n}", rep)
        for j, r in enumerate(reviews):
            check_review(r, f"{state_path}: stage {n} review {j + 1}", rep)
        rechecks = []
        for r in reviews:
            p = locate(base, str(r.get("file", "")))
            if p is None:
                rep.error(f"{state_path}: stage {n}", "H06", f"review file not found: {r.get('file')!r}")
                continue
            inputs.append(p)
            read_rechecks(p, rep, rechecks)
            if n == 4:
                mine = {}
                read_outcomes(p, rep, mine)
                cls = review_class(r, scope, bool(scope_problems))
                for fid, labels in mine.items():
                    outcomes.setdefault(fid, set()).update(labels)
                    touched.setdefault(fid, set()).add(cls)
                h = r.get("review_hours")
                rounds.append({"class": cls, "hours": h if is_hours(h) else None, "findings": set(mine)})
                read_second_reading(p, rep, second)
        good = [h for h in hours if is_hours(h)]
        log = os.path.join(base, "progress", f"stage-{n}.md")
        if os.path.isfile(log):
            inputs.append(log)
        at = agent_time(log, f"{state_path}: stage {n} progress log", rep) or {}
        stages.append({
            "stage": n,
            "name": STAGES[n],
            "status": s.get("status"),
            "harness": norm_harness(s.get("harness")),
            "agent": s.get("agent"),
            "mixed_harness": s.get("mixed_harness") is True,
            "reviews": len(reviews),
            "reviews_measured": len(good),
            "review_hours": sum(good) if reviews and len(good) == len(reviews) else None,
            "review_hours_partial": sum(good) if good and len(good) < len(reviews) else None,
            "rework_hours": rework if s.get("status") == "confirmed" and "rework_hours" in s else None,
            "agent_minutes": at.get("elapsed"),
            "agent_time_form": at.get("form"),
            "agent_rounds": at.get("rounds"),
            "agent_active_minutes": at.get("active"),
            "agent_active_rounds": at.get("active_rounds"),
            "waiting_for_person_minutes": at.get("waiting_for_person"),
            "between_rounds_minutes": at.get("between_rounds"),
            "calendar_minutes": at.get("calendar"),
            "waiting_open": at.get("waiting_open"),
            "attribution_uncertain": at.get("attribution_uncertain"),
            "harness_notes": at.get("harness_notes"),
            "rechecks_selected": len(rechecks),
            "rechecks_reproduced": sum(1 for _, ok in rechecks if ok),
        })

    # Findings: the verdict is the finding's own Status; the outcome is the reviewer's record.
    if findings_dir is None:
        findings_dir = locate(base, "findings")
    findings_root = os.path.dirname(os.path.realpath(findings_dir)) if findings_dir else None
    findings = {}
    if findings_dir and os.path.isdir(findings_dir):
        for name in sorted(os.listdir(findings_dir)):
            m = re.match(r"^(F-\d{2,4})\b.*\.md$", name)
            if not m:
                continue
            p = os.path.join(findings_dir, name)
            model = read_model(p)
            if model is not None and model != kind:
                continue
            findings[m.group(1)] = read_verdict(p)
            inputs.append(p)
    for fid in sorted(outcomes):
        if fid not in findings:
            rep.error("stage 4 outcomes", "H01", f"{fid} has an outcome but no {kind} finding file")

    verdicted = [f for f, v in findings.items() if v in VERDICTS]
    classified = [f for f in verdicted if f in outcomes]
    strict = [f for f in classified if not outcomes[f] & STRICT_OUT]
    lenient = [f for f in classified if not outcomes[f] & LENIENT_OUT]
    complete = len(classified) == len(verdicted)
    by_class = {}
    for c in CLASSES:
        ids = [f for f in classified if finding_class(touched.get(f, set())) == c]
        k_s = sum(1 for f in ids if f in strict)
        k_l = sum(1 for f in ids if f in lenient)
        mine = [x for x in rounds if x["class"] == c]
        seen = set().union(*(x["findings"] for x in mine)) if mine else set()
        minutes = None
        if mine and seen and all(x["hours"] is not None for x in mine):
            minutes = round(60 * sum(x["hours"] for x in mine) / len(seen), 1)
        by_class[c] = {
            "findings": len(ids),
            "strict_unchanged": k_s,
            "lenient_unchanged": k_l,
            "strict_interval_95": wilson(k_s, len(ids)) if complete else None,
            "lenient_interval_95": wilson(k_l, len(ids)) if complete else None,
            "rounds": len(mine),
            "review_minutes_per_finding": minutes,
        }
    s4 = next((s for s in stages if s["stage"] == 4), {})
    # H10 withholds the target whatever the classes: the lead cannot be told from anyone else
    read = read_class({finding_class(touched.get(f, set())) for f in classified}) \
        if complete and verdicted and not scope_problems else None
    result = {
        "assessment": kind,
        "inputs_at": revision(inputs),
        "drafted": {"harness": s4.get("harness"), "agent": s4.get("agent"),
                    "mixed_harness": bool(s4.get("mixed_harness"))},
        # The class the target is read from on this engagement (None: not readable).
        "target_class": read,
        "findings_root": findings_root,
        "stages": stages,
        "findings": {
            "total": len(findings),
            "with_verdict": len(verdicted),
            "pending": sum(1 for v in findings.values() if v == PENDING),
            "other_status": sorted(f for f, v in findings.items() if v not in VERDICTS and v != PENDING),
            "verdict_without_outcome": sorted(set(verdicted) - set(classified)),
            "classified": len(classified),
            # The shares are over every finding with a verdict. A finding without an outcome counts
            # in the denominator and never as unchanged: the share is then a lower bound, the
            # upper bound counts the missing ones as unchanged, and no quality decision is read.
            "denominator": len(verdicted),
            "outcomes_complete": complete,
            "by_class": by_class,
            # The target is read over every finding with a verdict, on a complete record, from the
            # weakest class that reviewed them: a sample the reviewer chose is not a measure of the
            # whole draft (a blind sample is backlog 22, layer 2). Independent coverage is shown.
            "independent_coverage": [by_class["independent"]["findings"], len(verdicted)],
            "target_readable": read is not None,
            "strict_unchanged": len(strict),
            "lenient_unchanged": len(lenient),
            "split_merge": sum(1 for f in classified if "split_merge" in outcomes[f]),
            "severity_changed": sum(1 for f in classified if "severity_changed" in outcomes[f]),
            "new_input": sum(1 for f in classified if "new_input" in outcomes[f]),
            "strict_interval_95": wilson(len(strict), len(verdicted)) if len(classified) == len(verdicted) else None,
            "lenient_interval_95": wilson(len(lenient), len(verdicted)) if len(classified) == len(verdicted) else None,
        },
        "second_reading": {
            "rows": len(second),
            "flags": sum(1 for _, fl, _ in second if fl != "pass"),
            "acted": sum(1 for _, fl, rv in second if fl != "pass" and rv == "acted"),
            "agreed_no_change": sum(1 for _, fl, rv in second if fl != "pass" and rv == "agreed_no_change"),
            "disagreed": sum(1 for _, fl, rv in second if fl != "pass" and rv == "disagreed"),
            "open": sum(1 for _, fl, rv in second if fl != "pass" and rv == "open"),
        },
    }
    return result, rep


def wilson(k, n, z=1.96):
    """95 % Wilson score interval for k of n, in percent, rounded; None when n is 0."""
    if n == 0:
        return None
    p = k / n
    d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return round(100 * max(0.0, c - h)), round(100 * min(1.0, c + h))


def hours(v):
    return "not measured" if v is None else f"{v:g} h"


def rate(k, n, missing=0):
    if n == 0:
        return "no findings with a verdict"
    s = f"{k}/{n} ({100 * k / n:.1f}%)"
    if missing:
        # incomplete: a range, and no interval, since the share itself is not known
        return f"at least {s}, at most {k + missing}/{n} ({100 * (k + missing) / n:.1f}%): outcomes missing"
    lo, hi = wilson(k, n)
    return f"{k}/{n} ({100 * k / n:.1f}%; 95% interval {lo}–{hi}%)"


def share(k, n, complete):
    if n == 0:
        return "none"
    s = f"{k}/{n} ({100 * k / n:.1f}%"
    if not complete:
        return s + ", record incomplete)"
    lo, hi = wilson(k, n)
    return s + f"; 95% {lo}–{hi}%)"


def engagement_key(path, r):
    """The engagement a state file belongs to: the folder its findings are read from (the report
    root), so a combined engagement's observability and SRE files are one engagement."""
    return r.get("findings_root") or os.path.dirname(os.path.realpath(path))


def exclusion(r, errors):
    """Why an engagement stays out of the pool, or None."""
    f, d = r["findings"], r["drafted"]
    if errors:
        return "records break a rule (H01–H10)"
    if not d["harness"]:
        return "harness not recorded"
    if d["mixed_harness"]:
        return "stage 4 drafted by more than one harness"
    if ".dirty" in d["harness"]:
        return "harness from a checkout with local changes"
    if not f["outcomes_complete"]:
        return "outcomes incomplete"
    if not f["denominator"]:
        return "no finding with a verdict"
    if r["target_class"] is None:
        return "a finding's review is not recorded (unrecorded)"
    return None


def compare(results):
    """One row per state file, and the engagements whose target is readable pooled per review class
    and harness version: a class is never pooled with another, so a difference between versions is
    not a difference between reviewers. An engagement counts once, even with two state files."""
    rows, pools = [], {}
    for path, r, errors in results:
        f = r["findings"]
        why = exclusion(r, errors)
        key = engagement_key(path, r)
        cls = r["target_class"] if why is None else None
        rows.append({"state": path, "engagement": key, "assessment": r["assessment"],
                     "harness": r["drafted"]["harness"], "agent": r["drafted"]["agent"],
                     "outcomes_complete": f["outcomes_complete"], "read_as": cls,
                     "independent_coverage": f["independent_coverage"], "target_readable": f["target_readable"],
                     "all": {"findings": f["denominator"], "strict_unchanged": f["strict_unchanged"],
                             "lenient_unchanged": f["lenient_unchanged"]},
                     "pooled": why is None, "excluded_because": why})
        if why is None:
            h = r["drafted"]["harness"]
            p = pools.setdefault((cls, h), {"class": cls, "harness": h, "engagements": set(), "state_files": 0,
                                            "findings": 0, "strict_unchanged": 0, "lenient_unchanged": 0,
                                            "agents": set()})
            p["engagements"].add(key)
            p["state_files"] += 1
            p["findings"] += f["denominator"]
            p["strict_unchanged"] += f["strict_unchanged"]
            p["lenient_unchanged"] += f["lenient_unchanged"]
            p["agents"].add(r["drafted"]["agent"])
    by_harness = []
    for k in sorted(pools, key=lambda k: (READ_ORDER.index(k[0]), version_key(k[1]))):
        p = pools[k]
        p["engagements"] = len(p["engagements"])
        p["agents"] = sorted(p["agents"])
        p["strict_interval_95"] = wilson(p["strict_unchanged"], p["findings"])
        p["lenient_interval_95"] = wilson(p["lenient_unchanged"], p["findings"])
        by_harness.append(p)
    return {"read_order": list(READ_ORDER), "state_files": len(results),
            "engagements": len({x["engagement"] for x in rows}),
            "engagements_measured": len({x["engagement"] for x in rows if x["pooled"]}),
            "rows": rows, "by_harness": by_harness}


def version_key(h):
    m = re.match(r"^v?(\d+)\.(\d+)\.(\d+)", h)
    return (0, tuple(int(x) for x in m.groups()), h) if m else (1, (), h)


def compare_text(c):
    out = ["Harness comparison — pooled per review class and harness version (classes never mixed)",
           f"{c['state_files']} state file(s), {c['engagements']} engagement(s), {c['engagements_measured']} measured "
           "(an engagement's observability and SRE files count once)", ""]
    for e in c["rows"]:
        a = e["all"]
        k, n = e["independent_coverage"]
        out.append(f"  {e['state']}: {e['assessment']}, harness {e['harness'] or 'not recorded'}, "
                   f"agent {e['agent'] or 'not recorded'}; {a['findings']} findings, strict "
                   f"{share(a['strict_unchanged'], a['findings'], e['outcomes_complete'])}, lenient "
                   f"{share(a['lenient_unchanged'], a['findings'], e['outcomes_complete'])}, independent {k} of {n}; "
                   + (f"pooled as {e['read_as']}" if e["pooled"] else f"left out: {e['excluded_because']}"))
    out += ["", "Pooled by review class, then harness version (builds of one version in no set order):"]
    for p in c["by_harness"]:
        out.append(f"  {p['class']:<11} {p['harness']:<20} {p['engagements']} engagement(s), {p['findings']} findings; "
                   f"strict {share(p['strict_unchanged'], p['findings'], True)}, "
                   f"lenient {share(p['lenient_unchanged'], p['findings'], True)}; agents: {', '.join(p['agents'])}")
    if not c["by_harness"]:
        out.append("  nothing to pool: no engagement has a readable target")
    out += ["", "A pool is descriptive. Whether the target holds on two engagements is read on each engagement "
                "(target readable, and met), never from a pooled share. A pooled interval assumes one drafting "
                "process across engagements; clients, reviewers and scope differ, so a difference between versions "
                "is a signal to look at, not a measured effect."]
    return "\n".join(out)


def hm(m):
    return "not measured" if m is None else f"{m // 60}h{m % 60:02d}"


def text(r):
    f = r["findings"]
    out = [f"Harness measures — {r['assessment']} assessment; inputs at {r['inputs_at']}",
           f"Stage 4 drafted with harness {r['drafted']['harness'] or 'not recorded'}, "
           f"agent {r['drafted']['agent'] or 'not recorded'}"
           + (", and an earlier harness (mixed_harness)" if r["drafted"]["mixed_harness"] else ""), ""]
    out.append("Stage                Status       Review (person)      Rework (person)  Agent span    Re-checks")
    for s in r["stages"]:
        rv = hours(s["review_hours"]) if s["reviews"] else "no review"
        if s["review_hours_partial"] is not None:
            rv = f"{s['review_hours_partial']:g} h, {s['reviews_measured']} of {s['reviews']} reviews"
        ag = hm(s["agent_minutes"])
        rc = (f"{s['rechecks_reproduced']} of {s['rechecks_selected']} selected reproduced"
              if s["rechecks_selected"] else "none recorded")
        rw = hours(s["rework_hours"]) if s["status"] == "confirmed" else "-"
        out.append(f"{s['stage']} {s['name']:<18} {str(s['status']):<12} {rv:<20} {rw:<16} {ag:<13} {rc}")
    logged = [s for s in r["stages"] if s["harness_notes"] is not None]
    if logged:
        out += ["", "Agent time from the progress logs. Elapsed: the rounds, each from its first to its last line; "
                    "waiting for a person and active time fall inside it. Between rounds: calendar time from one "
                    "round's last line to the next round's first, read beside the review and rework hours above. "
                    "Calendar = elapsed + between rounds.",
                "Stage                Form                      Rounds  Elapsed       Active          "
                "Waiting for person  Between rounds  Calendar      Harness notes recorded"]
        for s in logged:
            act = hm(s["agent_active_minutes"]) if s["agent_active_minutes"] is not None else (
                f"{s['agent_active_rounds']} of {s['agent_rounds']} rounds" if s["agent_active_rounds"] else "not measured")
            wt = hm(s["waiting_for_person_minutes"]) + (", one open" if s["waiting_open"] else "")
            form = (s["agent_time_form"] or "no time") + (", uncertain" if s["attribution_uncertain"] else "")
            out.append(f"{s['stage']} {s['name']:<18} {form:<25} {str(s['agent_rounds'] or '-'):<7} "
                       f"{hm(s['agent_minutes']):<13} {act:<15} {wt:<19} {hm(s['between_rounds_minutes']):<15} "
                       f"{hm(s['calendar_minutes']):<13} {s['harness_notes']}")
    n, miss = f["denominator"], len(f["verdict_without_outcome"])
    out += ["", "Stage 4 findings (count only findings with a verdict):",
            f"  strict unchanged:  {rate(f['strict_unchanged'], n, miss)}",
            f"  lenient unchanged: {rate(f['lenient_unchanged'], n, miss)}",
            f"  with a verdict {f['with_verdict']}, of them without an outcome {len(f['verdict_without_outcome'])}"
            + (f" ({', '.join(f['verdict_without_outcome'])})" if f["verdict_without_outcome"] else ""),
            f"  pending (assumption) {f['pending']}, not in the rates",
            f"  split or merged {f['split_merge']} (granularity, not a defect); severity changed {f['severity_changed']}; "
            f"changed on new input from the owner {f['new_input']}"]
    out += ["", "By who reviewed (a finding is independent only when every round that recorded it was; "
                "the target is read from the weakest class present, independent being the strongest):"]
    for c in CLASSES:
        b = f["by_class"][c]
        if not b["findings"] and c != "independent":
            continue
        m = b["review_minutes_per_finding"]
        cost = "review time not measured" if m is None else f"{m:g} review min per finding its rounds recorded"
        out.append(f"  {c:<12} {b['findings']:>3} findings  "
                   f"strict {share(b['strict_unchanged'], b['findings'], f['outcomes_complete'])}  "
                   f"lenient {share(b['lenient_unchanged'], b['findings'], f['outcomes_complete'])}  {cost}")
    k, n = f["independent_coverage"]
    cls = r["target_class"]
    out.append(f"  independent coverage {k} of {n} findings with a verdict; "
               + (f"the target is read on this engagement as {cls}"
                  + (" (the strongest class)" if cls == "independent" else
                     " (weaker than independent: report the class with the share)")
                  if cls else
                  "the target cannot be read on this engagement: every finding with a verdict needs an outcome "
                  "and a recorded review (prepared, and scope.lead naming the lead), and the lead's names "
                  "are sound (H10)"))
    if f["other_status"]:
        out.append(f"  status not read as a verdict: {', '.join(f['other_status'])}")
    if miss:
        out.append(f"  INCOMPLETE: {miss} finding(s) with a verdict have no outcome row; record them before "
                   "any decision on quality is read from these shares")
    s2 = r["second_reading"]
    if s2["rows"]:
        out += ["", f"Second reading (optional, recommendations only): {s2['flags']} flags; the reviewer acted on "
                    f"{s2['acted']}, agreed without a change on {s2['agreed_no_change']}, disagreed with "
                    f"{s2['disagreed']}, left open {s2['open']}. Not a precision: a flag can be right and need no "
                    "change. Its cost is in the review hours above."]
    out += ["", "Re-checks are a selected sample: they say those claims held, not how accurate the whole output is.",
            "The 95% Wilson interval estimates the uncertainty of the share, assuming the findings are independent "
            "draws from one drafting process; it does not cover a change of process, reviewer or engagement."]
    return "\n".join(out)


def main():
    ap = argparse.ArgumentParser(description="Compute the harness measures of one engagement.")
    ap.add_argument("state", nargs="+", help="engagement-state.yml or sre/engagement-state.yml; several to compare "
                                             "engagements by harness version")
    ap.add_argument("--findings", metavar="DIR", help="findings folder (default: findings/ beside the state file, or one up)")
    ap.add_argument("--json", action="store_true", help="print JSON instead of text")
    ap.add_argument("--decisions", metavar="FILE", help="Replay decision register (default: ROOT/decisions.md)")
    a = ap.parse_args()
    if a.findings and not os.path.isdir(a.findings):
        print(f"harness-metrics.py: --findings {a.findings}: not a folder", file=sys.stderr)
        return 2
    if a.findings and len(a.state) > 1:
        print("harness-metrics.py: --findings applies to one state file", file=sys.stderr)
        return 2
    if len(a.state) == 1:
        r, rep = measure(a.state[0], a.findings)
        r.pop("findings_root")
        output, render = r, text
        states = [(a.state[0], r["assessment"])]
        single = True
        errors, warnings = rep.errors, rep.warnings
    else:
        real = [os.path.realpath(p) for p in a.state]
        dup = sorted({p for p in a.state if real.count(os.path.realpath(p)) > 1})
        if dup:
            print(f"harness-metrics.py: the same state file given more than once: {', '.join(dup)}", file=sys.stderr)
            return 2
        results, errors, warnings, seen = [], [], [], {}
        for path in a.state:
            r, rep = measure(path)
            key = (engagement_key(path, r), r["assessment"])
            if key in seen:
                print(f"harness-metrics.py: {path} and {seen[key]} are the same engagement and type", file=sys.stderr)
                return 2
            seen[key] = path
            results.append((path, r, rep.errors))
            errors += rep.errors
            warnings += rep.warnings
        output, render = compare(results), compare_text
        states = [(path, r["assessment"]) for path, r, _ in results]
        single = output["engagements"] == 1
    section, failures = replay_metrics.measures(states, a.decisions) if single else ({}, [])
    errors = errors + failures
    if a.json:
        if section:
            output["replay"] = section
        print(json.dumps(output, indent=2, sort_keys=True))
    else:
        print(render(output))
        if section:
            print("\n" + replay_metrics.text(section))
    for e in warnings + errors:
        print(e, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
