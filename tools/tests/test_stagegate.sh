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
# Free text in a current answered_by (G17) or in acceptance.by (G18) is an error since 0.23.0
# (warning W09 until 0.22.0), and is still read from its wording, as Decided by from the register
# and a settled superseded answer are. A test of that wording runs, then ft: ft requires the
# free-text error and exit 1, drops the error, and sets code 0 when no other error is left.
FT=' (G17 answered_by|G18 by) is free text '
ft() {
  if [ $code -ne 1 ] || ! grep -qE "$FT" <<<"$out"; then out="free text not refused with exit 1 (exit $code): $out"; code=99; return 0; fi
  out="$(grep -vE "$FT" <<<"$out" || true)"
  ! grep -qE ': G[0-9]{2} ' <<<"$out" && ! grep -q ' blocked: ' <<<"$out" && code=0
  return 0
}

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
lead["questions"][0]["answered_by"] = {"name": "engagement lead", "role": "lead"}
dump("who-lead-structured.yml", lead)
proxy = yaml.safe_load(open(sys.argv[1]))
proxy["questions"][0].update(answered_by={"name": "Bo", "role": "delegate"}, on_behalf_of="DevOps")
dump("who-proxy-structured.yml", proxy)
role = yaml.safe_load(open(sys.argv[1]))
role["questions"][0]["answered_by"] = "Engagement Lead"
dump("who-role.yml", role)
named = yaml.safe_load(open(sys.argv[1]))
named["scope"]["lead"] = "Ada"
named["questions"][0]["answered_by"] = "Ada"
dump("who-name.yml", named)
blank = yaml.safe_load(open(sys.argv[1]))
blank["scope"]["lead"] = "[name]"
blank["questions"][0]["answered_by"] = {"name": "product owner", "role": "owner"}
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
run "$tool" lint "$T/who-lead.yml"; ft
[ $code -eq 0 ] && grep -q "question Q-01: W03 answered by the lead, acting as owner" <<<"$out" \
  && ok "W03 the lead answered (free text): G17 for the form, W03 for the wording" || ko "W03 lead answered: exit $code: $out"
run "$tool" check "$T/who-lead.yml" 3
[ $code -eq 1 ] && grep -q "stage 3 blocked: the state file has errors" <<<"$out" && grep -q "question Q-01: G17 answered_by is free text ('lead')" <<<"$out" \
  && ok "check: a free-text answered_by is an error and blocks the gate (W09 until 0.22.0)" || ko "check free text: exit $code: $out"
run "$tool" check "$T/who-lead-structured.yml" 3
[ $code -eq 0 ] && grep -q "stage 3 (Gap) may start" <<<"$out" && grep -q "W03" <<<"$out" \
  && ok "W03 does not shut the gate" || ko "W03 gate: exit $code: $out"
run "$tool" lint "$T/who-role.yml"; ft
[ $code -eq 0 ] && grep -q "W03" <<<"$out" && ok "W03 role 'Engagement Lead' is the lead" || ko "W03 role: exit $code: $out"
run "$tool" lint "$T/who-name.yml"; ft
[ $code -eq 0 ] && grep -q "question Q-01: W03" <<<"$out" && ok "W03 answered_by matches scope.lead" || ko "W03 name: exit $code: $out"
run "$tool" lint "$T/who-unfilled-lead.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "an unfilled scope.lead matches nobody" || ko "unfilled lead: exit $code: $out"
run "$tool" lint "$T/who-placeholder.yml"
[ $code -eq 1 ] && grep -q "question Q-01: G17 answered_by is still a template placeholder" <<<"$out" \
  && ok "G17 a placeholder is not who answered" || ko "placeholder answered_by: exit $code: $out"
run "$tool" lint "$T/who-name-unscoped.yml"; ft
[ $code -eq 0 ] && ! grep -q "W03" <<<"$out" \
  && ok "a personal name without scope.lead is not treated as the lead" || ko "unscoped name: exit $code: $out"
for v in who-compound who-compound-named; do
  run "$tool" lint "$T/$v.yml"; ft
  [ $code -eq 0 ] && grep -q "question Q-01: W03 answered by the lead" <<<"$out" \
    && ok "W03 $v: the lead's role or name as one comma part, no proxy wording" || ko "W03 $v: exit $code: $out"
done
run "$tool" lint "$T/who-proxy.yml"; ft
[ $code -eq 0 ] && grep -q "question Q-01: W03 answered on an owner's behalf" <<<"$out" \
  && ok "W03 an answer for someone else is provisional, and its actor is not called the lead" || ko "W03 proxy: exit $code: $out"
for v in who-other-role who-not-proxy who-part-name; do
  run "$tool" lint "$T/$v.yml"; ft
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
d["questions"][0]["answered_by"] = {"name": "product owner", "role": "owner"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$M/state.yml" --since HEAD --decisions "$M/decisions.md"
[ $code -eq 0 ] && ok "migration: first answered_by, {name, role}, matches Decided by, same answer_ref" \
  || ko "migration match: exit $code: $out"
python3 - "$M/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["questions"][0]["answered_by"] = {"name": "lead", "role": "lead"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$M/state.yml" --since HEAD --decisions "$M/decisions.md"
[ $code -eq 1 ] && grep -q "does not match Decided by" <<<"$out" \
  && ok "migration rejects an actor the register does not name" || ko "migration mismatch: exit $code: $out"
python3 - "$M/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["questions"][0]["answered_by"] = {"name": "product owner", "role": "owner"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
git -C "$M" add state.yml
git -C "$M" -c user.name=t -c user.email=t@t commit -q -m migrated
python3 - "$M/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["questions"][0]["answered_by"] = {"name": "sponsor", "role": "owner"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$M/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "answered_by rewritten since HEAD while answer_ref is D-06" <<<"$out" \
  && ok "G12 answered_by cannot change while answer_ref stays" || ko "G12 actor rewrite: exit $code: $out"
python3 - "$M/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["questions"][0]["answer_ref"] = "D-31"
d["questions"][0]["answered_by"] = {"name": "sponsor", "role": "owner"}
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
        q.setdefault("answered_by", {"name": "product owner", "role": "owner"})
    return doc
done = confirm_all(copy.deepcopy(base))
dump("acc-unset.yml", done)
tech = copy.deepcopy(done)
tech["acceptance"] = {"state": "technically_complete"}
dump("acc-tech.yml", tech)
ok = copy.deepcopy(done)
ok["acceptance"] = {"state": "accepted", "on": "2026-03-01", "by": {"name": "Sam Lee", "role": "owner"}, "decision_ref": "D-40"}
dump("acc-accepted.yml", ok)
legacy = copy.deepcopy(ok)
legacy["acceptance"]["by"] = {"name": "sponsor", "role": "owner"}
dump("acc-legacy.yml", legacy)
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
        q.setdefault("answered_by", {"name": "product owner", "role": "owner"})
    return doc
prov = confirm_all(copy.deepcopy(base))
prov["stages"][0]["acting_as_owner"] = True
prov["questions"][0]["answered_by"] = {"name": "lead", "role": "lead"}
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
obs["acceptance"] = {"state": "accepted", "on": "2026-03-01", "by": {"name": "sponsor", "role": "owner"}, "decision_ref": "D-40"}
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
d["questions"][0]["answered_by"] = {"name": "lead", "role": "lead"}
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY
git -C "$H" add state.yml
git -C "$H" -c user.name=t -c user.email=t@t commit -q -m unset
python3 - "$H/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"] = {"state": "accepted", "on": "2026-03-01", "by": {"name": "sponsor", "role": "owner"}, "decision_ref": "D-40"}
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
d["questions"][0]["answered_by"] = {"name": "product owner", "role": "owner"}
d["acceptance"] = {"state": "validated", "on": "2026-02-20", "by": {"name": "product owner", "role": "owner"}, "decision_ref": "D-40"}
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
d["acceptance"] = {"state": "ready_for_delivery", "on": "2026-02-28", "by": {"name": "sponsor", "role": "owner"}, "decision_ref": "D-41"}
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
d["acceptance"] = {"state": "validated", "on": "2026-02-20", "by": {"name": "someone else", "role": "owner"}, "decision_ref": "D-40"}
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
    q["answered_by"] = {"name": "product owner", "role": "owner"}
d["acceptance"] = {"state": "ready_for_delivery", "on": "2026-02-28", "by": {"name": "product owner", "role": "owner"}, "decision_ref": "D-41"}
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY
R2="$T/fwd"; mkdir -p "$R2"; git -C "$R2" init -q
cp "$T/forward.yml" "$R2/state.yml"
git -C "$R2" add state.yml
git -C "$R2" -c user.name=t -c user.email=t@t commit -q -m ready
python3 - "$R2/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"] = {"state": "accepted", "on": "2026-03-02", "by": {"name": "sponsor", "role": "owner"}, "decision_ref": "D-41"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$R2/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "needs a new decision ref" <<<"$out" \
  && ok "accepted does not reuse the previous decision ref" || ko "accepted same ref: exit $code: $out"
python3 - "$R2/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"]["decision_ref"] = "D-42"
d["acceptance"]["by"] = {"name": "lead", "role": "lead"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$R2/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "by is the lead" <<<"$out" && ok "the lead does not authorize accepted" \
  || ko "accepted by lead: exit $code: $out"
python3 - "$R2/state.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p))
d["acceptance"] = {"state": "accepted", "on": "2026-03-02", "by": {"name": "sponsor", "role": "owner"}, "decision_ref": "D-42"}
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
d["acceptance"]["by"] = {"name": "someone else", "role": "owner"}
yaml.safe_dump(d, open(p, "w"), sort_keys=False)
PY
run "$tool" lint "$R2/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "on the same decision ref" <<<"$out" \
  && ok "an accepted record does not change approver on the same ref" \
  || ko "accepted same ref new approver: exit $code: $out"
python3 - "$T/forward.yml" "$T/ready-lead.yml" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["acceptance"]["by"] = {"name": "lead", "role": "lead"}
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
g21 "$T/sum-ok.md" "$T/who-lead-structured.yml"
grep -q "G21 Targets and verdicts reads 'the client's'; it reads 'not yet the client's' (Q-01 still provisional: the lead's, or given on an owner's behalf, or free text frozen on a superseded question)" <<<"$out" \
  && ok "G21 the lead's answer needs 'not yet the client's'" || ko "G21 lead answer: exit $code: $out"
g21 "$T/sum-ok.md" "$T/who-proxy-structured.yml"
[ $code -eq 1 ] && grep -q "(Q-01 still provisional: the lead's, or given on an owner's behalf, or free text frozen on a superseded question)" <<<"$out" \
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
g21 "$T/sum-proxy.md" "$T/who-proxy-structured.yml"
[ $code -eq 0 ] && ok "G21 'not yet the client's' holds with an answer on an owner's behalf" || ko "G21 proxy not yet: exit $code: $out"
summ "1–2" draft "the clients, mostly" "not yet technically complete" sum-tx.md
g21 "$T/sum-tx.md" "$fx/ok-stage3.yml"
grep -q "G21 Targets and verdicts reads 'the clients, mostly'; it reads one of" <<<"$out" && ok "G21 targets text is one of two values" || ko "G21 targets text: $out"
# a known lead answer wins over an answer with no actor; an unknown actor alone leaves 'the client's' unconfirmed
python3 -I - "$T/who-lead-structured.yml" "$T/mixed.yml" "$fx/ok-stage3.yml" "$T/unknown.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["questions"].append({"id": "Q-03", "question": "x", "to": "owner", "blocks": [4], "answer_ref": "D-08"})
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
d = yaml.safe_load(open(sys.argv[3]))
del d["questions"][0]["answered_by"]
yaml.safe_dump(d, open(sys.argv[4], "w"), sort_keys=False)
PY2
g21 "$T/sum-ok.md" "$T/mixed.yml"
grep -q "it reads 'not yet the client's' (Q-01 still provisional: the lead's, or given on an owner's behalf, or free text frozen on a superseded question)" <<<"$out" && ok "G21 a known lead answer is not hidden by an unknown actor" || ko "G21 mixed: $out"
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
g21 "$T/sum-wrong.md" "$T/acc-legacy.yml"
grep -q "acceptance has by.name 'sponsor', on 2026-03-01, decision_ref D-40" <<<"$out" \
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
d["acceptance"] = {"state": "ready_for_delivery", "on": "2026-03-01", "by": {"name": "lead", "role": "lead"}, "decision_ref": "D-41"}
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
    d = copy.deepcopy(src); d["scope"]["lead"] = "Alex Doe"; d["questions"][0]["answered_by"] = {"name": "Alex Doe", "role": "lead"}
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
  g21 "$T/sum-who.md" "$T/acc-legacy.yml"
  grep -q "acceptance has by.name 'sponsor'" <<<"$out" || ko "G21 identity '$who' passed: $out"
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
d = yaml.safe_load(open(sys.argv[1])); d["acceptance"]["by"] = {"name": "Sam Lee, sponsor", "role": "owner"}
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
grep -q "acceptance has by.name 'Sam Lee, sponsor'" <<<"$out" && ok "G21 a compound by does not match another role" || ko "G21 compound other: $out"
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
                    "answered_by": {"name": "lead", "role": "lead"} if extra == "provisional"
                    else {"name": "product owner", "role": "owner"}}]}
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
                       "by": {"name": "lead", "role": "lead"} if state == "ready_for_delivery"
                       else {"name": "Sam Lee, sponsor", "role": "owner"}}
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
run "$tool" lint "$T/acc-by-ok.yml"; ft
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
run "$tool" lint "$T/who-lead-compound.yml"; ft
[ $code -eq 0 ] && grep -q "W03 answered by the lead" <<<"$out" && ok "W03 a compound scope.lead matches the same whole actor" || ko "W03 lead compound: exit $code: $out"
run "$tool" lint "$T/acc-by-lead-compound.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 by is the lead" <<<"$out" && ok "G18 a compound scope.lead as by is the lead" || ko "G18 lead compound: exit $code: $out"

# G18: an outstanding answer given on an owner's behalf, by someone who is not the lead, holds
# back every client state; the owner's own answer, or the register's, decides it
python3 -I - "$T/acc-accepted.yml" "$T" <<'PY2'
import sys, yaml
for st, by in (("validated", {"name": "product owner", "role": "owner"}),
               ("ready_for_delivery", {"name": "engagement lead", "role": "lead"}),
               ("accepted", {"name": "sponsor", "role": "owner"})):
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
  run "$tool" lint "$T/proxy-$st.yml"; ft
  [ $code -eq 1 ] && grep -q "W03 answered on an owner's behalf" <<<"$out" && grep -q "G18.*still the lead's, or given on an owner's behalf" <<<"$out" \
    || ko "G18 proxy $st: exit $code: $out"
  run "$tool" lint "$T/reg-$st.yml" --decisions "$T/dec-proxy.md"
  [ $code -eq 1 ] && grep -q "G18.*given on an owner's behalf" <<<"$out" || ko "G18 proxy register $st: exit $code: $out"
  run "$tool" lint "$T/owner-$st.yml"; ft
  [ $code -eq 0 ] && ! grep -q "G18" <<<"$out" || ko "G18 owner $st: exit $code: $out"
  run "$tool" lint "$T/reg-$st.yml" --decisions "$T/dec-owner.md"
  [ $code -eq 0 ] && ! grep -q "G18" <<<"$out" || ko "G18 owner register $st: exit $code: $out"
done; ok "G18 an outstanding answer on an owner's behalf holds back validated, ready_for_delivery and accepted, directly and from the register"
# Who answered, and on whose behalf. Free text: "Name (lead)" is the lead; "on behalf of",
# "delegated by", "authorized by" are proxies; wording that may be a proxy warns (W08). The
# structured form answered_by: {name, role: owner|lead|delegate} with on_behalf_of is read from
# its fields; a proxy or the lead is provisional exactly as acting as owner is.
python3 -I - "$fx/ok-stage3.yml" "$T/acc-accepted.yml" "$T" <<'PY2'
import sys, yaml
src, acc, T = sys.argv[1], sys.argv[2], sys.argv[3]
cases = {
    # name: (scope.lead, answered_by, on_behalf_of)
    "fx-lead-paren": ("Ada Smith", "Ada Smith (lead)", None),
    "fx-lead-paren-unscoped": (None, "Ada Smith (lead)", None),
    "fx-lead-paren-role": (None, "Ada Smith (engagement lead)", None),
    "fx-behalf": (None, "Bo, on behalf of the sponsor", None),
    "fx-delegated": (None, "Bo, delegated by CTO", None),
    "fx-authorized": (None, "Bo, authorized by sponsor", None),
    "fx-authorised": (None, "Bo (authorised by the sponsor)", None),
    "fx-text-obo": (None, "Bo", "sponsor"),
    "fx-hint": (None, "product owner for payments", None),
    "fx-not-behalf": (None, "Bo, not on behalf of anyone", None),
    "st-owner": ("Ada Smith", {"name": "Dana Lee", "role": "owner"}, None),
    "st-lead": ("Ada Smith", {"name": "Ada Smith", "role": "lead"}, None),
    "st-lead-role": (None, {"name": "engagement lead", "role": "lead"}, None),
    "st-delegate": ("Ada Smith", {"name": "Bo", "role": "delegate"}, "sponsor"),
    "st-owner-obo": ("Ada Smith", {"name": "Dana Lee", "role": "owner"}, "sponsor"),
    "bad-delegate-no-obo": (None, {"name": "Bo", "role": "delegate"}, None),
    "bad-role": (None, {"name": "Bo", "role": "sponsor"}, None),
    "bad-no-name": (None, {"role": "owner"}, None),
    "bad-placeholder-name": (None, {"name": "[name]", "role": "owner"}, None),
    "bad-extra-key": (None, {"name": "Bo", "role": "owner", "for": "sponsor"}, None),
    "bad-owner-is-lead": ("Ada Smith", {"name": "Ada Smith", "role": "owner"}, None),
    "bad-owner-lead-role": (None, {"name": "Ada Smith (lead)", "role": "owner"}, None),
    "bad-lead-not-lead": ("Ada Smith", {"name": "Bo", "role": "lead"}, None),
    "bad-obo-self": (None, {"name": "Bo", "role": "delegate"}, "bo"),
    "bad-obo-placeholder": (None, {"name": "Bo", "role": "delegate"}, "[owner role]"),
    "bad-owner-proxy-name": (None, {"name": "Bo, acting for the sponsor", "role": "owner"}, None),
    "bad-type": (None, ["Bo"], None),
}
for name, (lead, by, obo) in cases.items():
    for base, tag in ((src, ""), (acc, "acc-")):
        d = yaml.safe_load(open(base))
        if lead:
            d["scope"]["lead"] = lead
        q = d["questions"][0]
        q["answered_by"] = by
        if obo is not None:
            q["on_behalf_of"] = obo
        if tag:
            d["acceptance"].update(state="validated", by={"name": "Dana Lee", "role": "owner"})
        yaml.safe_dump(d, open(f"{T}/{tag}{name}.yml", "w"), sort_keys=False)
d = yaml.safe_load(open(src)); d["questions"][1]["on_behalf_of"] = "sponsor"
yaml.safe_dump(d, open(f"{T}/bad-obo-open.yml", "w"), sort_keys=False)
d = yaml.safe_load(open(src)); del d["questions"][0]["answered_by"]; d["questions"][0]["on_behalf_of"] = "sponsor"
yaml.safe_dump(d, open(f"{T}/reg-obo.yml", "w"), sort_keys=False)
d = yaml.safe_load(open(acc)); d["acceptance"].update(state="validated", by={"name": "Dana Lee", "role": "owner"})
del d["questions"][0]["answered_by"]
yaml.safe_dump(d, open(f"{T}/acc-reg-lead.yml", "w"), sort_keys=False)
PY2
for v in fx-lead-paren fx-lead-paren-unscoped fx-lead-paren-role; do
  run "$tool" lint "$T/$v.yml"; ft
  [ $code -eq 0 ] && grep -q "question Q-01: W03 answered by the lead" <<<"$out" && grep -q "question Q-01: W08 " <<<"$out" \
    && ok "W03 free text $v: a lead role in brackets is the lead, and W08 points to the structured form" || ko "W03 $v: exit $code: $out"
done
for v in fx-behalf fx-delegated fx-authorized fx-authorised; do
  run "$tool" lint "$T/$v.yml"; ft
  [ $code -eq 0 ] && grep -q "question Q-01: W03 answered on an owner's behalf" <<<"$out" && grep -q "question Q-01: W08 " <<<"$out" \
    && ok "W03 free text $v is a proxy, and W08 points to the structured form" || ko "W03 $v: exit $code: $out"
done
run "$tool" lint "$T/fx-text-obo.yml"; ft
[ $code -eq 0 ] && grep -q "question Q-01: W03 answered on an owner's behalf" <<<"$out" && ! grep -q "W08" <<<"$out" \
  && ok "W03 on_behalf_of beside a free-text actor is a proxy" || ko "text obo: exit $code: $out"
for v in fx-hint fx-not-behalf; do
  run "$tool" lint "$T/$v.yml"; ft
  [ $code -eq 0 ] && grep -q "question Q-01: W08 ambiguous authority: answered_by is free text" <<<"$out" && ! grep -q "W03" <<<"$out" \
    && ok "W08 $v: wording that may be a proxy warns, and is not read as one" || ko "W08 $v: exit $code: $out"
done
run "$tool" lint "$T/st-owner.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "structured: the owner's own answer lints clean" || ko "st owner: exit $code: $out"
for v in st-lead st-lead-role; do
  run "$tool" lint "$T/$v.yml"
  [ $code -eq 0 ] && grep -q "question Q-01: W03 answered by the lead" <<<"$out" && ! grep -q "W08" <<<"$out" \
    && ok "W03 structured $v: role lead is the lead" || ko "W03 $v: exit $code: $out"
done
for v in st-delegate st-owner-obo; do
  run "$tool" lint "$T/$v.yml"
  [ $code -eq 0 ] && grep -q "question Q-01: W03 answered on an owner's behalf" <<<"$out" \
    && ok "W03 structured $v is a proxy" || ko "W03 $v: exit $code: $out"
done
run "$tool" check "$T/st-delegate.yml" 3
[ $code -eq 0 ] && grep -q "stage 3 (Gap) may start" <<<"$out" && ok "a proxy answer does not shut the gate" || ko "st gate: exit $code: $out"
for v in fx-lead-paren fx-behalf fx-delegated fx-authorized fx-authorised fx-text-obo st-lead st-delegate st-owner-obo; do
  run "$tool" lint "$T/acc-$v.yml"
  [ $code -eq 1 ] && grep -q "acceptance: G18 outstanding provisional answer Q-01" <<<"$out" \
    || ko "G18 validated with $v: exit $code: $out"
done; ok "G18 validated is refused while the answer is the lead's or a proxy, in free text and structured"
for v in st-owner fx-hint; do
  run "$tool" lint "$T/acc-$v.yml"; [ "$v" = st-owner ] || ft
  [ $code -eq 0 ] && ! grep -q "G18" <<<"$out" || ko "G18 validated with $v: exit $code: $out"
done; ok "G18 validated stands on the owner's own answer, structured or with a role 'for' a scope"
summ "1–2" draft "the client's" "not yet technically complete" sum-st-ok.md
g21 "$T/sum-st-ok.md" "$T/st-owner.yml"
[ $code -eq 0 ] && ok "G21 reads a structured owner answer as the client's" || ko "G21 st owner: exit $code: $out"
for v in st-delegate st-lead st-owner-obo; do
  g21 "$T/sum-st-ok.md" "$T/$v.yml"
  [ $code -eq 1 ] && grep -q "(Q-01 still provisional" <<<"$out" || ko "G21 $v: exit $code: $out"
done; ok "G21 a structured or free-text proxy needs 'not yet the client's'"
for c in "bad-delegate-no-obo:answered_by.role is delegate without on_behalf_of" "bad-role:answered_by.role is one of owner, lead, delegate" \
         "bad-no-name:answered_by.name is who answered" "bad-placeholder-name:answered_by.name is who answered" \
         "bad-extra-key:answered_by has name and role only" "bad-owner-is-lead:answered_by.name is the lead and role is owner" \
         "bad-owner-lead-role:answered_by.name is the lead and role is owner" "bad-lead-not-lead:answered_by.role is lead, and 'Bo' is not scope.lead" \
         "bad-obo-self:on_behalf_of names who answered" "bad-obo-placeholder:on_behalf_of names whose answer" \
         "bad-owner-proxy-name:answered_by.name reads as an answer on someone's behalf" "bad-type:answered_by is text or {name, role}" \
         "bad-obo-open:on_behalf_of set while the question is open"; do
  v="${c%%:*}"; msg="${c#*:}"
  run "$tool" lint "$T/$v.yml"
  [ $code -eq 1 ] && grep -qF "G17 $msg" <<<"$out" && ok "G17 $v" || ko "G17 $v: exit $code: $out"
done
printf '| ID | Decision | Decided by |\n|---|---|---|\n| D-06 | x | Bo |\n' > "$T/dec-bo.md"
run "$tool" lint "$T/reg-obo.yml" --decisions "$T/dec-bo.md"
[ $code -eq 0 ] && grep -q "W03 answered on an owner's behalf (Decided by on the register" <<<"$out" \
  && ok "W03 on_behalf_of with Decided by recovered from the register" || ko "reg obo: exit $code: $out"
ref="$(python3 -I -c 'import sys, yaml; print(yaml.safe_load(open(sys.argv[1]))["questions"][0]["answer_ref"])' "$T/acc-reg-lead.yml")"
printf '| ID | Decision | Decided by |\n|---|---|---|\n| %s | x | Ada Smith (lead) |\n' "$ref" > "$T/dec-paren.md"
run "$tool" lint "$T/acc-reg-lead.yml" --decisions "$T/dec-paren.md"
[ $code -eq 1 ] && grep -q "acceptance: G18 outstanding provisional answer" <<<"$out" \
  && ok "G18 Decided by 'Ada Smith (lead)' on the register is the lead" || ko "G18 reg paren: exit $code: $out"

# --since: free text may be restated once as {name, role} within a narrow grammar (exact actor,
# recognised role, exact principal); a structured answer and its on_behalf_of are kept while
# answer_ref stays; each answer is read with its own file's scope. A positive case exits 0 with no
# G12 or G17; a negative one exits 1 with the code named.
W="$T/restate"; mkdir -p "$W"; git -C "$W" init -q; echo "# review" > "$W/r.md"
hist() {  # $1 label, $2 ok | ft | a rule id (on question Q-01) | a grep pattern, $3 old patch, $4 new patch
  # (JSON: scope, q, acc, review_by, drop; null deletes a key), $5 optional --decisions file; base: $HIST_BASE
  python3 -I - "${HIST_BASE:-$fx/ok-stage3.yml}" "$W/state.yml" "$3" <<'PY2'
import json, sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
for s in d["stages"]:
    s["reviews"] = []
patch = json.loads(sys.argv[3])
for k, v in patch.get("scope", {}).items():
    d["scope"][k] = v
for k, v in patch.get("q", {}).items():
    if v is None:
        d["questions"][0].pop(k, None)
    else:
        d["questions"][0][k] = v
for k, v in patch.get("acc", {}).items():
    if v == "<absent>":
        d["acceptance"].pop(k, None)
    else:
        d["acceptance"][k] = v
if patch.get("review_by"):
    d["stages"][0]["reviews"] = [{"date": "2026-01-11", "by": patch["review_by"], "file": "r.md"}]
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY2
  git -C "$W" add state.yml r.md; git -C "$W" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "$1"
  python3 -I - "$W/state.yml" "$4" <<'PY2'
import json, sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
patch = json.loads(sys.argv[2])
for k, v in patch.get("scope", {}).items():
    if v is None:
        d["scope"].pop(k, None)
    else:
        d["scope"][k] = v
for k, v in patch.get("q", {}).items():
    if v == "<null>":
        d["questions"][0][k] = None
    elif v is None:
        d["questions"][0].pop(k, None)
    else:
        d["questions"][0][k] = v
for k, v in patch.get("acc", {}).items():
    if v == "<absent>":
        d["acceptance"].pop(k, None)
    else:
        d["acceptance"][k] = v
if patch.get("drop"):
    d["questions"].pop(0)
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY2
  if [ -n "${5:-}" ]; then run "$tool" lint "$W/state.yml" --since HEAD --decisions "$5"; else run "$tool" lint "$W/state.yml" --since HEAD; fi
  local want="$2"; [[ "$2" =~ ^G[0-9]+$ ]] && want="question Q-01: $2 "
  if [ "$2" = ok ] || [ "$2" = ft ]; then
    [ "$2" = ok ] || ft   # ft: the change passes --since, and the free text it leaves is refused (G17)
    [ $code -eq 0 ] && ! grep -qE " G1[278] " <<<"$out" && ok "since: $1" || ko "since $1: exit $code: $out"
  else
    [ $code -eq 1 ] && grep -qF "$want" <<<"$out" && ok "since ($want): $1" || ko "since ($want) $1: exit $code: $out"
  fi
}
by() { printf '{"q": {"answered_by": %s, "on_behalf_of": %s}}' "$1" "${2:-null}"; }
hist "a role restated as {name, role: owner}" ok "$(by '"product owner"')" "$(by '{"name": "product owner", "role": "owner"}')"
hist "'Name, role' restated with the exact name" ok "$(by '"Alice Smith, product owner"')" "$(by '{"name": "Alice Smith", "role": "owner"}')"
hist "'Name, role' restated as the whole text" ok "$(by '"Alice Smith, product owner"')" "$(by '{"name": "Alice Smith, product owner", "role": "owner"}')"
hist "a proxy restated as delegate with on_behalf_of" ok "$(by '"Bo, acting for DevOps"')" "$(by '{"name": "Bo", "role": "delegate"}' '"DevOps"')"
hist "'on behalf of the sponsor' restated, the article ignored" ok "$(by '"Bo, on behalf of the sponsor"')" "$(by '{"name": "Bo", "role": "delegate"}' '"sponsor"')"
hist "'Principal, delegated to Name' restated" ok "$(by '"sponsor, delegated to Bo"')" "$(by '{"name": "Bo", "role": "delegate"}' '"sponsor"')"
hist "'Name (lead)' restated as role lead" ok "$(by '"Ada Smith (lead)"')" "$(by '{"name": "Ada Smith", "role": "lead"}')"
hist "on_behalf_of added beside proxy text, the same principal" ft "$(by '"Bo, acting for DevOps"')" "$(by '"Bo, acting for DevOps"' '"DevOps"')"
hist "case and spacing are not a rewrite" ok "$(by '{"name": "Bo", "role": "delegate"}' '"sponsor"')" "$(by '{"name": "bo", "role": "delegate"}' '"Sponsor"')"
hist "actor and principal reversed" G12 "$(by '"Alice Smith, acting for Bob Jones"')" "$(by '{"name": "Bob Jones", "role": "delegate"}' '"Alice Smith"')"
hist "a partial name" G12 "$(by '"Alice Smith, product owner"')" "$(by '{"name": "Smith", "role": "owner"}')"
hist "another actor" G12 "$(by '"product owner"')" "$(by '{"name": "sponsor", "role": "owner"}')"
hist "a proxy made the owner's" G12 "$(by '"Bo, acting for DevOps"')" "$(by '{"name": "Bo", "role": "owner"}')"
hist "another principal" G12 "$(by '"Bo, acting for DevOps"')" "$(by '{"name": "Bo", "role": "delegate"}' '"sponsor"')"
hist "text outside the grammar (three parts)" G12 "$(by '"Bo, platform, acting for DevOps"')" "$(by '{"name": "Bo", "role": "delegate"}' '"DevOps"')"
hist "on_behalf_of added to the owner's answer" G12 "$(by '"product owner"')" "$(by '"product owner"' '"sponsor"')"
hist "a structured answer keeps its role and on_behalf_of" G12 "$(by '{"name": "Bo", "role": "delegate"}' '"sponsor"')" "$(by '{"name": "Bo", "role": "owner"}')"
hist "a structured answer is not turned back into text" G12 "$(by '{"name": "Bo", "role": "delegate"}' '"sponsor"')" "$(by '"Bo, acting for the sponsor"')"
# each file's own scope: replacing the lead does not make the former lead's answers the owner's
hist "lead replaced: the former lead's text answer now reads as the owner's" G12 \
  '{"scope": {"lead": "Ada Smith"}, "q": {"answered_by": "Ada Smith"}}' '{"scope": {"lead": "Bob Jones"}}'
hist "lead replaced and listed in scope.former_leads" ok \
  '{"scope": {"lead": "Ada Smith"}, "q": {"answered_by": "Ada Smith"}}' '{"scope": {"lead": "Bob Jones", "former_leads": ["Ada Smith"]}, "q": {"answered_by": {"name": "Ada Smith", "role": "lead"}}}'
hist "a structured lead answer after the lead is replaced and listed" ok \
  '{"scope": {"lead": "Ada Smith"}, "q": {"answered_by": {"name": "Ada Smith", "role": "lead"}}}' '{"scope": {"lead": "Bob Jones", "former_leads": ["Ada Smith"]}}'
hist "a structured lead answer after the lead is replaced and not listed" G17 \
  '{"scope": {"lead": "Ada Smith"}, "q": {"answered_by": {"name": "Ada Smith", "role": "lead"}}}' '{"scope": {"lead": "Bob Jones"}}'
hist "an answered question removed" G12 "$(by '"product owner"')" '{"drop": true}'
python3 -I - "$W/state.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["questions"][0]["id"] = "Q-09"
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY2
run "$tool" lint "$W/state.yml" --since HEAD~1
[ $code -eq 1 ] && grep -q "question Q-01: G12 answered (D-06) at HEAD~1 and since removed or renumbered" <<<"$out" \
  && ok "G12 since: an answered question renumbered" || ko "G12 renumbered: exit $code: $out"
# the --decisions migration: the first answered_by restates Decided by under the same grammar
printf '| ID | Decision | Decided by |\n|---|---|---|\n| D-06 | x | Bo, acting for DevOps |\n' > "$W/dec.md"
printf '| ID | Decision | Decided by |\n|---|---|---|\n| D-06 | x | Alice Smith, acting for Bob Jones |\n' > "$W/dec-rev.md"
printf '| ID | Decision | Decided by |\n|---|---|---|\n| D-06 | x | Ada Smith (lead) |\n' > "$W/dec-lead.md"
hist "migration: Decided by restated as {name, role} with on_behalf_of" ok "$(by null)" "$(by '{"name": "Bo", "role": "delegate"}' '"DevOps"')" "$W/dec.md"
hist "migration: Decided by copied as text" ft "$(by null)" "$(by '"Bo, acting for DevOps"')" "$W/dec.md"
hist "migration: a proxy restated as the owner's" G12 "$(by null)" "$(by '{"name": "Bo", "role": "owner"}')" "$W/dec.md"
hist "migration: actor and principal reversed" G12 "$(by null)" "$(by '{"name": "Bob Jones", "role": "delegate"}' '"Alice Smith"')" "$W/dec-rev.md"
hist "migration: the lead restated as the owner" G12 "$(by null)" "$(by '{"name": "Ada Smith", "role": "owner"}')" "$W/dec-lead.md"

# Free-text roles: whole-part proxy and lead markers, brackets of any width, negation.
python3 -I - "$fx/ok-stage3.yml" "$T" <<'PY2'
import sys, unicodedata, yaml
src, T = sys.argv[1], sys.argv[2]
cases = {
    "ft-delegate": "Bo Chen, delegate", "ft-delegate-paren": "Bo Chen (delegate)",
    "ft-possessive": "sponsor's proxy", "ft-possessive-curly": "Bo, the sponsor’s delegate",
    "ft-representing": "Bo, representing the sponsor", "ft-behalf-possessive": "Bo, on the sponsor's behalf",
    "ft-never": "Bo, never acting for the sponsor", "ft-not-only": "Bo, not only acting for the sponsor",
    "ft-lead-square": "Ada Smith [lead]", "ft-lead-fullwidth": "Ada Smith（lead）",
    "ft-deputy": "Bo Chen, deputy", "ft-delegate-word": "Bo, delegate engineer", "ft-not": "Bo, not acting for the sponsor",
    "ft-owner": "Bo Chen, product owner",
}
for name, by in cases.items():
    d = yaml.safe_load(open(src)); d["questions"][0]["answered_by"] = by
    yaml.safe_dump(d, open(f"{T}/{name}.yml", "w"), sort_keys=False, allow_unicode=True)
d = yaml.safe_load(open(src))
d["scope"]["lead"] = unicodedata.normalize("NFC", "José Ruiz")
d["questions"][0]["answered_by"] = unicodedata.normalize("NFD", "José Ruiz")
yaml.safe_dump(d, open(f"{T}/ft-nfc.yml", "w"), sort_keys=False, allow_unicode=True)
for name, by, obo in (("self-text", "Bo Chen", "Bo Chen"), ("self-text-role", "Bo Chen, product owner", "bo chen")):
    d = yaml.safe_load(open(src)); d["questions"][0].update(answered_by=by, on_behalf_of=obo)
    yaml.safe_dump(d, open(f"{T}/{name}.yml", "w"), sort_keys=False)
d = yaml.safe_load(open(src)); del d["questions"][0]["answered_by"]; d["questions"][0]["on_behalf_of"] = "Bo Chen"
yaml.safe_dump(d, open(f"{T}/self-reg.yml", "w"), sort_keys=False)
for name, by in (("st-lead-paren", {"name": "Ada Smith (lead)", "role": "lead"}),
                 ("st-lead-bare", {"name": "engagement lead", "role": "lead"})):
    d = yaml.safe_load(open(src)); d["scope"]["lead"] = "Ada Smith"; d["questions"][0]["answered_by"] = by
    yaml.safe_dump(d, open(f"{T}/{name}.yml", "w"), sort_keys=False)
d = yaml.safe_load(open(src)); del d["questions"][0]["answered_by"]
yaml.safe_dump(d, open(f"{T}/reg-hint.yml", "w"), sort_keys=False)
PY2
for v in ft-delegate ft-delegate-paren ft-possessive ft-possessive-curly ft-representing ft-behalf-possessive ft-never ft-not-only; do
  run "$tool" lint "$T/$v.yml"; ft
  [ $code -eq 0 ] && grep -q "question Q-01: W03 answered on an owner's behalf" <<<"$out" \
    && ok "W03 free text $v reads as a proxy" || ko "W03 $v: exit $code: $out"
done
for v in ft-lead-square ft-lead-fullwidth ft-nfc; do
  run "$tool" lint "$T/$v.yml"; ft
  [ $code -eq 0 ] && grep -q "question Q-01: W03 answered by the lead" <<<"$out" \
    && ok "W03 free text $v is the lead" || ko "W03 $v: exit $code: $out"
done
for v in ft-deputy ft-delegate-word ft-not; do
  run "$tool" lint "$T/$v.yml"; ft
  [ $code -eq 0 ] && ! grep -q "W03" <<<"$out" && grep -q "question Q-01: W08 ambiguous authority" <<<"$out" \
    && ok "W08 only, no W03: $v (deputy, a word containing delegate, 'not acting for')" || ko "W08 $v: exit $code: $out"
done
run "$tool" lint "$T/ft-owner.yml"
[ $code -eq 1 ] && ! grep -qE " W0[38] " <<<"$out" && [ "$(grep -c " G17 answered_by is free text" <<<"$out")" -eq 1 ] \
  && [ "$(grep -c ': [GW][0-9][0-9] ' <<<"$out")" -eq 1 ] \
  && ok "'Name, product owner' is the owner's answer: no W03 or W08, only G17 for the free text" || ko "ft owner: exit $code: $out"
for v in self-text self-text-role; do
  run "$tool" lint "$T/$v.yml"
  [ $code -eq 1 ] && grep -q "question Q-01: G17 on_behalf_of names who answered" <<<"$out" \
    && ok "G17 $v: on_behalf_of naming a free-text actor" || ko "G17 $v: exit $code: $out"
done
printf '| ID | Decision | Decided by |\n|---|---|---|\n| D-06 | x | Bo Chen |\n' > "$T/dec-bochen.md"
run "$tool" lint "$T/self-reg.yml" --decisions "$T/dec-bochen.md"
[ $code -eq 1 ] && grep -q "question Q-01: G17 on_behalf_of names who answered" <<<"$out" \
  && ok "G17 on_behalf_of naming the actor recovered from Decided by" || ko "G17 self reg: exit $code: $out"
run "$tool" lint "$T/st-lead-paren.yml"
[ $code -eq 1 ] && grep -q "question Q-01: G17 answered_by.role is lead, and 'Ada Smith (lead)' is not scope.lead" <<<"$out" \
  && ok "G17 structured role lead: the name is exactly scope.lead" || ko "G17 st lead paren: exit $code: $out"
run "$tool" lint "$T/st-lead-bare.yml"
[ $code -eq 1 ] && grep -q "question Q-01: G17 answered_by.role is lead, and 'engagement lead' is not scope.lead" <<<"$out" \
  && ok "G17 structured role lead: a bare lead role once scope.lead names the lead" || ko "G17 st lead bare: exit $code: $out"
printf '| ID | Decision | Decided by |\n|---|---|---|\n| D-06 | x | Bo, delegated by CTO |\n' > "$T/dec-hint.md"
run "$tool" lint "$T/reg-hint.yml" --decisions "$T/dec-hint.md"
[ $code -eq 0 ] && grep -q "question Q-01: W08 ambiguous authority: Decided by on the register is free text" <<<"$out" \
  && grep -q "W03 answered on an owner's behalf (Decided by on the register" <<<"$out" \
  && ok "W08 for an actor recovered from Decided by, the source named" || ko "W08 reg: exit $code: $out"

# The acceptance and summary checks read answers through the same routine as lint (G17).
python3 -I - "$T/acc-accepted.yml" "$T" <<'PY2'
import sys, yaml
src, T = sys.argv[1], sys.argv[2]
for name, q in (("nested", {"answered_by": {"name": "Bo Chen", "role": "owner", "on_behalf_of": "sponsor"}}),
                ("obo-null", {"answered_by": {"name": "Bo Chen", "role": "owner"}, "on_behalf_of": None}),
                ("self", {"answered_by": "Bo Chen", "on_behalf_of": "Bo Chen"})):
    d = yaml.safe_load(open(src)); d["acceptance"].update(state="validated", by={"name": "Dana Lee", "role": "owner"})
    d["questions"][0].update(q)
    yaml.safe_dump(d, open(f"{T}/pk-{name}.yml", "w"), sort_keys=False)
    d["acceptance"] = None; d.pop("acceptance")
    yaml.safe_dump(d, open(f"{T}/sm-{name}.yml", "w"), sort_keys=False)
for name, state, by in (("acc-proxy-validated", "validated", "Bo, on behalf of the sponsor"),
                        ("acc-proxy-accepted", "accepted", "Bo Chen, delegate"),
                        ("acc-representing", "validated", "Bo, representing the sponsor"),
                        ("acc-lead-ready", "ready_for_delivery", "engagement lead"),
                        ("acc-proxy-ready", "ready_for_delivery", "Bo, on behalf of the sponsor")):
    d = yaml.safe_load(open(src)); d["acceptance"].update(state=state, by=by)
    yaml.safe_dump(d, open(f"{T}/{name}.yml", "w"), sort_keys=False)
PY2
for v in nested obo-null self; do
  run "$tool" acceptance "$T/pk-$v.yml"
  [ $code -eq 1 ] && grep -q "G18 .*question Q-01: G17 " <<<"$out" && ok "acceptance command: G17 $v is not read as the owner's" \
    || ko "acceptance $v: exit $code: $out"
  summ "1–6" draft "the client's" "not yet technically complete" sum-pk.md
  g21 "$T/sum-pk.md" "$T/sm-$v.yml"
  [ $code -eq 1 ] && grep -q "G21 .*question Q-01: G17 " <<<"$out" && ok "summary command: G17 $v is not read" \
    || ko "summary $v: exit $code: $out"
done
for v in acc-proxy-validated acc-proxy-accepted acc-representing; do
  run "$tool" lint "$T/$v.yml"
  [ $code -eq 1 ] && grep -q "acceptance: G18 by reads as someone acting for the client" <<<"$out" \
    && ok "G18 $v: a proxy does not authorize a client state" || ko "G18 $v: exit $code: $out"
  run "$tool" acceptance "$T/$v.yml"
  [ $code -eq 1 ] && grep -q "G18 by is free text" <<<"$out" && ! grep -q "acceptance ok" <<<"$out" || ko "acceptance $v: exit $code: $out"
done
for v in acc-lead-ready acc-proxy-ready; do
  run "$tool" lint "$T/$v.yml"; ft
  [ $code -eq 0 ] && ! grep -q "G18" <<<"$out" && ok "G18 $v: ready_for_delivery is a record, not an authorization" || ko "G18 $v: exit $code: $out"
done

python3 -I - "$fx/ok-stage3.yml" "$T/former-bad.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["scope"]["former_leads"] = "Ada Smith"
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY2
run "$tool" lint "$T/former-bad.yml"
[ $code -eq 1 ] && grep -q "scope: G17 former_leads lists the names" <<<"$out" && ok "G17 scope.former_leads is a list of names" || ko "former bad: exit $code: $out"
# Round 3: narrow "Name, ROLE"; explicit principal against the text; answer_ref kept; the lead's
# names append-only; acceptance.by read under each file's scope.
hist "'Smith, Alice' is not 'Name, ROLE'" G12 "$(by '"Smith, Alice"')" "$(by '{"name": "Smith", "role": "owner"}')"
hist "'Smith, Alice' restated whole" ok "$(by '"Smith, Alice"')" "$(by '{"name": "Smith, Alice", "role": "owner"}')"
hist "'Alice Smith, Bob Jones' is two names" G12 "$(by '"Alice Smith, Bob Jones"')" "$(by '{"name": "Alice Smith", "role": "owner"}')"
hist "'Alice Smith (Bob Jones)' is two names" G12 "$(by '"Alice Smith (Bob Jones)"')" "$(by '{"name": "Alice Smith", "role": "owner"}')"
hist "'Alice, Cao' is not a C-level title" G12 "$(by '"Alice, Cao"')" "$(by '{"name": "Alice", "role": "owner"}')"
hist "'Alice Smith, CTO' drops the role" ok "$(by '"Alice Smith, CTO"')" "$(by '{"name": "Alice Smith", "role": "owner"}')"
hist "'Alice Smith, vp of payments' drops the role" ok "$(by '"Alice Smith, vp of payments"')" "$(by '{"name": "Alice Smith", "role": "owner"}')"
hist "'Name, head of X' drops the role" ok "$(by '"Alice Smith, head of payments"')" "$(by '{"name": "Alice Smith", "role": "owner"}')"
hist "text principal and on_behalf_of disagree" G12 "$(by '"Bo, acting for DevOps"' '"sponsor"')" "$(by '{"name": "Bo", "role": "delegate"}' '"DevOps"')"
hist "answer_ref deleted" G12 "$(by '"product owner"')" '{"q": {"answer_ref": null}}'
hist "answer_ref set to null" G12 "$(by '"product owner"')" '{"q": {"answer_ref": "<null>"}}'
hist "answer_ref set to empty" G12 "$(by '"product owner"')" '{"q": {"answer_ref": ""}}'
hist "answer_ref superseded by a new ref" ok "$(by '"product owner"')" '{"q": {"answer_ref": "D-31", "answered_by": {"name": "sponsor", "role": "owner"}}}'
hist "lead replaced, the former lead only in a review" "scope: G12 pat lead was the lead at HEAD" \
  '{"scope": {"lead": "Pat Lead"}, "review_by": "Pat Lead"}' '{"scope": {"lead": "Bo New"}}'
hist "lead replaced and kept in former_leads" ok \
  '{"scope": {"lead": "Pat Lead"}, "review_by": "Pat Lead"}' '{"scope": {"lead": "Bo New", "former_leads": ["Pat Lead"]}}'
hist "a former lead removed" "scope: G12 pat lead was the lead at HEAD" \
  '{"scope": {"lead": "Bo New", "former_leads": ["Pat Lead"]}, "review_by": "Pat Lead"}' '{"scope": {"former_leads": null}}'
python3 -I - "$T/acc-accepted.yml" "$T/acc-base.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["questions"] = [q for q in d["questions"] if q.get("answer_ref")]
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY2
HIST_BASE="$T/acc-base.yml" hist "acceptance.by: lead replaced, the actor only in acceptance.by" "acceptance: G18 by 'Bo Chen, sponsor' read as the lead" \
  '{"scope": {"lead": "Bo Chen"}, "acc": {"state": "validated", "by": "Bo Chen, sponsor"}}' '{"scope": {"lead": "Ada Smith"}}'
HIST_BASE="$T/acc-base.yml" hist "acceptance.by: removed from former_leads" "acceptance: G18 by 'Bo Chen, sponsor' read as the lead" \
  '{"scope": {"lead": "Ada Smith", "former_leads": ["Bo Chen"]}, "acc": {"state": "accepted", "by": "Bo Chen, sponsor"}}' '{"scope": {"former_leads": null}}'
HIST_BASE="$T/acc-base.yml" hist "acceptance.by: a client approver stays the client's" ok \
  '{"scope": {"lead": "Ada Smith"}, "acc": {"state": "validated", "by": "Dana Lee, sponsor"}}' '{"scope": {"lead": "Ada Smith", "former_leads": []}, "acc": {"by": {"name": "Dana Lee", "role": "owner"}}}'

python3 -I - "$fx/ok-stage3.yml" "$T/acc-accepted.yml" "$T" <<'PY2'
import sys, yaml
src, acc, T = sys.argv[1], sys.argv[2], sys.argv[3]
def dump(name, d):
    yaml.safe_dump(d, open(f"{T}/{name}.yml", "w"), sort_keys=False, allow_unicode=True)
d = yaml.safe_load(open(src)); d["questions"][0]["answered_by"] = "Bo, acting for DevOps"; d["questions"][0]["on_behalf_of"] = "sponsor"
dump("r3-principal", d)
d = yaml.safe_load(open(src)); d["questions"][0]["answered_by"] = "sponsor, delegated to Bo Chen"; d["questions"][0]["on_behalf_of"] = "Bo Chen"
dump("r3-self-delegated", d)
d = yaml.safe_load(open(src)); d["questions"][0]["answered_by"] = "［client owner］"
dump("r3-fw-placeholder", d)
for name, change in (("open", lambda d: d["questions"].append({"id": "Q-07", "question": "x", "to": "owner", "blocks": [4], "answered_by": "sponsor"})),
                     ("former", lambda d: d["scope"].update(former_leads="Ada Smith")),
                     ("former-placeholder", lambda d: d["scope"].update(former_leads=["Ada Smith", "[former lead]"])),
                     ("former-blank", lambda d: d["scope"].update(former_leads=["Ada Smith", " "])),
                     ("lead-mapping", lambda d: d["scope"].update(lead={"name": "Ada Smith"}))):
    d = yaml.safe_load(open(acc)); d["acceptance"].update(state="validated", by={"name": "Dana Lee", "role": "owner"}); change(d)
    dump(f"r3-pk-{name}", d)
    del d["acceptance"]; dump(f"r3-sm-{name}", d)
d = yaml.safe_load(open(acc)); d["acceptance"].update(state="validated", by={"name": "Dana Lee", "role": "owner"})
del d["questions"][0]["answered_by"]; dump("r3-pk-conflict", d)
PY2
run "$tool" lint "$T/r3-principal.yml"
[ $code -eq 1 ] && grep -q "question Q-01: G17 on_behalf_of 'sponsor' is not the principal the text names ('devops')" <<<"$out" \
  && ok "G17 on_behalf_of disagrees with the principal in the text" || ko "r3 principal: exit $code: $out"
run "$tool" lint "$T/r3-self-delegated.yml"
[ $code -eq 1 ] && grep -q "question Q-01: G17 on_behalf_of names who answered" <<<"$out" \
  && ok "G17 self-principal uses the actor of 'Principal, delegated to Name'" || ko "r3 self delegated: exit $code: $out"
run "$tool" lint "$T/r3-fw-placeholder.yml"
[ $code -eq 1 ] && grep -q "question Q-01: G17 answered_by is still a template placeholder" <<<"$out" \
  && ok "G17 a full-width bracket placeholder is not who answered" || ko "r3 fw placeholder: exit $code: $out"
for v in open former former-placeholder former-blank lead-mapping; do
  run "$tool" acceptance "$T/r3-pk-$v.yml"
  [ $code -eq 1 ] && grep -q "G17 " <<<"$out" && ok "acceptance command: G17 $v" || ko "acceptance r3 $v: exit $code: $out"
  summ "1–6" draft "the client's" "not yet technically complete" sum-r3.md
  g21 "$T/sum-r3.md" "$T/r3-sm-$v.yml"
  [ $code -eq 1 ] && grep -q "G21 .*G17 " <<<"$out" && ok "summary command: G17 $v" || ko "summary r3 $v: exit $code: $out"
done
ref="$(python3 -I -c 'import sys, yaml; print(yaml.safe_load(open(sys.argv[1]))["questions"][0]["answer_ref"])' "$T/r3-pk-conflict.yml")"
printf '| ID | Decision | Decided by |\n|---|---|---|\n| %s | x | sponsor |\n| %s | x | Bo Chen |\n' "$ref" "$ref" > "$T/dec-conflict.md"
run "$tool" acceptance "$T/r3-pk-conflict.yml" --decisions "$T/dec-conflict.md"
[ $code -eq 1 ] && grep -q "is in the register more than once, with different Decided by values" <<<"$out" \
  && ok "acceptance command reports a register conflict as lint does" || ko "acceptance conflict: exit $code: $out"
run "$tool" lint "$T/r3-pk-conflict.yml" --decisions "$T/dec-conflict.md"
[ $code -eq 1 ] && grep -q "question Q-01: G17 .* is in the register more than once" <<<"$out" \
  && ok "lint reports the same register conflict" || ko "lint conflict: exit $code: $out"

# A scope that is not a mapping is refused by every consumer (parties.validate_scope)
python3 -I - "$T/acc-accepted.yml" "$T" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["scope"] = "Ada Smith"; d["acceptance"].update(state="validated", by={"name": "Dana Lee", "role": "owner"})
yaml.safe_dump(d, open(sys.argv[2] + "/r5-scope-text.yml", "w"), sort_keys=False)
PY2
run "$tool" lint "$T/r5-scope-text.yml"
[ $code -eq 1 ] && grep -q "scope: G17 scope is a mapping" <<<"$out" && ok "G17 lint: a scope that is not a mapping" || ko "r5 lint: exit $code: $out"
run "$tool" acceptance "$T/r5-scope-text.yml"
[ $code -eq 1 ] && grep -q "scope is not a mapping\|scope is a mapping" <<<"$out" && ok "acceptance command: a scope that is not a mapping" || ko "r5 acceptance: exit $code: $out"
# Backlog 36: acceptance.by is {name, role} with on_behalf_of beside it, read as answered_by is.
# The lead is told by name, a proxy by role or on_behalf_of; free text warns W09 (G18 with --strict).
python3 -I - "$T/acc-accepted.yml" "$T" <<'PY2'
import sys, yaml
src, T = sys.argv[1], sys.argv[2]
def write(name, state, by, **extra):
    d = yaml.safe_load(open(src)); d["scope"]["lead"] = "Ada Smith"
    d["acceptance"] = {"state": state, "on": "2026-03-01", "by": by, "decision_ref": "D-40", **extra}
    yaml.safe_dump(d, open(f"{T}/b36-{name}.yml", "w"), sort_keys=False)
write("owner", "accepted", {"name": "Dana Lee", "role": "owner"})
write("lead-as-owner", "validated", {"name": "Ada Smith", "role": "owner"})
write("lead-role", "accepted", {"name": "Ada Smith", "role": "lead"})
write("lead-ready", "ready_for_delivery", {"name": "Ada Smith", "role": "lead"})
write("lead-role-other", "ready_for_delivery", {"name": "Bo Chen", "role": "lead"})
write("delegate", "validated", {"name": "Bo Chen", "role": "delegate"}, on_behalf_of="sponsor")
write("delegate-ready", "ready_for_delivery", {"name": "Bo Chen", "role": "delegate"}, on_behalf_of="sponsor")
write("owner-obo", "accepted", {"name": "Dana Lee", "role": "owner"}, on_behalf_of="sponsor")
write("delegate-no-obo", "validated", {"name": "Bo Chen", "role": "delegate"})
write("obo-self", "ready_for_delivery", {"name": "Bo Chen", "role": "delegate"}, on_behalf_of="Bo Chen")
write("owner-proxy-name", "validated", {"name": "Bo, acting for the sponsor", "role": "owner"})
write("no-name", "validated", {"role": "owner"})
write("no-role", "validated", {"name": "Dana Lee"})
write("bad-role", "validated", {"name": "Dana Lee", "role": "sponsor"})
write("obo-inside", "validated", {"name": "Dana Lee", "role": "owner", "on_behalf_of": "sponsor"})
write("placeholder", "validated", {"name": "[who on the client side authorized it]", "role": "owner"})
write("list", "validated", ["Dana Lee"])
write("legacy", "accepted", "Dana Lee, sponsor")
write("legacy-lead", "accepted", "Ada Smith")
PY2
run "$tool" lint "$T/b36-owner.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "36: by {name, role: owner} passes without a warning" || ko "36 owner: exit $code: $out"
run "$tool" lint "$T/b36-lead-as-owner.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 by.name is the lead and role is owner" <<<"$out" \
  && grep -q "acceptance: G18 by is the lead ('Ada Smith')" <<<"$out" \
  && ok "36: the lead's name as role owner does not authorize validated, with no lead wording" || ko "36 lead as owner: exit $code: $out"
run "$tool" lint "$T/b36-lead-role.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 by is the lead" <<<"$out" && ok "36: role lead does not authorize accepted" || ko "36 lead role: exit $code: $out"
run "$tool" lint "$T/b36-lead-ready.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "36: role lead records ready_for_delivery" || ko "36 lead ready: exit $code: $out"
run "$tool" lint "$T/b36-lead-role-other.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 by.role is lead, and 'Bo Chen' is not scope.lead" <<<"$out" \
  && ok "36: role lead names scope.lead" || ko "36 lead other: exit $code: $out"
run "$tool" lint "$T/b36-delegate.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 by is role delegate on behalf of 'sponsor'. validated is authorized by the client's owner" <<<"$out" \
  && ok "36: a delegate does not authorize validated, read from the role" || ko "36 delegate: exit $code: $out"
run "$tool" lint "$T/b36-delegate-ready.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "36: a delegate may record ready_for_delivery" || ko "36 delegate ready: exit $code: $out"
run "$tool" lint "$T/b36-owner-obo.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 by is role owner on behalf of 'sponsor'" <<<"$out" \
  && ok "36: an owner acting for another does not authorize accepted" || ko "36 owner obo: exit $code: $out"
for c in "delegate-no-obo:by.role is delegate without on_behalf_of: name whose decision it is" \
         "obo-self:on_behalf_of names who set the state" "owner-proxy-name:by.name reads as a decision on someone's behalf" \
         "no-name:by.name is who set the state, a name or a role; got None" "no-role:by.role is one of owner, lead, delegate; got None" \
         "bad-role:by.role is one of owner, lead, delegate; got 'sponsor'" \
         "obo-inside:by has name and role only; got on_behalf_of. on_behalf_of goes beside by, on the acceptance record" \
         "placeholder:by.name is who set the state, a name or a role; got '[who on the client side authorized it]'" \
         "list:by is {name, role}; got ['Dana Lee']"; do
  v="${c%%:*}"; msg="${c#*:}"
  run "$tool" lint "$T/b36-$v.yml"
  [ $code -eq 1 ] && grep -qF "acceptance: G18 $msg" <<<"$out" && ok "36: G18 $v" || ko "36 $v: exit $code: $out"
done
# Free-text by: an error since 0.23.0 without --strict (W09 until 0.22.0), still read from its wording.
run "$tool" lint "$T/b36-legacy.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 by is free text ('Dana Lee, sponsor'): an actor is recorded, not parsed" <<<"$out" \
  && [ "$(grep -c ': [GW][0-9][0-9] ' <<<"$out")" -eq 1 ] && ! grep -q " W09 " <<<"$out" \
  && ok "36: free-text by is refused (G18) without --strict, and no W09" || ko "36 legacy: exit $code: $out"
lg="$out"; run "$tool" lint "$T/b36-legacy.yml" --strict
[ $code -eq 1 ] && [ "$out" = "$lg" ] && ok "36: --strict is accepted and changes nothing for free-text by" || ko "36 legacy strict: exit $code: $out"
run "$tool" lint "$T/b36-owner.yml" --strict
[ $code -eq 0 ] && [ -z "$out" ] && ok "36: --strict passes the structured form" || ko "36 owner strict: exit $code: $out"
run "$tool" lint "$T/b36-legacy-lead.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 by is the lead" <<<"$out" && grep -q "acceptance: G18 by is free text ('Ada Smith')" <<<"$out" \
  && ok "36: free text still reads the lead's name" || ko "36 legacy lead: exit $code: $out"
for f in "" --strict; do
  run "$tool" acceptance "$T/b36-legacy.yml" $f
  [ $code -eq 1 ] && grep -q "acceptance: G18 by is free text" <<<"$out" && ! grep -q "acceptance ok" <<<"$out" && ! grep -q " W09 " <<<"$out" \
    && ok "36: acceptance ${f:-without --strict} refuses free text" || ko "36 acc legacy $f: exit $code: $out"
done
run "$tool" acceptance "$T/b36-owner.yml"
[ $code -eq 0 ] && grep -q "^acceptance ok: accepted$" <<<"$out" && ok "36: the acceptance command passes the structured form" || ko "36 acc owner: exit $code: $out"
run "$tool" acceptance "$T/b36-delegate.yml"
[ $code -eq 1 ] && grep -q "G18 by is role delegate" <<<"$out" && ok "36: the acceptance command refuses a delegate's validated" || ko "36 acc delegate: exit $code: $out"
# G21 reads the name
summ "1–6" "accepted by Dana Lee, sponsor on 2026-03-01 (D-40)" "the client's" "accepted" sum-b36.md
g21 "$T/sum-b36.md" "$T/b36-owner.yml"
[ $code -eq 0 ] && ok "36: G21 Document status names by.name" || ko "36 G21 name: exit $code: $out"
summ "1–6" "accepted by Sam Lee, sponsor on 2026-03-01 (D-40)" "the client's" "accepted" sum-b36-other.md
g21 "$T/sum-b36-other.md" "$T/b36-owner.yml"
[ $code -eq 1 ] && grep -q "acceptance has by.name 'Dana Lee'" <<<"$out" && ok "36: G21 another name is refused" || ko "36 G21 other: exit $code: $out"
summ "1–6" "accepted by owner, sponsor on 2026-03-01 (D-40)" "the client's" "accepted" sum-b36-role.md
g21 "$T/sum-b36-role.md" "$T/b36-owner.yml"
[ $code -eq 1 ] && grep -q "acceptance has by.name 'Dana Lee'" <<<"$out" && ok "36: G21 does not read by.role as the name" || ko "36 G21 role: exit $code: $out"
g21 "$T/sum-b36.md" "$T/b36-list.yml"
[ $code -eq 1 ] && grep -q "acceptance.by is {name, role}" <<<"$out" && grep -q "the summary cannot be read against it" <<<"$out" \
  && ok "36: G21 a by that is not text or {name, role} is not read" || ko "36 G21 list: exit $code: $out"
g21 "$T/sum-b36.md" "$T/b36-no-role.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 by.role is one of" <<<"$out" && ok "36: G21 a malformed by is not read" || ko "36 G21 no role: exit $code: $out"
# --since: free text restated once as {name, role} on the same decision ref, within the answers' grammar
acc() { printf '{"scope": {"lead": "Ada Smith"}, "acc": {"state": "%s", "by": %s%s}}' "$1" "$2" "${3:+, \"on_behalf_of\": $3}"; }
HIST_BASE="$T/acc-base.yml" hist "36: 'Name, role' restated as {name, role: owner}" ok \
  "$(acc accepted '"Dana Lee, sponsor"')" "$(acc accepted '{"name": "Dana Lee", "role": "owner"}')"
HIST_BASE="$T/acc-base.yml" hist "36: 'Name, role' restated as the whole text" ok \
  "$(acc validated '"Dana Lee, sponsor"')" "$(acc validated '{"name": "Dana Lee, sponsor", "role": "owner"}')"
HIST_BASE="$T/acc-base.yml" hist "36: the lead's text restated as role lead" ok \
  "$(acc ready_for_delivery '"Ada Smith"')" "$(acc ready_for_delivery '{"name": "Ada Smith", "role": "lead"}')"
HIST_BASE="$T/acc-base.yml" hist "36: a proxy's text restated as delegate" ok \
  "$(acc ready_for_delivery '"Bo, acting for the sponsor"')" "$(acc ready_for_delivery '{"name": "Bo", "role": "delegate"}' '"sponsor"')"
HIST_BASE="$T/acc-base.yml" hist "36: another name is a change of approver" "acceptance: G18 by changed since HEAD on the same decision ref" \
  "$(acc accepted '"Dana Lee, sponsor"')" "$(acc accepted '{"name": "Sam Lee", "role": "owner"}')"
HIST_BASE="$T/acc-base.yml" hist "36: the lead's text is not restated as role owner" "acceptance: G18 by changed since HEAD on the same decision ref ('Ada Smith' reads as role lead, not owner)" \
  "$(acc ready_for_delivery '"Ada Smith"')" "$(acc ready_for_delivery '{"name": "Ada Smith", "role": "owner"}')"
HIST_BASE="$T/acc-base.yml" hist "36: text outside the grammar is not restated" "acceptance: G18 by changed since HEAD on the same decision ref" \
  "$(acc accepted '"Dana Lee, sponsor, payments"')" "$(acc accepted '{"name": "Dana Lee", "role": "owner"}')"
HIST_BASE="$T/acc-base.yml" hist "36: a structured by is kept as it is" "acceptance: G18 by changed since HEAD on the same decision ref (a structured actor is kept as it is)" \
  "$(acc ready_for_delivery '{"name": "Bo", "role": "delegate"}' '"sponsor"')" "$(acc ready_for_delivery '{"name": "Bo", "role": "owner"}')"
HIST_BASE="$T/acc-base.yml" hist "36: a structured by, case and spacing ignored" ok \
  "$(acc accepted '{"name": "Dana Lee", "role": "owner"}')" "$(acc accepted '{"name": "dana  lee", "role": "owner"}')"
# Review round 1 on 36: G21 reads by.name at the name position and applies G18's authority check;
# --since refuses a new actor on a decision ref that recorded none; text is restated as a mapping.
python3 -I - "$T/b36-owner.yml" "$T" <<'PY2'
import sys, yaml
src, T = sys.argv[1], sys.argv[2]
for name, by, obo in (("delegate", {"name": "Bo Chen", "role": "delegate"}, "sponsor"),
                      ("lead", {"name": "Ada Smith", "role": "lead"}, None),
                      ("owner-obo", {"name": "Bo Chen", "role": "owner"}, "sponsor")):
    d = yaml.safe_load(open(src)); d["acceptance"]["by"] = by
    if obo:
        d["acceptance"]["on_behalf_of"] = obo
    yaml.safe_dump(d, open(f"{T}/r1-acc-{name}.yml", "w"), sort_keys=False)
PY2
summ "1–6" "accepted by Sam Lee, Dana Lee on 2026-03-01 (D-40)" "the client's" "accepted" sum-r1-pos.md
g21 "$T/sum-r1-pos.md" "$T/b36-owner.yml"
[ $code -eq 1 ] && grep -q "acceptance has by.name 'Dana Lee'" <<<"$out" \
  && ok "36 r1: G21 by.name is the actor's name, not a later part" || ko "36 r1 name position: exit $code: $out"
summ "1–6" "accepted by Dana Lee on 2026-03-01 (D-40)" "the client's" "accepted" sum-r1-bare.md
g21 "$T/sum-r1-bare.md" "$T/b36-owner.yml"
[ $code -eq 0 ] && ok "36 r1: G21 by.name alone passes" || ko "36 r1 bare: exit $code: $out"
for v in delegate:"by is role delegate on behalf of 'sponsor'" lead:"by is the lead ('Ada Smith')" owner-obo:"by is role owner on behalf of 'sponsor'"; do
  f="${v%%:*}"; msg="${v#*:}"
  who="$(python3 -I -c 'import sys, yaml; print(yaml.safe_load(open(sys.argv[1]))["acceptance"]["by"]["name"])' "$T/r1-acc-$f.yml")"
  summ "1–6" "accepted by $who, x on 2026-03-01 (D-40)" "the client's" "accepted" sum-r1-$f.md
  g21 "$T/sum-r1-$f.md" "$T/r1-acc-$f.yml"
  [ $code -eq 1 ] && grep -qF "G18 $msg" <<<"$out" && grep -q "the summary cannot be read against it" <<<"$out" \
    && ok "36 r1: G21 refuses accepted set by $f" || ko "36 r1 G21 $f: exit $code: $out"
done
g21 "$T/sum-b36.md" "$T/b36-owner.yml"
[ $code -eq 0 ] && ok "36 r1: G21 passes accepted set by the owner in their own name" || ko "36 r1 G21 owner: exit $code: $out"
acc2() { printf '{"scope": {"lead": "Ada Smith"}, "acc": {"state": "%s", "decision_ref": %s, "by": %s%s}}' "$1" "$2" "$3" "${4:+, \"on_behalf_of\": $4}"; }
DANA='{"name": "Dana Lee", "role": "owner"}'; SAM='{"name": "Sam Lee", "role": "owner"}'
NEW="acceptance: G18 by changed since HEAD on the same decision ref (a new actor on D-40, which recorded none)"
HIST_BASE="$T/acc-base.yml" hist "36 r1: absent by, then an actor on the same ref, forward" "$NEW" \
  "$(acc2 technically_complete '"D-40"' '"<absent>"')" "$(acc2 validated '"D-40"' "$DANA")"
HIST_BASE="$T/acc-base.yml" hist "36 r1: null by, then an actor on the same ref, forward" "$NEW" \
  "$(acc2 technically_complete '"D-40"' null)" "$(acc2 validated '"D-40"' "$DANA")"
HIST_BASE="$T/acc-base.yml" hist "36 r1: absent by, then an actor on the same ref, same state" "$NEW" \
  "$(acc2 technically_complete '"D-40"' '"<absent>"')" "$(acc2 technically_complete '"D-40"' "$DANA")"
HIST_BASE="$T/acc-base.yml" hist "36 r1: absent by, then a legacy actor on the same ref" "$NEW" \
  "$(acc2 technically_complete '"D-40"' '"<absent>"')" "$(acc2 validated '"D-40"' '"Dana Lee, sponsor"')"
HIST_BASE="$T/acc-base.yml" hist "36 r1: no ref and no by, then an actor with a new ref" ok \
  "$(acc2 technically_complete null '"<absent>"')" "$(acc2 validated '"D-41"' "$DANA")"
HIST_BASE="$T/acc-base.yml" hist "36 r1: absent by, then an actor with a new ref" ok \
  "$(acc2 technically_complete '"D-40"' '"<absent>"')" "$(acc2 validated '"D-41"' "$DANA")"
HIST_BASE="$T/acc-base.yml" hist "36 r1: legacy restated as the same actor on a forward step" ok \
  "$(acc2 validated '"D-40"' '"Dana Lee, sponsor"')" "$(acc2 ready_for_delivery '"D-40"' "$DANA")"
HIST_BASE="$T/acc-base.yml" hist "36 r1: legacy then another structured actor on a forward step" "acceptance: G18 by changed since HEAD on the same decision ref" \
  "$(acc2 validated '"D-40"' '"Dana Lee, sponsor"')" "$(acc2 ready_for_delivery '"D-40"' "$SAM")"
HIST_BASE="$T/acc-base.yml" hist "36 r1: structured then another structured actor on a forward step" "acceptance: G18 by changed since HEAD on the same decision ref (a structured actor is kept as it is)" \
  "$(acc2 validated '"D-40"' "$DANA")" "$(acc2 ready_for_delivery '"D-40"' "$SAM")"
HIST_BASE="$T/acc-base.yml" hist "36 r1: structured actor removed on the same ref" "acceptance: G18 by changed since HEAD on the same decision ref (by removed)" \
  "$(acc2 technically_complete '"D-40"' "$DANA")" "$(acc2 technically_complete '"D-40"' '"<absent>"')"
HIST_BASE="$T/acc-base.yml" hist "36 r1: another actor with a new ref" ok \
  "$(acc2 validated '"D-40"' "$DANA")" "$(acc2 ready_for_delivery '"D-41"' "$SAM")"
HIST_BASE="$T/acc-base.yml" hist "36 r1: text plus on_behalf_of is not a restatement" "acceptance: G18 by changed since HEAD on the same decision ref (free text is restated as {name, role}" \
  "$(acc2 ready_for_delivery '"D-40"' '"Bo, acting for the sponsor"')" "$(acc2 ready_for_delivery '"D-40"' '"Bo, acting for the sponsor"' '"sponsor"')"
# Review round 2 on 36: validated or accepted with no recorded actor is not read by G21 either
python3 -I - "$T/b36-owner.yml" "$T" <<'PY2'
import sys, yaml
src, T = sys.argv[1], sys.argv[2]
for name, by in (("absent", "<absent>"), ("null", None), ("placeholder", "[who on the client side authorized it]")):
    d = yaml.safe_load(open(src)); d["acceptance"]["state"] = "validated"
    if by == "<absent>":
        d["acceptance"].pop("by")
    else:
        d["acceptance"]["by"] = by
    yaml.safe_dump(d, open(f"{T}/r2-noactor-{name}.yml", "w"), sort_keys=False)
PY2
summ "1–6" draft "the client's" "validated by the client's owners" sum-r2.md
for v in absent null placeholder; do
  g21 "$T/sum-r2.md" "$T/r2-noactor-$v.yml"
  [ $code -eq 1 ] && grep -q "G18 validated needs the client's owner recorded in by" <<<"$out" && ! grep -q "G21 ok" <<<"$out" \
    && ok "36 r2: G21 refuses validated with by $v" || ko "36 r2 G21 $v: exit $code: $out"
  run "$tool" lint "$T/r2-noactor-$v.yml"
  [ $code -eq 1 ] && [ "$(grep -c 'acceptance: G18' <<<"$out")" -eq 1 ] && ! grep -q "needs the client's owner" <<<"$out" \
    && ok "36 r2: lint reports by $v once" || ko "36 r2 lint $v: exit $code: $out"
done
g21 "$T/sum-r2.md" "$T/b36-delegate.yml"
[ $code -eq 1 ] && grep -q "G18 by is role delegate" <<<"$out" && ok "36 r2: G21 still refuses a delegate's validated" || ko "36 r2 delegate: exit $code: $out"
# Free text in a current answered_by: G17 since 0.23.0, with or without --strict (W09 until 0.22.0,
# announced there). The register's Decided by, the resume path, is not free text in the state file.
sed 's/answered_by: {name: owner, role: owner}}/answered_by: product owner}/' "$fx/ok-stage3.yml" > "$T/s-text.yml"
run "$tool" lint "$T/s-text.yml"
[ $code -eq 1 ] && grep -q "question Q-01: G17 answered_by is free text ('product owner'): an actor is recorded, not parsed" <<<"$out" \
  && [ "$(grep -c ': [GW][0-9][0-9] ' <<<"$out")" -eq 1 ] && ! grep -q " W09 " <<<"$out" \
  && ok "G17 free-text answered_by is refused without --strict, and no W09" || ko "G17 answered_by: exit $code: $out"
st="$out"; run "$tool" lint "$T/s-text.yml" --strict
[ $code -eq 1 ] && [ "$out" = "$st" ] && ok "lint --strict is accepted and changes nothing for free-text answered_by" || ko "strict answered_by: exit $code: $out"
run "$tool" lint "$fx/ok-stage3.yml" --strict
[ $code -eq 0 ] && [ -z "$out" ] && ok "lint --strict passes structured answers" || ko "strict structured: exit $code: $out"
run "$tool" lint "$fx/ok-stage3.yml"
[ $code -eq 0 ] && [ -z "$out" ] && ok "lint passes structured answers" || ko "structured: exit $code: $out"
run "$tool" check "$T/s-text.yml" 3
[ $code -eq 1 ] && grep -q "question Q-01: G17 answered_by is free text" <<<"$out" && grep -q "stage 3 blocked: the state file has errors" <<<"$out" \
  && ok "check: free-text answered_by is an error, and the gate is shut" || ko "check free text: exit $code: $out"
run "$tool" acceptance "$T/b36-owner.yml" --strict
[ $code -eq 0 ] && grep -q "^acceptance ok: accepted$" <<<"$out" && ok "acceptance --strict is still accepted" || ko "acc strict flag: exit $code: $out"
sed 's/answered_by: {name: owner, role: owner}}/answered_by: null}/' "$fx/ok-stage3.yml" > "$T/s-reg.yml"
printf '| ID | Decision | Decided by |\n|---|---|---|\n| D-06 | x | product owner |\n' > "$T/s-reg.md"
for f in "" --strict; do
  run "$tool" lint "$T/s-reg.yml" --decisions "$T/s-reg.md" $f
  [ $code -eq 0 ] && ! grep -q "W09\|G17" <<<"$out" && ok "Decided by recovered from the register is not refused as free text ${f:-(default)}" || ko "register $f: exit $code: $out"
done

# Backlog 37: a question replaced by another (superseded_by, superseded_ref). The old question and its
# answer stay. It is history (settled) only when its whole chain is sound, the last question is
# answered, and every superseded_ref resolves in the register (--decisions); until then it is current.
R37="$T/s37-reg.md"
{ printf '| ID | Decision | Decided by |\n|---|---|---|\n'
  for i in 06 20 21 22 23 24 25 39 40; do printf '| D-%s | x | sponsor |\n' "$i"; done
  printf '| D-26 | x | sponsor |\n| D-26 | y | Bo Chen |\n'; } > "$R37"
python3 -I - "$fx/ok-stage3.yml" "$T" <<'PY2'
import sys, yaml
src, T = sys.argv[1], sys.argv[2]
def write(name, change):
    d = yaml.safe_load(open(src)); d["scope"]["lead"] = "Ada Smith"
    d["questions"].append({"id": "Q-03", "question": "Which journeys page at night, by tier", "to": "owner", "blocks": [3],
                           "answer_ref": "D-20", "answered_by": {"name": "Dana Lee", "role": "owner"}})
    change(d)
    yaml.safe_dump(d, open(f"{T}/s37-{name}.yml", "w"), sort_keys=False)
q = lambda d, i: d["questions"][i]
Q4 = lambda **k: {"id": "Q-04", "question": "x", "to": "owner", "blocks": [3], **k}
LEAD = {"name": "Ada Smith", "role": "lead"}
write("ok", lambda d: q(d, 0).update(superseded_by="Q-03", superseded_ref="D-21"))
write("lead", lambda d: q(d, 0).update(answered_by=LEAD))
write("lead-superseded", lambda d: q(d, 0).update(answered_by=LEAD, superseded_by="Q-03", superseded_ref="D-21"))
write("lead-unresolved", lambda d: q(d, 0).update(answered_by=LEAD, superseded_by="Q-03", superseded_ref="D-DOES-NOT-EXIST"))
write("lead-conflict", lambda d: q(d, 0).update(answered_by=LEAD, superseded_by="Q-03", superseded_ref="D-26"))
write("open", lambda d: (q(d, 1).update(superseded_by="Q-04", superseded_ref="D-22"), d["questions"].append(Q4(blocks=[5]))))
write("open-answered", lambda d: (q(d, 1).update(superseded_by="Q-04", superseded_ref="D-22"),
                                  d["questions"].append(Q4(blocks=[6], answer_ref="D-24", answered_by={"name": "Dana Lee", "role": "owner"}))))
write("drop-blocker", lambda d: (q(d, 1).update(blocks=[3], superseded_by="Q-04", superseded_ref="D-22"), d["questions"].append(Q4(blocks=[6]))))
write("chain", lambda d: (q(d, 0).update(answered_by=LEAD, superseded_by="Q-03", superseded_ref="D-21"),
                          q(d, 2).update(superseded_by="Q-04", superseded_ref="D-23"),
                          d["questions"].append(Q4(answer_ref="D-24", answered_by={"name": "Dana Lee", "role": "owner"}))))
write("missing", lambda d: q(d, 0).update(superseded_by="Q-09", superseded_ref="D-21"))
write("self", lambda d: q(d, 0).update(superseded_by="Q-01", superseded_ref="D-21"))
write("no-ref", lambda d: q(d, 0).update(superseded_by="Q-03"))
write("ref-only", lambda d: q(d, 0).update(superseded_ref="D-21"))
write("placeholder-ref", lambda d: q(d, 0).update(superseded_by="Q-03", superseded_ref="[D-..]"))
write("placeholder-by", lambda d: q(d, 0).update(superseded_by="[Q-..]", superseded_ref="D-21"))
write("case", lambda d: q(d, 0).update(superseded_by="q-03", superseded_ref="D-21"))
write("cycle", lambda d: (q(d, 0).update(superseded_by="Q-03", superseded_ref="D-21"), q(d, 2).update(superseded_by="Q-01", superseded_ref="D-22")))
# broken chains: into a missing target, into a cycle, into a question with one of the two fields
write("into-missing", lambda d: (q(d, 0).update(answered_by=LEAD, superseded_by="Q-03", superseded_ref="D-21"),
                                 q(d, 2).update(superseded_by="Q-99", superseded_ref="D-23")))
write("into-cycle", lambda d: (q(d, 0).update(answered_by=LEAD, superseded_by="Q-03", superseded_ref="D-21"),
                               q(d, 2).update(superseded_by="Q-04", superseded_ref="D-23"),
                               d["questions"].append(Q4(answer_ref="D-24", answered_by={"name": "Dana Lee", "role": "owner"},
                                                        superseded_by="Q-03", superseded_ref="D-25"))))
write("into-half", lambda d: (q(d, 0).update(answered_by=LEAD, superseded_by="Q-03", superseded_ref="D-21"),
                              q(d, 2).update(superseded_by="Q-04"),
                              d["questions"].append(Q4(answer_ref="D-24", answered_by={"name": "Dana Lee", "role": "owner"}))))
PY2
run "$tool" lint "$T/s37-ok.yml" --decisions "$R37"
[ $code -eq 0 ] && [ -z "$out" ] && ok "37: a superseded question lints clean" || ko "37 ok: exit $code: $out"
run "$tool" lint "$T/s37-chain.yml" --decisions "$R37"
[ $code -eq 0 ] && [ -z "$out" ] && ok "37: a chain of supersessions lints clean; the lead's answer at its start is history" || ko "37 chain: exit $code: $out"
run "$tool" lint "$T/s37-lead.yml"
[ $code -eq 0 ] && grep -q "question Q-01: W03" <<<"$out" && ok "37: the lead's answer warns W03 while it is current" || ko "37 lead: exit $code: $out"
run "$tool" lint "$T/s37-lead-superseded.yml" --decisions "$R37"
[ $code -eq 0 ] && ! grep -q "W03" <<<"$out" && ok "37: a settled superseded lead's answer is not current: no W03" || ko "37 lead superseded: exit $code: $out"
run "$tool" lint "$T/s37-lead-superseded.yml"
[ $code -eq 0 ] && grep -q "question Q-01: W03" <<<"$out" && ok "37: without --decisions nothing is settled: W03 stays" || ko "37 lead superseded no register: exit $code: $out"
run "$tool" lint "$T/s37-lead-unresolved.yml" --decisions "$R37"
[ $code -eq 1 ] && grep -q "question Q-01: G09 superseded_ref: D-DOES-NOT-EXIST is not in the decision register" <<<"$out" \
  && grep -q "question Q-01: W03" <<<"$out" && ok "37: an unresolved superseded_ref fails G09 and settles nothing" || ko "37 unresolved: exit $code: $out"
run "$tool" lint "$T/s37-lead-conflict.yml" --decisions "$R37"
[ $code -eq 1 ] && grep -q "question Q-01: G09 superseded_ref: D-26 is in the decision register more than once" <<<"$out" \
  && ok "37: a conflicting superseded_ref fails G09" || ko "37 conflict: exit $code: $out"
run "$tool" check "$T/s37-open.yml" 4 --decisions "$R37"
[ $code -eq 1 ] && grep -q "question Q-02 is open and blocks stage 4" <<<"$out" \
  && ok "37: a superseded open question still blocks while the question replacing it is open" || ko "37 open check: exit $code: $out"
run "$tool" check "$T/s37-open.yml" 5 --decisions "$R37"
[ $code -eq 1 ] && grep -q "question Q-04 is open and blocks stage 5" <<<"$out" && ok "37: the question that replaces it blocks its stage" || ko "37 open check 5: exit $code: $out"
run "$tool" check "$T/s37-drop-blocker.yml" 3 --decisions "$R37"
[ $code -eq 1 ] && grep -q "question Q-02 is open and blocks stage 3" <<<"$out" \
  && ok "37: replacing a blocker with a later one does not open its stage" || ko "37 drop blocker: exit $code: $out"
run "$tool" check "$T/s37-open-answered.yml" 4 --decisions "$R37"
! grep -q "question Q-02 is open" <<<"$out" && ok "37: once the replacing question is answered, the superseded one blocks nothing" || ko "37 open answered: exit $code: $out"
run "$tool" check "$T/s37-open-answered.yml" 4
grep -q "question Q-02 is open and blocks stage 4" <<<"$out" && ok "37: without --decisions the superseded one still blocks" || ko "37 open answered no register: exit $code: $out"
for c in "missing:superseded_by names Q-09, which is not a question in this file" "self:superseded_by names this question itself" \
         "no-ref:superseded_ref is the decision-register id of the replacement, required with superseded_by; got None" \
         "ref-only:superseded_by names the question that replaces this one, by its id; got None" \
         "placeholder-ref:superseded_ref is the decision-register id" "placeholder-by:superseded_by names the question that replaces this one" \
         "case:superseded_by names q-03, which is not a question in this file" \
         "cycle:superseded_by makes a cycle (Q-01 → Q-03 → Q-01)" \
         "into-missing:its chain of superseded_by reaches Q-03, whose mark breaks G09" \
         "into-cycle:superseded_by makes a cycle (Q-01 → Q-03 → Q-04 → Q-03): its chain enters the cycle at Q-03" \
         "into-half:its chain of superseded_by reaches Q-03, whose mark breaks G09"; do
  v="${c%%:*}"; msg="${c#*:}"
  run "$tool" lint "$T/s37-$v.yml" --decisions "$R37"
  [ $code -eq 1 ] && grep -qF "question Q-01: G09 $msg" <<<"$out" && ok "37: G09 $v" || ko "37 $v: exit $code: $out"
done
for v in into-missing into-cycle into-half; do
  run "$tool" lint "$T/s37-$v.yml" --decisions "$R37"
  grep -q "question Q-01: W03" <<<"$out" && ok "37: a broken chain ($v) settles nothing: Q-01 stays current" || ko "37 $v current: $out"
done
run "$tool" check "$T/s37-missing.yml" 3
[ $code -eq 1 ] && grep -q "G09 superseded_by names Q-09" <<<"$out" && ok "37: check refuses a broken supersession" || ko "37 check missing: exit $code: $out"
# G18 and G21: a settled superseded provisional answer does not hold back a client state, or the summary
python3 -I - "$T/b36-owner.yml" "$T" <<'PY2'
import sys, yaml
src, T = sys.argv[1], sys.argv[2]
def write(name, mark, q9=None, extra=()):
    d = yaml.safe_load(open(src))
    d["questions"][0].update(answered_by={"name": "Ada Smith", "role": "lead"}, **mark)
    d["questions"].append({"id": "Q-09", "question": "Which journeys page at night, by tier", "to": "owner", "blocks": [3],
                           **(q9 if q9 is not None else {"answer_ref": "D-39", "answered_by": {"name": "Dana Lee", "role": "owner"}})})
    d["questions"] += list(extra)
    yaml.safe_dump(d, open(f"{T}/s37-{name}.yml", "w"), sort_keys=False)
OWN = {"answer_ref": "D-25", "answered_by": {"name": "Dana Lee", "role": "owner"}}
write("prov", {})
write("prov-superseded", {"superseded_by": "Q-09", "superseded_ref": "D-39"})
write("prov-unresolved", {"superseded_by": "Q-09", "superseded_ref": "D-DOES-NOT-EXIST"})
write("prov-open", {"superseded_by": "Q-09", "superseded_ref": "D-39"}, {"blocks": []})
write("prov-into-missing", {"superseded_by": "Q-09", "superseded_ref": "D-39"},
      {**OWN, "superseded_by": "Q-99", "superseded_ref": "D-40"})
write("prov-into-cycle", {"superseded_by": "Q-09", "superseded_ref": "D-39"},
      {**OWN, "superseded_by": "Q-10", "superseded_ref": "D-40"},
      [{"id": "Q-10", "question": "y", "to": "owner", "blocks": [3], **OWN, "superseded_by": "Q-09", "superseded_ref": "D-40"}])
write("prov-into-half", {"superseded_by": "Q-09", "superseded_ref": "D-39"}, {**OWN, "superseded_by": "Q-10"},
      [{"id": "Q-10", "question": "y", "to": "owner", "blocks": [3], **OWN}])
PY2
run "$tool" lint "$T/s37-prov.yml" --decisions "$R37"
[ $code -eq 1 ] && grep -q "acceptance: G18 outstanding provisional answer Q-01" <<<"$out" && ok "37: a current lead's answer blocks accepted (G18)" || ko "37 prov: exit $code: $out"
run "$tool" lint "$T/s37-prov-superseded.yml" --decisions "$R37"
[ $code -eq 0 ] && ok "37: a settled superseded lead's answer does not block accepted" || ko "37 prov superseded: exit $code: $out"
run "$tool" lint "$T/s37-prov-superseded.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 outstanding provisional answer Q-01" <<<"$out" \
  && ok "37: without the register the supersession is not verified, and G18 still counts the lead's answer" || ko "37 prov no register: exit $code: $out"
for v in unresolved open; do
  run "$tool" lint "$T/s37-prov-$v.yml" --decisions "$R37"
  [ $code -eq 1 ] && grep -q "acceptance: G18 outstanding provisional answer Q-01" <<<"$out" \
    && ok "37: G18 still counts the lead's answer ($v)" || ko "37 prov $v: exit $code: $out"
done
run "$tool" acceptance "$T/s37-prov-superseded.yml" --decisions "$R37"
[ $code -eq 0 ] && grep -q "^acceptance ok: accepted$" <<<"$out" && ok "37: the acceptance command reads the current answer" || ko "37 acc: exit $code: $out"
run "$tool" acceptance "$T/s37-prov-unresolved.yml" --decisions "$R37"
[ $code -eq 1 ] && grep -q "D-DOES-NOT-EXIST is not in the decision register" <<<"$out" && ok "37: the acceptance command refuses an unresolved supersession" || ko "37 acc unresolved: exit $code: $out"
g21 "$T/sum-b36.md" "$T/s37-prov-superseded.yml" --decisions "$R37"
[ $code -eq 0 ] && ok "37: G21 'the client's' once the lead's answer is settled history" || ko "37 G21: exit $code: $out"
g21 "$T/sum-b36.md" "$T/s37-prov.yml" --decisions "$R37"
[ $code -eq 1 ] && grep -q "Q-01 still provisional" <<<"$out" && ok "37: G21 still reads a current lead's answer" || ko "37 G21 prov: exit $code: $out"
for v in unresolved into-missing into-cycle into-half; do
  g21 "$T/sum-b36.md" "$T/s37-prov-$v.yml" --decisions "$R37"
  [ $code -eq 1 ] && grep -q "G09 " <<<"$out" && grep -q "the summary cannot be read against it" <<<"$out" && ! grep -q "G21 ok" <<<"$out" \
    && ok "37: standalone G21 refuses a broken supersession ($v)" || ko "37 G21 $v: exit $code: $out"
done
# --since: the mark is added once (with --decisions) and kept; what it replaced is frozen
S37="$T/since37"; mkdir -p "$S37"; git -C "$S37" init -q
cp "$T/s37-lead.yml" "$S37/state.yml"; mkdir -p "$S37/reviews"; echo "# review" > "$S37/reviews/stage-1.md"
git -C "$S37" add -A; c "$S37" base
cp "$T/s37-lead-superseded.yml" "$S37/state.yml"
run "$tool" lint "$S37/state.yml" --since HEAD
[ $code -eq 1 ] && grep -q "question Q-01: G12 superseded_by added since HEAD cannot be checked: give the decision register" <<<"$out" \
  && ok "37 since: a new supersession needs --decisions" || ko "37 since add no register: exit $code: $out"
run "$tool" lint "$S37/state.yml" --since HEAD --decisions "$R37"
[ $code -eq 0 ] && ! grep -q "G12" <<<"$out" && ok "37 since: adding the mark once passes; the lead's answer stays as it was" || ko "37 since add: exit $code: $out"
c "$S37" superseded
s37() {  # $1 label, $2 python change on d, $3 expected message or ok
  python3 -I - "$S37/state.yml" "$2" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); q = d["questions"]; exec(sys.argv[2])
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY2
  run "$tool" lint "$S37/state.yml" --since HEAD --decisions "$R37"
  if [ "$3" = ok ]; then
    [ $code -eq 0 ] && ! grep -q " G12 " <<<"$out" && ok "37 since: $1" || ko "37 since $1: exit $code: $out"
  else
    [ $code -eq 1 ] && grep -qF "$3" <<<"$out" && ok "37 since: $1" || ko "37 since $1: exit $code: $out"
  fi
  git -C "$S37" checkout -q -- state.yml
}
s37 "the mark removed" 'q[0].pop("superseded_by"); q[0].pop("superseded_ref")' "question Q-01: G12 superseded_by and superseded_ref changed or removed since HEAD"
s37 "superseded_by changed" 'q[0]["superseded_by"] = "Q-02"' "question Q-01: G12 superseded_by changed or removed since HEAD"
s37 "superseded_by in another case" 'q[0]["superseded_by"] = "q-03"' "question Q-01: G12 superseded_by changed or removed since HEAD"
s37 "superseded_by with inner whitespace" 'q[0]["superseded_by"] = "Q- 03"' "question Q-01: G12 superseded_by changed or removed since HEAD"
s37 "superseded_ref in another case" 'q[0]["superseded_ref"] = "d-21"' "question Q-01: G12 superseded_ref changed or removed since HEAD"
s37 "superseded_ref changed" 'q[0]["superseded_ref"] = "D-22"' "question Q-01: G12 superseded_ref changed or removed since HEAD"
s37 "surrounding whitespace is not a change" 'q[0]["superseded_by"] = " Q-03 "' ok
s37 "the superseded answered question removed" 'q.pop(0)' "question Q-01: G12 answered (D-06) at HEAD and since removed or renumbered"
s37 "the superseded answer rewritten" 'q[0]["answered_by"] = {"name": "Dana Lee", "role": "owner"}' "question Q-01: G12 answered_by changed since HEAD on a superseded question"
s37 "a new answer_ref with a new actor on the superseded question" 'q[0].update(answer_ref="D-40", answered_by={"name": "Dana Lee", "role": "owner"})' \
  "question Q-01: G12 answer_ref, answered_by changed since HEAD on a superseded question"
s37 "the superseded question's text" 'q[0]["question"] = "Which journeys page at all"' "question Q-01: G12 question changed since HEAD on a superseded question"
s37 "the superseded question's blocks" 'q[0]["blocks"] = [5]' "question Q-01: G12 blocks changed since HEAD on a superseded question"
s37 "on_behalf_of added to the superseded answer" 'q[0]["on_behalf_of"] = "sponsor"' "question Q-01: G12 on_behalf_of changed since HEAD on a superseded question"
python3 -I - "$S37/state.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["questions"][1].update(superseded_by="Q-03", superseded_ref="D-25")
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY2
run "$tool" lint "$S37/state.yml" --since HEAD --decisions "$R37"
[ $code -eq 0 ] && c "$S37" open-superseded && ok "37 since: an open question superseded" || ko "37 since open: exit $code: $out"
s37 "a superseded open question removed" 'q.pop(1)' "question Q-02: G12 superseded at HEAD and since removed or renumbered"
s37 "a superseded open question answered later" 'q[1].update(answer_ref="D-40", answered_by={"name": "Dana Lee", "role": "owner"})' \
  "question Q-02: G12 answer_ref, answered_by changed since HEAD on a superseded question"

# Backlog 38: a name recorded as the lead by mistake is removed by a correction in
# scope.lead_corrections, backed by a decision ref that resolves in the register (--decisions).
S38="$T/since38"; mkdir -p "$S38/reviews"; git -C "$S38" init -q; echo "# review" > "$S38/reviews/stage-1.md"
# Q-01's actor is Decided by on the register: free text there is read from its wording, so the
# correction reclassifies it (a current answered_by is structured, and role lead on a corrected
# name fails G17, tested below).
printf '| ID | Decision | Decided by |\n|---|---|---|\n| D-06 | journeys | Bo Chen |\n| D-50 | Bo Chen was never the lead | sponsor |\n| D-51 | an unrelated decision | sponsor |\n| D-52 | x | sponsor |\n| D-52 | y | Bo Chen |\n' > "$S38/decisions.md"
python3 -I - "$fx/ok-stage3.yml" "$S38/state.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["scope"].update(lead="Ada Smith", former_leads=["Bo Chen"])
d["stages"][0]["reviews"] = [{"date": "2026-01-11", "by": "Bo Chen", "file": "reviews/stage-1.md", "prepared": "person"}]
d["questions"][0].pop("answered_by")
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY2
git -C "$S38" add -A; c "$S38" base
s38() {  # $1 label, $2 python change on d (scope as sc), $3 ok | expected message, $4 optional: nodec
  python3 -I - "$S38/state.yml" "$2" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); sc = d["scope"]
FIX = {"name": "Bo Chen", "decision_ref": "D-50", "date": "2026-01-25"}
exec(sys.argv[2])
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY2
  if [ "${4:-}" = nodec ]; then run "$tool" lint "$S38/state.yml" --since HEAD; else run "$tool" lint "$S38/state.yml" --since HEAD --decisions "$S38/decisions.md"; fi
  if [ "$3" = ok ]; then
    [ $code -eq 0 ] && ! grep -qE " G1[27] " <<<"$out" && ok "38 since: $1" || ko "38 since $1: exit $code: $out"
  else
    [ $code -eq 1 ] && grep -qF "$3" <<<"$out" && ok "38 since: $1" || ko "38 since $1: exit $code: $out"
  fi
  git -C "$S38" checkout -q -- state.yml
}
s38 "a correction removes a former lead's name" 'sc.pop("former_leads"); sc["lead_corrections"] = [FIX]' ok
grep -q "scope: W10 lead correction since HEAD removes Bo Chen from the lead's names. Records in the file now that read differently than they would with those names restored: stage 1 review 1 by 'Bo Chen': self → independent; question Q-01 (D-06): the lead's → final, the owner's." <<<"$out" \
  && ok "38: W10 audits the review and the answer the correction reclassifies" || ko "38 W10: $out"
git -C "$S38" checkout -q -- state.yml
run "$tool" lint "$S38/state.yml" --since HEAD --decisions "$S38/decisions.md"
[ $code -eq 0 ] && grep -q "question Q-01: W03 answered by the lead" <<<"$out" && ok "38: before the correction Bo Chen's answer is the lead's (W03)" || ko "38 before: exit $code: $out"
s38 "the name removed with no correction" 'sc.pop("former_leads")' "scope: G12 bo chen was the lead at HEAD and is no longer"
s38 "a correction without --decisions" 'sc.pop("former_leads"); sc["lead_corrections"] = [FIX]' \
  "scope: G12 lead correction D-50 added since HEAD cannot be checked: give the decision register with --decisions" nodec
s38 "a correction whose decision is not in the register" 'sc.pop("former_leads"); sc["lead_corrections"] = [dict(FIX, decision_ref="D-99")]' \
  "scope: G17 lead_corrections[0].decision_ref: D-99 is not in the decision register"
s38 "a correction whose decision is in the register twice, with different Decided by" 'sc.pop("former_leads"); sc["lead_corrections"] = [dict(FIX, decision_ref="D-52")]' \
  "scope: G17 lead_corrections[0].decision_ref: D-52 is in the decision register more than once"
s38 "a correction on an existing but unrelated decision passes: its substance is the reviewer's check" \
  'sc.pop("former_leads"); sc["lead_corrections"] = [dict(FIX, decision_ref="D-51")]' ok
# A malformed former_leads beside an unverified correction is G17's to report, not a crash.
python3 -I - "$S38/state.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["scope"]["former_leads"] = 42
d["scope"]["lead_corrections"] = [{"name": "Bo Chen", "decision_ref": "D-99", "date": "2026-01-25"}]
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY2
for cmd in lint summary; do
  if [ $cmd = lint ]; then run "$tool" lint "$S38/state.yml" --decisions "$S38/decisions.md"; else run "$tool" summary "$T/sum-ok.md" "$S38/state.yml" --decisions "$S38/decisions.md"; fi
  [ $code -eq 1 ] && ! grep -q Traceback <<<"$out" && grep -q "former_leads" <<<"$out" \
    && ok "38: malformed former_leads with an unverified correction is reported by $cmd, no crash" || ko "38 malformed former_leads $cmd: exit $code: $out"
done
git -C "$S38" checkout -q -- state.yml
s38 "a correction of a name that was not the lead" 'sc["lead_corrections"] = [dict(FIX, name="Cy Park")]' \
  "scope: G12 lead correction D-50 names 'Cy Park', who was not the lead at HEAD"
s38 "a corrected name still in former_leads" 'sc["lead_corrections"] = [FIX]' \
  "scope: G17 lead_corrections[0].name 'Bo Chen' is still scope.lead or in scope.former_leads"
git -C "$S38" checkout -q -- state.yml
python3 -I - "$S38/state.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["scope"] = {**d["scope"], "lead": "Bo Chen", "former_leads": []}
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY2
c "$S38" bo-as-lead
s38 "scope.lead recorded by mistake, corrected" 'sc["lead"] = "Ada Smith"; sc["lead_corrections"] = [FIX]' ok
grep -q "W10 .*restored: .*question Q-01 (D-06): the lead's → final" <<<"$out" && ok "38: W10 on a corrected scope.lead" || ko "38 W10 lead: $out"
git -C "$S38" checkout -q -- state.yml
s38 "a structured role lead answer by the corrected name" \
  'sc["lead"] = "Ada Smith"; sc["lead_corrections"] = [FIX]; d["questions"][0]["answer_ref"] = "D-30"; d["questions"][0]["answered_by"] = {"name": "Bo Chen", "role": "lead"}' \
  "question Q-01: G17 answered_by.role is lead, and 'Bo Chen' was removed from the lead's names by a correction"
for c38 in "missing ref:del FIX['decision_ref']:lead_corrections[0].decision_ref is the decision-register id" \
           "placeholder name:FIX['name'] = '[name]':lead_corrections[0].name is the name removed" \
           "bad date:FIX['date'] = 'last week':lead_corrections[0].date is the date of the correction" \
           "extra key:FIX['reason'] = 'typo':lead_corrections[0] has name, decision_ref and date only; got reason" \
           "twice:sc['lead_corrections'] = [FIX, FIX]:lead_corrections[1].name 'Bo Chen' is corrected twice" \
           "timestamp:import datetime; FIX['date'] = datetime.datetime(2027, 1, 25, 14, 30):lead_corrections[0].date is the date of the correction"; do
  IFS=: read -r label code msg <<<"$c38"
  s38 "G17 $label" "sc['lead'] = 'Ada Smith'; $code; sc.setdefault('lead_corrections', [FIX])" "scope: G17 $msg"
done
s38 "G17 not a list" 'sc["lead"] = "Ada Smith"; sc["lead_corrections"] = "Bo Chen"' "scope: G17 lead_corrections lists {name, decision_ref, date}"
# the correction is append-only
python3 -I - "$S38/state.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["scope"].update(lead="Ada Smith", lead_corrections=[{"name": "Bo Chen", "decision_ref": "D-50", "date": "2026-01-25"}])
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY2
run "$tool" lint "$S38/state.yml" --since HEAD --decisions "$S38/decisions.md"
[ $code -eq 0 ] && c "$S38" corrected && ok "38: correction committed" || ko "38 commit: exit $code: $out"
s38 "a recorded correction removed" 'sc.pop("lead_corrections"); sc["former_leads"] = ["Bo Chen"]' "scope: G12 lead_corrections changed since HEAD"
s38 "a recorded correction edited" 'sc["lead_corrections"][0]["date"] = "2026-01-26"' "scope: G12 lead_corrections changed since HEAD"
s38 "a recorded correction kept, nothing added" 'pass' ok
! grep -q "W10" <<<"$out" && ok "38: W10 only when a correction is added" || ko "38 W10 once: $out"
run "$tool" lint "$S38/state.yml" --decisions "$S38/decisions.md"
[ $code -eq 0 ] && ! grep -q "W03" <<<"$out" && ok "38: after the correction Bo Chen's answer is the owner's" || ko "38 after: exit $code: $out"
printf '| ID | Decision | Decided by |\n|---|---|---|\n| D-51 | x | sponsor |\n' > "$T/d38-other.md"
run "$tool" lint "$S38/state.yml" --decisions "$T/d38-other.md"
[ $code -eq 1 ] && grep -q "scope: G17 lead_corrections\[0\].decision_ref: D-50 is not in the decision register" <<<"$out" \
  && ok "38: lint --decisions checks a recorded correction against the register" || ko "38 register: exit $code: $out"
run "$tool" check "$S38/state.yml" 3 --decisions "$T/d38-other.md"
[ $code -eq 1 ] && grep -q "G17 lead_corrections\[0\].decision_ref: D-50" <<<"$out" && ok "38: check reads it too" || ko "38 check: exit $code: $out"

# 37 and 38 together: an answer recorded as {name, role: lead} and superseded stays history when a
# correction later removes that name; the same answer still current fails G17.
S3738="$T/since3738"; mkdir -p "$S3738/reviews"; git -C "$S3738" init -q; echo "# review" > "$S3738/reviews/stage-1.md"
printf '| ID | Decision | Decided by |\n|---|---|---|\n| D-06 | x | Bo Chen |\n| D-20 | y | Dana Lee |\n| D-21 | replace Q-01 by Q-03 | sponsor |\n| D-50 | Bo Chen was never the lead | sponsor |\n' > "$S3738/decisions.md"
python3 -I - "$fx/ok-stage3.yml" "$S3738/state.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["scope"].update(lead="Ada Smith", former_leads=["Bo Chen"])
d["questions"][0].update(answered_by={"name": "Bo Chen", "role": "lead"}, superseded_by="Q-03", superseded_ref="D-21")
d["questions"].append({"id": "Q-03", "question": "Which journeys page at night, by tier", "to": "owner", "blocks": [3],
                       "answer_ref": "D-20", "answered_by": {"name": "Dana Lee", "role": "owner"}})
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY2
git -C "$S3738" add -A; c "$S3738" base
python3 -I - "$S3738/state.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["scope"].pop("former_leads"); d["scope"]["lead_corrections"] = [{"name": "Bo Chen", "decision_ref": "D-50", "date": "2026-01-25"}]
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY2
run "$tool" lint "$S3738/state.yml" --since HEAD --decisions "$S3738/decisions.md"
[ $code -eq 0 ] && ! grep -q " G1[27] " <<<"$out" \
  && ok "37+38: a superseded role-lead answer stays history after a correction removes its name" || ko "37+38: exit $code: $out"
python3 -I - "$S3738/state.yml" "$S3738/current.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["questions"][0].pop("superseded_by"); d["questions"][0].pop("superseded_ref")
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY2
run "$tool" lint "$S3738/current.yml" --decisions "$S3738/decisions.md"
[ $code -eq 1 ] && grep -q "question Q-01: G17 answered_by.role is lead, and 'Bo Chen' was removed from the lead's names" <<<"$out" \
  && ok "37+38: the same answer, still current, fails G17" || ko "37+38 current: exit $code: $out"

# Lead corrections are engagement-wide: where both files of a combined engagement are read together
# (acceptance, G21), they record the same lead's names and the same corrections.
python3 -I - "$T/obs-combined.yml" "$T/sre-combined.yml" "$T" <<'PY2'
import sys, yaml
obs, sre, T = yaml.safe_load(open(sys.argv[1])), yaml.safe_load(open(sys.argv[2])), sys.argv[3]
sre.pop("acceptance", None)
FIX = [{"name": "Cy Park", "decision_ref": "D-50", "date": "2026-02-10"}]
for name, o, s_ in (("both", FIX, FIX), ("obs-only", FIX, None)):
    a, b = yaml.safe_load(yaml.safe_dump(obs)), yaml.safe_load(yaml.safe_dump(sre))
    for d, v in ((a, o), (b, s_)):
        if v:
            d["scope"]["lead_corrections"] = v
    yaml.safe_dump(a, open(f"{T}/lc-{name}-obs.yml", "w"), sort_keys=False)
    sd = f"{T}/lc-{name}"; __import__("os").makedirs(sd, exist_ok=True)
    yaml.safe_dump(b, open(f"{T}/lc-{name}-sre.yml", "w"), sort_keys=False)
PY2
run "$tool" acceptance "$T/lc-both-obs.yml" "$T/lc-both-sre.yml"
[ $code -eq 0 ] && grep -q "^acceptance ok: accepted$" <<<"$out" && ok "38: the same correction on both files of a combined engagement passes" || ko "38 both: exit $code: $out"
run "$tool" acceptance "$T/lc-obs-only-obs.yml" "$T/lc-obs-only-sre.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 the observability and SRE state files disagree on the lead corrections" <<<"$out" \
  && ok "38: a correction on one file of a combined engagement fails the acceptance check" || ko "38 one-sided acc: exit $code: $out"
summ "observability 1–6, SRE 1–6" "accepted by sponsor on 2026-03-01 (D-40)" "the client's" "accepted" sum-lc.md
g21 "$T/sum-lc.md" "$T/lc-obs-only-obs.yml" "$T/lc-obs-only-sre.yml"
[ $code -eq 1 ] && grep -q "summary: G21 the observability and SRE state files disagree on the lead corrections" <<<"$out" \
  && ok "38: a correction on one file of a combined engagement fails G21" || ko "38 one-sided G21: exit $code: $out"

python3 -I - "$T/lc-both-obs.yml" "$T/lc-both-sre.yml" "$T" <<'PY2'
import sys, yaml
a, b = yaml.safe_load(open(sys.argv[1])), yaml.safe_load(open(sys.argv[2]))
a["scope"]["lead"] = "Ada Smith"; b["scope"]["lead"] = "Bo Chen"
yaml.safe_dump(a, open(sys.argv[3] + "/lc-leads-obs.yml", "w"), sort_keys=False)
yaml.safe_dump(b, open(sys.argv[3] + "/lc-leads-sre.yml", "w"), sort_keys=False)
PY2
run "$tool" acceptance "$T/lc-leads-obs.yml" "$T/lc-leads-sre.yml"
[ $code -eq 1 ] && grep -q "acceptance: G18 the observability and SRE state files disagree on the lead's names" <<<"$out" \
  && ok "38: two files naming different leads fail the acceptance check" || ko "38 leads differ: exit $code: $out"


# Review round 2. The chain's last answer settles it only when its answer_ref is one decision of the
# register and its actor passes G17; a provisional last answer leaves the superseded one counting for
# G18 and G21. Supersession refs and lead-correction refs reject any duplicate id in the register.
python3 -I - "$T/b36-owner.yml" "$T" <<'PY2'
import sys, yaml
src, T = sys.argv[1], sys.argv[2]
OWN, LEAD = {"name": "Dana Lee", "role": "owner"}, {"name": "Ada Smith", "role": "lead"}
def write(name, q9, q2=None):
    d = yaml.safe_load(open(src))
    d["questions"][0].update(answered_by=LEAD, superseded_by="Q-09", superseded_ref="D-41")
    d["questions"].append({"id": "Q-09", "question": "Which journeys page at night, by tier", "to": "owner", "blocks": [3], **q9})
    if q2:
        d["questions"].append(q2)
    yaml.safe_dump(d, open(f"{T}/r2-{name}.yml", "w"), sort_keys=False)
write("terminal-unresolved", {"answer_ref": "D-DOES-NOT-EXIST", "answered_by": OWN})
write("terminal-dup", {"answer_ref": "D-27", "answered_by": OWN})
write("terminal-placeholder", {"answer_ref": "[D-..]", "answered_by": OWN})
write("terminal-delegate", {"answer_ref": "D-39", "answered_by": {"name": "Bo Chen", "role": "delegate"}, "on_behalf_of": "sponsor"})
write("terminal-ok", {"answer_ref": "D-39", "answered_by": OWN})
# an open blocker superseded by a question whose answer does not resolve
write("blocker-unresolved", {"answer_ref": "D-39", "answered_by": OWN},
      {"id": "Q-12", "question": "x", "to": "owner", "blocks": [6], "superseded_by": "Q-13", "superseded_ref": "D-42"})
d = yaml.safe_load(open(f"{T}/r2-blocker-unresolved.yml"))
d["questions"].append({"id": "Q-13", "question": "y", "to": "owner", "blocks": [6], "answer_ref": "D-DOES-NOT-EXIST", "answered_by": OWN})
for s_ in d["stages"]:
    if s_["number"] == 6:
        s_["status"] = "not_started"
        for k in ("confirmed_by", "confirmed_on", "decision_ref", "rework_hours"):
            s_.pop(k, None)
d.pop("acceptance")
yaml.safe_dump(d, open(f"{T}/r2-blocker-unresolved.yml", "w"), sort_keys=False)
d["questions"][-1]["answer_ref"] = "D-43"
yaml.safe_dump(d, open(f"{T}/r2-blocker-resolved.yml", "w"), sort_keys=False)
PY2
R2="$T/r2-reg.md"
{ printf '| ID | Decision | Decided by |\n|---|---|---|\n'
  for i in 01 04 06 07 20 21 22 23 24 25 30 39 40 41 42 43; do printf '| D-%s | x | sponsor |\n' "$i"; done
  printf '| D-27 | one text | sponsor |\n| D-27 | another text | sponsor |\n'; } > "$R2"
for v in terminal-unresolved terminal-dup terminal-placeholder; do
  run "$tool" lint "$T/r2-$v.yml" --decisions "$R2"
  [ $code -eq 1 ] && grep -q "question Q-01: G09 its chain ends at Q-09, and .*the supersession settles nothing" <<<"$out" \
    && grep -q "acceptance: G18 outstanding provisional answer Q-01" <<<"$out" && grep -q "question Q-01: W03" <<<"$out" \
    && ok "r2: a last answer that does not resolve ($v) settles nothing (lint)" || ko "r2 lint $v: exit $code: $out"
  run "$tool" acceptance "$T/r2-$v.yml" --decisions "$R2"
  [ $code -eq 1 ] && grep -q "its chain ends at Q-09" <<<"$out" && ! grep -q "acceptance ok" <<<"$out" \
    && ok "r2: the acceptance command refuses it ($v)" || ko "r2 acc $v: exit $code: $out"
  g21 "$T/sum-b36.md" "$T/r2-$v.yml" --decisions "$R2"
  [ $code -eq 1 ] && grep -q "its chain ends at Q-09" <<<"$out" && grep -q "the summary cannot be read against it" <<<"$out" \
    && ok "r2: standalone G21 refuses it ($v)" || ko "r2 G21 $v: exit $code: $out"
done
run "$tool" check "$T/r2-blocker-unresolved.yml" 6 --decisions "$R2"
[ $code -eq 1 ] && grep -q "question Q-12 is open and blocks stage 6" <<<"$out" && grep -q "G09 its chain ends at Q-13" <<<"$out" \
  && ok "r2: check keeps the blocker when the replacing answer does not resolve" || ko "r2 check blocker: exit $code: $out"
run "$tool" check "$T/r2-blocker-resolved.yml" 6 --decisions "$R2"
! grep -q "question Q-12 is open" <<<"$out" && ok "r2: the same blocker is released once the replacing answer resolves" || ko "r2 check resolved: exit $code: $out"
run "$tool" lint "$T/r2-terminal-ok.yml" --decisions "$R2"
[ $code -eq 0 ] && ok "r2: a resolved owner's answer at the end of the chain settles it" || ko "r2 ok: exit $code: $out"
run "$tool" lint "$T/r2-terminal-delegate.yml" --decisions "$R2"
[ $code -eq 1 ] && grep -q "acceptance: G18 outstanding provisional answer Q-01" <<<"$out" && ! grep -q "question Q-01: W03" <<<"$out" \
  && ok "r2: a provisional last answer settles the chain for gating, and G18 still counts the superseded answer" || ko "r2 delegate: exit $code: $out"
python3 -I - "$T/r2-terminal-delegate.yml" "$T/r2-terminal-delegate-tc.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["acceptance"] = {"state": "technically_complete"}
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY2
summ "1–6" draft "the client's" "technically complete" sum-r2-tc.md
g21 "$T/sum-r2-tc.md" "$T/r2-terminal-delegate-tc.yml" --decisions "$R2"
[ $code -eq 1 ] && grep -q "Q-01, Q-09 still provisional" <<<"$out" && ok "r2: G21 still counts the superseded answer behind a provisional last answer" || ko "r2 G21 delegate: exit $code: $out"
# duplicate ids in the register, whatever the actor
python3 -I - "$T/s37-ok.yml" "$T/r2-dup-ref.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["questions"][0]["superseded_ref"] = "D-27"
yaml.safe_dump(d, open(sys.argv[2], "w"), sort_keys=False)
PY2
run "$tool" lint "$T/r2-dup-ref.yml" --decisions "$R2"
[ $code -eq 1 ] && grep -q "question Q-01: G09 superseded_ref: D-27 is in the decision register more than once" <<<"$out" \
  && ok "r2: a superseded_ref listed twice with the same Decided by is refused" || ko "r2 dup ref: exit $code: $out"
# canonical id collisions: "Q-02" and " Q-02 " are one id
python3 -I - "$fx/ok-stage3.yml" "$T/b36-owner.yml" "$T" <<'PY2'
import sys, yaml
for src, name in ((sys.argv[1], "lint"), (sys.argv[2], "acc")):
    d = yaml.safe_load(open(src))
    q = dict(d["questions"][0]); q["id"] = " Q-01 "; d["questions"].append(q)
    yaml.safe_dump(d, open(f"{sys.argv[3]}/r2-collide-{name}.yml", "w"), sort_keys=False)
PY2
run "$tool" lint "$T/r2-collide-lint.yml"
[ $code -eq 1 ] && grep -q "G09 question id Q-01 is listed twice (ids compare after the surrounding whitespace is stripped)" <<<"$out" \
  && ok "r2: lint refuses ids that collide after stripping" || ko "r2 collide lint: exit $code: $out"
run "$tool" acceptance "$T/r2-collide-acc.yml"
[ $code -eq 1 ] && grep -q "G09 question id Q-01 is listed twice" <<<"$out" && ok "r2: the acceptance command refuses them" || ko "r2 collide acc: exit $code: $out"
g21 "$T/sum-b36.md" "$T/r2-collide-acc.yml"
[ $code -eq 1 ] && grep -q "G09 question id Q-01 is listed twice" <<<"$out" && ok "r2: standalone G21 refuses them" || ko "r2 collide G21: exit $code: $out"
# lead corrections in acceptance and summary directly; fail closed without a verified reference
python3 -I - "$T/b36-owner.yml" "$T" <<'PY2'
import sys, yaml
src, T = sys.argv[1], sys.argv[2]
for name, ref in (("ok", "D-50"), ("missing", "D-98"), ("dup", "D-27")):
    d = yaml.safe_load(open(src))
    d["scope"]["lead_corrections"] = [{"name": "Bo Chen", "decision_ref": ref, "date": "2026-01-25"}]
    # Bo Chen's answer is Decided by on the register (D-60), read from its wording there
    d["questions"][0]["answer_ref"] = "D-60"; d["questions"][0].pop("answered_by")
    yaml.safe_dump(d, open(f"{T}/r2-lc-{name}.yml", "w"), sort_keys=False)
PY2
{ cat "$R2"; printf '| D-50 | Bo Chen was never the lead | sponsor |\n| D-60 | x | Bo Chen |\n'; } > "$T/r2-reg-lc.md"
run "$tool" acceptance "$T/r2-lc-ok.yml" --decisions "$T/r2-reg-lc.md"
[ $code -eq 0 ] && grep -q "^acceptance ok: accepted$" <<<"$out" && ok "r2: a verified correction makes Bo Chen's answer the owner's (acceptance)" || ko "r2 lc ok: exit $code: $out"
run "$tool" acceptance "$T/r2-lc-ok.yml"
[ $code -eq 1 ] && grep -q "Q-01 has no recorded actor" <<<"$out" && ! grep -q "acceptance ok" <<<"$out" \
  && ok "r2: without the register neither the correction nor Bo Chen's answer can be read (fail closed)" || ko "r2 lc no reg: exit $code: $out"
for v in missing:"D-98 is not in the decision register" dup:"D-27 is in the decision register more than once"; do
  f="${v%%:*}"; msg="${v#*:}"
  run "$tool" acceptance "$T/r2-lc-$f.yml" --decisions "$T/r2-reg-lc.md"
  [ $code -eq 1 ] && grep -q "scope: G17 lead_corrections\[0\].decision_ref: $msg" <<<"$out" && ! grep -q "acceptance ok" <<<"$out" \
    && ok "r2: acceptance refuses a correction whose ref is $f" || ko "r2 lc acc $f: exit $code: $out"
  run "$tool" lint "$T/r2-lc-$f.yml" --decisions "$T/r2-reg-lc.md"
  [ $code -eq 1 ] && grep -q "scope: G17 lead_corrections\[0\].decision_ref: $msg" <<<"$out" && grep -q "acceptance: G18 outstanding provisional answer Q-01" <<<"$out" \
    && ok "r2: a correction whose ref is $f does not apply: Bo Chen's answer stays the lead's (fail closed)" || ko "r2 lc lint $f: exit $code: $out"
  g21 "$T/sum-b36.md" "$T/r2-lc-$f.yml" --decisions "$T/r2-reg-lc.md"
  [ $code -eq 1 ] && grep -q "scope: G17 lead_corrections\[0\].decision_ref: $msg" <<<"$out" \
    && ok "r2: standalone G21 refuses a correction whose ref is $f" || ko "r2 lc G21 $f: exit $code: $out"
done
g21 "$T/sum-b36.md" "$T/r2-lc-ok.yml" --decisions "$T/r2-reg-lc.md"
[ $code -eq 0 ] && ok "r2: G21 passes the verified correction" || ko "r2 lc G21 ok: exit $code: $out"
# cross-file: full correction records, and the lead's names once a correction exists
python3 -I - "$T/lc-both-obs.yml" "$T/lc-both-sre.yml" "$T" <<'PY2'
import sys, yaml
a0, b0, T = yaml.safe_load(open(sys.argv[1])), yaml.safe_load(open(sys.argv[2])), sys.argv[3]
def pair(name, ca, cb, la=None, lb=None):
    a, b = yaml.safe_load(yaml.safe_dump(a0)), yaml.safe_load(yaml.safe_dump(b0))
    a["scope"]["lead_corrections"], b["scope"]["lead_corrections"] = ca, cb
    for d, l in ((a, la), (b, lb)):
        if l:
            d["scope"]["lead"] = l
    yaml.safe_dump(a, open(f"{T}/r2x-{name}-obs.yml", "w"), sort_keys=False)
    yaml.safe_dump(b, open(f"{T}/r2x-{name}-sre.yml", "w"), sort_keys=False)
C1 = {"name": "Bo Chen", "decision_ref": "D-50", "date": "2027-01-25"}
C2 = {"name": "Cy Park", "decision_ref": "D-51", "date": "2027-01-26"}
pair("ref-date", [C1], [{"name": "Bo Chen", "decision_ref": "D-99", "date": "2027-02-15"}])
pair("order", [C1, C2], [C2, dict(C1, name="bo  chen")], "Ada Smith", "Ada Smith")
pair("lead-one-side", [C1], [C1], "Ada Smith", None)
PY2
run "$tool" acceptance "$T/r2x-ref-date-obs.yml" "$T/r2x-ref-date-sre.yml"
[ $code -eq 1 ] && grep -q "disagree on the lead corrections" <<<"$out" && ok "r2: the same name with another ref and date is a disagreement" || ko "r2x ref-date: exit $code: $out"
run "$tool" acceptance "$T/r2x-order-obs.yml" "$T/r2x-order-sre.yml"
[ $code -eq 0 ] && grep -q "^acceptance ok: accepted$" <<<"$out" && ok "r2: the same records in another order and spelling agree" || ko "r2x order: exit $code: $out"
run "$tool" acceptance "$T/r2x-lead-one-side-obs.yml" "$T/r2x-lead-one-side-sre.yml"
[ $code -eq 1 ] && grep -q "disagree on the lead's names" <<<"$out" && ok "r2: with a correction, a file that names no lead disagrees" || ko "r2x lead one side: exit $code: $out"
# --since: the payload is frozen in the revision that first adds the mark
S2="$T/since-r2"; mkdir -p "$S2/reviews"; git -C "$S2" init -q; echo "# review" > "$S2/reviews/stage-1.md"
cp "$T/s37-lead.yml" "$S2/state.yml"; git -C "$S2" add -A; c "$S2" base
r2since() {  # $1 label, $2 python change on q (the questions), $3 expected message
  python3 -I - "$S2/state.yml" "$2" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); q = d["questions"]
q[0].update(superseded_by="Q-03", superseded_ref="D-21"); exec(sys.argv[2])
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY2
  run "$tool" lint "$S2/state.yml" --since HEAD --decisions "$R37"
  [ $code -eq 1 ] && grep -qF "$3" <<<"$out" && ok "r2 since: first mark with $1" || ko "r2 since $1: exit $code: $out"
  git -C "$S2" checkout -q -- state.yml
}
r2since "the question reworded" 'q[0]["question"] = "x"' "question Q-01: G12 question changed since HEAD on a question superseded in the same change"
r2since "blocks changed" 'q[0]["blocks"] = [6]' "question Q-01: G12 blocks changed since HEAD on a question superseded in the same change"
r2since "a new answer_ref and actor" 'q[0].update(answer_ref="D-40", answered_by={"name": "Dana Lee", "role": "owner"})' \
  "question Q-01: G12 answer_ref, answered_by changed since HEAD on a question superseded in the same change"
r2since "the actor changed" 'q[0]["answered_by"] = {"name": "Dana Lee", "role": "owner"}' \
  "question Q-01: G12 answered_by changed since HEAD on a question superseded in the same change"
r2since "an open question answered" 'q[1].update(superseded_by="Q-03", superseded_ref="D-22", answer_ref="D-24", answered_by={"name": "Dana Lee", "role": "owner"})' \
  "question Q-02: G12 answer_ref, answered_by changed since HEAD on a question superseded in the same change"
python3 -I - "$S2/state.yml" <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["questions"].append({"id": "Q-05", "question": "z", "to": "owner", "blocks": [], "superseded_by": "Q-03", "superseded_ref": "D-23"})
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY2
run "$tool" lint "$S2/state.yml" --since HEAD --decisions "$R37"
! grep -q "question Q-05: G12" <<<"$out" && ok "r2 since: a question created with a mark has creation-time checks only" || ko "r2 since created: exit $code: $out"
git -C "$S2" checkout -q -- state.yml


# The form rule for answers (G17) and for acceptance.by (G18), read by every consumer: lint, check,
# acceptance and summary. Rows: a current free-text answer; free text kept on a settled superseded
# question (history); free text frozen on a superseded question whose replacement is open
# (provisional, not refused); a free-text last answer of a chain; an actor recovered from the
# register. Each row runs every consumer with the register given.
MX="$T/matrix"; mkdir -p "$MX"
printf '| ID | Decision | Decided by |\n|---|---|---|\n| D-06 | x | product owner |\n| D-07 | x | platform owner |\n| D-40 | x | Dana Lee |\n| D-41 | replace Q-01 by Q-02 | Dana Lee |\n| D-42 | y | Dana Lee |\n' > "$MX/dec.md"
python3 -I - "$MX" <<'PY2'
import copy, sys, yaml
T = sys.argv[1]
st = [{"number": n, "status": "confirmed", "confirmed_by": "lead", "confirmed_on": f"2026-02-0{n}",
       "decision_ref": f"D-2{n}", "reviews": []} for n in range(1, 7)]
base = {"scope": {"decision_ref": "D-01", "access_granted_on": "2026-01-05"}, "stages": st,
        "questions": [{"id": "Q-01", "question": "x", "to": "owner", "blocks": [3], "answer_ref": "D-06",
                       "answered_by": "product owner"}]}
OWNER = {"name": "Dana Lee", "role": "owner"}
def write(name, state, change=None, extra=None):
    d = copy.deepcopy(base)
    if change:
        change(d)
    d["acceptance"] = {"state": state, "on": "2026-03-01", "decision_ref": "D-40", "by": OWNER, **(extra or {})}
    if state == "technically_complete":
        d["acceptance"] = {"state": state}
    yaml.safe_dump(d, open(f"{T}/{name}.yml", "w"), sort_keys=False)
def mark(d, answer=None):
    d["questions"][0].update(superseded_by="Q-02", superseded_ref="D-41")
    q2 = {"id": "Q-02", "question": "y", "to": "owner", "blocks": []}
    if answer is not None:
        q2.update(answer_ref="D-42", answered_by=answer)
    d["questions"].append(q2)
write("current", "validated")
write("history", "validated", lambda d: mark(d, OWNER))
write("frozen", "technically_complete", lambda d: mark(d))
write("frozen-validated", "validated", lambda d: mark(d))
write("terminal", "validated", lambda d: mark(d, "Dana Lee"))
write("register", "validated", lambda d: d["questions"][0].pop("answered_by"))
write("by-text", "validated", lambda d: d["questions"][0].update(answered_by=OWNER), {"by": "Dana Lee, sponsor"})
write("by-text-tc", "technically_complete", lambda d: d["questions"][0].update(answered_by=OWNER))
d = yaml.safe_load(open(f"{T}/by-text-tc.yml")); d["acceptance"]["by"] = "Dana Lee, sponsor"
yaml.safe_dump(d, open(f"{T}/by-text-tc.yml", "w"), sort_keys=False)
# a combined engagement: the observability file sound, the SRE file with a free-text answer or a register actor
for name, by in (("free", "platform owner"), ("reg", None)):
    o = copy.deepcopy(base); o["questions"][0]["answered_by"] = OWNER; o["scope"]["combined"] = True
    o["acceptance"] = {"state": "validated", "on": "2026-03-01", "decision_ref": "D-40", "by": OWNER,
                       "other_type_checked": "2026-03-01", "other_type_provisional_checked": "2026-03-01"}
    r = copy.deepcopy(base); r["assessment"] = "sre"; r["scope"]["combined"] = True
    r["questions"][0]["answer_ref"] = "D-07"
    if by is None:
        r["questions"][0].pop("answered_by")
    else:
        r["questions"][0]["answered_by"] = by
    import os; os.makedirs(f"{T}/c-{name}/sre", exist_ok=True)
    yaml.safe_dump(o, open(f"{T}/c-{name}/engagement-state.yml", "w"), sort_keys=False)
    yaml.safe_dump(r, open(f"{T}/c-{name}/sre/engagement-state.yml", "w"), sort_keys=False)
PY2
printf '# Observability assessment — summary\n\nProject: Demo · Version: abc1234 · Date: 2026-03-01 · Stages accepted: 1–6 ·\nDocument status: draft\nTargets and verdicts: %s\nAcceptance: %s\n\n## 1. Answer\n\nText.\n' \
  "the client's" "validated by the client's owners" > "$MX/sum-v.md"
printf '# Observability assessment — summary\n\nProject: Demo · Version: abc1234 · Date: 2026-03-01 · Stages accepted: 1–6 ·\nDocument status: draft\nTargets and verdicts: %s\nAcceptance: %s\n\n## 1. Answer\n\nText.\n' \
  "not yet the client's" "technically complete" > "$MX/sum-tc.md"
printf '# Observability assessment — summary\n\nProject: Demo · Version: abc1234 · Date: 2026-03-01 · Stages accepted: observability 1–6, SRE 1–6 ·\nDocument status: draft\nTargets and verdicts: %s\nAcceptance: %s\n\n## 1. Answer\n\nText.\n' \
  "the client's" "validated by the client's owners" > "$MX/sum-c.md"
mx() {  # $1 row, $2 summary file, $3 expected exits "lint check acceptance summary", $4 a pattern each failing consumer prints, or -
  local f="$MX/$1.yml" got="" c
  for c in lint check acceptance summary; do
    case $c in
      lint) run "$tool" lint "$f" --decisions "$MX/dec.md" ;;
      check) run "$tool" check "$f" 6 --decisions "$MX/dec.md" ;;
      acceptance) run "$tool" acceptance "$f" --decisions "$MX/dec.md" ;;
      summary) run "$tool" summary "$MX/$2" "$f" --decisions "$MX/dec.md" ;;
    esac
    got="$got${got:+ }$code"
    if [ $code -ne 0 ] && [ "$4" != - ] && ! grep -qE "$4" <<<"$out"; then got="$got(no match)"; fi
    if [ $code -eq 0 ] && grep -q "is free text" <<<"$out"; then got="$got(free text named)"; fi
  done
  [ "$got" = "$3" ] && ok "matrix $1: lint, check, acceptance, summary exit $3" || ko "matrix $1: want $3, got $got: $out"
}
mx current sum-v.md "1 1 1 1" "G17 answered_by is free text \('product owner'\)"
mx history sum-v.md "0 0 0 0" -
mx frozen sum-tc.md "0 0 0 0" -
mx frozen-validated sum-v.md "1 1 1 1" "free text frozen on a superseded question|the state file has errors"
run "$tool" lint "$MX/frozen-validated.yml" --decisions "$MX/dec.md"
grep -q "outstanding provisional answer Q-01 .*It is frozen (G12) and is not changed: answer the question that replaces it" <<<"$out" \
  && ! grep -q "Supersede it with a new decision ref" <<<"$out" \
  && ok "matrix frozen: G18 points to answering the replacement, not to changing the frozen record" || ko "matrix frozen advice: $out"
# frozen to settled under --since: the replacement is answered, the superseded question's free text
# is left byte for byte as it was; no G12, no G17
FS="$T/frozen-since"; mkdir -p "$FS"; git -C "$FS" init -q
cp "$MX/frozen.yml" "$FS/state.yml"; git -C "$FS" add state.yml; git -C "$FS" -c user.name=t -c user.email=t@t commit -q -m frozen
python3 -I - "$FS/state.yml" <<'PY2'
import sys
p = sys.argv[1]; t = open(p).read()
old = "- id: Q-02\n  question: y\n  to: owner\n  blocks: []\n"
assert t.count(old) == 1, t
t = t.replace(old, old + "  answer_ref: D-42\n  answered_by:\n    name: Dana Lee\n    role: owner\n")
open(p, "w").write(t)
PY2
q01() { python3 -I -c 'import sys; t = open(sys.argv[1]).read(); print(t[t.index("- id: Q-01"):t.index("- id: Q-02")])' "$1"; }
before="$(git -C "$FS" show HEAD:state.yml > "$FS/old.yml"; q01 "$FS/old.yml")"; after="$(q01 "$FS/state.yml")"
run "$tool" lint "$FS/state.yml" --since HEAD --decisions "$MX/dec.md"
[ $code -eq 0 ] && ! grep -qE " G1[27] " <<<"$out" && ! grep -q "W03" <<<"$out" && [ "$before" = "$after" ] \
  && grep -q "answered_by: product owner" <<<"$after" \
  && ok "since: frozen to settled when the replacement is answered, the free-text record unchanged; no G12 or G17" \
  || ko "since frozen to settled: exit $code: $out"
mx terminal sum-v.md "1 1 1 1" "G17 answered_by is free text \('Dana Lee'\)"
mx register sum-v.md "0 0 0 0" -
mx by-text sum-v.md "1 1 1 1" "G18 by is free text \('Dana Lee, sponsor'\)"
mx by-text-tc sum-tc.md "1 1 1 1" "G18 by is free text \('Dana Lee, sponsor'\)"
run "$tool" lint "$MX/frozen.yml" --decisions "$MX/dec.md"
grep -q "question Q-01: W03 answered in free text on a superseded question, kept as recorded ('product owner')" <<<"$out" \
  && ! grep -q "G17" <<<"$out" && ok "matrix frozen: W03 names the frozen answer as provisional, no G17" || ko "matrix frozen W03: $out"
run "$tool" lint "$MX/terminal.yml" --decisions "$MX/dec.md"
grep -q "question Q-01: G09 its chain ends at Q-02, and its answer has no actor that passes G17" <<<"$out" \
  && ok "matrix terminal: a free-text last answer settles nothing (G09)" || ko "matrix terminal G09: $out"
run "$tool" lint "$MX/history.yml"
[ $code -eq 1 ] && grep -q "question Q-01: W03 answered in free text on a superseded question" <<<"$out" \
  && grep -q "G18 outstanding provisional answer Q-01" <<<"$out" && ! grep -q " G17 " <<<"$out" \
  && ok "matrix history without the register: not settled, so frozen and provisional (validated waits), not refused as free text" || ko "matrix history no register: exit $code: $out"
for v in free reg; do
  want=1; [ $v = reg ] && want=0
  run "$tool" acceptance "$MX/c-$v/engagement-state.yml" "$MX/c-$v/sre/engagement-state.yml" --decisions "$MX/dec.md"; a=$code
  run "$tool" summary "$MX/sum-c.md" "$MX/c-$v/engagement-state.yml" "$MX/c-$v/sre/engagement-state.yml" --decisions "$MX/dec.md"; s=$code
  run "$tool" lint "$MX/c-$v/sre/engagement-state.yml" --decisions "$MX/dec.md"; l=$code
  [ "$a $s $l" = "$want $want $want" ] && ok "matrix combined, SRE answer $v: acceptance, summary and lint of the SRE file exit $want" \
    || ko "matrix combined $v: acceptance $a, summary $s, lint $l: $out"
done

exit $fail
