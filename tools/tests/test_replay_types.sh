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
# no stored file and needs no source repository. A throwaway copy of the repository gives up only
# its manifest and is then deleted, and the original is moved away from its path, so the original
# source paths are unavailable while the candidates are selected, whatever the privileges of the
# process.
ref_before="$(fp "$CS/sre/stage-4")"
cp -R "$C" "$T/throwaway"
cp "$T/throwaway/replay/sre/manifest.yml" "$T/sre-manifest-copy.yml"
rm -rf "$T/throwaway"
mv "$C" "$T/original-away"   # the original repository, away from its path while the candidates are selected
python3 - "$T/sre-manifest-copy.yml" "$CS" "$T/throwaway" "$C" <<'PY' || fail=1
import hashlib, os, subprocess, sys
import yaml
manifest, store, away, original = sys.argv[1:5]
bad = 0
def check(cond, m):
    global bad
    print(("✓ " if cond else "✗ ") + m)
    bad |= not cond
unreadable = subprocess.run(["git", "-C", away, "rev-parse", "HEAD"], capture_output=True).returncode != 0
check(unreadable and not os.path.lexists(away) and not os.path.lexists(original),
      "the original source paths are unavailable (neither the copy's nor the original's path holds a repository) "
      "while the candidates are selected")
m = yaml.safe_load(open(manifest))
# The reference attribution record as the fixture gives it (F-019 to SRE, F-020 unresolved),
# applied to the stored candidates alone.
rows = {"F-019": "sre", "F-020": "unresolved"}
pop = [f for f in m["reference_findings"]["files"]
       if f["class"] == "reference_finding" or (f["class"] == "unattributed_finding" and rows.get(f["id"]) == "sre")]
stored = lambda f: os.path.join(store, "sre/stage-4/reference", *f["path"].split("/"))  # noqa: E731
check(sorted(f["id"] for f in pop) == [f"F-0{n}" for n in range(10, 20)]
      and all(hashlib.sha256(open(stored(f), "rb").read()).hexdigest() == f["sha256"] for f in pop),
      "combined: the SRE population after attribution (F-010 to F-019) is selected from files already stored and hashed")
sys.exit(bad)
PY
mv "$T/original-away" "$C"
[ "$ref_before" = "$(fp "$CS/sre/stage-4")" ] && ok "combined: attribution changed no stored file" || ko "combined: the store changed"
obs_manifest="$(cat "$C/replay/manifest.yml")"
# combine SRC [PYTHON]: the observability manifest SRC (of one type: the snapshot before SRE was set
# up) rewritten as a valid whole combined one, as snapshot writes it when both boundaries are
# combined: F-001 and F-002, which the history leaves unattributed, attributed observability by
# their rows; every other finding observability's. PYTHON then changes it, with retype(ID, TYPE)
# moving a finding to the row's type consistently (class, populations, the reference). The manifest
# is read with read_manifest() only, never verified against a store.
cat >"$T/combine.py" <<'PY'
import sys, yaml
m = yaml.safe_load(open(sys.argv[1]))
m["combined"] = {"input": True, "reference": True}
inp, ref = m["input"], m["reference_findings"]
inp["supplied_by"] = "provenance"
rows = []
for e in m["snapshot"]["files"] + ref["files"]:
    if "provenance" not in e:
        continue
    if e["id"] in ("F-001", "F-002"):
        e["provenance"], e["attribution"] = "unattributed", {"record": "input", "type": "observability"}
        if e in m["snapshot"]["files"]:
            rows.append({"id": e["id"], "creation_commit": e["creation_commit"], "type": "observability",
                         "reason": "written by a person", "actor": "engagement lead", "date": "2027-07-02"})
    else:
        e["provenance"] = "observability"
inp["attribution"] = {"file": "attribution-input.yml", "sha256": "a" * 64, "rows": rows}
def retype(fid, t):
    next(r for r in rows if r["id"] == fid)["type"] = t
    e = next(f for f in m["snapshot"]["files"] if f.get("id") == fid)
    e["attribution"]["type"] = t
    cls = {"observability": "supplied_finding", "sre": "context_finding", "unresolved": "unattributed_finding"}[t]
    e["class"] = cls
    for k in ("supplied", "context", "unresolved"):
        inp[k] = [x for x in inp[k] if x != fid]
    inp[{"supplied_finding": "supplied", "context_finding": "context", "unattributed_finding": "unresolved"}[cls]].append(fid)
    r = next(f for f in ref["files"] if f["id"] == fid)
    r["attribution"]["type"] = t
    if cls != "supplied_finding":
        ref["files"].remove(r)
        ref["left_out"].append({k: v for k, v in r.items() if k not in ("supplied", "sha256", "commit")} | {"class": cls})
if len(sys.argv) > 2:
    exec(sys.argv[2])
sys.stdout.write(yaml.safe_dump(m, sort_keys=False, allow_unicode=True, width=10000))
PY
printf '%s\n' "$obs_manifest" >"$T/obs-manifest-single.yml"
python3 "$T/combine.py" "$T/obs-manifest-single.yml" >"$T/obs-combined.yml"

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

# The other type's frozen record must agree: a valid whole combined observability manifest whose
# row gives F-001 (created at the input, as in the SRE record) to sre.
sre_clean "$CS" "$C"; cp "$T/attribution-input.yml" "$AI"
python3 "$T/combine.py" "$T/obs-manifest-single.yml" 'retype("F-001", "sre")
assert next(r for r in rows if r["id"] == "F-001")["creation_commit"] == "'"$I1"'"' >"$C/replay/manifest.yml"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import replay; m, out = replay.read_manifest(sys.argv[2], "observability"); sys.exit(1 if out else 0)' "$kit/tools" "$C" \
  && ok "combined: the frozen observability manifest, retyped, is a valid whole manifest (read_manifest)" || ko "combined: retyped manifest invalid"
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
check(m is None and rules(out) == ["RM03", "RM05", "RM05", "RM05"],
      f"the SRE manifest read with observability refuses (RM03), its SRE store folders and input attribution record too (RM05) {[str(r) for r in out]}")
m, out = replay.read_manifest(C, "sre", "replay/manifest.yml")
check(m is None and rules(out) == ["RM03", "RM05", "RM05"],
      f"the observability manifest read with sre refuses (RM03, RM05) {[str(r) for r in out]}")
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
check(m is None and rules(out) == ["RM04", "RM05", "RM05"],
      f"a manifest whose type is not its folder's refuses (RM04, and its folders RM05) {[str(r) for r in out]}")
doc["assessment"] = "observability"
doc["snapshot"]["folder"], doc["reference_findings"]["folder"] = "sre/stage-4/snapshot", "sre/stage-4/reference"
open(p, "w").write(yaml.safe_dump(doc))
m, out = replay.read_manifest(C, "observability")
check(m is None and rules(out) == ["RM05", "RM05"],
      f"an observability manifest that names the SRE store folders refuses (RM05) {[str(r) for r in out]}")
open(p, "w").write(keep)
# A manifest, or a folder on the way to it, reached through a symbolic link is never opened (RM01).
import shutil
sre_dir = os.path.join(C, "replay", "sre")
away = os.path.join(os.path.dirname(C), "replay-sre-away")
shutil.move(sre_dir, away)
os.symlink(away, sre_dir)
opened = []
real_open = replay.os.open
replay.os.open = lambda *a, **k: (opened.append(a[0]), real_open(*a, **k))[1]
m, out = replay.read_manifest(C, "sre")
replay.os.open = real_open
check(m is None and rules(out) == ["RM01"] and "is a symbolic link" in str(out[0])
      and not [p for p in opened if str(p).endswith("manifest.yml")],
      f"replay/sre/ a symbolic link: RM01 before the manifest is opened {[str(r) for r in out]} {opened}")
os.unlink(sre_dir)
shutil.move(away, sre_dir)
os.symlink(os.path.join(sre_dir, "manifest.yml"), os.path.join(C, "replay", "linked.yml"))
m, out = replay.read_manifest(C, "observability", "replay/linked.yml")
check(m is None and rules(out) == ["RM01"] and "symbolic link" in str(out[0]), f"a manifest that is a link: RM01 {[str(r) for r in out]}")
os.unlink(os.path.join(C, "replay", "linked.yml"))
m, out = replay.read_manifest(S, "observability")
check(m is None and rules(out) == ["RM01"], f"an absent manifest refuses (RM01) {[str(r) for r in out]}")
check(set(replay.MANIFEST_RULES) == {f"RM{n:02d}" for n in range(1, 24)},
      "MANIFEST_RULES lists RM01 to RM23 (RM06 to RM12 are story 2.3's, RM13 to RM23 story 2.4's)")
sys.exit(bad)
PY


# ---- round 1 regressions: authorization and isolation fail closed ----
cat >"$T/guarded.py" <<'PY'
# The snapshot with every read of the other type's data made to fail: its state file's content,
# any blob, and the input attribution record. A refusal that comes before them exits 1 untouched;
# a read before it raises, which the test sees as a traceback.
import datetime, sys
sys.path.insert(0, sys.argv[1])
import replay
companion = sys.argv[2]
def guard(name, orig):
    def f(self, *a):
        if self.state == companion:
            raise AssertionError(f"read before authorization: {name} of {companion}")
        return orig(self, *a)
    return f
replay.Git.doc = guard("doc", replay.Git.doc)
replay.Git.stages = guard("stages", replay.Git.stages)
def blob(self, oid):
    raise AssertionError("read before authorization: a blob")
replay.Git.blob = blob
def attribution(*a):
    raise AssertionError("read before authorization: the input attribution record")
replay.read_attribution = attribution
sys.exit(replay.main(sys.argv[3:], today=datetime.date(2027, 7, 15)))
PY
# guarded REPO TYPE COMPANION INPUT REFERENCE [ARGS...]
guarded() {
  local repo="$1" type="$2" comp="$3" a="$4" b="$5"; shift 5
  run python3 "$T/guarded.py" "$kit/tools" "$comp" snapshot --repo "$repo" --assessment "$type" --input-commit "$a" \
    --reference-commit "$b" --reason-input "the last commit before stage 4 began drafting" \
    --reason-reference "the confirmation that closed that run" "$@"
}
# edit_state REPO REV PATH PYTHON: a blob of the state file at PATH in REV, changed by PYTHON (the state as d)
edit_state() {
  G "$1" show "$2:$3" | python3 -c 'import sys, yaml
d = yaml.safe_load(sys.stdin)
exec(sys.argv[1])
sys.stdout.write(yaml.safe_dump(d, sort_keys=False))' "$4" | G "$1" hash-object -w --stdin
}
OST=assessment/engagement-state.yml
sre_clean "$CS" "$C"; cp "$T/attribution-input.yml" "$AI"

# R1-01: the combined marker is checked against the other state file's presence (RS27), with ls-tree only.
record "$C" D-22 "$CS" "assessments: [sre]" "cross_type_context: false"
for change in 'd["scope"].pop("combined")' 'd["scope"]["combined"] = False' 'd["scope"]["combined"] = "true"'; do
  si="$(edit_state "$C" sre-input "$SST" "$change")" sr="$(edit_state "$C" sre-reference "$SST" "$change")"
  I="$(ct "$C" "$(tree "$C" sre-input "100644,$si,$SST")" "SRE marker: $change" sre-input)"
  B="$(ct "$C" "$(tree "$C" sre-reference "100644,$sr,$SST")" "SRE confirmed, marker: $change" "$I")"
  guarded "$C" sre "$OST" "$I" "$B" --supplied F-001,F-002,F-003,F-004,F-005,F-006,F-007,F-008,F-009
  has RS27 "at the input, " && has RS27 "at the reference, " && ! grep -q "Traceback\|AssertionError" <<<"$out" && sre_none "$CS" "$C" \
    && ok "combined: the SRE marker ($change) with the observability state present refuses (RS27), on an SRE-only leave, before the other state's content, a blob or the record is read" \
    || ko "combined: RS27 ($change): $out"
  only RS27
  case "$change" in *'"true"'*)
    has RS27 "scope.combined is 'true': true or false (absent: false), never text" \
      && ok "combined: the text \"true\" is named as a malformed marker, not read as a disagreement" || ko "combined: RS27 text marker: $out";;
  esac
done
# The marker true where the other state file is not: an observability replay before the SRE set-up.
oi="$(edit_state "$C" input "$OST" 'd["scope"]["combined"] = True')" orf="$(edit_state "$C" reference "$OST" 'd["scope"]["combined"] = True')"
I="$(ct "$C" "$(tree "$C" input "100644,$oi,$OST")" "Observability marked combined, no SRE state" input)"
B="$(ct "$C" "$(tree "$C" reference "100644,$orf,$OST")" "Confirmed, marked combined" "$I")"
record "$C" D-22 "$CS" "assessments: [observability, sre]"
snapshot "$C" observability "$I" "$B"
has RS27 "assessment/sre/engagement-state.yml is not in the commit" && [ "$obs_before" = "$(fp "$CS/stage-4"; shasum -a 256 "$C/replay/manifest.yml")" ] \
  && ok "combined: a combined marker with no other state file at the boundary refuses (RS27)" || ko "combined: RS27 marker without companion: $out"
# The consistent combined engagement on an SRE-only leave: RS25, still before any read of shared context.
record "$C" D-22 "$CS" "assessments: [sre]"
guarded "$C" sre "$OST" sre-input sre-reference
has RS25 "shared context" && ! grep -q "Traceback\|AssertionError" <<<"$out" && sre_none "$CS" "$C" \
  && ok "combined: RS25 refuses before the other state's content, a blob or the record is read" || ko "combined: guarded RS25: $out"
only RS25
record "$C" D-22 "$CS" "assessments: [observability, sre]"

# R1-02: --decisions naming the other type's file, holding a valid decision table, refuses (RS28).
dec="$(G "$C" rev-parse leave:decisions.md)"
I="$(ct "$C" "$(tree "$C" sre-input "100644,$dec,assessment/scan.md")" "The scan report holds a decision table" sre-input)"
B="$(ct "$C" "$(tree "$C" sre-reference "100644,$dec,assessment/scan.md")" "SRE confirmed" "$I")"
cp "$C/assessment/scan.md" "$T/scan.bak"; cp "$C/decisions.md" "$C/assessment/scan.md"
snapshot "$C" sre "$I" "$B" --decisions "$C/assessment/scan.md"
has RS28 "assessment/scan.md@$(G "$C" rev-parse --short "$I")" && sre_none "$CS" "$C" \
  && ok "combined: --decisions naming an observability file refuses (RS28); it never enters the SRE snapshot" || ko "combined: RS28: $out"
only RS28
cp "$T/scan.bak" "$C/assessment/scan.md"

# R1-03: the other state file there but unreadable at a combined boundary refuses (RS11), never "no conflict".
junk="$(printf 'stages: [unclosed\n' | G "$C" hash-object -w --stdin)"
B="$(ct "$C" "$(tree "$C" sre-reference "100644,$junk,$OST")" "SRE confirmed; the observability state unreadable" "$(G "$C" rev-parse sre-reference^)")"
snapshot "$C" sre sre-input "$B"
has RS11 "the review files the state files name cannot be read" && sre_none "$CS" "$C" \
  && ok "combined: an unreadable observability state at the SRE reference refuses (RS11); RS23 is not claimed" || ko "combined: RS11 companion: $out"
only RS11

# R1-04: a historical state object that provenance needs, missing: RS11, no traceback.
C2="$T/combined-2" CS2="$T/store-combined-2"
cp -R "$C" "$C2"; mkdir -p "$CS2/sre"; CS2="$(cd "$CS2" && pwd -P)"
record "$C2" D-22 "$CS2" "assessments: [observability, sre]"; cp "$AI" "$CS2/sre/attribution-input.yml"
# the copied manifest's data is bound to the new store and leave in the copy's inventory (story 1.2a)
python3 - "$C2/replay/inventory.yml" "$CS2" <<'PY'
import os, sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
doc["stores"] = [{"store": sys.argv[2], "device": os.stat(sys.argv[2]).st_dev, "decision_ref": "D-22",
                  "recorded": "2027-07-01"}]
open(sys.argv[1], "w").write(yaml.safe_dump(doc, sort_keys=False))
PY
lost="$(G "$C2" rev-parse "stage4-draft:$OST")"
G "$C2" cat-file -e "$(G "$C2" rev-parse "sre-input:$OST")" && [ "$lost" != "$(G "$C2" rev-parse "sre-input:$OST")" ] && [ "$lost" != "$(G "$C2" rev-parse "sre-reference:$OST")" ]
rm -f "$C2/.git/objects/${lost:0:2}/${lost:2}"
snapshot "$C2" sre sre-input sre-reference
has RS11 "the provenance of the findings cannot be read" && ! grep -q "Traceback\|KeyError" <<<"$out" && sre_none "$CS2" "$C2" \
  && ok "combined: the observability state at a creation commit missing: RS11, no traceback" || ko "combined: RS11 provenance: $out"
only RS11

# R1-05: the other type's frozen attribution, read strictly. The frozen manifest is the valid whole
# combined observability manifest (combine), its input attribution replaced, one change at a time.
cp "$C/replay/manifest.yml" "$T/obs-manifest.keep"
python3 -c 'import sys, yaml
m = yaml.safe_load(open(sys.argv[1])); m["input"]["attribution"] = "@ATT@"
sys.stdout.write(yaml.safe_dump(m, sort_keys=False, allow_unicode=True, width=10000))' "$T/obs-combined.yml" >"$T/obs-frozen-base.yml"
frozen() {  # frozen NAME TEXT REPLACEMENT: the frozen manifest's input attribution replaced, then the SRE snapshot
  sre_clean "$CS" "$C"
  python3 - "$T/obs-frozen-base.yml" "$3" >"$C/replay/manifest.yml" <<'PY'
import sys
text = open(sys.argv[1]).read()
assert text.count("  attribution: '@ATT@'\n") == 1
sys.stdout.write(text.replace("  attribution: '@ATT@'\n", sys.argv[2]))
PY
  snapshot "$C" sre sre-input sre-reference
  has RS24 "$2" && sre_none "$CS" "$C" && ok "combined: $1 refuses (RS24)" || ko "combined: $1: $out"
  only RS24
}
frozen "a frozen attribution row with a key given twice" "cannot be used (RM01)" "  attribution:
    file: attribution-input.yml
    sha256: $(printf 'a%.0s' {1..64})
    rows:
    - id: F-001
      creation_commit: $I1
      type: sre
      type: observability
      reason: r
      actor: a
      date: '2027-07-02'
    - {id: F-002, creation_commit: $I1, type: observability, reason: r, actor: a, date: '2027-07-02'}
"
frozen "an unreadable other-type manifest" "cannot be used (RM01)" "  attribution: [unclosed
"
cp "$T/obs-manifest.keep" "$C/replay/manifest.yml"

# R1-06: a review the SRE state names, at a path the observability stage 4 pattern would match, is
# the SRE type's in an observability snapshot: other_type, not RS04.
sre_state="$(edit_state "$C" sre-input "$SST" 'r = dict(d["stages"][2]["reviews"][0], file="reviews/stage-4-sre-handover.md")
for s in d["stages"]:
    s["reviews"] = []
d["stages"][2]["reviews"] = [r]')"
note="$(printf '# SRE hand-over note, filed as a review\n' | G "$C" hash-object -w --stdin)"
oi="$(edit_state "$C" input "$OST" 'd["scope"]["combined"] = True')" orf="$(edit_state "$C" reference "$OST" 'd["scope"]["combined"] = True')"
I="$(ct "$C" "$(tree "$C" input "100644,$oi,$OST" "100644,$sre_state,$SST" "100644,$note,assessment/reviews/stage-4-sre-handover.md")" "SRE set up beside observability" input)"
B="$(ct "$C" "$(tree "$C" reference "100644,$orf,$OST" "100644,$sre_state,$SST" "100644,$note,assessment/reviews/stage-4-sre-handover.md")" "Observability stage 4 confirmed" "$I")"
mv "$C/replay/manifest.yml" "$T/obs-manifest"; chmod -R u+w "$CS/stage-4"; mv "$CS/stage-4" "$T/obs-stage-4"
I1b="$(G "$C" rev-parse 'input^{commit}')"
printf 'rows:\n' >"$CS/attribution-input.yml"
for f in F-001 F-002; do printf '  - {id: %s, creation_commit: %s, type: observability, reason: written by a person, actor: engagement lead, date: 2027-07-02}\n' "$f" "$I1b" >>"$CS/attribution-input.yml"; done
snapshot "$C" observability "$I" "$B"
[ $code -eq 0 ] && python3 -c 'import sys, yaml
m = yaml.safe_load(open(sys.argv[1]))
c = {f["path"]: f["class"] for f in m["left_out"]}
assert c["assessment/reviews/stage-4-sre-handover.md"] == "other_type", c
assert c["assessment/sre/engagement-state.yml"] == "other_type", c' "$C/replay/manifest.yml" \
  && ok "combined: a review the SRE state names under reviews/stage-4-* is other_type in an observability snapshot, not RS04" \
  || ko "combined: explicit ownership: $out"
rm -rf "$C/replay/manifest.yml" "$CS/attribution-input.yml"; chmod -R u+w "$CS/stage-4"; rm -rf "$CS/stage-4"
mv "$T/obs-manifest" "$C/replay/manifest.yml"; mv "$T/obs-stage-4" "$CS/stage-4"

# R1-07: STORE/sre a symbolic link: RS17 before the attribution record in it is opened.
sre_clean "$CS" "$C"
mv "$CS/sre" "$T/sre-elsewhere"; ln -s "$T/sre-elsewhere" "$CS/sre"
guarded "$C" sre "/nowhere" sre-input sre-reference
has RS17 "$CS/sre is a symbolic link" && ! grep -q "Traceback\|AssertionError" <<<"$out" && [ ! -e "$T/sre-elsewhere/stage-4" ] \
  && ok "combined: STORE/sre a symbolic link refuses (RS17) before the attribution record is opened" || ko "combined: RS17 link: $out"
only RS17
rm "$CS/sre"; mv "$T/sre-elsewhere" "$CS/sre"
# Story 1.2a: replay/sre a symbolic link when the SRE snapshot publishes: RS17 (the publication's
# own folders), the manifest never written through it. The record, read through replay/ alone,
# holds, so the snapshot reaches the check.
sre_clean "$CS" "$C"
mkdir -p "$C/replay/sre"; mv "$C/replay/sre" "$T/replay-sre-elsewhere"; ln -s "$T/replay-sre-elsewhere" "$C/replay/sre"
snapshot "$C" sre sre-input sre-reference
has RS17 "$C/replay/sre is a symbolic link" && [ ! -e "$T/replay-sre-elsewhere/manifest.yml" ] && [ ! -e "$CS/sre/stage-4" ] \
  && ok "combined: replay/sre a symbolic link refuses (RS17), the manifest never written through it" || ko "combined: RS17 replay/sre: $out"
only RS17
rm "$C/replay/sre"; mv "$T/replay-sre-elsewhere" "$C/replay/sre"


# ---- round 2 regressions ----
# R2-01: the other type's frozen attribution is checked whole.
frozen "a frozen manifest with no input.attribution" "input attribution is missing" ""
# One rule at a time: the valid frozen record (rows F-001 and F-002, both observability), then each
# case changes one thing (PYTHON on att, its first row row).
frozen_case() {  # frozen_case NAME TEXT PYTHON
  local text
  text="$(python3 - "$T/obs-combined.yml" "$3" <<'PY'
import sys, yaml
att = yaml.safe_load(open(sys.argv[1]))["input"]["attribution"]
row = att["rows"][0]
exec(sys.argv[2])
out = yaml.safe_dump({"attribution": att}, sort_keys=False, default_flow_style=False)
sys.stdout.write("".join("  " + ln + "\n" for ln in out.splitlines()))
PY
)"
  if [ -z "$2" ]; then
    frozen_ok "$1" "$text
"
  else
    frozen "$1" "$2" "$text
"
  fi
}
frozen_ok() {  # frozen_ok NAME REPLACEMENT: the SRE snapshot is written beside the frozen manifest
  sre_clean "$CS" "$C"
  python3 - "$T/obs-frozen-base.yml" "$2" >"$C/replay/manifest.yml" <<'PY'
import sys
sys.stdout.write(open(sys.argv[1]).read().replace("  attribution: '@ATT@'\n", sys.argv[2]))
PY
  snapshot "$C" sre sre-input sre-reference
  [ $code -eq 0 ] && ok "combined: $1 is accepted, and agrees with the SRE record" || ko "combined: $1: $out"
}
frozen_case "a valid frozen record (the base of the cases below)" "" "pass"
frozen_case "a frozen row with no reason" "row 1 (F-001): reason is missing or empty" 'del row["reason"]'
frozen_case "a frozen row with no actor" "row 1 (F-001): actor is missing or empty" 'del row["actor"]'
frozen_case "a frozen row with an empty actor" "row 1 (F-001): actor is missing or empty" 'row["actor"] = " "'
frozen_case "a frozen row with no date" "row 1 (F-001): date is missing or empty" 'del row["date"]'
frozen_case "a frozen row whose reason is not text" "reason and actor are text and date YYYY-MM-DD" 'row["reason"] = 5'
frozen_case "a frozen row whose date is not a calendar date" "reason and actor are text and date YYYY-MM-DD" 'row["date"] = "2027-02-30"'
frozen_case "a frozen row with an abbreviated creation commit" "creation_commit is not a full commit id" 'row["creation_commit"] = row["creation_commit"][:12]'
frozen_case "a frozen sha256 of 63 characters" "sha256 is not a 64-character lowercase hex hash" 'att["sha256"] = "a" * 63'
frozen_case "a frozen sha256 in uppercase hex" "sha256 is not a 64-character lowercase hex hash" 'att["sha256"] = "A" * 64'
frozen_case "frozen rows given as a mapping" "rows is not a list" 'att["rows"] = {r["id"]: r for r in att["rows"]}'
frozen_case "a frozen attribution with two rows for one finding" "gives F-001 more than one row" 'att["rows"].append(dict(row))'
frozen_case "a frozen attribution row that is malformed" "input attribution, row 1 (F-001): creation_commit is missing or empty" \
  'att["rows"][0] = {"id": "F-001", "type": "observability"}'
frozen_case "a frozen record with no file or sha256" "input attribution has no file" 'del att["file"], att["sha256"]'
frozen_case "a frozen record with no sha256" "input attribution has no sha256" 'del att["sha256"]'
frozen_case "a frozen record with a field it does not have" "'note' is not one of its fields" 'att["note"] = "added by hand"'
frozen_case "a frozen row with a field it does not have" "'comment' is not a field of a row" 'row["comment"] = "x"'
frozen_case "a frozen record naming the other type's file" "cannot be used (RM05): input attribution file is 'sre/attribution-input.yml'" \
  'att["file"] = "sre/attribution-input.yml"'
# R1-02 of story 2.3: the rows one to one with the findings the history leaves unattributed.
frozen_case "a frozen row for a finding not at the input" "gives F-099 a row, but F-099 is not a finding at the input" \
  'att["rows"].append(dict(row, id="F-099"))'
frozen_case "a frozen unattributed finding without its row" "F-002 is unattributed at the input and the input attribution has no row" \
  'del att["rows"][1]'
frozen_case "a frozen row whose type is not its finding's attribution" "creation commit and attribution type are not its row's" \
  'row["type"] = "sre"'
# The valid record on the observability manifest of one type (combined.input false): one relationship broken.
sre_clean "$CS" "$C"
python3 -c 'import sys, yaml
m, c = yaml.safe_load(open(sys.argv[1])), yaml.safe_load(open(sys.argv[2]))
m["input"]["attribution"] = c["input"]["attribution"]
sys.stdout.write(yaml.safe_dump(m, sort_keys=False))' "$T/obs-manifest-single.yml" "$T/obs-combined.yml" >"$C/replay/manifest.yml"
snapshot "$C" sre sre-input sre-reference
has RS24 "cannot be used (RM06): input attribution is a record, but the input is of one type" && sre_none "$CS" "$C" \
  && ok "combined: a frozen record on an observability input of one type refuses (RS24)" || ko "combined: frozen record, input of one type: $out"
only RS24
cp "$T/obs-manifest.keep" "$C/replay/manifest.yml"
cp "$T/obs-manifest.keep" "$C/replay/manifest.yml"
# A manifest whose presence cannot be checked (an access error, not a missing file) is never
# taken for absent; the error is raised by the reader itself, whatever the process's privileges.
cat >"$T/denied.py" <<'PY'
import datetime, errno, os, sys
sys.path.insert(0, sys.argv[1])
import replay
target, real = sys.argv[2], os.lstat
def lstat(p, *a, **k):
    if os.fspath(p) == target:
        raise PermissionError(errno.EACCES, "Permission denied", p)
    return real(p, *a, **k)
replay.os.lstat = lstat
sys.exit(replay.main(sys.argv[3:], today=datetime.date(2027, 7, 15)))
PY
sre_clean "$CS" "$C"
CR="$(cd "$C" && pwd -P)"
run python3 "$T/denied.py" "$kit/tools" "$CR/replay/manifest.yml" snapshot --repo "$C" --assessment sre --input-commit sre-input \
  --reference-commit sre-reference --reason-input "the last commit before stage 4 began drafting" \
  --reason-reference "the confirmation that closed that run"
has RS24 "whether the observability manifest is there cannot be checked" && sre_none "$CS" "$C" \
  && ok "combined: a frozen manifest whose presence cannot be checked refuses (RS24), never read as absent" || ko "combined: RS24 access error: $out"
only RS24
run python3 "$T/denied.py" "$kit/tools" "$CR/replay" snapshot --repo "$C" --assessment sre --input-commit sre-input \
  --reference-commit sre-reference --reason-input "the last commit before stage 4 began drafting" \
  --reason-reference "the confirmation that closed that run"
grep -q "cannot be checked (Permission denied)" <<<"$out" && [ $code -eq 1 ] && sre_none "$CS" "$C" \
  && ok "combined: replay/ whose presence cannot be checked refuses, never read as absent" || ko "combined: replay/ access error: $out"

# R2-02: a review entry of the other state never claims a protected file.
review_of() {  # review_of REV FILE: the observability state at REV with FILE named as a stage 1 review
  edit_state "$C" "$1" "$OST" "d['stages'][0]['reviews'].append(dict(d['stages'][0]['reviews'][0], file='$2'))"
}
sre_clean "$CS" "$C"
oi="$(review_of sre-input findings/F-001.md)" orf="$(review_of sre-reference findings/F-001.md)"
I="$(ct "$C" "$(tree "$C" sre-input "100644,$oi,$OST")" "Observability names F-001 as a review" sre-input)"
B="$(ct "$C" "$(tree "$C" sre-reference "100644,$orf,$OST")" "SRE confirmed" "$I")"
G "$C" cat-file -e "$I:assessment/findings/F-001.md"
snapshot "$C" sre "$I" "$B"
has RS23 "assessment/findings/F-001.md@$(G "$C" rev-parse --short "$I")" && has RS23 "names a file of the findings folder as a review" \
  && sre_none "$CS" "$C" \
  && ok "combined: a companion review naming the shared finding F-001 refuses (RS23); no input or reference population is written" \
  || ko "combined: RS23 finding claimed: $out"
only RS23
note="$(printf '# notes\n' | G "$C" hash-object -w --stdin)"
oi="$(review_of sre-input findings/notes.md)" orf="$(review_of sre-reference findings/notes.md)"
I="$(ct "$C" "$(tree "$C" sre-input "100644,$oi,$OST" "100644,$note,assessment/findings/notes.md")" "A malformed name hidden as a review" sre-input)"
B="$(ct "$C" "$(tree "$C" sre-reference "100644,$orf,$OST" "100644,$note,assessment/findings/notes.md")" "SRE confirmed" "$I")"
snapshot "$C" sre "$I" "$B"
has RS23 "assessment/findings/notes.md" && has RS19 "assessment/findings/notes.md" && sre_none "$CS" "$C" \
  && ok "combined: a companion review cannot hide a malformed name under findings/ (RS23 and RS19)" || ko "combined: hidden malformed: $out"
only RS19 RS23
oi="$(review_of sre-input engagement-state.yml)" orf="$(review_of sre-reference engagement-state.yml)"
I="$(ct "$C" "$(tree "$C" sre-input "100644,$oi,$OST")" "A state file named as a review" sre-input)"
B="$(ct "$C" "$(tree "$C" sre-reference "100644,$orf,$OST")" "SRE confirmed" "$I")"
snapshot "$C" sre "$I" "$B"
has RS23 "names a state file as a review" && sre_none "$CS" "$C" \
  && ok "combined: a companion review naming a state file refuses (RS23)" || ko "combined: RS23 state claimed: $out"
only RS23

# R1-01 follow-up: a scope that is not a mapping refuses (RS27) before any protected read.
record "$C" D-22 "$CS" "assessments: [sre]"
si="$(edit_state "$C" sre-input "$SST" 'd["scope"] = "combined"')" sr="$(edit_state "$C" sre-reference "$SST" 'd["scope"] = "combined"')"
I="$(ct "$C" "$(tree "$C" sre-input "100644,$si,$SST")" "SRE scope as text" sre-input)"
B="$(ct "$C" "$(tree "$C" sre-reference "100644,$sr,$SST")" "SRE confirmed, scope as text" "$I")"
guarded "$C" sre "$OST" "$I" "$B" --supplied F-001
has RS27 "at the input, scope is not a mapping" && has RS27 "at the reference, scope is not a mapping" \
  && ! grep -q "Traceback\|AssertionError" <<<"$out" && sre_none "$CS" "$C" \
  && ok "combined: a scope that is not a mapping refuses (RS27) before the other state's content, a blob or the record is read" \
  || ko "combined: RS27 scope: $out"
only RS27
record "$C" D-22 "$CS" "assessments: [observability, sre]"


# ---- round 3 regressions ----
# R3-01: a review entry never claims a confirmed output, of either type's layout.
sre_clean "$CS" "$C"
for out_file in scan.md spec/observability-spec.yml; do
  sre_clean "$CS" "$C"
  G "$C" cat-file -e "sre-input:assessment/$out_file"
  oi="$(review_of sre-input "$out_file")" orf="$(review_of sre-reference "$out_file")"
  I="$(ct "$C" "$(tree "$C" sre-input "100644,$oi,$OST")" "Observability names $out_file as a review" sre-input)"
  B="$(ct "$C" "$(tree "$C" sre-reference "100644,$orf,$OST")" "SRE confirmed" "$I")"
  snapshot "$C" sre "$I" "$B"
  has RS23 "assessment/$out_file@" && has RS23 "names a confirmed output as a review" && sre_none "$CS" "$C" \
    && ok "combined: a companion review naming assessment/$out_file refuses (RS23)" || ko "combined: RS23 $out_file: $out"
  only RS23
done
# An SRE confirmed output named by the SRE state, in an observability snapshot.
sre_clean "$CS" "$C"
sre_state="$(edit_state "$C" sre-input "$SST" 'r = dict(d["stages"][2]["reviews"][0], file="service-catalogue.md")
for s in d["stages"]:
    s["reviews"] = []
d["stages"][2]["reviews"] = [r]')"
oi="$(edit_state "$C" input "$OST" 'd["scope"]["combined"] = True')" orf="$(edit_state "$C" reference "$OST" 'd["scope"]["combined"] = True')"
cat_blob="$(G "$C" rev-parse "sre-input:assessment/sre/service-catalogue.md")"
I="$(ct "$C" "$(tree "$C" input "100644,$oi,$OST" "100644,$sre_state,$SST" "100644,$cat_blob,assessment/sre/service-catalogue.md")" "SRE names its catalogue as a review" input)"
B="$(ct "$C" "$(tree "$C" reference "100644,$orf,$OST" "100644,$sre_state,$SST" "100644,$cat_blob,assessment/sre/service-catalogue.md")" "Observability stage 4 confirmed" "$I")"
mv "$C/replay/manifest.yml" "$T/obs-manifest"; chmod -R u+w "$CS/stage-4"; mv "$CS/stage-4" "$T/obs-stage-4"
printf 'rows:\n' >"$CS/attribution-input.yml"
for f in F-001 F-002; do printf '  - {id: %s, creation_commit: %s, type: observability, reason: written by a person, actor: engagement lead, date: 2027-07-02}\n' "$f" "$I1b" >>"$CS/attribution-input.yml"; done
snapshot "$C" observability "$I" "$B"
has RS23 "assessment/sre/service-catalogue.md@" && has RS23 "names a confirmed output as a review" \
  && [ ! -e "$C/replay/manifest.yml" ] && [ ! -e "$CS/stage-4" ] \
  && ok "combined: an SRE review entry naming assessment/sre/service-catalogue.md refuses (RS23)" || ko "combined: RS23 SRE output: $out"
only RS23
rm -f "$CS/attribution-input.yml"; mv "$T/obs-manifest" "$C/replay/manifest.yml"; mv "$T/obs-stage-4" "$CS/stage-4"

exit $fail
