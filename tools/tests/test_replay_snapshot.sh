#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/replay.py snapshot, the snapshot, the reference and the manifest (story 2.2 of
# planning/replay), on the fixture engagement (fixtures/replay). From `input` to `reference`: the
# manifest lists every file once, by class, with hashes that match the store and no content; the
# supplied findings are marked; the reference sits outside the snapshot tree; stage 4's drafts and
# notes are nowhere; only replay/manifest.yml is written in the repository. A second snapshot, a
# late input (`stage4-draft`), unsafe paths, symbolic links, submodules, case clashes, a register
# outside the repository, a missing store and a failed write each refuse with their named reason
# and leave nothing. The retention and boundary refusals still come first. The class lists are
# checked against the kit files they are read from. The trees with planted entries are built here
# with git mktree and a temporary index, on the fixture's own trees; nothing is checked out. No
# network.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
kit="$here/../.."
T="$(mktemp -d)"; trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
fail=0
ok() { echo "✓ $*"; }
ko() { echo "✗ $*"; fail=1; }
run() { set +e; out="$("$@" 2>&1)"; code=$?; set -e; }
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME="Replay Fixture" GIT_AUTHOR_EMAIL=fixture@replay GIT_COMMITTER_NAME="Replay Fixture" \
  GIT_COMMITTER_EMAIL=fixture@replay GIT_AUTHOR_DATE=2027-05-01T09:00:00+00:00 GIT_COMMITTER_DATE=2027-05-01T09:00:00+00:00
cat >"$T/drive.py" <<'PY'
import datetime, sys
sys.path.insert(0, sys.argv[1])
import replay
sys.exit(replay.main(sys.argv[3:], today=datetime.date.fromisoformat(sys.argv[2])))
PY

E="$T/eng"
run "$here/fixtures/replay/build.sh" "$E"
[ $code -eq 0 ] || { ko "the fixture does not build: $out"; exit 1; }
mkdir -p "$E/replay"
R="$E/replay/retention.yml"
STORE="$T/store"; mkdir -p "$STORE"; STORE="$(cd "$STORE" && pwd -P)"
record() {
  cat >"$R" <<EOF
decision_ref: D-14
store: $1
environment: an isolated runner with no client credentials
model_provider: the provider approved in D-02
responsible: the engagement lead
data_categories: [evidence exports, the scan report, findings, transcripts]
delete_by: 2027-08-31
withdrawn_ref: null
EOF
}
record "$STORE"
M="$E/replay/manifest.yml"; ER="$(cd "$E" && pwd -P)"
G() { git -C "$E" "$@"; }
ct() { local tree="$1" msg="$2"; shift 2; local p=(); for x in "$@"; do p+=(-p "$x"); done; G commit-tree "$tree^{tree}" ${p[@]+"${p[@]}"} -m "$msg"; }
short() { G rev-parse --short "$1"; }
blob="$(printf 'planted\n' | G hash-object -w --stdin)"
# plant REV MODE TYPE OID NAME: the tree of REV with one more entry NAME in assessment/, by mktree,
# which takes any name git can store
plant() {
  local rev="$1" sub
  sub="$({ G ls-tree "$rev:assessment"; printf '%s %s %s\t%s\n' "$2" "$3" "$4" "$5"; } | G mktree)"
  G ls-tree "$rev^{tree}" | sed "s/[0-9a-f]\{40\}\($(printf '\t')assessment\)$/$sub\1/" | G mktree
}
# indexed REV MODE,OID,PATH...: the tree of REV with entries added through a temporary index
indexed() {
  local rev="$1" idx="$T/index.$$"; shift
  rm -f "$idx"
  GIT_INDEX_FILE="$idx" G read-tree "$rev"
  for e in "$@"; do GIT_INDEX_FILE="$idx" G update-index --add --cacheinfo "$e"; done
  GIT_INDEX_FILE="$idx" G write-tree; rm -f "$idx"
}
# without REV PATH: the tree of REV without PATH
without() {
  local idx="$T/index.$$"; rm -f "$idx"
  GIT_INDEX_FILE="$idx" G read-tree "$1"; GIT_INDEX_FILE="$idx" G update-index --force-remove "$2"
  GIT_INDEX_FILE="$idx" G write-tree; rm -f "$idx"
}
# state REV 'KEY: VALUE' [STAGE]: a blob of REV's state file with KEY set at the top level, or on
# stage STAGE's record
state() {
  G show "$1:assessment/engagement-state.yml" | python3 -c 'import sys, yaml
doc = yaml.safe_load(sys.stdin)
target = next(x for x in doc["stages"] if x["number"] == int(sys.argv[2])) if len(sys.argv) > 2 else doc
target.update(yaml.safe_load(sys.argv[1]))
sys.stdout.write(yaml.safe_dump(doc, sort_keys=False))' "$2" ${3:+"$3"} | G hash-object -w --stdin
}
# late TREE MESSAGE: an input commit with TREE on top of `input`, and a reference after it with the
# reference's tree, so the boundaries hold: prints "INPUT REFERENCE"
late() { local i; i="$(ct "$1" "$2" input)"; echo "$i $(ct reference "Stage 4 confirmed after: $2" "$i")"; }
clean() { chmod -R u+w "$STORE" 2>/dev/null || true; rm -rf "${STORE:?}"/* "${STORE:?}"/.[!.]* "$M" "$E"/replay/.manifest.*.partial; }
# snapshot INPUT REFERENCE [ARGS...]: the snapshot with both reasons, on day TODAY, declaring
# F-001 and F-002 supplied unless SUPPLIED says otherwise (omit: no --supplied at all)
snapshot() {
  local a="$1" b="$2" sup=(); shift 2
  [ "${SUPPLIED-}" = omit ] || sup=(--supplied "${SUPPLIED:-F-001,F-002}")
  run python3 "$T/drive.py" "$kit/tools" "${TODAY:-2027-06-15}" snapshot --repo "$E" --input-commit "$a" \
    --reference-commit "$b" --reason-input "the last commit before stage 4 began drafting" \
    --reason-reference "the confirmation that closed that run" ${sup[@]+"${sup[@]}"} "$@"
}
# nothing: the store is empty and no manifest exists
nothing() { [ -z "$(find "$STORE" -mindepth 1 2>/dev/null)" ] && [ ! -e "$M" ]; }
# refuses NAME RULE TEXT INPUT REFERENCE [ARGS...]: exit 1, one line holding `: RULE ` and TEXT, nothing written
refuses() {
  local name="$1" rule="$2" text="$3"; shift 3
  clean; snapshot "$@"
  if [ $code -eq 1 ] && grep -F ": $rule " <<<"$out" | grep -qF -- "$text" && nothing; then ok "$name: $rule"
  else ko "$name: expected exit 1, $rule ($text) and nothing written, got exit $code: $out; $(find "$STORE" -mindepth 1 | head -3)"; fi
}
# only RULE...: the refusals in $out name exactly these rules
only() {
  local got want
  got="$({ grep -oE ': R[TBS][0-9]{2} ' <<<"$out" || true; } | tr -d ': ' | sort -u | tr '\n' ' ')"
  want="$(printf '%s\n' "$@" | sort -u | tr '\n' ' ')"
  [ "$got" = "$want" ] && ok "  and no other reason" || ko "  reasons $got, expected $want: $out"
}
# fingerprint: the working tree and every file under .git, with their hashes; git is not run, so
# nothing (an index refresh) is written by the test itself
fingerprint() { (cd "$E" && find . -type f ! -path ./replay/manifest.yml ! -path ./replay/inventory.yml -print0 | sort -z | xargs -0 shasum -a 256); }

# ---- the happy path: input to reference ----
before="$(fingerprint)"
snapshot input reference
after="$(fingerprint)"
if [ $code -eq 0 ] && grep -q "^snapshot written: 13 files in $STORE/stage-4/snapshot" <<<"$out" \
  && grep -qF "  supplied: F-001, F-002" <<<"$out" && grep -qF "  reference: 9 findings in $STORE/stage-4/reference" <<<"$out"; then
  ok "input to reference: the snapshot, the reference and the manifest are written"
else ko "input to reference: exit $code: $out"; fi
[ "$before" = "$after" ] && [ -f "$M" ] \
  && [ "$(G status --porcelain --ignored --untracked-files=all)" = $'?? replay/inventory.yml\n?? replay/manifest.yml\n?? replay/retention.yml' ] \
  && ok "nothing is written in the engagement repository but replay/manifest.yml and the store's entry in replay/inventory.yml (.git and the working tree unchanged)" \
  || ko "the repository changed beyond the manifest: $(diff <(echo "$before") <(echo "$after") | head -5); $(G status --porcelain --ignored --untracked-files=all)"
[ -z "$(find "$STORE" "$E/replay" -name '*.partial*')" ] && ok "no partial file is left in the store or replay/" \
  || ko "partial files left: $(find "$STORE" "$E/replay" -name '*.partial*')"

python3 - "$kit" "$E" "$STORE" "$(G rev-parse input)" "$(G rev-parse reference)" <<'PY' || fail=1
import hashlib, os, subprocess, sys
import yaml
kit, E, store, a, b = sys.argv[1:6]
sys.path.insert(0, os.path.join(kit, "tools"))
import replay
bad = 0
def check(cond, m):
    global bad
    print(("✓ " if cond else "✗ ") + m)
    bad |= not cond
def tree(rev, under=""):
    out = subprocess.run(["git", "-C", E, "ls-tree", "-r", "--name-only", "-z", rev, *([under] if under else [])],
                         capture_output=True, check=True).stdout.decode()
    return [p for p in out.split("\0") if p]
text = open(os.path.join(E, "replay", "manifest.yml"), encoding="utf-8").read()
m = yaml.safe_load(text)
snap, ref = m["snapshot"]["files"], m["reference_findings"]["files"]
paths = [f["path"] for f in snap]
left = [f["path"] for f in m["left_out"]]

# A non-default decisions path is still a decision register, never a facts ledger.
import copy
custom = copy.deepcopy(m)
decision = next(e for e in custom["snapshot"]["files"] if e["path"] == "decisions.md")
decision["path"] = "records/decision.md"
check(not replay.manifest_refusals(custom, "observability"), "custom decisions and standard v3 facts")
custom["facts"] = decision["path"]
check(("RM06", "facts must name the unique custom facts ledger") in replay.manifest_refusals(custom, "observability"),
      "a custom decision register cannot be selected as facts")
ledger = next(e for e in custom["snapshot"]["files"] if e["path"] == "facts.md")
ledger.update(path="records/input.md", **{"class": "facts_ledger"})
custom["facts"] = ledger["path"]
check(not replay.manifest_refusals(custom, "observability"), "one matching custom facts ledger")
for field in (None, decision["path"]):
    altered = dict(custom, facts=field)
    if field is None:
        del altered["facts"]
    check(bool(replay.manifest_refusals(altered, "observability")), "missing or redirected facts field")
decision["class"] = "facts_ledger"
check(bool(replay.manifest_refusals(custom, "observability")), "duplicate custom ledger class")

for kind, state in replay.STATES.items():
    for path in ("risks.md", "RISKS.md", "risks.md/data", "owner-questions.md/data",
                 "assessment/owner-questions.md/data", "assessment/sre/stage-4-notes.md/data",
                 "assessment/sre/progress", "assessment/progress", "assessment/findings", state + "/data",
                 "assessment/sre/exports", "assessment/stage-4-notes.md/data"):
        assert not replay.facts_allowed(path, state, kind), (path, state, kind)
    assert replay.facts_allowed("records/input.md", state, kind)
    assert replay.facts_allowed("assessment/inputs/ledger.md", state, kind)

# every file once
check(len(paths) == len(set(paths)) and len(left) == len(set(left)) and not set(paths) & set(left),
      "the manifest lists each snapshot file once, and each left-out file once, apart")
check(sorted(paths + left) == sorted(tree(a)), "every file at the input is in the manifest exactly once: snapshot or left out")
check(sorted(f["path"] for f in ref) == sorted(tree(b, "assessment/findings/")), "every finding at the reference is listed once")
def stored(top):
    found = []
    for d, _, fs in os.walk(top):
        found += [os.path.relpath(os.path.join(d, f), top).replace(os.sep, "/") for f in fs]
    return sorted(found)
S, Rf = os.path.join(store, "stage-4", "snapshot"), os.path.join(store, "stage-4", "reference")
check(stored(S) == sorted(paths), "the store's snapshot holds exactly the manifest's snapshot files")
check(stored(Rf) == sorted(f["path"] for f in ref), "the store's reference holds exactly the manifest's reference files")
check(sorted(os.listdir(store)) == ["stage-4"] and sorted(os.listdir(os.path.join(store, "stage-4"))) == ["reference", "reference-evidence.yml", "snapshot"],
      "the store holds stage-4/snapshot and stage-4/reference and the ID index")

# the hashes match the store, and git
def sha(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()
check(all(sha(os.path.join(S, *f["path"].split("/"))) == f["sha256"] for f in snap)
      and all(sha(os.path.join(Rf, *f["path"].split("/"))) == f["sha256"] for f in ref),
      "every SHA-256 in the manifest matches the file in the store")
def at(rev, p):
    return hashlib.sha256(subprocess.run(["git", "-C", E, "show", f"{rev}:{p}"], capture_output=True, check=True).stdout).hexdigest()
check(all(f["commit"] == a and at(a, f["path"]) == f["sha256"] for f in snap)
      and all(f["commit"] == b and at(b, f["path"]) == f["sha256"] for f in ref),
      "each file's source commit is recorded, and its hash is the file at that commit")
check(all(os.stat(os.path.join(S, *p.split("/"))).st_mode & 0o222 == 0 for p in paths),
      "the snapshot's files are written read-only")

# the reference outside the snapshot tree
rs, rr = os.path.realpath(S), os.path.realpath(Rf)
check(not rr.startswith(rs + os.sep) and not rs.startswith(rr + os.sep) and rr != rs,
      "the reference is outside the snapshot tree, and the snapshot outside the reference")
check(m["snapshot"]["folder"] == "stage-4/snapshot" and m["reference_findings"]["folder"] == "stage-4/reference",
      "the manifest names both folders, relative to the store")

# classes, as the fixture gives them
want = {
    "assessment/engagement-state.yml": "state",
    "facts.md": "register", "decisions.md": "register", "assessment/owner-questions.md": "register",
    "assessment/inventory.md": "confirmed_output", "assessment/scan.md": "confirmed_output",
    "assessment/exports/alerts-2027-03-07.yml": "confirmed_output",
    "assessment/exports/dashboards-2027-03-07.yml": "confirmed_output",
    "assessment/spec/observability-spec.yml": "confirmed_output",
    "assessment/stage-2-notes.md": "confirmed_output", "assessment/stage-3-gap.md": "confirmed_output",
    "assessment/findings/F-001.md": "supplied_finding", "assessment/findings/F-002.md": "supplied_finding",
}
check({f["path"]: f["class"] for f in snap} == want, "each snapshot file has its class: outputs of stages 1 to 3, "
      "registers, the state file, supplied findings")
check(all(f["class"] == "process_record" for f in m["left_out"] if "/progress/" in f["path"] or "/reviews/" in f["path"])
      and {f["path"]: f["class"] for f in m["left_out"]}.get("README.md") == "not_an_input",
      "stages 1 to 3's progress logs and reviews, and the README, are left out by class")

# supplied findings marked, as reference.yml gives them
truth = yaml.safe_load(open(os.path.join(kit, "tools/tests/fixtures/replay/reference.yml")))["findings"]
check(m["input"]["supplied"] == ["F-001", "F-002"] and [f["id"] for f in snap if f["class"] == "supplied_finding"] == ["F-001", "F-002"],
      "F-001 and F-002, written before stage 4, are marked supplied")
check({f["id"]: f["supplied"] for f in ref} == {k: v["supplied"] for k, v in truth.items()},
      "each reference finding's supplied mark is reference.yml's: F-001 and F-002 supplied, F-003 to F-009 not")

# stage 4's drafts and notes nowhere
everything = stored(S) + ["reference/" + p for p in stored(Rf)]
check(not [p for p in everything if "stage-4-notes" in p or "progress/" in p or "reviews/" in p],
      "no stage 4 notes, progress log or review is in the store")
check(not [p for p in stored(S) if p.startswith("assessment/findings/") and p not in ("assessment/findings/F-001.md", "assessment/findings/F-002.md")],
      "no stage 4 finding is in the snapshot")

# no content
leaves = []
def walk(x, key=None):
    if isinstance(x, dict):
        for k, v in x.items():
            walk(v, k)
    elif isinstance(x, list):
        for v in x:
            walk(v, key)
    else:
        leaves.append((key, x))
walk(m)
keys = {k for k, _ in leaves}
check(keys <= {"manifest", "stage", "assessment", "written_on", "decision_ref", "state", "commit", "reason", "rule", "held",
               "supplied", "supplied_by", "context", "unresolved", "attribution", "input", "reference", "folder", "path",
               "class", "id", "creation_commit", "provenance", "sha256", "source_commit"}, f"the manifest's values are all metadata: {sorted(keys)}")
lines = set()
for top in (S, Rf):
    for p in stored(top):
        for line in open(os.path.join(top, *p.split("/")), encoding="utf-8").read().splitlines():
            if len(line.strip()) >= 24:
                lines.add(line.strip())
check(not [x for x in lines if x in text], "no line of any stored file appears in the manifest")

# boundaries, reasons and checks
check(m["input"] == {"commit": a, "reason": "the last commit before stage 4 began drafting", "supplied_by": "declaration",
                     "supplied": ["F-001", "F-002"], "context": [], "unresolved": [], "attribution": None}
      and m["reference"] == {"commit": b, "reason": "the confirmation that closed that run"}
      and m["combined"] == {"input": False, "reference": False},
      "both commits, in full, both reasons and the person's declaration of supplied findings are recorded; one type")
check(all(f["provenance"] == "single" and f["creation_commit"] for f in ref + [f for f in snap if "id" in f])
      and {f["id"]: f["creation_commit"] for f in ref if f["id"] in ("F-001", "F-002")} == {"F-001": a, "F-002": a}
      and m["reference_findings"]["left_out"] == [],
      "each finding's original id, creation commit and provenance (single, an engagement of one type) are recorded")
check([c["rule"] for c in m["checks"]] == ["RB05", "RB07", "RB08", "RB09", "RB10", "RB11", "RB14",
                                           "RS01", "RS02", "RS03", "RS04", "RS05", "RS06", "RS13", "RS14", "RS16",
                                           "RS19", "RS21", "RS22", "RS27"],
      f"the checks that held are recorded: {[c['rule'] for c in m['checks']]}")
check(m["manifest"] == 3 and m["assessment"] == "observability" and m["decision_ref"] == "D-14" and m["written_on"] == "2027-06-15" and m["state"] == "assessment/engagement-state.yml",
      "the leave's decision, the day (the one a Python caller gives) and the state file are recorded")

# the schema
S_ = yaml.safe_load(open(os.path.join(kit, "schemas/replay-manifest.schema.yml")))
props = S_["properties"]
check(set(S_["required"]) == set(m) == set(props) - {"frozen", "facts"},
      "schemas/replay-manifest.schema.yml: the manifest's keys, all required except custom facts; frozen is the first prepare's (story 2.4)")
check(set(props["snapshot"]["properties"]["files"]["items"]["properties"]["class"]["enum"]) == set(replay.SNAPSHOT_CLASSES)
      and set(props["left_out"]["items"]["properties"]["class"]["enum"]) == set(replay.LEFT_OUT_CLASSES)
      and set(props["reference_findings"]["properties"]["files"]["items"]["properties"]["class"]["enum"]) == set(replay.REFERENCE_CLASSES)
      and set(props["reference_findings"]["properties"]["left_out"]["items"]["properties"]["class"]["enum"]) == set(replay.REFERENCE_LEFT_OUT_CLASSES)
      and set(props["snapshot"]["properties"]["folder"]["enum"]) == {f"{replay.store_folder(t)}/snapshot" for t in replay.TYPES}
      and set(props["assessment"]["enum"]) == set(replay.TYPES) and props["manifest"]["const"] == replay.MANIFEST_VERSION,
      "the schema's classes are the tool's")
try:
    from jsonschema import Draft7Validator
except ImportError:
    print("- skipped: schema validation of the manifest: jsonschema not installed")
else:
    Draft7Validator.check_schema(S_)
    errs = [e.message for e in Draft7Validator(S_).iter_errors(m)]
    check(not errs, f"the manifest validates against the schema {errs[:2]}")
check(set(replay.SNAPSHOT_RULES) == {f"RS{n:02d}" for n in range(1, 33)}, "SNAPSHOT_RULES lists RS01 to RS32")
import re
pat = re.compile(S_["definitions"]["path"]["pattern"])
probe = ["a/b.md", "../a", "a/./b", "/a", "a//b", "a/", "a\\b", ".git/x", "x/.GIT", "x/.github/y", "a\x7fb", "a\x01b", ".hidden/x"]
check(all(bool(pat.search(x)) == (replay.unsafe(x.encode())[1] is None) for x in probe),
      "the schema's path pattern allows exactly what unsafe() allows, on the probes")
sys.exit(bad)
PY

# ---- a second snapshot ----
m1="$(shasum -a 256 "$M")"; s1="$(cd "$STORE" && find . -type f -print0 | sort -z | xargs -0 shasum -a 256)"
snapshot input reference
[ $code -eq 1 ] && grep -q ": RS09 the store already holds" <<<"$out" && grep -q ": RS10 replay/manifest.yml already exists" <<<"$out" \
  && [ "$m1" = "$(shasum -a 256 "$M")" ] && [ "$s1" = "$(cd "$STORE" && find . -type f -print0 | sort -z | xargs -0 shasum -a 256)" ] \
  && ok "a second snapshot refuses (RS09, RS10) and leaves the first as it was" || ko "second snapshot: exit $code: $out"
only RS09 RS10
rm -f "$M"
snapshot input reference
[ $code -eq 1 ] && grep -q ": RS09 " <<<"$out" && grep -q ": RS18 an earlier snapshot was left incomplete (only part of it is there): delete $STORE/stage-4 " <<<"$out" && [ ! -e "$M" ] \
  && ok "the store's snapshot alone, its manifest deleted: incomplete (RS18, naming what to delete), and RS09; no manifest written" \
  || ko "store only: $out"
only RS09 RS18
clean; : >"$M"
snapshot input reference
[ $code -eq 1 ] && grep -qF "delete $ER/replay/manifest.yml under the leave" <<<"$out" && [ -z "$(find "$STORE" -mindepth 1)" ] \
  && ok "a manifest alone, with no stage-4/ in the store: RS10, and RS18 naming the manifest" || ko "manifest only: $out"
only RS10 RS18
clean; mkdir -p "$STORE/stage-4"; : >"$M"
snapshot input reference
[ $code -eq 1 ] && only RS09 RS10
clean

# D14: change only the pinned tree. The worktree still holds the populated catalogue.
notes=assessment/stage-4-notes.md
# Historical names and placeholders are read from the pinned trees.
marker=assessment/findings/.gitkeep
empty="$(G hash-object -w --stdin </dev/null)"
intro='## 3. Evidence catalog\nChecks E-410 through E-499 follow the\n[earlier report](scan.md).\n'
table='| Id | Window | Result | Limits |\n|---|---|---|---|\n| E-401 | today | cites E-410 | none |'
catalog="$(printf '%b%b\n' "$intro" "$table" | G hash-object -w --stdin)"
I="$(ct "$(indexed input "100644,$empty,$marker")" placeholder input)"
B="$(ct "$(indexed reference "100644,$empty,$marker" "100644,$catalog,$notes")" numbered "$I")"
snapshot "$I" "$B"
if [ "$code" = 0 ] && [ ! -e "$STORE/stage-4/snapshot/$marker" ] && [ ! -e "$STORE/stage-4/reference/$marker" ] \
    && [ "$(grep '^-' "$STORE/stage-4/reference-evidence.yml")" = '- E-401' ]; then
  ok "empty findings placeholders on both sides and numbered catalogue with citations"
else
  ko "historical snapshot: $out"
fi
for prefix in '### E-403' '| broken' 'introduction\ncontinued\nextra' '## Evidence catalog'; do
  catalog="$(printf '%b%b\n%b\n' '## 3. Evidence catalog\n' "$prefix" "$table" | G hash-object -w --stdin)"
  refuses "malformed historical catalogue" RS32 "$notes" input "$(ct "$(indexed reference "100644,$catalog,$notes")" invalid input)"
done
for entry in "100644,$blob,$marker" "100644,$empty,assessment/findings/nested/.gitkeep" "100644,$empty,assessment/findings/.keep"; do
  read -r I B <<<"$(late "$(indexed input "$entry")" invalid)"
  refuses "unexpected input placeholder" RS19 findings "$I" "$B"
  refuses "unexpected reference placeholder" RS19 findings input "$(ct "$(indexed reference "$entry")" invalid input)"
done
refuses "symlink placeholder" RS02 "$marker" input "$(ct "$(indexed reference "120000,$blob,$marker")" invalid input)"
for path in risks.md assessment/stage-4-notes.md/data; do
  read -r I B <<<"$(late "$(indexed input "100644,$blob,$path")" reserved)"
  refuses "reserved ledger $path" RS13 "protected path" "$I" "$B" --facts "$path"
done
for path in ../facts.md /facts.md .git/config missing.md decisions.md assessment/engagement-state.yml \
    assessment/owner-questions.md assessment/scan.md assessment/findings/F-001.md; do
  refuses "invalid or protected ledger $path" RS13 '' input reference --facts "$path"
done
refuses "missing catalogue" RS32 "$notes" input "$(ct "$(without reference "$notes")" missing input)"
for payload in 'not a catalogue' '## Evidence catalog\n### E-401\nWindow:\nResult:\nLimits:\n' \
  '## Evidence catalog\n| Id | Window | Result | Limits |\n|---|---|---|---|\n| E-401 | today |  | none |' \
  '## Evidence catalog\n| Id | Result |\n|---|---|\n| broken | secret |' '\377'; do
  blob="$(printf '%b\n' "$payload" | G hash-object -w --stdin)"
  refuses "invalid catalogue" RS32 "$notes" input "$(ct "$(indexed reference "100644,$blob,$notes")" invalid input)"
done
blob="$(printf '## Evidence catalog\n| Id | Window | Result | Limits |\n|---|---|---|---|\n\n## Review\nE-401\n' | G hash-object -w --stdin)"
snapshot input "$(ct "$(indexed reference "100644,$blob,$notes")" empty input)"
[ $code -eq 0 ] && grep -qxF 'evidence_ids: []' "$STORE/stage-4/reference-evidence.yml" \
  && ok "empty pinned catalogue overrides populated checkout" || ko "empty catalogue: $out"
clean

# ---- retention and boundaries first ----
snapshot input reference; [ $code -eq 0 ] || ko "setup: $out"
TODAY=2027-09-01 snapshot input reference
[ $code -eq 1 ] && grep -q ": RT09 " <<<"$out" && ! grep -q "boundaries hold" <<<"$out" \
  && ok "past delete_by, with a snapshot already written: RT09 alone, before any boundary or store check" \
  || ko "retention first: exit $code: $out"
only RT09
snapshot reference input
[ $code -eq 1 ] && ! grep -q "boundaries hold" <<<"$out" && ok "reversed commits, with a snapshot already written: the boundary refusals alone" \
  || ko "boundaries first: $out"
only RB04 RB08 RB09
refuses "reversed commits into an empty store: nothing is written" RB04 "the commits are reversed" reference input
TODAY=2027-09-01 refuses "past delete_by into an empty store: nothing is written" RT09 "is after delete_by" input reference

# ---- the late boundary ----
refuses "an input at stage4-draft names the stage 4 notes" RS04 "assessment/stage-4-notes.md@$(short stage4-draft)" stage4-draft reference
grep -qF "assessment/progress/stage-4.md@$(short stage4-draft)" <<<"$out" && grep -qF "assessment/engagement-state.yml@$(short stage4-draft)" <<<"$out" \
  && grep -qF "RS05 at the input, stage 4's record shows its drafting had begun (its status is draft; harness is set; agent is set)" <<<"$out" \
  && grep -qF ": RS14 F-003 is at the input but not declared supplied" <<<"$out" \
  && ok "  and the progress log, the state file where stage 4 is a draft (RS05), and the undeclared drafts (RS14)" || ko "  stage4-draft: $out"
only RS04 RS05 RS14

# A register named by --decisions never takes a stage 4 output out of RS04: the notes, holding a
# valid decision table in the working tree too, so that retention passes.
read -r I B <<<"$(late "$(indexed input "100644,$(G rev-parse leave:decisions.md),assessment/stage-4-notes.md")" "Stage 4 notes holding a register")"
cp "$E/assessment/stage-4-notes.md" "$T/notes.bak"; cp "$E/decisions.md" "$E/assessment/stage-4-notes.md"
refuses "--decisions naming the stage 4 notes: the notes still refuse as stage 4's" RS04 "assessment/stage-4-notes.md@$(short "$I")" \
  "$I" "$B" --decisions "$E/assessment/stage-4-notes.md"
only RS04
cp "$T/notes.bak" "$E/assessment/stage-4-notes.md"

# ---- supplied findings: the person's declaration, never presence alone ----
SUPPLIED=omit refuses "findings at the input and no --supplied" RS14 "findings are at the input (F-001, F-002) and --supplied is not given" input reference
only RS14
SUPPLIED=none refuses "--supplied none while F-001 and F-002 are at the input" RS14 "F-001 is at the input but not declared supplied" input reference
only RS14
SUPPLIED=F-001,F-002,F-099 refuses "a declared finding that is not at the input" RS15 "--supplied names F-099" input reference
only RS15
SUPPLIED=F1 snapshot input reference
[ $code -eq 2 ] && ok "a malformed --supplied is a usage error, exit 2" || ko "--supplied F1: exit $code"
# An earlier stage 4 run left F-010; the state is then reset to not_started and its notes removed.
drafted="$(state input '{status: draft, harness: 0.23.0, agent: Example Agent}' 4)"
X1="$(ct "$(indexed input "100644,$blob,assessment/findings/F-010.md" "100644,$drafted,assessment/engagement-state.yml")" \
  "An earlier stage 4 run drafts F-010" input)"
I="$(ct "$(indexed input "100644,$blob,assessment/findings/F-010.md")" "State reset, notes removed" "$X1")"
B="$(ct reference "Stage 4 confirmed after the reset" "$I")"
refuses "the reset run's finding, not declared" RS14 "F-010 is at the input but not declared" "$I" "$B"
only RS14
SUPPLIED=F-001,F-002,F-010 refuses "the reset run's finding, declared: written while stage 4 had begun" RS16 \
  "assessment/findings/F-010.md@$(short "$X1") (An earlier stage 4 run drafts F-010): RS16 F-010 is declared supplied but was changed at $(short "$X1")" "$I" "$B"
grep -qF "where stage 4 is draft there" <<<"$out" && ok "  and says stage 4 was a draft there" || ko "  RS16 reason: $out"
only RS16
# The reset and the finding in one commit: stage 4 is a draft before it and not_started after it,
# so the state after the change alone would pass. The state before it (the first parent) refuses.
DR="$(ct "$(indexed input "100644,$drafted,assessment/engagement-state.yml")" "Stage 4 drafted, nothing kept" input)"
IR="$(ct "$(indexed input "100644,$blob,assessment/findings/F-010.md")" "Stage 4 reset to not_started and F-010 added" "$DR")"
BR="$(ct reference "Stage 4 confirmed after the reset" "$IR")"
SUPPLIED=F-001,F-002,F-010 refuses "a finding added by the very commit that resets stage 4" RS16 \
  "RS16 F-010 is declared supplied but was changed at $(short "$IR")" "$IR" "$BR"
grep -qF "where stage 4 is draft before it" <<<"$out" && ok "  and says stage 4 was a draft before the change" || ko "  RS16 before: $out"
only RS16
# The same history with the draft state's object deleted: the commit and its tree are there, the
# state file is in the tree, its blob cannot be read. Never taken for "stage 4 had not begun".
lost="$(state input '{status: draft, harness: 9.9.9-lost, agent: Example Agent}' 4)"
DL="$(ct "$(indexed input "100644,$lost,assessment/engagement-state.yml")" "Stage 4 drafted, state object lost later" input)"
IL="$(ct "$(indexed input "100644,$blob,assessment/findings/F-010.md")" "Reset and F-010, after a lost state" "$DL")"
BL="$(ct reference "Stage 4 confirmed after the lost state" "$IL")"
rm -f "$E/.git/objects/${lost:0:2}/${lost:2}"
SUPPLIED=F-001,F-002,F-010 refuses "a declared finding whose earlier state object is missing" RS16 \
  "the state before it cannot be read: assessment/engagement-state.yml is in the commit $(G rev-parse --short=12 "$DL") but its object cannot be read" "$IL" "$BL"
only RS16

read -r I B <<<"$(late "$(indexed input "100644,$blob,assessment/stage-4-notes.md")" "Stage 4 notes begun, state untouched")"
refuses "a stage 4 report alone at the input, the state file untouched" RS04 "assessment/stage-4-notes.md@$(short "$I")" "$I" "$B"
only RS04
read -r I B <<<"$(late "$(indexed input "100644,$blob,assessment/reviews/stage-4-round-1.md")" "A stage 4 review at the input")"
refuses "a stage 4 review file at the input" RS04 "assessment/reviews/stage-4-round-1.md@" "$I" "$B"
only RS04

# ---- unsafe paths, symbolic links, submodules ----
link="$(printf '../../outside\n' | G hash-object -w --stdin)"
read -r I B <<<"$(late "$(plant input 120000 blob "$link" link.md)" "A symbolic link in assessment")"
refuses "a symbolic link at the input" RS02 "assessment/link.md@$(short "$I")" "$I" "$B"
only RS02
read -r I B <<<"$(late "$(indexed input "120000,$link,README.md")" "The README as a link")"
refuses "a symbolic link outside every class still refuses: the tool never decides which link is harmless" RS02 "README.md@" "$I" "$B"
LR="$(ct "$(plant reference 120000 blob "$link" findings-link.md)" "A link at the reference" "$(G rev-parse reference^)")"
refuses "a symbolic link at the reference" RS02 "assessment/findings-link.md@$(short "$LR")" input "$LR"
read -r I B <<<"$(late "$(plant input 160000 commit "$(G rev-parse input)" code)" "A submodule")"
refuses "a submodule at the input" RS03 "assessment/code@$(short "$I")" "$I" "$B"
only RS03
for name in .. .GIT "bad$(printf '\001').md" 'a\b.md'; do
  read -r I B <<<"$(late "$(plant input 100644 blob "$blob" "$name")" "An unsafe name")"
  refuses "an unsafe path: assessment/$(printf '%q' "$name")" RS01 "an unsafe path in the input's tree" "$I" "$B"
done
read -r I B <<<"$(late "$(indexed input "100644,$blob,assessment/exports/Alerts.yml" "100644,$blob,assessment/exports/alerts.yml")" "Two exports that differ in case")"
refuses "two files that differ only in case" RS06 "'assessment/exports/Alerts.yml' and 'assessment/exports/alerts.yml' differ only in case" "$I" "$B"
only RS06

# ---- the register, the store, the write ----
cp "$E/decisions.md" "$T/decisions.md"
mkdir -p "$E/registers"; cp "$E/decisions.md" "$E/registers/decisions.md"
refuses "a register in the working tree that the input commit does not have" RS13 \
  "the decision register is not a file at the input commit" input reference --decisions "$E/registers/decisions.md"
only RS13
rm -rf "$E/registers"
for f in facts.md assessment/owner-questions.md; do
  read -r I B <<<"$(late "$(without input "$f")" "Without $f")"
  refuses "$f missing at the input" RS13 "$f@$(short "$I")" "$I" "$B"
  only RS13
done
# A folder where a required file belongs: a file below it is not the file.
for f in facts.md assessment/owner-questions.md; do
  read -r I B <<<"$(late "$(indexed "$(without input "$f")" "100644,$blob,$f/stray")" "$f as a folder")"
  refuses "$f a folder holding a stray file" RS13 "$f@$(short "$I")" "$I" "$B"
  only RS13
done
# A decision register given as a folder (retention reads a file, so plan_snapshot() directly).
python3 - "$kit/tools" "$E" "$(ct "$(indexed input "100644,$blob,registers/D-01.md")" "A register folder" input)" \
  "$(ct "$(indexed input "100644,$blob,assessment/findings/F-011.md")" "Findings only" input)" <<'PY' || fail=1
import sys
sys.path.insert(0, sys.argv[1])
import replay
E, with_file, only_findings = sys.argv[2:5]
bad = 0
def check(cond, m):
    global bad
    print(("✓ " if cond else "✗ ") + m)
    bad |= not cond
lay = replay.LAYOUTS["observability"]
def plan(a, register, supplied):
    held, refusals = replay.check_boundaries(E, "input", "reference", "a", "b")
    held.input = replay.Git(held.root, held.state).resolve(a)
    return replay.plan_snapshot(replay.Git(held.root, held.state), held, register, supplied, "observability", lay, "assessment")
snap, out = plan(with_file, "registers", ["F-001", "F-002"])
check(snap is not None and ("registers/D-01.md", "register") in [(f[0], f[1]) for f in snap.files],
      f"a register folder holding a file: the file enters the snapshot as a register {[str(r) for r in out]}")
snap, out = plan(with_file, "nowhere", ["F-001", "F-002"])
check(snap is None and [r.rule for r in out] == ["RS13"], f"a register folder that does not exist: RS13 {[str(r) for r in out]}")
snap, out = plan(only_findings, "assessment/findings", ["F-001", "F-002", "F-011"])
check(snap is None and "RS13" in [r.rule for r in out] and any("holds no file that enters the snapshot as a register" in str(r) for r in out),
      f"a register folder whose files are all findings: RS13 {[str(r) for r in out]}")
lay = dict(lay, facts="registers/D-01.md")
snap, out = plan(with_file, "facts.md", ["F-001", "F-002"])
check(snap is None and any(r.rule == "RS13" for r in out), "custom facts cannot repurpose facts.md as decisions")
sys.exit(bad)
PY
read -r I B <<<"$(late "$(indexed input "100644,$blob,assessment/findings/README.md")" "A README among the findings")"
refuses "a file under findings/ not named F-NNN.md, at the input" RS19 "assessment/findings/README.md@$(short "$I")" "$I" "$B"
only RS19
FR="$(ct "$(indexed reference "100644,$blob,assessment/findings/F-003-old.md")" "A stray file at the reference" "$(G rev-parse reference^)")"
refuses "a file under findings/ not named F-NNN.md, at the reference" RS19 "assessment/findings/F-003-old.md@$(short "$FR")" input "$FR"
only RS19
# The option chooses, the state file verifies (story 2.5): RS21 and RS22, formerly RS20 for any SRE.
typed="$(state input 'assessment: sre')"
read -r I B <<<"$(late "$(indexed input "100644,$typed,assessment/engagement-state.yml")" "Typed SRE")"
refuses "a state file of type sre, read for observability (the default)" RS21 "at the input, the state file's assessment is 'sre'" "$I" "$B"
only RS21
SI="$(ct "$(indexed input "100644,$(G rev-parse input:assessment/engagement-state.yml),assessment/sre/engagement-state.yml")" "An SRE state" input)"
SB="$(ct "$(indexed reference "100644,$(G rev-parse reference:assessment/engagement-state.yml),assessment/sre/engagement-state.yml")" "SRE confirmed" "$SI")"
refuses "an observability state file in an sre/ folder" RS22 "is in a folder named sre" "$SI" "$SB" --state assessment/sre/engagement-state.yml
only RS22
python3 - "$kit/tools" <<'PY' || fail=1
import sys
sys.path.insert(0, sys.argv[1])
import replay
# RS20 is kept for a type with no table; the command line offers only the two types, which have one.
class Held:
    state, input = "assessment/engagement-state.yml", "x"
class G:
    def name(self, sha):
        return sha
lay, work, out, _ = replay.check_layout(G(), Held(), "other")
ok = lay is None and [r.rule for r in out] == ["RS20"]
print(("✓ " if ok else "✗ ") + f"a type with no table refuses (RS20), the id kept: {[str(r) for r in out]}")
sys.exit(0 if ok else 1)
PY
refuses "a decision register outside the repository" RS07 "is not inside the engagement repository" input reference --decisions "$T/decisions.md"
clean; snapshot input reference --decisions "$E/decisions.md"
[ $code -eq 0 ] && ok "--decisions naming the register inside the repository: written" || ko "--decisions inside: $out"
clean
record "$T/no-such-store"
refuses "a store that does not exist" RS08 "is not an existing folder" input reference
[ ! -e "$T/no-such-store" ] && ok "  and it is not made" || ko "  the store was made"
record "$STORE"
# fails RULE TEXT: exit 1 and RULE with TEXT, after a snapshot into a store or replay/ made read-only
fails() {
  if [ $code -eq 1 ] && grep -F ": $1 " <<<"$out" | grep -qF -- "$2"; then return 0; fi
  ko "expected exit 1 and $1 ($2), got exit $code: $out"; return 1
}
clean; chmod 555 "$STORE"
snapshot input reference
chmod 755 "$STORE"
fails RS12 "what it had written is removed" && nothing \
  && ok "a store that cannot be written: RS12, and nothing is written" || ko "  read-only store: $(find "$STORE" -mindepth 1 | head -3)"
clean; chmod 555 "$E/replay"
snapshot input reference
chmod 755 "$E/replay"
fails RS12 "what it had written is removed" && nothing \
  && ok "a manifest that cannot be written: RS12, and the store's snapshot is removed again" \
  || ko "  read-only replay/: $(find "$STORE" -mindepth 1 | head -3)"

# ---- where it writes: no link on the way, and failures injected ----
mv "$E/replay" "$T/replay-outside"; ln -s "$T/replay-outside" "$E/replay"
# The record is read under the control files' policy (story 1.2a): the retention check refuses first.
refuses "replay/ a symbolic link out of the repository" RT01 "$ER/replay is a symbolic link" input reference
[ ! -e "$T/replay-outside/manifest.yml" ] && ok "  and no manifest is written outside" || ko "  a manifest was published outside"
rm "$E/replay"; mv "$T/replay-outside" "$E/replay"
# inject MODE: the snapshot of input to reference with a failure injected from Python:
#   link    the manifest's link fails
#   stuck   the link fails and the removal of the store's folder does nothing
#   crash   the process dies at the link, after the folder is renamed into place
cat >"$T/inject.py" <<'PY2'
import datetime, os, shutil, sys
sys.path.insert(0, sys.argv[1])
import replay
mode = sys.argv[2]
def fail(*a, **k):
    raise OSError("injected: the link fails")
if mode in ("link", "stuck"):
    replay.os.link = fail
if mode == "stuck":
    replay.remove_tree = lambda *a, **k: None
if mode == "crash":
    replay.os.link = lambda *a, **k: os._exit(3)
sys.exit(replay.main(sys.argv[3:], today=datetime.date(2027, 6, 15)))
PY2
inject() {
  run python3 "$T/inject.py" "$kit/tools" "$1" snapshot --repo "$E" --input-commit input --reference-commit reference \
    --reason-input a --reason-reference b --supplied F-001,F-002
}
clean; inject link
fails RS12 "injected: the link fails" && grep -qF "what it had written is removed" <<<"$out" && nothing \
  && [ -z "$(find "$STORE" "$E/replay" -name '*.partial*')" ] \
  && ok "the manifest's link fails: RS12, the store's folder and the temporary manifest are removed" || ko "  link: $(find "$STORE" "$E/replay" -mindepth 1)"
clean; inject stuck
fails RS12 "these could not be removed and are left: $STORE/stage-4 (still there), $STORE/stage-4/.incomplete (kept: what else the folder holds is left, so the publication stays marked incomplete), $STORE/stage-4/snapshot (still there)," \
  && [ -d "$STORE/stage-4" ] && [ ! -e "$M" ] \
  && ok "the removal fails too: RS12 names what is left, a folder before what it holds, the marker kept; never claims nothing is" || ko "  stuck: $out"
snapshot input reference
[ $code -eq 1 ] && grep -qF "RS18 an earlier snapshot was left incomplete (its marker is still in place): delete $STORE/stage-4 " <<<"$out" \
  && ok "  and the next snapshot refuses it as incomplete (RS18)" || ko "  after stuck: $out"
only RS09 RS18
clean; inject crash
[ $code -eq 3 ] && [ -f "$STORE/stage-4/.incomplete" ] && [ ! -e "$M" ] && ok "a crash between the two steps leaves the marker in place" \
  || ko "crash: exit $code; $(find "$STORE" -maxdepth 2)"
snapshot input reference
[ $code -eq 1 ] && grep -qF "(its marker is still in place): delete $STORE/stage-4, $ER/replay/.manifest." <<<"$out" \
  && ok "  and the next snapshot refuses it (RS18), naming the folder and the temporary manifest to delete" || ko "  after crash: $out"
only RS09 RS18
clean; printf 'not ours\n' >"$E/replay/.manifest.foreign.partial"; cp "$E/replay/.manifest.foreign.partial" "$T/foreign"
snapshot input reference
[ $code -eq 1 ] && grep -qF "delete $ER/replay/.manifest.foreign.partial" <<<"$out" && cmp -s "$T/foreign" "$E/replay/.manifest.foreign.partial" \
  && nothing && ok "a temporary manifest it did not make: RS18, and the file is left as it was" || ko "foreign partial: $out"
only RS18
clean
[ -z "$(find "$STORE" "$E/replay" -name '*.partial*')" ] && ok "  no partial file is left" || ko "  partial files left"

# ---- the classes come from the kit, both ways, for each type ----
python3 - "$kit" <<'PY' || fail=1
import os, re, sys
kit = sys.argv[1]
sys.path.insert(0, os.path.join(kit, "tools"))
import replay
bad = 0
def check(cond, m):
    global bad
    print(("✓ " if cond else "✗ ") + m)
    bad |= not cond
FOLDER = {"observability": "tools/agent", "sre": "sre/agent"}
def output(kind, name):
    text = open(os.path.join(kit, FOLDER[kind], name), encoding="utf-8").read()
    return text.split("\n## Output", 1)[1].split("\n## ", 1)[0]
def named(sec):
    """The paths a prompt's Output names in its numbered items, continuation lines included:
    backticked, no space, a file
    name with an extension or a folder with /, not a kit file (templates/, tools/); a field name
    such as `journeys` is not a path."""
    items, item = [], None
    for line in sec.splitlines():
        if re.match(r"\d+\. ", line):
            item = [line]
            items.append(item)
        elif item is not None and line.startswith((" ", "\t")) and line.strip():
            item.append(line)  # a continuation line of the item
        else:
            item = None
    found = []
    for text in ("\n".join(i) for i in items):
        found += [x for x in re.findall(r"`([^`\s]+)`", text)
                  if re.search(r"\.[a-z]+$|/$", x) and not x.startswith(("templates/", "tools/"))]
    return found
prompts = {1: "stage-1-inventory.md", 2: "stage-2-target-model.md", 3: "stage-3-gap.md"}
setup = open(os.path.join(kit, "tools/agent/setup.md"), encoding="utf-8").read()
sre_table = setup.split("The SRE type (`--assessment sre`) works in `sre/`", 1)[1].split("\n\n", 2)[1]
for kind, lay in replay.LAYOUTS.items():
    def is_output(r, n):
        return any(replay.matches(r, x) for x in lay["confirmed_outputs"][n])
    for n, paths in lay["confirmed_outputs"].items():
        sec = output(kind, prompts[n])
        for p in paths:
            check(f"`{p}" in sec, f"{kind}: stage {n}'s output {p} is named under Output in {FOLDER[kind]}/{prompts[n]}")
        for p in named(sec):
            check(is_output(p, n), f"{kind}: {p}, named under Output in {FOLDER[kind]}/{prompts[n]}, is a confirmed output of stage {n}")
    sec4 = output(kind, "stage-4-findings.md")
    notes = f"{lay['type_folder']}/stage-4-notes.md".lstrip("/")
    check(f"`{notes}`" in sec4 and "`findings/F-NNN.md`" in sec4, f"{kind}: stage 4's report ({notes}) and findings are named under its Output")
    for p in named(sec4):
        work = any(replay.matches(p, x) for x in lay["stage_4_work"])
        check(work or p.startswith(lay["findings"]), f"{kind}: {p}, named under stage 4's Output, is stage 4's work or a finding")
    tf = f"{lay['type_folder']}/" if lay["type_folder"] else ""
    check("`progress/stage-N.md`" in open(os.path.join(kit, "tools/agent/rules/progress-log.md")).read()
          and any(replay.matches(f"{tf}progress/stage-4.md", x) for x in lay["stage_4_work"]),
          f"{kind}: the progress log's path is the rule's, in the type folder: {tf}progress/stage-N.md")
    check("reviews/stage-1-round-1.md" in open(os.path.join(kit, "templates/engagement-state.yml")).read()
          and any(replay.matches(f"{tf}reviews/stage-4-round-1.md", x) for x in lay["stage_4_work"]),
          f"{kind}: the review files' path is the state template's, beside the state file: {tf}reviews/stage-N-round-M.md")
    check(replay.STATES[kind] == "assessment/" + tf + "engagement-state.yml",
          f"{kind}: the default state file is the kit's, {replay.STATES[kind]}")
# The SRE paths are the kit's path table's (tools/agent/setup.md, "Artifact paths"), made by the stage
sre = replay.LAYOUTS["sre"]
rows = {m.group(1): m.group(2) for m in re.finditer(r"^\| `([^`]+)`[^|]*\| ([^|]+) \|", sre_table, re.M)}
for n, paths in sre["confirmed_outputs"].items():
    for p in paths:
        hit = [r for r in rows if replay.matches(r, p) or r == p]
        check(hit and all(str(n) in rows[r] for r in hit), f"sre: {p} is in the SRE path table, made by stage {n}: {[(r, rows[r]) for r in hit]}")
check("4" in rows.get("sre/stage-4-notes.md", "") and "sre/progress/stage-N.md" in rows,
      "sre: the stage 4 report and the progress logs are the SRE path table's")
check(any(r.startswith("sre/maturity.yml") for r in rows) and not any(replay.matches("sre/maturity.yml", x)
      for n in sre["confirmed_outputs"] for x in sre["confirmed_outputs"][n]),
      "sre: sre/maturity.yml, the person's and stage 5's, is not a stage 4 input")
init = open(os.path.join(kit, "tools/agent/init-engagement.sh")).read()
for kind, lay in replay.LAYOUTS.items():
    check(f'FACTS="{lay["facts"]}"' in init and f'DECISIONS="{replay.REGISTER}"' in init
          and "owner questions and findings stay shared in WORK" in init,
          f"{kind}: the registers' places are init-engagement.sh's defaults, shared by the types")
check(replay.STATE == "assessment/engagement-state.yml" and 'WORK="assessment"' in init, "the work folder is init's default")
check(sorted(replay.LAYOUTS) == sorted(replay.TYPES), "one table per assessment type: observability and sre")
sys.exit(bad)
PY

exit $fail
