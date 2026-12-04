#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# The JSON Schemas in schemas/ (YAML) stay in step with the tools that are the authority:
# - every value set in a schema equals the tool's constant (read by parsing, not importing);
# - the examples validate; the templates do, but for their square-bracket placeholders;
# - every fixture the tool accepts validates, and so does what --migrate writes: the schema
#   is never stricter than the tool, unknown field names aside;
# - each template and example names its schema on its first line, by a path that resolves;
# - broken copies of the examples are refused (the validator and the schema do catch errors).
# Validation uses a minimal validator for the draft-07 subset the schemas use (no jsonschema
# package); a keyword outside the subset fails the test rather than being ignored.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
python3 - "$here/../.." <<'PY'
import ast, copy, datetime, glob, os, re, subprocess, sys, tempfile
import yaml
root = sys.argv[1]
fail = 0
def ok(msg): print(f"✓ {msg}")
def ko(msg):
    global fail
    print(f"✗ {msg}"); fail = 1

# ---- minimal validator: the draft-07 keywords below, nothing else ----
ANNOTATIONS = {"$schema", "title", "description", "$comment", "definitions", "default", "examples"}
KEYWORDS = {"type", "enum", "const", "properties", "required", "additionalProperties", "items",
            "minItems", "maxItems", "minimum", "maximum", "pattern", "allOf", "if", "then", "else", "$ref"}

def jtype(v):
    if v is None: return "null"
    if isinstance(v, bool): return "boolean"
    if isinstance(v, int): return "integer"
    if isinstance(v, float): return "number"
    if isinstance(v, str): return "string"
    if isinstance(v, list): return "array"
    if isinstance(v, dict): return "object"
    return type(v).__name__

def same(a, b):  # JSON equality: true is not 1, 2 is 2.0
    if isinstance(a, bool) or isinstance(b, bool):
        return isinstance(a, bool) and isinstance(b, bool) and a == b
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return a == b
    return jtype(a) == jtype(b) and a == b

def has_type(v, t):
    return jtype(v) == t or (t == "number" and jtype(v) == "integer")

def resolve(root_schema, ref):
    if not ref.startswith("#/"):
        raise ValueError(f"only local $ref is supported: {ref}")
    node = root_schema
    for part in ref[2:].split("/"):
        node = node[part]
    return node

def validate(s, v, path, rs, errs):
    if s is True:
        return
    if s is False:
        errs.append((path, "not allowed here")); return
    unknown = set(s) - KEYWORDS - ANNOTATIONS
    if unknown:
        raise ValueError(f"keyword outside the validator's subset at {path}: {sorted(unknown)}")
    if "$ref" in s:
        if set(s) - {"$ref"} - ANNOTATIONS:
            raise ValueError(f"$ref with sibling keywords at {path} (draft-07 ignores them)")
        validate(resolve(rs, s["$ref"]), v, path, rs, errs); return
    if "type" in s:
        types = s["type"] if isinstance(s["type"], list) else [s["type"]]
        if not any(has_type(v, t) for t in types):
            errs.append((path, f"type {jtype(v)}, expected {'/'.join(types)}")); return
    if "enum" in s and not any(same(v, e) for e in s["enum"]):
        errs.append((path, f"{v!r} not one of {s['enum']}"))
    if "const" in s and not same(v, s["const"]):
        errs.append((path, f"{v!r} is not {s['const']!r}"))
    if isinstance(v, (int, float)) and not isinstance(v, bool):
        if "minimum" in s and v < s["minimum"]: errs.append((path, f"{v} below {s['minimum']}"))
        if "maximum" in s and v > s["maximum"]: errs.append((path, f"{v} above {s['maximum']}"))
    if isinstance(v, str) and "pattern" in s and not re.search(s["pattern"], v):
        errs.append((path, f"{v!r} does not match {s['pattern']}"))
    if isinstance(v, dict):
        props = s.get("properties", {})
        for k in s.get("required", []):
            if k not in v: errs.append((path, f"missing {k}"))
        for k, x in v.items():
            if k in props:
                validate(props[k], x, path + (k,), rs, errs)
            elif "additionalProperties" in s:
                ap = s["additionalProperties"]
                if ap is False: errs.append((path + (k,), "unknown field"))
                else: validate(ap, x, path + (k,), rs, errs)
    if isinstance(v, list):
        if "minItems" in s and len(v) < s["minItems"]: errs.append((path, f"fewer than {s['minItems']} items"))
        if "maxItems" in s and len(v) > s["maxItems"]: errs.append((path, f"more than {s['maxItems']} items"))
        if "items" in s:
            for i, x in enumerate(v): validate(s["items"], x, path + (i,), rs, errs)
    for sub in s.get("allOf", []):
        validate(sub, v, path, rs, errs)
    if "if" in s:
        probe = []; validate(s["if"], v, path, rs, probe)
        branch = s.get("then") if not probe else s.get("else")
        if branch is not None: validate(branch, v, path, rs, errs)

def plain(v):  # what an editor sees: dates as text, keys as text
    if isinstance(v, (datetime.date, datetime.datetime)): return v.isoformat()
    if isinstance(v, dict): return {(k if isinstance(k, str) else str(k).lower()): plain(x) for k, x in v.items()}
    if isinstance(v, list): return [plain(x) for x in v]
    return v

def errors(schema, doc):
    out = []; validate(schema, plain(doc), (), schema, out); return out

def at(doc, path):
    for p in path: doc = doc[p]
    return doc

def placeholder(v):  # [x] unquoted (a one-item list) or "[x]" quoted
    return (isinstance(v, list) and len(v) == 1 and not isinstance(v[0], (list, dict))) or \
        (isinstance(v, str) and v.strip().startswith("[") and v.strip().endswith("]"))

def show(errs):
    return "; ".join(f"{'.'.join(map(str, p)) or '(root)'}: {m}" for p, m in errs[:6])

def load(p):
    with open(p, encoding="utf-8") as f: return yaml.safe_load(f)

schemas = {n: load(f"{root}/schemas/{n}.schema.yml") for n in ("maturity", "engagement-state")}
M, E = schemas["maturity"], schemas["engagement-state"]
D = M["definitions"]

# ---- 1. value sets equal the tools' constants ----
def constants(tool):
    out = {}
    for node in ast.parse(open(f"{root}/tools/{tool}").read()).body:
        if not (isinstance(node, ast.Assign) and len(node.targets) == 1 and isinstance(node.targets[0], ast.Name)):
            continue
        name, val = node.targets[0].id, node.value
        try:
            out[name] = ast.literal_eval(val)
        except (ValueError, TypeError, SyntaxError):
            if isinstance(val, ast.Dict):  # keys only, e.g. MODELS, VERSIONED
                out[name] = {ast.literal_eval(k): None for k in val.keys}
            elif isinstance(val, ast.Call) and getattr(val.func, "attr", "") == "compile" \
                    and isinstance(val.args[0], ast.Constant):
                out[name] = ("re", val.args[0].value)
    return out

mc, sc = constants("maturity.py"), constants("stagegate.py")
v2 = mc["DIMENSIONS_V2"]
pairs = {}
for rule in D["v2_dimension"]["allOf"]:
    pairs[rule["if"]["properties"]["number"]["const"]] = rule["then"]["properties"]["id"]["const"]
version_branch = M["allOf"][0]["else"]["if"]["properties"]["model_version"]["const"]
checks = [
    ("maturity model", M["properties"]["model"]["enum"], mc["MODELS"]),
    ("maturity model_version", M["properties"]["model_version"]["enum"], mc["VERSIONED"]),
    ("maturity ids from version", [version_branch], [mc["CURRENT_VERSION"]]),
    ("maturity status", D["dimension"]["properties"]["status"]["enum"], mc["STATUSES"]),
    ("maturity evidence type", D["evidence"]["properties"]["type"]["enum"], mc["EVIDENCE_TYPES"]),
    ("maturity confidence", D["dimension"]["properties"]["confidence"]["enum"], mc["CONFIDENCE"]),
    ("maturity v2 numbers (definitions.v2_number)", D["v2_number"]["enum"], v2),
    ("maturity v2 ids (definitions.v2_id)", D["v2_id"]["enum"], [i for _, i in v2.values()]),
    ("maturity v1 numbers", D["v1_dimension"]["properties"]["number"]["enum"], mc["DIMENSIONS_V1"]),
    ("maturity SRE numbers", D["sre_dimension"]["properties"]["number"]["enum"], mc["SRE_DIMENSIONS"]),
    ("maturity refers_to from SRE (definitions.refers_to_observability)", D["refers_to_observability"]["enum"],
     [f"observability/{n}" for n in v2] + [f"observability/{i}" for _, i in v2.values()]),
    ("maturity refers_to from observability", D["refers_to_sre"]["enum"], [f"sre/{n}" for n in mc["SRE_DIMENSIONS"]]),
    ("stagegate assessment", E["properties"]["assessment"]["enum"], sc["ASSESSMENTS"]),
    ("stagegate stage numbers", E["definitions"]["stage"]["properties"]["number"]["enum"], sc["STAGES"]),
    ("stagegate question blocks", E["definitions"]["question"]["properties"]["blocks"]["items"]["enum"], sc["STAGES"]),
    ("stagegate status", E["definitions"]["stage"]["properties"]["status"]["enum"], sc["STATUSES"]),
    ("stagegate recheck", E["definitions"]["stage"]["properties"]["recheck"]["enum"], sc["RECHECK"]),
    ("stagegate prepared", E["definitions"]["review"]["properties"]["prepared"]["enum"], sc["PREPARED"]),
    ("stagegate acceptance state", E["properties"]["acceptance"]["properties"]["state"]["enum"], sc["ACCEPTANCE"]),
]
for label, got, want in checks:
    if sorted(map(str, got)) != sorted(map(str, want)) or len(got) != len(set(map(str, got))):
        lack, extra = sorted(set(map(str, want)) - set(map(str, got))), sorted(set(map(str, got)) - set(map(str, want)))
        ko(f"{label}: the schema lacks {lack or 'nothing'} and has extra {extra or 'nothing'} (or a value twice)")
    else:
        ok(f"{label} = tool")
# The optional dimensions (VERSIONED, MODELS: the second item of each value) only change warning
# W01, which the schema does not check; each must still be a number the schema lists.
def optional_sets(name):
    for node in ast.parse(open(f"{root}/tools/maturity.py").read()).body:
        if isinstance(node, ast.Assign) and getattr(node.targets[0], "id", "") == name:
            return {ast.literal_eval(k): set(ast.literal_eval(v.elts[1])) for k, v in zip(node.value.keys, node.value.values)}
    return {}
numbers = {1: D["v1_dimension"]["properties"]["number"]["enum"], 2: D["v2_number"]["enum"],
           "sre": D["sre_dimension"]["properties"]["number"]["enum"]}
opt = {**optional_sets("VERSIONED"), "sre": optional_sets("MODELS").get("sre")}
if not opt.get(2) or any(o is None or not o <= set(numbers[k]) for k, o in opt.items()):
    ko(f"maturity optional dimensions {opt} not all in the schema's numbers")
else:
    ok("maturity optional dimensions (VERSIONED, MODELS) are numbers the schema lists")
if pairs != {n: i for n, (_, i) in v2.items()}:
    want = {n: i for n, (_, i) in v2.items()}
    diff = sorted(set(want.items()) ^ set(pairs.items()))
    ko(f"maturity v2 number/id pairs (definitions.v2_dimension.allOf) differ from maturity.py DIMENSIONS_V2 in {diff}")
else:
    ok("maturity v2 number/id pairs = maturity.py DIMENSIONS_V2")
wired = (D["v2_dimension"]["properties"]["number"] == {"$ref": "#/definitions/v2_number"}
         and D["na_criterion"]["properties"]["dimension"] == {"$ref": "#/definitions/v2_number"}
         and D["v2_dimension"]["properties"]["id"] == {"$ref": "#/definitions/v2_id"}
         and D["sre_dimension"]["properties"]["refers_to"] == {"$ref": "#/definitions/refers_to_observability"})
ok("maturity: version 2 numbers and ids are kept in one place each") if wired else \
    ko("maturity: v2_dimension, na_criterion and sre_dimension must use v2_number, v2_id and refers_to_observability")
stages = E["properties"]["stages"]
if stages["minItems"] != len(sc["STAGES"]) or stages["maxItems"] != len(sc["STAGES"]):
    ko(f"stagegate: stages must hold {len(sc['STAGES'])} items in the schema")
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

# ---- 2. examples validate; templates but for their placeholders ----
def sre_state(text):  # what tools/agent/init-engagement.sh writes for an SRE assessment
    return re.sub(r"(?m)^# assessment: observability .*$", "assessment: sre", text)

docs = [("maturity", f, False) for f in ("example/maturity.yml", "sre/example/maturity.yml")]
docs += [("engagement-state", f, False) for f in ("example/agent/engagement-state.yml", "sre/example/agent/engagement-state.yml")]
docs += [("maturity", "templates/maturity.yml", True), ("engagement-state", "templates/engagement-state.yml", True)]
for name, rel, template in docs:
    doc = load(f"{root}/{rel}")
    errs = errors(schemas[name], doc)
    if template:
        errs = [(p, m) for p, m in errs if not placeholder(at(plain(doc), p))]
    if errs:
        ko(f"{rel}: {show(errs)}")
    else:
        ok(f"{rel} validates{' (placeholders aside)' if template else ''}")
sre_t = yaml.safe_load(sre_state(open(f"{root}/templates/engagement-state.yml").read()))
errs = [(p, m) for p, m in errors(E, sre_t) if not placeholder(at(plain(sre_t), p))]
if sre_t.get("assessment") != "sre" or errs:
    ko(f"templates/engagement-state.yml as an SRE state file: {sre_t.get('assessment')!r}; {show(errs)}")
else:
    ok("templates/engagement-state.yml as an SRE state file validates (placeholders aside)")

# ---- 3. what the tool accepts, the schema accepts ----
def tool_ok(*cmd):
    return subprocess.run([sys.executable, *cmd], capture_output=True, text=True)

accepted = 0
for f in sorted(glob.glob(f"{root}/tools/tests/fixtures/maturity/*.yml")):
    if f.endswith("/v1-model.yml"):  # the frozen version 1 table, not a scoring file
        continue
    if tool_ok(f"{root}/tools/maturity.py", "--check", f).returncode == 0:
        accepted += 1
        errs = errors(M, load(f))
        if errs: ko(f"{os.path.relpath(f, root)}: maturity.py accepts it, the schema does not: {show(errs)}")
    mig = tool_ok(f"{root}/tools/maturity.py", "--migrate", f)
    if mig.returncode == 0:
        accepted += 1
        errs = errors(M, yaml.safe_load(mig.stdout))
        if errs: ko(f"--migrate {os.path.relpath(f, root)}: the output does not validate: {show(errs)}")
for f in sorted(glob.glob(f"{root}/tools/tests/fixtures/stagegate/*.yml")):
    if tool_ok(f"{root}/tools/stagegate.py", "lint", f).returncode == 0:
        accepted += 1
        errs = errors(E, load(f))
        if errs: ko(f"{os.path.relpath(f, root)}: stagegate.py accepts it, the schema does not: {show(errs)}")
if accepted < 10:
    ko(f"only {accepted} fixtures accepted by the tools: the comparison reads too little")
else:
    ok(f"{accepted} files the tools accept (fixtures, --migrate output) validate")

# ---- 4. each template and example names its schema on its first line ----
for name, rel, _ in docs:
    first = open(f"{root}/{rel}").readline().rstrip("\n")
    m = re.fullmatch(r"# yaml-language-server: \$schema=(\S+)", first)
    target = os.path.normpath(os.path.join(os.path.dirname(f"{root}/{rel}"), m[1])) if m else None
    if target != os.path.normpath(f"{root}/schemas/{name}.schema.yml"):
        ko(f"{rel}: the first line must be '# yaml-language-server: $schema=' with the relative path of schemas/{name}.schema.yml; got {first!r}")
    else:
        ok(f"{rel}: names schemas/{name}.schema.yml")

# ---- 5. broken copies are refused ----
obs, sre = load(f"{root}/example/maturity.yml"), load(f"{root}/sre/example/maturity.yml")
state = load(f"{root}/example/agent/engagement-state.yml")
def broken(base, change):
    d = copy.deepcopy(base); change(d); return d
cases = [
    ("misspelled field", M, broken(obs, lambda d: d["dimensions"][0].update(confidance="high"))),
    ("unknown status", M, broken(obs, lambda d: d["dimensions"][0].update(status="done"))),
    ("level 6", M, broken(obs, lambda d: d["dimensions"][0].update(level=6))),
    ("level as text", M, broken(obs, lambda d: d["dimensions"][0].update(level="2"))),
    ("unknown evidence type", M, broken(obs, lambda d: d["dimensions"][0]["evidence"][0].update(type="slide"))),
    ("version 2 id of another number", M, broken(obs, lambda d: d["dimensions"][0].update(id="slos"))),
    ("version 2 without an id", M, broken(obs, lambda d: d["dimensions"][0].pop("id"))),
    ("version 2 number 15", M, broken(obs, lambda d: d["dimensions"][0].update(number=15))),
    ("model_version 3", M, broken(obs, lambda d: d.update(model_version=3))),
    ("an overall average", M, broken(obs, lambda d: d.update(average=2))),
    ("version 1 with ids", M, broken(obs, lambda d: d.pop("model_version"))),
    ("SRE with an id", M, broken(sre, lambda d: d["dimensions"][0].update(id="business_functions"))),
    ("SRE with model_version", M, broken(sre, lambda d: d.update(model_version=2))),
    ("SRE number 11", M, broken(sre, lambda d: d["dimensions"][0].update(number=11))),
    ("SRE referring to sre", M, broken(sre, lambda d: d["dimensions"][1].update(refers_to="sre/4"))),
    ("no scope", M, broken(obs, lambda d: d.pop("scope"))),
    ("unknown stage status", E, broken(state, lambda d: d["stages"][0].update(status="approved"))),
    ("five stages", E, broken(state, lambda d: d["stages"].pop())),
    ("stage 7", E, broken(state, lambda d: d["stages"][0].update(number=7))),
    ("harness not a version", E, broken(state, lambda d: d["stages"][0].update(harness="latest", agent="x"))),
    ("acting_as_owner false", E, broken(state, lambda d: d["stages"][0].update(acting_as_owner=False))),
    ("review without file", E, broken(state, lambda d: d["stages"][2]["reviews"][0].pop("file"))),
    ("unknown prepared", E, broken(state, lambda d: d["stages"][2]["reviews"][0].update(prepared="ai"))),
    ("negative hours", E, broken(state, lambda d: d["stages"][2]["reviews"][0].update(review_hours=-1))),
    ("question blocking stage 9", E, broken(state, lambda d: d["questions"][0].update(blocks=[9]))),
    ("unknown acceptance state", E, broken(state, lambda d: d.update(acceptance={"state": "done"}))),
    ("date not a date", E, broken(state, lambda d: d["scope"].update(access_granted_on="next week"))),
    ("unknown assessment", E, broken(state, lambda d: d.update(assessment="security"))),
]
missed = [label for label, schema, doc in cases if not errors(schema, doc)]
if missed:
    ko(f"broken copies the schemas accept: {', '.join(missed)}")
else:
    ok(f"{len(cases)} broken copies of the examples are refused")
sys.exit(fail)
PY
