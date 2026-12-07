#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/maturity.py: the worked example passes; each rule has a fixture that trips it.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tool="$here/../maturity.py"
fx="$here/fixtures/maturity"
fail=0

out="$("$tool" "$here/../../example/maturity.yml")" || { echo "✗ worked example: expected exit 0"; exit 1; }
grep -q '^\*\*Distribution:\*\* 1 dimension at 1, 4 at 2, 8 not scored$' <<<"$out" \
  || { echo "✗ worked example: distribution line"; fail=1; }
grep -qi 'average' <<<"$out" && { echo "✗ worked example: prints an average"; fail=1; }
grep -q '| 4 Error semantics | 2 (partial 3) |' <<<"$out" || { echo "✗ worked example: partial cell"; fail=1; }
grep -q 'Operational analytics |' <<<"$out" && { echo "✗ worked example: N/A shown in the profile"; fail=1; }
grep -q '^\*\*Block the next step:\*\* 4 Error semantics; 6 Business outcome data; 7 SLOs$' <<<"$out" \
  || { echo "✗ worked example: blocks line"; fail=1; }
grep -q '^\*\*Model:\*\* observability, version 2$' <<<"$out" || { echo "✗ worked example: model line"; fail=1; }
[ $fail -eq 0 ] && echo "✓ worked example"

for f in "$fx"/fail-M*.yml; do
  rule="$(basename "$f" .yml)"; rule="${rule#fail-}"
  set +e; err="$("$tool" --check "$f" 2>&1)"; code=$?; set -e
  if [ $code -eq 1 ] && grep -q " $rule " <<<"$err"; then echo "✓ $rule"
  else echo "✗ $rule: exit $code, output: $err"; fail=1; fi
done

set +e; err="$("$tool" --check "$fx/warn-W01.yml" 2>&1)"; code=$?; set -e
if [ $code -eq 0 ] && grep -q ' W01 ' <<<"$err"; then echo "✓ W01 (warning, exit 0)"
else echo "✗ W01: exit $code, output: $err"; fail=1; fi

# Model versions (method/maturity-model.md, "Model versions")
out="$("$tool" "$fx/v2-pass.yml" 2>&1)" || { echo "✗ v2: expected exit 0"; fail=1; }
grep -q '^\*\*Criteria N/A:\*\* 2 Telemetry coverage: level 4: profiling — managed service with no code to profile (platform owner, kick-off)$' <<<"$out" \
  && echo "✓ v2: criteria N/A in the profile" || { echo "✗ v2 criteria N/A: $out"; fail=1; }
grep -q 'W0' <<<"$out" && { echo "✗ v2: unexpected warning: $out"; fail=1; }
set +e; err="$("$tool" --check "$fx/v1-W02.yml" 2>&1)"; code=$?; set -e
[ $code -eq 0 ] && grep -q ' W02 ' <<<"$err" && echo "✓ v1: checked against the v1 table, W02" || { echo "✗ v1 W02: exit $code, $err"; fail=1; }
set +e; err="$("$tool" --check "$here/../../templates/maturity.yml" 2>&1)"; set -e
grep -q -e ' M02 ' -e ' M17 ' -e ' W02 ' <<<"$err" && { echo "✗ template: numbers or ids: $err"; fail=1; } || echo "✓ template: v2 numbers and ids"
mig="$("$tool" --migrate "$fx/v1-W02.yml" 2>/dev/null)" || { echo "✗ migrate: expected exit 0"; fail=1; }
m="$(mktemp)"; printf '%s\n' "$mig" > "$m"
got="$(python3 -c 'import sys,yaml; d=yaml.safe_load(open(sys.argv[1])); print(d["model_version"], " ".join("%s:%s:%s" % (x["number"], x["id"], x["status"]) for x in d["dimensions"]))' "$m")"
want="2 3:pipeline_signal_quality:not_scored 4:error_semantics:scored 8:alert_quality:not_scored 10:outside_in:not_scored 12:data_governance:not_scored 13:telemetry_cost:not_scored 14:operational_analytics:na"
[ "$got" = "$want" ] && echo "✓ migrate: numbers, ids, re-scored and split dimensions" || { echo "✗ migrate: $got"; fail=1; }
grep -q "version 1 dimension 7 was 4, a note only" "$m" && grep -q "version 1: 3, a note only" "$m" \
  && echo "✓ migrate: the v1 score kept as a note only" || { echo "✗ migrate notes"; fail=1; }
"$tool" --check "$m" 2>/dev/null && echo "✓ migrate: the output passes the check" || { echo "✗ migrate output fails the check"; fail=1; }
set +e; "$tool" --migrate "$m" >/dev/null 2>&1; code=$?; set -e
[ $code -eq 2 ] && echo "✓ migrate: refuses a v2 file" || { echo "✗ migrate v2: exit $code"; fail=1; }
rm -f "$m"
mig="$("$tool" --migrate "$here/../../example/maturity.yml" 2>/dev/null || true)"; [ -z "$mig" ] && echo "✓ migrate: the v2 example is refused" || { echo "✗ migrate example"; fail=1; }

# Stricter checks (review of model v2)
chk() { set +e; err="$("$tool" --check "$fx/$1" 2>&1)"; code=$?; set -e; }
chk missing-id-M17.yml; [ $code -eq 1 ] && grep -q " M17 every dimension of model version 2 carries its id: 'alert_quality'" <<<"$err" \
  && echo "✓ M17: a v2 dimension without its id" || { echo "✗ M17 missing id: $err"; fail=1; }
chk v1-na-criteria.yml; [ $code -eq 1 ] && grep -q ' M18 na_criteria come with model_version: 2' <<<"$err" \
  && echo "✓ M18: no na_criteria in a v1 file" || { echo "✗ M18 v1: $err"; fail=1; }
chk fail-version-float.yml; [ $code -eq 1 ] && grep -q ' M16 ' <<<"$err" && echo "✓ M16: model_version 2.0 refused" || { echo "✗ M16 float: $err"; fail=1; }
chk fail-types.yml
[ $code -eq 1 ] && grep -q 'dimension True: M02' <<<"$err" && grep -q 'na_criteria\[0\]: M18' <<<"$err" \
  && grep -q 'dimension 2: M08' <<<"$err" && grep -q 'dimension 2: M09' <<<"$err" && ! grep -q Traceback <<<"$err" \
  && echo "✓ strict integers; the evidence and confidence caps read partial_level" || { echo "✗ types: $err"; fail=1; }

# Dimension 15 (optional, added within version 2): absent is valid, present is checked like the others
grep -q 'number: 15' "$fx/v2-pass.yml" && { echo "✗ v2-pass.yml should leave dimension 15 out"; fail=1; }
"$tool" --check "$fx/v2-pass.yml" 2>/dev/null && echo "✓ 15: a version 2 file without dimension 15 passes" || { echo "✗ 15 absent"; fail=1; }
out="$("$tool" "$fx/v2-15-scored.yml" 2>&1)" && grep -q '^| 15 AI and LLM system observability | 4 |' <<<"$out" && ! grep -q 'W0' <<<"$out" \
  && echo "✓ 15: scored, in the profile" || { echo "✗ 15 scored: $out"; fail=1; }
chk v2-15-na.yml; [ $code -eq 0 ] && ! grep -q ' W01 ' <<<"$err" && echo "✓ 15: N/A without agreed_by, no W01 (optional)" || { echo "✗ 15 N/A: exit $code, $err"; fail=1; }
chk warn-W01.yml; grep -q ' W01 N/A outside optional dimensions 14, 15:' <<<"$err" && echo "✓ W01 names both optional dimensions" || { echo "✗ W01 text: $err"; fail=1; }
chk fail-15-id-M17.yml; [ $code -eq 1 ] && grep -q " M17 every dimension of model version 2 carries its id: 'ai_llm_systems' for dimension 15" <<<"$err" \
  && echo "✓ M17: dimension 15 with another dimension's id" || { echo "✗ 15 M17: $err"; fail=1; }
chk fail-M02.yml; grep -q ' M02 number must be 1-15' <<<"$err" && echo "✓ M02: version 2 runs to 15" || { echo "✗ M02 range: $err"; fail=1; }
mig="$("$tool" --migrate "$fx/v1-W02.yml" 2>/dev/null)"
python3 -c 'import sys,yaml; d=yaml.safe_load(sys.stdin); n=[x["number"] for x in d["dimensions"]]; sys.exit(0 if n and 15 not in n else 1)' <<<"$mig" \
  && echo "✓ migrate: dimension 15 not in the migrated dimensions (absent, not assessed)" || { echo "✗ migrate wrote dimension 15"; fail=1; }
f15="$(mktemp)"; awk '{print} /^dimensions:$/ {print "  - {number: 15, status: na, reason: none}"}' "$fx/v1-W02.yml" > "$f15"
set +e; err="$("$tool" --check "$f15" 2>&1)"; code=$?; set -e; rm -f "$f15"
[ $code -eq 1 ] && grep -q 'dimension 15: M02 number must be 1-12' <<<"$err" && echo "✓ 15 in an implicit version 1 file is M02" || { echo "✗ v1 with 15: exit $code, $err"; fail=1; }
f15="$(mktemp)"; awk '{print} /^dimensions:$/ {print "  - {number: 15, status: na, reason: none, agreed_by: sponsor}"}' "$fx/sre-pass.yml" > "$f15"
set +e; err="$("$tool" --check "$f15" 2>&1)"; code=$?; set -e; rm -f "$f15"
[ $code -eq 1 ] && grep -q 'dimension 15: M02 number must be 1-10' <<<"$err" && echo "✓ 15 in an SRE file is M02" || { echo "✗ sre with 15: exit $code, $err"; fail=1; }
out="$("$tool" "$fx/v2-15-not-scored.yml" 2>&1)" && grep -q '^| 15 AI and LLM system observability | not scored | no read access to the evaluation store yet |' <<<"$out" \
  && grep -q '^\*\*Distribution:\*\* 1 dimension at 2, 1 not scored$' <<<"$out" && echo "✓ 15: not_scored is valid and shown" || { echo "✗ 15 not_scored: $out"; fail=1; }
out="$("$tool" "$here/../../example/maturity.yml")"
! grep -q '^| 15 ' <<<"$out" && ! grep -q 'AI and LLM' <<<"$out" && grep -q '^\*\*Distribution:\*\* 1 dimension at 1, 4 at 2, 8 not scored$' <<<"$out" \
  && echo "✓ 15: an older version 2 profile without 15 gets no new row; distribution unchanged" || { echo "✗ older v2 profile changed"; fail=1; }
# M19 (backlog 35; warning W04 until 0.22.0, announced there): a criterion N/A on a dimension the
# file does not list is an error, whichever dimension; the profile is not printed.
for f in fail-15-M19.yml fail-M19.yml; do
  chk "$f"; n="$(sed -n 's/.*dimension: \([0-9]*\),.*/\1/p' "$fx/$f")"
  [ $code -eq 1 ] && grep -q "na_criteria\[0\]: M19 a criterion N/A refers to dimension $n, which the file does not list" <<<"$err" \
    && ! grep -q ' W04 ' <<<"$err" && echo "✓ M19 (error, exit 1): a criterion N/A on dimension $n, absent from the file; no W04" \
    || { echo "✗ M19 $f: exit $code, $err"; fail=1; }
done
set +e; out="$("$tool" "$fx/fail-M19.yml" 2>/dev/null)"; code=$?; set -e
[ $code -eq 1 ] && [ -z "$out" ] && echo "✓ M19: no profile is printed for the file" || { echo "✗ M19 profile: exit $code, $out"; fail=1; }
chk v2-pass.yml; [ $code -eq 0 ] && ! grep -q -e ' M19 ' -e ' W04 ' <<<"$err" && echo "✓ M19 not raised when the criterion's dimension is listed" || { echo "✗ M19 positive: $err"; fail=1; }
# Restated: the dimension listed, with any status, and the exclusion kept.
m19="$(mktemp)"
awk '{print} /^dimensions:$/ {print "  - {number: 2, id: telemetry_coverage, status: na, reason: managed service only, agreed_by: \"platform owner, kick-off\"}"}' "$fx/fail-M19.yml" > "$m19"
set +e; out="$("$tool" "$m19" 2>&1)"; code=$?; set -e
[ $code -eq 0 ] && ! grep -q ' M19 ' <<<"$out" && grep -q '^\*\*Criteria N/A:\*\* 2 Telemetry coverage: level 4: profiling' <<<"$out" \
  && echo "✓ M19 restated: the dimension listed (N/A, agreed) passes and keeps the criterion N/A" || { echo "✗ M19 listed na: exit $code, $out"; fail=1; }
awk '{print} /^dimensions:$/ {print "  - {number: 2, id: telemetry_coverage, status: not_scored, reason: no read access yet}"}' "$fx/fail-M19.yml" > "$m19"
set +e; err="$("$tool" --check "$m19" 2>&1)"; code=$?; set -e; rm -f "$m19"
[ $code -eq 0 ] && ! grep -q ' M19 ' <<<"$err" && echo "✓ M19 restated: the dimension listed not_scored passes" || { echo "✗ M19 listed not_scored: exit $code, $err"; fail=1; }
set +e; err="$("$tool" --pair "$fx/pair-obs-v1.yml" "$fx/pair-sre-ref15.yml" 2>&1)"; code=$?; set -e
[ $code -eq 1 ] && grep -q 'dimension 5: P02 refers_to observability/ai_llm_systems is not a dimension of observability version 1' <<<"$err" \
  && echo "✓ pair: observability/ai_llm_systems against a version 1 file is P02" || { echo "✗ pair 15 v1: exit $code, $err"; fail=1; }
set +e; err="$("$tool" --pair "$fx/pair-obs.yml" "$fx/pair-sre-ref15.yml" 2>&1)"; code=$?; set -e
[ $code -eq 1 ] && grep -q 'dimension 5: P02 refers_to observability/15, which is not scored in' <<<"$err" \
  && echo "✓ pair: a reference to 15 where the version 2 file leaves it out is P02" || { echo "✗ pair 15 absent: exit $code, $err"; fail=1; }

# Template: the 15 numbers and ids (placeholders aside)
python3 - "$here/../maturity.py" "$here/../../templates/maturity.yml" <<'PY' && echo "✓ template: 15 numbers with their ids, model_version 2" || { echo "✗ template ids"; fail=1; }
import importlib.util, sys, yaml
spec = importlib.util.spec_from_file_location("m", sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
d = yaml.safe_load(open(sys.argv[2]))
assert d["model_version"] == 2
assert [(x["number"], x["id"]) for x in d["dimensions"]] == sorted(m.IDS.items())
PY

# Migration across every changed-level boundary, explicit model_version: 1 (python drives the tool)
python3 - "$tool" <<'PY' || fail=1
import subprocess, sys, tempfile, yaml, os
tool = sys.argv[1]; bad = 0
def run(dims, extra=None):
    doc = {"model_version": 1, "scope": {"journeys": ["j"], "services": ["s"]}, "dimensions": dims}
    doc.update(extra or {})
    with tempfile.NamedTemporaryFile("w", suffix=".yml", delete=False) as f:
        yaml.safe_dump(doc, f); path = f.name
    p = subprocess.run([tool, "--migrate", path], capture_output=True, text=True); os.unlink(path)
    return p.returncode, (yaml.safe_load(p.stdout) if p.returncode == 0 else None), p.stderr
def ev(level):
    return [{"type": "export" if level > 2 else "interview", "ref": f"E-{level}"}]
def by(new, n):
    return next(x for x in new["dimensions"] if x["number"] == n)
for v1, v2, first in ((2, 2, 4), (4, 5, 4), (7, 8, 4), (9, 10, 3)):
    for level in (first - 1, first):
        rc, new, err = run([{"number": v1, "status": "scored", "level": level, "evidence": ev(level),
                             "confidence": "high", "blocks_next_step": True}])
        x = by(new, v2) if rc == 0 else None
        if level < first:
            ok = x and x["status"] == "scored" and x["level"] == level and x["evidence"] == ev(level)
        else:
            ok = (x and x["status"] == "not_scored" and "level" not in x and x.get("blocks_next_step") is True
                  and x["v1_record"]["evidence"] == ev(level) and x["v1_record"]["number"] == v1)
        print(("✓" if ok else "✗") + f" migrate v1 {v1} level {level} -> v2 {v2}: {'carried' if level < first else 're-scored, v1 evidence kept'}")
        bad |= not ok
rc, new, _ = run([{"number": 9, "status": "partial", "level": 2, "partial_level": 3, "coverage": "level 3 on 1 of 2",
                   "evidence": ev(3), "confidence": "high"}])
ok = rc == 0 and by(new, 10)["status"] == "not_scored"; bad |= not ok
print(("✓" if ok else "✗") + " migrate: a partial score counts by its partial level")
rc, new, _ = run([{"number": 11, "status": "na", "reason": "no telemetry spend of its own", "agreed_by": "sponsor",
                   "blocks_next_step": True}])
ok = rc == 0 and all(by(new, n)["status"] == "not_scored" and "blocks_next_step" not in by(new, n)
                     and by(new, n)["v1_record"]["agreed_by"] == "sponsor" for n in (12, 13))
bad |= not ok
print(("✓" if ok else "✗") + " migrate: v1 11 N/A becomes two not_scored dimensions, the agreement kept as a note")
# A version 1 partial keeps the rule it was written under: the cap reads the scored level only.
# Migration takes it, and re-scores it when its partial level is above what version 2 allows.
old_partial = {"number": 1, "status": "partial", "level": 2, "partial_level": 4, "coverage": "level 4 on 1 of 3",
               "evidence": [{"type": "interview", "ref": "E-001"}], "confidence": "low"}
rc, new, err = run([old_partial])
x = by(new, 1) if rc == 0 else None
ok = (x and x["status"] == "not_scored" and "M08" in x["reason"] and x["v1_record"]["partial_level"] == 4)
bad |= not ok
print(("✓" if ok else "✗") + " migrate: a v1 partial above the version 2 evidence cap is taken and re-scored, not refused")
# Each cap on its own decides (v1 dimension 1, criteria unchanged): partial 4 by evidence and confidence
for evt, conf, level, partial, rescored in (("interview", "high", 2, 4, True), ("export", "low", 2, 4, True),
                                            ("export", "high", 2, 4, False), ("interview", "low", 1, 2, False)):
    rc, new, _ = run([{"number": 1, "status": "partial", "level": level, "partial_level": partial,
                       "coverage": "on 1 of 3", "evidence": [{"type": evt, "ref": "E-1"}], "confidence": conf,
                       "blocks_next_step": True}])
    x = by(new, 1) if rc == 0 else None
    ok = x is not None and x.get("blocks_next_step") is True and (
        (x["status"] == "not_scored" and x["v1_record"]["partial_level"] == partial) if rescored
        else (x["status"] == "partial" and x["partial_level"] == partial))
    bad |= not ok
    print(("✓" if ok else "✗") + f" migrate: partial {partial}, {evt}, {conf} confidence -> "
          + ("re-scored, blocks_next_step kept" if rescored else "carried"))
# Invalid input never migrates: exit 1, the rule named, nothing printed
for label, dims, extra, rule in (
        ("a dimension outside 1-12", [{"number": 13, "status": "not_scored", "reason": "r"}], None, "M02"),
        ("an invalid score on a changed dimension",
         [{"number": 7, "status": "scored", "level": 4, "evidence": ev(2), "confidence": "high"}], None, "M08"),
        ("criterion N/A in a version 1 file", [{"number": 1, "status": "not_scored", "reason": "r"}],
         {"na_criteria": [{"dimension": 1}]}, "M18")):
    doc = {"model_version": 1, "scope": {"journeys": ["j"], "services": ["s"]}, "dimensions": dims}
    doc.update(extra or {})
    with tempfile.NamedTemporaryFile("w", suffix=".yml", delete=False) as f:
        yaml.safe_dump(doc, f); path = f.name
    p = subprocess.run([tool, "--migrate", path], capture_output=True, text=True); os.unlink(path)
    ok = p.returncode == 1 and p.stdout == "" and f" {rule} " in p.stderr
    bad |= not ok
    print(("✓" if ok else "✗") + f" migrate refuses {label} ({rule}), nothing printed")
sys.exit(1 if bad else 0)
PY
mig_err="$(mktemp)"; trap 'rm -f "$mig_err"' EXIT
set +e; out="$("$tool" --migrate "$fx/v1-dup.yml" 2>"$mig_err")"; code=$?; set -e
[ $code -eq 1 ] && [ -z "$out" ] && grep -q ' M03 ' "$mig_err" && echo "✓ migrate: an invalid v1 file is refused, nothing printed" \
  || { echo "✗ migrate invalid: exit $code, $(cat "$mig_err")"; fail=1; }

# The partial-level cap (0.20.0): version 1 keeps its rule, version 2 and SRE apply the new one
partial='- {number: 1, status: partial, level: 2, partial_level: 4, coverage: "level 4 on 1 of 3", evidence: [{type: interview, ref: E-001}], confidence: low}'
for case in "1:0" "sre:1"; do
  f="$(mktemp)"
  if [ "${case%%:*}" = 1 ]; then printf 'model_version: 1\nscope: {journeys: [j], services: [s]}\ndimensions:\n%s\n' "$partial" > "$f"
  else printf 'model: sre\nscope: {journeys: [j], services: [s]}\ndimensions:\n%s\n' "$partial" > "$f"; fi
  set +e; err="$("$tool" --check "$f" 2>&1)"; code=$?; set -e; rm -f "$f"
  want="${case##*:}"
  if [ "$want" = 0 ] && [ $code -eq 0 ] && ! grep -q ' M08 ' <<<"$err"; then echo "✓ a version 1 partial is checked as it was written (the scored level)"
  elif [ "$want" = 1 ] && [ $code -eq 1 ] && grep -q ' M08 ' <<<"$err" && grep -q ' M09 ' <<<"$err"; then echo "✓ sre: the partial level is capped (M08, M09)"
  else echo "✗ partial cap ${case%%:*}: exit $code, $err"; fail=1; fi
done

# SRE: no model_version at all (M16), whatever its value
for v in 1 true 1.0 2; do
  f="$(mktemp)"; sed "1i\\
model_version: $v
" "$fx/sre-pass.yml" > "$f"
  set +e; err="$("$tool" --check "$f" 2>&1)"; code=$?; set -e; rm -f "$f"
  [ $code -eq 1 ] && grep -q ' M16 the SRE model has one version' <<<"$err" && echo "✓ sre: model_version: $v is M16" \
    || { echo "✗ sre model_version $v: exit $code, $err"; fail=1; }
done

# model: sre (tools/maturity.md, "Models")
out="$("$tool" "$fx/sre-pass.yml")" || { echo "✗ sre: expected exit 0"; fail=1; }
grep -q '^| 6 Change safety | 3 |' <<<"$out" && echo "✓ sre: SRE names in the profile" || { echo "✗ sre: profile"; fail=1; }
set +e; err="$("$tool" --check "$fx/sre-fail-M02.yml" 2>&1)"; code=$?; set -e
[ $code -eq 1 ] && grep -q ' M02 number must be 1-10' <<<"$err" && echo "✓ sre: M02 above 10" || { echo "✗ sre M02: $err"; fail=1; }
set +e; err="$("$tool" --check "$fx/sre-warn-W01.yml" 2>&1)"; code=$?; set -e
[ $code -eq 0 ] && grep -q ' W01 ' <<<"$err" && echo "✓ sre: W01 on any N/A" || { echo "✗ sre W01: exit $code, $err"; fail=1; }

# --pair: the overlap table
set +e; err="$("$tool" --pair "$fx/pair-obs.yml" "$fx/pair-sre.yml" 2>&1)"; code=$?; set -e
[ $code -eq 0 ] && echo "✓ pair: clean (releases scored in both)" || { echo "✗ pair clean: exit $code, $err"; fail=1; }
for rule in P01 P02; do
  set +e; err="$("$tool" --pair "$fx/pair-obs.yml" "$fx/pair-fail-$rule.yml" 2>&1)"; code=$?; set -e
  if [ $code -eq 1 ] && grep -q " $rule " <<<"$err" && [ "$(wc -l <<<"$err")" -eq 1 ]; then echo "✓ $rule"
  else echo "✗ $rule: exit $code, output: $err"; fail=1; fi
done
set +e; err="$("$tool" --pair "$fx/pair-obs-v1.yml" "$fx/pair-sre-v1.yml" 2>&1)"; code=$?; set -e
[ $code -eq 0 ] && grep -q ' W03 refers_to observability/6 by number, read in observability version 1' <<<"$err" \
  && echo "✓ pair v1: numbers read in version 1, W03" || { echo "✗ pair v1: exit $code, $err"; fail=1; }
set +e; err="$("$tool" --pair "$fx/pair-obs-v1.yml" "$fx/pair-sre.yml" 2>&1)"; code=$?; set -e
[ $code -eq 1 ] && grep -q ' P02 refers_to observability/slos is not a dimension of observability version 1' <<<"$err" \
  && echo "✓ pair: an id against a v1 file is P02" || { echo "✗ pair id v1: exit $code, $err"; fail=1; }
set +e; err="$("$tool" --pair "$fx/pair-obs-v2-stale.yml" "$fx/pair-sre-v1.yml" 2>&1)"; code=$?; set -e
[ $code -eq 1 ] && grep -q 'dimension 2: P03 refers_to observability/6: for this topic the counterpart is observability/slos' <<<"$err" \
  && grep -q 'dimension 3: P03 refers_to observability/7: for this topic the counterpart is observability/alert_quality' <<<"$err" \
  && echo "✓ P03: a v1 number against a migrated file points at the wrong topic" || { echo "✗ P03: exit $code, $err"; fail=1; }
set +e; err="$("$tool" --pair "$fx/fail-version-float.yml" "$fx/pair-sre.yml" 2>&1)"; code=$?; set -e
[ $code -eq 1 ] && ! grep -q Traceback <<<"$err" && echo "✓ pair: a bad model_version is an error, not a crash" || { echo "✗ pair bad version: $err"; fail=1; }
set +e; "$tool" --pair "$fx/pair-obs.yml" "$fx/fail-M15.yml" 2>/dev/null; code=$?; set -e
[ $code -eq 2 ] && echo "✓ pair: two observability files exit 2" || { echo "✗ pair same model: exit $code"; fail=1; }

set +e; "$tool" --check "$fx/does-not-exist.yml" 2>/dev/null; code=$?; set -e
[ $code -eq 2 ] && echo "✓ unreadable file exits 2" || { echo "✗ unreadable file: exit $code"; fail=1; }

exit $fail
