#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/agent/prompt.sh and the rule files the stage prompts name.
# The assembled prompts of both types are pinned byte for byte in tools/tests/fixtures/prompts/.
# After a deliberate prompt change, refresh them: UPDATE_GOLDEN=1 tools/tests/test_prompt.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
P=tools/agent/prompt.sh
# the harness version in the prompt changes with every commit; the goldens pin it
export KIT_HARNESS=0.0.0+golden
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
FAIL=0
BUDGET=2600 # words per assembled stage prompt, every stage (2500 until the inputs check, backlog 26)
pass() { echo "✓ $*"; }
fail() { echo "✗ $*"; FAIL=1; }

for n in 1 2 3 4 5 6; do
  "$P" "$n" "$T/s$n.md"
  head -1 "$T/s$n.md" | grep -q "^# Observability stage $n " && pass "stage $n first" || fail "stage $n: stage file not first"
  for h in "boundaries common to every stage" "every claim cites its evidence" \
           "claims stay within what was checked" "owner questions stay open" "progress log"; do
    grep -qF "# Rule: $h" "$T/s$n.md" && pass "stage $n has rule: $h" || fail "stage $n lacks rule: $h"
  done
  grep -qF "progress/stage-$n.md" "$T/s$n.md" && pass "stage $n log path" || fail "stage $n: log path not set"
  grep -qF "check engagement-state.yml $n\`" "$T/s$n.md" && pass "stage $n gate check" || fail "stage $n: gate check not set to $n"
  grep -qF "stage-N.md" "$T/s$n.md" && fail "stage $n: N left in place" || pass "stage $n: N replaced"
  grep -qF "prompt.sh $n\`" "tools/agent/stage-$n-"*.md && pass "stage $n names its command" || fail "stage $n: header does not name prompt.sh $n"
  # a rule must live in one place: the stage file does not repeat it
  for s in "## Progress log" "## Claims stay within what was checked" "No client data leaves the engagement repository"; do
    grep -qF "$s" tools/agent/stage-"$n"-*.md && fail "stage $n repeats: $s" || pass "stage $n does not repeat: $s"
  done
done

# a long stage keeps its reference in a file the prompt links, not one prompt.sh appends
for n in 2 3; do
  R=tools/agent/reference/stage-$n-reference.md
  [ -f "$R" ] && grep -qF "(reference/stage-$n-reference.md)" tools/agent/stage-$n-*.md \
    && pass "stage $n links its reference" || fail "stage $n: reference missing or not linked"
  grep -qF "# Observability stage $n reference" "$T/s$n.md" && fail "stage $n: reference appended" || pass "stage $n: reference not appended"
done

# size budget: every assembled prompt fits, for every type and stage that has a file
for n in 1 2 3 4 5 6; do
  w=$(( $(wc -w < "$T/s$n.md") ))
  [ "$w" -le "$BUDGET" ] && pass "stage $n prompt $w words (≤ $BUDGET)" || fail "stage $n prompt $w words (> $BUDGET)"
done
for f in sre/agent/stage-[1-6]-*.md; do
  [ -f "$f" ] || continue
  n="${f#sre/agent/stage-}"; n="${n%%-*}"
  if "$P" --assessment sre "$n" "$T/sre$n.md"; then
    w=$(( $(wc -w < "$T/sre$n.md") ))
    [ "$w" -le "$BUDGET" ] && pass "sre stage $n prompt $w words (≤ $BUDGET)" || fail "sre stage $n prompt $w words (> $BUDGET)"
  else fail "sre stage $n: prompt.sh failed"; fi
done

# SRE: the same structural checks on its six stages, where the structure is shared. By design
# the SRE stage file opens with "# SRE stage N", names "--assessment sre N", and the rules point
# at sre/engagement-state.yml and sre/progress/; every stage links its reference.
for n in 1 2 3 4 5 6; do
  f="$(ls sre/agent/stage-"$n"-*.md)"
  "$P" --assessment sre "$n" "$T/sre$n.md"
  head -1 "$T/sre$n.md" | grep -q "^# SRE stage $n " && [ "$(head -1 "$f")" = "$(head -1 "$T/sre$n.md")" ] \
    && pass "sre stage $n first" || fail "sre stage $n: stage file not first"
  for h in "boundaries common to every stage" "every claim cites its evidence" \
           "claims stay within what was checked" "owner questions stay open" "progress log"; do
    grep -qF "# Rule: $h" "$T/sre$n.md" && pass "sre stage $n has rule: $h" || fail "sre stage $n lacks rule: $h"
  done
  grep -qF "Keep \`sre/progress/stage-$n.md\`" "$T/sre$n.md" && pass "sre stage $n log path" || fail "sre stage $n: log path not sre/progress/stage-$n.md"
  grep -qF "check sre/engagement-state.yml $n\`" "$T/sre$n.md" && pass "sre stage $n gate check" || fail "sre stage $n: gate check not set to $n"
  grep -qF "stage-N.md" "$T/sre$n.md" && fail "sre stage $n: N left in place" || pass "sre stage $n: N replaced"
  st=$(sed -n '/^# Rule:/,$p' "$T/sre$n.md" | grep -o "[a-z/]*engagement-state\.yml" | sort -u)
  [ "$st" = "sre/engagement-state.yml" ] && pass "sre stage $n rules name only sre/engagement-state.yml" \
    || fail "sre stage $n rules name another state file: $st"
  grep -qF "prompt.sh --assessment sre $n\`" "$f" && pass "sre stage $n names its command" || fail "sre stage $n: header does not name prompt.sh --assessment sre $n"
  for s in "## Progress log" "## Claims stay within what was checked" "No client data leaves the engagement repository"; do
    grep -qF "$s" "$f" && fail "sre stage $n repeats: $s" || pass "sre stage $n does not repeat: $s"
  done
  [ -f "sre/agent/reference/stage-$n-reference.md" ] && grep -qF "(reference/stage-$n-reference.md)" "$f" \
    && pass "sre stage $n links its reference" || fail "sre stage $n: reference missing or not linked"
  grep -qF "# SRE stage $n reference" "$T/sre$n.md" && fail "sre stage $n: reference appended" || pass "sre stage $n: reference not appended"
done

# inputs checked before a stage starts (backlog 26): the rule is in every assembled prompt; each
# stage file has an "Inputs" table, rows required unless marked (optional), the marker only there
# the rows of a stage's Inputs table, without its header row and separator row
inputs() { awk '/^## Inputs/{p=1; h=0; next} /^## /{p=0} p && /^\|/ { if ($0 ~ /^\|[ :|-]+$/) next; if (!h) { h=1; next } print }' "$1"; }
for f in tools/agent/stage-[1-6]-*.md sre/agent/stage-[1-6]-*.md; do
  n="${f##*/stage-}"; n="${n%%-*}"; t=obs; o="$T/s$n.md"; case "$f" in sre/*) t=sre; o="$T/sre$n.md";; esac
  grep -qF 'Then check "Inputs": rows are required unless *(optional)*' "$o" \
    && pass "$t stage $n: inputs checked before it starts" || fail "$t stage $n: no inputs check in the prompt"
  req=$(inputs "$f" | grep -vF '*(optional)*' | grep -vcF 'Combined format' || true)
  [ "$req" -ge 1 ] && pass "$t stage $n: $req required inputs" || fail "$t stage $n: no required input in its Inputs table"
  out=$(grep -F '*(optional)*' "$f" | grep -vxF -f <(inputs "$f") || true)
  [ -z "$out" ] && pass "$t stage $n: (optional) only on Inputs rows" || fail "$t stage $n: (optional) outside Inputs: $out"
done
# the inputs a stage stopped on, or must not start without, stay required
for c in "sre/agent/stage-2-target-model.md|The client's stated needs" \
         "sre/agent/stage-5-maturity.md|Format (focused or full)" \
         "tools/agent/stage-6-recommendations.md|Buyer's question" \
         "sre/agent/stage-6-recommendations.md|Buyer's question"; do
  f="${c%%|*}"; r="${c#*|}"
  inputs "$f" | grep -F "$r" | grep -qvF '*(optional)*' && pass "$f: required: $r" || fail "$f: not a required input: $r"
done
# an unanswered support mode does not stop stage 5: step 8 or 9 marks it not confirmed
for f in tools/agent/stage-5-maturity.md sre/agent/stage-5-maturity.md; do
  inputs "$f" | grep -F "upport mode as the owner stated it" | grep -qF '*(optional)*' \
    && grep -qF 'not confirmed by the evidence' "$f" && pass "$f: support mode optional, scored not confirmed" \
    || fail "$f: support mode required, or no not-confirmed reading"
done

# the optional second reading: started by a person, recommendations only, no gate
R=tools/agent/review-findings.md
grep -qF "(rules/claims.md)" "$R" && pass "second reading names the claim rules" || fail "second reading: claim rules not named"
grep -qF "never write \`confirmed\`, a verdict or a D- id" "$R" && pass "second reading writes no status, verdict or decision" \
  || fail "second reading: the status boundary is not stated"
grep -qF "a file not yet named by a review in the state file" "$R" && pass "second reading writes only into a round not yet recorded" \
  || fail "second reading: may write into a recorded round"
grep -qF "stagegate.py check" "$R" && fail "second reading runs a gate check" || pass "second reading is not a stage: no gate check"
grep -qF "tools/agent/review-findings.md" scripts/files.sh && pass "second reading is in the PDF" || fail "second reading not in scripts/files.sh"

# stage 5 and the maturity model version (method/maturity-model.md, "Model versions")
grep -qF "python3 tools/maturity.py --migrate maturity.yml" "$T/s5.md" && grep -qF "exits 0 with no W02; the file says \`model_version: 2\`" "$T/s5.md" \
  && pass "observability stage 5 migrates a v1 baseline and ends on model_version 2" || fail "stage 5: no model-version transition"
grep -qF "the \`id\` fields and \`na_criteria\` that belong to the observability model" "$T/sre5.md" \
  && pass "SRE stage 5 leaves out the observability version, ids and na_criteria" || fail "sre stage 5: template fields not excluded"

# owner questions (templates/owner-questions.md, rules 3 and 6): every stage, stage 6 of both
# types included, appends its open questions to owner-questions.md as one batch; no count
flat() { tr -s ' \n' ' ' < "$1"; }  # the text on one line, so a phrase may wrap
sect() { awk -v h="## $2" '$0 == h { f = 1; next } f && /^## / { exit } f' "$1" | tr -s ' \n' ' '; }
# The reference is read separately. Keep step 0 and the worked cases in sync.
method="$(sect "$T/sre4.md" Method)"
[[ "$method" == *'Before assigning ids, reconcile candidates against `findings/` and one another (reference, Reconciliation). Preserve existing files.'* ]] \
  && pass "SRE reconciles before allocating ids" || fail "missing SRE reconciliation step"
reconcile="$(sect sre/agent/reference/stage-4-reference.md Reconciliation)"
for rule in 'every material pass condition' 'Keep its id, text and verdict intact' \
  'Preserve distinct owners, failure modes and remedies' 'for human review before assigning' \
  'Combine two drafts about the same missed page' 'An independent risk of expired signing keys'; do
  [[ "$reconcile" == *"$rule"* ]] && pass "SRE reconciliation: $rule" || fail "missing: $rule"
done

# Check the assembled SRE task even when refreshing the goldens. Weak substitutes
# (a smoke test, a boot or a firing alarm) must be explicitly ruled out.
closure="$(sect "$T/sre4.md" "Closing criterion")"
for condition in \
  'confirmed scope, owner and observable pass conditions' \
  'missing requirements as open owner questions' \
  'a smoke test alone cannot establish the SLO' \
  'journey results from every required location over the full SLO window' \
  'distinguish restore from empty-store startup. Neither proves service recovery' \
  'successful user journeys, elapsed time against RTO and data loss against RPO' \
  'for each store, require evidence that both missed and failed backups alert the accountable responder' \
  'A firing alarm alone cannot prove delivery'; do
  [[ "$closure" == *"$condition"* ]] && pass "sre stage 4: $condition" || fail "sre stage 4 missing: $condition"
done

for p in s1 s2 s3 s4 s5 s6 sre1 sre2 sre3 sre4 sre5 sre6; do
  t="$(flat "$T/$p.md")"
  case "$t" in *'the files the stage names under "Output" and `owner-questions.md`;'*) ;; *) false ;; esac \
    && case "$t" in *"or edit a review or an existing question; only add new, unanswered ones."*) ;; *) false ;; esac \
    && case "$t" in *'lists under "Inputs", and `owner-questions.md`;'*) ;; *) false ;; esac \
    && case "$t" in *"Every stage, stage 6 included, writes its open questions into \`owner-questions.md\`: one batch per stage, never split by a count."*) ;; *) false ;; esac \
    && case "$t" in *"never reused or renumbered. On rework, only reword your own open questions; new substance or \`blocks\` takes a new \`Q-\` id"*) ;; *) false ;; esac \
    && case "$t" in *"per item its claim, basis and candidates, then a one-line answer form"*) ;; *) false ;; esac \
    && pass "$p: owner-questions.md is every stage's output, appended, one batch per stage" \
    || fail "$p: owner-questions rule or boundary missing"
done
for f in tools/agent/stage-6-*.md sre/agent/stage-6-*.md; do
  grep -qF 'You write only the files named under "Output".' "$f" && sect "$f" Output | grep -qF '`owner-questions.md`' \
    && pass "$f: Output names owner-questions.md" || fail "$f: owner-questions.md not in its Output"
done
sect tools/agent/stage-6-*.md Output | grep -qF '"Needs a decision" (card, decision, decider role, `Q-` id)' \
  && pass "observability stage 6: \"Needs a decision\" carries the Q- id" || fail "observability stage 6: Needs a decision without Q- id"
sect sre/agent/reference/stage-6-reference.md Output | grep -qF '"Needs a decision": card, decision, decider role, and the `Q-` id' \
  && pass "SRE stage 6: \"Needs a decision\" carries the Q- id" || fail "SRE stage 6: Needs a decision without Q- id"
# no fixed owner-question batch size: the obsolete phrases in the files that described one, and any
# count per batch in the owner-question rule and template; grep exits 1 for no match, 2 on error
nolimit() {  # nolimit PATTERN FILE...
  local rc=0 out; out="$(grep -niE "$1" "${@:2}")" || rc=$?
  case $rc in
    1) pass "no fixed owner-question batch size: /$1/" ;;
    0) fail "a fixed batch size remains:"; echo "$out" ;;
    *) fail "batch-size check: grep failed ($rc)" ;;
  esac
}
nolimit "about ten|ten per batch|batch of about ten|one sitting" templates/owner-questions.md templates/sow.md \
  sre/README.md sre/agent/reference/stage-2-reference.md sre/agent/reference/stage-4-reference.md
nolimit "[0-9]+ (questions )?(per|a|in a|to a) batch|(at most|up to|about) [0-9]+ questions" \
  tools/agent/rules/owner-questions.md templates/owner-questions.md

# evidence source per dimension (backlog 29): the stages that gather evidence name the shared
# reference in their boundaries; prompt.sh does not append it; it has a row per dimension of both models
E=tools/agent/reference/evidence-sources.md
for f in tools/agent/stage-[1345]-*.md sre/agent/stage-[1345]-*.md; do
  n="${f##*/stage-}"; n="${n%%-*}"; t=obs; o="$T/s$n.md"; l="(reference/evidence-sources.md)"
  case "$f" in sre/*) t=sre; o="$T/sre$n.md"; l="(../../tools/agent/reference/evidence-sources.md)";; esac
  [ -f "$E" ] && sect "$f" Boundaries | grep -qF "Look for evidence where [evidence sources]$l" \
    && pass "$t stage $n names the evidence sources" || fail "$t stage $n: evidence sources not named in its boundaries"
  grep -qF "# Evidence sources per dimension" "$o" && fail "$t stage $n: evidence sources appended" || pass "$t stage $n: evidence sources not appended"
done
# the tables list the models' dimensions exactly, in order: number, name and id against tools/maturity.py
# (DIMENSIONS_V2, SRE_DIMENSIONS), which the calculator checks every maturity file against
want="$(cd tools && python3 -c 'import maturity as m
for n, (a, i) in m.DIMENSIONS_V2.items(): print(f"obs|{n}|{a}|{i}")
for n, a in m.SRE_DIMENSIONS.items(): print(f"sre|{n}|{a}")')"
got="$(awk -F' [|] ' '/^## Observability dimensions/{t="obs"} /^## SRE dimensions/{t="sre"}
  t && /^[|] [0-9]+ [|]/ { sub(/^[|] /, ""); d = $2
    if (t == "obs") { sub(/ [(]`/, "|", d); sub(/`[)]$/, "", d) }
    print t "|" $1 "|" d }' "$E")"
[ -n "$want" ] && [ "$got" = "$want" ] && pass "evidence sources: every dimension of both models, in order, with its name and id" \
  || { fail "evidence sources: dimension tables differ from tools/maturity.py"; diff <(echo "$want") <(echo "$got") || true; }
f="$(flat "$E")"
case "$f" in *"it grants no access.** Search only the locations the stage's \"Inputs\" list and the data-handling decision allow."*) true ;; *) false ;; esac \
  && pass "evidence sources: grants no access; only the stage's inputs are searched" || fail "evidence sources: no access precedence"
case "$f" in *"Not found there is not shown absent."*"Missing in one place does not undo sufficient evidence from another."*"Ask the owner where it is"*) true ;; *) false ;; esac \
  && pass "evidence sources: not found is not absent; other evidence still counts; the owner is asked" || fail "evidence sources: absence or owner-question rule missing"

# agent mode per stage (backlog 24): each stage file declares its mode once, in its header, and the
# whole declaration, normalised to one line, equals the canonical one for its stage
mode_decl() {  # mode_decl FILE: the header's Mode paragraph on one line, plus a mark if "Mode:" recurs
  awk '/^---$/{exit} /^\*\*Mode:\*\*/{p=1} p && /^$/{p=0} p' "$1" | tr -s ' \n' ' ' | sed 's/ $//'
  [ "$(grep -c 'Mode:' "$1")" -eq 1 ] || echo "(more than one mode declaration)"
}
mode_want() {  # mode_want TRACK N: the canonical declaration
  local l=README.md#agent-mode; [ "$1" = sre ] && l=../../tools/agent/README.md#agent-mode
  if [ "$2" = 6 ]; then echo "**Mode:** approvals for every client-system call; auto mode only for engagement-repository work ([agent mode]($l))."
  else echo "**Mode:** approvals throughout; auto mode is not allowed ([agent mode]($l))."; fi
}
mode_ok() { [ "$(mode_decl "$1")" = "$(mode_want "$2" "$3")" ]; }  # mode_ok FILE TRACK N
for f in tools/agent/stage-[1-6]-*.md sre/agent/stage-[1-6]-*.md; do
  n="${f##*/stage-}"; n="${n%%-*}"; t=obs; case "$f" in sre/*) t=sre;; esac
  mode_ok "$f" "$t" "$n" && pass "$f: declares the canonical mode for stage $n" \
    || { fail "$f: mode declaration is not the canonical one"; echo "  got:  $(mode_decl "$f")"; echo "  want: $(mode_want "$t" "$n")"; }
done
# the second reading is not a stage but declares a mode the same way: approvals throughout
mode_ok tools/agent/review-findings.md obs 1 && pass "second reading declares approvals throughout" \
  || { fail "second reading: mode declaration is not the canonical one"; echo "  got:  $(mode_decl tools/agent/review-findings.md)"; }
case "$(flat tools/agent/review-findings.md)" in *"The person checks the active mode against that line before starting the reading"*"the hand-over to the reviewer names a mode that differed and any read the tool's classifier refused"*) true ;; *) false ;; esac \
  && pass "second reading: the person's mode check; a mismatch or refusal reported in the hand-over" || fail "second reading: no mode check or hand-over report"
# negative cases on temporary copies: each must be refused
M="$T/mode"; mkdir -p "$M"
cp tools/agent/stage-3-gap.md "$M/exc.md"
sed -i.bak 's/auto mode is not allowed (\[agent/auto mode is not allowed, except for exports ([agent/' "$M/exc.md"
cp tools/agent/stage-3-gap.md "$M/second.md"
printf '\n**Mode:** auto mode is allowed.\n' >> "$M/second.md"
awk '/^## Inputs/ && !d {print "Mode: auto mode allowed for exports."; print ""; d=1} 1' sre/agent/stage-4-findings.md > "$M/body.md"
awk '/^\*\*Mode:\*\*/{print "**Mode:** approvals; auto mode is allowed only after the approved read-only re-checks of"; print "client systems ([agent mode](README.md#agent-mode))."; s=1; next} s && /^work /{s=0; next} {s=0; print}' \
  tools/agent/stage-6-recommendations.md > "$M/old6.md"
cp tools/agent/stage-1-inventory.md "$M/as6.md"
for c in "exc.md|obs|3|an unauthorised exception appended" "second.md|obs|3|a second, contradictory declaration" \
         "body.md|sre|4|a contradictory mode instruction in the body" "old6.md|obs|6|stage 6 with other wording" \
         "as6.md|obs|6|the stage 1-5 wording on stage 6"; do
  IFS='|' read -r file tr n what <<<"$c"
  mode_ok "$M/$file" "$tr" "$n" && fail "mode check accepts $what" || pass "mode check refuses $what"
done
t="$(flat templates/agent-instructions.md)"
case "$t" in *"**The stage's Mode line decides auto mode, never the tool's offer.**"*"Do not accept, ask for or turn on auto mode."*) true ;; *) false ;; esac \
  && pass "agent instructions: the tool's offer of auto mode is never accepted" || fail "agent instructions: no rule against accepting auto mode"
case "$t" in *"The person checks the active mode against it before submitting a stage prompt or resuming a stage"*"Never call a client system in auto mode"*) true ;; *) false ;; esac \
  && pass "agent instructions: the person checks the mode; no client-system call in auto mode" \
  || fail "agent instructions: no operator mode check, or client calls allowed in auto mode"
case "$t" in *"classifier refuses"*"write a harness note in the progress log"*"harness note — classifier refused a read-only call:"*) true ;; *) false ;; esac \
  && pass "agent instructions: a classifier refusal of a read-only call is a harness note, with its form" \
  || fail "agent instructions: classifier refusal not logged as a harness note"
r="$(flat tools/agent/README.md)"
case "$r" in *"## Agent mode"*"not a control: no tool enforces it at run time"*"Before a call to a client system, auto mode is off"*"**The person checks the active mode** before submitting a stage prompt and before resuming"*"harness note — classifier refused a read-only call"*) true ;; *) false ;; esac \
  && pass "README: agent mode section: not enforced, stage 6 reversible, the person's check, the note form" || fail "README: agent mode section incomplete"

# golden files: any change to an assembled prompt is deliberate
G=tools/tests/fixtures/prompts
for n in 1 2 3 4 5 6; do
  if [ "${UPDATE_GOLDEN:-}" = 1 ]; then mkdir -p "$G"; cp "$T/s$n.md" "$G/stage-$n.md"; fi
  if cmp -s "$G/stage-$n.md" "$T/s$n.md"; then pass "stage $n prompt matches $G/stage-$n.md"
  else fail "stage $n prompt differs from $G/stage-$n.md (refresh: UPDATE_GOLDEN=1 $0)"
       diff -u "$G/stage-$n.md" "$T/s$n.md" || true; fi
done
for n in 1 2 3 4 5 6; do
  if [ "${UPDATE_GOLDEN:-}" = 1 ]; then cp "$T/sre$n.md" "$G/sre-stage-$n.md"; fi
  if cmp -s "$G/sre-stage-$n.md" "$T/sre$n.md"; then pass "sre stage $n prompt matches $G/sre-stage-$n.md"
  else fail "sre stage $n prompt differs from $G/sre-stage-$n.md (refresh: UPDATE_GOLDEN=1 $0)"
       diff -u "$G/sre-stage-$n.md" "$T/sre$n.md" || true; fi
done

"$P" 7 >/dev/null 2>&1 && fail "stage 7 accepted" || pass "stage 7 refused"
"$P" >/dev/null 2>&1 && fail "no argument accepted" || pass "no argument refused"
"$P" 1 > "$T/out.md" && cmp -s "$T/out.md" "$T/s1.md" && pass "stdout equals file output" || fail "stdout differs from file output"

# --assessment: the default is observability; sre takes the stage file from sre/agent/
"$P" --assessment observability 1 > "$T/obs1.md" && cmp -s "$T/obs1.md" "$T/s1.md" \
  && pass "--assessment observability equals the default" || fail "--assessment observability differs from the default"
"$P" --assessment sre 1 > "$T/sre1.md"
[ "$(head -1 sre/agent/stage-1-*.md)" = "$(head -1 "$T/sre1.md")" ] \
  && pass "sre stage 1 first" || fail "sre stage 1: stage file not first"
for h in "boundaries common to every stage" "every claim cites its evidence" \
         "claims stay within what was checked" "owner questions stay open" "progress log"; do
  grep -qF "# Rule: $h" "$T/sre1.md" && pass "sre stage 1 has rule: $h" || fail "sre stage 1 lacks rule: $h"
done
# sre: the rules name the type's own state file and progress log
grep -qF "check sre/engagement-state.yml 1\`" "$T/sre1.md" && pass "sre stage 1 gate check" || fail "sre stage 1: gate check not set"
grep -qF "stage-N.md" "$T/sre1.md" && fail "sre stage 1: N left in place" || pass "sre stage 1: N replaced"
grep -qF "Keep \`sre/progress/stage-1.md\`" "$T/sre1.md" && pass "sre stage 1 log path" || fail "sre stage 1: log path not sre/progress/stage-1.md"
n_state=$(sed -n '/^# Rule:/,$p' "$T/sre1.md" | grep -o "[a-z/]*engagement-state\.yml" | sort -u)
[ "$n_state" = "sre/engagement-state.yml" ] && pass "sre rules name only sre/engagement-state.yml" \
  || fail "sre rules name another state file: $n_state"
"$P" --assessment nosuch 1 >/dev/null 2>"$T/err" && fail "unknown type accepted" \
  || { grep -qF "nosuch" "$T/err" && pass "unknown type refused, named" || fail "unknown type: message does not name it"; }
missing=""; for n in 1 2 3 4 5 6; do ls sre/agent/stage-"$n"-*.md >/dev/null 2>&1 || { missing=$n; break; }; done
if [ -n "$missing" ]; then
  "$P" --assessment sre "$missing" >/dev/null 2>"$T/err" && fail "sre stage $missing accepted without a file" \
    || { grep -q "sre.*stage $missing" "$T/err" && pass "missing sre stage $missing refused, named" || fail "missing sre stage: message does not name it"; }
fi
"$P" --assessment >/dev/null 2>&1 && fail "--assessment without a type accepted" || pass "--assessment without a type refused"

# without the pin, the prompt names the kit version the agent records as harness
v="$(scripts/version.sh)"
env -u KIT_HARNESS "$P" 1 "$T/live.md"
grep -q "\`harness: $v" "$T/live.md" && pass "harness: the kit version $v" || fail "harness version not the kit's"
grep -qF '`harness: 0.0.0+golden`' "$T/s1.md" && pass "KIT_HARNESS pins the harness" || fail "KIT_HARNESS ignored"

exit $FAIL
