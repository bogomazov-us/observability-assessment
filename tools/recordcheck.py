#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check the records of an engagement: evidence catalogs, findings against the records they cite,
and the owners of recommendation cards.

    tools/recordcheck.py catalog FILE.md... [--external FILE.md]...
        the evidence catalog in FILE.md: E- ids cited resolve, ids are unique, entries carry
        their window, result and limits (the check tools/report-pdf.sh runs on its sources)
    tools/recordcheck.py findings F-NNN.md... [--catalog FILE]... [--gaps FILE]...
                                 [--findings DIR] [--owner-questions FILE] [--decisions FILE]
        each finding in the format of templates/finding.md, and the F-, G-, E- and D- ids it
        cites against the records given
    tools/recordcheck.py cards recommendations.md... [--owner-questions FILE]... [--strict]
        each REC- card names its owner as "Name, role", or gives the role with an open Q- that
        names the card; a report with no card says "**No recommendation cards.**" and why

Exit: 0 clean (notes allowed), 1 rule violations, 2 usage or a file that cannot be read.
Violations go to standard error as `file:line: RULE message`; notes ("not verifiable") to
standard output. A clean check says the records hang together; it never says a claim is true.
Rules: tools/recordcheck.md.
"""
import argparse
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from parties import SEPARATORS, has_placeholder, is_named, is_placeholder  # noqa: E402

ID = r"\d{2,4}"
VERDICTS = ("confirmed", "disputed", "refuted", "inconclusive", "resolved")
STATUSES = ("assumption",) + VERDICTS


def read(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read().splitlines()
    except (OSError, UnicodeDecodeError) as e:
        print(f"recordcheck.py: cannot read {path}: {e}", file=sys.stderr)
        sys.exit(2)


def cells(line):
    s = line.strip()
    if not (s.startswith("|") and s.endswith("|")):
        return None
    return [c.strip() for c in s[1:-1].split("|")]


def is_sep(c):
    return c is not None and all(re.fullmatch(r":?-{3,}:?", x.strip()) for x in c)


def tables(lines):
    """Yield (header cells lower case, [(line number, cells)]) for each table outside code fences."""
    i, fence = 0, False
    while i < len(lines):
        if lines[i].lstrip().startswith("```"):
            fence = not fence
            i += 1
            continue
        head = None if fence else cells(lines[i])
        if head and i + 1 < len(lines) and is_sep(cells(lines[i + 1])):
            rows, j = [], i + 2
            while j < len(lines) and cells(lines[j]) is not None:
                rows.append((j + 1, cells(lines[j])))
                j += 1
            yield [h.lower() for h in head], rows
            i = j
            continue
        i += 1


def defined(prefix, paths):
    """Where each id of a prefix is defined: a heading "## X-NN …" or a table row whose first cell is it.
    For G- ids a heading wins: where a file gives the id a heading (its record, as in the stage 3
    report), a table row of that id in the same file refers to it (the main results table) and is
    not a second definition. Returns {id: [(path, line)]}."""
    head = re.compile(rf"^#{{2,4}} ({prefix}-{ID})\b")
    row = re.compile(rf"^\|\s*({prefix}-{ID})\s*\|")
    out = {}
    for p in paths:
        heads, rows = {}, {}
        for n, line in enumerate(read(p), 1):
            m = head.match(line)
            if m:
                heads.setdefault(m.group(1), []).append((p, n))
            elif m := row.match(line):
                rows.setdefault(m.group(1), []).append((p, n))
        for i in sorted(heads.keys() | rows.keys()):
            refs_only = prefix == "G" and i in heads
            where = heads.get(i, []) + ([] if refs_only else rows.get(i, []))
            out.setdefault(i, []).extend(sorted(where, key=lambda w: w[1]))
    return out


def cited(prefix, lines):
    """Ids of a prefix cited anywhere in the lines, with the first line each appears on."""
    out = {}
    for n, line in enumerate(lines, 1):
        for m in re.finditer(rf"\b{prefix}-{ID}\b", line):
            out.setdefault(m.group(0), n)
    return out


# --- evidence catalog: one implementation for report-pdf.sh and the finding check -----------

def catalog_fields(paths):
    """Catalog entries missing a field: [(path, line, id, [missing])]. Heading entries carry "Checked at" or
    "window", "Result" and "Limits" in their body; table rows fill the Window (or Checked at),
    Result and Limits columns."""
    bad = []
    for p in paths:
        lines = read(p)
        cur, at, body = None, 0, []

        def close():
            if cur:
                b = "\n".join(body)
                miss = [n for n, rx in (("window", r"checked at|window"), ("result", r"\bresult\b"),
                                         ("limits", r"\blimits?\b")) if not re.search(rx, b, re.I)]
                if miss:
                    bad.append((p, at, cur, miss))

        for ln, line in enumerate(lines, 1):
            m = re.match(rf"^#{{2,4}} (E-{ID})\b", line)
            if m:
                close()
                cur, at, body = m.group(1), ln, []
                continue
            if re.match(r"^#{1,4} ", line):
                close()
                cur, body = None, []
                continue
            if cur:
                body.append(line)
        close()
        for head, rows in tables(lines):
            w = next((k for k, h in enumerate(head) if re.search(r"window|checked", h)), None)
            r = next((k for k, h in enumerate(head) if h.startswith("result")), None)
            lim = next((k for k, h in enumerate(head) if re.match(r"limits?", h)), None)
            for ln, c in rows:
                if not c or not re.fullmatch(rf"E-{ID}", c[0]):
                    continue
                miss = [n for n, k in (("window", w), ("result", r), ("limits", lim))
                        if k is None or k >= len(c) or not c[k].strip()]
                if miss:
                    bad.append((p, ln, c[0], miss))
    return bad


def check_catalog(files, external):
    """The catalog check, with the messages report-pdf.sh has always printed. Returns failed?"""
    cat = defined("E", files)
    if not cat and not external:
        return False
    fail = False
    dup = sorted(i for i, where in cat.items() if len(where) > 1)
    if dup:
        print(f"✗ evidence ids defined more than once: {' '.join(dup)}")
        fail = True
    known = set(cat) | set(defined("E", external))
    unres = sorted({i for p in files for i in cited("E", read(p))} - known)
    if unres:
        print(f"✗ evidence ids cited without a catalog entry: {' '.join(unres)[:300]}")
        fail = True
    bad = catalog_fields(files)
    if bad:
        print("✗ evidence entries missing a field:")
        for _, _, i, miss in bad[:10]:
            print(f"{i} (no {', '.join(miss)})")
        fail = True
    if unres or bad:
        print('  An entry is a heading "### E-NNN — name" with "Checked at:" or "Data window:", "Result:" and '
              '"Limits:" lines, or a table row whose first cell is the E- id under columns Window (or Checked at), '
              'Result and Limits, each filled.')
    return fail


# --- findings ---------------------------------------------------------------------------------

class Report:
    def __init__(self):
        self.errors, self.notes = [], []

    def error(self, path, line, rule, msg):
        self.errors.append(f"{path}:{line}: {rule} {msg}")

    def note(self, msg):
        if msg not in self.notes:
            self.notes.append(msg)


def section(lines, label):
    """(line number, text) of a bold-labelled paragraph "**Label.** …" up to the next blank line."""
    for n, line in enumerate(lines, 1):
        if line.startswith(f"**{label}"):
            head = f"**{label}.**"
            text = [line[len(head):] if line.startswith(head) else line.split("**", 2)[-1]]
            for nxt in lines[n:]:
                if not nxt.strip() or nxt.startswith("**"):
                    break
                text.append(nxt)
            return n, " ".join(text).strip()
    return None, None


def verdict_batch(path):
    """Rows of the verdict batch: {F-id: [(line, verdict, [D-ids])]}; one row may name several findings."""
    out = {}
    for head, rows in tables(read(path)):
        f = next((k for k, h in enumerate(head) if h.startswith("finding")), None)
        v = next((k for k, h in enumerate(head) if h.startswith("verdict")), None)
        d = next((k for k, h in enumerate(head) if h.startswith("decision")), None)
        if None in (f, v, d):
            continue
        for n, c in rows:
            if max(f, v, d) >= len(c):
                continue
            verdict = c[v].strip().lower()
            ds = re.findall(rf"\bD-{ID}\b", c[d])
            for fid in re.findall(rf"\bF-{ID}\b", c[f]):
                out.setdefault(fid, []).append((n, verdict, ds))
    return out


def finding_model(text):
    """The Model label shared with harness metrics. Its value describes the finding."""
    return re.search(r"\*\*Model:\*\*\s*([a-z]+)", text, re.I)


def finding_severity(line):
    """The priority and its reason, before the decision fields."""
    rest = line[len("**Severity:**"):].split(" · **")[0]
    return re.match(r"\s*(P[123])\b(.*)$", rest)


def check_finding(path, rep, ctx):
    lines = read(path)
    name = os.path.basename(path)
    m = re.match(rf"^(F-{ID})\.md$", name)
    title = next(((n, l) for n, l in enumerate(lines, 1) if l.startswith("# ")), (1, ""))
    tid = re.match(rf"^# (F-{ID})\b", title[1])
    if not m or not tid or tid.group(1) != m.group(1):
        rep.error(path, title[0], "RC01", f"a finding is findings/F-NNN.md with the same id in its title; "
                                          f"got {name} and {title[1][:40]!r}")
        return
    fid = m.group(1)

    status = None
    for head, rows in tables(lines):  # the status table: the first table with a Status column
        s = next((k for k, h in enumerate(head) if h.startswith("status")), None)
        dt = next((k for k, h in enumerate(head) if h.startswith("date")), None)
        if s is None:
            continue
        if not rows:
            rep.error(path, 1, "RC02", "the status table has no row")
            break
        n, c = rows[0]
        status = c[s].strip().lower() if s < len(c) else ""
        if status not in STATUSES:
            rep.error(path, n, "RC02", f"status must be one of {', '.join(STATUSES)}; got {status!r}")
            status = None
        if dt is None or dt >= len(c) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", c[dt].strip()):
            rep.error(path, n, "RC02", "the status table needs a date, YYYY-MM-DD")
        break
    else:
        rep.error(path, 1, "RC02", "no status table (Status | Date | Source | Evidence level)")

    sev = next(((n, l) for n, l in enumerate(lines, 1) if l.startswith("**Severity:**")), None)
    if sev is None:
        rep.error(path, 1, "RC03", "no **Severity:** line")
    else:
        mm = finding_severity(sev[1])
        if not mm:
            rep.error(path, sev[0], "RC03", "severity must be P1, P2 or P3")
        elif not re.search(r"[^\W\d_]", mm.group(2)):
            rep.error(path, sev[0], "RC03", f"{mm.group(1)} without its reason: say why, on the same line")

    n, seen = section(lines, "What we see")
    if n is None:
        rep.error(path, 1, "RC04", "no **What we see.** paragraph")
    elif not re.search(rf"\bE-{ID}\b", seen):
        rep.error(path, n, "RC04", "*What we see* cites no evidence id (E-NNN)")
    n, lim = section(lines, "Confidence and limits")
    # the limits, after the confidence level the template opens with: any text with a letter
    limits = re.sub(r"^\s*(high|medium|low)\b[\s.,:;—-]*", "", lim or "", flags=re.I)
    if n is None or not re.search(r"[^\W\d_]", limits):
        rep.error(path, n or 1, "RC04", "*Confidence and limits* missing or empty: say what the evidence does not establish")

    # references to other records
    refs = {"E": ("catalog", "--catalog", ctx["E"]), "G": ("gap records", "--gaps", ctx["G"]),
            "F": ("findings", "--findings", ctx["F"]), "D": ("decision register", "--decisions", ctx["D"])}
    for prefix, (what, opt, known) in refs.items():
        ids = {i: ln for i, ln in cited(prefix, lines).items() if not (prefix == "F" and i == fid)}
        if not ids:
            continue
        if known is None:
            rep.note(f"{prefix}- references not verifiable: no {what} given ({opt})")
            continue
        for i, ln in sorted(ids.items()):
            if i not in known:
                rep.error(path, ln, "RC05", f"{i} cited, but not in the {what}")

    if status == "confirmed" or (ctx["batch"] is not None and fid in ctx["batch"]):
        if ctx["batch"] is None:
            if status == "confirmed":
                rep.note("confirmed findings: the decision behind the verdict is not verifiable: "
                         "no verdict batch given (--owner-questions)")
            return
        rows = ctx["batch"].get(fid, [])
        if status == "confirmed" and not any(v == "confirmed" and ds for _, v, ds in rows):
            rep.error(path, 1, "RC07", f"confirmed, but the verdict batch has no row confirming {fid} with a D- id")
        for ln, v, ds in rows:
            if status and v in VERDICTS and v != status:
                rep.error(path, 1, "RC08", f"status {status}, but the verdict batch says {v} "
                                           f"({ctx['batch_path']}:{ln})")
            if ctx["D"] is not None:
                for d in ds:
                    if d not in ctx["D"]:
                        rep.error(ctx["batch_path"], ln, "RC05", f"{d} (verdict of {fid}) not in the decision register")


def check_findings(a):
    rep = Report()
    files = a.files
    ctx = {"E": None, "G": None, "F": None, "D": None, "batch": None, "batch_path": a.owner_questions}
    if a.catalog:
        ctx["E"] = set(defined("E", a.catalog))
        for p, ln, i, miss in catalog_fields(a.catalog):
            rep.error(p, ln, "RC06", f"evidence entry {i} lacks {', '.join(miss)}")
    if a.gaps:
        ctx["G"] = set(defined("G", a.gaps))
    if a.decisions:
        ctx["D"] = set(defined("D", [a.decisions]))
    fdir = a.findings or (os.path.dirname(files[0]) if files else None)
    if fdir and os.path.isdir(fdir):
        ctx["F"] = {m.group(1) for x in os.listdir(fdir) for m in [re.match(rf"^(F-{ID})\.md$", x)] if m}
    if a.owner_questions:
        ctx["batch"] = verdict_batch(a.owner_questions)
    # one id, one definition
    for prefix, paths in (("E", a.catalog or []), ("G", a.gaps or []), ("D", [a.decisions] if a.decisions else [])):
        for i, where in sorted(defined(prefix, paths).items()):
            if len(where) > 1:
                p, n = where[1]
                rep.error(p, n, "RC09", f"{i} defined more than once (first at {where[0][0]}:{where[0][1]})")
    for f in files:
        check_finding(f, rep, ctx)
    for n in rep.notes:
        print(f"note: {n}")
    for e in rep.errors:
        print(e, file=sys.stderr)
    if not rep.errors:
        print(f"✓ {len(files)} finding(s): form and references checked. This does not confirm any claim.")
    return 1 if rep.errors else 0


# --- recommendation cards: a named owner ------------------------------------------------------

OWNER_LINE = re.compile(r"^(\s*)(?:[-*]\s+)?\*\*Owner[.:]\*\*:?\s*(.*)$")
FENCE = re.compile(r"^\s*(`{3,}|~{3,})(.*)$")
# A stage 6 report with no card says so on a line of its own, with the reason after it.
NO_CARDS = re.compile(r"^\*\*No recommendation cards\.\*\*\s*(.*)$")
# Answer text that leaves a question open: none, a dash, or a word saying the answer is awaited.
OPEN_ANSWER = re.compile(r"(?:[-—–]|n/?a|open|(?:pending|awaiting|waiting)\b.*)", re.I)
# Owner text that holds no role: a value that says no one is known yet.
NO_ROLE = re.compile(r"(?:unknown|tbd|tbc|tba|n/?a|none|nobody|to be (?:named|decided|confirmed))", re.I)
# An owner question asks about ownership: its Question cell names the card and a word of "own".
OWN_WORD = re.compile(r"\bown(?:s|er|ers|ership|ed|ing)?\b", re.I)
# The batch columns the check reads, by their exact names (case and spacing ignored).
Q_COLUMNS = ("question", "answer", "decision")


def cards(lines):
    """The REC- cards and the no-card marker of a stage 6 report: (cards, marker).

    cards: [{"id", "line", "owners": [(line, text)]}]. A card opens at a table whose header's first
    cell is its id ("| REC-NN | Linked findings |") or at a heading "### REC-NN …"; the first table
    under that heading headed by the same id is the same card, any other such table is a card of
    its own. A card runs to the next card, or to the next heading (for a card opened by a heading:
    the next heading of its level or above). Each "**Owner.**" line in it is an owner; a line
    indented deeper than its bullet, and not itself a heading, table row, bullet or field,
    continues it. Text in a fence (``` or ~~~, closed by the same character, at least as long)
    is not read. marker: (line, reason) of a "**No recommendation cards.**" line, or None."""
    out, fence, cur, marker, own = [], None, None, None, None
    for n, line in enumerate(lines, 1):
        f = FENCE.match(line)
        if fence:
            if f and f.group(1)[0] == fence[0] and len(f.group(1)) >= len(fence) and not f.group(2).strip():
                fence = None
            continue
        if f:
            fence, own = f.group(1), None
            continue
        h = re.match(r"^ {0,3}(#{1,6}) ", line)
        hm = re.match(rf"^ {{0,3}}(#{{2,4}}) (REC-{ID})\b", line)
        c = cells(line)
        tm = bool(c and re.fullmatch(rf"REC-{ID}", c[0]) and n < len(lines) and is_sep(cells(lines[n])))
        o = OWNER_LINE.match(line)
        mk = NO_CARDS.match(line)
        structural = h or c is not None or o or mk or re.match(r"^\s*(?:[-*+]|\d+[.)])\s|^\s*\*\*", line)
        if own is not None:  # the owner bullet continues on lines indented deeper than it
            indent = len(line) - len(line.lstrip())
            if line.strip() and not structural and indent > own[2]:
                own[1] = own[1] + " " + line.strip()
                continue
            own = None
        if mk and marker is None:
            marker = (n, mk.group(1).strip())
        if tm and not hm and cur and cur["heading"] and not cur["table"] and cur["id"] == c[0]:
            cur["table"] = True  # the card's own table, under its heading
            continue
        if hm or tm:
            cur = {"id": hm.group(2) if hm else c[0], "line": n, "owners": [],
                   "level": len(hm.group(1)) if hm else 7, "heading": bool(hm), "table": not hm}
            out.append(cur)
            continue
        if h and cur and len(h.group(1)) <= cur["level"]:
            cur = None
            continue
        if o and cur:
            own = [n, o.group(2), len(o.group(1))]
            cur["owners"].append(own)
    for c in out:
        c["owners"] = [(ln, t) for ln, t, _ in c["owners"]]
    return out, marker


def batch_cells(line):
    """The cells of a table row, an escaped pipe (\\|) kept inside its cell; None if not a row."""
    t = line.strip()
    if not (t.startswith("|") and t.endswith("|") and not t.endswith("\\|")):
        return None
    return [x.replace("\\|", "|").strip() for x in re.split(r"(?<!\\)\|", t[1:-1])]


def batch_tables(lines):
    """Yield (header cells lower case, separator cell count, header line number, [(line number,
    cells)]) for each table outside fences of
    either kind (``` or ~~~, closed by the same character, at least as long), cells split as
    batch_cells does. The owner question scanner; tables() stays as the finding rules read it."""
    fence, i = None, 0
    while i < len(lines):
        f = FENCE.match(lines[i])
        if fence:
            if f and f.group(1)[0] == fence[0] and len(f.group(1)) >= len(fence) and not f.group(2).strip():
                fence = None
            i += 1
            continue
        if f:
            fence = f.group(1)
            i += 1
            continue
        head = batch_cells(lines[i])
        sep = batch_cells(lines[i + 1]) if i + 1 < len(lines) else None
        if head and is_sep(sep):
            rows, j = [], i + 2
            while j < len(lines) and batch_cells(lines[j]) is not None:
                rows.append((j + 1, batch_cells(lines[j])))
                j += 1
            yield [h.lower() for h in head], len(sep), i + 1, rows
            i = j
            continue
        i += 1


def owner_questions(paths, rep):
    """Owner questions in batch tables: {Q-id: {"where", "state", "own", "recs"}}.

    A batch table has a first column Q and the columns Question, Answer and Decision, each once and
    by that exact name (the format of templates/owner-questions.md); a table headed Q otherwise is
    an error. Tables in fences are examples, not read; an escaped pipe (\\|) stays in its cell. A row
    whose cell count differs from its header's is malformed, never open, and so is a table whose
    separator row differs from its header. state: "withdrawn" when
    the Answer cell says "withdrawn"; "answered" when the Decision cell holds a D- id; "unrecorded" when the Answer cell holds text and the
    Decision cell no D- id; "open" when the Answer cell is empty, a dash, a placeholder in square
    brackets, "n/a", "open", or starts "pending", "awaiting" or "waiting"; "malformed". recs: the
    REC- ids in the Question cell; own: that cell holds a word of "own" (owns, owner, …). An id
    defined twice, in one file or across files, is an error."""
    out = {}
    for p in paths:
        for head, width, at, rows in batch_tables(read(p)):
            if not head or head[0] != "q":
                continue
            names = [" ".join(h.split()) for h in head]
            if width != len(head):
                rep.error(p, at, "RC10", f"a question batch is a malformed table: {len(head)} columns in its "
                                         f"header, {width} in its separator row")
                continue
            bad = [k for k in Q_COLUMNS if names.count(k) != 1]
            if bad:
                rep.error(p, at, "RC10", "a question batch (first column Q) needs the columns Question, Answer and "
                                         f"Decision, once each by that name; wrong: {', '.join(bad)}")
                continue
            col = {k: names.index(k) for k in Q_COLUMNS}
            for n, c in rows:
                if not c or not re.fullmatch(rf"Q-{ID}", c[0]):
                    continue
                if c[0] in out:
                    w = out[c[0]]["where"]
                    rep.error(p, n, "RC10", f"{c[0]} defined more than once (first at {w[0]}:{w[1]})")
                    continue
                if len(c) != len(head):
                    rep.error(p, n, "RC10", f"{c[0]} is a malformed row: {len(c)} cells under {len(head)} columns")
                    out[c[0]] = {"where": (p, n), "state": "malformed", "own": False, "recs": set()}
                    continue
                ans = re.sub(r"[*_`\"“”]", "", c[col["answer"]]).strip()
                if re.fullmatch(r"withdrawn\b.*", ans, re.I):
                    state = "withdrawn"
                elif re.search(rf"\bD-{ID}\b", c[col["decision"]]):
                    state = "answered"
                elif ans and not is_placeholder(ans) and not OPEN_ANSWER.fullmatch(ans):
                    state = "unrecorded"
                else:
                    state = "open"
                qtext = c[col["question"]]
                out[c[0]] = {"where": (p, n), "state": state, "own": bool(OWN_WORD.search(qtext)),
                             "recs": set(re.findall(rf"\bREC-{ID}\b", qtext))}
    return out


def question_blocks(q, rec, qs):
    """Why question q does not excuse card rec's role, or None when it does."""
    if q not in qs:
        return f"{q} not in the owner questions given"
    x = qs[q]
    where = f"{x['where'][0]}:{x['where'][1]}"
    if x["state"] == "malformed":
        return f"{q} is a malformed row ({where})"
    if x["state"] == "withdrawn":
        return f"{q} was withdrawn ({where}): name an owner, or cite a new open question"
    if x["state"] == "answered":
        return f"{q} is answered ({where}): write the owner it named, as Name, role"
    if x["state"] == "unrecorded":
        return (f"{q} has an answer but no recorded decision ({where}); reconcile it with the lead before "
                "updating the owner")
    if rec not in x["recs"] or not x["own"]:
        return f"{q} does not ask who owns {rec}: its Question cell must name {rec} and ask who owns it ({where})"
    return None


def check_cards(a):
    rep = Report()
    qs = owner_questions(a.owner_questions, rep) if a.owner_questions else None
    seen, named, verified, unverified = {}, 0, 0, 0
    for path in a.files:
        found, marker = cards(read(path))
        if marker and (not re.search(r"[^\W\d_]", marker[1]) or has_placeholder(marker[1])):
            rep.error(path, marker[0], "RC10", "**No recommendation cards.** without its reason: say why, on the same line")
        if marker and found:
            rep.error(path, marker[0], "RC10", f"**No recommendation cards.**, but the file has {len(found)} card(s)")
        if not found and not marker:
            rep.error(path, 1, "RC10", "no REC- card: a card opens with a table headed by its id, or a heading "
                                       "### REC-NN; a stage 6 with none says **No recommendation cards.** and why")
        for card in found:
            rec, n = card["id"], card["line"]
            if rec in seen:
                rep.error(path, n, "RC10", f"{rec} defined more than once (first at {seen[rec][0]}:{seen[rec][1]})")
                continue
            seen[rec] = (path, n)
            if not card["owners"]:
                rep.error(path, n, "RC10", f"{rec} has no **Owner.** line: a named person, as Name, role")
                continue
            if len(card["owners"]) > 1:
                rep.error(path, card["owners"][1][0], "RC10",
                          f"{rec} has more than one **Owner.** line (first at line {card['owners'][0][0]}): one owner per card")
                continue
            oln, owner = card["owners"][0]
            text = re.sub(r"[*`]", "", owner.translate(SEPARATORS)).strip().rstrip(".")
            qids = re.findall(rf"\bQ-{ID}\b", text)
            # the owner without its question ids, and the brackets they leave empty
            rest = re.sub(r"[(\[]\s*[)\]]", "", re.sub(rf"\s*[,;]?\s*\bQ-{ID}\b", "", text)).strip(" ,;")
            if has_placeholder(rest):
                rep.error(path, oln, "RC10", f"{rec} owner {text!r} is still a template placeholder: fill the name and the role")
                continue
            if is_named(rest):
                named += 1
                continue
            if not qids:
                rep.error(path, oln, "RC10", f"{rec} owner {text!r} is a role alone: write Name, role, or cite "
                                             "the open owner question (Q-) that asks who owns the card")
                continue
            if not re.search(r"[^\W\d_]", rest) or NO_ROLE.fullmatch(rest.strip(" ?.!")):
                rep.error(path, oln, "RC10", f"{rec} owner {text!r} cites a question and gives no role: write the "
                                             "owning role beside the Q-")
                continue
            if qs is None:
                unverified += 1
                if a.strict:
                    rep.error(path, oln, "RC10", f"{rec} owner {text!r}: the question is not verifiable without "
                                                 "--owner-questions (--strict)")
                else:
                    rep.note("Q- owner questions not verifiable: no owner questions given (--owner-questions)")
                continue
            why = [question_blocks(q, rec, qs) for q in qids]
            if None in why:
                verified += 1
                continue
            rep.error(path, oln, "RC10", f"{rec} owner {text!r} is a role alone, and no open owner question "
                                         f"asks who owns it: {'; '.join(why)}")
    for n in rep.notes:
        print(f"note: {n}")
    for e in rep.errors:
        print(e, file=sys.stderr)
    if not rep.errors:
        msg = f"✓ {len(seen)} card(s): {named} name their owner, {verified} wait on an open owner question (checked)"
        if unverified:
            msg += f", {unverified} cite a question not checked (no --owner-questions)"
        print(msg + ".")
    return 1 if rep.errors else 0


def main():
    ap = argparse.ArgumentParser(description="Check evidence catalogs, findings and the owners of recommendation cards.")
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("catalog", help="the evidence catalog in Markdown sources")
    c.add_argument("files", nargs="+")
    c.add_argument("--external", action="append", default=[], metavar="FILE",
                   help="a catalog kept apart: its entries resolve citations, it is not itself checked")
    f = sub.add_parser("findings", help="findings and the records they cite")
    f.add_argument("files", nargs="+", metavar="F-NNN.md")
    f.add_argument("--catalog", action="append", metavar="FILE", help="evidence catalog(s): E- entries")
    f.add_argument("--gaps", action="append", metavar="FILE", help="gap records: G- entries (the stage 3 report)")
    f.add_argument("--findings", metavar="DIR", help="all findings, for F- references (default: the folder of the first file)")
    f.add_argument("--owner-questions", metavar="FILE", help="the verdict batch: Finding, Verdict and Decision columns")
    f.add_argument("--decisions", metavar="FILE", help="the decision register: D- entries")
    r = sub.add_parser("cards", help="recommendation cards: a named owner")
    r.add_argument("files", nargs="+", metavar="recommendations.md")
    r.add_argument("--owner-questions", action="append", metavar="FILE",
                   help="owner question batches: Q, Question, Answer and Decision columns; an open question "
                        "naming the card excuses a role")
    r.add_argument("--strict", action="store_true",
                   help="fail a role whose question cannot be checked (no --owner-questions)")
    a = ap.parse_args()
    if a.cmd == "catalog":
        return 1 if check_catalog(a.files, a.external) else 0
    if a.cmd == "cards":
        return check_cards(a)
    return check_findings(a)


if __name__ == "__main__":
    sys.exit(main())
