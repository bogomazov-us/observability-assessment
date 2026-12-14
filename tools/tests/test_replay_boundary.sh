#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/replay.py snapshot, the boundary checks (story 2.1 of planning/replay), on the
# fixture engagement (fixtures/replay). `input` to `reference` holds; unrelated commits, reversed
# commits, a reference before confirmation, a reference after a second confirmation, an input on
# a side branch, a stage 4 confirmation on a merged side branch, an input where stage 3 is
# re-opened and a missing reason each refuse with their named reason. The side branches and
# merges are built here, on the fixture's own trees with git commit-tree, so build.py stays as it
# is and the working tree (main, with the retention record) is never checked out elsewhere. The
# retention check runs first, on a fixed day, through replay.main() from Python (drive.py). No
# network.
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
export GIT_AUTHOR_NAME="Replay Fixture" GIT_AUTHOR_EMAIL=fixture@replay GIT_COMMITTER_NAME="Replay Fixture" \
  GIT_COMMITTER_EMAIL=fixture@replay GIT_AUTHOR_DATE=2027-05-01T09:00:00+00:00 GIT_COMMITTER_DATE=2027-05-01T09:00:00+00:00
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
cat >"$R" <<'EOF'
decision_ref: D-14
store: /srv/replay-store/tallowmere
environment: an isolated runner with no client credentials
model_provider: the provider approved in D-02
responsible: the engagement lead
data_categories: [evidence exports, the scan report, findings, transcripts]
delete_by: 2027-08-31
withdrawn_ref: null
EOF
G() { git -C "$E" "$@"; }
# ct TREE-OF MESSAGE PARENT...: a commit with the tree of the commit TREE-OF and the parents given
ct() { local tree="$1" msg="$2"; shift 2; local p=(); for x in "$@"; do p+=(-p "$x"); done; G commit-tree "$tree^{tree}" ${p[@]+"${p[@]}"} -m "$msg"; }
short() { G rev-parse --short "$1"; }

# snapshot INPUT REFERENCE [ARGS...]: the boundary check with both reasons, on day TODAY
snapshot() {
  local a="$1" b="$2"; shift 2
  run python3 "$T/drive.py" "$kit/tools" "${TODAY:-2027-06-15}" snapshot --repo "$E" --input-commit "$a" \
    --reference-commit "$b" --reason-input "the last commit before stage 4 began drafting" \
    --reason-reference "the confirmation that closed that run" "$@"
}
# refuses NAME RULE TEXT INPUT REFERENCE [ARGS...]: exit 1 and one line holding `: RULE ` and TEXT
refuses() {
  local name="$1" rule="$2" text="$3"; shift 3
  snapshot "$@"
  if [ $code -eq 1 ] && grep -F ": $rule " <<<"$out" | grep -qF -- "$text"; then ok "$name: $rule"
  else ko "$name: expected exit 1 and $rule ($text), got exit $code: $out"; fi
}
# only RULE...: the refusals in $out name exactly these rules
only() {
  local got want
  got="$(grep -oE ': RB[0-9]{2} ' <<<"$out" | tr -d ': ' | sort -u | tr '\n' ' ')"
  want="$(printf '%s\n' "$@" | sort -u | tr '\n' ' ')"
  [ "$got" = "$want" ] && ok "  and no other reason" || ko "  reasons $got, expected $want: $out"
}

# ---- the happy path: input to reference ----
snapshot input reference
if [ $code -eq 0 ] && grep -q "^boundaries hold: input $(short input) .*, reference $(short reference) " <<<"$out" \
  && grep -qF "reason: the last commit before stage 4 began drafting" <<<"$out" \
  && grep -qF "reason: the confirmation that closed that run" <<<"$out" \
  && [ "$(grep -c '^  ok RB' <<<"$out")" = 6 ]; then
  ok "input to reference: the boundaries hold, both reasons beside the six checks"
else ko "input to reference: exit $code: $out"; fi
run2 python3 "$T/drive.py" "$kit/tools" 2027-06-15 snapshot --repo "$E" --input-commit input --reference-commit reference \
  --reason-input "a" --reason-reference "b"
[ $code -eq 0 ] && grep -q "^boundaries hold:" <<<"$so" && [ -z "$se" ] \
  && [ -z "$(G status --porcelain --untracked-files=no)" ] && [ "$(find "$E/replay" -mindepth 1)" = "$R" ] \
  && ok "the check writes nothing: no file beside the record, the working tree unchanged; the result on standard output" \
  || ko "the check wrote something or spoke on standard error: $se; $(find "$E/replay")"

# ---- the retention check comes first ----
TODAY=2027-09-01 snapshot input reference
[ $code -eq 1 ] && grep -q " RT09 " <<<"$out" && ! grep -q "boundaries hold" <<<"$out" \
  && ok "past delete_by, snapshot refuses with RT09 before any boundary is read" || ko "retention first: exit $code: $out"
mv "$R" "$T/retention.yml"
TODAY=2027-06-15 snapshot input reference
[ $code -eq 1 ] && grep -q " RT01 " <<<"$out" && ok "no retention record: RT01" || ko "no record: exit $code: $out"
mv "$T/retention.yml" "$R"

# ---- the reasons: both required, text ----
run python3 "$T/drive.py" "$kit/tools" 2027-06-15 snapshot --repo "$E" --input-commit input --reference-commit reference \
  --reason-reference "the confirmation that closed that run"
[ $code -eq 1 ] && grep -qF ": RB01 --reason-input is missing or empty" <<<"$out" \
  && ok "a missing reason for the input: RB01" || ko "missing reason: exit $code: $out"
snapshot input reference --reason-reference "  "
[ $code -eq 1 ] && grep -qF ": RB01 --reason-reference is missing or empty" <<<"$out" \
  && ok "a blank reason for the reference: RB01" || ko "blank reason: exit $code: $out"
snapshot input reference --reason-input "[reason]"
[ $code -eq 1 ] && grep -qF ": RB01 --reason-input is still a template placeholder" <<<"$out" \
  && ok "a placeholder reason: RB01" || ko "placeholder reason: exit $code: $out"
snapshot stage3-reopened reference --reason-input ""
[ $code -eq 1 ] && grep -q ": RB01 " <<<"$out" && grep -q ": RB07 " <<<"$out" \
  && ok "a missing reason does not hide the checks: RB01 and RB07 both named" || ko "reason with checks: $out"

# ---- resolution ----
refuses "a name that is no commit" RB02 "--reference-commit 'no-such-tag' is not a commit" input no-such-tag
refuses "a commit of another repository" RB02 "is not a commit" input 0123456789abcdef0123456789abcdef01234567
run python3 "$T/drive.py" "$kit/tools" 2027-06-15 snapshot --repo "$E" --input-commit=--all --reference-commit reference \
  --reason-input a --reason-reference b
[ $code -eq 1 ] && grep -qF ": RB02 --input-commit '--all' is not a commit" <<<"$out" \
  && ok "a revision that git would read as an option is never passed to it: RB02" || ko "--all: exit $code: $out"

# ---- unrelated and reversed ----
orphan="$(ct reference "Unrelated history: the state as at the reference")"
refuses "unrelated commits: an orphan history" RB03 "the commits are unrelated" input "$orphan"
only RB03
refuses "reversed commits: reference before input" RB04 "the commits are reversed" reference input
refuses "the same commit twice" RB04 "are the same commit" reference reference

# ---- the input: stages 1 to 3 confirmed, 4 not ----
refuses "the input where stage 3 is re-opened" RB07 "stage 3 (Gap) is returned, not confirmed" stage3-reopened reference
only RB07
refuses "the input after stage 4 is confirmed" RB08 "stage 4 is already confirmed" reference reconfirmed
snapshot stage4-draft reference
[ $code -eq 0 ] && ok "an input where stage 4 is a draft, not confirmed, passes 2.1: the late boundary is story 2.2's check" \
  || ko "stage4-draft: exit $code: $out"

# ---- the reference: stage 4 confirmed, and the first confirmation after the input ----
refuses "a reference before confirmation" RB09 "stage 4 is handed_over, not confirmed" input stage4-handed-over
only RB09
refuses "a reference after a second confirmation" RB10 \
  "stage 4 is confirmed at $(short reference) (Stage 4 confirmed (D-11)), before the reference $(short reconfirmed)" \
  input reconfirmed
only RB10

# ---- merges on the path ----
# An input on a side branch: S forks from input, is merged into the main line at stage4-handed-over,
# and the main line confirms stage 4 after. S is an ancestor of the new reference, not first-parent.
S="$(ct input "A side branch from the input" input)"
H="$(ct stage4-handed-over "Merge the side branch" stage4-handed-over "$S")"
B1="$(ct reference "Stage 4 confirmed, after the merge" "$H")"
G merge-base --is-ancestor "$S" "$B1" || ko "the side commit is not an ancestor of the reference built"
refuses "an input on a side branch" RB05 "is an ancestor of the reference" "$S" "$B1"
only RB05
snapshot input "$B1"
[ $code -eq 0 ] && grep -qF "(1 merge read)" <<<"$out" \
  && ok "a merge whose side branch leaves stage 4 alone is read and passes" || ko "harmless merge: exit $code: $out"

# A stage 4 confirmation on a merged side branch: the side branch confirms, the merge brings it in.
C="$(ct reference "Stage 4 confirmed on a side branch" stage4-handed-over)"
M1="$(ct stage4-handed-over "Work on the main line" stage4-handed-over)"
B2="$(ct reference "Merge the confirmation" "$M1" "$C")"
refuses "a stage 4 confirmation on a merged side branch" RB11 \
  "on which stage 4 goes from handed_over to confirmed at $(short "$C")" input "$B2"
only RB11

# Confirmed and re-opened on the side branch: its two ends agree, so only the walk sees it.
C2="$(ct stage4-returned "Stage 4 re-opened on the side branch" "$C")"
M2="$(ct stage4-handed-over "Merge the side branch back" "$M1" "$C2")"
B3="$(ct reference "Stage 4 confirmed on the main line" "$M2")"
refuses "a side branch that confirms and re-opens stage 4" RB11 "goes from handed_over to confirmed" input "$B3"
grep -qF "goes from confirmed to returned" <<<"$out" && ok "  and the re-opening on it is named too" \
  || ko "the re-opening on the side branch is not named: $out"
only RB11

# ---- the state file ----
refuses "a state file the commits do not have" RB06 "assessment/nowhere.yml is not in the commit" \
  input reference --state assessment/nowhere.yml
NS="$(G rev-parse "reference^{tree}")"
noyaml="$(printf 'stages: [\n' | G hash-object -w --stdin)"
tree="$(G ls-tree "$NS" assessment | awk '{print $3}')"
newsub="$(G ls-tree "$tree" | sed "s/[0-9a-f]\{40\}\(	engagement-state.yml\)$/$noyaml\1/" | G mktree)"
newroot="$(G ls-tree "$NS" | sed "s/[0-9a-f]\{40\}\(	assessment\)$/$newsub\1/" | G mktree)"
bad="$(G commit-tree "$newroot" -p stage4-handed-over -m "A broken state file")"
B4="$(ct reference "Stage 4 confirmed after the broken one" "$bad")"
refuses "a state file broken on the path" RB06 "on the path between the commits, the state cannot be read" input "$B4"

# ---- the command line and the structured result ----
run2 python3 "$kit/tools/replay.py" snapshot --repo "$E" --reference-commit reference --reason-input a --reason-reference b
[ $code -eq 2 ] && ok "no --input-commit: a usage error, exit 2" || ko "no --input-commit: exit $code"
run2 python3 "$kit/tools/replay.py" snapshot --repo "$E" --input-commit input --reference-commit reference \
  --reason-input a --reason-reference b --today 2027-06-15
[ $code -eq 2 ] && ok "the command line has no --today" || ko "--today accepted: exit $code"
python3 - "$kit/tools" "$E" "$(G rev-parse input)" "$(G rev-parse reference)" <<'PY' || fail=1
import os, sys
sys.path.insert(0, sys.argv[1])
import replay
E, a, b = sys.argv[2:5]
bad = 0
def check(cond, m):
    global bad
    print(("✓ " if cond else "✗ ") + m)
    bad |= not cond
held, refusals = replay.check_boundaries(E, "input", "reference", " why the input ", "why the reference")
check(refusals == [] and held.input == a and held.reference == b and held.root == os.path.realpath(E),
      "check_boundaries returns both commits in full and the repository root")
check(held.reason_input == "why the input" and held.reason_reference == "why the reference",
      "the reasons are kept, trimmed, beside the checks")
check(held.path[-1] == b and a not in held.path and len(held.path) == 6 and held.merges == [],
      "the path is the first-parent history after the input, ending with the reference")
check([r for r, _ in held.checks] == ["RB05", "RB07", "RB08", "RB09", "RB10", "RB11"],
      f"the checks that held, in order: {[r for r, _ in held.checks]}")
check(set(replay.BOUNDARY_RULES) == {f"RB{n:02d}" for n in range(1, 12)}, "BOUNDARY_RULES lists RB01 to RB11")
held, refusals = replay.check_boundaries(E, "reference", "input", "", None)
rules = sorted(r.rule for r in refusals)
check(held is None and rules == ["RB01", "RB01", "RB04", "RB08", "RB09"], f"every reason is reported: {rules}")
sys.exit(bad)
PY

exit $fail
