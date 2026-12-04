#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/stagegate.py: the sound fixture passes; each rule has a fixture that trips it;
# the gate opens and stays shut as the state says; --since catches edited reviews, review files and confirmations.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tool="$here/../stagegate.py"
fx="$here/fixtures/stagegate"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "✓ $*"; }
ko() { echo "✗ $*"; fail=1; }
run() { set +e; out="$("$@" 2>&1)"; code=$?; set -e; }

run "$tool" lint "$fx/ok-stage3.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "sound file lints clean" || ko "sound file: exit $code: $out"

for f in "$fx"/fail-G*.yml; do
  rule="$(basename "$f" .yml)"; rule="${rule#fail-}"
  run "$tool" lint "$f"
  [ $code -eq 1 ] && grep -q " $rule " <<<"$out" && ok "$rule" || ko "$rule: exit $code: $out"
done

# Stage numbers are integers: true and 1.0 equal 1 as dict keys, and are refused (G02, G09)
sed 's/{number: 1, status: confirmed/{number: true, status: confirmed/' "$fx/ok-stage3.yml" > "$T/num-bool.yml"
sed 's/{number: 1, status: confirmed/{number: 1.0, status: confirmed/' "$fx/ok-stage3.yml" > "$T/num-float.yml"
for v in bool float; do
  run "$tool" lint "$T/num-$v.yml"
  [ $code -eq 1 ] && grep -q "stages\[0\]: G02 number must be the integer 1–6" <<<"$out" \
    && ok "G02 a stage number $v is refused" || ko "stage number $v: exit $code: $out"
done
for v in "true" "1.0" "[3]" "{stage: 3}" '"3"'; do
  sed "s/blocks: \\[4\\]}/blocks: [$v]}/" "$fx/ok-stage3.yml" > "$T/blocks-odd.yml"
  run "$tool" lint "$T/blocks-odd.yml"
  [ $code -eq 1 ] && grep -q "question Q-02: G09 blocks must list stage numbers" <<<"$out" && ! grep -q Traceback <<<"$out" \
    && ok "G09 blocks: [$v] is refused, no traceback" || ko "blocks [$v]: exit $code: $out"
  run "$tool" check "$T/blocks-odd.yml" 4
  [ $code -eq 1 ] && grep -q "question Q-02: G09 blocks must list stage numbers" <<<"$out" && ! grep -q Traceback <<<"$out" \
    && ok "check 4 with blocks: [$v]: G09, blocked, no traceback" || ko "check blocks [$v]: exit $code: $out"
done
sed 's/blocks: \[4\]}/blocks: "4"}/' "$fx/ok-stage3.yml" > "$T/blocks-text.yml"
for cmd in lint check; do
  if [ "$cmd" = lint ]; then run "$tool" lint "$T/blocks-text.yml"; else run "$tool" check "$T/blocks-text.yml" 4; fi
  [ $code -eq 1 ] && grep -q "question Q-02: G09 blocks must list stage numbers" <<<"$out" && ! grep -q Traceback <<<"$out" \
    && ok "$cmd with blocks: \"4\" (text): G09, no traceback" || ko "$cmd blocks text: exit $code: $out"
done
run "$tool" check "$fx/ok-stage3.yml" 4
[ $code -eq 1 ] && grep -q "question Q-02 is open and blocks stage 4" <<<"$out" && ok "blocks: [4] unchanged: still blocks stage 4" || ko "blocks [4]: exit $code: $out"

# assessment: absent is observability; observability and sre are accepted (G13 above: any other)
for kind in observability sre; do
  { echo "assessment: $kind"; cat "$fx/ok-stage3.yml"; } > "$T/$kind.yml"
  run "$tool" lint "$T/$kind.yml"
  [ $code -eq 0 ] && [ -z "$out" ] && ok "assessment: $kind lints clean" || ko "assessment: $kind: exit $code: $out"
done
run "$tool" check "$T/sre.yml" 3
[ $code -eq 0 ] && ok "gate unchanged for assessment: sre" || ko "sre gate: exit $code: $out"
! grep -q "^assessment:" "$fx/ok-stage3.yml" && ok "sound file has no assessment field" || ko "sound file declares assessment"

# recheck: optional on both types; done, or not_done with a reason (G14 above: neither)
for kind in observability sre; do
  sed "s/decision_ref: D-04,/decision_ref: D-04, recheck: not_done, recheck_reason: one-message confirmation,/; s/decision_ref: D-07,/decision_ref: D-07, recheck: done,/" \
    "$fx/ok-stage3.yml" | { echo "assessment: $kind"; cat; } > "$T/recheck-$kind.yml"
  run "$tool" lint "$T/recheck-$kind.yml"
  grep -q "recheck: done" "$T/recheck-$kind.yml" && [ $code -eq 0 ] && [ -z "$out" ] \
    && ok "recheck accepted, not required ($kind)" || ko "recheck ($kind): exit $code: $out"
done
sed "s/decision_ref: D-07,/decision_ref: D-07, recheck: maybe,/" "$fx/ok-stage3.yml" > "$T/recheck-bad.yml"
run "$tool" lint "$T/recheck-bad.yml"
[ $code -eq 1 ] && grep -q "G14 recheck must be done or not_done" <<<"$out" && ok "G14 unknown recheck value" || ko "G14 value: exit $code: $out"

# the gate, on the sound file: stage 3 may start; stage 4 may not (stage 3 draft, Q-02 open)
run "$tool" check "$fx/ok-stage3.yml" 3
[ $code -eq 0 ] && grep -q "stage 3 (Gap) may start" <<<"$out" && ok "gate open for stage 3" || ko "stage 3: exit $code: $out"
run "$tool" check "$fx/ok-stage3.yml" 4
[ $code -eq 1 ] && grep -q "stage 3 (Gap) is draft, not confirmed" <<<"$out" && grep -q "question Q-02 is open" <<<"$out" \
  && ok "gate shut for stage 4: stage 3 draft, Q-02 open" || ko "stage 4: exit $code: $out"
run "$tool" check "$fx/ok-stage3.yml" 1
[ $code -eq 0 ] && ok "gate open for stage 1: scope agreed, access recorded" || ko "stage 1: exit $code: $out"
sed 's/access_granted_on: 2026-01-05/access_granted_on: null/' "$fx/ok-stage3.yml" > "$T/noaccess.yml"
run "$tool" check "$T/noaccess.yml" 1
[ $code -eq 1 ] && grep -q "read-only access not recorded" <<<"$out" && ok "gate shut for stage 1 without access" || ko "stage 1 no access: exit $code: $out"
run "$tool" check "$fx/fail-G05.yml" 3
[ $code -eq 1 ] && grep -q "confirmation lacks one of" <<<"$out" \
  && ok "gate shut when the previous confirmation is incomplete" || ko "incomplete confirmation: exit $code: $out"
run "$tool" check "$fx/ok-stage3.yml" 7
[ $code -eq 2 ] && ok "stage 7 refused" || ko "stage 7: exit $code"
run "$tool" lint "$fx/does-not-exist.yml"
[ $code -eq 2 ] && ok "unreadable file exits 2" || ko "unreadable file: exit $code"

# hours: optional; recorded anywhere, a missing one warns (W02) and blocks nothing
python3 - "$fx/ok-stage3.yml" "$T" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); T = sys.argv[2]
d["stages"][0]["reviews"][0]["review_hours"] = 2.5
d["stages"][0]["rework_hours"] = 0
yaml.safe_dump(d, open(f"{T}/hours.yml", "w"), sort_keys=False)
d["stages"][0]["reviews"][0]["review_hours"] = 0.5
d["stages"][1]["reviews"].append({"date": "2026-01-18", "by": "reviewer", "file": "reviews/stage-2.md", "review_hours": 1})
d["stages"][1]["rework_hours"] = 1.25
d["scope"]["lead"] = "Pat Lead"
for st in d["stages"][:3]:
    st["harness"] = "0.18.0+1a2b3c4"
    st["agent"] = "Example Agent, model-y 1.2"
    for r in st["reviews"]:
        r["prepared"] = "person"
yaml.safe_dump(d, open(f"{T}/hours-full.yml", "w"), sort_keys=False)
d["stages"][2]["rework_hours"] = 1
yaml.safe_dump(d, open(f"{T}/hours-draft.yml", "w"), sort_keys=False)
d["stages"][2].pop("rework_hours"); d["stages"][0]["rework_hours"] = "two"
yaml.safe_dump(d, open(f"{T}/hours-text.yml", "w"), sort_keys=False)
PY
run "$tool" lint "$T/hours.yml"
[ $code -eq 0 ] && grep -q "stage 2: W02 confirmed without rework_hours" <<<"$out" \
  && ! grep -q "stage 1: W02" <<<"$out" && ok "W02 a confirmed stage without rework_hours, when hours are recorded" || ko "W02 rework: exit $code: $out"
run "$tool" lint "$T/hours-full.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "hours recorded everywhere: clean, explicit 0 accepted" || ko "full hours: exit $code: $out"
run "$tool" lint "$T/hours-draft.yml"
[ $code -eq 1 ] && grep -q "stage 3: G05" <<<"$out" && ok "G05 rework_hours on a stage not confirmed" || ko "G05 rework on draft: exit $code: $out"
run "$tool" lint "$T/hours-text.yml"
[ $code -eq 1 ] && grep -q "stage 1: G15 rework_hours" <<<"$out" && ok "G15 rework_hours not a number" || ko "G15 rework: exit $code: $out"
run "$tool" check "$T/hours.yml" 3
[ $code -eq 0 ] && ok "missing hours do not shut a gate" || ko "gate with missing hours: exit $code: $out"

# who prepared a review (G19, W05) and what drafted a stage (G20, W06): warnings only when hours are recorded
run "$tool" lint "$T/hours.yml"
grep -q "stage 1 review 1: W05 no prepared" <<<"$out" && grep -q "stage 3: W06 no harness" <<<"$out" \
  && ! grep -q "stage 4: W06" <<<"$out" && ok "W05 review without prepared, W06 drafted stage without harness" || ko "W05/W06: $out"
run "$tool" lint "$fx/ok-stage3.yml"
! grep -q "W05\|W06" <<<"$out" && ok "no hours recorded: no W05 or W06" || ko "W05/W06 without hours: $out"
python3 - "$T/hours-full.yml" "$T" <<'PY'
import sys, yaml
base = yaml.safe_load(open(sys.argv[1])); T = sys.argv[2]
def write(name, review=None, stage=None, n=0):
    d = yaml.safe_load(yaml.safe_dump(base))
    if review is not None:
        r = d["stages"][0]["reviews"][0]
        for k, v in review.items():
            if v is None:
                r.pop(k, None)
            else:
                r[k] = v
    if stage is not None:
        d["stages"][n].update(stage)
    yaml.safe_dump(d, open(f"{T}/{name}.yml", "w"), sort_keys=False)
write("prep-assist", {"prepared": "person_with_assistant", "assistant": "Example Chat, model-x 2026-10"})
write("prep-unknown", {"prepared": "ai"})
write("prep-noassist", {"prepared": "person_with_assistant"})
write("prep-placeholder", {"prepared": "person_with_assistant", "assistant": "[tool and model]"})
write("prep-extra", {"prepared": "person", "assistant": "Example Chat"})
write("prep-orphan", {"prepared": None, "assistant": "Example Chat"})
write("h-agent", stage={"agent": "Example Agent, model-y 1.2"}, n=2)
write("h-notstarted", stage={"harness": "0.18.0"}, n=3)
write("h-placeholder", stage={"agent": "[tool and model]"}, n=2)
write("h-v", stage={"harness": "v0.18.0"}, n=2)
write("h-alone", stage={"harness": "0.18.0"}, n=4)
write("h-mixed", stage={"mixed_harness": True}, n=2)
write("h-mixed-bad", stage={"mixed_harness": "yes"}, n=2)
d = yaml.safe_load(yaml.safe_dump(base)); d["scope"].pop("lead")
yaml.safe_dump(d, open(f"{T}/nolead.yml", "w"), sort_keys=False)
d["stages"][0]["reviews"][0]["by"] = "engagement lead"; d["stages"][1]["reviews"][0]["by"] = "lead"
yaml.safe_dump(d, open(f"{T}/nolead-role.yml", "w"), sort_keys=False)
PY
run "$tool" lint "$T/prep-assist.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "prepared with an assistant that names its tool and model: clean" || ko "assisted: exit $code: $out"
for c in "prep-unknown:prepared must be one of" "prep-noassist:prepared with an assistant: assistant names" \
         "prep-placeholder:prepared with an assistant: assistant names" "prep-extra:assistant set while prepared is person" \
         "prep-orphan:assistant without prepared"; do
  run "$tool" lint "$T/${c%%:*}.yml"
  [ $code -eq 1 ] && grep -q "G19 ${c#*:}" <<<"$out" && ok "G19 ${c#*:}" || ko "G19 ${c%%:*}: exit $code: $out"
done
for f in h-agent h-v h-mixed; do
  run "$tool" lint "$T/$f.yml"
  [ $code -eq 0 ] && [ -z "$out" ] && ok "$f: agent and a v-prefixed harness accepted" || ko "$f: exit $code: $out"
done
for c in "h-notstarted:harness set while not_started" "h-placeholder:agent must name what drafted" \
         "h-alone:harness and agent are set together" "h-mixed-bad:mixed_harness is true"; do
  run "$tool" lint "$T/${c%%:*}.yml"
  [ $code -eq 1 ] && grep -q "G20 ${c#*:}" <<<"$out" && ok "G20 ${c#*:}" || ko "G20 ${c%%:*}: exit $code: $out"
done

# --since: reviews only grow; a confirmation is not rewritten
R="$T/repo"; mkdir -p "$R"; git -C "$R" init -q
git -C "$R" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
cp "$fx/ok-stage3.yml" "$R/state.yml"; mkdir -p "$R/reviews"; echo "# Review stage 1" > "$R/reviews/stage-1.md"
git -C "$R" add state.yml reviews
git -C "$R" -c user.name=t -c user.email=t@t commit -q -m state
python3 - "$R/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["stages"][0]["reviews"].append({"date": "2026-01-20", "by": "reviewer", "file": "reviews/stage-1-r2.md"})
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$R/state.yml" --since HEAD
[ $code -eq 0 ] && ok "appended review passes --since; its new file is not checked" || ko "appended review: exit $code: $out"
python3 - "$R/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["stages"][0]["reviews"][0]["file"] = "reviews/other.md"
d["stages"][1]["decision_ref"] = "D-99"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$R/state.yml" --since HEAD
grep -q " G11 " <<<"$out" && ok "G11 edited review" || ko "G11: exit $code: $out"
grep -q " G12 " <<<"$out" && ok "G12 rewritten confirmation" || ko "G12: exit $code: $out"
run "$tool" lint "$R/state.yml" --since no-such-rev
[ $code -eq 2 ] && ok "unknown revision exits 2" || ko "unknown revision: exit $code"
# --since a revision before the file existed: a clear message naming the commit to pass
run "$tool" lint "$R/state.yml" --since HEAD~1
[ $code -eq 2 ] && grep -q "did not exist at HEAD~1" <<<"$out" && grep -q "diff-filter=A" <<<"$out" \
  && ! grep -q "Traceback" <<<"$out" && ok "file absent at the revision: clear message" || ko "file absent at the revision: exit $code: $out"
first="$(git -C "$R" log --diff-filter=A --format=%h -- state.yml)"
git -C "$R" checkout -q -- state.yml
run "$tool" lint "$R/state.yml" --since "$first"
[ $code -eq 0 ] && ok "first confirmation: --since the commit that added the file" || ko "--since the adding commit: exit $code: $out"
# rework_hours is part of the confirmation: added afterwards, it is a rewrite (G12)
python3 - "$R/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["stages"][1]["rework_hours"] = 3
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$R/state.yml" --since HEAD
grep -q "G12 confirmation rewritten since HEAD: rework_hours" <<<"$out" && ok "G12 rework_hours added after the confirmation" || ko "G12 rework: exit $code: $out"
# scope.lead names no lead: a review a person prepared cannot be told from the lead's (W07)
run "$tool" lint "$T/nolead.yml"
[ $code -eq 0 ] && grep -q "stage 1 review 1: W07 prepared by a person, and scope.lead names no lead" <<<"$out" \
  && ok "W07 prepared by a person without scope.lead" || ko "W07: exit $code: $out"
run "$tool" lint "$T/nolead-role.yml"
[ $code -eq 0 ] && ! grep -q "W07" <<<"$out" && ok "no W07 when by is the lead's role" || ko "W07 on lead role: $out"

# harness and agent stay with the confirmation: changed afterwards, it is a rewrite (G12)
git -C "$R" checkout -q -- state.yml
python3 - "$R/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["stages"][0]["harness"] = "0.18.0"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$R/state.yml" --since HEAD
grep -q "stage 1: G12 confirmation rewritten since HEAD: harness" <<<"$out" && ok "G12 harness added after the confirmation" || ko "G12 harness: exit $code: $out"
# a stage keeps the harness that first drafted it: a redraft on another version sets mixed_harness (G20)
git -C "$R" checkout -q -- state.yml
python3 - "$R/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["stages"][2].update(harness="0.17.0", agent="Example Agent, model-y 1.2")
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
git -C "$R" -c user.name=t -c user.email=t@t commit -q -am "stage 3 drafted"
python3 - "$R/state.yml" "$T" <<'PY'
import sys, yaml
p, T = sys.argv[1:3]; d = yaml.safe_load(open(p))
d["stages"][2]["status"] = "returned"; d["stages"][2]["harness"] = "0.18.0"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
d["stages"][2]["harness"] = "0.17.0"; d["stages"][2]["mixed_harness"] = True
yaml.safe_dump(d, open(f"{T}/mixed.yml", "w"), sort_keys=False)
PY
run "$tool" lint "$R/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "stage 3: G20 harness changed since HEAD: a stage keeps the harness that first drafted it" <<<"$out" \
  && ok "G20 harness overwritten before confirmation" || ko "G20 overwrite: exit $code: $out"
cp "$T/mixed.yml" "$R/state.yml"
run "$tool" lint "$R/state.yml" --since HEAD
[ $code -eq 0 ] && ok "a redraft on another version keeps the first harness and sets mixed_harness" || ko "mixed: exit $code: $out"
git -C "$R" -c user.name=t -c user.email=t@t commit -q -am mixed
python3 - "$R/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p)); d["stages"][2].pop("mixed_harness")
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$R/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "stage 3: G20 mixed_harness removed since HEAD" <<<"$out" && ok "G20 mixed_harness removed" || ko "mixed removed: exit $code: $out"
# a review recorded before prepared existed stays as written: adding prepared later is an edit (G11)
git -C "$R" checkout -q -- state.yml
python3 - "$R/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p)); d["stages"][0]["reviews"][0]["prepared"] = "person"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$R/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "stage 1: G11 reviews changed" <<<"$out" && ok "G11 prepared added to a recorded review" || ko "G11 migration: exit $code: $out"
git -C "$R" checkout -q -- state.yml
git -C "$R" reset -q --hard HEAD~2

# G16: a review file the state named at REV is what it was at REV; only with --since
c() { git -C "$1" -c user.name=t -c user.email=t@t commit -q -am "$2"; }
git -C "$R" checkout -q -- state.yml
run "$tool" lint "$R/state.yml" --since HEAD
[ $code -eq 0 ] && ! grep -q " G16 " <<<"$out" && ok "G16 recorded review unchanged: passes" || ko "G16 unchanged: exit $code: $out"
echo "outcome changed afterwards" >> "$R/reviews/stage-1.md"
run "$tool" lint "$R/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "stage 1 review reviews/stage-1.md: G16 recorded at HEAD and since edited" <<<"$out" \
  && ok "G16 recorded review edited" || ko "G16 edited: exit $code: $out"
run "$tool" check "$R/state.yml" 2
[ $code -eq 0 ] && ! grep -q "G16" <<<"$out" && ok "G16 not part of check: no history read" || ko "check with edited review: exit $code: $out"
run "$tool" lint "$R/state.yml"
[ $code -eq 0 ] && ok "G16 not part of lint without --since" || ko "lint without --since: exit $code: $out"
rm "$R/reviews/stage-1.md"
run "$tool" lint "$R/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "G16 recorded at HEAD and since deleted" <<<"$out" && ok "G16 recorded review deleted" || ko "G16 deleted: exit $code: $out"
git -C "$R" checkout -q -- reviews
python3 - "$R/state.yml" <<'PY2'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["stages"][1]["reviews"].append({"date": "2026-01-21", "by": "reviewer", "file": "reviews/stage-2-r1.md"})
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY2
c "$R" "a review named, its file not committed"
run "$tool" lint "$R/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "review reviews/stage-2-r1.md: G16 named at HEAD, but git cannot show it" <<<"$out" \
  && ok "G16 fails closed: a file named at REV that git cannot show is not taken for new" || ko "G16 fail closed: exit $code: $out"
echo "# Review stage 2" > "$R/reviews/stage-2-r1.md"; git -C "$R" add reviews; c "$R" "review file committed"
python3 - "$R/state.yml" <<'PY2'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["stages"][1]["reviews"].append({"date": "2026-01-22", "by": "reviewer", "file": "reviews/stage-2-r2.md"})
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY2
echo "# Review stage 2, round 2" > "$R/reviews/stage-2-r2.md"
run "$tool" lint "$R/state.yml" --since HEAD
[ $code -eq 0 ] && ok "G16 a new round appended with its new file passes" || ko "G16 new round: exit $code: $out"

# G16 on an SRE layout: the state file in sre/, run from elsewhere; paths read relative to it
S="$T/sre-repo"; mkdir -p "$S/report/sre/reviews"; git -C "$S" init -q
{ echo "assessment: sre"; cat "$fx/ok-stage3.yml"; } > "$S/report/sre/engagement-state.yml"
echo "# SRE review stage 1" > "$S/report/sre/reviews/stage-1.md"
git -C "$S" add report; git -C "$S" -c user.name=t -c user.email=t@t commit -q -m state
run "$tool" lint "$S/report/sre/engagement-state.yml" --since HEAD
[ $code -eq 0 ] && ok "G16 sre/ layout: recorded review unchanged passes" || ko "G16 sre unchanged: exit $code: $out"
echo "edited" >> "$S/report/sre/reviews/stage-1.md"
run "$tool" lint "$S/report/sre/engagement-state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "G16 recorded at HEAD and since edited" <<<"$out" && ok "G16 sre/ layout: edited review caught" || ko "G16 sre edited: exit $code: $out"
git -C "$S" checkout -q -- report
mkdir -p "$S/report/reviews"; git -C "$S" mv report/sre/reviews/stage-1.md report/reviews/stage-1.md
git -C "$S" -c user.name=t -c user.email=t@t commit -q -m "reviews one folder up"
run "$tool" lint "$S/report/sre/engagement-state.yml" --since HEAD
[ $code -eq 0 ] && ok "G16 review one folder up (sre/ inside a report), as harness-metrics reads it" || ko "G16 one up: exit $code: $out"
echo "edited" >> "$S/report/reviews/stage-1.md"
run "$tool" lint "$S/report/sre/engagement-state.yml" --since HEAD
[ $code -eq 1 ] && grep -q " G16 " <<<"$out" && ok "G16 one folder up: edited review caught" || ko "G16 one up edited: exit $code: $out"

# Lead acting as owner. The lead confirming a stage is the lead's role and does not warn.
# answered_by the lead, or acting_as_owner on a confirmation, warns and does not shut the gate.
python3 - "$fx/ok-stage3.yml" "$T" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); T = sys.argv[2]
def dump(name, doc):
    yaml.safe_dump(doc, open(f"{T}/{name}", "w"), sort_keys=False)
lead = yaml.safe_load(open(sys.argv[1]))
lead["questions"][0]["answered_by"] = "lead"
dump("who-lead.yml", lead)
role = yaml.safe_load(open(sys.argv[1]))
role["questions"][0]["answered_by"] = "Engagement Lead"
dump("who-role.yml", role)
named = yaml.safe_load(open(sys.argv[1]))
named["scope"]["lead"] = "Ada"
named["questions"][0]["answered_by"] = "Ada"
dump("who-name.yml", named)
blank = yaml.safe_load(open(sys.argv[1]))
blank["scope"]["lead"] = "[name]"
blank["questions"][0]["answered_by"] = "product owner"
dump("who-unfilled-lead.yml", blank)
ph = yaml.safe_load(open(sys.argv[1]))
ph["questions"][0]["answered_by"] = "[name]"
dump("who-placeholder.yml", ph)
unscoped = yaml.safe_load(open(sys.argv[1]))
unscoped["questions"][0]["answered_by"] = "Ada"
dump("who-name-unscoped.yml", unscoped)
for name, by in (("who-compound", "Ada Smith, Engagement Lead"),
                 ("who-compound-named", "Ada, architect"),
                 ("who-proxy", "Bo, acting for DevOps"),
                 ("who-not-proxy", "Bo, not acting for the sponsor"),
                 ("who-other-role", "Bo, platform owner"),
                 ("who-part-name", "Adam, architect")):
    d = yaml.safe_load(open(sys.argv[1]))
    if name in ("who-compound-named", "who-part-name"):
        d["scope"]["lead"] = "Ada"
    d["questions"][0]["answered_by"] = by
    dump(name + ".yml", d)
d = yaml.safe_load(open(sys.argv[1]))
del d["questions"][0]["answered_by"]
dump("who-register.yml", d)
ordinary = yaml.safe_load(open(sys.argv[1]))
for s in ordinary["stages"]:
    if s.get("status") == "confirmed":
        s["confirmed_by"] = "engagement lead"
dump("confirm-as-lead.yml", ordinary)
mark = yaml.safe_load(open(sys.argv[1]))
mark["stages"][0]["acting_as_owner"] = True
dump("acting.yml", mark)
draft = yaml.safe_load(open(sys.argv[1]))
draft["stages"][2]["acting_as_owner"] = True
dump("acting-draft.yml", draft)
bad = yaml.safe_load(open(sys.argv[1]))
bad["stages"][0]["acting_as_owner"] = "maybe"
dump("acting-bad.yml", bad)
openq = yaml.safe_load(open(sys.argv[1]))
openq["questions"][1]["answered_by"] = "owner"
dump("who-open.yml", openq)
PY
run "$tool" lint "$T/who-lead.yml"
[ $code -eq 0 ] && grep -q "question Q-01: W03 answered by the lead, acting as owner" <<<"$out" \
  && ok "W03 the lead answered: warning, lint still clean" || ko "W03 lead answered: exit $code: $out"
run "$tool" check "$T/who-lead.yml" 3
[ $code -eq 0 ] && grep -q "stage 3 (Gap) may start" <<<"$out" && grep -q "W03" <<<"$out" \
  && ok "W03 does not shut the gate" || ko "W03 gate: exit $code: $out"
run "$tool" lint "$T/who-role.yml"
[ $code -eq 0 ] && grep -q "W03" <<<"$out" && ok "W03 role 'Engagement Lead' is the lead" || ko "W03 role: exit $code: $out"
run "$tool" lint "$T/who-name.yml"
[ $code -eq 0 ] && grep -q "question Q-01: W03" <<<"$out" && ok "W03 answered_by matches scope.lead" || ko "W03 name: exit $code: $out"
run "$tool" lint "$T/who-unfilled-lead.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "an unfilled scope.lead matches nobody" || ko "unfilled lead: exit $code: $out"
run "$tool" lint "$T/who-placeholder.yml"
[ $code -eq 1 ] && grep -q "question Q-01: G17 answered_by is still a template placeholder" <<<"$out" \
  && ok "G17 a placeholder is not who answered" || ko "placeholder answered_by: exit $code: $out"
run "$tool" lint "$T/who-name-unscoped.yml"
[ $code -eq 0 ] && ! grep -q "W03" <<<"$out" \
  && ok "a personal name without scope.lead is not treated as the lead" || ko "unscoped name: exit $code: $out"
for v in who-compound who-compound-named; do
  run "$tool" lint "$T/$v.yml"
  [ $code -eq 0 ] && grep -q "question Q-01: W03 answered by the lead" <<<"$out" \
    && ok "W03 $v: the lead's role or name as one comma part, no proxy wording" || ko "W03 $v: exit $code: $out"
done
run "$tool" lint "$T/who-proxy.yml"
[ $code -eq 0 ] && grep -q "question Q-01: W03 answered on an owner's behalf" <<<"$out" \
  && ok "W03 an answer for someone else is provisional, and its actor is not called the lead" || ko "W03 proxy: exit $code: $out"
for v in who-other-role who-not-proxy who-part-name; do
  run "$tool" lint "$T/$v.yml"
  [ $code -eq 0 ] && ! grep -q "W03" <<<"$out" || ko "no W03 $v: exit $code: $out"
done; ok "an owner with a role, 'not acting for', a name containing the lead's are not provisional"
printf '| ID | Decision | Decided by |\n|---|---|---|\n| D-06 | Journeys | Ada Smith, engagement lead |\n' > "$T/dec-lead.md"
run "$tool" lint "$T/who-register.yml" --decisions "$T/dec-lead.md"
[ $code -eq 0 ] && grep -q "question Q-01: W03 answered by the lead (Decided by on the register" <<<"$out" \
  && ok "W03 a compound Decided by recovered from the register" || ko "W03 register: exit $code: $out"
run "$tool" lint "$T/confirm-as-lead.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "the lead confirming a stage, as lead, does not warn" || ko "confirm as lead: exit $code: $out"
run "$tool" lint "$T/acting.yml"
[ $code -eq 0 ] && grep -q "stage 1: W03 confirmed by the lead acting as owner" <<<"$out" \
  && ! grep -q "stage 2: W03" <<<"$out" && ok "W03 acting_as_owner on the stage that is marked" || ko "acting: exit $code: $out"
run "$tool" lint "$T/acting-draft.yml"
[ $code -eq 1 ] && grep -q "stage 3: G05 acting_as_owner while draft" <<<"$out" \
  && ok "G05 acting_as_owner on a stage that is not confirmed" || ko "acting draft: exit $code: $out"
run "$tool" lint "$T/acting-bad.yml"
[ $code -eq 1 ] && grep -q "stage 1: G17 acting_as_owner must be true" <<<"$out" \
  && ok "G17 acting_as_owner is true or absent" || ko "acting value: exit $code: $out"
run "$tool" lint "$T/who-open.yml"
[ $code -eq 1 ] && grep -q "question Q-02: G17 answered_by set while the question is open" <<<"$out" \
  && ok "G17 an open question does not name who answered" || ko "open answered_by: exit $code: $out"

# acting_as_owner is part of the confirmation: adding it later is a rewrite (G12).
python3 - "$R/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["stages"][0]["acting_as_owner"] = True
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$R/state.yml" --since HEAD
grep -q "stage 1: G12 confirmation rewritten since HEAD: acting_as_owner" <<<"$out" \
  && ok "G12 acting_as_owner added after confirmation" || ko "G12 acting_as_owner: exit $code: $out"

# Legacy answers: recover Decided by, never guess. The first answered_by on an unchanged
# answer_ref is the migration. A later change of actor needs a new decision ref.
M="$T/migrate"; mkdir -p "$M"; git -C "$M" init -q
python3 - "$fx/ok-stage3.yml" "$M/state.yml" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["questions"][0].pop("answered_by", None)
for s in d["stages"]:
    s["reviews"] = []
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY
cat > "$M/decisions.md" <<'EOF'
# Decision register

| ID | Decision | Decided by | Date | Evidence |
|---|---|---|---|---|
| D-06 | Which journeys page at night | product owner | 2026-01-18 | written answer |
EOF
git -C "$M" add state.yml decisions.md
git -C "$M" -c user.name=t -c user.email=t@t commit -q -m state
run "$tool" lint "$M/state.yml"
[ $code -eq 1 ] && grep -q "without answered_by" <<<"$out" && grep -q "does not guess" <<<"$out" \
  && ok "G17 missing answered_by names the resume and does not guess" || ko "G17 resume: exit $code: $out"
run "$tool" lint "$M/state.yml" --decisions "$M/decisions.md"
[ $code -eq 0 ] && ! grep -q "W03" <<<"$out" \
  && ok "Decided by product owner supplies the missing answered_by" || ko "recover owner: exit $code: $out"
printf '| D-99 | empty | [role] | 2026-01-01 | x |\n' >> "$M/decisions.md"
python3 - "$M/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["questions"][0]["answer_ref"] = "D-99"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$M/state.yml" --decisions "$M/decisions.md"
[ $code -eq 1 ] && grep -q "no Decided by to recover" <<<"$out" && grep -q "does not guess" <<<"$out" \
  && ok "a placeholder Decided by is not recovered" || ko "placeholder register: exit $code: $out"
python3 - "$M/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["questions"][0]["answer_ref"] = "D-06"
d["questions"][0]["answered_by"] = "product owner"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$M/state.yml" --since HEAD --decisions "$M/decisions.md"
[ $code -eq 0 ] && ok "migration: first answered_by matches Decided by, same answer_ref" \
  || ko "migration match: exit $code: $out"
python3 - "$M/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["questions"][0]["answered_by"] = "lead"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$M/state.yml" --since HEAD --decisions "$M/decisions.md"
[ $code -eq 1 ] && grep -q "does not match Decided by" <<<"$out" \
  && ok "migration rejects an actor the register does not name" || ko "migration mismatch: exit $code: $out"
python3 - "$M/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["questions"][0]["answered_by"] = "product owner"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
git -C "$M" add state.yml
git -C "$M" -c user.name=t -c user.email=t@t commit -q -m migrated
python3 - "$M/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["questions"][0]["answered_by"] = "sponsor"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$M/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "answered_by rewritten since HEAD while answer_ref is D-06" <<<"$out" \
  && ok "G12 answered_by cannot change while answer_ref stays" || ko "G12 actor rewrite: exit $code: $out"
python3 - "$M/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["questions"][0]["answer_ref"] = "D-31"
d["questions"][0]["answered_by"] = "sponsor"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$M/state.yml" --since HEAD
[ $code -eq 0 ] && ok "a new decision ref may supersede who answered" || ko "supersede: exit $code: $out"

# The register is only its own tables. A repeated id with two actors is not an actor.
python3 - "$fx/ok-stage3.yml" "$T/no-actor.yml" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["questions"][0].pop("answered_by", None)
for s in d["stages"]:
    s["reviews"] = []
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY
cat > "$T/dup.md" <<'EOF'
# Decision register

| ID | Decision | Decided by | Date | Evidence |
|---|---|---|---|---|
| D-06 | nights | lead | 2026-01-18 | answer |
| D-06 | nights again | product owner | 2026-01-19 | other |
EOF
run "$tool" lint "$T/no-actor.yml" --decisions "$T/dup.md"
[ $code -eq 1 ] && grep -q "D-06 is in the register more than once" <<<"$out" && ! grep -q "W03" <<<"$out" \
  && ok "duplicate decision ids with different actors: no actor is chosen" || ko "duplicate ids: exit $code: $out"
cat > "$T/later.md" <<'EOF'
# Decision register

| ID | Decision | Decided by | Date | Evidence |
|---|---|---|---|---|
| D-06 | nights | lead | 2026-01-18 | answer |

| ID | Thing | Owner |
|---|---|---|
| D-06 | product owner | sponsor |
EOF
run "$tool" lint "$T/no-actor.yml" --decisions "$T/later.md"
[ $code -eq 0 ] && grep -q "question Q-01: W03 answered by the lead" <<<"$out" \
  && ok "a later table is not more rows of the decision register" || ko "later table: exit $code: $out"
cat > "$T/pipe.md" <<'EOF'
# Decision register

| ID | Decision | Decided by | Date | Evidence |
|---|---|---|---|---|
| D-06 | choice a \| b | product owner | 2026-01-18 | answer |
EOF
run "$tool" lint "$T/no-actor.yml" --decisions "$T/pipe.md"
[ $code -eq 0 ] && ! grep -q "W03" <<<"$out" && ok "an escaped pipe stays in the decision, not in Decided by" \
  || ko "escaped pipe: exit $code: $out"
python3 - "$T/no-actor.yml" "$T/twice.yml" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["questions"].append(dict(d["questions"][0]))
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY
run "$tool" lint "$T/twice.yml"
[ $code -eq 1 ] && grep -q "question id Q-01 is listed twice" <<<"$out" \
  && ok "G09 a question id is unique" || ko "duplicate question: exit $code: $out"

# Acceptance is its own state. Six confirmed stages do not set it, and access granted does not.
python3 - "$fx/ok-stage3.yml" "$T" <<'PY'
import copy, sys, yaml
base = yaml.safe_load(open(sys.argv[1])); T = sys.argv[2]
def dump(name, doc):
    yaml.safe_dump(doc, open(f"{T}/{name}", "w"), sort_keys=False)
def confirm_all(doc):
    for i, s in enumerate(doc["stages"]):
        s["status"] = "confirmed"
        s["confirmed_by"] = "lead"
        s["confirmed_on"] = f"2026-02-{i + 1:02d}"
        s["decision_ref"] = f"D-{20 + i}"
        s["reviews"] = []
    for q in doc.get("questions") or []:
        q.setdefault("answer_ref", "D-30")
        q.setdefault("answered_by", "product owner")
    return doc
done = confirm_all(copy.deepcopy(base))
dump("acc-unset.yml", done)
tech = copy.deepcopy(done)
tech["acceptance"] = {"state": "technically_complete"}
dump("acc-tech.yml", tech)
ok = copy.deepcopy(done)
ok["acceptance"] = {"state": "accepted", "on": "2026-03-01", "by": "sponsor", "decision_ref": "D-40"}
dump("acc-accepted.yml", ok)
vald = copy.deepcopy(done)
vald["acceptance"] = {"state": "validated", "on": "2026-02-20", "by": "product owner"}
dump("acc-validated.yml", vald)
bad = copy.deepcopy(done)
bad["acceptance"] = {"state": "access_granted"}
dump("acc-access.yml", bad)
dated = copy.deepcopy(done)
dated["acceptance"] = {"state": "ready_for_delivery", "on": "March", "by": "lead", "decision_ref": "D-41"}
dump("acc-date.yml", dated)
PY
run "$tool" lint "$T/acc-unset.yml"
[ $code -eq 0 ] && grep -q "acceptance: W04 six stages are confirmed and acceptance is unset" <<<"$out" \
  && ! grep -q "accepted the report" <<<"$out" \
  && ok "W04 six confirmed stages do not accept the report" || ko "W04 unset: exit $code: $out"
run "$tool" check "$T/acc-unset.yml" 6
[ $code -eq 0 ] && grep -q "stage 6 (Recommendations) may start" <<<"$out" && grep -q "W04" <<<"$out" \
  && ok "W04 does not shut the gate" || ko "W04 gate: exit $code: $out"
run "$tool" lint "$T/acc-tech.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "technically complete, set explicitly, lints clean" || ko "technically complete: exit $code: $out"
run "$tool" lint "$T/acc-accepted.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "accepted with the client's decision lints clean" || ko "accepted: exit $code: $out"
run "$tool" lint "$T/acc-validated.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 validated without decision_ref" <<<"$out" \
  && ok "G18 validated needs the decision" || ko "validated: exit $code: $out"
run "$tool" lint "$T/acc-access.yml"
[ $code -eq 1 ] && grep -q "access granted and a confirmed stage are not this state" <<<"$out" \
  && ok "G18 access granted is not an acceptance state" || ko "access state: exit $code: $out"
run "$tool" lint "$T/acc-date.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 on is not a date" <<<"$out" && ok "G18 acceptance date" || ko "acceptance date: exit $code: $out"

# 21 and 32 together: provisional answers, acceptance steps, and a combined engagement.
python3 - "$fx/ok-stage3.yml" "$T/prov.yml" "$T/early.yml" "$T/placeholders.yml" "$T/sre-combined.yml" "$T/obs-combined.yml" <<'PY'
import copy, sys, yaml
base = yaml.safe_load(open(sys.argv[1]))
def confirm_all(doc):
    for i, s in enumerate(doc["stages"]):
        s["status"] = "confirmed"
        s["confirmed_by"] = "lead"
        s["confirmed_on"] = f"2026-02-{i + 1:02d}"
        s["decision_ref"] = f"D-{20 + i}"
        s["reviews"] = []
    for q in doc.get("questions") or []:
        q.setdefault("answer_ref", "D-30")
        q.setdefault("answered_by", "product owner")
    return doc
prov = confirm_all(copy.deepcopy(base))
prov["stages"][0]["acting_as_owner"] = True
prov["questions"][0]["answered_by"] = "lead"
prov["acceptance"] = {"state": "technically_complete"}
yaml.safe_dump(prov, open(sys.argv[2], "w"), sort_keys=False)
early = confirm_all(copy.deepcopy(base))
early["acceptance"] = {"state": "accepted", "on": "2026-02-01", "by": "sponsor", "decision_ref": "D-40"}
yaml.safe_dump(early, open(sys.argv[3], "w"), sort_keys=False)
ph = confirm_all(copy.deepcopy(base))
ph["acceptance"] = {"state": "accepted", "on": "2026-03-01", "by": "[name]", "decision_ref": "[D-..]"}
yaml.safe_dump(ph, open(sys.argv[4], "w"), sort_keys=False)
sre = confirm_all(copy.deepcopy(base))
sre["assessment"] = "sre"
sre["scope"]["combined"] = True
sre["acceptance"] = {"state": "accepted", "on": "2026-03-01", "by": "sponsor", "decision_ref": "D-40"}
yaml.safe_dump(sre, open(sys.argv[5], "w"), sort_keys=False)
obs = confirm_all(copy.deepcopy(base))
obs["scope"]["combined"] = True
obs["acceptance"] = {"state": "accepted", "on": "2026-03-01", "by": "sponsor", "decision_ref": "D-40"}
yaml.safe_dump(obs, open(sys.argv[6], "w"), sort_keys=False)
PY
run "$tool" lint "$T/prov.yml"
[ $code -eq 0 ] && grep -q "question Q-01: W03" <<<"$out" && grep -q "stage 1: W03 confirmed by the lead acting as owner" <<<"$out" \
  && ! grep -q "G18" <<<"$out" && ok "provisional lead answer and historical acting_as_owner at technically complete" \
  || ko "provisional at technically complete: exit $code: $out"
python3 - "$T/prov.yml" "$T/prov-validated.yml" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["acceptance"] = {"state": "validated", "on": "2026-03-01", "by": "product owner", "decision_ref": "D-40"}
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY
run "$tool" lint "$T/prov-validated.yml"
[ $code -eq 1 ] && grep -q "outstanding provisional answer Q-01" <<<"$out" \
  && ok "a client state is refused while the lead's answer is outstanding" || ko "provisional validated: exit $code: $out"
run "$tool" lint "$T/early.yml"
[ $code -eq 1 ] && grep -q "before stage 6 was confirmed" <<<"$out" && ok "acceptance date is not before stage 6" \
  || ko "early acceptance date: exit $code: $out"
run "$tool" lint "$T/placeholders.yml"
[ $code -eq 1 ] && grep -q "by is still a template placeholder" <<<"$out" \
  && grep -q "decision_ref is still a template placeholder" <<<"$out" \
  && ok "acceptance placeholders are not by or a decision ref" || ko "acceptance placeholders: exit $code: $out"
run "$tool" lint "$T/sre-combined.yml"
[ $code -eq 1 ] && grep -q "records acceptance on the observability state file" <<<"$out" \
  && ok "combined: the SRE file does not carry acceptance" || ko "sre combined: exit $code: $out"
run "$tool" lint "$T/obs-combined.yml"
[ $code -eq 1 ] && grep -q "other_type_checked" <<<"$out" \
  && ok "combined: acceptance waits on the other type's lint" || ko "obs combined: exit $code: $out"
python3 - "$T/obs-combined.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"]["other_type_checked"] = "2026-03-01"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$T/obs-combined.yml"
[ $code -eq 1 ] && grep -q "other_type_provisional_checked" <<<"$out" \
  && ok "combined: client validation also records that provisional answers were reconciled" \
  || ko "provisional check: exit $code: $out"
python3 - "$T/obs-combined.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"]["other_type_provisional_checked"] = "2026-03-01"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$T/obs-combined.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "combined: both recorded checks let the sponsor accept" \
  || ko "obs combined checked: exit $code: $out"
python3 - "$T/obs-combined.yml" "$T/obs-checked-late.yml" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["acceptance"]["other_type_checked"] = "2026-03-02"
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY
run "$tool" lint "$T/obs-checked-late.yml"
[ $code -eq 1 ] && grep -q "other_type_checked 2026-03-02 is after acceptance.on" <<<"$out" \
  && ok "combined: other_type_checked is not after acceptance" || ko "checked after acceptance: exit $code: $out"
python3 - "$T/obs-combined.yml" "$T/obs-provisional-late.yml" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["acceptance"]["other_type_provisional_checked"] = "2026-03-02"
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY
run "$tool" lint "$T/obs-provisional-late.yml"
[ $code -eq 1 ] && grep -q "other_type_provisional_checked 2026-03-02 is after acceptance.on" <<<"$out" \
  && ok "combined: other_type_provisional_checked is not after acceptance" \
  || ko "provisional after acceptance: exit $code: $out"

# History of acceptance, and a client superseding the lead's answer.
H="$T/hist"; mkdir -p "$H"; git -C "$H" init -q
python3 - "$T/acc-unset.yml" "$H/state.yml" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["questions"][0]["answered_by"] = "lead"
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY
git -C "$H" add state.yml
git -C "$H" -c user.name=t -c user.email=t@t commit -q -m unset
python3 - "$H/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"] = {"state": "accepted", "on": "2026-03-01", "by": "sponsor", "decision_ref": "D-40"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$H/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "skips a state" <<<"$out" && grep -q "outstanding provisional" <<<"$out" \
  && ok "absent to accepted skips the steps, and the lead's answer is still outstanding" \
  || ko "skip to accepted: exit $code: $out"
python3 - "$H/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"] = {"state": "technically_complete"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$H/state.yml" --since HEAD
[ $code -eq 0 ] && grep -q "W03" <<<"$out" && ! grep -q "G18" <<<"$out" \
  && ok "one step to technically complete, provisional answer allowed" || ko "step to technical: exit $code: $out"
git -C "$H" add state.yml
git -C "$H" -c user.name=t -c user.email=t@t commit -q -m technical
python3 - "$H/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["questions"][0]["answer_ref"] = "D-31"
d["questions"][0]["answered_by"] = "product owner"
d["acceptance"] = {"state": "validated", "on": "2026-02-20", "by": "product owner", "decision_ref": "D-40"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$H/state.yml" --since HEAD
[ $code -eq 0 ] && ! grep -q "W03" <<<"$out" && ! grep -q "G18" <<<"$out" \
  && ok "client supersedes the lead's answer, then validation; the old ref is not rewritten" \
  || ko "supersede then validate: exit $code: $out"
git -C "$H" add state.yml
git -C "$H" -c user.name=t -c user.email=t@t commit -q -m validated
python3 - "$H/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"] = {"state": "ready_for_delivery", "on": "2026-02-28", "by": "sponsor", "decision_ref": "D-41"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$H/state.yml" --since HEAD
[ $code -eq 0 ] && ok "ready for delivery follows validation" || ko "ready after validated: exit $code: $out"
python3 - "$H/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"]["on"] = "2026-02-01"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$H/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "before the previous acceptance decision" <<<"$out" \
  && ok "acceptance date is not before the previous decision" || ko "earlier than previous: exit $code: $out"
python3 - "$H/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"] = {"state": "validated", "on": "2026-02-20", "by": "someone else", "decision_ref": "D-40"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$H/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "on the same decision ref" <<<"$out" \
  && ok "the same decision ref does not change who approved" || ko "same ref new approver: exit $code: $out"
python3 - "$H/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d.pop("acceptance")
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$H/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "acceptance removed" <<<"$out" && ok "acceptance is not deleted" \
  || ko "acceptance removed: exit $code: $out"
python3 - "$H/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"] = {"state": "technically_complete", "decision_ref": "D-50"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$H/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "cannot be reopened or corrected" <<<"$out" \
  && ok "reopening a dated acceptance without a date is refused" || ko "undated reopen: exit $code: $out"
python3 - "$H/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"]["on"] = "2026-02-20"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$H/state.yml" --since HEAD
[ $code -eq 0 ] && ok "a new decision ref may reopen to an earlier state when the date is kept" \
  || ko "dated reopen: exit $code: $out"

# Forward into accepted reuses neither the approver nor the decision ref.
python3 - "$fx/ok-stage3.yml" "$T/forward.yml" <<'PY'
import copy, sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
for i, s in enumerate(d["stages"]):
    s["status"] = "confirmed"
    s["confirmed_by"] = "lead"
    s["confirmed_on"] = f"2026-02-{i + 1:02d}"
    s["decision_ref"] = f"D-{20 + i}"
    s["reviews"] = []
for q in d["questions"]:
    q.setdefault("answer_ref", "D-30")
    q["answered_by"] = "product owner"
d["acceptance"] = {"state": "ready_for_delivery", "on": "2026-02-28", "by": "product owner", "decision_ref": "D-41"}
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY
R2="$T/fwd"; mkdir -p "$R2"; git -C "$R2" init -q
cp "$T/forward.yml" "$R2/state.yml"
git -C "$R2" add state.yml
git -C "$R2" -c user.name=t -c user.email=t@t commit -q -m ready
python3 - "$R2/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"] = {"state": "accepted", "on": "2026-03-02", "by": "sponsor", "decision_ref": "D-41"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$R2/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "needs a new decision ref" <<<"$out" \
  && ok "accepted does not reuse the previous decision ref" || ko "accepted same ref: exit $code: $out"
python3 - "$R2/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"]["decision_ref"] = "D-42"
d["acceptance"]["by"] = "lead"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$R2/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "by is the lead" <<<"$out" && ok "the lead does not authorize accepted" \
  || ko "accepted by lead: exit $code: $out"
python3 - "$R2/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"] = {"state": "accepted", "on": "2026-03-02", "by": "sponsor", "decision_ref": "D-42"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
git -C "$R2" add state.yml
git -C "$R2" -c user.name=t -c user.email=t@t commit -q -m accepted
run "$tool" lint "$R2/state.yml" --since HEAD
[ $code -eq 0 ] && [ -z "$out" ] && ok "an unchanged accepted record passes lint --since" \
  || ko "accepted unchanged: exit $code: $out"
python3 - "$R2/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"]["by"] = "someone else"
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$R2/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "on the same decision ref" <<<"$out" \
  && ok "an accepted record does not change approver on the same ref" \
  || ko "accepted same ref new approver: exit $code: $out"
python3 - "$T/forward.yml" "$T/ready-lead.yml" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["acceptance"]["by"] = "lead"
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY
run "$tool" lint "$T/ready-lead.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "the lead may record ready for delivery" || ko "ready by lead: exit $code: $out"
python3 - "$T/forward.yml" "$T/sre-open.yml" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d.pop("acceptance")
d["assessment"] = "sre"
d["scope"]["combined"] = True
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY
run "$tool" lint "$T/sre-open.yml"
[ $code -eq 0 ] && grep -q "Record acceptance on the observability state file" <<<"$out" \
  && ! grep -q "set acceptance.state" <<<"$out" \
  && ok "combined SRE file points at the observability acceptance record" || ko "sre W04: exit $code: $out"

# G21: tools/stagegate.py summary SUMMARY STATE [STATE]. ok-stage3: stages 1-2 confirmed, Q-01
# answered by the owner, acceptance unset.
summ() { printf '# Observability assessment — summary\n\nProject: Demo · Version: abc1234 · Date: 2026-01-20 · Stages accepted: %s ·\nDocument status: %s\nTargets and verdicts: %s\nAcceptance: %s\n\n## 1. Answer\n\nText.\n' "$1" "$2" "$3" "$4" > "$T/$5"; }
g21() { run "$tool" summary "$@"; }
summ "1–2" draft "the client's" "not yet technically complete" sum-ok.md
g21 "$T/sum-ok.md" "$fx/ok-stage3.yml"
[ $code -eq 0 ] && grep -q "^G21 ok: " <<<"$out" && ok "G21 a current summary passes, and says so" || ko "G21 current: exit $code: $out"
for v in "1" "2" "2 only" "No stages accepted" "1–2–3" ""; do
  summ "$v" draft "the client's" "not yet technically complete" sum-st.md
  g21 "$T/sum-st.md" "$fx/ok-stage3.yml"
  [ $code -eq 1 ] && grep -q "G21 " <<<"$out" || ko "G21 stages '$v' passed: $out"
done; ok "G21 Stages accepted is none, 1 or 1–N, N the last stage confirmed"
summ "1–2" draft "not yet the client's" "not yet technically complete" sum-targets.md
g21 "$T/sum-targets.md" "$fx/ok-stage3.yml"
[ $code -eq 1 ] && grep -q "G21 Targets and verdicts reads 'not yet the client's'; it reads 'the client's'" <<<"$out" \
  && ok "G21 targets line against W03" || ko "G21 targets: exit $code: $out"
g21 "$T/sum-ok.md" "$T/who-lead.yml"
grep -q "G21 Targets and verdicts reads 'the client's'; it reads 'not yet the client's' (Q-01 still provisional: the lead's, or given on an owner's behalf)" <<<"$out" \
  && ok "G21 the lead's answer needs 'not yet the client's'" || ko "G21 lead answer: exit $code: $out"
g21 "$T/sum-ok.md" "$T/who-proxy.yml"
[ $code -eq 1 ] && grep -q "(Q-01 still provisional: the lead's, or given on an owner's behalf)" <<<"$out" \
  && ok "G21 an answer on an owner's behalf by someone else needs 'not yet the client's'" || ko "G21 proxy answer: exit $code: $out"
python3 -I - "$fx/ok-stage3.yml" "$T/acc-list.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["acceptance"] = {"state": ["accepted"]}
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY2
g21 "$T/sum-ok.md" "$T/acc-list.yml"
[ $code -eq 1 ] && grep -q "G21 .*the state a word" <<<"$out" && ! grep -q "G21 ok" <<<"$out" \
  && ok "G21 a state that is not a word is a finding, not a crash" || ko "G21 acc list: exit $code: $out"
summ "1–2" draft "not yet the client's" "not yet technically complete" sum-proxy.md
g21 "$T/sum-proxy.md" "$T/who-proxy.yml"
[ $code -eq 0 ] && ok "G21 'not yet the client's' holds with an answer on an owner's behalf" || ko "G21 proxy not yet: exit $code: $out"
summ "1–2" draft "the clients, mostly" "not yet technically complete" sum-tx.md
g21 "$T/sum-tx.md" "$fx/ok-stage3.yml"
grep -q "G21 Targets and verdicts reads 'the clients, mostly'; it reads one of" <<<"$out" && ok "G21 targets text is one of two values" || ko "G21 targets text: $out"
# a known lead answer wins over an answer with no actor; an unknown actor alone leaves 'the client's' unconfirmed
python3 -I - "$T/who-lead.yml" "$T/mixed.yml" "$fx/ok-stage3.yml" "$T/unknown.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["questions"].append({"id": "Q-03", "question": "x", "to": "owner", "blocks": [4], "answer_ref": "D-08"})
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
d = yaml.safe_load(open(sys.argv[3]))
del d["questions"][0]["answered_by"]
yaml.safe_dump(d, open(sys.argv[4], "w"), sort_keys=False)
PY2
g21 "$T/sum-ok.md" "$T/mixed.yml"
grep -q "it reads 'not yet the client's' (Q-01 still provisional: the lead's, or given on an owner's behalf)" <<<"$out" && ok "G21 a known lead answer is not hidden by an unknown actor" || ko "G21 mixed: $out"
g21 "$T/sum-ok.md" "$T/unknown.yml"
[ $code -eq 1 ] && grep -q "Q-01 has no recorded actor" <<<"$out" && ok "G21 an unknown actor does not confirm 'the client's'" || ko "G21 unknown: exit $code: $out"
summ "1–2" draft "not yet the client's" "not yet technically complete" sum-notyet.md
g21 "$T/sum-notyet.md" "$T/unknown.yml"
[ $code -eq 0 ] && ok "G21 'not yet the client's' holds with an unknown actor" || ko "G21 unknown not yet: $out"
printf '| ID | Decision | Decided by |\n|---|---|---|\n| D-06 | Journeys | product owner |\n' > "$T/dec.md"
g21 "$T/sum-ok.md" "$T/unknown.yml" --decisions "$T/dec.md"
[ $code -eq 0 ] && ok "G21 the decision register supplies the actor" || ko "G21 decisions: exit $code: $out"
summ "1–2" draft "the client's" "accepted" sum-acc.md
g21 "$T/sum-acc.md" "$fx/ok-stage3.yml"
[ $code -eq 1 ] && grep -q "G21 Acceptance reads 'accepted'; acceptance.state says 'not yet technically complete'" <<<"$out" \
  && ok "G21 acceptance line against the state" || ko "G21 acceptance: exit $code: $out"
g21 "$T/sum-ok.md" "$T/acc-access.yml"
grep -q "acceptance.state 'access_granted' is not a state" <<<"$out" && ok "G21 an unknown acceptance state is reported" || ko "G21 bad state: $out"
summ "[1–N]" draft "the client's | not yet the client's" "not yet technically complete" sum-tpl.md
g21 "$T/sum-tpl.md" "$fx/ok-stage3.yml"
[ $code -eq 1 ] && [ "$(grep -c ' G21 .*is not a value' <<<"$out")" -eq 2 ] \
  && ok "G21 template values are not values" || ko "G21 template: exit $code: $out"
printf '# Summary\n\nStages accepted: 1–2\n\n## 1. Answer\n' > "$T/sum-old.md"
g21 "$T/sum-old.md" "$fx/ok-stage3.yml"
[ $code -eq 1 ] && [ "$(grep -c "G21 the header has no" <<<"$out")" -eq 3 ] \
  && ok "G21 a summary from an older template names the three missing lines" || ko "G21 old: exit $code: $out"
{ printf '<!-- Stages accepted: 1–2 -->\n'; cat "$T/sum-ok.md"; } | sed 's/Stages accepted: 1–2 ·/Stages accepted: 1 ·/' > "$T/sum-hidden.md"
g21 "$T/sum-hidden.md" "$fx/ok-stage3.yml"
grep -q "Stages accepted reads '1'" <<<"$out" && ok "G21 a value in a comment is not read" || ko "G21 hidden: $out"
sed 's/^Acceptance: .*/&\nAcceptance: accepted/' "$T/sum-ok.md" > "$T/sum-dup.md"
g21 "$T/sum-dup.md" "$fx/ok-stage3.yml"
grep -q "the header has 'Acceptance:' 2 times" <<<"$out" && ok "G21 a line twice is an error" || ko "G21 dup: $out"
# document status: draft until accepted; at accepted, acceptance's by, date and ref
summ "1–2" "accepted by S, sponsor on 2026-01-20 (D-30)" "the client's" "not yet technically complete" sum-docacc.md
g21 "$T/sum-docacc.md" "$fx/ok-stage3.yml"
grep -q "Document status reads 'accepted by S, sponsor on 2026-01-20 (D-30)'; it reads 'draft' until" <<<"$out" \
  && ok "G21 document status accepted before acceptance" || ko "G21 doc accepted early: $out"
summ "1–2" "garbage" "the client's" "not yet technically complete" sum-docx.md
g21 "$T/sum-docx.md" "$fx/ok-stage3.yml"
grep -q "Document status reads 'garbage'" <<<"$out" && ok "G21 document status is draft, not any text" || ko "G21 doc garbage: $out"
summ "1–6" "accepted by Sam Lee, sponsor on 2026-03-01 (D-40)" "the client's" "accepted" sum-final.md
run "$tool" lint "$T/acc-accepted.yml"; lc=$code
g21 "$T/sum-final.md" "$T/acc-accepted.yml"
[ $lc -eq 0 ] && [ $code -eq 0 ] && ok "G21 a valid accepted engagement and its summary pass" || ko "G21 final: lint $lc, exit $code: $out"
summ "1–6" "accepted by Sam Lee, product owner on 2026-03-02 (D-41)" "the client's" "accepted" sum-wrong.md
g21 "$T/sum-wrong.md" "$T/acc-accepted.yml"
grep -q "acceptance has by 'sponsor', on 2026-03-01, decision_ref D-40" <<<"$out" \
  && ok "G21 document status names acceptance's by, date and ref" || ko "G21 doc metadata: $out"
summ "1–6" draft "the client's" "accepted" sum-draft6.md
g21 "$T/sum-draft6.md" "$T/acc-accepted.yml"
grep -q "Document status reads 'draft'; at accepted it reads" <<<"$out" && ok "G21 draft after acceptance" || ko "G21 draft6: $out"
# pending marks
summ "1–2" draft "the client's" "not yet technically complete" sum-pend.md
printf '\n## 3. Gap\n\n<!-- pending: stage 2 -->\n\n## 4. Findings\n\n<!-- pending: stages 3–6 -->\n\n```\n<!-- pending: stage 1 -->\n```\n' >> "$T/sum-pend.md"
g21 "$T/sum-pend.md" "$fx/ok-stage3.yml"
[ $code -eq 1 ] && [ "$(grep -c 'G21 ' <<<"$out")" -eq 1 ] && grep -q "G21 line 14: a section is pending on stage 2, which is confirmed" <<<"$out" \
  && ok "G21 a pending mark on a confirmed stage; a later one passes; code is not read" || ko "G21 pending: exit $code: $out"
for m in "stage 99" "stages 6–3" "stage 6 because item 42 is open" "SRE stage 4"; do
  summ "1–2" draft "the client's" "not yet technically complete" sum-pm.md; printf '\n## 3. Gap\n\n<!-- pending: %s -->\n' "$m" >> "$T/sum-pm.md"
  g21 "$T/sum-pm.md" "$fx/ok-stage3.yml"
  [ $code -eq 1 ] || ko "G21 pending '$m' passed: $out"
done; ok "G21 a pending mark is stage N or stages N–M, 1 to 6, upwards, of this engagement"
# from ready_for_delivery: no comment, no placeholder; links, ids, checkboxes, code pass
python3 -I - "$T/acc-accepted.yml" "$T/acc-ready.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["acceptance"] = {"state": "ready_for_delivery", "on": "2026-03-01", "by": "lead", "decision_ref": "D-41"}
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY2
summ "1–6" draft "the client's" "ready for delivery" sum-clean.md
printf '\n## 8. Decision requested\n\nSee [the roadmap](roadmap.md), [E-101] and [D-12, D-14].\n\n- [ ] file W-01\n- [x] agree\n\nUse `[name]` and:\n\n```\n<!-- an example -->\n[Owner]\n```\n' >> "$T/sum-clean.md"
g21 "$T/sum-clean.md" "$T/acc-ready.yml"
[ $code -eq 0 ] && ok "G21 at ready_for_delivery: links, ids, checkboxes and code pass" || ko "G21 clean: exit $code: $out"
summ "1–6" draft "the client's" "ready for delivery" sum-ready.md
printf '\n<!-- written after stage 1 -->\n\n## 8. Decision requested\n\n[The decision, its options and\nthe deadline.] Owner: [Owner]. [TBD]\n' >> "$T/sum-ready.md"
g21 "$T/sum-ready.md" "$T/acc-ready.yml"
[ "$(grep -c 'G21 ' <<<"$out")" -eq 4 ] && grep -q "G21 line 12: a comment or pending mark is left at ready_for_delivery" <<<"$out" \
  && grep -q "G21 line 16: '\[The decision, its options and the deadline.\]' is a placeholder" <<<"$out" \
  && grep -q "'\[Owner\]' is a placeholder" <<<"$out" && grep -q "'\[TBD\]' is a placeholder" <<<"$out" \
  && ok "G21 at ready_for_delivery: comments and placeholders, multiline and one word" || ko "G21 ready body: exit $code: $out"
g21 "$T/sum-ready.md" "$fx/ok-stage3.yml"
! grep -q "is left at\|is a placeholder" <<<"$out" && ok "G21 a draft may keep its comments" || ko "G21 draft body: $out"
# combined: read against both files; targets across both; stages and pending marks per type
python3 -I - "$fx/ok-stage3.yml" "$T/c-obs.yml" "$T/c-sre.yml" "$T/c-sre-lead.yml" "$T/c-obs-lead.yml" <<'PY2'
import copy, sys, yaml
b = yaml.safe_load(open(sys.argv[1])); b["scope"]["combined"] = True
o = copy.deepcopy(b); yaml.safe_dump(o, open(sys.argv[2], "w"), sort_keys=False)
s = copy.deepcopy(b); s["assessment"] = "sre"
for st in s["stages"][2:4]:
    st.update(status="confirmed", confirmed_by="lead", confirmed_on="2026-01-25", decision_ref="D-09", reviews=[])
yaml.safe_dump(s, open(sys.argv[3], "w"), sort_keys=False)
for src, dst in ((s, sys.argv[4]), (o, sys.argv[5])):
    d = copy.deepcopy(src); d["scope"]["lead"] = "Alex Doe"; d["questions"][0]["answered_by"] = "engagement lead"
    yaml.safe_dump(d, open(dst, "w"), sort_keys=False)
PY2
summ "observability 1–2, SRE 1–4" draft "the client's" "not yet technically complete" sum-c.md
g21 "$T/sum-c.md" "$T/c-obs.yml" "$T/c-sre.yml"
[ $code -eq 0 ] && ok "G21 combined: one summary, both files" || ko "G21 combined: exit $code: $out"
g21 "$T/sum-c.md" "$T/c-sre.yml"
grep -q "read against both state files" <<<"$out" && ok "G21 combined: one file is not enough" || ko "G21 combined one: $out"
summ "observability 1–2, SRE 1–4" draft "not yet the client's" "not yet technically complete" sum-cn.md
for pair in "c-obs c-sre the" "c-obs-lead c-sre not" "c-obs c-sre-lead not" "c-obs-lead c-sre-lead not"; do
  set -- $pair; f="$T/sum-c.md"; [ "$3" = not ] && f="$T/sum-cn.md"
  g21 "$f" "$T/$1.yml" "$T/$2.yml"; [ $code -eq 0 ] || ko "G21 combined targets $pair: $out"
  o="$T/sum-cn.md"; [ "$3" = not ] && o="$T/sum-c.md"
  g21 "$o" "$T/$1.yml" "$T/$2.yml"; [ $code -eq 1 ] || ko "G21 combined targets $pair (other value) passed"
done; ok "G21 combined targets: 'not yet the client's' while either type has a lead answer"
summ "1–4" draft "the client's" "not yet technically complete" sum-c1.md
g21 "$T/sum-c1.md" "$T/c-obs.yml" "$T/c-sre.yml"
grep -q "a combined engagement writes 'observability 1–N, SRE 1–M'" <<<"$out" && ok "G21 combined stages name both types" || ko "G21 combined stages: $out"
cp "$T/sum-c.md" "$T/sum-cp.md"; printf '\n## 3. Gap\n\n<!-- pending: SRE stage 4 -->\n\n<!-- pending: observability stage 3 -->\n\n<!-- pending: stage 5 -->\n' >> "$T/sum-cp.md"
g21 "$T/sum-cp.md" "$T/c-obs.yml" "$T/c-sre.yml"
[ "$(grep -c 'G21 ' <<<"$out")" -eq 2 ] && grep -q "pending on sre stage 4, which is confirmed" <<<"$out" \
  && grep -q "names observability or SRE" <<<"$out" && ok "G21 combined pending marks are read against their own type" || ko "G21 combined pending: $out"
# a code fence closes on a longer fence of the same character; what follows is read
for f in '```' '~~~'; do
  summ "1–6" draft "the client's" "ready for delivery" sum-fence.md
  printf '\n%s\nan example [name]\n%s%s\n\n## 8. Decision requested\n\n[Owner]\n\n<!-- pending: stage 2 -->\n' "$f" "$f" "${f:0:1}" >> "$T/sum-fence.md"
  g21 "$T/sum-fence.md" "$T/acc-ready.yml"
  grep -q "'\[Owner\]' is a placeholder" <<<"$out" && grep -q "pending on stage 2" <<<"$out" && ! grep -q "\[name\]" <<<"$out" \
    || ko "G21 fence $f: $out"
done; ok "G21 a longer closing fence ends the code block; the placeholder and mark after it are read"
printf '    Stages accepted: 1–2\n' > "$T/ind"; { sed -n 1,3p "$T/sum-ok.md" | sed 's/ · Stages accepted: 1–2 ·/ ·/'; cat "$T/ind"; sed -n '4,$p' "$T/sum-ok.md"; } > "$T/sum-indent.md"
g21 "$T/sum-indent.md" "$fx/ok-stage3.yml"
grep -q "the header has no 'Stages accepted:' line" <<<"$out" && ok "G21 a header line indented as code is not read" || ko "G21 indent: $out"
# acceptance identity: a whole name or role, not a part of one
for who in "Sam Lee, assistant to the sponsor" "Sam Lee, not the sponsor" "Sam Lee, former sponsor" "Sponsorship Office, owner"; do
  summ "1–6" "accepted by $who on 2026-03-01 (D-40)" "the client's" "accepted" sum-who.md
  g21 "$T/sum-who.md" "$T/acc-accepted.yml"
  grep -q "acceptance has by 'sponsor'" <<<"$out" || ko "G21 identity '$who' passed: $out"
done; ok "G21 document status names acceptance's by as a whole part, not a substring"
# the state G21 reads must be there: a malformed state is not certified
printf '[]\n' > "$T/bad-root.yml"
python3 -I - "$fx/ok-stage3.yml" "$T" <<'PY2'
import copy, sys, yaml
b = yaml.safe_load(open(sys.argv[1])); T = sys.argv[2]
def out(name, d): yaml.safe_dump(d, open(f"{T}/{name}", "w"), sort_keys=False)
d = copy.deepcopy(b); d["assessment"] = "security"; out("bad-type.yml", d)
d = copy.deepcopy(b); d["stages"][2] = dict(d["stages"][1]); out("bad-dup.yml", d)
d = copy.deepcopy(b); d["acceptance"] = {"on": "2026-03-01"}; out("bad-acc.yml", d)
d = copy.deepcopy(b); d["questions"] = [{"question": "no id"}]; out("bad-q.yml", d)
d = copy.deepcopy(b); d["assessment"] = "sre"; out("bad-sre-alone.yml", d)
PY2
for f in bad-root bad-type bad-dup bad-acc bad-q; do
  g21 "$T/sum-ok.md" "$T/$f.yml"
  [ $code -eq 1 ] && grep -q "the summary cannot be read against it" <<<"$out" && ! grep -q "G21 ok" <<<"$out" || ko "G21 malformed $f: exit $code: $out"
done; ok "G21 a malformed state (root, type, stages, acceptance, questions) is not certified"
g21 "$T/sum-ok.md" "$fx/ok-stage3.yml" "$T/bad-sre-alone.yml"
grep -q "both carry scope.combined: true" <<<"$out" && ok "G21 two types together are declared combined" || ko "G21 undeclared pair: $out"
g21 "$T/missing.md" "$fx/ok-stage3.yml"
[ $code -eq 2 ] && ok "G21 an unreadable summary is exit 2" || ko "G21 unreadable: exit $code: $out"
# combined: a valid spelling with a stale count; a valid accepted combined engagement
summ "observability 1–2, SRE 1–2" draft "the client's" "not yet technically complete" sum-cst.md
g21 "$T/sum-cst.md" "$T/c-obs.yml" "$T/c-sre.yml"
grep -q "Stages accepted reads SRE '1–2', and the SRE state file has stages 1–4 confirmed" <<<"$out" && ok "G21 combined: a stale count per type" || ko "G21 combined stale: $out"
python3 -I - "$T/acc-accepted.yml" "$T/ca-obs.yml" "$T/ca-sre.yml" <<'PY2'
import copy, sys, yaml
o = yaml.safe_load(open(sys.argv[1])); o["scope"]["combined"] = True
o["acceptance"]["other_type_checked"] = "2026-03-01"
yaml.safe_dump(o, open(sys.argv[2], "w"), sort_keys=False)
s = copy.deepcopy(o); s["assessment"] = "sre"; del s["acceptance"]
yaml.safe_dump(s, open(sys.argv[3], "w"), sort_keys=False)
PY2
summ "observability 1–6, SRE 1–6" "accepted by Sam Lee, sponsor on 2026-03-01 (D-40)" "the client's" "accepted" sum-ca.md
g21 "$T/sum-ca.md" "$T/ca-obs.yml" "$T/ca-sre.yml"
[ $code -eq 0 ] && ok "G21 combined: a valid accepted engagement passes, acceptance from the observability file" || ko "G21 combined accepted: exit $code: $out"
sed 's/^Project: Demo/Project: [name]/' "$T/sum-clean.md" > "$T/sum-proj.md"
g21 "$T/sum-proj.md" "$T/acc-ready.yml"
grep -q "'\[name\]' is a placeholder" <<<"$out" && ok "G21 a header placeholder (Project: [name]) at delivery" || ko "G21 project: $out"
# round four: a compound by matches whole; stage status and answer fields are values G21 reads
python3 -I - "$T/acc-accepted.yml" "$T/acc-compound.yml" "$fx/ok-stage3.yml" "$T" <<'PY2'
import copy, sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["acceptance"]["by"] = "Sam Lee, sponsor"
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
b = yaml.safe_load(open(sys.argv[3])); T = sys.argv[4]
d = copy.deepcopy(b); d["stages"][0]["status"] = "conifrmed"; yaml.safe_dump(d, open(f"{T}/bad-status.yml", "w"), sort_keys=False)
d = copy.deepcopy(b); d["questions"][0]["answer_ref"] = ["D-06"]; yaml.safe_dump(d, open(f"{T}/bad-ref.yml", "w"), sort_keys=False)
d = copy.deepcopy(b); d["questions"][0]["answered_by"] = 7; yaml.safe_dump(d, open(f"{T}/bad-by.yml", "w"), sort_keys=False)
PY2
g21 "$T/sum-final.md" "$T/acc-compound.yml"
[ $code -eq 0 ] && ok "G21 a compound acceptance.by matches the same compound" || ko "G21 compound by: exit $code: $out"
summ "1–6" "accepted by Sam Lee, product owner on 2026-03-01 (D-40)" "the client's" "accepted" sum-po.md
g21 "$T/sum-po.md" "$T/acc-compound.yml"
grep -q "acceptance has by 'Sam Lee, sponsor'" <<<"$out" && ok "G21 a compound by does not match another role" || ko "G21 compound other: $out"
summ "none" draft "the client's" "not yet technically complete" sum-none.md
for f in bad-status bad-ref bad-by; do
  g21 "$T/sum-none.md" "$T/$f.yml"
  [ $code -eq 1 ] && grep -q "the summary cannot be read against it" <<<"$out" || ko "G21 $f: exit $code: $out"
done; ok "G21 a stage status or answer field G21 reads must be a valid value"
{ sed -n 1,3p "$T/sum-ok.md" | sed 's/ · Stages accepted: 1–2 ·/ ·/'; printf '\tStages accepted: 1–2\n'; sed -n '4,$p' "$T/sum-ok.md"; } > "$T/sum-tab.md"
g21 "$T/sum-tab.md" "$fx/ok-stage3.yml"
grep -q "the header has no 'Stages accepted:' line" <<<"$out" && ok "G21 a tab-indented header line is not read" || ko "G21 tab: $out"
printf '\xff\xfe# bad\n' > "$T/sum-bin.md"
g21 "$T/sum-bin.md" "$fx/ok-stage3.yml"
[ $code -eq 2 ] && ok "G21 a summary that is not UTF-8 is exit 2" || ko "G21 utf8: exit $code: $out"
# the assessment build: it checks the summary however the manifest names it, and stops unless the check passed
mkdir -p "$T/build"; cp "$fx/ok-stage3.yml" "$T/build/engagement-state.yml"; cp "$T/sum-targets.md" "$T/build/summary.md"
build() { run "$here/../assessment-pdf.sh" --manifest "$T/build/manifest.txt" --project Demo --version abc1234 --out-dir "$T/build/out"; }
for line in 'report summary.md' '  report   summary.md'; do
  printf '%s\n' "$line" > "$T/build/manifest.txt"; build
  [ $code -eq 1 ] && grep -q " G21 " <<<"$out" && grep -q "rewrite it, then build" <<<"$out" && [ ! -d "$T/build/out" ] \
    || ko "build G21 '$line': exit $code: $out"
done; ok "assessment build stops on a stale summary"
mkdir -p "$T/build/sre"
for line in 'report ./summary.md' 'report ././summary.md' 'report sre/../summary.md' 'report /summary.md' 'evidence ./x.md'; do
  printf '%s\n' "$line" > "$T/build/manifest.txt"; build
  [ $code -eq 2 ] && grep -q "write the path plainly" <<<"$out" && [ ! -d "$T/build/out" ] || ko "build path '$line': exit $code: $out"
done; ok "a manifest path is written plainly: no other spelling of the summary passes"
printf 'report summary.md 1\n' > "$T/build/manifest.txt"; build
[ $code -eq 2 ] && grep -q "summary.md is listed whole" <<<"$out" && ok "a summary with selectors is refused" || ko "build sel: exit $code: $out"
printf 'report summary.md\n' > "$T/build/manifest.txt"
printf 'stages: [\n' > "$T/build/engagement-state.yml"; build
[ $code -eq 1 ] && grep -q "could not be checked" <<<"$out" && ok "assessment build stops when the state cannot be read" || ko "build yaml: exit $code: $out"
rm "$T/build/engagement-state.yml"; build
[ $code -eq 1 ] && grep -q "no engagement state is beside the manifest" <<<"$out" && ok "assessment build stops with no state to check against" || ko "build nostate: exit $code: $out"
cp "$fx/ok-stage3.yml" "$T/build/engagement-state.yml"; cp "$T/sum-ok.md" "$T/build/summary.md"
mkdir -p "$T/stub"; for t in pandoc weasyprint pdftotext pdffonts; do printf '#!/bin/sh\necho "$0" >> "%s/reached"\nexit 1\n' "$T" > "$T/stub/$t"; chmod +x "$T/stub/$t"; done
PATH="$T/stub:$PATH" build
[ -s "$T/reached" ] && ! grep -q " G21 " <<<"$out" && ok "assessment build reaches the PDF step with a current summary" || ko "build ok: exit $code: $out"
# unrelated state findings do not stop it; the decision register beside the manifest is found
python3 -I - "$T/unknown.yml" "$T/build/engagement-state.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); del d["scope"]["access_granted_on"]
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY2
cp "$T/dec.md" "$T/build/decisions.md"; rm -f "$T/reached"
run "$tool" lint "$T/build/engagement-state.yml"; lc=$code
PATH="$T/stub:$PATH" build
[ $lc -eq 1 ] && [ -s "$T/reached" ] && ok "assessment build: unrelated lint errors do not stop it, decisions.md supplies the actor" || ko "build dec: lint $lc, exit $code: $out"
rm "$T/build/decisions.md"; rm -f "$T/reached"; PATH="$T/stub:$PATH" build
[ $code -eq 1 ] && grep -q "Q-01 has no recorded actor" <<<"$out" && [ ! -s "$T/reached" ] && ok "assessment build: without the register the actor is unknown" || ko "build nodec: exit $code: $out"
cp "$fx/ok-stage3.yml" "$T/build/engagement-state.yml"
printf '#!/bin/sh
exit 0
' > "$T/stub/python3"; chmod +x "$T/stub/python3"
PATH="$T/stub:$PATH" build
[ $code -eq 1 ] && grep -q "could not be checked (exit 0)" <<<"$out" && [ ! -s "$T/reached" ] \
  && ok "assessment build stops on exit 0 without 'G21 ok'" || ko "build silent ok: exit $code: $out"
rm -f "$T/reached"; printf '#!/bin/sh\nexit 3\n' > "$T/stub/python3"; chmod +x "$T/stub/python3"
PATH="$T/stub:$PATH" build
[ $code -eq 1 ] && grep -q "could not be checked (exit 3)" <<<"$out" && [ ! -s "$T/reached" ] \
  && ok "assessment build stops when the check does not run" || ko "build nopython: exit $code: $out"


# acceptance: the check tools/package.sh runs (G18, both files in a combined engagement)
mkdir -p "$T/acc/sre"
accstate() { python3 -I - "$@" <<'PY2'
import sys, yaml
path, state, kind, extra = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
st = [{"number": n, "status": "confirmed", "confirmed_by": "lead", "confirmed_on": f"2026-02-0{n}",
       "decision_ref": f"D-2{n}", "reviews": []} for n in range(1, 7)]
d = {"scope": {"decision_ref": "D-01", "access_granted_on": "2026-01-05"}, "stages": st,
     "questions": [{"id": "Q-01", "question": "x", "to": "owner", "blocks": [3], "answer_ref": "D-06",
                    "answered_by": "lead" if extra == "provisional" else "product owner"}]}
if extra == "noactor":
    del d["questions"][0]["answered_by"]
if extra == "sreacc":
    d["acceptance"] = {"state": "technically_complete"}
if kind != "-":
    d["scope"]["combined"] = True
if kind == "sre":
    d["assessment"] = "sre"
if state != "none" and kind != "sre":
    d["acceptance"] = {"state": state, "on": "2026-03-01", "decision_ref": "D-40",
                       "by": "lead" if state == "ready_for_delivery" else "Sam Lee, sponsor"}
    if kind == "obs":
        d["acceptance"].update(other_type_checked="2026-03-01", other_type_provisional_checked="2026-03-01")
yaml.safe_dump(d, open(path, "w"), sort_keys=False)
PY2
}
A="$T/acc/engagement-state.yml"; S="$T/acc/sre/engagement-state.yml"
accstate "$A" ready_for_delivery - -; run "$tool" acceptance "$A"
[ $code -eq 0 ] && [ "$out" = "acceptance ok: ready_for_delivery" ] && ok "acceptance: a sound record prints its state" || ko "acc ok: exit $code: $out"
accstate "$A" none - -; run "$tool" acceptance "$A"
[ $code -eq 0 ] && [ "$out" = "acceptance ok: unset" ] && ok "acceptance: no record reads unset" || ko "acc unset: exit $code: $out"
run "$tool" acceptance "$fx/fail-G18.yml"
[ $code -eq 1 ] && grep -q "G18" <<<"$out" && ! grep -q "acceptance ok" <<<"$out" && ok "acceptance: a record that fails G18 exits 1" || ko "acc G18: exit $code: $out"
printf -- '- a list\n' > "$T/acc/list.yml"; run "$tool" acceptance "$T/acc/list.yml"
[ $code -eq 1 ] && grep -q "G18.*not an engagement state" <<<"$out" && ok "acceptance: a file that is not a state exits 1" || ko "acc shape: exit $code: $out"
accstate "$A" validated obs -; run "$tool" acceptance "$A"
[ $code -eq 1 ] && grep -q "gives both state files" <<<"$out" && ok "acceptance: a combined engagement needs the SRE file too" || ko "acc combined one: exit $code: $out"
accstate "$S" none sre provisional; run "$tool" acceptance "$A" "$S"
[ $code -eq 1 ] && grep -q "validated, and sre Q-01 is still provisional" <<<"$out" \
  && ok "acceptance: from validated on, a provisional SRE answer is refused" || ko "acc combined provisional: exit $code: $out"
accstate "$S" none sre -; run "$tool" acceptance "$A" "$S"
[ $code -eq 0 ] && [ "$out" = "acceptance ok: validated" ] && ok "acceptance: a combined engagement with both files sound" || ko "acc combined ok: exit $code: $out"
accstate "$S" none sre sreacc; run "$tool" acceptance "$A" "$S"
[ $code -eq 1 ] && grep -q "the SRE file of a combined engagement carries an acceptance record" <<<"$out" \
  && ok "acceptance: an acceptance record on the combined SRE file is refused" || ko "acc sre record: exit $code: $out"
accstate "$S" none sre noactor; run "$tool" acceptance "$A" "$S"
[ $code -eq 1 ] && grep -q "validated, and sre Q-01 has no recorded actor" <<<"$out" \
  && ok "acceptance: from validated on, an answer with no known actor is refused" || ko "acc noactor: exit $code: $out"
printf '| ID | Decision | Decided by |\n|---|---|---|\n| D-06 | x | product owner |\n' > "$T/acc/dec.md"
run "$tool" acceptance "$A" "$S" --decisions "$T/acc/dec.md"
[ $code -eq 0 ] && [ "$out" = "acceptance ok: validated" ] && ok "acceptance: the register supplies the actor" || ko "acc noactor register: exit $code: $out"
accstate "$A" technically_complete - noactor; run "$tool" acceptance "$A"
[ $code -eq 0 ] && [ "$out" = "acceptance ok: technically_complete" ] && ok "acceptance: before validated an unknown actor does not block" || ko "acc noactor tech: exit $code: $out"

# G18: a client's approver given with a name and a role is not the lead; the lead in a compound is
python3 -I - "$T/acc-accepted.yml" "$T/acc-by-ok.yml" "$T/acc-by-lead.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["scope"]["lead"] = "Ada Smith"
d["acceptance"]["by"] = "Sam Lee, sponsor"; yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
d["acceptance"]["by"] = "Ada Smith, architect"; yaml.safe_dump(d, open(sys.argv[3], "w"), sort_keys=False)
PY2
run "$tool" lint "$T/acc-by-ok.yml"
[ $code -eq 0 ] && ! grep -q "G18" <<<"$out" && ok "G18 a named client approver with a role is accepted" || ko "G18 by ok: exit $code: $out"
run "$tool" lint "$T/acc-by-lead.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 by is the lead" <<<"$out" && ok "G18 the lead's name in a compound by is the lead" || ko "G18 by lead: exit $code: $out"

# A compound scope.lead is the lead when the actor is that same whole value
python3 -I - "$T/acc-accepted.yml" "$T" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["scope"]["lead"] = "Ada Smith, principal architect"
q = yaml.safe_load(open(sys.argv[1]))
d["acceptance"]["by"] = "Ada Smith, principal architect"
yaml.safe_dump(d, open(sys.argv[2] + "/acc-by-lead-compound.yml", "w"), sort_keys=False)
d["acceptance"]["state"] = "technically_complete"; d["acceptance"].pop("by")
d["questions"][0]["answered_by"] = "Ada Smith, principal architect"
yaml.safe_dump(d, open(sys.argv[2] + "/who-lead-compound.yml", "w"), sort_keys=False)
PY2
run "$tool" lint "$T/who-lead-compound.yml"
[ $code -eq 0 ] && grep -q "W03 answered by the lead" <<<"$out" && ok "W03 a compound scope.lead matches the same whole actor" || ko "W03 lead compound: exit $code: $out"
run "$tool" lint "$T/acc-by-lead-compound.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 by is the lead" <<<"$out" && ok "G18 a compound scope.lead as by is the lead" || ko "G18 lead compound: exit $code: $out"

# G18: an outstanding answer given on an owner's behalf, by someone who is not the lead, holds
# back every client state; the owner's own answer, or the register's, decides it
python3 -I - "$T/acc-accepted.yml" "$T" <<'PY2'
import sys, yaml
for st, by in (("validated", "product owner"), ("ready_for_delivery", "lead"), ("accepted", "sponsor")):
    d = yaml.safe_load(open(sys.argv[1]))
    d["acceptance"].update(state=st, by=by)
    d["questions"][0]["answered_by"] = "Bo, acting for DevOps"
    yaml.safe_dump(d, open(f"{sys.argv[2]}/proxy-{st}.yml", "w"), sort_keys=False)
    d["questions"][0]["answered_by"] = "DevOps lead engineer, platform owner"
    yaml.safe_dump(d, open(f"{sys.argv[2]}/owner-{st}.yml", "w"), sort_keys=False)
    del d["questions"][0]["answered_by"]
    yaml.safe_dump(d, open(f"{sys.argv[2]}/reg-{st}.yml", "w"), sort_keys=False)
PY2
ref="$(python3 -I -c 'import sys, yaml; print(yaml.safe_load(open(sys.argv[1]))["questions"][0]["answer_ref"])' "$T/acc-accepted.yml")"
printf '| ID | Decision | Decided by |\n|---|---|---|\n| %s | x | Bo, acting for DevOps |\n' "$ref" > "$T/dec-proxy.md"
printf '| ID | Decision | Decided by |\n|---|---|---|\n| %s | x | platform owner |\n' "$ref" > "$T/dec-owner.md"
for st in validated ready_for_delivery accepted; do
  run "$tool" lint "$T/proxy-$st.yml"
  [ $code -eq 1 ] && grep -q "W03 answered on an owner's behalf" <<<"$out" && grep -q "G18.*still the lead's, or given on an owner's behalf" <<<"$out" \
    || ko "G18 proxy $st: exit $code: $out"
  run "$tool" lint "$T/reg-$st.yml" --decisions "$T/dec-proxy.md"
  [ $code -eq 1 ] && grep -q "G18.*given on an owner's behalf" <<<"$out" || ko "G18 proxy register $st: exit $code: $out"
  run "$tool" lint "$T/owner-$st.yml"
  [ $code -eq 0 ] && ! grep -q "G18" <<<"$out" || ko "G18 owner $st: exit $code: $out"
  run "$tool" lint "$T/reg-$st.yml" --decisions "$T/dec-owner.md"
  [ $code -eq 0 ] && ! grep -q "G18" <<<"$out" || ko "G18 owner register $st: exit $code: $out"
done; ok "G18 an outstanding answer on an owner's behalf holds back validated, ready_for_delivery and accepted, directly and from the register"
exit $fail
