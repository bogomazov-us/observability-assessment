#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# The JSON Schemas in schemas/ (YAML) stay in step with the tools, which are the authority.
# Without jsonschema (a test-only package, not in requirements.txt):
# - the generated dimension tables equal tools/maturity.py (scripts/schema-fragments.py);
# - every value set in a schema equals the tool's constant, typed (2 is not "2", true is not 1),
#   read by parsing the tools, not importing them; the conditional number rules are well formed;
# - each template and example names its schema on its first line, by a path that resolves.
# With jsonschema (Draft7Validator, formats checked; KIT_REQUIRE_SCHEMA_TOOLS unset, empty or 0
# skips this part when it is missing, anything else fails; CI sets 1):
# - both schemas pass the draft-07 metaschema;
# - the examples validate; the templates do, but for their unquoted [placeholders];
# - the files the tools accept, listed below, validate: the schema is not stricter than the tool
#   except where tools/stagegate.md and tools/maturity.md say so (unknown fields, canonical form);
# - broken copies of the examples are refused.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$here/../.."
python3 "$root/scripts/schema-fragments.py" >/dev/null || { python3 "$root/scripts/schema-fragments.py"; echo "✗ generated dimension tables differ from tools/maturity.py"; exit 1; }
echo "✓ generated dimension tables = tools/maturity.py (scripts/schema-fragments.py)"
python3 - "$root" <<'PY'
import ast, os, re, sys
import yaml
root = sys.argv[1]
fail = 0
def ok(m): print(f"✓ {m}")
def ko(m):
    global fail
    print(f"✗ {m}"); fail = 1
def load(p):
    with open(p, encoding="utf-8") as f: return yaml.safe_load(f)
M, E = (load(f"{root}/schemas/{n}.schema.yml") for n in ("maturity", "engagement-state"))
D = M["definitions"]

def constants(tool):
    out = {}
    for node in ast.parse(open(f"{root}/tools/{tool}").read()).body:
        if not (isinstance(node, ast.Assign) and len(node.targets) == 1 and isinstance(node.targets[0], ast.Name)):
            continue
        name, val = node.targets[0].id, node.value
        try:
            out[name] = ast.literal_eval(val)
        except (ValueError, TypeError, SyntaxError):
            if isinstance(val, ast.Dict):  # MODELS, VERSIONED: keys, and the optional set of each value
                out[name] = {ast.literal_eval(k): ast.literal_eval(v.elts[1]) for k, v in zip(val.keys, val.values)}
            elif isinstance(val, ast.Call) and getattr(val.func, "attr", "") == "compile" \
                    and isinstance(val.args[0], ast.Constant):
                out[name] = ("re", val.args[0].value)
    return out
mc, sc = constants("maturity.py"), constants("stagegate.py")
v2 = mc["DIMENSIONS_V2"]

def typed(values):  # 2 and "2", true and 1 stay apart
    return sorted(((type(v).__name__, v) for v in values), key=repr)
def same(label, got, want, drop_null=False):
    got = [g for g in got if not (drop_null and g is None)]
    if len(got) != len(set(map(repr, got))):
        ko(f"{label}: a value is listed twice in the schema: {got}")
    elif typed(got) != typed(want):
        g, w = set(typed(got)), set(typed(want))
        ko(f"{label}: the schema lacks {sorted(w - g, key=repr) or 'nothing'} and has extra {sorted(g - w, key=repr) or 'nothing'}")
    else:
        ok(f"{label} = tool")

same("maturity model", M["properties"]["model"]["enum"], list(mc["MODELS"]))
same("maturity model_version", M["properties"]["model_version"]["enum"], list(mc["VERSIONED"]))
same("maturity version with ids", [M["allOf"][0]["else"]["if"]["properties"]["model_version"]["const"]], [mc["CURRENT_VERSION"]])
same("maturity status", D["dimension"]["properties"]["status"]["enum"], mc["STATUSES"])
same("maturity evidence type", D["evidence"]["properties"]["type"]["enum"], mc["EVIDENCE_TYPES"])
same("maturity confidence", D["dimension"]["properties"]["confidence"]["enum"], mc["CONFIDENCE"], drop_null=True)
same("maturity v2 numbers (v2_number)", D["v2_number"]["enum"], list(v2))
same("maturity v2 ids (v2_id)", D["v2_id"]["enum"], [i for _, i in v2.values()])
same("maturity v1 numbers", D["v1_dimension"]["properties"]["number"]["enum"], list(mc["DIMENSIONS_V1"]))
same("maturity SRE numbers", D["sre_dimension"]["properties"]["number"]["enum"], list(mc["SRE_DIMENSIONS"]))
same("maturity refers_to from SRE", D["refers_to_observability"]["enum"],
     [f"observability/{n}" for n in v2] + [f"observability/{i}" for _, i in v2.values()], drop_null=True)
same("maturity refers_to from observability", D["refers_to_sre"]["enum"], [f"sre/{n}" for n in mc["SRE_DIMENSIONS"]], drop_null=True)
same("stagegate assessment", E["properties"]["assessment"]["enum"], sc["ASSESSMENTS"])
same("stagegate stage numbers", E["definitions"]["stage_number"]["enum"], list(sc["STAGES"]))
same("stagegate status", E["definitions"]["stage"]["properties"]["status"]["enum"], sc["STATUSES"])
same("stagegate recheck", E["definitions"]["stage"]["properties"]["recheck"]["enum"], sc["RECHECK"], drop_null=True)
same("stagegate prepared", E["definitions"]["review"]["properties"]["prepared"]["enum"], sc["PREPARED"])
same("stagegate acceptance state", E["properties"]["acceptance"]["properties"]["state"]["enum"], sc["ACCEPTANCE"])
same("stagegate answer role", E["definitions"]["answer_actor"]["properties"]["role"]["enum"], sc["ANSWER_ROLES"])
same("stagegate answer keys", sorted(E["definitions"]["answer_actor"]["properties"]), sorted(sc["ANSWER_KEYS"]))
same("stagegate supersession keys", sorted(k for k in E["definitions"]["question"]["properties"] if k.startswith("superseded")),
     sorted(sc["SUPERSEDE"]))
same("stagegate lead correction keys", sorted(E["definitions"]["lead_correction"]["properties"]),
     sorted(constants("parties.py")["CORRECTION_KEYS"]))
typed_ok = True
for label, node in (("v2_number", D["v2_number"]), ("stage_number", E["definitions"]["stage_number"]),
                    ("v1 number", D["v1_dimension"]["properties"]["number"]),
                    ("SRE number", D["sre_dimension"]["properties"]["number"])):
    if node.get("type") != "integer":
        ko(f"{label}: an enum of numbers also says type: integer (true is not 1)"); typed_ok = False
wired = {"stage number": (E["definitions"]["stage"]["properties"]["number"], "stage_number"),
         "question blocks": (E["definitions"]["question"]["properties"]["blocks"]["items"], "stage_number"),
         "na_criteria dimension": (D["na_criterion"]["properties"]["dimension"], "v2_number"),
         "v2 number": (D["v2_dimension"]["properties"]["number"], "v2_number")}
for label, (node, target) in wired.items():
    if node != {"$ref": f"#/definitions/{target}"}:
        ko(f"{label}: must refer to the shared definition {target}, got {node}"); typed_ok = False
if typed_ok:
    ok("numbered fields are integer enums, each from its one shared definition")

# The conditional rules: each is {if: number const N, then: id and/or name const}, one per number,
# and together they are the tool's table.
def rules(defn, label, want, with_id):
    seen = {}
    for i, r in enumerate(D[defn]["allOf"]):
        shape = (set(r) == {"if", "then"} and set(r["if"]) == {"required", "properties"} and r["if"]["required"] == ["number"]
                 and set(r["if"]["properties"]) == {"number"} and set(r["if"]["properties"]["number"]) == {"const"}
                 and set(r["then"]) == {"properties"} and set(r["then"]["properties"]) == ({"id", "name"} if with_id else {"name"})
                 and all(set(c) == {"const"} for c in r["then"]["properties"].values()))
        if not shape:
            ko(f"{label} rule {i}: not of the form if number const N then id/name const"); return
        n = r["if"]["properties"]["number"]["const"]
        if not isinstance(n, int) or isinstance(n, bool) or n in seen:
            ko(f"{label} rule {i}: number {n!r} is not an integer, or has a rule already"); return
        p = r["then"]["properties"]
        seen[n] = (p["name"]["const"], p["id"]["const"]) if with_id else p["name"]["const"]
    if seen != want:
        ko(f"{label}: rules differ from the tool in {sorted(set(seen.items()) ^ set(want.items()), key=repr)}")
    else:
        ok(f"{label}: one rule per number, names{' and ids' if with_id else ''} = tool")
rules("v2_dimension", "maturity v2 number/name/id", v2, True)
rules("v1_dimension", "maturity v1 number/name", mc["DIMENSIONS_V1"], False)
rules("sre_dimension", "maturity SRE number/name", mc["SRE_DIMENSIONS"], False)
for k, optional in {**mc["VERSIONED"], "sre": mc["MODELS"]["sre"]}.items():
    table = {1: mc["DIMENSIONS_V1"], 2: v2, "sre": mc["SRE_DIMENSIONS"]}[k]
    if not set(optional) <= set(table):
        ko(f"maturity optional dimensions {optional} of {k} are not in its table")
pattern = E["definitions"]["stage"]["properties"]["harness"]["pattern"]
if sc.get("HARNESS") != ("re", pattern):
    ko(f"stagegate harness pattern: schema {pattern!r} != stagegate.py HARNESS {sc.get('HARNESS')}")
else:
    ok("stagegate harness pattern = stagegate.py HARNESS")
fields = set(E["definitions"]["stage"]["properties"])
missing = [k for k in sc["CONFIRMATION"] + sc["CONFIRMATION_OPTIONAL"] + sc["OWNER_MARK"] + sc["DRAFTED"] if k not in fields]
if missing:
    ko(f"stagegate stage fields the tool reads, missing from the schema: {missing}")
else:
    ok("stagegate confirmation and harness fields are in the schema")

# A static guard on the acceptance date's key; the primary test is the compatibility case below
# (quoted 'on' accepted, bare on refused, by the tool and the schema). Scope: the lines of
# templates/*.yml and of every engagement-state.yml in the repository, commented or not, in block
# style or in a one-line acceptance mapping; Markdown and other flow layouts are not read.
import glob
bare = [f"{os.path.relpath(f, root)}:{i}" for f in glob.glob(f"{root}/templates/*.yml") + glob.glob(f"{root}/**/engagement-state.yml", recursive=True)
        for i, line in enumerate(open(f), 1) if re.match(r"^[#\s]*(acceptance:\s*\{.*[{ ,])?on:\s", line)]
block = re.search(r"(?m)^# acceptance:\n((?:#   .*\n)+)", open(f"{root}/templates/engagement-state.yml").read())
shown = yaml.safe_load("acceptance:\n" + re.sub(r"(?m)^# ", "", block[1])) if block else None
if bare or not shown or "on" not in shown["acceptance"] or True in shown["acceptance"]:
    ko(f"the acceptance date's key is written bare, or the template shows no quoted 'on': {bare or shown}")
else:
    ok("static guard: templates/*.yml and engagement-state.yml files write no bare on: key (block style, one-line "
       "acceptance); the template's acceptance example writes 'on' quoted")

DOCS = [("maturity", "example/maturity.yml"), ("maturity", "sre/example/maturity.yml"),
        ("engagement-state", "example/agent/engagement-state.yml"), ("engagement-state", "sre/example/agent/engagement-state.yml"),
        ("maturity", "templates/maturity.yml"), ("engagement-state", "templates/engagement-state.yml")]
for name, rel in DOCS:
    first = open(f"{root}/{rel}").readline().rstrip("\n")
    m = re.fullmatch(r"# yaml-language-server: \$schema=(\S+)", first)
    target = os.path.normpath(os.path.join(os.path.dirname(f"{root}/{rel}"), m[1])) if m else None
    if target != os.path.normpath(f"{root}/schemas/{name}.schema.yml"):
        ko(f"{rel}: the first line must be '# yaml-language-server: $schema=' and the relative path of schemas/{name}.schema.yml; got {first!r}")
    else:
        ok(f"{rel}: names schemas/{name}.schema.yml")
sys.exit(fail)
PY

# KIT_REQUIRE_SCHEMA_TOOLS, with jsonschema hidden: unset, empty or 0 skips; anything else fails.
if [ -z "${SCHEMA_ENV_PROBE:-}" ]; then
  hide="$(mktemp -d)"; trap 'rm -rf "$hide"' EXIT
  echo 'raise ImportError("hidden by test_schemas.sh")' > "$hide/jsonschema.py"
  for mode in unset "" 0 1; do
    rc=0
    if [ "$mode" = unset ]; then out="$(env -u KIT_REQUIRE_SCHEMA_TOOLS SCHEMA_ENV_PROBE=1 PYTHONPATH="$hide" bash "$0" 2>&1)" || rc=$?
    else out="$(KIT_REQUIRE_SCHEMA_TOOLS="$mode" SCHEMA_ENV_PROBE=1 PYTHONPATH="$hide" bash "$0" 2>&1)" || rc=$?; fi
    if [ "$mode" = 1 ]; then want=1; grep -q "✗ jsonschema not installed" <<<"$out" || rc=x
    else want=0; grep -q "^- skipped: schema validation" <<<"$out" || rc=x; fi
    [ "$rc" = "$want" ] || { echo "✗ KIT_REQUIRE_SCHEMA_TOOLS=$mode without jsonschema: exit $rc, expected $want"; exit 1; }
  done
  echo "✓ without jsonschema: skipped when KIT_REQUIRE_SCHEMA_TOOLS is unset, empty or 0; a failure when it is 1"
fi

# The validation part needs jsonschema.
if ! python3 -c 'import jsonschema' 2>/dev/null; then
  if [ "${KIT_REQUIRE_SCHEMA_TOOLS:-0}" != 0 ]; then
    echo "✗ jsonschema not installed, and KIT_REQUIRE_SCHEMA_TOOLS=$KIT_REQUIRE_SCHEMA_TOOLS (CONTRIBUTING.md, \"Requirements\")"; exit 1
  fi
  echo "- skipped: schema validation: jsonschema not installed (a test-only package: CONTRIBUTING.md, \"Requirements\")"; exit 0
fi
python3 - "$root" <<'PY'
import atexit, copy, datetime, glob, os, re, subprocess, sys, tempfile
import yaml
from jsonschema import Draft7Validator
root = os.path.realpath(sys.argv[1])
fail = 0
def ok(m): print(f"✓ {m}")
def ko(m):
    global fail
    print(f"✗ {m}"); fail = 1
def load(p):
    with open(p, encoding="utf-8") as f: return yaml.safe_load(f)
S = {n: load(f"{root}/schemas/{n}.schema.yml") for n in ("maturity", "engagement-state")}
for s in S.values():
    Draft7Validator.check_schema(s)
ok("both schemas pass the draft-07 metaschema")
V = {n: Draft7Validator(s, format_checker=Draft7Validator.FORMAT_CHECKER) for n, s in S.items()}

def plain(v):  # dates as an editor reads them (text); keys as PyYAML reads them (a bare on is True)
    if isinstance(v, (datetime.date, datetime.datetime)): return v.isoformat()
    if isinstance(v, dict): return {k: plain(x) for k, x in v.items()}
    if isinstance(v, list): return [plain(x) for x in v]
    return v
def errors(name, doc):
    return sorted(V[name].iter_errors(plain(doc)), key=lambda e: list(map(str, e.absolute_path)))
def show(errs):
    return "; ".join(f"{'.'.join(map(str, e.absolute_path)) or '(root)'}: {e.message[:120]}" for e in errs[:5])
def at(doc, path):
    for p in path: doc = doc[p]
    return doc

# ---- examples and templates ----
# The unquoted [placeholders] of each template, by path: a one-item list where a value goes. Only
# these may fail; one that is no longer a placeholder fails too (the list is kept exact).
SCORED = (0, 1, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12)  # the template's scored and partial dimensions
PLACEHOLDERS = {
    "templates/maturity.yml": {("scope", "journeys", 0), ("scope", "services", 0), ("scope", "services", 1),
                               ("dimensions", 1, "partial_level")}
                              | {("dimensions", i, f) for i in SCORED for f in ("level", "confidence")},
    "templates/engagement-state.yml": {("scope", "access_granted_on")},
}
def is_placeholder(v):  # [x] unquoted: a one-item list of text or a whole number; [true] is not one
    return isinstance(v, list) and len(v) == 1 and isinstance(v[0], (str, int)) and not isinstance(v[0], bool)
def not_placeholders(rel, doc):
    return sorted((p for p in PLACEHOLDERS[rel] if not is_placeholder(at(plain(doc), p))), key=str)
def placeholder_paths(rel, doc):
    bad = not_placeholders(rel, doc)
    if bad:
        ko(f"{rel}: listed as placeholders but not an unquoted [x] there: {bad}")
    return PLACEHOLDERS[rel]
def sre_state(text):  # what tools/agent/init-engagement.sh writes for an SRE assessment
    return re.sub(r"(?m)^# assessment: observability .*$", "assessment: sre", text, count=1)
for name, rel, template in (("maturity", "example/maturity.yml", False), ("maturity", "sre/example/maturity.yml", False),
                            ("engagement-state", "example/agent/engagement-state.yml", False),
                            ("engagement-state", "sre/example/agent/engagement-state.yml", False),
                            ("maturity", "templates/maturity.yml", True), ("engagement-state", "templates/engagement-state.yml", True),
                            ("engagement-state", "templates/engagement-state.yml (as an SRE state file)", True)):
    text = open(f"{root}/{rel.split(' (')[0]}").read()
    if "SRE state" in rel:
        text = sre_state(text)
    doc = yaml.safe_load(text)
    allowed = placeholder_paths(rel.split(" (")[0], doc) if template else set()
    errs = [e for e in errors(name, doc) if tuple(e.absolute_path) not in allowed]
    if "SRE state" in rel and doc.get("assessment") != "sre":
        ko(f"{rel}: no assessment: sre")
    elif errs:
        ko(f"{rel}: {show(errs)}")
    else:
        ok(f"{rel} validates{f' (its {len(allowed)} listed placeholders aside)' if template else ''}")

# Regression: [true] where a placeholder is listed is a value, not a placeholder, and is reported.
t = load(f"{root}/templates/maturity.yml"); t["dimensions"][0]["level"] = [True]
if not_placeholders("templates/maturity.yml", t) == [("dimensions", 0, "level")]:
    ok("level: [true] at a listed placeholder path is not taken as a placeholder")
else:
    ko(f"level: [true] taken as a placeholder: {not_placeholders('templates/maturity.yml', t)}")

# ---- the tools accept these; the schemas must too (an explicit inventory) ----
def run(*cmd):
    return subprocess.run([sys.executable, *cmd], capture_output=True, text=True).returncode
mat, sg = f"{root}/tools/maturity.py", f"{root}/tools/stagegate.py"
fx = f"{root}/tools/tests/fixtures"
EXPECTED = {
    "maturity --check": ["pair-fail-P01", "pair-fail-P02", "pair-obs-v1", "pair-obs-v2-stale", "pair-obs", "pair-sre-v1",
                         "pair-sre", "pair-sre-ref15", "sre-pass", "sre-warn-W01", "v1-W02", "v2-pass",
                         "v2-15-na", "v2-15-not-scored", "v2-15-scored", "warn-W01"],
    "maturity --migrate": ["pair-obs-v1", "v1-W02"],
    "stagegate lint": ["ok-stage3"],
}
found = {k: [] for k in EXPECTED}
section_failed = False  # this section's own failures, whatever came before
for f in sorted(glob.glob(f"{fx}/maturity/*.yml")):
    b = os.path.basename(f)[:-4]
    if run(mat, "--check", f) == 0: found["maturity --check"].append(b)
    if run(mat, "--migrate", f) == 0: found["maturity --migrate"].append(b)
for f in sorted(glob.glob(f"{fx}/stagegate/*.yml")):
    if run(sg, "lint", f) == 0: found["stagegate lint"].append(os.path.basename(f)[:-4])
for k in EXPECTED:
    if sorted(found[k]) != sorted(EXPECTED[k]):
        section_failed = True
        ko(f"{k}: the fixtures the tool accepts changed: {sorted(set(found[k]) ^ set(EXPECTED[k]))}; update the inventory in this test")
n = 0
for b in EXPECTED["maturity --check"]:
    e = errors("maturity", load(f"{fx}/maturity/{b}.yml")); n += 1
    if e: section_failed = True; ko(f"fixtures/maturity/{b}.yml: maturity.py accepts it, the schema does not: {show(e)}")
for b in EXPECTED["maturity --migrate"]:
    out = subprocess.run([sys.executable, mat, "--migrate", f"{fx}/maturity/{b}.yml"], capture_output=True, text=True).stdout
    e = errors("maturity", yaml.safe_load(out)); n += 1
    if e: section_failed = True; ko(f"--migrate fixtures/maturity/{b}.yml: the output does not validate: {show(e)}")
for b in EXPECTED["stagegate lint"]:
    e = errors("engagement-state", load(f"{fx}/stagegate/{b}.yml")); n += 1
    if e: section_failed = True; ko(f"fixtures/stagegate/{b}.yml: stagegate.py accepts it, the schema does not: {show(e)}")
if not section_failed:
    ok(f"{n} fixture files the tools accept (the inventory above, --migrate output included) validate")

# Compatibility cases: label, schema, tool arguments, document, the tool accepts, the schema accepts
TMP = tempfile.TemporaryDirectory(); atexit.register(TMP.cleanup); T = TMP.name
V2 = "model_version: 2\nscope: {journeys: [j], services: [s]}\n"
STAGES = "".join(f"  - {{number: {n}, status: not_started, reviews: []}}\n" for n in range(2, 7))
CONFIRMED = "".join(f"  - {{number: {n}, status: confirmed, confirmed_by: lead, confirmed_on: 2027-01-{10 + n}, "
                    f"decision_ref: D-0{n}, reviews: []}}\n" for n in range(1, 7))
STATE = "scope: {decision_ref: D-01, access_granted_on: 2027-01-04}\nstages:\n"
open(f"{T}/decisions.md", "w").write("| ID | Decision | Decided by | Date | Evidence |\n|---|---|---|---|---|\n"
                                     "| D-06 | yes | owner | 2027-01-10 | mail |\n")
CASES = [
    ("v2 with a partial inventory (three dimensions)", "maturity", ["--check"], V2 + "dimensions:\n"
     "  - {number: 1, id: business_functions, status: scored, level: 1, evidence: [{type: document, ref: none found}], confidence: high}\n"
     "  - {number: 7, id: slos, status: not_scored, reason: later}\n"
     "  - {number: 14, id: operational_analytics, status: na, reason: not used}\n", True, True),
    ("nulls where absence is meant (level, confidence, refers_to, agreed_by, na_criteria)", "maturity", ["--check"], V2 + "dimensions:\n"
     "  - {number: 7, id: slos, status: not_scored, reason: later, level: null, confidence: null, refers_to: null}\n"
     "  - {number: 14, id: operational_analytics, status: na, reason: not used, agreed_by: null}\nna_criteria: null\n", True, True),
    ("na_criteria: null in a version 1 file", "maturity", ["--check"], "scope: {journeys: [j], services: [s]}\nna_criteria: null\n"
     "dimensions:\n  - {number: 6, status: not_scored, reason: later}\n", True, True),
    ("na_criteria: null in an SRE file", "maturity", ["--check"], "model: sre\nscope: {journeys: [j], services: [s]}\nna_criteria: null\n"
     "dimensions:\n  - {number: 2, status: not_scored, reason: scored in observability, refers_to: observability/slos}\n", True, True),
    ("an unknown field: the tool ignores it, the schema refuses it", "maturity", ["--check"], V2 + "notes: free text\ndimensions:\n"
     "  - {number: 7, id: slos, status: not_scored, reason: later}\n", True, False),
    ("refers_to sre/04: the tool reads it, the schema keeps the canonical form", "maturity", ["--check"], V2 + "dimensions:\n"
     "  - {number: 9, id: incident_response, status: not_scored, reason: scored in sre, refers_to: sre/04}\n", True, False),
    ("a criterion N/A on a dimension the file does not list: the tool refuses it (M19; W04 until 0.22.0), the schema "
     "checks the item alone", "maturity", ["--check"], V2 + "dimensions:\n  - {number: 7, id: slos, status: not_scored, reason: later}\n"
     "na_criteria:\n  - {dimension: 2, criterion: 'level 4: profiling', reason: managed service, agreed_by: platform owner}\n", False, True),
    ("a not_started stage with empty confirmation fields", "engagement-state", ["lint"], STATE +
     "  - {number: 1, status: not_started, confirmed_by: null, confirmed_on: null, decision_ref: null, recheck: null, reviews: []}\n"
     + STAGES, True, True),
    ("answered_by: null, recovered with --decisions", "engagement-state", ["lint", "--decisions", f"{T}/decisions.md"], STATE +
     "  - {number: 1, status: draft, reviews: []}\n" + STAGES +
     "questions:\n  - {id: Q-01, question: Which journeys, blocks: [3], answer_ref: D-06, answered_by: null}\n", True, True),
    ("an unknown stage field: the tool ignores it, the schema refuses it", "engagement-state", ["lint"], STATE +
     "  - {number: 1, status: draft, note: x, reviews: []}\n" + STAGES, True, False),
    ("harness with spaces around it: the tool strips them, the schema keeps the canonical form", "engagement-state", ["lint"], STATE +
     "  - {number: 1, status: draft, harness: ' 0.18.0 ', agent: Example Agent 1, reviews: []}\n" + STAGES, True, False),
    ("acceptance with the key quoted, 'on'", "engagement-state", ["lint"], STATE + CONFIRMED +
     "acceptance: {state: validated, 'on': 2027-01-20, by: {name: Dana Lee, role: owner}, decision_ref: D-09}\n", True, True),
    ("acceptance with a bare on: the tool reads it as true, so both refuse it", "engagement-state", ["lint"], STATE + CONFIRMED +
     "acceptance: {state: validated, on: 2027-01-20, by: {name: Dana Lee, role: owner}, decision_ref: D-09}\n", False, False),
    ("acceptance.by as free text: both refuse it (G18; W09 until 0.22.0)", "engagement-state", ["lint"],
     STATE + CONFIRMED + "acceptance: {state: validated, 'on': 2027-01-20, by: sponsor, decision_ref: D-09}\n", False, False),
    ("acceptance.by as free text under --strict: both refuse it", "engagement-state", ["lint", "--strict"],
     STATE + CONFIRMED + "acceptance: {state: validated, 'on': 2027-01-20, by: sponsor, decision_ref: D-09}\n", False, False),
    ("answered_by as free text on a current answer: the tool refuses it (G17; W09 until 0.22.0), the schema accepts it",
     "engagement-state", ["lint"], STATE + "  - {number: 1, status: draft, reviews: []}\n" + STAGES +
     "questions:\n  - {id: Q-01, question: Which journeys, blocks: [3], answer_ref: D-06, answered_by: product owner}\n", False, True),
    ("answered_by as free text under lint --strict: the tool refuses it", "engagement-state", ["lint", "--strict"], STATE +
     "  - {number: 1, status: draft, reviews: []}\n" + STAGES +
     "questions:\n  - {id: Q-01, question: Which journeys, blocks: [3], answer_ref: D-06, answered_by: product owner}\n", False, True),
    ("a superseded question beside the one that replaces it", "engagement-state", ["lint"], STATE +
     "  - {number: 1, status: draft, reviews: []}\n" + STAGES +
     "questions:\n  - {id: Q-01, question: Which journeys, blocks: [3], answer_ref: D-06, answered_by: {name: Dana Lee, role: owner},"
     " superseded_by: Q-02, superseded_ref: D-08}\n"
     "  - {id: Q-02, question: Which journeys by tier, blocks: [3]}\n", True, True),
    ("superseded_by naming no question: the schema checks the structure, the tool the target", "engagement-state", ["lint"], STATE +
     "  - {number: 1, status: draft, reviews: []}\n" + STAGES +
     "questions:\n  - {id: Q-01, question: Which journeys, blocks: [3], superseded_by: Q-09, superseded_ref: D-08}\n", False, True),
    ("a lead correction, checked against the register", "engagement-state", ["lint", "--decisions", f"{T}/decisions.md"],
     "scope: {decision_ref: D-01, access_granted_on: 2027-01-04, lead: Ada Smith,"
     " lead_corrections: [{name: Bo Chen, decision_ref: D-06, date: 2027-01-09}]}\nstages:\n"
     "  - {number: 1, status: draft, reviews: []}\n" + STAGES, True, True),
    ("a lead correction whose decision is not in the register", "engagement-state", ["lint", "--decisions", f"{T}/decisions.md"],
     "scope: {decision_ref: D-01, access_granted_on: 2027-01-04, lead: Ada Smith,"
     " lead_corrections: [{name: Bo Chen, decision_ref: D-99, date: 2027-01-09}]}\nstages:\n"
     "  - {number: 1, status: draft, reviews: []}\n" + STAGES, False, True),
    ("acceptance by a delegate with on_behalf_of at ready_for_delivery", "engagement-state", ["lint"], STATE + CONFIRMED +
     "acceptance: {state: ready_for_delivery, 'on': 2027-01-20, by: {name: Bo Chen, role: delegate}, on_behalf_of: sponsor,"
     " decision_ref: D-09}\n", True, True),
]
for i, (label, name, cmd, text, tool_ok, schema_ok) in enumerate(CASES):
    p = f"{T}/case-{i}.yml"
    open(p, "w").write(text)
    t = run(mat if name == "maturity" else sg, *cmd[:1], p, *cmd[1:]) == 0
    s = not errors(name, yaml.safe_load(text))
    word = lambda b: "accepts" if b else "refuses"
    if (t, s) != (tool_ok, schema_ok):
        ko(f"{label}: tool {word(t)}, schema {word(s)}; expected tool {word(tool_ok)}, schema {word(schema_ok)}")
    else:
        ok(f"{label}: tool {word(t)}, schema {word(s)}")

# ---- broken copies are refused ----
obs, sre = load(f"{root}/example/maturity.yml"), load(f"{root}/sre/example/maturity.yml")
state = load(f"{root}/example/agent/engagement-state.yml")
def broken(base, change):
    d = copy.deepcopy(base); change(d); return d
def v1(d, name):  # the example as a version 1 file, dimension 1 renamed
    d.pop("model_version"); d.pop("na_criteria", None)
    for x in d["dimensions"]: x.pop("id")
    d["dimensions"] = [x for x in d["dimensions"] if x["number"] <= 12]
    d["dimensions"][0]["name"] = name
TOP = max(S["maturity"]["definitions"]["v2_number"]["enum"])  # the last version 2 dimension, from the schema the first part checked
NA = lambda dim: [{"dimension": dim, "criterion": "c", "reason": "r", "agreed_by": "a"}]
cases = [
    ("misspelled field", "maturity", broken(obs, lambda d: d["dimensions"][0].update(confidance="high"))),
    ("unknown status", "maturity", broken(obs, lambda d: d["dimensions"][0].update(status="done"))),
    ("level 6", "maturity", broken(obs, lambda d: d["dimensions"][0].update(level=6))),
    ("level as text", "maturity", broken(obs, lambda d: d["dimensions"][0].update(level="2"))),
    ("level true", "maturity", broken(obs, lambda d: d["dimensions"][0].update(level=True))),
    ("level 2.5", "maturity", broken(obs, lambda d: d["dimensions"][0].update(level=2.5))),
    ("unknown evidence type", "maturity", broken(obs, lambda d: d["dimensions"][0]["evidence"][0].update(type="slide"))),
    ("blank evidence ref", "maturity", broken(obs, lambda d: d["dimensions"][0]["evidence"][0].update(ref="  "))),
    ("version 2 id of another number", "maturity", broken(obs, lambda d: d["dimensions"][0].update(id="slos"))),
    ("version 2 name of another number", "maturity", broken(obs, lambda d: d["dimensions"][0].update(name="SLOs"))),
    ("version 2 without an id", "maturity", broken(obs, lambda d: d["dimensions"][0].pop("id"))),
    ("version 2 number above the table", "maturity", broken(obs, lambda d: d["dimensions"][0].update(number=TOP + 1))),
    ("version 2 number true", "maturity", broken(obs, lambda d: d["dimensions"][0].update(number=True))),
    ("na_criteria dimension true", "maturity", broken(obs, lambda d: d.update(na_criteria=NA(True)))),
    ("na_criteria dimension 2.5", "maturity", broken(obs, lambda d: d.update(na_criteria=NA(2.5)))),
    ("na_criteria with a blank reason", "maturity", broken(obs, lambda d: d.update(na_criteria=[{**NA(2)[0], "reason": " "}]))),
    ("model_version 3", "maturity", broken(obs, lambda d: d.update(model_version=3))),
    ("an overall average", "maturity", broken(obs, lambda d: d.update(average=2))),
    ("version 1 with ids", "maturity", broken(obs, lambda d: d.pop("model_version"))),
    ("version 1 name of another number", "maturity", broken(obs, lambda d: v1(d, "SLOs"))),
    ("SRE with an id", "maturity", broken(sre, lambda d: d["dimensions"][0].update(id="business_functions"))),
    ("SRE name of another number", "maturity", broken(sre, lambda d: d["dimensions"][0].update(name="On-call health"))),
    ("SRE with model_version", "maturity", broken(sre, lambda d: d.update(model_version=2))),
    ("SRE number 11", "maturity", broken(sre, lambda d: d["dimensions"][0].update(number=11))),
    ("SRE referring to sre", "maturity", broken(sre, lambda d: d["dimensions"][1].update(refers_to="sre/4"))),
    ("no scope", "maturity", broken(obs, lambda d: d.pop("scope"))),
    ("blank journey", "maturity", broken(obs, lambda d: d["scope"].update(journeys=[" "]))),
    ("unknown stage status", "engagement-state", broken(state, lambda d: d["stages"][0].update(status="approved"))),
    ("five stages", "engagement-state", broken(state, lambda d: d["stages"].pop())),
    ("stage 7", "engagement-state", broken(state, lambda d: d["stages"][0].update(number=7))),
    ("stage number true", "engagement-state", broken(state, lambda d: d["stages"][0].update(number=True))),
    ("stage number 1.5", "engagement-state", broken(state, lambda d: d["stages"][0].update(number=1.5))),
    ("harness not a version", "engagement-state", broken(state, lambda d: d["stages"][0].update(harness="latest"))),
    ("acting_as_owner false", "engagement-state", broken(state, lambda d: d["stages"][0].update(acting_as_owner=False))),
    ("review without file", "engagement-state", broken(state, lambda d: d["stages"][2]["reviews"][0].pop("file"))),
    ("unknown prepared", "engagement-state", broken(state, lambda d: d["stages"][2]["reviews"][0].update(prepared="ai"))),
    ("negative hours", "engagement-state", broken(state, lambda d: d["stages"][2]["reviews"][0].update(review_hours=-1))),
    ("question blocking stage 9", "engagement-state", broken(state, lambda d: d["questions"][0].update(blocks=[9]))),
    ("question blocking true", "engagement-state", broken(state, lambda d: d["questions"][0].update(blocks=[True]))),
    ("empty question id", "engagement-state", broken(state, lambda d: d["questions"][0].update(id=""))),
    ("blank question", "engagement-state", broken(state, lambda d: d["questions"][0].update(question="   "))),
    ("unknown acceptance state", "engagement-state", broken(state, lambda d: d.update(acceptance={"state": "done"}))),
    ("acceptance by role sponsor", "engagement-state", broken(state, lambda d: d.update(
        acceptance={"state": "technically_complete", "by": {"name": "Dana Lee", "role": "sponsor"}}))),
    ("on_behalf_of inside acceptance.by", "engagement-state", broken(state, lambda d: d.update(
        acceptance={"state": "technically_complete", "by": {"name": "Bo", "role": "delegate", "on_behalf_of": "sponsor"}}))),
    ("date not a date", "engagement-state", broken(state, lambda d: d["scope"].update(access_granted_on="next week"))),
    ("date with a space before it", "engagement-state", broken(state, lambda d: d["scope"].update(access_granted_on=" 2027-04-06"))),
    ("30 February (format: date)", "engagement-state", broken(state, lambda d: d["scope"].update(access_granted_on="2027-02-30"))),
    ("unknown assessment", "engagement-state", broken(state, lambda d: d.update(assessment="security"))),
    ("answer role boss", "engagement-state", broken(state, lambda d: d["questions"][0].update(answered_by={"name": "Ada", "role": "boss"}))),
    ("answer without role", "engagement-state", broken(state, lambda d: d["questions"][0].update(answered_by={"name": "Ada"}))),
    ("on_behalf_of inside answered_by", "engagement-state", broken(state, lambda d: d["questions"][0].update(
        answered_by={"name": "Ada", "role": "delegate", "on_behalf_of": "sponsor"}))),
    ("blank on_behalf_of", "engagement-state", broken(state, lambda d: d["questions"][0].update(on_behalf_of=" "))),
    ("former_leads as text", "engagement-state", broken(state, lambda d: d["scope"].update(former_leads="Ada Smith"))),
    ("former_leads null", "engagement-state", broken(state, lambda d: d["scope"].update(former_leads=None))),
    ("blank former lead", "engagement-state", broken(state, lambda d: d["scope"].update(former_leads=[" "]))),
    ("lead correction without decision_ref", "engagement-state", broken(state, lambda d: d["scope"].update(
        lead_corrections=[{"name": "Bo Chen", "date": "2027-01-09"}]))),
    ("lead correction with a reason key", "engagement-state", broken(state, lambda d: d["scope"].update(
        lead_corrections=[{"name": "Bo Chen", "decision_ref": "D-50", "date": "2027-01-09", "reason": "typo"}]))),
    ("lead_corrections as text", "engagement-state", broken(state, lambda d: d["scope"].update(lead_corrections="Bo Chen"))),
    ("superseded_by without superseded_ref", "engagement-state", broken(state, lambda d: d["questions"][0].update(superseded_by="Q-02"))),
    ("superseded_ref without superseded_by", "engagement-state", broken(state, lambda d: d["questions"][0].update(superseded_ref="D-30"))),
]
# Structured answers the schema must accept: a delegate for the sponsor, a lead answer, former leads.
good = [
    ("delegate answer on the sponsor's behalf", broken(state, lambda d: d["questions"][0].update(
        answered_by={"name": "Ada Smith", "role": "delegate"}, on_behalf_of="sponsor"))),
    ("lead answer", broken(state, lambda d: d["questions"][0].update(answered_by={"name": "engagement lead", "role": "lead"}))),
    ("former leads listed", broken(state, lambda d: d["scope"].update(former_leads=["Bo Lee"]))),
    ("a lead correction", broken(state, lambda d: d["scope"].update(
        lead_corrections=[{"name": "Bo Chen", "decision_ref": "D-50", "date": "2027-01-09"}]))),
    ("a superseded question", broken(state, lambda d: d["questions"][0].update(superseded_by="Q-02", superseded_ref="D-30"))),
]
refused = [label for label, doc in good if errors("engagement-state", doc)]
if refused:
    ko(f"structured answers the schema refuses: {', '.join(refused)}")
else:
    ok(f"{len(good)} structured-answer copies are accepted")
missed = [label for label, name, doc in cases if not errors(name, doc)]
if missed:
    ko(f"broken copies the schemas accept: {', '.join(missed)}")
else:
    ok(f"{len(cases)} broken copies of the examples are refused")
# Key cases fail for the expected reason: the instance path, the keyword (None: a false schema),
# and where it matters the branch (version selection) or the inner keyword (a date's format).
elses = lambda n: lambda e: list(e.schema_path).count("else") == n
inner = lambda kw: lambda e: any(c.validator == kw for c in e.context)
EXPECT = {
    "version 2 number above the table": (("dimensions", 0, "number"), "enum", None),
    "version 2 number true": (("dimensions", 0, "number"), "type", None),
    "level 6": (("dimensions", 0, "level"), "maximum", None),
    "level true": (("dimensions", 0, "level"), "type", None),
    "level 2.5": (("dimensions", 0, "level"), "type", None),
    "version 2 id of another number": (("dimensions", 0, "id"), "const", elses(1)),
    "version 2 name of another number": (("dimensions", 0, "name"), "const", elses(1)),
    "version 1 with ids": (("dimensions", 0), None, elses(2)),
    "version 1 name of another number": (("dimensions", 0, "name"), "const", elses(2)),
    "SRE with an id": (("dimensions", 0), None, elses(0)),
    "SRE name of another number": (("dimensions", 0, "name"), "const", elses(0)),
    "SRE with model_version": ((), None, elses(0)),
    "SRE number 11": (("dimensions", 0, "number"), "enum", elses(0)),
    "stage 7": (("stages", 0, "number"), "enum", None),
    "stage number true": (("stages", 0, "number"), "type", None),
    "stage number 1.5": (("stages", 0, "number"), "type", None),
    "question blocking true": (("questions", 0, "blocks", 0), "type", None),
    "30 February (format: date)": (("scope", "access_granted_on"), "anyOf", inner("format")),
    "date with a space before it": (("scope", "access_granted_on"), "anyOf", inner("pattern")),
}
byname = {label: (name, doc) for label, name, doc in cases}
wrong = []
for label, (path, keyword, check) in EXPECT.items():
    errs = errors(*byname[label])
    if not any(tuple(e.absolute_path) == path and e.validator == keyword and (check is None or check(e)) for e in errs):
        wrong.append(f"{label}: expected {'.'.join(map(str, path)) or '(root)'} {keyword}; got "
                     + "; ".join(f"{'.'.join(map(str, e.absolute_path)) or '(root)'} {e.validator}" for e in errs[:4]))
if wrong:
    ko("broken copies refused for another reason than expected:\n  " + "\n  ".join(wrong))
else:
    ok(f"{len(EXPECT)} key cases are refused at the expected path, by the expected keyword and branch")
sys.exit(fail)
PY
