#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/replay.py retention (story 1.1 of planning/replay), on the fixture engagement
# (fixtures/replay): the leave D-14 at `leave`, its withdrawal D-15 on the branch `withdrawal`.
# Each field missing or malformed, a duplicate and an absent decision ref, the day after
# delete_by, a withdrawal, the store, each refuse with their named reason; the last day passes.
# "Today" comes from REPLAY_TODAY, so no case depends on the real date. No network.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
kit="$here/../.."
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "✓ $*"; }
ko() { echo "✗ $*"; fail=1; }
run() { set +e; out="$("$@" 2>&1)"; code=$?; set -e; }
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null

E="$T/eng"
run "$here/fixtures/replay/build.sh" "$E"
[ $code -eq 0 ] || { ko "the fixture does not build: $out"; exit 1; }
mkdir -p "$E/replay"
R="$E/replay/retention.yml"
STORE=/srv/replay-store/tallowmere
base() {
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
}
replay() { REPLAY_TODAY="${TODAY:-2027-06-15}" run python3 "$kit/tools/replay.py" retention --repo "$E" "$@"; }
# refuses NAME RULE TEXT [ARGS...]: exit 1 and a line `retention.yml: RULE ...TEXT...`
refuses() {
  local name="$1" rule="$2" text="$3"; shift 3
  replay "$@"
  if [ $code -eq 1 ] && grep -q "retention.yml: $rule .*$text" <<<"$out"; then ok "$name: $rule"
  else ko "$name: expected exit 1 and $rule ($text), got exit $code: $out"; fi
}
edit() { perl -0pi -e "$1" "$R"; }

# ---- passes ----
base
TODAY=2027-08-31 replay
[ $code -eq 0 ] && grep -q "^retention ok: D-14, store $STORE, delete by 2027-08-31" <<<"$out" \
  && ok "the record at leave passes on delete_by, the last day" || ko "last day: exit $code: $out"
grep -q "note: today is 2027-08-31 from REPLAY_TODAY, not the clock" <<<"$out" \
  && ok "an injected today is said on standard error" || ko "no note for REPLAY_TODAY: $out"
TODAY=bad replay
[ $code -eq 2 ] && ok "a REPLAY_TODAY that is not a date is a usage error" || ko "REPLAY_TODAY=bad: exit $code: $out"
replay --store "$STORE/"
[ $code -eq 0 ] && ok "--store naming the recorded store passes" || ko "--store same: exit $code: $out"
(cd "$E" && REPLAY_TODAY=2027-06-15 python3 "$kit/tools/replay.py" retention >/dev/null 2>&1) \
  && ok "the repository defaults to the current folder" || ko "run from the repository fails"

# ---- time ----
TODAY=2027-09-01 refuses "the day after delete_by" RT09 "after delete_by (2027-08-31, the last day)"
TODAY=2028-01-01 refuses "long after delete_by" RT09 "after delete_by"

# ---- each field missing, empty, malformed ----
for f in decision_ref store environment model_provider responsible data_categories delete_by withdrawn_ref; do
  base; edit "s/^$f:[^\n]*\n//m"
  refuses "$f missing" RT03 "$f is missing"
done
for f in decision_ref store environment model_provider responsible; do
  base; edit "s/^$f:[^\n]*/$f: \"\"/m"; refuses "$f empty" RT03 "$f is empty"
  base; edit "s/^$f:[^\n]*/$f:/m"; refuses "$f null" RT03 "$f is empty"
done
base; edit 's/^data_categories:[^\n]*/data_categories: []/m'; refuses "data_categories empty" RT03 "data_categories is empty"
base; edit 's/^delete_by:[^\n]*/delete_by:/m'; refuses "delete_by empty" RT03 "delete_by is empty"

base; edit 's/^decision_ref:[^\n]*/decision_ref: 14/m'; refuses "decision_ref a number" RT04 "decision_ref is text"
base; edit 's/^decision_ref:[^\n]*/decision_ref: "[D-NN]"/m'; refuses "decision_ref a placeholder" RT04 "decision_ref is still a template placeholder"
base; edit 's/^store:[^\n]*/store: [a, b]/m'; refuses "store a list" RT04 "store is text"
base; edit 's/^environment:[^\n]*/environment: {runner: isolated}/m'; refuses "environment a mapping" RT04 "environment is text"
base; edit 's/^model_provider:[^\n]*/model_provider: true/m'; refuses "model_provider a boolean" RT04 "model_provider is text"
base; edit 's/^responsible:[^\n]*/responsible: "[Name]"/m'; refuses "responsible a placeholder" RT04 "responsible is still a template placeholder"
base; edit 's/^data_categories:[^\n]*/data_categories: findings/m'; refuses "data_categories text, not a list" RT04 "data_categories is a list"
base; edit 's/^data_categories:[^\n]*/data_categories: [findings, 3]/m'; refuses "data_categories with a number" RT04 "data_categories is a list"
base; edit 's/^delete_by:[^\n]*/delete_by: 2027-13-01/m'; refuses "delete_by not a real date" RT04 "delete_by is a date"
base; edit 's/^delete_by:[^\n]*/delete_by: 31 August 2027/m'; refuses "delete_by in words" RT04 "delete_by is a date"
base; edit 's/^delete_by:[^\n]*/delete_by: 2027-08-31T23:59:59/m'; refuses "delete_by with a time" RT04 "delete_by is a date"
base; edit 's/^withdrawn_ref:[^\n]*/withdrawn_ref: 15/m'; refuses "withdrawn_ref a number" RT04 "withdrawn_ref is null"
base; edit 's/^withdrawn_ref:[^\n]*/withdrawn_ref: ""/m'; refuses "withdrawn_ref empty text" RT04 "withdrawn_ref is null"
base; edit 's/^delete_by:/delete-by:/m'; refuses "a misspelt field" RT05 "delete-by: not a field"

# ---- the record itself ----
rm -f "$R"; refuses "no record" RT01 "no retention record"
printf -- '- decision_ref: D-14\n' >"$R"; refuses "a list, not a mapping" RT02 "a mapping"
printf 'decision_ref: [D-14\n' >"$R"; refuses "not YAML" RT02 "not YAML"

# ---- decision_ref against the register (stagegate.py's rules) ----
base; edit 's/^decision_ref:[^\n]*/decision_ref: D-99/m'; refuses "an absent decision" RT07 "D-99 is not in the decision register"
awk '{print} /^\| D-14 \|/ {print}' "$E/decisions.md" >"$T/twice-same.md"
base; refuses "D-14 twice, same Decided by" RT08 "D-14 is in the decision register .* more than once" --decisions "$T/twice-same.md"
awk '{print} /^\| D-14 \|/ {print "| D-14 | Leave again | engagement lead | 2027-05-11 |"}' "$E/decisions.md" >"$T/twice-other.md"
[ "$(grep -c '^| D-14 |' "$T/twice-same.md")" = 2 ] && [ "$(grep -c '^| D-14 |' "$T/twice-other.md")" = 2 ] \
  || ko "the copied registers do not list D-14 twice"
refuses "D-14 twice, Decided by differing" RT08 "more than once" --decisions "$T/twice-other.md"
refuses "no register" RT06 "cannot read the register" --decisions "$T/none.md"
printf '# Decisions\n\n| Id | Decision |\n|---|---|\n| D-14 | Leave |\n' >"$T/no-table.md"
refuses "a register with no Decided by" RT06 "no table with ID and Decided by" --decisions "$T/no-table.md"
git -C "$E" checkout -q reference
refuses "at the reference commit the leave is not recorded yet" RT07 "D-14 is not in the decision register"
git -C "$E" checkout -q main

# ---- withdrawal ----
git -C "$E" checkout -q withdrawn
base; replay
[ $code -eq 0 ] && ok "at withdrawn, with withdrawn_ref still null, the check passes: it does not read the register's wording; withdraw writes withdrawn_ref" \
  || ko "withdrawn, null withdrawn_ref: exit $code: $out"
edit 's/^withdrawn_ref:[^\n]*/withdrawn_ref: D-15/m'
refuses "withdrawn by D-15, on the branch withdrawal" RT10 "withdrawn by D-15"
TODAY=2027-08-31 refuses "withdrawn, on a day before delete_by" RT10 "withdrawn by D-15"
git -C "$E" checkout -q main

# ---- the store ----
base; edit 's/^store:[^\n]*/store: replay-store/m'; refuses "a relative store" RT11 "absolute path"
base; edit "s|^store:[^\n]*|store: $E/store|m"; refuses "a store inside the engagement repository" RT11 "inside the engagement repository"
base; refuses "a store other than the recorded one" RT12 "is not the one recorded" --store "$T/other-store"

# ---- several reasons at once: every one is named ----
base; edit 's/^withdrawn_ref:[^\n]*/withdrawn_ref: D-15/m; s/^responsible:[^\n]*\n//m'
TODAY=2027-09-01 replay
[ $code -eq 1 ] && grep -q "RT03 responsible is missing" <<<"$out" && grep -q " RT09 " <<<"$out" && grep -q " RT10 " <<<"$out" \
  && ok "missing, expired and withdrawn at once: RT03, RT09 and RT10 each named" || ko "several reasons: $out"

# ---- the shared function: processing calls it first; stop and purge-check may skip expiry ----
base; edit 's/^withdrawn_ref:[^\n]*/withdrawn_ref: D-15/m'
python3 - "$kit/tools" "$E" <<'PY' || fail=1
import datetime, io, sys, contextlib
sys.path.insert(0, sys.argv[1])
import replay
E = sys.argv[2]
bad = 0
def check(cond, m):
    global bad
    print(("✓ " if cond else "✗ ") + m)
    bad |= not cond
late = datetime.date(2027, 9, 1)
doc, refusals = replay.check_retention(E, today=late)
check(sorted(r.rule for r in refusals) == ["RT09", "RT10"], f"check_retention names RT09 and RT10: {[str(r) for r in refusals]}")
doc, refusals = replay.check_retention(E, today=late, processing=False)
check(doc is not None and refusals == [], "processing=False (stop, purge-check) reads the record after expiry and withdrawal")
err = io.StringIO()
try:
    with contextlib.redirect_stderr(err):
        replay.require_retention(E)
    check(False, "require_retention returned on a withdrawn record")
except SystemExit as e:
    check(e.code == 1 and "RT10" in err.getvalue(), "require_retention exits 1 and names the reason")
check(set(replay.RULES) == {f"RT{n:02d}" for n in range(1, 13)}, "RULES lists RT01 to RT12")
sys.exit(bad)
PY

# ---- the schema: the same fields; the fixture's record validates when jsonschema is present ----
base
python3 - "$kit" "$R" <<'PY' || fail=1
import datetime, sys
import yaml
kit, rec = sys.argv[1], sys.argv[2]
sys.path.insert(0, f"{kit}/tools")
import replay  # noqa: E402
S = yaml.safe_load(open(f"{kit}/schemas/replay-retention.schema.yml"))
fields = list(replay.FIELDS)
bad = 0
if S["required"] == fields and sorted(S["properties"]) == sorted(fields) and S.get("additionalProperties") is False:
    print("✓ schemas/replay-retention.schema.yml: the fields of tools/replay.py, all required, no other")
else:
    print(f"✗ schema fields {S['required']} != replay.py FIELDS {fields}"); bad = 1
try:
    from jsonschema import Draft7Validator
except ImportError:
    print("- skipped: schema validation of the record: jsonschema not installed"); sys.exit(bad)
Draft7Validator.check_schema(S)
doc = yaml.safe_load(open(rec))
doc = {k: v.isoformat() if isinstance(v, datetime.date) else v for k, v in doc.items()}
errs = list(Draft7Validator(S, format_checker=Draft7Validator.FORMAT_CHECKER).iter_errors(doc))
if errs:
    print(f"✗ the fixture's record does not validate: {errs[0].message}"); bad = 1
else:
    print("✓ the fixture's record validates against the schema")
doc["withdrawn_ref"] = 15
if not list(Draft7Validator(S).iter_errors(doc)):
    print("✗ the schema accepts withdrawn_ref: 15"); bad = 1
sys.exit(bad)
PY

exit $fail
