#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/harness-metrics.py on a fictional engagement built here: 14 findings, 12 with a
# verdict, 7 of them unchanged in the strict reading; two review rounds at stage 4; hours
# recorded, absent and zero; the same records laid out for an observability and an SRE assessment.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tool="$here/../harness-metrics.py"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "✓ $*"; }
ko() { echo "✗ $*"; fail=1; }
run() { set +e; out="$("$@" 2>&1)"; code=$?; set -e; }

# build ROOT STATE_DIR MODEL: the state file, reviews and progress in STATE_DIR, findings in ROOT/findings
build() {
  python3 - "$@" <<'PY'
import os, sys
root, sd, model = sys.argv[1:4]
for d in (f"{sd}/reviews", f"{sd}/progress", f"{root}/findings"):
    os.makedirs(d, exist_ok=True)
kind = "" if model == "observability" else f"assessment: {model}\n"
open(f"{sd}/engagement-state.yml", "w").write(kind + """scope: {decision_ref: D-01, access_granted_on: 2027-01-04}
stages:
  - {number: 1, status: confirmed, confirmed_by: lead, confirmed_on: 2027-01-08, decision_ref: D-02, reviews: []}
  - {number: 2, status: confirmed, confirmed_by: lead, confirmed_on: 2027-01-12, decision_ref: D-03, rework_hours: 0,
     reviews: [{date: 2027-01-12, by: lead, file: reviews/stage-2-round-1.md}]}
  - {number: 3, status: confirmed, confirmed_by: lead, confirmed_on: 2027-01-15, decision_ref: D-04, rework_hours: 1.5,
     reviews: [{date: 2027-01-15, by: lead, file: reviews/stage-3-round-1.md, review_hours: 0}]}
  - {number: 4, status: confirmed, confirmed_by: lead, confirmed_on: 2027-01-22, decision_ref: D-05, rework_hours: 2,
     reviews: [{date: 2027-01-20, by: lead, file: reviews/stage-4-round-1.md, review_hours: 4},
               {date: 2027-01-22, by: lead, file: reviews/stage-4-round-2.md, review_hours: 1.5}]}
  - {number: 5, status: not_started, reviews: []}
  - {number: 6, status: not_started, reviews: []}
""")
for r in ("stage-2-round-1", "stage-3-round-1"):
    open(f"{sd}/reviews/{r}.md", "w").write(f"# Review {r}\n\nNo finding outcomes at this stage.\n")
open(f"{sd}/reviews/stage-4-round-1.md", "w").write("""# Review stage 4, round 1

## Finding outcomes (stage 4)

| Finding | Outcome | Note |
|---|---|---|
| F-001 | unchanged | |
| F-002 | unchanged | |
| F-003 | unchanged | |
| F-004 | unchanged | |
| F-005 | unchanged | |
| F-006 | split_merge | split in two by the reviewer |
| F-007 | bounded | window added |
| F-008 | new_input | the owner's answer, D-05 |
| F-009 | corrected | |
| F-010 | severity_changed | P1 to P2 |
| F-011 | split_merge | |
| F-012 | unchanged | |
| F-013 | unchanged | still an assumption |

## Re-checks

| Evidence | Result | How |
|---|---|---|
| E-401 | reproduced | query re-run in the tool's own interface |
| E-402 | reproduced | |
| E-403 | not reproduced | too little data in the window |
""")
open(f"{sd}/reviews/stage-4-round-2.md", "w").write("""# Review stage 4, round 2

| Finding | Outcome |
|---|---|
| F-011 | corrected |
| F-012 | unchanged |

## Second reading

| Finding | Rule | Excerpt | Reason | Flag | Reviewer |
|---|---|---|---|---|---|
| F-007 | claims 1 | "no alert exists" | one folder exported | needs_revision | acted |
| F-009 | claims 7 | "caused by" | a difference only | needs_revision | disagreed |
| F-010 | finding.md | "P1" | reason unclear | needs_human_review | open |
| F-011 | claims 2 | "all services" | one service read | needs_revision | agreed_no_change |
| F-012 | - | - | nothing found | pass | open |
""")
open(f"{sd}/progress/stage-4.md", "w").write("""# progress, stage 4

```
2027-01-18
09:00 plan — 3 steps
11:20 harness note — classifier refused a read-only call: gh run list; handed to the person
17:30 step 3/3 — done
2027-01-19
08:15 commit abc1234 — findings
09:45 step 3/3 — handed over
```
""")
verdict = {i: "confirmed" for i in range(1, 13)}
verdict.update({4: "disputed", 9: "refuted", 11: "inconclusive", 12: "resolved", 13: "assumption", 14: "assumption"})
for i, v in verdict.items():
    open(f"{root}/findings/F-{i:03d}.md", "w").write(f"""# F-{i:03d} · fictional finding {i}

| Status | Date | Source | Evidence level |
|---|---|---|---|
| {v} | 2027-01-20 | query | agent |

**Severity:** P2, because a fictional reason. **Model:** {model}
""")
other = "sre" if model == "observability" else "observability"
open(f"{root}/findings/F-050.md", "w").write(f"""# F-050 · a finding of the other model

| Status | Date | Source | Evidence level |
|---|---|---|---|
| confirmed | 2027-01-20 | query | agent |

**Model:** {other}
""")
PY
}

O="$T/obs"; build "$O" "$O" observability
S="$T/sre-report"; build "$S" "$S/sre" sre

run "$tool" "$O/engagement-state.yml"
[ $code -eq 0 ] && ok "fictional engagement measured, exit 0" || ko "exit $code: $out"
grep -q "strict unchanged:  7/12 (58.3%; 95% interval 32–81%)" <<<"$out" && ok "strict 7/12 (58.3%) with its 95% interval; pending out of the denominator" || ko "strict: $out"
grep -q "lenient unchanged: 9/12 (75.0%; 95% interval 47–91%)" <<<"$out" && ok "bounded and new_input fail strict, pass lenient" || ko "lenient: $out"
grep -q "pending (assumption) 2" <<<"$out" && ok "two pending findings reported apart" || ko "pending: $out"
grep -q "split or merged 2 (granularity" <<<"$out" && ok "split_merge counted apart" || ko "split_merge: $out"
grep -q "^4 Findings .* 5.5 h .* 2 h " <<<"$out" && ok "stage 4: review hours of both rounds summed, rework 2 h" || ko "stage 4 hours: $out"
grep -q "^3 Gap .* 0 h  .* 1.5 h " <<<"$out" && ok "explicit 0 review hours is 0, not 'not measured'" || ko "zero: $out"
grep -q "^2 Target model .* not measured .* 0 h " <<<"$out" && ok "absent review_hours: not measured" || ko "absent review: $out"
grep -q "^1 Inventory .* no review .* not measured " <<<"$out" && ok "absent rework_hours: not measured" || ko "absent rework: $out"
grep -q "2 of 3 selected reproduced" <<<"$out" && grep -q "not how accurate the whole output is" <<<"$out" \
  && ok "re-checks as n of n selected, with the caveat" || ko "re-checks: $out"
grep -q "^4 Findings .* 24h45 " <<<"$out" && ok "agent span read from the progress log across two days, a harness note inside it changing nothing" || ko "agent span: $out"
# a harness note after the last line is a clock line like any other: the span grows to it
P="$O/progress/stage-4.md"; cp "$P" "$T/stage-4.md.orig"
python3 - "$P" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
old = "09:45 step 3/3 — handed over\n"
assert s.count(old) == 1
open(p, "w").write(s.replace(old, old + "10:15 harness note — classifier refused a read-only call: gh run list; handed to the person\n"))
PY
run "$tool" "$O/engagement-state.yml"
grep -q "^4 Findings .* 25h15 " <<<"$out" && ok "a harness note after the last line extends the span by 30 minutes" || ko "span with a trailing note: $out"
cp "$T/stage-4.md.orig" "$P"
grep -q "Second reading (optional, recommendations only): 4 flags; the reviewer acted on 1, agreed without a change on 1, disagreed with 1, left open 1. Not a precision" <<<"$out" \
  && ok "second reading: flags and the reviewer's four dispositions counted; a pass is not a flag; not called a precision" || ko "second reading: $out"
grep -q "strict unchanged:  7/12" <<<"$out" && ok "second reading changes no rate" || ko "rates moved: $out"

# agent time in three measures (backlog 23): rounds, waits, active minutes, harness notes
run "$tool" "$O/engagement-state.yml"
"$tool" "$O/engagement-state.yml" --json | python3 -c '
import json, sys
s4 = [s for s in json.load(sys.stdin)["stages"] if s["stage"] == 4][0]
assert s4["agent_time_form"] == "single span" and s4["agent_rounds"] == 1 and s4["agent_minutes"] == 1485, s4
assert s4["person_waiting_minutes"] is None and s4["agent_active_minutes"] is None and s4["harness_notes"] == 1, s4' \
  && ok "a log without round lines is one round, the single span as before; waits and active time not measured; its harness note counted" \
  || ko "legacy log read differently"
grep -q "^4 Findings .* single span  1 .* 24h45 .* not measured .* not measured .* 1$" <<<"$out" \
  && ok "agent time table: single span, elapsed 24h45, one harness note" || ko "single span row: $out"
A="$T/time"; cp -R "$O" "$A"
cat > "$A/progress/stage-2.md" <<'LOG'
2027-01-10
09:00 round 1 — started
09:01 gate — stagegate check 2: stage 2 may start
09:02 plan — 2 steps: 1 model, 2 report
10:00 waiting — approval of a query
10:30 resumed
11:00 step 2/2 report — done
11:05 harness note — the tool offered auto mode; declined
11:10 commit abc1234 — draft; stage 2 handed_over
2027-01-11
14:00 round 2 — resumed
14:05 plan — 1 step: rework from the review
15:00 commit def5678 — rework
15:01 active — 40 min
LOG
cat > "$A/progress/stage-3.md" <<'LOG'
2027-01-13
09:00 plan — 2 steps: 1 gaps, 2 report
09:05 round 1 — started
10:00 commit abc1234 — draft
10:00 active — 45 min
2027-01-14
08:55 gate — stagegate check 3: stage 3 may start
08:58 plan — 1 step: rework
09:00 round 2 — resumed
09:30 commit def5678 — rework
09:30 active — 20 min
LOG
cat > "$A/progress/stage-5.md" <<'LOG'
09:00 round 1 — started
09:10 step 1/1 — started
10:00 round 3 — resumed
10:20 waiting — the owner's answer to Q-09
LOG
run "$tool" "$A/engagement-state.yml"
[ $code -eq 0 ] && ok "round warnings leave the exit code at 0" || ko "exit $code: $out"
"$tool" "$A/engagement-state.yml" --json 2>/dev/null | python3 -c '
import json, sys
st = {s["stage"]: s for s in json.load(sys.stdin)["stages"]}
s2, s3, s5 = st[2], st[3], st[5]
assert s2["agent_time_form"] == "rounds" and s2["agent_rounds"] == 2, s2
assert s2["agent_minutes"] == 130 + 61, s2                               # 09:00-11:10, 14:00-15:01
assert s2["person_waiting_between_rounds_minutes"] == 1610, s2           # 11:10 to 14:00 the next day
assert s2["person_waiting_inside_rounds_minutes"] == 30, s2              # 10:00 to the next line, 10:30
assert s2["person_waiting_minutes"] == 1640 and s2["waiting_open"] is False, s2
assert s2["agent_active_minutes"] is None and s2["agent_active_rounds"] == 1, s2
assert s2["harness_notes"] == 1, s2
assert s3["agent_minutes"] == 60 + 35, s3                                # 09:00-10:00 and 08:55-09:30
assert s3["person_waiting_between_rounds_minutes"] == 1375, s3           # 10:00 to 08:55 the next day
assert s3["agent_active_minutes"] == 65 and s3["harness_notes"] == 0, s3
assert s5["agent_rounds"] == 2 and s5["agent_minutes"] == 10 + 20 and s5["person_waiting_minutes"] == 50, s5
assert s5["waiting_open"] is True, s5' \
  && ok "rounds: elapsed is the sum of the rounds; waiting between rounds and inside them; active only when every round records it" \
  || ko "rounds measured wrong"
grep -q "stage 3 progress log: HW01 warning: round 1 line at 09:05 follows 1 line(s); round 1 starts at the log's first line" <<<"$out" \
  && ok "HW01: a round 1 line after the plan line does not move the start" || ko "HW01 round 1: $out"
grep -q "stage 3 progress log: HW01 warning: round 2 line at 09:00 follows its plan or gate line; the round starts at the first of them" <<<"$out" \
  && ok "HW01: gate and plan lines just before a later round line open that round" || ko "HW01 round 2: $out"
grep -q "stage 5 progress log: HW02 warning: the log's round 2 is marked round 3" <<<"$out" \
  && ok "HW02: a round number out of sequence is warned" || ko "HW02: $out"
grep -q "^2 Target model .* rounds  *2  *3h11  *1 of 2 rounds  *27h20 (26h50 between, 0h30 inside) *1$" <<<"$out" \
  && ok "agent time table: rounds, elapsed, partial active, waiting split, harness notes" || ko "rounds row: $out"
grep -q "^5 Maturity .* 0h50 (0h50 between, 0h00 inside), one open " <<<"$out" \
  && ok "a wait still open at the end of the log is flagged" || ko "open wait: $out"

"$tool" "$O/engagement-state.yml" --json > "$T/obs.json"
"$tool" "$S/sre/engagement-state.yml" --json > "$T/sre.json"
python3 - "$T/obs.json" "$T/sre.json" <<'PY' && ok "same records in sre/engagement-state.yml: same measures; the other model's finding left out" || ko "sre differs"
import json, sys
a, b = (json.load(open(p)) for p in sys.argv[1:3])
assert a["assessment"] == "observability" and b["assessment"] == "sre"
for d in (a, b):
    d.pop("assessment"); d.pop("inputs_at")
assert a == b, (a, b)
assert a["findings"]["total"] == 14 and a["findings"]["classified"] == 12
PY
"$tool" "$O/engagement-state.yml" --json > "$T/again.json"
cmp -s "$T/obs.json" "$T/again.json" && ok "deterministic output" || ko "output differs between runs"

# a verdict without an outcome stays in the denominator: never unchanged, the share a range,
# the record incomplete; for both layouts
for pair in "obs:$O:engagement-state.yml" "sre:$S:sre/engagement-state.yml"; do
  name="${pair%%:*}"; rest="${pair#*:}"; root="${rest%%:*}"; rel="${rest#*:}"
  m="$T/miss-$name"; rm -rf "$m"; cp -R "$root" "$m"
  perl -ni -e 'print unless /^\| F-00[12] \| unchanged \|/' "$m/$(dirname "$rel")/reviews/stage-4-round-1.md"
  run "$tool" "$m/$rel"
  grep -q "strict unchanged:  at least 5/12 (41.7%), at most 7/12 (58.3%): outcomes missing" <<<"$out" \
    && grep -q "of them without an outcome 2 (F-001, F-002)" <<<"$out" && grep -q "INCOMPLETE: 2 finding" <<<"$out" \
    && ok "verdict without outcome ($name): in the denominator, a range, marked incomplete" \
    || ko "missing outcomes ($name): $out"
  "$tool" "$m/$rel" --json | python3 -c 'import json,sys; f=json.load(sys.stdin)["findings"]; assert f["denominator"]==12 and f["outcomes_complete"] is False and f["strict_unchanged"]==5 and f["strict_interval_95"] is None' \
    && ok "JSON ($name): denominator 12, outcomes_complete false, no interval" || ko "JSON missing outcomes ($name)"
done
"$tool" "$O/engagement-state.yml" --json | python3 -c 'import json,sys; assert json.load(sys.stdin)["findings"]["outcomes_complete"] is True' \
  && ok "complete record: outcomes_complete true" || ko "complete record not marked complete"

# who reviewed: independent (a person alone, scope.lead names the lead, by is not the lead), self (the
# lead), assisted, unrecorded (anything in doubt); a finding is independent only when every round that
# recorded it was; for both layouts
mod() { python3 - "$@" <<'PY'
import sys, yaml
p, code = sys.argv[1], sys.argv[2]
d = yaml.safe_load(open(p)); s4 = d["stages"][3]; r1, r2 = s4["reviews"]
exec(code)
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
}
variant() {  # variant NAME ROOT REL CODE: a copy of ROOT with the state file modified
  local m="$T/$1"; rm -rf "$m"; cp -R "$2" "$m"; mod "$m/$3" "$4"; echo "$m/$3"
}
base='d["scope"]["lead"] = "Pat Lead"; s4["harness"] = "0.18.0+1a2b3c4"; s4["agent"] = "Example Agent model-y"; r1.update(by="reviewer", prepared="person")'
for pair in "obs:$O:engagement-state.yml" "sre:$S:sre/engagement-state.yml"; do
  name="${pair%%:*}"; rest="${pair#*:}"; root="${rest%%:*}"; rel="${rest#*:}"
  for v in self assisted; do
    r2='r2.update(prepared="person")'
    [ $v = assisted ] && r2='r2.update(prepared="person_with_assistant", assistant="Example Chat model-x")'
    st="$(variant "class-$v-$name" "$root" "$rel" "$base; $r2")"
    run "$tool" "$st"
    grep -q "^  independent   10 findings  strict 6/10 (60.0%; 95% 31–83%)  lenient 8/10 (80.0%; 95% 49–94%)  18.5 review min per finding its rounds recorded" <<<"$out" \
      && grep -q "^  $v  *2 findings  strict 1/2 (50.0%.*45 review min per finding" <<<"$out" \
      && ok "class split ($name, $v): F-011 and F-012 leave the independent class" || ko "class split ($name, $v): $out"
    grep -q "independent coverage 10 of 12 findings with a verdict; the target is read on this engagement as $v (weaker than independent" <<<"$out" \
      && ok "coverage 10 of 12 ($name, $v): target read as the weakest class, $v" || ko "coverage ($name, $v): $out"
    grep -q "^Stage 4 drafted with harness 0.18.0+1a2b3c4, agent Example Agent model-y$" <<<"$out" \
      && ok "harness and agent of stage 4 reported ($name, $v)" || ko "drafted ($name, $v): $out"
    grep -q "strict unchanged:  7/12" <<<"$out" && ok "overall shares unchanged by the split ($name, $v)" || ko "overall ($name, $v): $out"
  done
  st="$(variant "full-$name" "$root" "$rel" "$base; r2.update(by='second reviewer', prepared='person')")"
  run "$tool" "$st"
  grep -q "^  independent   12 findings" <<<"$out" && grep -q "coverage 12 of 12 .*the target is read on this engagement as independent (the strongest class)" <<<"$out" \
    && ok "every round independent ($name): coverage 12 of 12, target readable" || ko "full ($name): $out"
done
# doubt is never independent
for c in "nolead:d['scope'].pop('lead', None); r1.update(by='Pat Lead'):unrecorded    10" \
         "placeholder:d['scope']['lead'] = '[engagement lead]'; r1.update(by='Pat Lead'):unrecorded    10" \
         "named:r1.update(by='pat  LEAD'):self          12" \
         "role:r1.update(by='engagement lead'):self          12" \
         "compound:r1.update(by='Pat Lead, Engagement Lead'):self          12" \
         "compound-name:r1.update(by='Pat Lead, architect'):self          12" \
         "bracket-role:r1.update(by='Pat Lead (lead)'):self          12" \
         "bracket-name:r1.update(by='architect (Pat Lead)'):self          12" \
         "square-role:r1.update(by='Pat Lead [lead]'):self          12" \
         "fullwidth-role:r1.update(by='Pat Lead\uff08lead\uff09'):self          12" \
         "nfd-name:d['scope']['lead'] = 'Jos\u00e9 Lead'; r1.update(by='Jose\u0301 Lead'):self          12" \
         "former-lead:d['scope'].update(lead='Bo New', former_leads=['Pat Lead']); r1.update(by='Pat Lead'):self          12"; do
  IFS=: read -r v code want <<<"$c"
  st="$(variant "doubt-$v" "$O" engagement-state.yml "$base; r2.update(prepared='person'); $code")"
  run "$tool" "$st"
  grep -q "^  $want findings" <<<"$out" && grep -q "^  independent    0 findings" <<<"$out" \
    && ok "lead $v: not independent" || ko "lead $v: $out"
  case $v in nolead|placeholder) r="the target cannot be read";; *) r="the target is read on this engagement as self";; esac
  grep -q "$r" <<<"$out" && ok "lead $v: ${r#the target }" || ko "lead $v read: $out"
done
# H10: a malformed scope is refused; reviews a person prepared are read as unrecorded (not self, not
# independent), and the target is not read, whatever the classes
for c in "scalar:d['scope'].update(lead='Bo New', former_leads='Pat Lead'); r1.update(by='Pat Lead')" \
         "placeholder:d['scope'].update(lead='Bo New', former_leads=['Pat Lead', '[former lead]']); r1.update(by='Pat Lead')" \
         "mapping:d['scope'].update(lead={'name': 'Pat Lead'}); r1.update(by='Pat Lead')" \
         "scope-text:d['scope'] = 'Pat Lead'; r1.update(by='Pat Lead')"; do
  v="${c%%:*}"; code_="${c#*:}"
  st="$(variant "h10-$v" "$O" engagement-state.yml "$base; r2.update(prepared='person'); $code_")"
  run "$tool" "$st"
  [ $code -eq 1 ] && grep -q "scope: H10 " <<<"$out" && grep -q "^  independent    0 findings" <<<"$out" \
    && ! grep -q "the target is read on this engagement" <<<"$out" \
    && ok "H10 $v: refused, and the former lead's review is not independent" || ko "H10 $v: exit $code: $out"
  set +e; "$tool" "$st" --json 2>/dev/null | python3 -c 'import json,sys; r=json.load(sys.stdin); c=r["findings"]["by_class"]
assert c["unrecorded"]["findings"]==12 and c["self"]["findings"]==0 and c["independent"]["findings"]==0, {k: v["findings"] for k, v in c.items()}
assert r["target_class"] is None and r["findings"]["target_readable"] is False'; jc=${PIPESTATUS[1]}; set -e
  [ $jc -eq 0 ] && ok "H10 $v JSON: all 12 findings unrecorded, none self or independent, target not read" || ko "H10 $v JSON"
done
# H10 withholds the target even when every review is assisted (assisted needs no lead's name)
st="$(variant h10-assisted "$O" engagement-state.yml "$base; d['scope'].update(former_leads='Pat Lead'); r1.update(prepared='person_with_assistant', assistant='Example Chat model-x'); r2.update(prepared='person_with_assistant', assistant='Example Chat model-x')")"
run "$tool" "$st"
[ $code -eq 1 ] && grep -q "scope: H10 " <<<"$out" && ! grep -q "the target is read on this engagement" <<<"$out" \
  && grep -q "the target cannot be read on this engagement" <<<"$out" \
  && ok "H10 all reviews assisted: exit 1, no readable-target line" || ko "H10 assisted: exit $code: $out"
set +e; "$tool" "$st" --json 2>/dev/null | python3 -c 'import json,sys; r=json.load(sys.stdin); c=r["findings"]["by_class"]
assert c["assisted"]["findings"]==12, c
assert r["target_class"] is None and r["findings"]["target_readable"] is False'; jc=${PIPESTATUS[1]}; set -e
[ $jc -eq 0 ] && ok "H10 all reviews assisted JSON: classes kept (12 assisted), target_class null, target_readable false" || ko "H10 assisted JSON"
# proxy wording says nothing about identity: another reviewer "acting as reviewer" is not the lead
st="$(variant proxy-other "$O" engagement-state.yml "$base; r2.update(prepared='person'); r1.update(by='Bo Reviewer, acting as reviewer')")"
run "$tool" "$st"
[ $code -eq 0 ] && grep -q "^  independent   10 findings" <<<"$out" && grep -q "^  self           2 findings" <<<"$out" \
  && grep -q "the target is read on this engagement as self" <<<"$out" \
  && ok "a reviewer acting as reviewer is not the lead" || ko "proxy-other: exit $code: $out"
st="$(variant proxy-nolead "$O" engagement-state.yml "$base; r2.update(prepared='person'); d['scope'].pop('lead', None); r1.update(by='Bo Reviewer, acting as reviewer')")"
run "$tool" "$st"
[ $code -eq 0 ] && grep -q "^  unrecorded    10 findings" <<<"$out" && grep -q "^  independent    0 findings" <<<"$out" \
  && grep -q "the target cannot be read" <<<"$out" \
  && ok "without scope.lead a reviewer acting as reviewer stays unrecorded, not self" || ko "proxy-nolead: exit $code: $out"
st="$(variant lead-compound "$O" engagement-state.yml "$base; r2.update(prepared='person'); d['scope']['lead'] = 'Pat Lead, principal architect'; r1.update(by='Pat Lead, principal architect')")"
run "$tool" "$st"
[ $code -eq 0 ] && grep -q "^  self          12 findings" <<<"$out" && grep -q "^  independent    0 findings" <<<"$out" \
  && ok "a compound scope.lead matches the same whole reviewer: self" || ko "lead-compound: exit $code: $out"
st="$(variant doubt-assist "$O" engagement-state.yml "$base; r1.update(assistant='Example Chat'); r2.update(prepared='person')")"
run "$tool" "$st"
[ $code -eq 1 ] && grep -q "stage 4 review 1: H08 prepared is person, or person_with_assistant" <<<"$out" \
  && grep -q "^  independent    0 findings" <<<"$out" && ok "H08 person with an assistant: an error, never independent" || ko "H08: $out"
st="$(variant bad-harness "$O" engagement-state.yml "$base; r2.update(prepared='person'); s4.pop('agent')")"
run "$tool" "$st"
[ $code -eq 1 ] && grep -q "stage 4: H09 harness is a kit version and agent" <<<"$out" && ok "H09 harness without agent" || ko "H09: $out"
run "$tool" "$O/engagement-state.yml"
grep -q "^  unrecorded    12 findings" <<<"$out" && grep -q "^  independent    0 findings" <<<"$out" \
  && grep -q "the target cannot be read" <<<"$out" \
  && ok "prepared not recorded: unrecorded, never independent, target not read" || ko "unrecorded: $out"
"$tool" "$T/class-self-obs/engagement-state.yml" --json | python3 -c '
import json, sys
r = json.load(sys.stdin); f = r["findings"]; b = f["by_class"]
assert r["target_class"] == "self" and r["drafted"]["harness"] == "0.18.0+1a2b3c4" and "findings_root" not in r
assert b["independent"]["findings"] == 10 and b["independent"]["strict_interval_95"] == [31, 83]
assert b["self"]["findings"] == 2 and b["assisted"]["findings"] == 0
assert f["independent_coverage"] == [10, 12] and f["target_readable"] is True
assert r["stages"][3]["harness"] == "0.18.0+1a2b3c4"' \
  && ok "JSON: by_class, coverage, target_readable, drafted, per-stage harness" || ko "JSON class split"

# several engagements: one row each; readable engagements pooled per review class and harness
# version, each counted once, a class never pooled with another
older="$(variant older "$T/full-obs" engagement-state.yml 's4["harness"] = "0.17.0"')"
vee="$(variant vee "$T/full-sre" sre/engagement-state.yml 's4["harness"] = "v0.18.0+1a2b3c4"')"
dirty="$(variant dirty "$T/full-obs" engagement-state.yml 's4["harness"] = "0.18.0+1a2b3c4.dirty"')"
mixed="$(variant mixed "$T/full-obs" engagement-state.yml 's4["mixed_harness"] = True')"
broken="$(variant broken "$T/full-obs" engagement-state.yml 'r1["review_hours"] = -1')"
run "$tool" "$older" "$T/full-obs/engagement-state.yml" "$vee" "$T/class-self-obs/engagement-state.yml" \
  "$T/doubt-nolead/engagement-state.yml" "$dirty" "$mixed" "$broken" "$T/miss-obs/engagement-state.yml"
grep -q "^9 state file(s), 9 engagement(s), 4 measured" <<<"$out" \
  && grep -q "^  independent 0.17.0  .* 1 engagement(s), 12 findings; strict 7/12" <<<"$out" \
  && grep -q "^  independent 0.18.0+1a2b3c4  .* 2 engagement(s), 24 findings; strict 14/24" <<<"$out" \
  && grep -q "^  self        0.18.0+1a2b3c4  .* 1 engagement(s), 12 findings; strict 7/12" <<<"$out" \
  && ok "comparison: v-prefix pooled with its version; self pooled apart from independent" || ko "comparison: $out"
grep -q "class-self-obs/engagement-state.yml: .*pooled as self" <<<"$out" && ok "row: the class it is pooled as" || ko "row class: $out"
for why in "doubt-nolead/engagement-state.yml: .*left out: a finding's review is not recorded" \
           "dirty/engagement-state.yml: .*left out: harness from a checkout with local changes" \
           "mixed/engagement-state.yml: .*left out: stage 4 drafted by more than one harness" \
           "broken/engagement-state.yml: .*left out: records break a rule" \
           "miss-obs/engagement-state.yml: .*left out: harness not recorded"; do
  grep -q "$why" <<<"$out" && ok "left out of the pool: ${why##*left out: }" || ko "exclusion $why: $out"
done
grep -q "class-self-obs/engagement-state.yml: .*12 findings, strict 7/12.*independent 10 of 12; pooled as self" <<<"$out" \
  && ok "coverage on each row" || ko "row coverage: $out"
run "$tool" "$O/engagement-state.yml" "$T/../$(basename "$T")/obs/engagement-state.yml"
[ $code -eq 2 ] && grep -q "the same state file given more than once" <<<"$out" && ok "one state file given twice: refused" || ko "duplicate: exit $code: $out"
# a combined engagement: its observability and SRE files are one engagement
C="$T/combined"; build "$C" "$C" observability; build "$C" "$C/sre" sre
rm "$C/findings/F-050.md"; perl -0pi -e 's/ \*\*Model:\*\* \w+//' "$C"/findings/*.md
for st in "$C/engagement-state.yml" "$C/sre/engagement-state.yml"; do mod "$st" "$base; r2.update(by='second reviewer', prepared='person')"; done
run "$tool" "$C/engagement-state.yml" "$C/sre/engagement-state.yml"
grep -q "^2 state file(s), 1 engagement(s), 1 measured" <<<"$out" && grep -q "^  independent 0.18.0+1a2b3c4  .* 1 engagement(s), 24 findings" <<<"$out" \
  && ok "combined engagement: two state files, one engagement" || ko "combined: exit $code: $out"
run "$tool" "$T/full-obs/engagement-state.yml" "$T/full-obs/engagement-state.yml"
[ $code -eq 2 ] && ok "same path twice: refused" || ko "same path twice: exit $code"
"$tool" "$older" "$T/full-obs/engagement-state.yml" --json | python3 -c '
import json, sys
c = json.load(sys.stdin)
assert [(p["class"], p["harness"]) for p in c["by_harness"]] == [("independent", "0.17.0"), ("independent", "0.18.0+1a2b3c4")]
assert c["engagements_measured"] == 2 and c["read_order"] == ["independent", "self", "assisted"]
assert all(r["pooled"] and r["excluded_because"] is None and r["read_as"] == "independent" for r in c["rows"])' \
  && ok "comparison JSON" || ko "comparison JSON"
run "$tool" "$O/engagement-state.yml" "$S/sre/engagement-state.yml" --findings "$O/findings"
[ $code -eq 2 ] && ok "--findings with several state files: usage error" || ko "--findings with several: exit $code"

# a finding whose first table is not the status table: the verdict is still read
m="$T/firsttable"; rm -rf "$m"; cp -R "$O" "$m"
perl -0pi -e 's/^(# F-001[^\n]*\n)/$1\n| Field | Value |\n|---|---|\n| a | b |\n/m' "$m/findings/F-001.md"
"$tool" "$m/engagement-state.yml" --json | python3 -c 'import json,sys; f=json.load(sys.stdin)["findings"]; assert f["with_verdict"]==12, f' \
  && ok "status read from the first table with a Status column" || ko "status table after another table not read"

# rule violations: printed measures, exit 1, a stable id
cp -R "$O" "$T/bad"
cat >> "$T/bad/reviews/stage-4-round-2.md" <<'EOF'

| Finding | Outcome |
|---|---|
| F-002 | unchanged, corrected |
| F-003 | rewritten |
| F-099 | unchanged |
| X-1 | unchanged |

| Evidence | Result |
|---|---|
| E-404 | maybe |

| Finding | Rule | Excerpt | Reason | Flag | Reviewer |
|---|---|---|---|---|---|
| F-001 | claims 1 | x | y | confirmed | open |
EOF
sed -i.bak 's/review_hours: 1.5}/review_hours: -1}/' "$T/bad/engagement-state.yml"
run "$tool" "$T/bad/engagement-state.yml"
[ $code -eq 1 ] && grep -q "strict unchanged" <<<"$out" && ok "violations: measures still printed, exit 1" || ko "violations: exit $code"
for rule in "H03 F-002: unchanged cannot stand with corrected" "H02 F-003" "H01 F-099 has an outcome but no" \
            "H01 an outcome row names one finding id" "H04 a re-check row" "H05 review_hours must be hours" \
            "H07 a second-reading row"; do
  grep -qF "$rule" <<<"$out" && ok "${rule%% *}: ${rule#* }" || ko "missing: $rule: $out"
done
rm "$T/bad/reviews/stage-3-round-1.md"
run "$tool" "$T/bad/engagement-state.yml"
grep -q "H06 review file not found" <<<"$out" && ok "H06 a review file the state names is missing" || ko "H06: $out"

run "$tool" "$T/none.yml"
[ $code -eq 2 ] && ok "unreadable state file exits 2" || ko "unreadable: exit $code"

exit $fail
