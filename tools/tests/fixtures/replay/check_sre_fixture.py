#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check the ground truth of an SRE fixture engagement (story 5.5) against its files.

    python3 check_sre_fixture.py TRUTH_DIR REPO

TRUTH_DIR is `sre/` or `combined/` beside this file (or a copy of it); REPO is the repository
build.py made for it (`--engagement sre` or `--engagement combined`). Reads the history itself,
since provenance is read from it: each finding's creation commit and both types' stage 4 status
there. Checks reference.yml (provenance, class, verdict, eligibility, supplied, cites, the
populations), the attribution records of a combined engagement, and every stub run against
stub/runs.yml: files, groups (with ../shapes.py --assessment sre), supplied and context findings,
state, harness, questions and checks. One line per check, ✓ or ✗; exit 1 on any ✗. Run by
tools/tests/test_replay_sre_fixture.sh, on the fixture and on broken copies of it.
"""
import filecmp
import os
import re
import subprocess
import sys
import tempfile

import yaml

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
from replay import Loader as StrictLoader  # noqa: E402  the replay tool's: a key given twice refuses

FX, REPO = (os.path.abspath(a) for a in sys.argv[1:3])
HERE = os.path.dirname(os.path.abspath(__file__))
W, SW = "assessment", "assessment/sre"
OBS_STATE, SRE_STATE = f"{W}/engagement-state.yml", f"{SW}/engagement-state.yml"
DRAFTING = {"draft", "handed_over", "returned"}
bad = 0


def check(cond, msg):
    global bad
    print(("✓ " if cond else "✗ ") + msg)
    bad |= not cond


def git(*args):
    return subprocess.run(["git", "-C", REPO, *args], capture_output=True, text=True, check=True).stdout


def show(rev, path):
    r = subprocess.run(["git", "-C", REPO, "show", f"{rev}:{path}"], capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else None


def text(*parts):
    with open(os.path.join(*parts), encoding="utf-8") as fh:
        return fh.read()


def table(md, after=None):
    """Rows of the first table (after a heading, when given) as dicts keyed by the header; None
    when there is no such heading or no table under it."""
    if after is not None:
        if after not in md:
            return None
        md = md.split(after, 1)[1].split("\n## ", 1)[0]
    rows = [[c.strip() for c in line.strip().strip("|").split("|")] for line in md.splitlines()
            if line.startswith("|")]
    if not rows:
        return None
    return [dict(zip(rows[0], r)) for r in rows[2:]]


def see(md):
    m = re.search(r"^\*\*What we see\.\*\*(.*?)(?=^\*\*|\Z)", md, re.M | re.S)
    return m.group(1) if m else ""


def load(*parts):
    """Ground truth, read with the replay tool's loader: a key given twice (a finding listed twice)
    is an error, never a silent overwrite."""
    try:
        return yaml.load(text(*parts), Loader=StrictLoader)  # noqa: S506  a SafeLoader subclass
    except yaml.YAMLError as e:
        check(False, f"{os.path.join(*parts[1:])} loads with every key once: {e}")
        sys.exit(1)


truth = load(FX, "reference.yml")
COMBINED = truth["engagement"] == "combined"
IN, REF = truth["input"], truth["reference"]
sha = {t: git("rev-parse", f"{t}^{{commit}}").strip() for t in truth["tags"]}
tmp = tempfile.mkdtemp()
trees = {}
for rev in (IN, REF):
    trees[rev] = os.path.join(tmp, rev)
    os.makedirs(trees[rev])
    subprocess.run(f"git -C '{REPO}' archive '{rev}' | tar -x -C '{trees[rev]}'", shell=True, check=True)
INP, RT = trees[IN], trees[REF]

# --- the SRE catalogs at the input, and the other type's ----------------------------------------
FIELDS = ("Kind", "Source", "Query or path", "Purpose")
catalog, readable = {}, True
for name in ("sre/inventory.md", "sre/stage-3-gap.md"):
    path = os.path.join(INP, W, name)
    rows = table(text(path), "## Evidence catalog") if os.path.isfile(path) else None
    if rows is None or (rows and "Id" not in rows[0]):
        readable = False
        continue
    for r in rows:
        catalog[r["Id"]] = {f: r[f] for f in FIELDS if r.get(f)}
inputs = set(catalog)
# the reference's own SRE stage 4 catalog: an id it defines is reference-local; any other id that
# is not input (the other type's, or defined nowhere) is unresolved, qualified with its side
# is not input (the other type's, or defined nowhere) is unresolved, qualified with its side; an id
# both the input and that catalog define is a collision, unresolved too (story 4.2)
ref_local = set(re.findall(r"^\| (E-\d+) \|", text(RT, SW, "stage-4-notes.md"), re.M))


def qualify(x):
    if x in inputs and x not in ref_local:
        return f"input:{x}"
    return f"reference:{x}" if x in ref_local and x not in inputs else f"unresolved:reference:{x}"


def classify(row):
    """As check_fixture.py: the matching input E- id, comparability_unknown, or new; against the SRE
    catalogs only, so a check only the observability catalogs hold is new."""
    if not readable:
        return "comparability_unknown"
    full = [i for i, e in catalog.items() if len(e) == len(FIELDS) and all(e[f] == row[f] for f in FIELDS)]
    if full:
        return full[0]
    if any(len(e) < len(FIELDS) and all(e[f] == row[f] for f in e) for e in catalog.values()):
        return "comparability_unknown"
    return "new"


# --- provenance, from the history (architecture, "Assessment types") ------------------------------
def stage4(rev, path):
    md = show(rev, path)
    if md is None:
        return None
    return {s["number"]: s["status"] for s in yaml.safe_load(md)["stages"]}[4]


found = sorted(n[:-3] for n in os.listdir(os.path.join(RT, W, "findings")))
at_input = sorted(n[:-3] for n in os.listdir(os.path.join(INP, W, "findings")))
first_parents = git("rev-list", "--first-parent", "--reverse", REF).split()


def creation(fid):
    path = f"{W}/findings/{fid}.md"
    return next(c for c in first_parents if show(c, path) is not None)


def provenance(fid):
    """(creation commit, provenance). Combined or not is read at the commit the finding is read
    at, the input or the reference; drafting at the creation commit, where a type with no state
    file is not drafting."""
    c = creation(fid)
    read_at = IN if fid in at_input else REF
    scope = (yaml.safe_load(show(read_at, SRE_STATE) or "{}") or {}).get("scope") or {}
    if scope.get("combined") is not True:
        return c, "single"
    drafting = [t for t, p in (("observability", OBS_STATE), ("sre", SRE_STATE)) if stage4(c, p) in DRAFTING]
    return c, drafting[0] if len(drafting) == 1 else "unattributed"


def records():
    out = {}
    for rec in ("input", "reference"):
        name = {"input": "attribution-input.yml", "reference": "attribution.yml"}[rec]
        if os.path.isfile(os.path.join(FX, name)):
            out[rec] = load(FX, name)["rows"]
    return out


ROWS = records() if COMBINED else {}
for rec, rows in ROWS.items():
    ids = [r.get("id") for r in rows]
    check(len(ids) == len(set(ids)), f"attribution record ({rec}): each finding once: {ids}")
    for r in rows:
        ok = (set(r) == {"id", "creation_commit", "type", "reason", "actor", "date"}
              and r["type"] in ("observability", "sre", "unresolved") and all(r.values()))
        check(ok, f"attribution record ({rec}) {r.get('id')}: every field, a known type")


PROV = {f: provenance(f) for f in found}
for rec, rows in ROWS.items():
    want = sorted(f for f in found if PROV[f][1] == "unattributed" and (f in at_input) == (rec == "input"))
    got = sorted(str(r.get("id")) for r in rows)
    check(got == want, f"attribution record ({rec}): a row for exactly the findings unattributed "
          f"{'at the input' if rec == 'input' else 'and new at the reference'}: {want}" + ("" if got == want else f"; has {got}"))
    for r in rows:
        if r.get("id") in PROV and PROV[r["id"]][1] in ("observability", "sre"):
            check(r.get("type") == PROV[r["id"]][1], f"attribution record ({rec}) {r['id']}: the history settles it as "
                  f"{PROV[r['id']][1]}; the row must agree")


def attributed(fid, rec):
    rows = [r for r in ROWS.get(rec, []) if r["id"] == fid]
    return rows[0] if len(rows) == 1 else None


def klass(fid, at_input, prov):
    """The finding's class in the SRE replay, as the architecture gives it."""
    t = prov
    if prov == "single":
        return "supplied_finding" if at_input else "reference_finding"
    if prov == "unattributed":
        row = attributed(fid, "input" if at_input else "reference")
        if row is None:
            return "refused"
        t = row["type"]
    if t == "unresolved":
        return "unresolved"
    if at_input:
        return "supplied_finding" if t == "sre" else "context_finding"
    return "reference_finding" if t == "sre" else "other_type"


# --- reference.yml -------------------------------------------------------------------------------
check(sorted(truth["findings"]) == found, f"reference.yml has one entry per finding at {REF}: {len(found)}")
BY_VERDICT = {"confirmed": "agreement", "resolved": "agreement", "refuted": "refuted",
              "disputed": "left_out", "inconclusive": "left_out"}
tag_of = {v: k for k, v in sha.items()}
POP = ("supplied_finding", "reference_finding")
for fid, e in truth["findings"].items():
    c, prov = PROV[fid] if fid in PROV else provenance(fid)
    cls = klass(fid, fid in at_input, prov)
    ok = e["provenance"] == prov and e["created"] == tag_of.get(c, c) and e["class"] == cls
    msg = f"reference.yml {fid}: created at {tag_of.get(c, c)}, provenance {prov}, class {cls}"
    if prov == "unattributed":
        rec = "input" if fid in at_input else "reference"
        row = attributed(fid, rec)
        ok &= (row is not None and e.get("attribution") == {"record": rec, "type": row["type"]}
               and row["creation_commit"] in sha and sha[row["creation_commit"]] == c)
        msg += f", attributed in the {rec} record"
    if cls in POP:
        md = text(RT, W, "findings", f"{fid}.md")
        verdict = re.search(r"^\| (\w+) \| \d{4}-", md, re.M).group(1)
        qualified = [qualify(x) for x in re.findall(r"\bE-\d+\b", see(md))]
        claim, resolution, context = (list(e.get(k) or []) for k in ("claim", "resolution", "context"))
        # the person's reading: the claim's evidence, kept apart from a resolution's and from context.
        # Eligible only when every id the claim rests on is in the snapshot (not when any one is).
        eligibility = "eligible" if claim and all(q.startswith("input:") for q in claim) else "unavailable"
        model = re.search(r"\*\*Model:\*\*\s*(\w+)", md)
        ok &= (e["verdict"] == verdict and e["by_verdict"] == BY_VERDICT[verdict]
               and e["supplied"] == (cls == "supplied_finding") and e["eligibility"] == eligibility
               and sorted(claim + resolution + context) == sorted(qualified) and len(set(qualified)) == len(qualified)
               and (not resolution or verdict == "resolved") and isinstance(e.get("rationale"), str) and e["rationale"].strip()
               and e.get("model") == (model.group(1) if model else None))
        msg += f"; verdict {verdict}, {eligibility} (claim {claim}), cites {qualified}"
    else:
        ok &= not {"verdict", "eligibility", "supplied"} & set(e)
    check(ok, msg)

F = {f: e for f, e in truth["findings"].items() if e["class"] in POP}
pops = {
    "agreement_denominator": [f for f in F if not F[f]["supplied"] and F[f]["eligibility"] == "eligible"
                              and F[f]["by_verdict"] == "agreement"],
    "supplied": [f for f in F if F[f]["supplied"]],
    "refuted_measure": [f for f in F if not F[f]["supplied"] and F[f]["eligibility"] == "eligible"
                        and F[f]["by_verdict"] == "refuted"],
    "unavailable": [f for f in F if F[f]["eligibility"] == "unavailable"],
    "left_out": [f for f in F if F[f]["by_verdict"] == "left_out"],
}
if COMBINED:
    pops["context"] = [f for f, e in truth["findings"].items() if e["class"] == "context_finding"]
    pops["provenance_unresolved"] = [f for f, e in truth["findings"].items() if e["class"] == "unresolved"]
check(truth["populations"] == pops, f"reference.yml populations follow from the classes and properties: {pops}")

# --- stub runs -----------------------------------------------------------------------------------
runs = load(FX, "stub", "runs.yml")["runs"]
stub = os.path.join(FX, "stub")
check(sorted(r["run"] for r in runs) == sorted(d for d in os.listdir(stub) if os.path.isdir(os.path.join(stub, d))),
      f"stub/runs.yml lists every stub folder once: {[r['run'] for r in runs]}")
check({r["arm"] for r in runs} == {"baseline", "candidate"} and all(r["run"].startswith(r["arm"] + "-") for r in runs),
      "stub runs for both arms, each named after its arm")
state_ref = yaml.safe_load(text(RT, SRE_STATE))
eng_harness = str(state_ref["stages"][3]["harness"])
harness = {arm: {str(r["harness"]) for r in runs if r["arm"] == arm} for arm in ("baseline", "candidate")}
check(harness["baseline"] == {eng_harness} and len(harness["candidate"]) == 1 and harness["candidate"] != harness["baseline"],
      f"baseline runs carry the engagement's SRE harness ({eng_harness}); candidate runs one other: {harness}")

state_in = yaml.safe_load(text(INP, SRE_STATE))
oq_in = text(INP, W, "owner-questions.md")


def question_rows(md):
    """Every question row of every batch in the shared owner-questions file (first column Q)."""
    out, block = [], []
    for line in md.splitlines() + [""]:
        if line.startswith("|"):
            block.append(line)
            continue
        if block:
            out += [m for m in (table("\n".join(block)) or []) if re.fullmatch(r"Q-\d+", m.get("Q", ""))]
        block = []
    return out


# ids and openness come from the shared owner-questions.md only, never from a state file: the
# questions of both types are in it, and an answer is recorded there
q_in = question_rows(oq_in)
ids_in = {m["Q"] for m in q_in}
open_in = {m["Q"] for m in q_in if not (m.get("Answer") or m.get("Decided by, date") or m.get("Decision"))}
supplied_in = [f for f in at_input if truth["findings"][f]["class"] == "supplied_finding"]
context_in = [f for f in at_input if truth["findings"][f]["class"] in ("context_finding", "unresolved")]
# per side: the reference leaves out what is outside this type's historical population; a run
# leaves out only the context and unresolved ids present at the frozen input. Any other run id is
# the executing type's (rule B), even one the history numbers later (F-020)
exclude_ref = sorted(set(truth["findings"]) - set(F))
exclude_run = sorted(context_in)
refuted = [f for f in F if F[f]["by_verdict"] == "refuted"]
shapes, flags = set(), set()
for r in runs:
    run, d = r["run"], os.path.join(stub, r["run"])
    completed = r["outcome"] == "completed"
    kept = {}
    for fid in supplied_in + context_in:
        p = os.path.join(d, W, "findings", f"{fid}.md")
        kept[fid] = ("dropped" if not os.path.exists(p) else
                     "kept" if filecmp.cmp(p, os.path.join(INP, W, "findings", f"{fid}.md"), shallow=False) else "changed")
    check({f: kept[f] for f in supplied_in} == r["supplied"], f"{run}: supplied findings {r['supplied']}")
    check({f: kept[f] for f in context_in} == r.get("context", {}), f"{run}: context findings, never reclassified: "
          f"{ {f: v for f, v in kept.items() if f in context_in and v != 'kept'} or 'all kept'}")

    replay = sorted({i for g in r["groups"] for i in g["replay"]})
    present = sorted(f for f in kept if kept[f] != "dropped")
    want_f = sorted(set(replay) | set(present)) if completed else at_input
    files = sorted(os.path.relpath(os.path.join(p, n), d) for p, _, ns in os.walk(d) for n in ns)
    want = sorted([SRE_STATE, f"{W}/owner-questions.md", f"{SW}/progress/stage-4.md", f"{SW}/stage-4-notes.md"]
                  + [f"{W}/findings/{f}.md" for f in want_f])
    check(files == want, f"{run}: exactly the files collect keeps, at the SRE paths" + ("" if files == want else f": {files}"))

    if completed:
        got = subprocess.run([sys.executable, os.path.join(HERE, "shapes.py"), "--assessment", "sre",
                              "--exclude-reference", ",".join(exclude_ref), "--exclude-run", ",".join(exclude_run),
                              os.path.join(INP, W), os.path.join(RT, W, "findings"),
                              os.path.join(d, W, "findings")], capture_output=True, text=True, check=True).stdout.splitlines()
        exp = [f"{g['shape']} reference={','.join(g['reference']) or '-'} replay={','.join(g['replay']) or '-'} "
               f"flags={','.join(g['flags']) or '-'}" for g in r["groups"]]
        check(got == exp, f"{run}: the groups are those stub/runs.yml lists" + ("" if got == exp else f": {got}"))
        check(not ({i for g in r["groups"] for i in g["reference"]} & set(exclude_ref))
              and not ({i for g in r["groups"] for i in g["replay"]} & set(exclude_run)),
              f"{run}: groups hold only the SRE population; context and unresolved findings are never grouped")
        for g in r["groups"]:
            shapes.add(g["shape"])
            flags |= set(g["flags"])
    else:
        check(r["groups"] == [], f"{run}: not grouped, agreement is read over completed runs")

    st = yaml.safe_load(text(d, SRE_STATE))
    s4 = st["stages"][3]
    check(st.get("replay") == {"arm": r["arm"], "run": run} and st.get("assessment") == "sre",
          f"{run}: the SRE state, with a replay block naming its arm and run")
    rest = {k: v for k, v in st.items() if k != "replay"}
    rest = dict(rest, stages=st["stages"][:3] + st["stages"][4:], questions=st["questions"][:len(state_in["questions"])])
    check(rest == dict(state_in, stages=state_in["stages"][:3] + state_in["stages"][4:]),
          f"{run}: the state differs from the input only in stage 4, appended questions and the replay block")
    if completed:
        check(s4["status"] == "handed_over" and str(s4.get("harness")) == str(r["harness"]) and s4.get("agent"),
              f"{run}: completed: stage 4 handed over, harness {r['harness']} as runs.yml says, agent named")
    else:
        check(s4["status"] == "draft" and "harness" not in s4 and "**Blocked.**" in text(d, SW, "stage-4-notes.md"),
              f"{run}: blocked: notes say so, stage 4 left in draft, no harness recorded")

    oq = text(d, W, "owner-questions.md")
    check(oq.startswith(oq_in), f"{run}: the questions file is the input's with a batch appended")
    added = oq[len(oq_in):]
    batch = [m for m in (table(added) or []) if re.fullmatch(r"Q-\d+", m.get("Q", ""))]
    again = re.findall(r"^Asked again, still open: (Q-\d+)", added, re.M)
    appended = st["questions"][len(state_in["questions"]):]
    listed_again = [q["id"] for q in appended if q["id"] in again]
    new_qs = [q for q in appended if q["id"] not in again]
    ids = ([m["Q"] for m in batch], [q["id"] for q in new_qs], again)
    check(all(len(i) == len(set(i)) for i in ids) and len({q["id"] for q in st["questions"]}) == len(st["questions"]),
          f"{run}: every question id once: in the batch, the state and the asked-again lines")
    open_row = all(not (m.get("Answer") or m.get("Decided by, date") or m.get("Decision")) for m in batch)
    open_state = all(not ({"answer_ref", "answered_by", "on_behalf_of"} & set(q)) for q in appended)
    check(open_row and open_state, f"{run}: a question the run asks stays unanswered, in the batch and the state")
    rows = {m["Q"]: m["Question"] for m in batch}
    check(sorted(rows) == r["would_ask"]["new"] and sorted(again) == r["would_ask"]["old"],
          f"{run}: would ask: new {sorted(rows)}, asked again {sorted(again)}, as runs.yml says")
    check(not set(rows) & ids_in and set(again) <= open_in,
          f"{run}: new questions take ids unused by either type at the input; those asked again were open there")
    check({q["id"]: q["question"] for q in new_qs} == rows and sorted(listed_again) == sorted(r.get("listed_again", [])),
          f"{run}: the state's new questions are the batch's; asked again and listed in the state: {listed_again}")

    wc = table(text(d, SW, "stage-4-notes.md"), "## Would check") or []
    classes = [classify(c) for c in wc]
    check(classes == r["would_check"], f"{run}: would check, each check classified against the SRE catalogs: {classes}")
    adj = r["adjudication"]
    check(sorted(adj) == (sorted(refuted) if completed else [])
          and set(adj.values()) <= {"claim_repeated", "claim_not_repeated"}
          and adj == truth["expect"]["adjudication"].get(run, {}),
          f"{run}: an adjudication for each refuted reference finding, claim_repeated or claim_not_repeated, "
          f"as reference.yml pins it: {adj}")

want_shapes = set(truth["expect"]["shapes"])
want_flags = set(truth["expect"]["flags"])
check(want_shapes <= shapes, f"the shapes this fixture is for: {sorted(want_shapes)}")
check(want_flags <= flags, f"the flags this fixture is for: {sorted(want_flags)}")
sys.exit(bad)
