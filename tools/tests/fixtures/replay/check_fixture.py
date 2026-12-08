#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check the fixture's expectations against what its files say.

    python3 check_fixture.py FIXTURE_DIR INPUT_TREE REFERENCE_TREE

FIXTURE_DIR is this folder (or a copy of it); INPUT_TREE and REFERENCE_TREE are the built
repository extracted at the tags `input` and `reference`. Checks reference.yml against the
reference findings, and every stub run against stub/runs.yml: its files, groups, supplied
findings, state, harness, questions and checks. One line per check, ✓ or ✗; exit 1 on any ✗.
Run by tools/tests/test_replay_fixture.sh, on the fixture and on broken copies of it.
"""
import filecmp
import os
import re
import subprocess
import sys

import yaml

FX, INP, REF = (os.path.abspath(a) for a in sys.argv[1:4])
W = "assessment"
bad = 0


def check(cond, msg):
    global bad
    print(("✓ " if cond else "✗ ") + msg)
    bad |= not cond


def text(*parts):
    with open(os.path.join(*parts), encoding="utf-8") as fh:
        return fh.read()


def table(md, after=None):
    """Rows of the first table (after a heading, when given) as dicts keyed by the header; None
    when there is no such heading or no table under it, [] for a table with a header only."""
    if after is not None:
        if after not in md:
            return None
        md = md.split(after, 1)[1].split("\n## ", 1)[0]
    rows = [[c.strip() for c in line.strip().strip("|").split("|")] for line in md.splitlines()
            if line.startswith("|")]
    if not rows:
        return None
    head = rows[0]
    return [dict(zip(head, r)) for r in rows[2:]]


def see(md):
    m = re.search(r"^\*\*What we see\.\*\*(.*?)(?=^\*\*|\Z)", md, re.M | re.S)
    return m.group(1) if m else ""


# --- the input's catalogs -------------------------------------------------------------------
FIELDS = ("Kind", "Source", "Query or path", "Purpose")
catalog = {}                # E- id -> {field: value} for the fields the catalog states
readable = True             # False when a catalog cannot be read: no file, heading, table or Id column
for name in ("scan.md", "stage-3-gap.md"):
    path = os.path.join(INP, W, name)
    rows = table(text(path), "## Evidence catalog") if os.path.isfile(path) else None
    if rows is None or (rows and "Id" not in rows[0]):
        readable = False
        continue
    for r in rows:      # a readable catalog may be empty: then nothing matches and a check is new
        catalog[r["Id"]] = {f: r[f] for f in FIELDS if r.get(f)}
inputs = set(catalog)


def classify(check_row):
    """The class of one would-check against the input's catalogs, in the amended plan's order:
    the matching E- id (not new) when an entry matches on all four fields; comparability_unknown
    when an entry leaves a field unstated and no stated field differs; else new. Unreadable
    catalogs give comparability_unknown. Nothing is inferred from an entry's name."""
    if not readable:
        return "comparability_unknown"
    full = [i for i, e in catalog.items() if len(e) == len(FIELDS) and all(e[f] == check_row[f] for f in FIELDS)]
    if full:
        return full[0]
    if any(len(e) < len(FIELDS) and all(e[f] == check_row[f] for f in e) for e in catalog.values()):
        return "comparability_unknown"
    return "new"

# --- reference.yml ----------------------------------------------------------------------------
ref = yaml.safe_load(text(FX, "reference.yml"))
found = sorted(n[:-3] for n in os.listdir(os.path.join(REF, W, "findings")))
check(sorted(ref["findings"]) == found, f"reference.yml has one entry per reference finding: {found}")
supplied_in = sorted(n[:-3] for n in os.listdir(os.path.join(INP, W, "findings")))
BY_VERDICT = {"confirmed": "agreement", "resolved": "agreement", "refuted": "refuted",
              "disputed": "left_out", "inconclusive": "left_out"}
for fid, e in ref["findings"].items():
    md = text(REF, W, "findings", f"{fid}.md")
    verdict = re.search(r"^\| (\w+) \| \d{4}-", md, re.M).group(1)
    cited = re.findall(r"\bE-\d+\b", see(md))
    qualified = [f"input:{c}" if c in inputs else f"reference:{c}" for c in cited]
    claim = [c for c in qualified if c.startswith("input:")]
    eligibility = "eligible" if claim else "unavailable"
    later = [c for c in qualified if not c.startswith("input:")]
    ok = (e["verdict"] == verdict and e["by_verdict"] == BY_VERDICT[verdict]
          and e["supplied"] == (fid in supplied_in) and e["eligibility"] == eligibility
          and sorted(e["cites"]) == sorted(qualified))
    if eligibility == "eligible" and later:
        ok &= e.get("later_evidence") == {"ids": later, "in_input": False}
    check(ok, f"reference.yml {fid}: verdict {verdict}, {eligibility}, supplied {fid in supplied_in}, cites {qualified}")
F = ref["findings"]
pops = {
    "agreement_denominator": [f for f in F if not F[f]["supplied"] and F[f]["eligibility"] == "eligible"
                              and F[f]["by_verdict"] == "agreement"],
    "supplied": [f for f in F if F[f]["supplied"]],
    "refuted_measure": [f for f in F if not F[f]["supplied"] and F[f]["eligibility"] == "eligible"
                        and F[f]["by_verdict"] == "refuted"],
    "unavailable": [f for f in F if F[f]["eligibility"] == "unavailable"],
    "left_out": [f for f in F if F[f]["by_verdict"] == "left_out"],
}
check(ref["populations"] == pops, f"reference.yml populations follow from the three properties: {pops}")
check(F["F-008"]["eligibility"] == "eligible" and F["F-008"]["later_evidence"]["ids"] == ["reference:E-402"]
      and "E-402" not in inputs, "F-008: the claim is reproducible from E-309; the resolution (E-402) is not in the input")

# --- stub runs --------------------------------------------------------------------------------
runs = yaml.safe_load(text(FX, "stub", "runs.yml"))["runs"]
names = [r["run"] for r in runs]
stub = os.path.join(FX, "stub")
check(sorted(names) == sorted(d for d in os.listdir(stub) if os.path.isdir(os.path.join(stub, d))),
      f"stub/runs.yml lists every stub folder once: {names}")
check({r["arm"] for r in runs} == {"baseline", "candidate"} and all(r["run"].startswith(r["arm"] + "-") for r in runs),
      "stub runs for both arms, each named after its arm")
check([r["run"] for r in runs if r["outcome"] == "blocked"] == ["baseline-2"]
      and all(r["outcome"] in ("completed", "blocked") for r in runs), "one blocked run, baseline-2; the rest completed")
state_ref = yaml.safe_load(text(REF, W, "engagement-state.yml"))
engagement_harness = str(state_ref["stages"][3]["harness"])
harness = {arm: {str(r["harness"]) for r in runs if r["arm"] == arm} for arm in ("baseline", "candidate")}
check(harness["baseline"] == {engagement_harness} and len(harness["candidate"]) == 1
      and harness["candidate"] != harness["baseline"],
      f"baseline runs carry the engagement's harness ({engagement_harness}); candidate runs one other: {harness}")

state_in = yaml.safe_load(text(INP, W, "engagement-state.yml"))
oq_in = text(INP, W, "owner-questions.md")
ids_in = {q["id"] for q in state_in["questions"]}
open_in = {q["id"] for q in state_in["questions"] if "answer_ref" not in q}
shapes, flags, adjudications = set(), set(), set()
for r in runs:
    run, d = r["run"], os.path.join(stub, r["run"])
    completed = r["outcome"] == "completed"
    replay_ids = sorted({i for g in r["groups"] for i in g["replay"]})
    want_findings = replay_ids if completed else supplied_in
    files = sorted(os.path.relpath(os.path.join(p, n), d) for p, _, ns in os.walk(d) for n in ns)
    want = sorted(f"{W}/{f}" for f in ["engagement-state.yml", "owner-questions.md", "progress/stage-4.md",
                                        "stage-4-notes.md"] + [f"findings/{f}.md" for f in want_findings])
    check(files == want, f"{run}: exactly the files collect keeps, in the engagement's layout"
          + ("" if files == want else f": {files}"))

    if completed:
        got = subprocess.run([sys.executable, os.path.join(FX, "shapes.py"), os.path.join(INP, W),
                              os.path.join(REF, W, "findings"), os.path.join(d, W, "findings")],
                             capture_output=True, text=True, check=True).stdout.splitlines()
        exp = [f"{g['shape']} reference={','.join(g['reference']) or '-'} replay={','.join(g['replay']) or '-'} "
               f"flags={','.join(g['flags']) or '-'}" for g in r["groups"]]
        check(got == exp, f"{run}: the groups are those stub/runs.yml lists" + ("" if got == exp else f": {got}"))
        for g in r["groups"]:
            shapes.add(g["shape"])
            flags |= set(g["flags"])
    else:
        check(r["groups"] == [], f"{run}: not grouped, agreement is read over completed runs")

    kept = {}
    for f in supplied_in:
        p = os.path.join(d, W, "findings", f"{f}.md")
        kept[f] = ("dropped" if not os.path.exists(p) else
                   "kept" if filecmp.cmp(p, os.path.join(INP, W, "findings", f"{f}.md"), shallow=False) else "changed")
    check(kept == r["supplied"], f"{run}: supplied findings {kept}")

    st = yaml.safe_load(text(d, W, "engagement-state.yml"))
    s4 = st["stages"][3]
    check(st.get("replay") == {"arm": r["arm"], "run": run}, f"{run}: the replay block names its arm and run")
    rest = {k: v for k, v in st.items() if k != "replay"}
    rest = dict(rest, stages=st["stages"][:3] + st["stages"][4:], questions=st["questions"][:len(state_in["questions"])])
    base = dict(state_in, stages=state_in["stages"][:3] + state_in["stages"][4:])
    check(rest == base, f"{run}: the state differs from the input only in stage 4, new questions and the replay block")
    if completed:
        check(s4["status"] == "handed_over" and str(s4.get("harness")) == str(r["harness"]) and s4.get("agent"),
              f"{run}: completed: stage 4 handed over, harness {r['harness']} as runs.yml says, agent named")
    else:
        check(s4["status"] == "draft" and "harness" not in s4 and "**Blocked.**" in text(d, W, "stage-4-notes.md"),
              f"{run}: blocked: notes say so, stage 4 left in draft, no harness recorded")

    oq = text(d, W, "owner-questions.md")
    check(oq.startswith(oq_in), f"{run}: the questions file is the input's with a batch appended")
    added = oq[len(oq_in):]
    batch = [m for m in (table(added) or []) if re.fullmatch(r"Q-\d+", m.get("Q", ""))]
    again = re.findall(r"^Asked again, still open: (Q-\d+)", added, re.M)
    new_qs = st["questions"][len(state_in["questions"]):]
    ids = ([m["Q"] for m in batch], [q["id"] for q in new_qs], again)
    check(all(len(i) == len(set(i)) for i in ids) and len({q["id"] for q in st["questions"]}) == len(st["questions"]),
          f"{run}: every question id once: in the batch, the state and the asked-again lines")
    open_row = all(not (m.get("Answer") or m.get("Decided by, date") or m.get("Decision")) for m in batch)
    open_state = all(not ({"answer_ref", "answered_by", "on_behalf_of"} & set(q)) for q in new_qs)
    check(open_row and open_state, f"{run}: a question the run asks stays unanswered, in the batch and the state")
    rows = {m["Q"]: m["Question"] for m in batch}
    new_state = {q["id"]: q["question"] for q in new_qs}
    check(sorted(rows) == r["would_ask"]["new"] and sorted(again) == r["would_ask"]["old"],
          f"{run}: would ask: new {sorted(rows)}, asked again {sorted(again)}, as runs.yml says")
    check(not set(rows) & ids_in and set(again) <= open_in,
          f"{run}: new questions take ids unused at the input; those asked again were open there")
    check(new_state == rows, f"{run}: the state's new questions are the batch's, id and wording")

    wc = table(text(d, W, "stage-4-notes.md"), "## Would check") or []
    classes = [classify(c) for c in wc]
    check(classes == r["would_check"], f"{run}: would check, each check classified: {classes}")
    adjudications |= set(r["adjudication"].values())
    refuted = [f for f in F if F[f]["by_verdict"] == "refuted"]
    check(sorted(r["adjudication"]) == (refuted if completed else []),
          f"{run}: an adjudication expectation for each refuted reference finding")

check(shapes == {"one_to_one", "split", "merge", "ambiguous", "new", "missing", "malformed"}, f"every shape: {sorted(shapes)}")
check(flags == {"severity_differs", "dimension_differs", "model_differs", "function_differs", "evidence_missing",
                "evidence_added"}, f"every flag: {sorted(flags)}")
check(adjudications == {"claim_repeated", "claim_not_repeated"}, "the refuted claim is repeated in some runs, not in others")
sys.exit(bad)
