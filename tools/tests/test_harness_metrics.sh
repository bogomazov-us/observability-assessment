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
grep -q "^4 Findings .* 24h45 " <<<"$out" && ok "agent span read from the progress log across two days" || ko "agent span: $out"
grep -q "Second reading (optional, recommendations only): 4 flags; the reviewer acted on 1, agreed without a change on 1, disagreed with 1, left open 1. Not a precision" <<<"$out" \
  && ok "second reading: flags and the reviewer's four dispositions counted; a pass is not a flag; not called a precision" || ko "second reading: $out"
grep -q "strict unchanged:  7/12" <<<"$out" && ok "second reading changes no rate" || ko "rates moved: $out"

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

# who reviewed: independent (a person, not the lead), self (the lead), assisted; a finding is
# independent only when every round that recorded it was; for both layouts
for pair in "obs:$O:engagement-state.yml" "sre:$S:sre/engagement-state.yml"; do
  name="${pair%%:*}"; rest="${pair#*:}"; root="${rest%%:*}"; rel="${rest#*:}"
  for v in self assisted; do
    m="$T/class-$v-$name"; rm -rf "$m"; cp -R "$root" "$m"
    r2="prepared: person"; [ $v = assisted ] && r2="prepared: person_with_assistant, assistant: Example Chat model-x"
    perl -pi -e "s/by: lead, file: reviews\/stage-4-round-1.md, review_hours: 4/by: reviewer, file: reviews\/stage-4-round-1.md, review_hours: 4, prepared: person/;
                 s/(file: reviews\/stage-4-round-2.md, review_hours: 1.5)/\$1, $r2/;
                 s/(number: 4, status: confirmed)/\$1, harness: 0.18.0+1a2b3c4, agent: Example Agent model-y/" "$m/$rel"
    run "$tool" "$m/$rel"
    grep -q "^  independent   10 findings  strict 6/10 (60.0%; 95% 31–83%)  lenient 8/10 (80.0%; 95% 49–94%)  review 18.5 min per finding" <<<"$out" \
      && grep -q "^  $v  *2 findings  strict 1/2 (50.0%.*review 45 min per finding" <<<"$out" \
      && ok "class split ($name, $v): F-011 and F-012 leave the independent class; minutes per finding" || ko "class split ($name, $v): $out"
    grep -q "^Stage 4 drafted with harness 0.18.0+1a2b3c4, agent Example Agent model-y" <<<"$out" \
      && ok "harness and agent of stage 4 reported ($name, $v)" || ko "drafted ($name, $v): $out"
    grep -q "strict unchanged:  7/12" <<<"$out" && ok "overall shares unchanged by the split ($name, $v)" || ko "overall ($name, $v): $out"
  done
done
run "$tool" "$O/engagement-state.yml"
grep -q "^  independent    0 findings  strict none" <<<"$out" && grep -q "^  unrecorded    12 findings" <<<"$out" \
  && grep -q "no finding was reviewed independently" <<<"$out" \
  && ok "prepared not recorded: unrecorded, never independent" || ko "unrecorded: $out"
"$tool" "$T/class-self-obs/engagement-state.yml" --json | python3 -c '
import json, sys
r = json.load(sys.stdin); b = r["findings"]["by_class"]
assert r["target_class"] == "independent" and r["drafted"]["harness"] == "0.18.0+1a2b3c4"
assert b["independent"]["findings"] == 10 and b["independent"]["strict_interval_95"] == [31, 83]
assert b["self"]["findings"] == 2 and b["assisted"]["findings"] == 0
assert [s["harness"] for s in r["stages"]][3] == "0.18.0+1a2b3c4"' \
  && ok "JSON: by_class, target_class, drafted, per-stage harness" || ko "JSON class split"

# several engagements: one row each, the independent class pooled per harness version
cp -R "$T/class-assisted-obs" "$T/older"; perl -pi -e 's/harness: 0.18.0\+1a2b3c4/harness: 0.17.0/' "$T/older/engagement-state.yml"
run "$tool" "$T/older/engagement-state.yml" "$T/class-self-obs/engagement-state.yml" "$T/class-self-sre/sre/engagement-state.yml" "$T/miss-obs/engagement-state.yml"
[ $code -eq 0 ] && grep -q "^  0.17.0  .* 1 engagement(s), 10 independent findings; strict 6/10" <<<"$out" \
  && grep -q "^  0.18.0+1a2b3c4  .* 2 engagement(s), 20 independent findings; strict 12/20 (60.0%; 95% 39–78%)" <<<"$out" \
  && grep -q "miss-obs/engagement-state.yml: .*INCOMPLETE, left out of the pool" <<<"$out" \
  && ok "comparison: pooled by harness version, oldest first; an incomplete record left out" || ko "comparison: exit $code: $out"
"$tool" "$T/older/engagement-state.yml" "$T/class-self-obs/engagement-state.yml" --json | python3 -c '
import json, sys
c = json.load(sys.stdin)
assert [p["harness"] for p in c["by_harness"]] == ["0.17.0", "0.18.0+1a2b3c4"] and len(c["engagements"]) == 2' \
  && ok "comparison JSON" || ko "comparison JSON"
run "$tool" "$O/engagement-state.yml" "$O/engagement-state.yml" --findings "$O/findings"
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
