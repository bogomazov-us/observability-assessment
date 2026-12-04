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
grep -q "version 1 dimension 7 was 4" "$m" && grep -q "version 1 score 3, a note only" "$m" \
  && echo "✓ migrate: the v1 score kept as a note only" || { echo "✗ migrate notes"; fail=1; }
"$tool" --check "$m" 2>/dev/null && echo "✓ migrate: the output passes the check" || { echo "✗ migrate output fails the check"; fail=1; }
set +e; "$tool" --migrate "$m" >/dev/null 2>&1; code=$?; set -e
[ $code -eq 2 ] && echo "✓ migrate: refuses a v2 file" || { echo "✗ migrate v2: exit $code"; fail=1; }
rm -f "$m"
mig="$("$tool" --migrate "$here/../../example/maturity.yml" 2>/dev/null || true)"; [ -z "$mig" ] && echo "✓ migrate: the v2 example is refused" || { echo "✗ migrate example"; fail=1; }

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
set +e; "$tool" --pair "$fx/pair-obs.yml" "$fx/fail-M15.yml" 2>/dev/null; code=$?; set -e
[ $code -eq 2 ] && echo "✓ pair: two observability files exit 2" || { echo "✗ pair same model: exit $code"; fail=1; }

set +e; "$tool" --check "$fx/does-not-exist.yml" 2>/dev/null; code=$?; set -e
[ $code -eq 2 ] && echo "✓ unreadable file exits 2" || { echo "✗ unreadable file: exit $code"; fail=1; }

exit $fail
