#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""The fixture's own reading of the grouping rules, so its test can show each stub run has the
shapes stub/runs.yml promises. Not the replay tool: story 4.2 owns grouping, and its tests
replace this check. Rules: planning/replay/03-architecture.md, "Grouping".

    python3 shapes.py INPUT_DIR REFERENCE_FINDINGS_DIR RUN_FINDINGS_DIR

INPUT_DIR is the working folder at the input commit; its catalogs (`scan.md`, `stage-3-gap.md`)
are the only evidence both sides share. Every other E- id is qualified by where it was written
(`reference:` or `run:`), so the same number on the two sides is not the same evidence (the
amended architecture, "Evidence identity"). Prints one line per group: shape, reference ids,
replay ids, flags.
"""
import itertools
import os
import re
import sys

E = re.compile(r"\bE-\d+\b")
FN = re.compile(r"\bJ\d+\.\d+\b")


def para(text, label):
    m = re.search(rf"^\*\*{label}\.\*\*(.*?)(?=^\*\*|\Z)", text, re.M | re.S)
    return m.group(1) if m else ""


def shared(input_dir):
    ids = set()
    for name in ("scan.md", "stage-3-gap.md"):
        ids |= set(re.findall(r"^\| (E-\d+) \|", open(os.path.join(input_dir, name), encoding="utf-8").read(), re.M))
    return ids


def read(folder, side, inputs):
    out = {}
    for name in sorted(os.listdir(folder)):
        if not re.fullmatch(r"F-\d+\.md", name):
            continue
        text = open(os.path.join(folder, name), encoding="utf-8").read()
        see = para(text, "What we see")
        sev = re.search(r"^\*\*Severity:\*\*\s*(P[123])", text, re.M)
        model = re.search(r"\*\*Model:\*\*\s*(\w+)(.*)$", text, re.M)
        out[name[:-3]] = {
            "functions": set(FN.findall(see)),
            "evidence": {f"input:{e}" if e in inputs else f"{side}:{e}" for e in E.findall(see)},
            "severity": sev.group(1) if sev else None,
            "model": model.group(1) if model else None,
            "dimension": model.group(2).strip(" ,") if model else None,
        }
    return out


def joined(r, c):
    shared = r["evidence"] & c["evidence"]
    if r["functions"] & c["functions"] and shared:
        return True
    union = r["evidence"] | c["evidence"]
    return bool(union) and len(shared) / len(union) >= 0.5


def groups(ref, run):
    nodes = [("C", i) for i in sorted(ref)] + [("R", i) for i in sorted(run)]
    adj = {n: set() for n in nodes}
    for (ci, c), (ri, r) in itertools.product(ref.items(), run.items()):
        if r["evidence"] and joined(r, c):
            adj[("C", ci)].add(("R", ri))
            adj[("R", ri)].add(("C", ci))
    seen, out = set(), []
    for n in nodes:
        if n in seen:
            continue
        comp, todo = set(), [n]
        while todo:
            x = todo.pop()
            if x not in comp:
                comp.add(x)
                todo += adj[x]
        seen |= comp
        cs = sorted(i for s, i in comp if s == "C")
        rs = sorted(i for s, i in comp if s == "R")
        if rs and not run[rs[0]]["evidence"]:
            shape = "malformed"
        elif not rs:
            shape = "missing"
        elif not cs:
            shape = "new"
        elif len(cs) == 1 and len(rs) == 1:
            shape = "one_to_one"
        elif len(cs) == 1 and all(adj[("R", r)] == {("C", cs[0])} for r in rs):
            shape = "split"
        elif len(rs) == 1 and all(adj[("C", c)] == {("R", rs[0])} for c in cs):
            shape = "merge"
        else:
            shape = "ambiguous"
        flags = []
        if cs and rs and shape != "malformed":
            members = [ref[c] for c in cs] + [run[r] for r in rs]
            for key in ("severity", "dimension", "model"):
                if len({m[key] for m in members}) > 1:
                    flags.append(f"{key}_differs")
            side = lambda ids, src, key: set().union(*(src[i][key] for i in ids))  # noqa: E731
            if side(cs, ref, "functions") != side(rs, run, "functions"):
                flags.append("function_differs")
            if side(cs, ref, "evidence") - side(rs, run, "evidence"):
                flags.append("evidence_missing")
            if side(rs, run, "evidence") - side(cs, ref, "evidence"):
                flags.append("evidence_added")
        out.append((shape, cs, rs, flags))
    return sorted(out, key=lambda g: (g[1] or ["~"], g[2]))


def main():
    inputs = shared(sys.argv[1])
    ref, run = read(sys.argv[2], "reference", inputs), read(sys.argv[3], "run", inputs)
    for shape, cs, rs, flags in groups(ref, run):
        print(f"{shape} reference={','.join(cs) or '-'} replay={','.join(rs) or '-'} flags={','.join(flags) or '-'}")


if __name__ == "__main__":
    main()
