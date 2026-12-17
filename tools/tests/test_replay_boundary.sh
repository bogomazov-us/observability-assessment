#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/replay.py snapshot, the boundary checks (story 2.1 of planning/replay), on the
# fixture engagement (fixtures/replay). `input` to `reference` holds; unrelated commits, reversed
# commits, a reference before confirmation, a reference after a second confirmation, an input on
# a side branch, a stage 4 confirmation on a merged side branch, an input where stage 3 is
# re-opened and a missing reason each refuse with their named reason. The side branches and
# merges are built here, on the fixture's own trees with git commit-tree, so build.py stays as it
# is and the working tree (main, with the retention record) is never checked out elsewhere. The
# retention check runs first, on a fixed day, through replay.main() from Python (drive.py). When
# the boundaries hold, snapshot goes on to write (story 2.2, test_replay_snapshot.sh): each run
# here starts from an empty store and no manifest, and an input where stage 4 had begun passes
# these checks and is then refused by the snapshot's own (RS04, RS05, RS14). F-001 and F-002 are
# declared supplied. No network.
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
STORE="$T/store"; mkdir -p "$STORE"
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
G() { git -C "$E" "$@"; }
# ct TREE-OF MESSAGE PARENT...: a commit with the tree of the commit TREE-OF and the parents given
ct() { local tree="$1" msg="$2"; shift 2; local p=(); for x in "$@"; do p+=(-p "$x"); done; G commit-tree "$tree^{tree}" ${p[@]+"${p[@]}"} -m "$msg"; }
short() { G rev-parse --short "$1"; }
# state_tree REV FILTER...: the tree of REV with its state file replaced by what FILTER prints, given
# the old one on standard input; an empty output leaves the state file out
state_tree() {
  local rev="$1" text blob sub; shift
  text="$(G show "$rev:assessment/engagement-state.yml" | "$@")"
  sub="$(G ls-tree "$rev:assessment" | grep -v $'\tengagement-state.yml$')"
  if [ -n "$text" ]; then
    blob="$(printf '%s\n' "$text" | G hash-object -w --stdin)"
    sub="$sub"$'\n'"100644 blob $blob"$'\t'"engagement-state.yml"
  fi
  sub="$(printf '%s\n' "$sub" | G mktree)"
  G ls-tree "$rev^{tree}" | sed "s/[0-9a-f]\{40\}\($(printf '\t')assessment\)$/$sub\1/" | G mktree
}
drop() { cat >/dev/null; }
not_yaml() { cat >/dev/null; printf 'stages: [\n'; }
# edit4 'KEY: VALUE': stage 4 of the state on standard input with KEY set to the YAML VALUE
edit4() {
  python3 -c 'import sys, yaml
doc = yaml.safe_load(sys.stdin)
s = next(x for x in doc["stages"] if x["number"] == 4)
s.update(yaml.safe_load(sys.argv[1]))
sys.stdout.write(yaml.safe_dump(doc, sort_keys=False))' "$1"
}

# snapshot INPUT REFERENCE [ARGS...]: the boundary check with both reasons, on day TODAY, from an
# empty store and no manifest
snapshot() {
  local a="$1" b="$2"; shift 2
  chmod -R u+w "$STORE"; rm -rf "${STORE:?}/stage-4" "$E/replay/manifest.yml"
  run python3 "$T/drive.py" "$kit/tools" "${TODAY:-2027-06-15}" snapshot --repo "$E" --input-commit "$a" \
    --reference-commit "$b" --reason-input "the last commit before stage 4 began drafting" \
    --reason-reference "the confirmation that closed that run" --supplied F-001,F-002 "$@"
}
# refuses NAME RULE TEXT INPUT REFERENCE [ARGS...]: exit 1 and one line holding `: RULE ` and TEXT
refuses() {
  local name="$1" rule="$2" text="$3"; shift 3
  snapshot "$@"
  if [ $code -eq 1 ] && grep -F ": $rule " <<<"$out" | grep -qF -- "$text"; then ok "$name: $rule"
  else ko "$name: expected exit 1 and $rule ($text), got exit $code: $out"; fi
}
# held: the boundaries hold, and no boundary check refused
held() { grep -q "^boundaries hold:" <<<"$out" && ! grep -qE ': RB[0-9]{2} ' <<<"$out"; }
# only RULE...: the refusals in $out name exactly these rules
only() {
  local got want
  got="$(grep -oE ': R[BS][0-9]{2} ' <<<"$out" | tr -d ': ' | sort -u | tr '\n' ' ')"
  want="$(printf '%s\n' "$@" | sort -u | tr '\n' ' ')"
  [ "$got" = "$want" ] && ok "  and no other reason" || ko "  reasons $got, expected $want: $out"
}

# ---- the happy path: input to reference ----
snapshot input reference
if [ $code -eq 0 ] && grep -q "^boundaries hold: input $(short input) .*, reference $(short reference) " <<<"$out" \
  && grep -qF "reason: the last commit before stage 4 began drafting" <<<"$out" \
  && grep -qF "reason: the confirmation that closed that run" <<<"$out" \
  && [ "$(grep -c '^  ok RB' <<<"$out")" = 7 ]; then
  ok "input to reference: the boundaries hold, both reasons beside the seven checks"
else ko "input to reference: exit $code: $out"; fi
rm -rf "${STORE:?}/stage-4" "$E/replay/manifest.yml" "$E/replay/inventory.yml"
run2 python3 "$T/drive.py" "$kit/tools" 2027-06-15 snapshot --repo "$E" --input-commit reference --reference-commit input \
  --reason-input "a" --reason-reference "b"
[ $code -eq 1 ] && ! grep -q "^boundaries hold:" <<<"$so" && grep -q ": RB04 " <<<"$se" \
  && [ "$(G status --porcelain --ignored --untracked-files=all)" = "?? replay/retention.yml" ] \
  && [ -z "$(find "$STORE" -mindepth 1)" ] \
  && ok "a refused boundary writes nothing: the repository holds only the record, ignored files included, and the store is empty" \
  || ko "a refusal wrote something: $se; $(G status --porcelain --ignored --untracked-files=all); $(find "$STORE" -mindepth 1)"

# ---- the retention check comes first ----
TODAY=2027-09-01 snapshot input reference
[ $code -eq 1 ] && grep -q " RT09 " <<<"$out" && ! grep -q "boundaries hold" <<<"$out" \
  && ok "past delete_by, snapshot refuses with RT09 before any boundary is read" || ko "retention first: exit $code: $out"
mv "$R" "$T/retention.yml"
TODAY=2027-06-15 snapshot input reference
[ $code -eq 1 ] && grep -q " RT01 " <<<"$out" && ok "no retention record: RT01" || ko "no record: exit $code: $out"
mv "$T/retention.yml" "$R"
TODAY=2027-09-01 run python3 "$T/drive.py" "$kit/tools" 2027-09-01 snapshot --repo "$E" --input-commit reference \
  --reference-commit input --reason-input ""
[ $code -eq 1 ] && grep -q " RT09 " <<<"$out" && ! grep -q " RB[0-9][0-9] " <<<"$out" \
  && ok "an expired record and reversed commits with no reasons: only RT09, the boundary checks do not run" \
  || ko "retention with bad boundaries: exit $code: $out"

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
[ $code -eq 1 ] && held && ok "an input where stage 4 is a draft with outputs passes 2.1: the late boundary is story 2.2's check" \
  || ko "stage4-draft: exit $code: $out"
only RS04 RS05 RS14
D="$(ct "$(state_tree input edit4 'status: draft')" "Stage 4 marked draft, no outputs yet" input)"
BD="$(ct reference "Stage 4 confirmed after a bare draft" "$D")"
snapshot "$D" "$BD"
[ $code -eq 1 ] && held && grep -qF "at the input, stage 4 is draft, not confirmed" <<<"$out" \
  && ok "an input where stage 4 is marked draft with no outputs passes: 2.1 reads the status only" \
  || ko "draft without outputs: exit $code: $out"
only RS05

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
only RB11 RB14

# Confirmed and re-opened on the side branch: its two ends agree, so only the walk sees it.
C2="$(ct stage4-returned "Stage 4 re-opened on the side branch" "$C")"
M2="$(ct stage4-handed-over "Merge the side branch back" "$M1" "$C2")"
B3="$(ct reference "Stage 4 confirmed on the main line" "$M2")"
refuses "a side branch that confirms and re-opens stage 4" RB11 "goes from handed_over to confirmed" input "$B3"
grep -qF "goes from confirmed to returned" <<<"$out" && ok "  and the re-opening on it is named too" \
  || ko "the re-opening on the side branch is not named: $out"
only RB11 RB14

# The whole record of stage 4, not only its status: a side branch that keeps stage 4 confirmed but
# brings another run's confirmation (another decision_ref, another confirmed_on) refuses.
for f in "decision_ref: D-99" "confirmed_on: 2027-04-30"; do
  k="${f%%:*}"
  X1="$(ct reference "Stage 4 confirmed on a side branch from the input" input)"
  X2="$(ct "$(state_tree reference edit4 "$f")" "Another run's confirmation: $k" "$X1")"
  MX="$(ct stage4-handed-over "Merge the other run" "$M1" "$X2")"
  BX="$(ct reference "Stage 4 confirmed on the main line, after the merge" "$MX")"
  refuses "a side branch that changes only $k while stage 4 stays confirmed" RB11 \
    "($k), its status staying confirmed" input "$BX"
  grep -qF "record changes at $(short "$X2") (" <<<"$out" && ok "  and names the side commit" || ko "side commit not named: $out"
done

# A field written as null where it was absent is a change of the record too.
XN="$(ct "$(state_tree stage4-handed-over edit4 'mixed_harness: null')" "mixed_harness: null on a side branch" stage4-handed-over)"
BXN="$(ct reference "Confirmed after the merge" "$(ct stage4-handed-over "Merge the null" "$M1" "$XN")")"
refuses "a side branch that adds a field as null" RB11 "(mixed_harness), its status staying handed_over" input "$BXN"
only RB11

# Octopus, nested and criss-cross merges, each harmless and harmful.
Sa="$(ct input "Side a" input)"; Sb="$(ct input "Side b" input)"
BO="$(ct reference "Confirmed after an octopus" "$(ct stage4-handed-over "Octopus, harmless" "$M1" "$Sa" "$Sb")")"
snapshot input "$BO"
[ $code -eq 0 ] && ok "an octopus merge whose sides leave stage 4 alone passes" || ko "octopus harmless: $out"
BO2="$(ct reference "Confirmed after an octopus" "$(ct stage4-handed-over "Octopus, harmful" "$M1" "$Sa" "$C")")"
refuses "an octopus merge whose third parent confirms stage 4" RB11 "goes from handed_over to confirmed at $(short "$C")" \
  input "$BO2"
only RB11 RB14
Y="$(ct input "Inner side" input)"; X="$(ct input "Outer side" input)"
BN="$(ct reference "Confirmed after a nested merge" "$(ct stage4-handed-over "Merge the outer side" "$M1" \
  "$(ct input "Merge the inner side into the outer" "$X" "$Y")")")"
snapshot input "$BN"
[ $code -eq 0 ] && ok "a nested merge whose branches leave stage 4 alone passes" || ko "nested harmless: $out"
Y2="$(ct reference "Inner side confirms" stage4-handed-over)"; X2="$(ct stage4-handed-over "Outer side" stage4-handed-over)"
BN2="$(ct reference "Confirmed after a nested merge" "$(ct stage4-handed-over "Merge the outer side" "$M1" \
  "$(ct stage4-handed-over "Merge the inner side into the outer, dropping its state" "$X2" "$Y2")")")"
refuses "a nested merge whose inner branch confirms stage 4" RB11 "to confirmed at $(short "$Y2")" input "$BN2"
only RB11 RB14
for harm in harmless harmful; do
  if [ $harm = harmless ]; then K1="$(ct stage4-handed-over "Cross side, $harm" stage4-handed-over)"
  else K1="$(ct reference "Cross side confirms, $harm" stage4-handed-over)"; fi
  H1="$(ct stage4-handed-over "Cross main, $harm" stage4-handed-over)"
  X1="$(ct stage4-handed-over "Cross merge on main, $harm" "$H1" "$K1")"
  K2="$(ct stage4-handed-over "Cross merge on side, $harm" "$K1" "$H1")"
  BC="$(ct reference "Criss-cross confirmed, $harm" "$X1" "$K2")"
  snapshot input "$BC"
  if [ $harm = harmless ]; then
    [ $code -eq 0 ] && grep -qF "(2 merges read)" <<<"$out" && ok "a criss-cross merge that leaves stage 4 alone passes" \
      || ko "criss-cross harmless: $out"
  else
    [ $code -eq 1 ] && grep -qF "to confirmed at $(short "$K1")" <<<"$out" && ok "a criss-cross merge whose side confirms stage 4: RB11" \
      || ko "criss-cross harmful: $out"
    only RB11 RB14
  fi
done

# A confirmation inherited, not made: a side branch on which nothing changes carries an earlier
# run's confirmation into the reference merge. Stage 4 confirmed at reference (D-11), re-opened at
# stage4-reopened, the input; the merge takes the earlier confirmation from the side.
Q="$(ct reference "A side branch from the earlier confirmation, no change" reference)"
BI="$(ct reference "Merge the earlier run's confirmation as the reference" stage4-reopened "$Q")"
refuses "a reference merge inheriting an earlier confirmation through an unchanged side branch" RB14 \
  "brings $(short "$Q") (A side branch from the earlier confirmation, no change), where stage 4 is already confirmed (D-11)" \
  stage4-reopened "$BI"
only RB14
python3 - "$kit/tools" "$E" "$BI" <<'PY' || fail=1
import sys
sys.path.insert(0, sys.argv[1])
import replay
held, refusals = replay.check_boundaries(sys.argv[2], "stage4-reopened", sys.argv[3], "a", "b")
ok = held is None and [r.rule for r in refusals] == ["RB14"]
print(("✓ " if ok else "✗ ") + f"  check_boundaries() refuses it too: {[str(r) for r in refusals]}")
sys.exit(not ok)
PY
BI2="$(ct reference "Merge the earlier confirmation itself as the reference" stage4-reopened reference)"
refuses "a reference merge whose side parent is the earlier confirmation itself" RB14 \
  "brings $(short reference) (Stage 4 confirmed (D-11)), where stage 4 is already confirmed" stage4-reopened "$BI2"
only RB14
L="$(ct stage4-reopened "Main line, stage 4 re-opened" stage4-reopened)"
Q2="$(ct stage4-reopened "Side line, stage 4 re-opened" stage4-reopened)"
BH="$(ct reconfirmed "Stage 4 confirmed again on the main line" "$(ct stage4-reopened "Merge, stage 4 unconfirmed on both sides" "$L" "$Q2")")"
snapshot stage4-reopened "$BH"
held && grep -qF "ok RB14: no merge on the path brings a side commit where stage 4 is confirmed" <<<"$out" \
  && ok "a side branch merged while stage 4 is unconfirmed on both sides passes" || ko "unconfirmed both sides: $out"

# ---- history the walk cannot establish ----
# A side commit whose parent has no state file: an unknown transition is not an unchanged one.
P0="$(ct "$(state_tree "$(G rev-list --max-parents=0 main)" drop)" "Before any state file" "$(G rev-list --max-parents=0 main)")"
SP="$(ct reference "Stage 4 confirmed on top of no state" "$P0")"
BP="$(ct reference "Confirmed after the merge" "$(ct stage4-handed-over "Merge it" "$M1" "$SP")")"
refuses "a side commit whose parent has no state file" RB06 "a parent of $(short "$SP") (Stage 4 confirmed on top of no state) on a side branch" input "$BP"
# An unrelated history merged in, its root already holding a confirmed stage 4.
O="$(ct reference "An unrelated root, stage 4 confirmed")"
BU="$(ct reference "Confirmed after the merge" "$(ct stage4-handed-over "Merge an unrelated history" "$M1" "$O")")"
refuses "an orphan side branch holding a confirmed stage 4" RB13 "brings an unrelated history" input "$BU"
# A shallow clone, grafts, a missing object: the history is not there to read.
run git clone -q --no-local --depth 3 --no-single-branch "file://$E" "$T/shallow"
mkdir -p "$T/shallow/replay"; cp "$R" "$T/shallow/replay/"
run python3 "$T/drive.py" "$kit/tools" 2027-06-15 snapshot --repo "$T/shallow" --input-commit HEAD~2 --reference-commit HEAD \
  --reason-input a --reason-reference b
[ $code -eq 1 ] && grep -qF ": RB12 the repository is a shallow clone" <<<"$out" && ok "a shallow clone: RB12" \
  || ko "shallow: exit $code: $out"
cp -R "$E" "$T/grafted"
mkdir -p "$T/grafted/.git/info"; G rev-parse stage4-returned >"$T/grafted/.git/info/grafts"
run python3 "$T/drive.py" "$kit/tools" 2027-06-15 snapshot --repo "$T/grafted" --input-commit input --reference-commit reference \
  --reason-input a --reason-reference b
[ $code -eq 1 ] && grep -qF ": RB12 the repository has info/grafts" <<<"$out" && ok "grafts that cut the history: RB12" \
  || ko "grafts: exit $code: $out"
cp -R "$E" "$T/missing"
gone="$(G rev-parse stage4-returned)"
rm -f "$T/missing/.git/objects/${gone:0:2}/${gone:2}"
run python3 "$T/drive.py" "$kit/tools" 2027-06-15 snapshot --repo "$T/missing" --input-commit input --reference-commit reference \
  --reason-input a --reason-reference b
[ $code -eq 1 ] && grep -qF ": RB12 the history cannot be read: git rev-list failed" <<<"$out" \
  && ok "a commit object missing on the path: a failed read refuses (RB12), never an empty history" \
  || ko "missing object: exit $code: $out"
# A state file in the tree whose object is missing: never taken for an absent state file.
cp -R "$E" "$T/lost"
lost="$(G rev-parse stage4-returned:assessment/engagement-state.yml)"
rm -f "$T/lost/.git/objects/${lost:0:2}/${lost:2}"
run python3 "$T/drive.py" "$kit/tools" 2027-06-15 snapshot --repo "$T/lost" --input-commit input --reference-commit reference \
  --reason-input a --reason-reference b --supplied F-001,F-002
[ $code -eq 1 ] && grep -qF ": RB12 the history cannot be read: assessment/engagement-state.yml is in the commit $(G rev-parse --short=12 stage4-returned) but its object cannot be read" <<<"$out" \
  && ! grep -q "is not in the commit" <<<"$out" \
  && ok "a state object missing on the path: RB12, not an absent state file" || ko "lost state object: exit $code: $out"
# A replacement that would change the verdict: reconfirmed grafted straight onto the input would
# hide the earlier confirmation at reference. Read as stored, it still refuses with RB10.
G replace --graft reconfirmed input
[ "$(G rev-parse reconfirmed^)" = "$(G rev-parse input)" ] || ko "the replace ref is not in force for git itself"
refuses "a replace ref that hides an earlier confirmation is ignored" RB10 "stage 4 is confirmed at $(short reference)" \
  input reconfirmed
G replace -d "$(G rev-parse reconfirmed)" >/dev/null

# ---- the state file ----
refuses "a state file the commits do not have" RB06 "assessment/nowhere.yml is not in the commit" \
  input reference --state assessment/nowhere.yml
bad="$(ct "$(state_tree reference not_yaml)" "A broken state file" stage4-handed-over)"
B4="$(ct reference "Stage 4 confirmed after the broken one" "$bad")"
refuses "a state file broken on the path" RB06 "on the path between the commits, the state cannot be read" input "$B4"
bad="$(ct "$(state_tree reference sed 's/confirmed_on: 2027-03-10/confirmed_on: 2027-13-01/')" "An impossible date" stage4-handed-over)"
B5="$(ct reference "Stage 4 confirmed after the impossible date" "$bad")"
refuses "a date PyYAML cannot construct, on the path" RB06 "is not YAML: month must be in 1..12" input "$B5"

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
check([r for r, _ in held.checks] == ["RB05", "RB07", "RB08", "RB09", "RB10", "RB11", "RB14"],
      f"the checks that held, in order: {[r for r, _ in held.checks]}")
check(set(replay.BOUNDARY_RULES) == {f"RB{n:02d}" for n in range(1, 15)}, "BOUNDARY_RULES lists RB01 to RB14")
held, refusals = replay.check_boundaries(E, "reference", "input", "", None)
rules = sorted(r.rule for r in refusals)
check(held is None and rules == ["RB01", "RB01", "RB04", "RB08", "RB09"], f"every reason is reported: {rules}")
sys.exit(bad)
PY

exit $fail
