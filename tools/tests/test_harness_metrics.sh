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

run env PATH="" "$(command -v python3)" "$tool" "$O/engagement-state.yml" --json
if [ "$code" -eq 0 ] && grep -q '"inputs_at": "not under git"' <<<"$out" && ! grep -q '"replay"' <<<"$out"; then
  ok "engagement measures without git or Replay"
else
  ko "without git: $out"
fi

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
assert s4["calendar_minutes"] == 1485 and s4["between_rounds_minutes"] is None, s4
assert s4["waiting_for_person_minutes"] is None and s4["agent_active_minutes"] is None and s4["harness_notes"] == 1, s4' \
  && ok "a log without round lines is one round, the single span as before; waits and active time not measured; its harness note counted" \
  || ko "legacy log read differently"
grep -q "^4 Findings .* single span  *1  *24h45  *not measured  *not measured  *not measured  *24h45  *1$" <<<"$out" \
  && ok "agent time table: single span, elapsed 24h45, one harness note" || ko "single span row: $out"
# A: the same engagement with progress logs in rounds
A="$T/time"; cp -R "$O" "$A"
cat > "$A/progress/stage-2.md" <<'LOG'
2027-01-10
09:00 round 1 — started; gate: stage 2 may start
09:02 plan — 2 steps: 1 model, 2 report
10:00 waiting — approval of a query
10:10 harness note — classifier refused a read-only call: gh run list; handed to the person
10:30 resumed
11:00 step 2/2 report — done
11:10 commit abc1234 — draft; stage 2 handed_over
11:10 active — 50 min
2027-01-11
14:00 round 2 — resumed
14:05 plan — 1 step: rework from the review
15:00 commit def5678 — rework
15:01 active — 40 min
LOG
cat > "$A/progress/stage-3.md" <<'LOG'
2027-01-13
09:00 round 1 — started
10:00 commit abc1234 — draft
14:00 active — 45 min
LOG
cat > "$A/progress/stage-5.md" <<'LOG'
09:00 round 1 — started
09:10 commit abc1234 — a
10:00 round 1 — resumed
10:10 commit def5678 — b
LOG
cat > "$A/progress/stage-6.md" <<'LOG'
09:00 round 1 — resumed
09:10 commit abc1234 — a
10:00 round 2 — started
10:10 commit def5678 — b
10:20 round 2 — resumed
10:30 commit 0a1b2c3 — c
10:40 waiting — the owner's answer to Q-09
LOG
cat > "$A/progress/stage-1.md" <<'LOG'
09:00 round 1 — started
08:00 commit abc1234 — past midnight, no date line
LOG
run "$tool" "$A/engagement-state.yml"
[ $code -eq 0 ] && ok "agent time warnings leave the exit code at 0" || ko "exit $code: $out"
"$tool" "$A/engagement-state.yml" --json 2>/dev/null | python3 -c '
import json, sys
st = {s["stage"]: s for s in json.load(sys.stdin)["stages"]}
s1, s2, s3, s5, s6 = st[1], st[2], st[3], st[5], st[6]
assert s2["agent_time_form"] == "rounds" and s2["agent_rounds"] == 2, s2
assert s2["agent_minutes"] == 130 + 60, s2                  # 09:00-11:10 and 14:00-15:00; the active line is not work
assert s2["waiting_for_person_minutes"] == 30, s2           # 10:00 to resumed at 10:30; the note does not end it
assert s2["between_rounds_minutes"] == 1610, s2             # 11:10 to 14:00 the next day
assert s2["calendar_minutes"] == 1800 and s2["waiting_open"] is False, s2
assert s2["agent_active_minutes"] == 90 and s2["agent_active_rounds"] == 2, s2
assert s2["harness_notes"] == 1, s2
assert s3["agent_minutes"] == 60 and s3["agent_active_minutes"] == 45, s3   # an active line written later ends nothing
assert s5["agent_rounds"] == 2 and s5["agent_minutes"] == 20 and s5["between_rounds_minutes"] == 50, s5
assert s6["agent_rounds"] == 3 and s6["agent_minutes"] == 40 and s6["between_rounds_minutes"] == 60, s6
assert s6["waiting_open"] is True and s6["waiting_for_person_minutes"] == 0, s6
assert s1["agent_minutes"] is None and s1["calendar_minutes"] is None, s1' \
  && ok "rounds: elapsed per round to its last line of work; waits end at resumed; active one per round; repeated markers open rounds" \
  || ko "rounds measured wrong"
w() { grep -qF "$1" <<<"$out" && ok "$2" || ko "$2: $out"; }
w "stage 5 progress log: HW02 warning: line 3: round 1 — resumed, where round 2 — resumed is expected" "HW02: a repeated round 1 line opens a new round"
w "stage 6 progress log: HW02 warning: line 1: round 1 — resumed, where round 1 — started is expected" "HW02: round 1 must be started"
w "stage 6 progress log: HW02 warning: line 3: round 2 — started, where round 2 — resumed is expected" "HW02: a later round must be resumed"
w "stage 6 progress log: HW02 warning: line 5: round 2 — resumed, where round 3 — resumed is expected" "HW02: a repeated later round line opens a new round"
w "stage 1 progress log: HW04 warning: line 2 (08:00) is earlier than line 1 (09:00)" "HW04: a time going back leaves agent time not measured, never negative"
grep -q "^2 Target model .* rounds  *2  *3h10  *1h30  *0h30  *26h50  *30h00  *1$" <<<"$out" \
  && ok "agent time table: elapsed, active, waiting for a person, between rounds, calendar, harness notes" || ko "rounds row: $out"
grep -q "^6 Recommendations .* 0h00, one open " <<<"$out" && ok "a wait still open at the end of the log is flagged" || ko "open wait: $out"
"$tool" "$O/engagement-state.yml" --json > "$T/o.json"; "$tool" "$A/engagement-state.yml" --json 2>/dev/null > "$T/a.json"
python3 - "$T/o.json" "$T/a.json" <<'PY' && ok "logs in rounds change the agent time fields and nothing else" || ko "rounds moved another measure"
import json, sys
keys = {"agent_minutes", "agent_time_form", "agent_rounds", "agent_active_minutes", "agent_active_rounds",
        "waiting_for_person_minutes", "between_rounds_minutes", "calendar_minutes", "waiting_open",
        "attribution_uncertain", "harness_notes"}
o, a = (json.load(open(p)) for p in sys.argv[1:3])
for d in (o, a):
    d["stages"] = [{k: v for k, v in s.items() if k not in keys} for s in d["stages"]]
assert o == a
PY
# B: misplaced lines, an unmarked prefix, bad dates and times, active lines out of bounds
B="$T/time-b"; cp -R "$O" "$B"
cat > "$B/progress/stage-1.md" <<'LOG'
2027-02-30
09:00 round 1 — started
25:10 commit abc1234 — a
LOG
cat > "$B/progress/stage-2.md" <<'LOG'
2027-01-13
09:00 plan — 2 steps: 1 model, 2 report
09:02 gate — stagegate check 2: stage 2 may start
09:05 round 1 — started
10:00 commit abc1234 — draft
LOG
cat > "$B/progress/stage-3.md" <<'LOG'
2027-01-13
09:00 round 1 — started
10:00 commit abc1234 — draft
17:00 gate — stagegate check 3: stage 3 may start
17:01 plan — rework
2027-01-14
09:00 round 2 — resumed
09:30 commit def5678 — rework
LOG
printf '09:00 round 1 — started\n' > "$B/progress/stage-4.md"
cat > "$B/progress/stage-5.md" <<'LOG'
2027-01-13
09:00 plan — 2 steps
09:10 step 1/2 — done
09:20 waiting — approval of a query
10:00 commit abc1234 — a
2027-01-14
09:00 round 2 — resumed
09:30 commit def5678 — b
09:30 active — 20 min
LOG
cat > "$B/progress/stage-6.md" <<'LOG'
09:00 round 1 — started
09:10 commit abc1234 — a
09:10 active — 60 min
09:10 active — 60 min
09:20 round 2 — resumed
09:30 commit def5678 — b
09:30 active — 60 min
LOG
run "$tool" "$B/engagement-state.yml"
[ $code -eq 0 ] && ! grep -q Traceback <<<"$out" && ok "an unreadable date or time is a warning, not a crash" || ko "exit $code: $out"
"$tool" "$B/engagement-state.yml" --json 2>/dev/null | python3 -c '
import json, sys
st = {s["stage"]: s for s in json.load(sys.stdin)["stages"]}
assert st[1]["agent_minutes"] is None, st[1]
s2 = st[2]; assert s2["agent_rounds"] == 1 and s2["agent_minutes"] == 60 and s2["waiting_for_person_minutes"] == 0, s2
s3 = st[3]; assert s3["agent_minutes"] == 481 + 30 and s3["between_rounds_minutes"] == 959, s3   # round 2 does not take the night
assert s3["attribution_uncertain"] is True, s3
s4 = st[4]; assert s4["agent_time_form"] is None and s4["agent_minutes"] is None and s4["waiting_for_person_minutes"] is None, s4
s5 = st[5]; assert s5["agent_time_form"] == "unmarked span and rounds" and s5["agent_rounds"] == 2, s5
assert s5["agent_minutes"] == 60 + 30 and s5["between_rounds_minutes"] == 1380, s5
assert s5["waiting_for_person_minutes"] is None and s5["agent_active_minutes"] is None and s5["agent_active_rounds"] == 1, s5
s6 = st[6]; assert s6["agent_active_minutes"] is None and s6["agent_active_rounds"] == 0, s6' \
  && ok "misplaced lines, unmarked prefix, one-line log and active lines out of bounds measured as the rules say" \
  || ko "rules on misplaced lines measured wrong"
w "stage 1 progress log: HW03 warning: line 1: 2027-02-30 is not a date" "HW03: an impossible date"
w "stage 1 progress log: HW03 warning: line 3: 25:10 is not a time" "HW03: an impossible time"
w "stage 2 progress log: HW01 warning: line 4: the round 1 line follows the log's plan or gate line(s); round 1 starts at the first of them" \
  "HW01: a round 1 line after the plan and gate lines does not move the start"
w "stage 3 progress log: HW01 warning: line 5: a plan or gate line just before the round 2 line is counted in round 1, where it is written; attribution uncertain" \
  "HW01: lines are never moved across a round line or a date line"
w "stage 5 progress log: HW05 warning: 4 line(s) before the first round line (line 7): measured as an unmarked span" "HW05: an unmarked prefix is its own span"
w "stage 6 progress log: HW06 warning: round 1 has 2 active lines" "HW06: two active lines in a round"
w "stage 6 progress log: HW06 warning: round 2: active 60 min and waiting for a person 0 min are more than its elapsed 10 min" "HW06: active time above elapsed"
# C: review round 2 — active plus waiting bounded by elapsed; malformed round and clock lines
C="$T/time-c"; cp -R "$O" "$C"
cat > "$C/progress/stage-1.md" <<'LOG'
09:00 round 1 — started
09:10 waiting — approval of a query
09:50 resumed
10:00 commit abc1234 — a
10:00 active — 20 min
LOG
cat > "$C/progress/stage-2.md" <<'LOG'
09:00 round 1 — started
09:10 waiting — approval of a query
09:50 resumed
10:00 commit abc1234 — a
10:00 active — 21 min
LOG
cat > "$C/progress/stage-3.md" <<'LOG'
09:00 round 1 — started
09:30 commit abc1234 — a
10:00 round 2 — resume
10:30 commit def5678 — b
11:00 round — resumed
11:10 commit 0a1b2c3 — c
12:00 round 4 resumed
12:20 commit 4d5e6f7 — d
LOG
cat > "$C/progress/stage-5.md" <<'LOG'
09:00 round 1 — started
9:10 waiting — approval of a query
10:00 commit abc1234 — a
LOG
run "$tool" "$C/engagement-state.yml"
[ $code -eq 0 ] && ok "review round 2 cases: exit 0" || ko "exit $code: $out"
"$tool" "$C/engagement-state.yml" --json 2>/dev/null | python3 -c '
import json, sys
st = {s["stage"]: s for s in json.load(sys.stdin)["stages"]}
s1, s2, s3, s5 = st[1], st[2], st[3], st[5]
assert s1["agent_minutes"] == 60 and s1["waiting_for_person_minutes"] == 40 and s1["agent_active_minutes"] == 20, s1
assert s2["agent_active_minutes"] is None and s2["agent_active_rounds"] == 0, s2
assert s3["agent_rounds"] == 4 and s3["agent_minutes"] == 30 + 30 + 10 + 20 and s3["between_rounds_minutes"] == 30 + 30 + 50, s3
assert s3["attribution_uncertain"] is True, s3
assert s5["agent_minutes"] is None, s5' \
  && ok "active plus waiting equal to elapsed passes, one minute more is not measured; malformed round lines still open rounds; a malformed time leaves agent time not measured" \
  || ko "review round 2 cases measured wrong"
w "stage 2 progress log: HW06 warning: round 1: active 21 min and waiting for a person 40 min are more than its elapsed 60 min" "HW06: active plus waiting above elapsed"
w "stage 3 progress log: HW02 warning: line 3: 'round 2 — resume' is not a round line by the grammar" "HW02: a round line with a wrong verb opens a round"
w "stage 3 progress log: HW02 warning: line 5: 'round — resumed' is not a round line by the grammar" "HW02: a round line without a number opens a round"
w "stage 3 progress log: HW02 warning: line 7: 'round 4 resumed' is not a round line by the grammar" "HW02: a round line without its separator opens a round"
w "stage 5 progress log: HW03 warning: line 2: '9:10 waiting — appro' is not an HH:MM time" "HW03: a one-digit hour is not dropped silently"
: > "$B/progress/stage-4.md"
"$tool" "$B/engagement-state.yml" --json 2>/dev/null | python3 -c '
import json, sys
s4 = [s for s in json.load(sys.stdin)["stages"] if s["stage"] == 4][0]
assert s4["agent_time_form"] is None and s4["agent_rounds"] is None and s4["harness_notes"] == 0, s4' \
  && ok "an empty log gives no time" || ko "empty log"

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
# Backlog 38: a lead correction removes a name recorded by mistake; that reviewer's rounds are read
# as independent, as stagegate.py reads them (tools/parties.py)
st="$(variant corrected "$O" engagement-state.yml "$base; r2.update(prepared='person'); d['scope'].update(lead='Bo New', lead_corrections=[{'name': 'Pat Lead', 'decision_ref': 'D-50', 'date': '2027-01-20'}]); r1.update(by='Pat Lead')")"
run "$tool" "$st"
[ $code -eq 0 ] && grep -q "^  self *2 findings" <<<"$out" && grep -q "^  independent   10 findings" <<<"$out" \
  && ok "38: a corrected lead name is not the lead: its rounds are independent" || ko "38 corrected: exit $code: $out"
# The correction changes who reviewed independently, never the stage times: agent_minutes,
# review_hours and rework_hours per stage are the same as on the same state without it.
st0="$(variant uncorrected "$O" engagement-state.yml "$base; r2.update(prepared='person'); d['scope'].update(lead='Bo New', former_leads=['Pat Lead']); r1.update(by='Pat Lead')")"
set +e; python3 -I - <("$tool" "$st" --json 2>/dev/null) <("$tool" "$st0" --json 2>/dev/null) <<'PY'
import json, sys
a, b = (json.load(open(p)) for p in sys.argv[1:3])
keys = ("agent_minutes", "review_hours", "rework_hours")
ta = [[s[k] for k in keys] for s in a["stages"]]
tb = [[s[k] for k in keys] for s in b["stages"]]
assert ta == tb, (ta, tb)
assert any(v is not None for row in ta for v in row), ta
assert a["findings"]["by_class"] != b["findings"]["by_class"], "the correction changes the classes"
PY
[ $? -eq 0 ] && ok "38: a lead correction leaves the per-stage times unchanged" || ko "38 times changed"; set -e
# H10: a malformed scope is refused; reviews a person prepared are read as unrecorded (not self, not
# independent), and the target is not read, whatever the classes
for c in "scalar:d['scope'].update(lead='Bo New', former_leads='Pat Lead'); r1.update(by='Pat Lead')" \
         "corrected-still-lead:d['scope'].update(lead='Bo New', former_leads=['Pat Lead'], lead_corrections=[{'name': 'Pat Lead', 'decision_ref': 'D-50', 'date': '2027-01-20'}]); r1.update(by='Pat Lead')" \
         "correction-no-ref:d['scope'].update(lead='Bo New', lead_corrections=[{'name': 'Pat Lead', 'date': '2027-01-20'}]); r1.update(by='Pat Lead')" \
         "correction-timestamp:d['scope'].update(lead='Bo New', lead_corrections=[{'name': 'Pat Lead', 'decision_ref': 'D-50', 'date': __import__('datetime').datetime(2027, 1, 25, 14, 30)}]); r1.update(by='Pat Lead')" \
         "corrections-text:d['scope'].update(lead='Bo New', lead_corrections='Pat Lead'); r1.update(by='Pat Lead')" \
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

PYTHONPATH="$here/.." python3 -B - <<'CHECK'
from replay_metrics import _summary, text
from replay_report import Frozen, Run, report

entries = [{"arm": "baseline", "outcome": "stopped"}]
result = report("sre", Frozen({}, {}, frozenset()), {"candidate": {}, "baseline": {"baseline-1": Run("stopped")}})
summary = _summary(entries, result)
assert summary["arms"]["baseline"]["outcomes"]["stopped"] == 1
candidate = summary["arms"]["candidate"]
assert not any(candidate["outcomes"].values()) and candidate["runs"] == [] and candidate["median"] is None
assert "Median difference (candidate minus baseline): not measured" in text({"sre": summary})
assert "candidate" not in _summary(entries, None)["arms"]
CHECK

exit $fail
