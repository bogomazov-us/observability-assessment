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
[ $code -eq 0 ] && ok "a second build runs" || ko "second build: exit $code: $out"
refs() { git -C "$1" for-each-ref --format='%(refname) %(objectname)' refs/tags refs/heads; }
[ -n "$(refs "$E")" ] && [ "$(refs "$E")" = "$(refs "$T/again")" ] \
  && ok "deterministic: a second build has the same commit at every tag and branch" || ko "two builds differ"
[ "$(git -C "$E" rev-parse --show-object-format)" = sha1 ] && ok "objects are SHA-1" || ko "object format not sha1"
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
want = sorted(["README.md", "decisions.md", "facts.md"] + ["assessment/" + f for f in (
    "engagement-state.yml", "owner-questions.md", "inventory.md", "scan.md", "stage-2-notes.md", "stage-3-gap.md",
    "spec/observability-spec.yml", "exports/alerts-2027-03-07.yml", "exports/dashboards-2027-03-07.yml",
    "findings/F-001.md", "findings/F-002.md", "progress/stage-1.md", "progress/stage-2.md", "progress/stage-3.md",
    "reviews/stage-1-round-1.md", "reviews/stage-2-round-1.md", "reviews/stage-3-round-1.md", "reviews/stage-3-round-2.md")])
check(sorted(inp) == want, "at input exactly the files stage 4 reads, earlier stages' records and the supplied findings"
      + ("" if sorted(inp) == want else f": extra {sorted(set(inp) - set(want))}, missing {sorted(set(want) - set(inp))}"))
added = sorted(set(files("reference")) - set(inp))
want4 = sorted(["assessment/" + f for f in ["stage-4-notes.md", "progress/stage-4.md", "reviews/stage-4-round-1.md",
                                           "reviews/stage-4-round-2.md"] + [f"findings/F-00{n}.md" for n in range(3, 10)]])
check(added == want4, f"from input to reference exactly the stage 4 outputs are added: {len(added)} files")
inv = re.findall(r"^\| (L-\d+) \| ([^|]+?) \|", show("input", "assessment/inventory.md"), re.M)
check(inv == [("L-01", "hire-api"), ("L-02", "wallet-api"), ("L-03", "Alert rules, 3"), ("L-04", "Hire dashboard")],
      f"the inventory rows at input: {inv}")
exp = yaml.safe_load(show("input", "assessment/exports/alerts-2027-03-07.yml"))
scan = show("input", "assessment/scan.md")
check(len(exp["rules"]) == 3 and "| 3 rules: two on 5xx per service, one on failed top-ups |" in scan,
      "the alert export, the inventory and the scan catalog agree: three rules")
d4 = files("stage4-draft")
check("assessment/stage-4-notes.md" in d4 and "assessment/findings/F-003.md" in d4,
      "at stage4-draft stage 4 outputs exist: a late input boundary")
def catalog(rev, names):
    out = []
    for f in names:
        out += re.findall(r"^\| (E-\d+) \|", show(rev, f), re.M)
    return out
cat_in = catalog("input", ["assessment/scan.md", "assessment/stage-3-gap.md"])
want_in = [f"E-10{n}" for n in range(1, 6)] + [f"E-3{n:02d}" for n in range(1, 12)]
check(sorted(cat_in) == want_in, f"evidence ids at input: exactly E-101 to E-105 and E-301 to E-311, each once ({len(cat_in)})")
cat_ref = catalog("reference", ["assessment/scan.md", "assessment/stage-3-gap.md", "assessment/stage-4-notes.md"])
check(sorted(cat_ref) == sorted(want_in + ["E-401", "E-402", "E-403", "E-404"]),
      "evidence ids at reference: the input's and E-401 to E-404, each once")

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

# The ground truth (reference.yml) and the stub runs (stub/runs.yml) against their files.
run python3 "$fx/check_fixture.py" "$fx" "$T/at-input" "$T/at-reference"
printf '%s\n' "$out"
[ $code -eq 0 ] || fail=1

# The check catches a broken stub: each copy below breaks one expectation and must fail it.
mutant() {  # mutant NAME EXPECTED-LINE PERL-EXPRESSION FILE...: break a copy, expect a named ✗
  local name="$1" want="$2" expr="$3"; shift 3
  local d="$T/mutant-$name"; rm -rf "$d"; cp -R "$fx" "$d"
  local f; for f in "$@"; do perl -0pi -e "$expr" "$d/$f"; done
  run python3 "$d/check_fixture.py" "$d" "$T/at-input" "$T/at-reference"
  [ $code -eq 1 ] && grep -q "^✗ $want" <<<"$out" && ok "a broken copy fails: $name" || ko "broken copy passes: $name: $out"
}
mutant "a would-check row duplicated" "candidate-1: would check" \
  's/(\| query \| monitoring tool, alert rules \| [^\n]*which alerts read the end-hire outcome \|\n)/$1$1/' stub/candidate-1/assessment/stage-4-notes.md
mutant "Q-04 removed from the state" "candidate-1: the state.s new questions" \
  's/- id: Q-04\n(  [^\n]*\n)+//' stub/candidate-1/assessment/engagement-state.yml
mutant "a completed run's stage 4 reset to not_started" "candidate-1: completed" \
  's/  status: handed_over\n/  status: not_started\n/' stub/candidate-1/assessment/engagement-state.yml
mutant "both at once (the review's second mutation)" "candidate-1: completed" \
  's/- id: Q-04\n(  [^\n]*\n)+//; s/  status: handed_over\n/  status: not_started\n/' stub/candidate-1/assessment/engagement-state.yml
mutant "a candidate run on the baseline's harness" "baseline runs carry" \
  's/harness: "0.24.0\+5e1f0aa"/harness: "0.23.0"/' stub/runs.yml
mutant "Q-04 listed twice in the state" "candidate-1: every question id once" \
  's/(- id: Q-04\n(?:  [^\n]*\n)+)/$1$1/' stub/candidate-1/assessment/engagement-state.yml
mutant "Q-04 listed twice in the batch" "candidate-1: every question id once" \
  's/(\| Q-04 \| [^\n]*\n)/$1$1/' stub/candidate-1/assessment/owner-questions.md
mutant "an answer invented for Q-04 in the state" "candidate-1: a question the run asks stays unanswered" \
  's/(- id: Q-04\n(?:  [^\n]*\n)+)/${1}  answer_ref: D-16\n  answered_by:\n    name: hire service owner\n    role: owner\n/' \
  stub/candidate-1/assessment/engagement-state.yml
mutant "an answer invented for Q-04 in the batch" "candidate-1: a question the run asks stays unanswered" \
  's/(\| Q-04 \| [^\n]*\| E-309 \|) \| \| \|/$1 yes | hire service owner, 2027-06-20 | D-16 |/' \
  stub/candidate-1/assessment/owner-questions.md

# Catalogs (the amended plan): a readable but empty catalog matches nothing, so a check is new;
# an unreadable one leaves every check "comparability unknown".
catalog_case() {  # catalog_case NAME PERL FILE EXPECTED-CLASSES
  local d="$T/at-input-$1"; rm -rf "$d"; cp -R "$T/at-input" "$d"
  perl -0pi -e "$2" "$d/assessment/$3"
  run python3 "$fx/check_fixture.py" "$fx" "$d" "$T/at-reference"
  grep -qF "✗ candidate-1: would check, each check classified: $4" <<<"$out" \
    && ok "catalogs $1: candidate-1's checks read $4" || ko "catalogs $1: $out"
}
catalog_case empty 's/^\| E-\d+ \|[^\n]*\n//mg' stage-3-gap.md "['new', 'new', 'new']"
catalog_case unreadable 's/## Evidence catalog/## Catalog of checks/' scan.md \
  "['comparability_unknown', 'comparability_unknown', 'comparability_unknown']"

# An input catalog entry with its purpose unstated: the check that matched it, and the one that
# differs from it in purpose only, become "comparability unknown"; the third stays new.
cp -R "$T/at-input" "$T/at-input-partial"
perl -0pi -e 's/(\| E-303 \|[^|]+\|[^|]+\|[^|]+\|) which alerts read the end-hire outcome \|/$1 |/' \
  "$T/at-input-partial/assessment/stage-3-gap.md"
run python3 "$fx/check_fixture.py" "$fx" "$T/at-input-partial" "$T/at-reference"
grep -qF "✗ candidate-1: would check, each check classified: ['comparability_unknown', 'comparability_unknown', 'new']" <<<"$out" \
  && ok "a catalog entry with an unstated field gives comparability unknown, never new" || ko "partial catalog: $out"
mutant "a supplied finding edited" "baseline-1: supplied findings" \
  's/Gap G-06\./Gap G-06, read again./' stub/baseline-1/assessment/findings/F-002.md
mutant "the denominator widened to a supplied finding" "reference.yml populations" \
  's/agreement_denominator: \[F-003/agreement_denominator: [F-001, F-003/' reference.yml
mutant "F-008 marked unavailable" "reference.yml F-008" \
  's/(F-008:\n(?:    [^\n]*\n)*?    eligibility: )eligible/${1}unavailable/' reference.yml


# The stub findings pass recordcheck against the input's records, except the malformed one.
for r in baseline-1 candidate-1 candidate-2; do
  run python3 "$kit/tools/recordcheck.py" findings "$fx/stub/$r"/assessment/findings/F-*.md \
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
