#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for the replay fixture (fixtures/replay/): the builder makes the same repository twice;
# its tags tell one engagement (stages 1 to 3 confirmed at `input`, stage 4 first confirmed at
# `reference`, a re-opened stage on each side, the leave and its withdrawal); the state file
# lints at every commit against the one before; the findings pass recordcheck with every verdict;
# the stub runs of both arms have the shapes stub/runs.yml promises. No network.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
kit="$here/../.."
fx="$here/fixtures/replay"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "✓ $*"; }
ko() { echo "✗ $*"; fail=1; }
run() { set +e; out="$("$@" 2>&1)"; code=$?; set -e; }
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null

E="$T/eng"
run "$fx/build.sh" "$E"
[ $code -eq 0 ] && ok "the builder runs" || { ko "build.sh: exit $code: $out"; exit 1; }
run "$fx/build.sh" "$T/again"
[ "$(git -C "$E" rev-parse withdrawn leave)" = "$(git -C "$T/again" rev-parse withdrawn leave)" ] \
  && ok "deterministic: a second build has the same commits" || ko "two builds differ"
run "$fx/build.sh" "$E"
[ $code -eq 2 ] && ok "refuses a destination that is not empty" || ko "non-empty destination: exit $code"

tags="stage3-reopened input stage4-draft stage4-returned stage4-handed-over reference stage4-reopened reconfirmed leave withdrawn"
missing=""; for t in $tags; do git -C "$E" rev-parse -q --verify "refs/tags/$t" >/dev/null || missing="$missing $t"; done
[ -z "$missing" ] && ok "tags: $tags" || ko "tags missing:$missing"
git -C "$E" merge-base --is-ancestor input reference && ok "input is an ancestor of reference" || ko "input not an ancestor of reference"
git -C "$E" merge-base --is-ancestor reference reconfirmed && ok "reference is an ancestor of reconfirmed" || ko "reference not before reconfirmed"
! git -C "$E" merge-base --is-ancestor withdrawn main && [ "$(git -C "$E" rev-parse --abbrev-ref HEAD)" = main ] \
  && ok "the withdrawal is on a side branch; main is checked out" || ko "withdrawal on main, or main not checked out"
[ -z "$(git -C "$E" status --porcelain)" ] && ok "the working tree is clean" || ko "uncommitted files after the build"

# The state file lints at every commit, against the commit before (--since), with the register.
lint_out=""
for c in $(git -C "$E" rev-list --reverse --all); do
  git -C "$E" checkout -q "$c"
  p="$(git -C "$E" rev-list --parents -n1 "$c" | awk '{print $2}')"
  args=(lint "$E/assessment/engagement-state.yml" --decisions "$E/decisions.md")
  [ -n "$p" ] && args+=(--since "$p")
  run python3 "$kit/tools/stagegate.py" "${args[@]}"
  [ $code -eq 0 ] && [ -z "$out" ] || lint_out="$lint_out$(git -C "$E" log -1 --format=%s "$c"): $out"$'\n'
done
git -C "$E" checkout -q main
[ -z "$lint_out" ] && ok "stagegate lint, with --decisions and --since the commit before, is clean at every commit" \
  || ko "stagegate lint: $lint_out"
for t in input reference reconfirmed; do
  git -C "$E" checkout -q "$t"
  run python3 "$kit/tools/stagegate.py" check "$E/assessment/engagement-state.yml" 4 --decisions "$E/decisions.md"
  [ $code -eq 0 ] && ok "stagegate check 4 opens at $t" || ko "check 4 at $t: $out"
done
git -C "$E" checkout -q main

# Statuses, boundaries, files and registers at the tags.
python3 - "$E" <<'PY' || fail=1
import re, subprocess, sys
import yaml
E = sys.argv[1]
bad = 0
def ok(m): print(f"✓ {m}")
def ko(m):
    global bad
    bad = 1
    print(f"✗ {m}")
def show(rev, path):
    r = subprocess.run(["git", "-C", E, "show", f"{rev}:{path}"], capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else None
def files(rev):
    return subprocess.run(["git", "-C", E, "ls-tree", "-r", "--name-only", rev], capture_output=True, text=True,
                          check=True).stdout.split()
def status(rev):
    doc = yaml.safe_load(show(rev, "assessment/engagement-state.yml"))
    return {s["number"]: s["status"] for s in doc["stages"]}
def check(cond, m):
    (ok if cond else ko)(m)

s = status("input")
check(all(s[n] == "confirmed" for n in (1, 2, 3)) and s[4] == "not_started", f"at input stages 1-3 confirmed, 4 not started: {s}")
check(status("reference")[4] == "confirmed", "at reference stage 4 is confirmed")
check(status("stage3-reopened")[3] == "returned", "at stage3-reopened stage 3 is returned, before the input")
check(status("stage4-reopened")[4] == "returned" and status("reconfirmed")[4] == "confirmed",
      "after reference stage 4 is re-opened, then confirmed a second time at reconfirmed")
check(status("stage4-draft")[4] == "draft" and status("stage4-returned")[4] == "returned"
      and status("stage4-handed-over")[4] == "handed_over", "stage 4 drafted, returned and handed over before reference")

def confirmations(a, b):
    revs = subprocess.run(["git", "-C", E, "rev-list", "--reverse", f"{a}..{b}"], capture_output=True, text=True,
                          check=True).stdout.split()
    out, prev = [], status(a)[4]
    for r in revs:
        cur = status(r)[4]
        if cur == "confirmed" and prev != "confirmed":
            out.append(r)
        prev = cur
    return out
ref = subprocess.run(["git", "-C", E, "rev-parse", "reference", "reconfirmed"], capture_output=True, text=True).stdout.split()
check(confirmations("input", "reference") == ref[:1], "reference is the first confirmation of stage 4 after input")
check(confirmations("input", "reconfirmed") == ref, "reconfirmed is a second confirmation: a reference there must be refused")

inp = files("input")
s4 = [f for f in inp if f.endswith(("stage-4-notes.md", "progress/stage-4.md", "reviews/stage-4-round-1.md"))]
found = sorted(f for f in inp if f.startswith("assessment/findings/"))
check(not s4 and found == ["assessment/findings/F-001.md", "assessment/findings/F-002.md"],
      "at input no stage 4 output; findings are the supplied F-001 and F-002")
check(all("| assumption |" in show("input", f) for f in found), "the supplied findings are assumptions at input")
need = ["assessment/spec/observability-spec.yml", "assessment/stage-3-gap.md", "assessment/scan.md", "assessment/exports/",
        "facts.md", "decisions.md", "assessment/owner-questions.md", "assessment/engagement-state.yml"]
miss = [n for n in need if not any(f == n or f.startswith(n) for f in inp)]
check(not miss, "at input the files of stage 4's Inputs exist: spec, gap, scan, exports, facts, register, questions, state"
      + (f"; missing {miss}" if miss else ""))
d4 = files("stage4-draft")
check("assessment/stage-4-notes.md" in d4 and "assessment/findings/F-003.md" in d4,
      "at stage4-draft stage 4 outputs exist: a late input boundary")
cats = [f for f in inp if f.endswith(("scan.md", "stage-3-gap.md"))]
eids = set()
for f in cats:
    eids |= set(re.findall(r"^\| (E-\d+) \|", show("input", f), re.M))
check({"E-101", "E-303", "E-311"} <= eids, f"evidence catalogs at input: {len(eids)} E- ids in {len(cats)} files")

verdicts = {}
for f in (f for f in files("reference") if f.startswith("assessment/findings/F-")):
    t = show("reference", f)
    verdicts[f.rsplit("/", 1)[1][:-3]] = re.search(r"^\| (\w+) \| \d{4}-", t, re.M).group(1)
check(set(verdicts.values()) == {"confirmed", "resolved", "refuted", "disputed", "inconclusive"},
      f"every verdict at reference: {sorted(set(verdicts.values()))}")
fun = {}
for fid, v in verdicts.items():
    if v == "confirmed":
        see = re.search(r"\*\*What we see\.\*\*(.*)", show("reference", f"assessment/findings/{fid}.md")).group(1)
        for j in re.findall(r"\bJ\d+\.\d+\b", see):
            fun.setdefault(j, []).append(fid)
check(any(len(v) >= 2 for v in fun.values()), f"two confirmed findings share a function: {fun}")
check(show("reference", "assessment/findings/F-004.md") != show("reconfirmed", "assessment/findings/F-004.md"),
      "F-004 differs between reference and reconfirmed: the reference is read at its own commit")

def ids(rev):
    return re.findall(r"^\| (D-\d+) \|", show(rev, "decisions.md"), re.M)
check(len(ids("leave")) == len(set(ids("leave"))), "decision ids are unique in the register")
leave = show("leave", "decisions.md")
fields = ["Purpose", "Store", "Processing environment", "model provider", "Who may run", "Data categories", "Delete by", "Deletion"]
check("D-14" in ids("leave") and all(f in leave for f in fields), "the retention decision D-14 names the fields of FR1")
check("D-15" in ids("withdrawn") and "D-15" not in ids("leave") and "D-14" not in ids("reference"),
      "the withdrawal D-15 only at withdrawn; no leave at reference")
sys.exit(bad)
PY

# Findings pass recordcheck: the supplied ones at input, all nine at reference.
rc() {  # rc REV: recordcheck on the findings at REV, with the catalogs, gaps, questions and register
  local d="$T/at-$1"; mkdir -p "$d"; git -C "$E" archive "$1" | tar -x -C "$d"
  local cat=(--catalog "$d/assessment/scan.md" --catalog "$d/assessment/stage-3-gap.md")
  [ -f "$d/assessment/stage-4-notes.md" ] && cat+=(--catalog "$d/assessment/stage-4-notes.md")
  run python3 "$kit/tools/recordcheck.py" findings "$d"/assessment/findings/F-*.md "${cat[@]}" \
    --gaps "$d/assessment/stage-3-gap.md" --owner-questions "$d/assessment/owner-questions.md" --decisions "$d/decisions.md"
}
rc input; [ $code -eq 0 ] && ! grep -q "^note:" <<<"$out" && ok "recordcheck passes the supplied findings at input" || ko "recordcheck at input: $out"
rc reference; [ $code -eq 0 ] && ! grep -q "^note:" <<<"$out" && ok "recordcheck passes every finding at reference, every record given" || ko "recordcheck at reference: $out"
python3 "$kit/tools/speclint.py" "$T/at-input/assessment/spec/observability-spec.yml" >/dev/null 2>&1 \
  && ok "speclint passes the spec at input" || ko "speclint at input"

# Stub runs: both arms, the shapes promised, outputs consistent with the input.
python3 - "$fx" "$T/at-input" "$T/at-reference" <<'PY' || fail=1
import filecmp, os, re, subprocess, sys
import yaml
fx, inp, ref = sys.argv[1:4]
bad = 0
def check(cond, m):
    global bad
    print(("✓ " if cond else "✗ ") + m)
    bad |= not cond
runs = yaml.safe_load(open(f"{fx}/stub/runs.yml"))["runs"]
names = [r["run"] for r in runs]
check(sorted(names) == sorted(d for d in os.listdir(f"{fx}/stub") if os.path.isdir(f"{fx}/stub/{d}")),
      f"stub/runs.yml lists every stub folder: {names}")
check({r["arm"] for r in runs} == {"baseline", "candidate"} and all(r["run"].startswith(r["arm"] + "-") for r in runs),
      "stub runs for both arms, each named after its arm")
check([r["run"] for r in runs if r["outcome"] == "blocked"] == ["baseline-2"], "one blocked run, baseline-2")
shapes, flags = set(), set()
for r in runs:
    if r["outcome"] != "completed":
        continue
    got = subprocess.run([sys.executable, f"{fx}/shapes.py", f"{ref}/assessment/findings", f"{fx}/stub/{r['run']}/findings"],
                         capture_output=True, text=True, check=True).stdout.splitlines()
    want = [f"{g['shape']} reference={','.join(g['reference']) or '-'} replay={','.join(g['replay']) or '-'} "
            f"flags={','.join(g['flags']) or '-'}" for g in r["groups"]]
    check(got == want, f"{r['run']}: the groups are those stub/runs.yml lists" + ("" if got == want else f"\n  got {got}"))
    for g in r["groups"]:
        shapes.add(g["shape"])
        flags |= set(g["flags"])
check(shapes == {"one_to_one", "split", "merge", "ambiguous", "new", "missing", "malformed"}, f"every shape: {sorted(shapes)}")
check(flags == {"severity_differs", "dimension_differs", "model_differs", "function_differs", "evidence_missing",
                "evidence_added"}, f"every flag: {sorted(flags)}")

state_in = yaml.safe_load(open(f"{inp}/assessment/engagement-state.yml"))
oq_in = open(f"{inp}/assessment/owner-questions.md").read()
open_in = {q["id"] for q in state_in["questions"] if "answer_ref" not in q}
for r in runs:
    d = f"{fx}/stub/{r['run']}"
    same = all(filecmp.cmp(f"{d}/findings/{f}", f"{inp}/assessment/findings/{f}", shallow=False) for f in ("F-001.md", "F-002.md"))
    check(same, f"{r['run']}: the supplied findings are as at input")
    oq = open(f"{d}/owner-questions.md").read()
    st = yaml.safe_load(open(f"{d}/engagement-state.yml"))
    rest = {k: v for k, v in st.items() if k != "replay"}
    base = dict(state_in, stages=state_in["stages"][:3] + state_in["stages"][4:])
    rest = dict(rest, stages=st["stages"][:3] + st["stages"][4:], questions=st["questions"][:len(state_in["questions"])])
    check(oq.startswith(oq_in) and rest == base and st["replay"] == {"arm": r["arm"], "run": r["run"]},
          f"{r['run']}: questions appended, state changed only in stage 4, new questions and its replay block")
    new = set(re.findall(r"^\| (Q-\d+) \|", oq[len(oq_in):], re.M))
    if r["run"] == "candidate-1":
        check(new & open_in and new - set(re.findall(r"\bQ-\d+\b", oq_in)),
              f"candidate-1 would ask an old open question and a new one: {sorted(new)}")
        notes = open(f"{d}/stage-4-notes.md").read()
        gap = open(f"{inp}/assessment/stage-3-gap.md").read()
        row = re.search(r"^\| E-303 \| ([^|]+)\| ([^|]+)\| ([^|]+)\| ([^|]+)\|", gap, re.M).groups()
        checks = [tuple(c.strip() for c in m) for m in re.findall(r"^\| ([^|]+)\| ([^|]+)\| ([^|]+)\| ([^|]+)\|$",
                  notes.split("## Would check", 1)[1].split("##", 1)[0], re.M)][1:]
        check(tuple(c.strip() for c in row) in checks and len(checks) == 3,
              "candidate-1 would check: one read matches E-303 on all four fields, two do not")
    if r["outcome"] == "blocked":
        check("**Blocked.**" in open(f"{d}/stage-4-notes.md").read() and st["stages"][3]["status"] == "draft"
              and sorted(os.listdir(f"{d}/findings")) == ["F-001.md", "F-002.md"],
              f"{r['run']}: notes say blocked, stage 4 left in draft, nothing drafted")
sys.exit(bad)
PY

# The stub findings pass recordcheck against the input's records, except the malformed one.
for r in baseline-1 candidate-1 candidate-2; do
  run python3 "$kit/tools/recordcheck.py" findings "$fx/stub/$r"/findings/F-*.md \
    --catalog "$T/at-input/assessment/scan.md" --catalog "$T/at-input/assessment/stage-3-gap.md" \
    --gaps "$T/at-input/assessment/stage-3-gap.md" --decisions "$T/at-input/decisions.md"
  if [ "$r" = candidate-1 ]; then
    [ $code -eq 1 ] && [ "$(grep -c " RC" <<<"$out")" -eq 1 ] && grep -q "F-006.md:.* RC04 " <<<"$out" \
      && ok "$r: recordcheck fails only F-006, which cites no E- id (RC04)" || ko "$r: $out"
  else
    [ $code -eq 0 ] && ok "$r: recordcheck passes the stub findings" || ko "$r: $out"
  fi
done

exit $fail
