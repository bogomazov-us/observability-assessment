#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/replay.py retention (story 1.1 of planning/replay), on the fixture engagement
# (fixtures/replay): the leave D-14 at `leave`, its withdrawal D-15 on the branch `withdrawal`.
# Each field missing or malformed, a key given twice, a duplicate and an absent decision ref,
# the day after delete_by, a withdrawal, the store, each refuse with their named reason; the
# last day passes. The command line always reads the clock; the cases that need a fixed day
# call replay.main() from Python with today= (drive.py below), which no command-line argument
# or environment variable reaches. No network.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
kit="$here/../.."
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "✓ $*"; }
ko() { echo "✗ $*"; fail=1; }
run() { set +e; out="$("$@" 2>&1)"; code=$?; set -e; }
run2() { set +e; "$@" >"$T/stdout" 2>"$T/stderr"; code=$?; set -e; so="$(cat "$T/stdout")"; se="$(cat "$T/stderr")"; }
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
RT="$(cd "$T" && pwd -P)"  # the temporary folder, resolved (it may sit behind a symbolic link)
cat >"$T/drive.py" <<'PY'
import datetime, sys
sys.path.insert(0, sys.argv[1])
import replay
sys.exit(replay.main(sys.argv[3:], today=datetime.date.fromisoformat(sys.argv[2])))
PY

E="$T/eng"
run "$here/fixtures/replay/build.sh" "$E"
[ $code -eq 0 ] || { ko "the fixture does not build: $out"; exit 1; }
mkdir -p "$E/replay"
R="$E/replay/retention.yml"
STORE=/srv/replay-store/tallowmere
base() {
  cat >"$R" <<EOF
decision_ref: D-14
store: $STORE
environment: an isolated runner with no client credentials
model_provider: the provider approved in D-02
responsible: the engagement lead
data_categories: [evidence exports, the scan report, findings, transcripts]
delete_by: 2027-08-31
withdrawn_ref: null
EOF
}
# replay [ARGS...]: the retention check on day TODAY (default 2027-06-15), through drive.py
replay() { run python3 "$T/drive.py" "$kit/tools" "${TODAY:-2027-06-15}" retention --repo "${REPO:-$E}" "$@"; }
# refuses NAME RULE TEXT [ARGS...]: exit 1 and one line holding `: RULE ` and TEXT, both fixed strings
refuses() {
  local name="$1" rule="$2" text="$3"; shift 3
  replay "$@"
  if [ $code -eq 1 ] && grep -F ": $rule " <<<"$out" | grep -qF -- "$text"; then ok "$name: $rule"
  else ko "$name: expected exit 1 and $rule ($text), got exit $code: $out"; fi
}
edit() { perl -CSD -0pi -e "$1" "$R"; }

# ---- passes ----
base
TODAY=2027-08-31 replay
[ $code -eq 0 ] && grep -q "^retention ok: D-14, store $STORE, delete by 2027-08-31" <<<"$out" \
  && ok "the record at leave passes on delete_by, the last day" || ko "last day: exit $code: $out"
replay --store "$STORE/"
[ $code -eq 0 ] && ok "--store naming the recorded store passes" || ko "--store same: exit $code: $out"
REPO="$E/assessment" replay
[ $code -eq 0 ] && ok "--repo a folder inside the repository: the record is read at git's top level" || ko "subfolder: $out"

# ---- the command line reads the clock, whatever the environment ----
base; edit 's/^delete_by:[^\n]*/delete_by: 2000-01-01/m'
REPLAY_TODAY=1999-01-01 run2 python3 "$kit/tools/replay.py" retention --repo "$E"
[ $code -eq 1 ] && grep -qF "RT09 today (" <<<"$se" && [ -z "$so" ] \
  && ok "an expired record refuses on the command line (RT09 on standard error, nothing on standard output), REPLAY_TODAY set or not" \
  || ko "expired on the command line: exit $code, stdout: $so, stderr: $se"
run2 python3 "$kit/tools/replay.py" retention --repo "$E" --today 1999-01-01
[ $code -eq 2 ] && ok "the command line has no --today" || ko "--today accepted: exit $code"
base; edit 's/^delete_by:[^\n]*/delete_by: 9999-12-31/m'
cd "$E/assessment"
run2 python3 "$kit/tools/replay.py" retention
cd "$here"
[ $code -eq 0 ] && grep -q "^retention ok: D-14" <<<"$so" && [ -z "$se" ] \
  && ok "on the command line, from the current folder: retention ok on standard output, nothing on standard error" \
  || ko "command line pass: exit $code, stdout: $so, stderr: $se"

# ---- time ----
base
TODAY=2027-09-01 refuses "the day after delete_by" RT09 "after delete_by (2027-08-31, the last day)"
TODAY=2028-01-01 refuses "long after delete_by" RT09 "after delete_by"

# ---- each field missing, empty, malformed ----
for f in decision_ref store environment model_provider responsible data_categories delete_by withdrawn_ref; do
  base; edit "s/^$f:[^\n]*\n//m"
  refuses "$f missing" RT03 "$f is missing"
done
for f in decision_ref store environment model_provider responsible; do
  base; edit "s/^$f:[^\n]*/$f: \"\"/m"; refuses "$f empty" RT03 "$f is empty"
  base; edit "s/^$f:[^\n]*/$f:/m"; refuses "$f null" RT03 "$f is empty"
done
base; edit 's/^data_categories:[^\n]*/data_categories: []/m'; refuses "data_categories empty" RT03 "data_categories is empty"
base; edit 's/^delete_by:[^\n]*/delete_by:/m'; refuses "delete_by empty" RT03 "delete_by is empty"

base; edit 's/^decision_ref:[^\n]*/decision_ref: 14/m'; refuses "decision_ref a number" RT04 "decision_ref is text"
base; edit 's/^decision_ref:[^\n]*/decision_ref: "[D-NN]"/m'; refuses "decision_ref a placeholder" RT04 "decision_ref is still a template placeholder"
base; edit 's/^store:[^\n]*/store: [a, b]/m'; refuses "store a list" RT04 "store is text"
base; edit 's/^environment:[^\n]*/environment: {runner: isolated}/m'; refuses "environment a mapping" RT04 "environment is text"
base; edit 's/^model_provider:[^\n]*/model_provider: true/m'; refuses "model_provider a boolean" RT04 "model_provider is text"
base; edit 's/^responsible:[^\n]*/responsible: "[Name]"/m'; refuses "responsible a placeholder" RT04 "responsible is still a template placeholder"
base; edit 's/^data_categories:[^\n]*/data_categories: findings/m'; refuses "data_categories text, not a list" RT04 "data_categories is a list"
base; edit 's/^data_categories:[^\n]*/data_categories: [findings, 3]/m'; refuses "data_categories with a number" RT04 "data_categories is a list"
base; edit 's/^delete_by:[^\n]*/delete_by: 2027-13-01/m'; refuses "delete_by not a real date" RT04 "delete_by holds a value its YAML tag cannot hold: !!timestamp '2027-13-01'"
base; edit 's/^delete_by:[^\n]*/delete_by: 31 August 2027/m'; refuses "delete_by in words" RT04 "delete_by is a date"
base; edit 's/^delete_by:[^\n]*/delete_by: 2027-08-31T23:59:59/m'; refuses "delete_by with a time" RT04 "delete_by is a date"
base; edit 's/^delete_by:[^\n]*/delete_by: !!timestamp garbage/m'; refuses "delete_by tagged a timestamp, not one" RT04 "delete_by holds a value its YAML tag cannot hold: !!timestamp 'garbage'"
base; edit 's/^delete_by:[^\n]*/delete_by: 2027-W35-1/m'; refuses "delete_by an ISO week date" RT04 "delete_by is a date"
base; edit 's/^delete_by:[^\n]*/delete_by: "20270831"/m'; refuses "delete_by in basic ISO form" RT04 "delete_by is a date"
base; edit 's/^delete_by:[^\n]*/delete_by: "\x{0662}\x{0660}\x{0662}\x{0667}-\x{0660}\x{0668}-\x{0663}\x{0661}"/m'; refuses "delete_by in non-ASCII digits" RT04 "delete_by is a date"
base; edit 's/^withdrawn_ref:[^\n]*/withdrawn_ref: 15/m'; refuses "withdrawn_ref a number" RT04 "withdrawn_ref is null"
base; edit 's/^withdrawn_ref:[^\n]*/withdrawn_ref: ""/m'; refuses "withdrawn_ref empty text" RT04 "withdrawn_ref is null"
base; edit 's/^delete_by:/delete-by:/m'; refuses "a misspelt field" RT05 "delete-by: not a field"

# ---- a key given twice never replaces the first in silence ----
base; edit 's/^withdrawn_ref:[^\n]*/withdrawn_ref: D-15\nwithdrawn_ref: null/m'
refuses "withdrawn_ref: D-15, then withdrawn_ref: null" RT13 "withdrawn_ref is given twice"
base; printf 'delete_by: 2099-12-31\n' >>"$R"
TODAY=2027-09-01 refuses "a second delete_by that would extend retention" RT13 "delete_by is given twice"
base; edit 's/^withdrawn_ref:[^\n]*/withdrawn_ref: D-15/m'; printf '<<: {withdrawn_ref: null}\n' >>"$R"
refuses "a merge key" RT13 "a merge key (<<)"

# ---- the record itself ----
rm -f "$R"; refuses "no record" RT01 "no retention record"
printf -- '- decision_ref: D-14\n' >"$R"; refuses "a list, not a mapping" RT02 "a mapping"
printf 'decision_ref: [D-14\n' >"$R"; refuses "not YAML" RT02 "not YAML"

# ---- decision_ref against the register (stagegate.py's rules) ----
base; edit 's/^decision_ref:[^\n]*/decision_ref: D-99/m'; refuses "an absent decision" RT07 "D-99 is not in the decision register"
awk '{print} /^\| D-14 \|/ {print}' "$E/decisions.md" >"$T/twice-same.md"
awk '{print} /^\| D-14 \|/ {print "| D-14 | Leave again | engagement lead | 2027-05-11 |"}' "$E/decisions.md" >"$T/twice-other.md"
[ "$(grep -c '^| D-14 |' "$T/twice-same.md")" = 2 ] && [ "$(grep -c '^| D-14 |' "$T/twice-other.md")" = 2 ] \
  || ko "the copied registers do not list D-14 twice"
base
refuses "D-14 twice, same Decided by" RT08 \
  "decision_ref D-14 is in the decision register $T/twice-same.md more than once: a reference names one decision" \
  --decisions "$T/twice-same.md"
refuses "D-14 twice, Decided by differing" RT08 \
  "decision_ref D-14 is in the decision register $T/twice-other.md more than once: a reference names one decision" \
  --decisions "$T/twice-other.md"
refuses "no register" RT06 "cannot read the register" --decisions "$T/none.md"
printf '# Decisions\n\n| Id | Decision |\n|---|---|\n| D-14 | Leave |\n' >"$T/no-table.md"
refuses "a register with no Decided by" RT06 "no table with ID and Decided by" --decisions "$T/no-table.md"
git -C "$E" checkout -q reference
refuses "at the reference commit the leave is not recorded yet" RT07 "D-14 is not in the decision register"
git -C "$E" checkout -q main

# ---- withdrawal ----
git -C "$E" checkout -q withdrawn
base; replay
[ $code -eq 0 ] && ok "at withdrawn, with withdrawn_ref still null, the check passes: it does not read the register's wording; withdraw writes withdrawn_ref" \
  || ko "withdrawn, null withdrawn_ref: exit $code: $out"
edit 's/^withdrawn_ref:[^\n]*/withdrawn_ref: D-15/m'
refuses "withdrawn by D-15, on the branch withdrawal" RT10 "withdrawn by D-15"
TODAY=2027-08-31 refuses "withdrawn, on a day before delete_by" RT10 "withdrawn by D-15"
git -C "$E" checkout -q main

# ---- the store: one canonical path, apart from the repository root ----
base; edit 's/^store:[^\n]*/store: replay-store/m'; refuses "a relative store" RT11 "absolute path"
base; edit "s|^store:[^\n]*|store: $E/store|m"; refuses "a store inside the engagement repository" RT11 "overlap"
REPO="$E/assessment" refuses "a store inside the repository, --repo a subfolder of it" RT11 \
  "and the engagement repository $RT/eng overlap"
base; edit "s|^store:[^\n]*|store: $T|m"; refuses "the repository inside the store" RT11 "overlap"
ln -s "$E/assessment" "$T/into-repo"
base; edit "s|^store:[^\n]*|store: $T/into-repo/../replay-store|m"
refuses "a store that resolves into the repository through a symbolic link" RT11 "(resolved: $RT/eng/replay-store)"
base; refuses "a store other than the recorded one" RT12 "is not the one recorded" --store "$T/other-store"
mkdir -p "$T/a/real" "$T/a/store"; ln -s "$T/a/real" "$T/b"
base; edit "s|^store:[^\n]*|store: $T/b/../store|m"
refuses "a store equal to the recorded text once .. is dropped, elsewhere once the link is followed" RT12 \
  "is not the one recorded ($T/b/../store, resolved: $RT/a/store)" --store "$T/store"
replay --store "$T/a/store"
[ $code -eq 0 ] && grep -qF "store $RT/a/store," <<<"$out" \
  && ok "the store as resolved passes, and the check names the canonical path" || ko "resolved store: exit $code: $out"
base; edit "s|^store:[^\n]*|store: $T/store|m"
refuses "the reversed case: a store used through a link and .., recorded plainly" RT12 \
  "is not the one recorded ($T/store, resolved: $RT/store)" --store "$T/b/../store"
base; edit 's/^store:[^\n]*/store: "\/tmp\/x\\0y"/m'; refuses "a store holding a NUL character" RT04 "store is not a usable filesystem path"
REPO="$T/a/real" refuses "a folder outside any git repository" RT14 "not inside a git repository"

# ---- several reasons at once: every one is named ----
base; edit 's/^withdrawn_ref:[^\n]*/withdrawn_ref: D-15/m; s/^responsible:[^\n]*\n//m'
TODAY=2027-09-01 replay
[ $code -eq 1 ] && grep -q "RT03 responsible is missing" <<<"$out" && grep -q " RT09 " <<<"$out" && grep -q " RT10 " <<<"$out" \
  && ok "missing, expired and withdrawn at once: RT03, RT09 and RT10 each named" || ko "several reasons: $out"

# ---- the shared function: processing calls it first; stop and purge-check may skip expiry ----
base; edit 's/^withdrawn_ref:[^\n]*/withdrawn_ref: D-15/m'
python3 - "$kit/tools" "$E" <<'PY' || fail=1
import contextlib, datetime, io, os, sys
sys.path.insert(0, sys.argv[1])
import replay
E = sys.argv[2]
bad = 0
def check(cond, m):
    global bad
    print(("✓ " if cond else "✗ ") + m)
    bad |= not cond
late = datetime.date(2027, 9, 1)
held, refusals = replay.check_retention(E, today=late)
check(held is None and sorted(r.rule for r in refusals) == ["RT09", "RT10"],
      f"check_retention names RT09 and RT10: {[str(r) for r in refusals]}")
held, refusals = replay.check_retention(E, today=late, processing=False)
check(held is not None and refusals == [], "processing=False (stop, purge-check) reads the record after expiry and withdrawal")
check(held is not None and held.store == os.path.realpath("/srv/replay-store/tallowmere")
      and held.root == os.path.realpath(E) and held.record["decision_ref"] == "D-14",
      "the guard returns the record, the repository root and the canonical store")
err = io.StringIO()
try:
    with contextlib.redirect_stderr(err):
        replay.require_retention(E, today=datetime.date(2027, 6, 15))
    check(False, "require_retention returned on a withdrawn record")
except SystemExit as e:
    check(e.code == 1 and "RT10" in err.getvalue(), "require_retention exits 1 and names the reason")
check(set(replay.RULES) == {f"RT{n:02d}" for n in range(1, 19)}, "RULES lists RT01 to RT18")
sys.exit(bad)
PY

# ---- the types the leave covers (D13; the follow-up to story 1.1) ----
# assessments present and empty, null, not a list, with an unknown or repeated type: RT04
base; printf 'assessments: []\n' >>"$R"; refuses "assessments present and empty" RT04 "assessments is a non-empty list"
base; printf 'assessments:\n' >>"$R"; refuses "assessments null" RT04 "assessments is a non-empty list"
base; printf 'assessments: observability\n' >>"$R"; refuses "assessments text, not a list" RT04 "assessments is a non-empty list"
base; printf 'assessments: {observability: true}\n' >>"$R"; refuses "assessments a mapping, not a list" RT04 "assessments is a non-empty list"
base; printf 'assessments: [observability, security]\n' >>"$R"; refuses "assessments with an unknown type" RT04 "assessments names an unknown type 'security'"
base; printf 'assessments: [SRE]\n' >>"$R"; refuses "assessments with a type not in lower case" RT04 "assessments names an unknown type 'SRE'"
base; printf 'assessments: [sre, observability, sre]\n' >>"$R"; refuses "assessments with a type twice" RT04 "assessments lists sre twice"
# cross_type_context that is not a boolean: RT04
base; printf 'cross_type_context: "true"\n' >>"$R"; refuses "cross_type_context the text \"true\"" RT04 "cross_type_context is true or false"
base; printf 'cross_type_context: 1\n' >>"$R"; refuses "cross_type_context a number" RT04 "cross_type_context is true or false"
base; printf 'cross_type_context:\n' >>"$R"; refuses "cross_type_context null" RT04 "cross_type_context is true or false"
base; printf 'cross_type_context: !!bool maybe\n' >>"$R"; refuses "cross_type_context !!bool maybe" RT04 "cross_type_context holds a value its YAML tag cannot hold: !!bool 'maybe'"
base; printf 'cross_type_context: !!bool 1\n' >>"$R"; refuses "cross_type_context !!bool 1" RT04 "cross_type_context holds a value its YAML tag cannot hold: !!bool '1'"
# a value its YAML tag cannot hold never becomes a valid one: each refuses, none authorizes
tagged() {  # tagged NAME RULE TEXT LINE...: the record with LINEs added, on the retention and snapshot checks
  local name="$1" rule="$2" text="$3"; shift 3
  base; printf '%s\n' "$@" >>"$R"; refuses "$name" "$rule" "$text"
}
tagged "assessments: [!!bool sre]" RT04 "assessments holds a value its YAML tag cannot hold: [!!bool 'sre' (not a bool)]" \
  'assessments: [!!bool sre]'
tagged "assessments: [!!bool observability, !!bool sre] with no shared context of its own" RT04 \
  "assessments holds a value its YAML tag cannot hold" 'assessments: [!!bool observability, !!bool sre]'
base; perl -0pi -e 's/\z/!!bool assessments: [sre]\n/' "$R"
refuses "!!bool assessments: [sre], a malformed key" RT05 "!!bool 'assessments' (not a bool): not a field"
TODAY=2027-06-15 run python3 - "$kit/tools" "$E" <<'PY2'
import datetime, sys
sys.path.insert(0, sys.argv[1])
import replay
held, refusals = replay.check_retention(sys.argv[2], today=datetime.date(2027, 6, 15), assessment="sre")
sys.exit(0 if held is None and refusals else 1)
PY2
[ $code -eq 0 ] && ok "  ... and the check for sre refuses under it" || ko "  a malformed key authorized sre: $out"
# a structure that contains itself through a YAML alias is a malformed field, never a crash
tagged "assessments: &a [*a], a list inside itself" RT04 "assessments names an unknown type" 'assessments: &a [*a]'
base; edit 's/^data_categories:[^\n]*/data_categories: &a {self: *a}/m'
refuses "data_categories: &a {self: *a}, a mapping inside itself" RT04 "data_categories is a list"
tagged "assessments: &a [*a, !!bool sre]" RT04 "assessments holds a value its YAML tag cannot hold" 'assessments: &a [*a, !!bool sre]'
base; edit 's/^decision_ref:[^\n]*/decision_ref: !!timestamp D-14/m'
refuses "decision_ref: !!timestamp D-14 is not the text D-14" RT04 "decision_ref holds a value its YAML tag cannot hold: !!timestamp 'D-14'"
base; edit 's/^store:[^\n]*/store: !!timestamp \/srv\/replay-store\/tallowmere/m'
refuses "store: !!timestamp PATH is not the path" RT04 "store holds a value its YAML tag cannot hold"
base; edit 's/^delete_by:[^\n]*/delete_by: !!timestamp 2027-02-30/m'
refuses "delete_by: !!timestamp 2027-02-30, a date field" RT04 "delete_by holds a value its YAML tag cannot hold: !!timestamp '2027-02-30'"
base; edit 's/^withdrawn_ref:[^\n]*/withdrawn_ref: !!null D-15/m'
refuses "withdrawn_ref: !!null D-15 does not clear the withdrawal" RT04 "withdrawn_ref holds a value its YAML tag cannot hold: !!null 'D-15'"
base; edit 's/^withdrawn_ref:[^\n]*/withdrawn_ref: !!null null/m'; replay
[ $code -eq 0 ] && ok "withdrawn_ref: !!null null is null" || ko "!!null null: exit $code: $out"

# YAML 1.1's boolean words read as booleans (PyYAML); the docs recommend true and false
for w in yes on no off; do
  case $w in yes|on) want=", shared context" ;; *) want="" ;; esac
  base; printf 'cross_type_context: %s\n' "$w" >>"$R"; replay
  [ $code -eq 0 ] && grep -q "^retention ok: D-14, .*, covers observability$want$" <<<"$out" \
    && ok "cross_type_context: $w reads as a YAML 1.1 boolean" || ko "cross_type_context: $w: exit $code: $out"
done
# the retention command checks no type: a well-formed list passes, and the check names it
base; printf 'assessments: [sre]\ncross_type_context: true\n' >>"$R"; replay
[ $code -eq 0 ] && grep -q "^retention ok: D-14, .*, covers sre, shared context$" <<<"$out" \
  && ok "retention passes a record for sre alone, naming the types covered and the shared context" || ko "retention, [sre]: exit $code: $out"

# snapshot, without --assessment (observability), runs the type check with the retention check
# snapshot_with: the snapshot of input to reference on day 2027-06-15, through drive.py
snapshot_with() {
  run python3 "$T/drive.py" "$kit/tools" 2027-06-15 snapshot --repo "$E" --input-commit input --reference-commit reference \
    --reason-input "the last commit before stage 4 began drafting" --reason-reference "the confirmation that closed that run"
}
base; printf 'assessments: [sre]\ncross_type_context: true\n' >>"$R"; snapshot_with
[ $code -eq 1 ] && grep -qF ": RT15 the leave does not cover observability: assessments lists sre" <<<"$out" \
  && ! grep -q "boundaries hold" <<<"$out" \
  && ok "snapshot under a leave for sre alone (with shared context) refuses with RT15 before any boundary is read" \
  || ko "snapshot, [sre]: exit $code: $out"
for list in "" "assessments: [observability]" "assessments: [sre, observability]"; do
  base; [ -z "$list" ] || printf '%s\n' "$list" >>"$R"; snapshot_with
  # what follows the boundaries (story 2.2) has its own checks: here, no RT reason and the boundaries read
  ! grep -qE ': RT[0-9]{2} ' <<<"$out" && grep -q "^boundaries hold:" <<<"$out" \
    && ok "snapshot passes the type check under ${list:-a record without assessments}" || ko "snapshot, ${list:-no list}: exit $code: $out"
done

# the shared check takes the command's type; stop and purge-check (processing=False) never check it
base
python3 - "$kit/tools" "$E" "$R" <<'PY' || fail=1
import datetime, sys
sys.path.insert(0, sys.argv[1])
import replay
E, R = sys.argv[2], sys.argv[3]
base = open(R).read()
day = datetime.date(2027, 6, 15)
bad = 0
def check(cond, m):
    global bad
    print(("✓ " if cond else "✗ ") + m)
    bad |= not cond
def with_(extra):
    open(R, "w").write(base + extra)
def rules(**kw):
    held, refusals = replay.check_retention(E, today=day, **kw)
    return held, [r.rule for r in refusals], [str(r) for r in refusals]

for extra, name in (("", "a record without assessments"), ("assessments: [observability]\n", "[observability]")):
    with_(extra)
    held, got, text = rules(assessment="observability")
    check(held is not None and got == [] and held.assessments == ["observability"],
          f"{name} passes observability: {text}")
    held, got, text = rules(assessment="sre")
    check(held is None and got == ["RT15"], f"{name} refuses sre with RT15: {text}")

# the defaults: check_retention checks no type, require_retention checks observability
with_("assessments: [sre]\n")
held, got, text = rules()
check(held is not None and got == [], f"check_retention without assessment checks no type ([sre] passes): {text}")
import contextlib, io
err = io.StringIO()
try:
    with contextlib.redirect_stderr(err):
        replay.require_retention(E, today=day)
    check(False, "require_retention without assessment passed a leave for sre alone")
except SystemExit as e:
    check(e.code == 1 and ": RT15 the leave does not cover observability" in err.getvalue(),
          f"require_retention without assessment checks observability: RT15 under [sre]: {err.getvalue().strip()}")
with_("")
check(replay.require_retention(E, today=day).assessments == ["observability"],
      "require_retention without assessment passes a record without assessments")

# the reviewer's pair: SRE with observability context does not authorize an observability replay
with_("assessments: [sre]\ncross_type_context: true\n")
held, got, text = rules(assessment="sre")
check(held is not None and got == [] and held.assessments == ["sre"] and held.shared_context is True,
      f"[sre] with cross_type_context true covers sre, with the observability context: {text}")
held, got, text = rules(assessment="observability")
check(held is None and got == ["RT15"], f"... and still refuses an observability replay with RT15: {text}")

# shared context: both types listed, or cross_type_context true; absent is false
for extra, want in (("", False), ("assessments: [sre]\n", False), ("cross_type_context: false\n", False),
                    ("assessments: [observability, sre]\n", True),
                    ("assessments: [observability, sre]\ncross_type_context: false\n", True),
                    ("assessments: [observability]\ncross_type_context: true\n", True)):
    with_(extra)
    held, got, text = rules()
    check(held is not None and held.shared_context is want,
          f"shared context {want} for {extra.strip().replace(chr(10), ', ') or 'a record without either field'}: {text}")

# stop and purge-check stay available for both types under any list
for extra in ("", "assessments: [observability]\n", "assessments: [sre]\n", "assessments: [observability, sre]\n",
              "assessments: [sre]\ncross_type_context: true\n"):
    with_(extra)
    for t in ("observability", "sre"):
        held, got, text = rules(processing=False, assessment=t)
        check(held is not None and got == [],
              f"processing=False ({t}) passes under {extra.strip().replace(chr(10), ', ') or 'no list'}: {text}")

# RT15 is reported with every other reason, and not over a malformed list
open(R, "w").write(base.replace("withdrawn_ref: null", "withdrawn_ref: D-15") + "assessments: [observability]\n")
held, got, text = rules(assessment="sre")
check(sorted(got) == ["RT10", "RT15"], f"withdrawn and not covering sre: RT10 and RT15 both named: {text}")
with_("assessments: [sre, sre]\n")
held, got, text = rules(assessment="observability")
check(got == ["RT04"], f"a malformed list refuses with RT04 alone, not RT15 over it: {text}")
try:
    replay.check_retention(E, today=day, assessment="security")
    check(False, "check_retention accepted an unknown assessment type from its caller")
except ValueError:
    check(True, "check_retention refuses an unknown type from its caller (a programming error, not a refusal)")
open(R, "w").write(base)
sys.exit(bad)
PY

# ---- the schema: the same fields; the fixture's record validates when jsonschema is present ----
base
python3 - "$kit" "$R" <<'PY' || fail=1
import datetime, sys
import yaml
kit, rec = sys.argv[1], sys.argv[2]
sys.path.insert(0, f"{kit}/tools")
import replay  # noqa: E402
S = yaml.safe_load(open(f"{kit}/schemas/replay-retention.schema.yml"))
fields = list(replay.FIELDS)
bad = 0
if (S["required"] == fields and sorted(S["properties"]) == sorted(fields + list(replay.TYPE_FIELDS))
        and S.get("additionalProperties") is False
        and S["properties"]["assessments"]["items"]["enum"] == list(replay.TYPES)):
    print("✓ schemas/replay-retention.schema.yml: the fields of tools/replay.py, the eight required, "
          "assessments and cross_type_context optional, the same types, no other")
else:
    print(f"✗ schema fields {S['required']}, {sorted(S['properties'])} != replay.py FIELDS {fields} "
          f"and TYPE_FIELDS {replay.TYPE_FIELDS}"); bad = 1
try:
    from jsonschema import Draft7Validator
except ImportError:
    print("- skipped: schema validation of the record: jsonschema not installed"); sys.exit(bad)
Draft7Validator.check_schema(S)
doc = yaml.safe_load(open(rec))
doc = {k: v.isoformat() if isinstance(v, datetime.date) else v for k, v in doc.items()}
errs = list(Draft7Validator(S, format_checker=Draft7Validator.FORMAT_CHECKER).iter_errors(doc))
if errs:
    print(f"✗ the fixture's record does not validate: {errs[0].message}"); bad = 1
else:
    print("✓ the fixture's record validates against the schema")
for extra in ({"assessments": ["observability"]}, {"assessments": ["sre", "observability"]},
              {"assessments": ["sre"], "cross_type_context": True}, {"cross_type_context": False}):
    if list(Draft7Validator(S).iter_errors(dict(doc, **extra))):
        print(f"✗ the schema refuses {extra}"); bad = 1
    else:
        print(f"✓ the schema accepts {extra}")
for k, v in (("assessments", []), ("assessments", None), ("assessments", "sre"), ("assessments", ["sre", "sre"]),
             ("assessments", ["security"]), ("cross_type_context", "true"), ("cross_type_context", None),
             ("withdrawn_ref", 15), ("withdrawn_ref", "[D-NN]"), ("responsible", "[Name]"),
             ("data_categories", ["[category]"]), ("delete_by", "2027-W35-1")):
    if list(Draft7Validator(S).iter_errors(dict(doc, **{k: v}))):
        print(f"✓ the schema refuses {k}: {v!r}")
    else:
        print(f"✗ the schema accepts {k}: {v!r}"); bad = 1
sys.exit(bad)
PY

exit $fail
