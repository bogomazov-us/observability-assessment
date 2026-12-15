#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for both assessment types in tools/replay.py snapshot (story 2.5 of planning/replay), on the
# SRE and combined engagements of story 5.5 (fixtures/replay, built with --engagement), whose
# ground truth (sre/reference.yml, combined/reference.yml and the two attribution records) is the
# oracle. --assessment chooses the type and the state file verifies it (RS21, RS22); the leave
# must list the type (RT15) and, in a combined engagement, cover the other type's shared context
# (RS25); the SRE snapshot is written to replay/sre/ and STORE/sre/stage-4/ with every file in its
# class; in the combined engagement both types snapshot from their own commits, the second without
# touching the first; provenance comes from each finding's creation commit, an unattributed input
# finding needs its row in the input attribution record (RS24), a review file named by both state
# files refuses (RS23), --supplied is refused there (RS26); every reference candidate is stored and
# hashed at snapshot time; a side branch forked before the SRE set-up refuses (RB06); a version 1
# manifest and one read with the other type refuse (RM02 to RM04). No network.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
kit="$here/../.."
fx="$here/fixtures/replay"
T="$(mktemp -d)"; trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
fail=0
ok() { echo "✓ $*"; }
ko() { echo "✗ $*"; fail=1; }
run() { set +e; out="$("$@" 2>&1)"; code=$?; set -e; }
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME="Replay Fixture" GIT_AUTHOR_EMAIL=fixture@replay GIT_COMMITTER_NAME="Replay Fixture" \
  GIT_COMMITTER_EMAIL=fixture@replay GIT_AUTHOR_DATE=2027-07-10T09:00:00+00:00 GIT_COMMITTER_DATE=2027-07-10T09:00:00+00:00
cat >"$T/drive.py" <<'PY'
import datetime, sys
sys.path.insert(0, sys.argv[1])
import replay
sys.exit(replay.main(sys.argv[3:], today=datetime.date.fromisoformat(sys.argv[2])))
PY

S="$T/sre" C="$T/combined"
for k in sre combined; do
  run "$fx/build.sh" --engagement "$k" "$T/$k"
  [ $code -eq 0 ] || { ko "the $k fixture does not build: $out"; exit 1; }
  mkdir -p "$T/$k/replay" "$T/store-$k"
done
SS="$(cd "$T/store-sre" && pwd -P)" CS="$(cd "$T/store-combined" && pwd -P)"
# record REPO DECISION STORE [LINE...]: the retention record, with LINEs (assessments, cross_type_context)
record() {
  local repo="$1" ref="$2" store="$3"; shift 3
  { cat <<EOF
decision_ref: $ref
store: $store
environment: an isolated runner with no client credentials
model_provider: the provider approved in D-02
responsible: the engagement lead
data_categories: [incident, paging, deploy and backup exports, findings, transcripts]
delete_by: 2027-10-31
withdrawn_ref: null
EOF
    printf '%s\n' "$@"; } >"$repo/replay/retention.yml"
}
# snapshot REPO TYPE INPUT REFERENCE [ARGS...]: on day 2027-07-15, with both reasons
snapshot() {
  local repo="$1" type="$2" a="$3" b="$4"; shift 4
  run python3 "$T/drive.py" "$kit/tools" 2027-07-15 snapshot --repo "$repo" --assessment "$type" --input-commit "$a" \
    --reference-commit "$b" --reason-input "the last commit before stage 4 began drafting" \
    --reason-reference "the confirmation that closed that run" "$@"
}
# only RULE...: the refusals in $out name exactly these rules
only() {
  local got want
  got="$({ grep -oE ': R[TBSM][0-9]{2} ' <<<"$out" || true; } | tr -d ': ' | sort -u | tr '\n' ' ')"
  want="$(printf '%s\n' "$@" | sort -u | tr '\n' ' ')"
  [ "$got" = "$want" ] && ok "  and no other reason" || ko "  reasons $got, expected $want: $out"
}
# has RULE TEXT: exit 1 and a line holding `: RULE ` and TEXT
has() { [ $code -eq 1 ] && grep -F ": $1 " <<<"$out" | grep -qF -- "$2"; }
# sre_clean STORE REPO: the SRE type's snapshot and manifest removed; the attribution record kept
sre_clean() { chmod -R u+w "$1/sre" 2>/dev/null || true; rm -rf "$1/sre/stage-4" "$2/replay/sre/manifest.yml"; }
# sre_none STORE REPO: no SRE snapshot or manifest is written
sre_none() { [ ! -e "$1/sre/stage-4" ] && [ ! -e "$2/replay/sre/manifest.yml" ] && [ -z "$(find "$1" "$2/replay" -name '*.partial*')" ]; }
G() { git -C "$1" "${@:2}"; }
fp() { (cd "$1" && find . -type f -print0 | sort -z | xargs -0 shasum -a 256); }
# with_state REPO REV PATH 'KEY: VALUE'|-KEY: a blob of the state file at PATH in REV with KEY set, or removed
with_state() {
  G "$1" show "$2:$3" | python3 -c 'import sys, yaml
doc = yaml.safe_load(sys.stdin)
arg = sys.argv[1]
if arg.startswith("-"):
    doc.pop(arg[1:], None)
else:
    doc.update(yaml.safe_load(arg))
sys.stdout.write(yaml.safe_dump(doc, sort_keys=False))' "$4" | G "$1" hash-object -w --stdin
}
# tree REPO REV MODE,OID,PATH... [-PATH...]: the tree of REV with entries added (or removed), through a temporary index
tree() {
  local repo="$1" rev="$2" idx="$T/index.$$"; shift 2
  rm -f "$idx"
  GIT_INDEX_FILE="$idx" G "$repo" read-tree "$rev"
  for e in "$@"; do
    if [ "${e#-}" != "$e" ]; then GIT_INDEX_FILE="$idx" G "$repo" update-index --force-remove "${e#-}"
    else GIT_INDEX_FILE="$idx" G "$repo" update-index --add --cacheinfo "$e"; fi
  done
  GIT_INDEX_FILE="$idx" G "$repo" write-tree; rm -f "$idx"
}
ct() { local repo="$1" t="$2" msg="$3"; shift 3; local p=(); for x in "$@"; do p+=(-p "$x"); done; G "$repo" commit-tree "$t" ${p[@]+"${p[@]}"} -m "$msg"; }
SST=assessment/sre/engagement-state.yml

# ---- the SRE engagement ----
record "$S" D-11 "$SS" "assessments: [sre]"
snapshot "$S" sre input reference --supplied F-001,F-002
if [ $code -eq 0 ] && grep -q "^snapshot written: 17 files in $SS/sre/stage-4/snapshot" <<<"$out" \
  && grep -qF "  reference: 9 findings in $SS/sre/stage-4/reference" <<<"$out" && grep -qF "  state file: $SST" <<<"$out"; then
  ok "sre: --assessment sre snapshots the SRE engagement, reading its own state file by default"
else ko "sre: exit $code: $out"; fi
[ -f "$S/replay/sre/manifest.yml" ] && [ ! -e "$S/replay/manifest.yml" ] && [ "$(ls "$SS")" = sre ] && [ "$(ls "$SS/sre")" = stage-4 ] \
  && ok "sre: the manifest is replay/sre/manifest.yml and the store folder sre/stage-4; nothing at the observability places" \
  || ko "sre: places: $(ls -R "$SS" | head -5); $(ls "$S/replay")"

python3 - "$kit" "$S" "$SS" "$(G "$S" rev-parse input)" "$(G "$S" rev-parse reference)" <<'PY' || fail=1
import hashlib, os, subprocess, sys
import yaml
kit, E, store, a, b = sys.argv[1:6]
bad = 0
def check(cond, m):
    global bad
    print(("✓ " if cond else "✗ ") + m)
    bad |= not cond
def tree(rev, under=""):
    out = subprocess.run(["git", "-C", E, "ls-tree", "-r", "--name-only", "-z", rev, *([under] if under else [])],
                         capture_output=True, check=True).stdout.decode()
    return sorted(p for p in out.split("\0") if p)
m = yaml.safe_load(open(os.path.join(E, "replay/sre/manifest.yml")))
snap, ref, left = m["snapshot"]["files"], m["reference_findings"]["files"], m["left_out"]
classes = {f["path"]: f["class"] for f in snap + left}
W = "assessment/sre/"
want = {"README.md": "not_an_input", "decisions.md": "register", "facts.md": "register",
        "assessment/owner-questions.md": "register", W + "engagement-state.yml": "state",
        "assessment/findings/F-001.md": "supplied_finding", "assessment/findings/F-002.md": "supplied_finding"}
for p in ("baseline.md", "inventory.md", "service-catalogue.md", "stage-3-gap.md", "target-model.md",
          "targets/reliability-targets.md") + tuple(f"exports/{x}-2027-05-05.csv" for x in
                                                    ("backups", "deploys", "incidents", "pages", "services")):
    want[W + p] = "confirmed_output"
for n in (1, 2, 3):
    want[f"{W}progress/stage-{n}.md"] = want[f"{W}reviews/stage-{n}-round-1.md"] = "process_record"
check(classes == want and sorted(classes) == tree(a),
      "sre: every file at the input is in its class: the SRE outputs of stages 1 to 3, the shared registers and "
      "findings, the SRE state, its process records")
check(m["manifest"] == 2 and m["assessment"] == "sre" and m["state"] == W + "engagement-state.yml"
      and m["snapshot"]["folder"] == "sre/stage-4/snapshot" and m["reference_findings"]["folder"] == "sre/stage-4/reference"
      and m["combined"] == {"input": False, "reference": False},
      "sre: the manifest is version 2, names the type, the SRE state file and the type's store folders")
truth = yaml.safe_load(open(os.path.join(kit, "tools/tests/fixtures/replay/sre/reference.yml")))["findings"]
check(sorted(f["path"] for f in ref) == tree(b, "assessment/findings/")
      and {f["id"]: f["supplied"] for f in ref} == {k: v["supplied"] for k, v in truth.items()}
      and all(f["class"] == "reference_finding" and f["provenance"] == "single" for f in ref)
      and m["input"]["supplied"] == ["F-001", "F-002"] and m["input"]["supplied_by"] == "declaration",
      "sre: the reference is every finding at the reference, each supplied as sre/reference.yml gives it")
sha = lambda p: hashlib.sha256(open(p, "rb").read()).hexdigest()  # noqa: E731
check(all(sha(os.path.join(store, "sre/stage-4/snapshot", *f["path"].split("/"))) == f["sha256"] for f in snap)
      and all(sha(os.path.join(store, "sre/stage-4/reference", *f["path"].split("/"))) == f["sha256"] for f in ref),
      "sre: every hash matches the file stored")
S_ = yaml.safe_load(open(os.path.join(kit, "schemas/replay-manifest.schema.yml")))
try:
    from jsonschema import Draft7Validator
except ImportError:
    print("- skipped: schema validation of the SRE manifest: jsonschema not installed")
else:
    errs = [e.message for e in Draft7Validator(S_).iter_errors(m)]
    check(not errs, f"sre: the manifest validates against the schema {errs[:2]}")
sys.exit(bad)
PY

snapshot "$S" sre input reference --supplied F-001,F-002
has RS09 "$SS/sre/stage-4" && has RS10 "replay/sre/manifest.yml already exists" \
  && ok "sre: a second SRE snapshot refuses, naming the type's folder and manifest (RS09, RS10)" || ko "sre: second: $out"
only RS09 RS10
sre_clean "$SS" "$S"

snapshot "$S" sre stage4-draft reference --supplied F-001,F-002
has RS04 "assessment/sre/stage-4-notes.md@" && grep -qF "assessment/sre/progress/stage-4.md@" <<<"$out" && sre_none "$SS" "$S" \
  && ok "sre: an input at stage4-draft names the SRE stage 4 notes and progress log (RS04)" || ko "sre: late input: $out"

# The leave must list the type (RT15).
for leave in "" "assessments: [observability]"; do
  record "$S" D-11 "$SS" ${leave:+"$leave"}
  snapshot "$S" sre input reference --supplied F-001,F-002
  has RT15 "the leave does not cover sre" && ! grep -q "boundaries hold" <<<"$out" && sre_none "$SS" "$S" \
    && ok "sre: a leave ${leave:-without assessments (observability only)} refuses an SRE snapshot (RT15), before the boundaries" \
    || ko "sre: RT15 ($leave): $out"
  only RT15
done
record "$S" D-11 "$SS" "assessments: [sre]"

# The option chooses, the state file verifies (RS21), and the folder rule (RS22).
for change in "assessment: observability" "-assessment"; do
  st_in="$(with_state "$S" input "$SST" "$change")" st_ref="$(with_state "$S" reference "$SST" "$change")"
  I="$(ct "$S" "$(tree "$S" input "100644,$st_in,$SST")" "SRE state typed: $change" input)"
  B="$(ct "$S" "$(tree "$S" reference "100644,$st_ref,$SST")" "Confirmed: $change" "$I")"
  snapshot "$S" sre "$I" "$B" --supplied F-001,F-002
  has RS21 "at the input, the state file's assessment is 'observability'" && has RS21 "at the reference" && sre_none "$SS" "$S" \
    && ok "sre: a state file whose assessment is not sre (${change}) refuses at both commits (RS21)" || ko "sre: RS21 $change: $out"
  only RS21
done
OTHER_ST=assessment/sre-type/engagement-state.yml
I="$(ct "$S" "$(tree "$S" input "100644,$(G "$S" rev-parse "input:$SST"),$OTHER_ST")" "An SRE state outside sre/" input)"
B="$(ct "$S" "$(tree "$S" reference "100644,$(G "$S" rev-parse "reference:$SST"),$OTHER_ST")" "Confirmed there" "$I")"
snapshot "$S" sre "$I" "$B" --supplied F-001,F-002 --state "$OTHER_ST"
has RS22 "the SRE state file $OTHER_ST is not in a folder named sre" && sre_none "$SS" "$S" \
  && ok "sre: an SRE state file outside a folder named sre refuses (RS22)" || ko "sre: RS22: $out"
only RS22
snapshot "$S" observability input reference --supplied F-001,F-002 --state "$SST"
[ $code -eq 1 ] && grep -qF ": RT15 the leave does not cover observability" <<<"$out" \
  && ok "sre: the observability type on an SRE-only leave refuses first (RT15)" || ko "sre: obs on SRE leave: $out"

# ---- the combined engagement ----
record "$C" D-22 "$CS" "assessments: [observability, sre]"
# The observability type replays on its own commits, before the SRE type exists.
snapshot "$C" observability input reference --supplied F-001,F-002
[ $code -eq 0 ] && grep -q "^snapshot written: 13 files in $CS/stage-4/snapshot" <<<"$out" && [ -f "$C/replay/manifest.yml" ] \
  && ok "combined: the observability type snapshots from input to reference into stage-4/ and replay/manifest.yml" \
  || ko "combined: observability: $out"
obs_before="$(fp "$CS/stage-4"; shasum -a 256 "$C/replay/manifest.yml")"

snapshot "$C" sre sre-input sre-reference
I1="$(G "$C" rev-parse 'input^{commit}')"
has RS24 "F-001 is unattributed at the input (created at $(G "$C" rev-parse --short input)" && grep -qF "$I1, where both stage 4s or neither" <<<"$out" \
  && grep -qF "RS24 F-002 is unattributed" <<<"$out" && sre_none "$CS" "$C" \
  && ok "combined: F-001 and F-002, written outside both stage 4s, are unattributed; without their rows the SRE snapshot refuses (RS24), naming each creation commit" \
  || ko "combined: RS24 without a record: $out"
only RS24
mkdir -p "$CS/sre"
# resolve FILE: the fixture's record with each creation_commit tag resolved to its commit
resolve() { python3 - "$1" "$C" <<'PY'
import subprocess, sys
import yaml
doc = yaml.safe_load(open(sys.argv[1]))
for r in doc["rows"]:
    r["creation_commit"] = subprocess.run(["git", "-C", sys.argv[2], "rev-parse", f"{r['creation_commit']}^{{commit}}"],
                                          capture_output=True, text=True, check=True).stdout.strip()
sys.stdout.write(yaml.safe_dump(doc, sort_keys=False))
PY
}
AI="$CS/sre/attribution-input.yml"
resolve "$fx/combined/attribution-input.yml" >"$AI"; cp "$AI" "$T/attribution-input.yml"
snapshot "$C" sre sre-input sre-reference
[ $code -eq 0 ] && grep -q "^snapshot written: 24 files in $CS/sre/stage-4/snapshot (confirmed_output 11, register 3, state 1, context_finding 9)" <<<"$out" \
  && grep -qF "  reference: 11 findings in $CS/sre/stage-4/reference, of which unattributed: F-019, F-020" <<<"$out" \
  && grep -qF "  supplied: none" <<<"$out" \
  && ok "combined: with the input attribution record, the SRE type snapshots from sre-input to sre-reference" || ko "combined: SRE: $out"
[ "$obs_before" = "$(fp "$CS/stage-4"; shasum -a 256 "$C/replay/manifest.yml")" ] && [ -f "$C/replay/sre/manifest.yml" ] \
  && ok "combined: each type into its own manifest and store folder; the SRE snapshot leaves the observability one as it was" \
  || ko "combined: the observability snapshot changed"

python3 - "$kit" "$C" "$CS" <<'PY' || fail=1
import hashlib, os, subprocess, sys
import yaml
kit, E, store = sys.argv[1:4]
sys.path.insert(0, os.path.join(kit, "tools"))
import replay
bad = 0
def check(cond, m):
    global bad
    print(("✓ " if cond else "✗ ") + m)
    bad |= not cond
def rev(t):
    return subprocess.run(["git", "-C", E, "rev-parse", f"{t}^{{commit}}"], capture_output=True, text=True, check=True).stdout.strip()
m = yaml.safe_load(open(os.path.join(E, "replay/sre/manifest.yml")))
truth = yaml.safe_load(open(os.path.join(kit, "tools/tests/fixtures/replay/combined/reference.yml")))
snap, ref = m["snapshot"]["files"], m["reference_findings"]["files"]
rlo = m["reference_findings"]["left_out"]
by_id = {}
for f in snap:
    if "id" in f:
        by_id.setdefault(f["id"], {})["input"] = f
for f in ref + rlo:
    by_id.setdefault(f["id"], {})["reference"] = f
check(sorted(by_id) == sorted(truth["findings"]), f"combined: every finding of the ground truth is in the manifest {sorted(by_id)}")
wrong = []
for fid, t in truth["findings"].items():
    e = by_id.get(fid, {})
    at_ref = e.get("reference", {})
    if at_ref.get("creation_commit") != rev(t["created"]) or at_ref.get("provenance") != t["provenance"]:
        wrong.append(f"{fid}: created/provenance {at_ref.get('creation_commit', '')[:8]} {at_ref.get('provenance')}")
    att = t.get("attribution")
    if att and att["record"] == "input":
        if e["input"].get("attribution") != {"record": "input", "type": att["type"]}:
            wrong.append(f"{fid}: input attribution {e['input'].get('attribution')}")
    # the class at snapshot time: the ground truth's, except an unattributed finding new at the
    # reference, whose attribution comes with the eligibility sheet (story 2.4)
    want = "unattributed_finding" if att and att["record"] == "reference" else t["class"]
    got = e["input"]["class"] if "input" in e else at_ref.get("class")
    if got != want:
        wrong.append(f"{fid}: class {got}, not {want}")
check(not wrong, f"combined: each finding's creation commit, provenance, attribution and class are the ground truth's {wrong}")
check([x["id"] for x in snap if x["class"] == "context_finding"] == truth["populations"]["context"]
      and m["input"]["context"] == truth["populations"]["context"] and m["input"]["supplied"] == truth["populations"]["supplied"],
      "combined: the observability stage 4 findings (F-003 to F-009), and F-001 and F-002 attributed to observability, "
      "are context: in the snapshot, never supplied")
check(by_id["F-017"]["reference"]["class"] == "reference_finding" and by_id["F-017"]["reference"]["provenance"] == "sre"
      and by_id["F-018"]["reference"]["class"] == "reference_finding",
      "combined: F-017, which names observability dimension 8, and F-018, with no Model line, are SRE reference findings")
check({f["id"] for f in ref if f["class"] == "unattributed_finding"} == {"F-019", "F-020"}
      and all(f["provenance"] == "unattributed" for f in ref if f["class"] == "unattributed_finding"),
      "combined: F-019 and F-020, added while both stage 4s were drafting, are unattributed whatever their Model line")
check({x["id"] for x in rlo} == set(truth["populations"]["context"]) and not any(x["path"] in [f["path"] for f in ref] for x in rlo),
      "combined: the context findings are left out of the reference, listed by path")
classes = {f["path"]: f["class"] for f in snap + m["left_out"]}
check(classes.get("assessment/stage-4-notes.md") == "other_type" and classes.get("assessment/engagement-state.yml") == "other_type"
      and classes.get("assessment/reviews/stage-4-round-1.md") == "other_type" and classes.get("assessment/scan.md") == "other_type",
      "combined: the observability stage 4 notes at the SRE input do not refuse: they, its state file, outputs and reviews are other_type")
check(not [p for p, c in classes.items() if c in replay.SNAPSHOT_CLASSES and p.startswith("assessment/") and
           not p.startswith(("assessment/sre/", "assessment/findings/")) and p != "assessment/owner-questions.md"],
      "combined: nothing of the observability type but the shared files enters the SRE snapshot")
data = open(os.path.join(store, "sre/attribution-input.yml"), "rb").read()
att = m["input"]["attribution"]
check(att["file"] == "sre/attribution-input.yml" and att["sha256"] == hashlib.sha256(data).hexdigest()
      and [(r["id"], r["type"], r["creation_commit"]) for r in att["rows"]] == [("F-001", "observability", rev("input")), ("F-002", "observability", rev("input"))],
      "combined: the input attribution record's rows and hash are in the manifest")
check("RS23" in [c["rule"] for c in m["checks"]] and "RS24" in [c["rule"] for c in m["checks"]] and "RS25" in [c["rule"] for c in m["checks"]]
      and m["combined"] == {"input": True, "reference": True} and m["input"]["supplied_by"] == "provenance",
      "combined: the review ownership, attribution and shared context checks are recorded as held")
try:
    from jsonschema import Draft7Validator
except ImportError:
    print("- skipped: schema validation of the combined manifest: jsonschema not installed")
else:
    S_ = yaml.safe_load(open(os.path.join(kit, "schemas/replay-manifest.schema.yml")))
    errs = [e.message for e in Draft7Validator(S_).iter_errors(m)]
    check(not errs, f"combined: the SRE manifest validates against the schema {errs[:2]}")
sys.exit(bad)
PY

# The reference keeps every candidate: attributing an unattributed reference finding later changes
# no stored file and needs no source repository.
ref_before="$(fp "$CS/sre/stage-4")"
mv "$C" "$T/combined-away"
python3 - "$T/combined-away" "$CS" <<'PY' || fail=1
import hashlib, os, sys
import yaml
E, store = sys.argv[1:3]
bad = 0
def check(cond, m):
    global bad
    print(("✓ " if cond else "✗ ") + m)
    bad |= not cond
m = yaml.safe_load(open(os.path.join(E, "replay/sre/manifest.yml")))
# The reference attribution record as the fixture gives it (F-019 to SRE, F-020 unresolved),
# applied to the stored candidates alone: the source repository is moved away.
rows = {"F-019": "sre", "F-020": "unresolved"}
pop = [f for f in m["reference_findings"]["files"]
       if f["class"] == "reference_finding" or (f["class"] == "unattributed_finding" and rows.get(f["id"]) == "sre")]
stored = lambda f: os.path.join(store, "sre/stage-4/reference", *f["path"].split("/"))  # noqa: E731
check(not os.path.exists(os.path.join(os.path.dirname(E), "combined")), "the source repository is absent")
check(sorted(f["id"] for f in pop) == [f"F-0{n}" for n in range(10, 20)]
      and all(hashlib.sha256(open(stored(f), "rb").read()).hexdigest() == f["sha256"] for f in pop),
      "combined: the SRE population after attribution (F-010 to F-019) is selected from files already stored and hashed")
sys.exit(bad)
PY
mv "$T/combined-away" "$C"
[ "$ref_before" = "$(fp "$CS/sre/stage-4")" ] && ok "combined: attribution changed no stored file" || ko "combined: the store changed"
obs_manifest="$(cat "$C/replay/manifest.yml")"

# ---- the input attribution record, refused row by row (RS24) ----
SHI="$(G "$C" rev-parse 'sre-input^{commit}')"
attempt() {  # attempt NAME TEXT PYTHON: the fixture's record changed by PYTHON (rows in r), then the SRE snapshot
  local name="$1" text="$2"
  sre_clean "$CS" "$C"
  python3 -c 'import sys, yaml
doc = yaml.safe_load(open(sys.argv[1])); r = doc["rows"]
exec(sys.argv[2])
sys.stdout.write(yaml.safe_dump(doc, sort_keys=False))' "$T/attribution-input.yml" "$3" >"$AI"
  snapshot "$C" sre sre-input sre-reference
  has RS24 "$text" && sre_none "$CS" "$C" && ok "combined: $name refuses (RS24)" || ko "combined: $name: $out"
  only RS24
}
attempt "a duplicate row" "F-001 has a row already" 'r.append(dict(r[0]))'
attempt "a row for a finding the history settles" "F-003 is an unknown id here: its provenance is settled by the history" \
  'r.append(dict(r[0], id="F-003"))'
attempt "a row for an id not at the input" "F-099 is an unknown id here: it is not a finding at the input" 'r.append(dict(r[0], id="F-099"))'
attempt "a type other than observability, sre or unresolved" "type 'both' is not one of observability, sre, unresolved" 'r[0]["type"] = "both"'
attempt "a missing field" "row 2 (F-002): actor is missing or empty" 'del r[1]["actor"]'
attempt "a creation commit that differs from the history" "creation_commit '$SHI' is not F-001's creation commit" \
  "r[0]['creation_commit'] = '$SHI'"
attempt "a creation commit given as a tag, not the commit" "creation_commit 'input' is not F-001's creation commit" \
  'r[0]["creation_commit"] = "input"'
attempt "a row missing for one unattributed finding" "F-002 is unattributed at the input" 'del r[1]'
sre_clean "$CS" "$C"; printf 'rows:\n  - id: F-001\nrows: []\n' >"$AI"
snapshot "$C" sre sre-input sre-reference
has RS24 "rows is given twice" && sre_none "$CS" "$C" && ok "combined: a record with a key given twice refuses (RS24)" || ko "combined: duplicate key: $out"

# One finding attributed unresolved: in neither population, listed apart.
sre_clean "$CS" "$C"
python3 -c 'import sys, yaml
doc = yaml.safe_load(open(sys.argv[1])); doc["rows"][1]["type"] = "unresolved"
sys.stdout.write(yaml.safe_dump(doc, sort_keys=False))' "$T/attribution-input.yml" >"$AI"
snapshot "$C" sre sre-input sre-reference
[ $code -eq 0 ] && grep -qF "  provenance unresolved: F-002" <<<"$out" && python3 - "$C" <<'PY' && ok "combined: F-002 attributed unresolved is in neither population: given as context, not supplied, not in the reference, listed apart" || ko "combined: unresolved: $out"
import sys, yaml
m = yaml.safe_load(open(sys.argv[1] + "/replay/sre/manifest.yml"))
f2 = [f for f in m["snapshot"]["files"] if f.get("id") == "F-002"][0]
r2 = [f for f in m["reference_findings"]["left_out"] if f["id"] == "F-002"]
assert m["input"]["unresolved"] == ["F-002"] and "F-002" not in m["input"]["supplied"] + m["input"]["context"]
assert f2["class"] == "unattributed_finding" and f2["attribution"] == {"record": "input", "type": "unresolved"}
assert r2 and r2[0]["class"] == "unattributed_finding" and "F-002" not in [f["id"] for f in m["reference_findings"]["files"]]
PY

# The other type's frozen record must agree.
sre_clean "$CS" "$C"; cp "$T/attribution-input.yml" "$AI"
python3 - "$C" "$I1" <<'PY'
import sys, yaml
p = sys.argv[1] + "/replay/manifest.yml"
m = yaml.safe_load(open(p))
m["input"]["attribution"] = {"file": "attribution-input.yml", "sha256": "0" * 64,
                             "rows": [{"id": "F-001", "creation_commit": sys.argv[2], "type": "sre", "reason": "r",
                                       "actor": "a", "date": "2027-07-02"}]}
open(p, "w").write(yaml.safe_dump(m, sort_keys=False))
PY
snapshot "$C" sre sre-input sre-reference
has RS24 "F-001 is attributed observability here and sre in the observability manifest's input attribution record" && sre_none "$CS" "$C" \
  && ok "combined: a record that contradicts the other type's frozen one refuses (RS24)" || ko "combined: contradiction: $out"
only RS24
printf '%s\n' "$obs_manifest" >"$C/replay/manifest.yml"

# --supplied is not taken in a combined engagement (RS26).
sre_clean "$CS" "$C"
snapshot "$C" sre sre-input sre-reference --supplied F-001,F-002
has RS26 "--supplied is given, and the input is in a combined engagement" && sre_none "$CS" "$C" \
  && ok "combined: --supplied refuses (RS26): provenance and the input record decide" || ko "combined: RS26: $out"
only RS26

# A review file named by both state files (RS23), on its own tag.
snapshot "$C" sre sre-input review-conflict
has RS23 "assessment/reviews/stage-4-joint.md@$(G "$C" rev-parse --short review-conflict)" && grep -qF "both state files" <<<"$out" && sre_none "$CS" "$C" \
  && ok "combined: a review file named by both state files refuses (RS23), named" || ko "combined: RS23: $out"
only RS23

# A side branch forked before the SRE set-up, merged between its input and reference (RB06).
blob="$(printf 'side work\n' | G "$C" hash-object -w --stdin)"
X="$(ct "$C" "$(tree "$C" reference "100644,$blob,notes/side.md")" "Side work forked before the SRE set-up" reference)"
M="$(ct "$C" "$(G "$C" rev-parse 'sre-stage4-draft^{tree}')" "Merge the side work" sre-stage4-draft "$X")"
R="$(ct "$C" "$(G "$C" rev-parse 'sre-reference^{tree}')" "SRE stage 4 confirmed after the merge" "$M")"
snapshot "$C" sre sre-input "$R"
has RB06 "$SST@$(G "$C" rev-parse --short "$X")" && ! grep -q "boundaries hold" <<<"$out" && sre_none "$CS" "$C" \
  && ok "combined: a side branch forked before the SRE set-up, merged in between, refuses (RB06)" || ko "combined: RB06: $out"
only RB06

# ---- shared context: the leave (RS25), and the reviewer's pair ----
record "$C" D-22 "$CS" "assessments: [sre]"
snapshot "$C" sre sre-input sre-reference
has RS25 "the leave does not cover the other type's shared context" && sre_none "$CS" "$C" \
  && ok "combined: assessments [sre] without cross_type_context refuses the SRE snapshot (RS25)" || ko "combined: RS25: $out"
only RS25
record "$C" D-22 "$CS" "assessments: [sre]" "cross_type_context: false"
snapshot "$C" sre sre-input sre-reference
has RS25 "shared context" && ok "  and with cross_type_context: false" || ko "  cross_type_context false: $out"
record "$C" D-22 "$CS" "assessments: [sre]" "cross_type_context: true"
snapshot "$C" sre sre-input sre-reference
[ $code -eq 0 ] && [ -f "$C/replay/sre/manifest.yml" ] \
  && ok "combined: assessments [sre] with cross_type_context: true allows the SRE snapshot with observability context" \
  || ko "combined: [sre] + cross_type_context: $out"
mv "$C/replay/manifest.yml" "$T/obs-manifest"; chmod -R u+w "$CS/stage-4"; mv "$CS/stage-4" "$T/obs-stage-4"
snapshot "$C" observability input reference --supplied F-001,F-002
has RT15 "the leave does not cover observability: assessments lists sre" && [ ! -e "$C/replay/manifest.yml" ] && [ ! -e "$CS/stage-4" ] \
  && ok "  and still refuses an observability snapshot (RT15)" || ko "  observability under [sre] + cross_type_context: $out"
only RT15
mv "$T/obs-manifest" "$C/replay/manifest.yml"; mv "$T/obs-stage-4" "$CS/stage-4"

# ---- a consuming command reads one type's manifest, version 2 (RM01 to RM04) ----
python3 - "$kit" "$C" "$S" <<'PY' || fail=1
import os, sys
import yaml
sys.path.insert(0, os.path.join(sys.argv[1], "tools"))
import replay
C, S = sys.argv[2:4]
bad = 0
def check(cond, m):
    global bad
    print(("✓ " if cond else "✗ ") + m)
    bad |= not cond
rules = lambda out: sorted(r.rule for r in out)  # noqa: E731
for t in ("observability", "sre"):
    m, out = replay.read_manifest(C, t)
    check(m is not None and not out and m["assessment"] == t, f"read_manifest: the combined {t} manifest reads with --assessment {t}")
m, out = replay.read_manifest(C, "observability", "replay/sre/manifest.yml")
check(m is None and rules(out) == ["RM03"], f"the SRE manifest read with observability refuses (RM03) {[str(r) for r in out]}")
m, out = replay.read_manifest(C, "sre", "replay/manifest.yml")
check(m is None and rules(out) == ["RM03"], f"the observability manifest read with sre refuses (RM03) {[str(r) for r in out]}")
p = os.path.join(C, "replay/manifest.yml")
keep = open(p).read()
doc = yaml.safe_load(keep)
doc["manifest"] = 1
open(p, "w").write(yaml.safe_dump(doc))
m, out = replay.read_manifest(C, "observability")
check(m is None and rules(out) == ["RM02"] and "snapshot again" in str(out[0]), f"a version 1 manifest refuses (RM02) {[str(r) for r in out]}")
doc["manifest"], doc["assessment"] = 2, "sre"
open(p, "w").write(yaml.safe_dump(doc))
m, out = replay.read_manifest(C, "sre", "replay/manifest.yml")
check(m is None and rules(out) == ["RM04"], f"a manifest whose type is not its folder's refuses (RM04) {[str(r) for r in out]}")
open(p, "w").write(keep)
m, out = replay.read_manifest(S, "observability")
check(m is None and rules(out) == ["RM01"], f"an absent manifest refuses (RM01) {[str(r) for r in out]}")
check(set(replay.MANIFEST_RULES) == {"RM01", "RM02", "RM03", "RM04"}, "MANIFEST_RULES lists RM01 to RM04")
sys.exit(bad)
PY

exit $fail
