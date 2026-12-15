#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""The fixture's own reading of the grouping rules, so its test can show each stub run has the
shapes stub/runs.yml promises. Not the replay tool: story 4.2 owns grouping, and its tests
replace this check. Rules: planning/replay/03-architecture.md, "Grouping".

    python3 shapes.py [--assessment sre] [--exclude F-NNN,...] INPUT_DIR REFERENCE_FINDINGS_DIR RUN_FINDINGS_DIR

INPUT_DIR is the working folder at the input commit; its catalogs (`scan.md`, `stage-3-gap.md`)
are the only evidence both sides share. Every other E- id is qualified by where it was written
(`reference:` or `run:`), so the same number on the two sides is not the same evidence (the
amended architecture, "Evidence identity"). Prints one line per group: shape, reference ids,
replay ids, flags.

With --assessment sre (story 5.5) the shared catalogs are the SRE type's (`sre/inventory.md`,
`sre/stage-3-gap.md`), the unit is an `S-` id that is a row of `sre/service-catalogue.md` at the
input (an `S-` id not there gives no unit), and the flag is unit_differs. An E- id the
observability type's catalogs define at the input (`scan.md`, `stage-3-gap.md`,
`stage-4-notes.md`) and the SRE ones do not is `unresolved:` and joins nothing; it still makes
the finding cite evidence, so it is not malformed. --exclude leaves findings out on both sides:
the context and unresolved findings of a combined engagement, which are never grouped.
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


def ids_in(input_dir, names):
    ids = set()
    for name in names:
        path = os.path.join(input_dir, name)
        if os.path.isfile(path):
            ids |= set(re.findall(r"^\| (E-\d+) \|", open(path, encoding="utf-8").read(), re.M))
    return ids


def shared(input_dir):
    if SRE:
        return ids_in(input_dir, ("sre/inventory.md", "sre/stage-3-gap.md"))
    return ids_in(input_dir, ("scan.md", "stage-3-gap.md"))


def read(folder, side, inputs, exclude=()):
    out = {}
    for name in sorted(os.listdir(folder)):
        if not re.fullmatch(r"F-\d+\.md", name) or name[:-3] in exclude:
            continue
        text = open(os.path.join(folder, name), encoding="utf-8").read()
        see = para(text, "What we see")
        sev = re.search(r"^\*\*Severity:\*\*\s*(P[123])", text, re.M)
        model = re.search(r"\*\*Model:\*\*\s*(\w+)(.*)$", text, re.M)
        cited = E.findall(see)
        out[name[:-3]] = {
            "functions": set(UNIT.findall(see)) & UNITS if SRE else set(FN.findall(see)),
            "evidence": {f"input:{e}" if e in inputs else f"{side}:{e}" for e in cited if e not in OTHER},
            "cites": bool(cited),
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
        if rs and not run[rs[0]]["cites"]:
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
                flags.append("unit_differs" if SRE else "function_differs")
            if side(cs, ref, "evidence") - side(rs, run, "evidence"):
                flags.append("evidence_missing")
            if side(rs, run, "evidence") - side(cs, ref, "evidence"):
                flags.append("evidence_added")
        out.append((shape, cs, rs, flags))
    return sorted(out, key=lambda g: (g[1] or ["~"], g[2]))


SRE = False
UNIT = re.compile(r"\bS-\d+\b")
UNITS: set = set()          # S- ids that are rows of the SRE catalogue at the input
OTHER: set = set()          # E- ids only the other type's catalogs define: unresolved, never joined


def main():
    global SRE, UNITS, OTHER
    args, exclude = sys.argv[1:], set()
    while args and args[0].startswith("--"):
        if args[0] == "--assessment" and args[1] == "sre":
            SRE = True
        elif args[0] == "--exclude":
            exclude = set(filter(None, args[1].split(",")))
        else:
            sys.exit(f"shapes.py: unknown option {args[0]}")
        args = args[2:]
    inputs = shared(args[0])
    if SRE:
        cat = os.path.join(args[0], "sre/service-catalogue.md")
        UNITS = set(re.findall(r"^\| (S-\d+) \|", open(cat, encoding="utf-8").read(), re.M))
        OTHER = ids_in(args[0], ("scan.md", "stage-3-gap.md", "stage-4-notes.md")) - inputs
    ref, run = read(args[1], "reference", inputs, exclude), read(args[2], "run", inputs, exclude)
    for shape, cs, rs, flags in groups(ref, run):
        print(f"{shape} reference={','.join(cs) or '-'} replay={','.join(rs) or '-'} flags={','.join(flags) or '-'}")


if __name__ == "__main__":
    main()
