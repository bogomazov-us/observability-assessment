#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/replay.py verify (story 2.3 of planning/replay), on the observability fixture and
# the combined engagement of story 5.5 (fixtures/replay), each snapshotted first. verify recomputes
# every hash from the store and compares the store with the type's manifest: a missing (RM10),
# changed (RM11) or extra (RM12) file refuses, under snapshot/ and reference/ and for the input
# attribution record. It works with the source repository absent, reads one type's manifest
# (--assessment) through read_manifest() (RM01 to RM06, the manifest checked whole), and in the
# combined engagement a file changed in one type's store folder refuses that type only. Before any
# stored file is opened: the retention check (RT), an incomplete publication (RM07), the leave's
# shared context for a combined manifest (RM08) and the containment of every stored path (RM09: a
# link, a folder or special file, an entry that cannot be checked, never taken for absent). A
# driver records every file opened and folder listed in the store, so a refusal that comes after
# a read is seen. No network.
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
# The driver: replay.main on a fixed day, with every file opened and every folder listed under
# STORE recorded (printed as `READ open|list PATH` on standard error), and the reads named in
# DENY_OPEN, DENY_LIST, DENY_SCANDIR and DENY_LSTAT failing with a permission error, which the
# reader raises itself whatever the privileges of the process. Every git command is recorded too
# (`GIT args`).
cat >"$T/drive.py" <<'PY'
import builtins, datetime, errno, os, subprocess, sys
sys.path.insert(0, sys.argv[1])
import replay
day, store = sys.argv[2], os.environ.get("STORE_WATCH", "\0")
seen = []
def watched(kind, p):
    if isinstance(p, int):
        return
    p = os.fsdecode(p)
    if p.startswith(store):
        seen.append(f"READ {kind} {p}")
def deny(var, p):
    if not isinstance(p, int) and os.environ.get(var) and os.fsdecode(p) == os.environ[var]:
        raise PermissionError(errno.EACCES, "Permission denied", os.fsdecode(p))
real = {"open": os.open, "listdir": os.listdir, "scandir": os.scandir, "lstat": os.lstat, "bopen": builtins.open}
def o_open(p, *a, **k):
    watched("open", p); deny("DENY_OPEN", p); return real["open"](p, *a, **k)
def o_listdir(p="."):
    watched("list", p); deny("DENY_LIST", p); return real["listdir"](p)
def o_scandir(p="."):
    watched("list", p); deny("DENY_SCANDIR", p); return real["scandir"](p)
def o_lstat(p, *a, **k):
    deny("DENY_LSTAT", p); return real["lstat"](p, *a, **k)
def b_open(p, *a, **k):
    watched("open", p); deny("DENY_OPEN", p); return real["bopen"](p, *a, **k)
os.open, os.listdir, os.scandir, os.lstat, builtins.open = o_open, o_listdir, o_scandir, o_lstat, b_open
real_run = subprocess.run
def g_run(args, *a, **k):
    print("GIT " + " ".join(map(str, args[3:] if args[:2] == ["git", "-C"] else args)), file=sys.stderr)
    return real_run(args, *a, **k)
subprocess.run = g_run
try:
    code = replay.main(sys.argv[3:], today=datetime.date.fromisoformat(day))
except SystemExit as e:
    code = e.code
for s in seen:
    print(s, file=sys.stderr)
sys.exit(code)
PY
# verify REPO TYPE [ARGS...]: verify on day 2027-07-15 (DAY overrides), watching the store STORE_WATCH
verify() {
  local repo="$1" type="$2"; shift 2
  run python3 "$T/drive.py" "$kit/tools" "${DAY:-2027-07-15}" verify --repo "$repo" --assessment "$type" "$@"
}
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
# unread: no stored file was opened; unlisted: no folder under the type's stage-4 folder was listed either
unread() { ! grep -q "^READ open " <<<"$out"; }
unlisted() { unread && ! grep -q "^READ list .*/stage-4" <<<"$out"; }
fp() { (cd "$1" && find . -print0 | sort -z | xargs -0 ls -ldn | awk '{print $1, $5, $NF}'; find . -type f -print0 | sort -z | xargs -0 shasum -a 256); }
record() {
  local repo="$1" ref="$2" store="$3"; shift 3
  { cat <<EOF
decision_ref: $ref
store: $store
environment: an isolated runner with no client credentials
model_provider: the provider approved in D-02
responsible: the engagement lead
data_categories: [evidence exports, the scan report, incident, paging, deploy and backup exports, findings, transcripts]
delete_by: 2027-10-31
withdrawn_ref: null
EOF
    printf '%s\n' "$@"; } >"$repo/replay/retention.yml"
}

# ---- the observability fixture, snapshotted ----
E="$T/eng"
run "$fx/build.sh" "$E"; [ $code -eq 0 ] || { ko "the fixture does not build: $out"; exit 1; }
mkdir -p "$E/replay" "$T/store"
ST="$(cd "$T/store" && pwd -P)"; ER="$(cd "$E" && pwd -P)"
export STORE_WATCH="$ST"
record "$E" D-14 "$ST"
snapshot "$E" observability input reference --supplied F-001,F-002
[ $code -eq 0 ] || { ko "the observability snapshot is not written: $out"; exit 1; }
M="$E/replay/manifest.yml" S4="$ST/stage-4" SN="$ST/stage-4/snapshot" RF="$ST/stage-4/reference"
cp -Rp "$ST" "$T/pristine-store"; cp "$M" "$T/pristine-manifest"
# pristine: the store and the manifest as the snapshot wrote them; nothing else in replay/
pristine() {
  chmod -R u+w "$ST"; rm -rf "$ST"; cp -Rp "$T/pristine-store" "$ST"; rm -f "$M"; cp "$T/pristine-manifest" "$M"
  find "$E/replay" -name '.manifest.*' -exec rm -rf {} +; record "$E" D-14 "$ST"
}
w() { chmod u+w "$(dirname "$1")"; [ ! -e "$1" ] || chmod u+w "$1"; }   # w FILE: make FILE and its folder writable

before="$(fp "$ST")"
verify "$E" observability
[ $code -eq 0 ] && grep -qF "verify holds: the observability snapshot in $S4 is the one replay/manifest.yml lists" <<<"$out" \
  && grep -qF "  snapshot: 13 files, each hash matches" <<<"$out" && grep -qF "  reference: 9 files, each hash matches" <<<"$out" \
  && [ "$before" = "$(fp "$ST")" ] \
  && ok "observability: the snapshot verifies, every hash from the store, and verify writes nothing" || ko "observability: verify: $out"
[ "$(grep -c "^READ open $SN/" <<<"$out")" -eq 13 ] && [ "$(grep -c "^READ open $RF/" <<<"$out")" -eq 9 ] \
  && ok "  each of the 22 stored files is opened and hashed" || ko "  files opened: $(grep -c '^READ open' <<<"$out")"

# ---- missing, changed, extra (the story's three cases) ----
F1=assessment/findings/F-001.md F5=assessment/findings/F-005.md
w "$SN/$F1"; rm "$SN/$F1"
verify "$E" observability
has RM10 "$SN/$F1: RM10 missing" && ok "a snapshot file missing from the store refuses (RM10), named" || ko "missing snapshot file: $out"
only RM10
pristine
w "$RF/$F5"; rm "$RF/$F5"
verify "$E" observability
has RM10 "$RF/$F5" && ok "a reference file missing refuses (RM10), named" || ko "missing reference file: $out"
only RM10
pristine
w "$SN/assessment/scan.md"; printf ' ' >>"$SN/assessment/scan.md"
verify "$E" observability
has RM11 "$SN/assessment/scan.md: RM11 changed: its SHA-256 is" && ok "a snapshot file changed by one byte refuses (RM11), named" || ko "changed: $out"
only RM11
pristine
w "$RF/$F5"; printf 'Verdict: confirmed\n' >>"$RF/$F5"
verify "$E" observability
has RM11 "$RF/$F5" && ok "a reference file changed refuses (RM11)" || ko "changed reference: $out"
only RM11
pristine
w "$SN/assessment/findings/F-099.md"; printf 'planted\n' >"$SN/assessment/findings/F-099.md"
verify "$E" observability
has RM12 "$SN/assessment/findings/F-099.md: RM12 the store holds a file the manifest does not list" \
  && ok "an extra file in the snapshot refuses (RM12)" || ko "extra: $out"
only RM12
pristine
w "$RF/.hidden"; printf 'x' >"$RF/.hidden"; mkdir "$RF/empty"
verify "$E" observability
has RM12 "$RF/.hidden" && has RM12 "$RF/empty: RM12 the store holds a folder" \
  && ok "an extra hidden file and an extra empty folder in the reference each refuse (RM12)" || ko "extra in reference: $out"
only RM12
pristine
w "$SN/$F1"; mv "$SN/$F1" "$SN/assessment/findings/f-001.md"
verify "$E" observability
has RM10 "$SN/$F1" && has RM12 "$SN/assessment/findings/f-001.md" \
  && ok "a file renamed in case only is missing and extra (RM10, RM12), never the same file" || ko "case rename: $out"
only RM10 RM12
pristine

# ---- the source repository absent ----
# A repository with the control metadata alone (the record, the register and the manifest), at a
# new path; the engagement repository is moved away, so no source path exists and none of the
# manifest's commits can be read. The driver records every git command verify runs.
N="$T/control"; mkdir -p "$N/replay"; git -C "$N" init -q
cp "$E/replay/retention.yml" "$M" "$N/replay/"; cp "$E/decisions.md" "$N/"
mv "$E" "$T/engagement-away"
verify "$N" observability
IC="$(python3 -c 'import sys, yaml; print(yaml.safe_load(open(sys.argv[1]))["input"]["commit"])' "$N/replay/manifest.yml")"
[ $code -eq 0 ] && grep -q "verify holds" <<<"$out" && [ ! -e "$E" ] && ! git -C "$N" cat-file -e "$IC" 2>/dev/null \
  && [ "$(grep '^GIT ' <<<"$out")" = "GIT rev-parse --show-toplevel" ] \
  && ok "verify works with the source repository absent: no source path, no commit of the manifest readable, git asked only for the root" \
  || ko "source absent: $out"
w "$SN/assessment/scan.md"; printf ' ' >>"$SN/assessment/scan.md"
verify "$N" observability
has RM11 "$SN/assessment/scan.md" && ok "  and a changed file still refuses there (RM11)" || ko "  source absent, changed: $out"
mv "$T/engagement-away" "$E"; pristine

# ---- an incomplete publication (RM07), before anything is read ----
w "$S4/.incomplete"; : >"$S4/.incomplete"
verify "$E" observability
has RM07 "its marker .incomplete is still in place" && unlisted && ok "the marker stage-4/.incomplete refuses (RM07), before any stored file is listed or opened" || ko "marker: $out"
only RM07
pristine
mkdir "$ST/.stage-4.x1y2.partial"
verify "$E" observability
has RM07 "$ST/.stage-4.x1y2.partial: RM07 a temporary file of an interrupted snapshot" && unlisted \
  && ok "a temporary .stage-4.*.partial in the store refuses (RM07)" || ko "store partial: $out"
only RM07
pristine
: >"$E/replay/.manifest.abc.partial"
verify "$E" observability
has RM07 "$ER/replay/.manifest.abc.partial" && unlisted && ok "a temporary .manifest.*.partial in replay/ refuses (RM07)" || ko "manifest partial: $out"
only RM07
pristine
mv "$S4" "$T/stage-4-away"
verify "$E" observability
has RM07 "$ER/replay/manifest.yml is there and $S4 is not" && ! grep -q "RM10" <<<"$out" && unlisted \
  && ok "the manifest without the store's stage-4 folder refuses as incomplete (RM07), not as files missing" || ko "half (manifest): $out"
only RM07
mv "$T/stage-4-away" "$S4"
rm "$M"
verify "$E" observability
has RM07 "$S4 is there and $ER/replay/manifest.yml is not" && has RM01 "the manifest cannot be read" && unlisted \
  && ok "the stage-4 folder without the manifest refuses (RM07, RM01)" || ko "half (folder): $out"
only RM01 RM07
pristine
DENY_LIST="$ST" verify "$E" observability
has RM09 "$ST cannot be listed (Permission denied): whether the snapshot was left incomplete cannot be checked" && unlisted \
  && ok "a store folder that cannot be listed for leftovers refuses (RM09), never taken for empty" || ko "leftover listing denied: $out"
only RM09
DENY_LSTAT="$S4/.incomplete" verify "$E" observability
has RM09 "whether its marker .incomplete is there cannot be checked" && unlisted \
  && ok "a marker whose presence cannot be checked refuses (RM09), never taken for absent" || ko "marker lstat denied: $out"
only RM09
DENY_LSTAT="$S4" verify "$E" observability
has RM09 "$S4: RM09 whether it is there cannot be checked" && unlisted \
  && ok "a stage-4 folder whose presence cannot be checked refuses (RM09)" || ko "folder lstat denied: $out"
only RM09

# ---- containment (RM09): checked before any stored file is opened ----
cp -Rp "$SN" "$T/snapshot-copy"; chmod -R u+w "$SN"; rm -rf "$SN"; ln -s "$T/snapshot-copy" "$SN"
verify "$E" observability
has RM09 "$SN is a symbolic link" && unread && ok "snapshot/ a symbolic link to an identical copy refuses (RM09); nothing opened" || ko "snapshot link: $out"
only RM09
pristine; chmod -R u+w "$T/snapshot-copy"; rm -rf "$T/snapshot-copy"
# The copy holds a marker: read through the link it would be RM07; the link refuses first.
cp -Rp "$S4" "$T/stage-4-copy"; chmod -R u+w "$S4"; rm -rf "$S4"; : >"$T/stage-4-copy/.incomplete"; ln -s "$T/stage-4-copy" "$S4"
verify "$E" observability
has RM09 "$S4 is a symbolic link" && unlisted && ok "the stage-4 folder a symbolic link refuses (RM09), before anything in it, its marker included, is read" || ko "stage-4 link: $out"
only RM09
rm "$S4"; chmod -R u+w "$T/stage-4-copy"; rm -rf "$T/stage-4-copy"; pristine
cp "$SN/$F1" "$T/F-001.copy"; w "$SN/$F1"; rm "$SN/$F1"; ln -s "$T/F-001.copy" "$SN/$F1"
verify "$E" observability
has RM09 "$SN/$F1: RM09 is a symbolic link, never followed" && ! grep -q "RM10" <<<"$out" && unread \
  && ok "a listed file replaced by a link to identical bytes refuses (RM09), not missing; no file is opened" || ko "file link: $out"
only RM09
pristine
w "$SN/$F1"; rm "$SN/$F1"; mkdir "$SN/$F1"
verify "$E" observability
has RM09 "$SN/$F1: RM09 is a folder, not the file the manifest lists" && unread && ok "a listed file that is a folder refuses (RM09)" || ko "file folder: $out"
only RM09
pristine
w "$SN/$F1"; rm "$SN/$F1"; mkfifo "$SN/$F1"
verify "$E" observability
has RM09 "$SN/$F1: RM09 is neither a folder nor a regular file" && unread && ok "a listed file that is a FIFO refuses (RM09), never opened" || ko "fifo: $out"
only RM09
pristine
w "$RF/assessment/findings/F-099.md"; ln -s /etc/hosts "$RF/assessment/findings/F-099.md"
verify "$E" observability
has RM09 "$RF/assessment/findings/F-099.md: RM09 is a symbolic link" && unread && ok "an extra link in the reference refuses (RM09); nothing is opened" || ko "extra link: $out"
only RM09
pristine
DENY_SCANDIR="$SN/assessment/findings" verify "$E" observability
has RM09 "$SN/assessment/findings: RM09 cannot be listed (Permission denied)" && ! grep -q "RM10" <<<"$out" && unread \
  && ok "a folder that cannot be listed refuses (RM09); its files are never taken for missing, nothing is opened" || ko "scandir denied: $out"
only RM09
DENY_SCANDIR="$SN" verify "$E" observability
has RM09 "$SN/.: RM09 cannot be listed" && ! grep -q "RM10" <<<"$out" && ok "  and the snapshot folder itself" || ko "  snapshot scandir denied: $out"
only RM09
DENY_LSTAT="$SN/$F1" verify "$E" observability
has RM09 "$SN/$F1: RM09 cannot be checked (Permission denied)" && ! grep -q "RM10" <<<"$out" && unread \
  && ok "a stored entry that cannot be checked refuses (RM09), never taken for missing; nothing is opened" || ko "entry lstat denied: $out"
only RM09
DENY_OPEN="$SN/$F1" verify "$E" observability
has RM09 "$SN/$F1: RM09 cannot be opened (Permission denied)" && ok "a stored file that cannot be opened refuses (RM09), never passed or missing" || ko "open denied: $out"
only RM09
# The file opened must be the one the walk checked (device and inode).
run python3 - "$kit/tools" "$E" <<'PY'
import datetime, os, sys
sys.path.insert(0, sys.argv[1])
import replay
walk = replay.walk_store
def swapped(base):
    files, folders, problems = walk(base)
    k = sorted(files)[0]
    files[k] = (files[k][0], files[k][1] + 1)
    return files, folders, problems
replay.walk_store = swapped
sys.exit(replay.main(["verify", "--repo", sys.argv[2]], today=datetime.date(2027, 7, 15)))
PY
has RM09 "is not the regular file the check found there" && ok "a file that is not the one the walk checked (another inode) refuses (RM09)" || ko "inode: $out"
only RM09
# A listed file swapped for a link to identical bytes after the walk, the walk's record made to
# match the link's target: the file is opened without following a link, so it still refuses.
cp "$SN/$F1" "$T/F-001.swap"
run python3 - "$kit/tools" "$E" "$SN/$F1" "$T/F-001.swap" <<'PY'
import datetime, os, sys
sys.path.insert(0, sys.argv[1])
import replay
walk, target, copy = replay.walk_store, sys.argv[3], sys.argv[4]
def swapped(base):
    files, folders, problems = walk(base)
    if target.startswith(base + "/"):
        os.chmod(os.path.dirname(target), 0o700)
        os.unlink(target)
        os.symlink(copy, target)
        st = os.stat(copy)
        files[os.path.relpath(target, base)] = (st.st_dev, st.st_ino)
    return files, folders, problems
replay.walk_store = swapped
sys.exit(replay.main(["verify", "--repo", sys.argv[2]], today=datetime.date(2027, 7, 15)))
PY
has RM09 "$SN/$F1: RM09 cannot be opened" && ok "a file swapped for a link after the walk is never read through it (RM09)" || ko "swap: $out"
only RM09
pristine; rm -f "$T/F-001.swap"
DENY_LSTAT="$ST" verify "$E" observability
has RM09 "the store cannot be checked (Permission denied)" && unlisted && ok "a store that cannot be checked refuses (RM09)" || ko "store lstat denied: $out"
only RM09

# ---- the manifest (RM01 to RM06), through read_manifest() ----
python3 - "$M" <<'PY'
import sys, yaml
p = sys.argv[1]; m = yaml.safe_load(open(p)); m["manifest"] = 1
open(p, "w").write(yaml.safe_dump(m, sort_keys=False))
PY
verify "$E" observability
has RM02 "the manifest is version 1, not 2" && grep -qF "snapshot again" <<<"$out" && unlisted \
  && ok "a version 1 manifest refuses in verify (RM02), before the store is read" || ko "version 1: $out"
only RM02
pristine
rm "$M"; ln -s "$T/pristine-manifest" "$M"
verify "$E" observability
has RM01 "the manifest is not a regular file" && unlisted && ok "a manifest that is a symbolic link refuses (RM01)" || ko "manifest link: $out"
pristine

# The RM06 battery: each change to the manifest refuses before the store is read. The schema
# column says whether the JSON schema refuses it as well (the form), or the change breaks only an
# invariant the schema cannot state; the pristine manifests validate against it.
cat >"$T/battery.py" <<'PY'
import copy, datetime, os, subprocess, sys
import yaml
kit, drive, repo, typ, manifest, store, cases_file = sys.argv[1:8]
sys.path.insert(0, os.path.join(kit, "tools"))
try:
    from jsonschema import Draft7Validator
    schema = Draft7Validator(yaml.safe_load(open(os.path.join(kit, "schemas/replay-manifest.schema.yml"))))
except ImportError:
    schema = None
    print("- skipped: the schema verdicts of the RM06 battery: jsonschema not installed")
keep = open(manifest).read()
base = yaml.safe_load(keep)
bad = 0
def check(cond, msg):
    global bad
    print(("✓ " if cond else "✗ ") + msg)
    bad |= not cond
if schema is not None:
    check(not list(schema.iter_errors(base)), f"{typ}: the pristine manifest validates against the schema")
ns = {}
exec(open(cases_file).read(), ns)
for name, rules, form, change in ns["CASES"]:
    m = copy.deepcopy(base)
    sn, rf, inp = m["snapshot"]["files"], m["reference_findings"]["files"], m["input"]
    finding = next(f for f in sn if "id" in f)
    plain = next(f for f in sn if "id" not in f)
    try:
        exec(change, {"m": m, "sn": sn, "rf": rf, "inp": inp, "finding": finding, "plain": plain, "copy": copy,
                      "datetime": datetime})
        with open(manifest, "w") as f:
            f.write(yaml.safe_dump(m, sort_keys=False, allow_unicode=True))
        r = subprocess.run([sys.executable, drive, os.path.join(kit, "tools"), "2027-07-15", "verify", "--repo", repo,
                            "--assessment", typ], capture_output=True, text=True,
                           env=dict(os.environ, STORE_WATCH=store))
        got = sorted({l.split(": ")[1].split(" ")[0] for l in r.stderr.splitlines() if ": RM" in l})
        # no stored file opened, and nothing under the type's stage-4 folder listed
        read = [l for l in r.stderr.splitlines() if l.startswith("READ open") or
                (l.startswith("READ list") and "/stage-4" in l)]
        ok_ = r.returncode == 1 and got == sorted(rules) and not read
        verdict = ""
        if schema is not None:
            errs = list(schema.iter_errors(yaml.safe_load(yaml.safe_dump(m))))
            ok_ = ok_ and (bool(errs) == form)
            verdict = "; the schema refuses it too" if form else "; an invariant beyond the schema"
        check(ok_, f"{typ}: {name}: {', '.join(rules)}, before the store is read{verdict}"
                   + ("" if ok_ else f" [got {got}, exit {r.returncode}, read {read[:2]}, {r.stderr[-600:]}]"))
    finally:
        open(manifest, "w").write(keep)
sys.exit(bad)
PY
cat >"$T/cases-obs.py" <<'PY'
other = "assessment/findings/F-003.md"
CASES = [
    ("a field the form does not have", ["RM06"], True, 'm["content"] = "the scan report"'),
    ("a required field missing (written_on)", ["RM06"], True, 'del m["written_on"]'),
    ("the version 2.0, not the integer 2", ["RM02"], False, 'm["manifest"] = 2.0'),
    ("the version as text", ["RM02"], True, 'm["manifest"] = "2"'),
    ("stage as text", ["RM06"], True, 'm["stage"] = "4"'),
    ("stage 4.0", ["RM06"], False, 'm["stage"] = 4.0'),
    ("written_on a date YAML reads unquoted", ["RM06"], True, 'm["written_on"] = datetime.date(2027, 7, 15)'),
    ("decision_ref blank", ["RM06"], True, 'm["decision_ref"] = " "'),
    ("combined.input the text false", ["RM06"], True, 'm["combined"]["input"] = "false"'),
    ("combined.input 0, not false", ["RM06"], True, 'm["combined"]["input"] = 0'),
    ("combined not a mapping", ["RM06"], True, 'm["combined"] = False'),
    ("a sha256 in uppercase hex", ["RM06"], True, 'sn[0]["sha256"] = sn[0]["sha256"].upper()'),
    ("a sha256 of 63 characters", ["RM06"], True, 'sn[0]["sha256"] = sn[0]["sha256"][:63]'),
    ("an abbreviated commit", ["RM06"], True, 'sn[0]["commit"] = sn[0]["commit"][:12]'),
    ("a snapshot file read at the reference commit", ["RM06"], False, 'sn[0]["commit"] = m["reference"]["commit"]'),
    ("a reference file read at the input commit", ["RM06"], False, 'rf[0]["commit"] = inp["commit"]'),
    ("the input and the reference the same commit", ["RM06"], False,
     'm["reference"]["commit"] = inp["commit"]\nfor f in rf: f["commit"] = inp["commit"]'),
    ("a path listed twice in the snapshot", ["RM06"], False, 'sn.append(dict(sn[0]))'),
    ("a path both stored and left out", ["RM06"], False, 'm["left_out"].append({"path": plain["path"], "class": "not_an_input"})'),
    ("two stored paths that differ only in case", ["RM06"], False,
     'sn.append(dict(plain, path=plain["path"].upper()))'),
    ("a path with a .. component", ["RM06"], True, 'plain["path"] = "../outside/" + plain["path"]'),
    ("an absolute path", ["RM06"], True, 'plain["path"] = "/etc/hosts"'),
    ("a path into .git", ["RM06"], True, 'plain["path"] = ".git/config"'),
    ("a path with a backslash", ["RM06"], True, 'plain["path"] = "assessment\\\\scan.md"'),
    ("a class the form does not have", ["RM06"], True, 'plain["class"] = "secret"'),
    ("an entry with a field the form does not have", ["RM06"], True, 'plain["content"] = "x"'),
    ("an entry that is not a mapping", ["RM06"], True, 'sn.append(plain["path"])'),
    ("snapshot.files a mapping", ["RM06"], True, 'm["snapshot"]["files"] = {"a": 1}'),
    ("an entry that is not a finding with an id", ["RM06"], False, 'plain["id"] = "F-090"'),
    ("a finding listed twice at the input, under two paths", ["RM06"], False,
     'sn.append(dict(finding, path="assessment/findings-old/" + finding["path"].rsplit("/", 1)[1]))'),
    ("an abbreviated creation commit", ["RM06"], True, 'finding["creation_commit"] = finding["creation_commit"][:12]'),
    ("a supplied flag 1, not true", ["RM06"], True, 'rf[0]["supplied"] = 1'),
    ("unresolved a mapping", ["RM06"], True, 'inp["unresolved"] = {}'),
    ("state an unsafe path", ["RM06"], True, 'm["state"] = "../engagement-state.yml"'),
    ("input.reason blank", ["RM06"], True, 'inp["reason"] = ""'),
    ("no reference file and an abbreviated reference commit", ["RM06"], True,
     'm["reference_findings"]["files"] = []\nm["reference"]["commit"] = m["reference"]["commit"][:12]'),
    ("an entry with no sha256", ["RM06"], True, 'del plain["sha256"]'),
    ("a finding with no creation commit", ["RM06"], False, 'del finding["creation_commit"]'),
    ("a finding whose id is not its file's name", ["RM06"], False, 'finding["id"] = "F-077"'),
    ("supplied that is not the supplied_finding ids", ["RM06"], False, 'inp["supplied"] = ["F-002"]'),
    ("a reference finding's supplied flag flipped", ["RM06"], False, 'rf[0]["supplied"] = not rf[0]["supplied"]'),
    ("a supplied flag as text", ["RM06"], True, 'rf[0]["supplied"] = "true"'),
    ("supplied_by not one of the form's", ["RM06"], True, 'inp["supplied_by"] = "declared"'),
    ("an id listed twice in supplied", ["RM06"], True, 'inp["supplied"].append(inp["supplied"][0])'),
    ("checks empty", ["RM06"], True, 'm["checks"] = []'),
    ("a check of another rule family", ["RM06"], True, 'm["checks"][0]["rule"] = "RX01"'),
    ("a context finding in a manifest that is not combined", ["RM06"], False,
     'finding["class"] = "context_finding"\ninp["context"] = [finding["id"]]\ninp["supplied"] = [i for i in inp["supplied"] if i != finding["id"]]\n'
     'for f in rf:\n    f["supplied"] = f["id"] in inp["supplied"]'),
    ("a provenance sre in a manifest that is not combined", ["RM06"], False, 'rf[0]["provenance"] = "sre"'),
    ("an other_type file left out of a manifest that is not combined", ["RM06"], False,
     'm["left_out"].append({"path": "assessment/sre/engagement-state.yml", "class": "other_type"})'),
    ("an entry attribution with no row", ["RM06"], False, 'finding["attribution"] = {"record": "input", "type": "observability"}'),
    ("the input attribution naming the SRE type's record", ["RM05"], False,
     'inp["attribution"] = {"file": "sre/attribution-input.yml", "sha256": "a" * 64, "rows": []}'),
    ("an input attribution row with a date YAML reads unquoted", ["RM06"], True,
     'inp["attribution"] = {"file": "attribution-input.yml", "sha256": "a" * 64, "rows": [{"id": "F-001", '
     '"creation_commit": inp["commit"], "type": "observability", "reason": "r", "actor": "a", "date": datetime.date(2027, 7, 2)}]}'),
    ("no input attribution", ["RM06"], True, 'del inp["attribution"]'),
    ("input attribution rows a mapping, no entry attributed", ["RM06"], True,
     'inp["attribution"] = {"file": "attribution-input.yml", "sha256": "a" * 64, "rows": {}}'),
    ("an input attribution row with an abbreviated commit, no entry attributed", ["RM06"], True,
     'inp["attribution"] = {"file": "attribution-input.yml", "sha256": "a" * 64, "rows": [{"id": "F-001", '
     '"creation_commit": inp["commit"][:12], "type": "observability", "reason": "r", "actor": "a", "date": "2027-07-02"}]}'),
    ("two input attribution rows for one finding, no entry attributed", ["RM06"], False,
     'row = {"id": "F-001", "creation_commit": inp["commit"], "type": "observability", "reason": "r", "actor": "a", '
     '"date": "2027-07-02"}\ninp["attribution"] = {"file": "attribution-input.yml", "sha256": "a" * 64, "rows": [row, dict(row)]}'),
    ("a store folder not the type's", ["RM05"], False, 'm["snapshot"]["folder"] = "sre/stage-4/snapshot"'),
]
PY
python3 "$T/battery.py" "$kit" "$T/drive.py" "$E" observability "$M" "$ST" "$T/cases-obs.py" || fail=1
pristine

# ---- retention first ----
w "$SN/$F1"; rm "$SN/$F1"; : >"$S4/.incomplete"
DAY=2027-11-01 verify "$E" observability
has RT09 "" && unlisted && ok "past delete_by, verify refuses with RT09 alone, before the store or the manifest is looked at" || ko "RT09: $out"
only RT09
pristine
record "$E" D-14 "$ST" "assessments: [sre]"
verify "$E" observability
has RT15 "the leave does not cover observability" && unlisted && ok "a leave that does not list the type refuses (RT15) first" || ko "RT15: $out"
only RT15
pristine
run python3 "$T/drive.py" "$kit/tools" 2027-07-15 verify --repo "$E" --assessment both
[ $code -eq 2 ] && ok "an unknown --assessment is a usage error (exit 2)" || ko "usage: $code $out"

# ---- snapshot: a leftover listing that cannot be read is never taken for none (RS18) ----
mv "$M" "$T/m-away"; chmod -R u+w "$S4"; mv "$S4" "$T/s4-away"
run env DENY_LIST="$ST" python3 "$T/drive.py" "$kit/tools" 2027-07-15 snapshot --repo "$E" --input-commit input \
  --reference-commit reference --reason-input "the last commit before stage 4 began drafting" \
  --reason-reference "the confirmation that closed that run" --supplied F-001,F-002
has RS18 "$ST cannot be listed (Permission denied): whether an earlier snapshot was left incomplete cannot be checked" \
  && [ ! -e "$S4" ] && [ ! -e "$M" ] && ok "snapshot: a store that cannot be listed for leftovers refuses (RS18) and writes nothing" || ko "snapshot RS18: $out"
only RS18
mv "$T/m-away" "$M"; mv "$T/s4-away" "$S4"; pristine

# ---- the combined engagement: one manifest at a time, the type's ----
C="$T/combined"
run "$fx/build.sh" --engagement combined "$C"; [ $code -eq 0 ] || { ko "the combined fixture does not build: $out"; exit 1; }
mkdir -p "$C/replay" "$T/store-combined/sre"
CS="$(cd "$T/store-combined" && pwd -P)"; CR="$(cd "$C" && pwd -P)"
export STORE_WATCH="$CS"
record "$C" D-22 "$CS" "assessments: [observability, sre]"
python3 - "$fx/combined/attribution-input.yml" "$C" >"$CS/sre/attribution-input.yml" <<'PY'
import subprocess, sys
import yaml
doc = yaml.safe_load(open(sys.argv[1]))
for r in doc["rows"]:
    r["creation_commit"] = subprocess.run(["git", "-C", sys.argv[2], "rev-parse", f"{r['creation_commit']}^{{commit}}"],
                                          capture_output=True, text=True, check=True).stdout.strip()
sys.stdout.write(yaml.safe_dump(doc, sort_keys=False))
PY
snapshot "$C" observability input reference --supplied F-001,F-002
[ $code -eq 0 ] || { ko "combined: the observability snapshot is not written: $out"; exit 1; }
snapshot "$C" sre sre-input sre-reference
[ $code -eq 0 ] || { ko "combined: the SRE snapshot is not written: $out"; exit 1; }
CM="$C/replay/manifest.yml" CSM="$C/replay/sre/manifest.yml" SS="$CS/sre/stage-4"
cp -Rp "$CS" "$T/pristine-combined"; cp "$CM" "$T/pristine-cm"; cp "$CSM" "$T/pristine-csm"
cpristine() {
  chmod -R u+w "$CS"; rm -rf "$CS"; cp -Rp "$T/pristine-combined" "$CS"; cp "$T/pristine-cm" "$CM"; cp "$T/pristine-csm" "$CSM"
  record "$C" D-22 "$CS" "assessments: [observability, sre]"
}
verify "$C" observability
a=$code; o="$out"
verify "$C" sre
[ $a -eq 0 ] && [ $code -eq 0 ] && grep -qF "  snapshot: 24 files, each hash matches" <<<"$out" \
  && grep -qF "  input attribution record: sre/attribution-input.yml, its hash matches" <<<"$out" \
  && ! grep -q "^READ open $CS/stage-4" <<<"$out" && ! grep -q "^READ open $SS" <<<"$o" \
  && ok "combined: each type verifies from its own manifest and store folder, and reads nothing of the other's" \
  || ko "combined: verify both: $o / $out"

CF="$SS/snapshot/assessment/findings/F-003.md"
w "$CF"; printf ' ' >>"$CF"
verify "$C" sre
has RM11 "$CF" && ok "combined: a context finding changed in the SRE store folder refuses the SRE type (RM11)" || ko "combined: sre changed: $out"
only RM11
verify "$C" observability
[ $code -eq 0 ] && ok "  and the observability type still verifies: a change in one type's folder refuses that type only" || ko "  observability after SRE change: $out"
cpristine
w "$CS/stage-4/reference/assessment/findings/F-005.md"; rm "$CS/stage-4/reference/assessment/findings/F-005.md"
verify "$C" observability
has RM10 "$CS/stage-4/reference/assessment/findings/F-005.md" && ok "combined: a file missing from the observability folder refuses the observability type (RM10)" || ko "combined: obs missing: $out"
verify "$C" sre
[ $code -eq 0 ] && ok "  and the SRE type still verifies" || ko "  sre after observability change: $out"
cpristine
w "$SS/reference/assessment/findings/F-021.md"; printf 'x' >"$SS/reference/assessment/findings/F-021.md"
verify "$C" sre
has RM12 "$SS/reference/assessment/findings/F-021.md" && ok "combined: an extra file in the SRE reference refuses the SRE type (RM12)" || ko "combined: sre extra: $out"
verify "$C" observability
[ $code -eq 0 ] && ok "  and not the observability type" || ko "  obs after sre extra: $out"
cpristine

# The input attribution record, beside the type's stage-4 folder, is verified like a stored file.
AI="$CS/sre/attribution-input.yml"
w "$AI"; printf '# edited\n' >>"$AI"
verify "$C" sre
has RM11 "$AI: RM11 changed" && ok "combined: the input attribution record changed after the snapshot refuses (RM11)" || ko "combined: record changed: $out"
only RM11
cpristine
w "$AI"; rm "$AI"
verify "$C" sre
has RM10 "$AI: RM10 missing" && ok "combined: the input attribution record missing refuses (RM10)" || ko "combined: record missing: $out"
only RM10
cpristine
cp "$AI" "$T/ai-copy"; w "$AI"; rm "$AI"; ln -s "$T/ai-copy" "$AI"
verify "$C" sre
has RM09 "$AI: RM09 the input attribution record is not a regular file" && unread \
  && ok "combined: the input attribution record a symbolic link refuses (RM09); nothing is opened" || ko "combined: record link: $out"
only RM09
cpristine
DENY_LSTAT="$AI" verify "$C" sre
has RM09 "$AI: RM09 cannot be checked (Permission denied)" && unread \
  && ok "combined: an input attribution record whose presence cannot be checked refuses (RM09), never taken for missing" || ko "combined: record lstat denied: $out"
only RM09
mv "$CS/sre" "$T/sre-away"; ln -s "$T/sre-away" "$CS/sre"
verify "$C" sre
has RM09 "$CS/sre is a symbolic link" && unlisted && ! grep -q "^READ list $CS/sre" <<<"$out" && ok "combined: STORE/sre a symbolic link refuses (RM09) before anything in it is listed or opened" || ko "combined: sre link: $out"
only RM09
rm "$CS/sre"; mv "$T/sre-away" "$CS/sre"; cpristine
# STORE/sre a link to a folder without the stage-4 folder: never listed through the link for leftovers.
mkdir "$T/sre-elsewhere"; cp "$AI" "$T/sre-elsewhere/"; chmod -R u+w "$CS/sre"; rm -rf "$CS/sre"; ln -s "$T/sre-elsewhere" "$CS/sre"
verify "$C" sre
has RM09 "$CS/sre is a symbolic link" && ! grep -q "^READ list $CS/sre" <<<"$out" \
  && ok "combined: STORE/sre a link with no stage-4 folder behind it refuses (RM09), never listed through the link" || ko "combined: sre link, no stage-4: $out"
only RM09
rm "$CS/sre"; rm -rf "$T/sre-elsewhere"; cpristine

# The leave must cover shared context to read the other type's findings the snapshot holds (RM08).
record "$C" D-22 "$CS" "assessments: [sre]"
verify "$C" sre
has RM08 "the manifest is combined (input, reference)" && unlisted \
  && ok "combined: assessments [sre] without cross_type_context refuses the SRE verify (RM08), before the store is read" || ko "combined: RM08: $out"
only RM08
record "$C" D-22 "$CS" "assessments: [sre]" "cross_type_context: true"
verify "$C" sre
[ $code -eq 0 ] && ok "  and with cross_type_context: true it verifies" || ko "  with cross_type_context: $out"
cpristine

# A manifest read with the other type refuses (RM03 to RM05).
mv "$CSM" "$T/csm-away"; cp "$CM" "$CSM"
verify "$C" sre
has RM03 "the manifest's assessment is 'observability', not sre" && has RM04 "replay/sre/manifest.yml is sre's manifest" && unlisted \
  && ok "combined: the observability manifest at the SRE manifest's place refuses an SRE verify (RM03, RM04, RM05)" || ko "combined: other type: $out"
only RM03 RM04 RM05
cp "$T/csm-away" "$CM"; mv "$T/csm-away" "$CSM"
verify "$C" observability
has RM03 "the manifest's assessment is 'sre', not observability" && unlisted \
  && ok "combined: the SRE manifest at the observability manifest's place refuses an observability verify (RM03, RM04, RM05)" || ko "combined: other type 2: $out"
only RM03 RM04 RM05
cpristine

cat >"$T/cases-sre.py" <<'PY'
CASES = [
    ("the combined flags set false", ["RM06"], False, 'm["combined"] = {"input": False, "reference": False}'),
    ("a combined input supplied by declaration", ["RM06"], False, 'inp["supplied_by"] = "declaration"'),
    ("a combined input finding with provenance single", ["RM06"], False, 'finding["provenance"] = "single"'),
    ("an entry's attribution that is not its row's type", ["RM06"], False,
     'f1 = next(f for f in sn if f.get("id") == "F-001")\nf1["attribution"] = {"record": "input", "type": "sre"}'),
    ("an attribution of another record", ["RM06"], True,
     'f1 = next(f for f in sn if f.get("id") == "F-001")\nf1["attribution"] = {"record": "reference", "type": "observability"}'),
    ("the input attribution naming the observability record", ["RM05"], False, 'inp["attribution"]["file"] = "attribution-input.yml"'),
    ("an input attribution row with an abbreviated commit", ["RM06"], True,
     'r = inp["attribution"]["rows"][0]\nr["creation_commit"] = r["creation_commit"][:12]'),
    ("two input attribution rows for one finding", ["RM06"], False, 'inp["attribution"]["rows"].append(dict(inp["attribution"]["rows"][0]))'),
    ("an input attribution row with a field it does not have", ["RM06"], True, 'inp["attribution"]["rows"][0]["note"] = "x"'),
    ("context that is not the context_finding ids", ["RM06"], False, 'inp["context"] = inp["context"][1:]'),
    ("a left-out finding id that is not F-NNN", ["RM06"], True,
     'lo = m["reference_findings"]["left_out"][2]\nlo["id"] = "X-003"\nlo["path"] = "assessment/findings/X-003.md"'),
    ("a left-out finding whose id is not its file's name", ["RM06"], False, 'm["reference_findings"]["left_out"][2]["id"] = "F-098"'),
    ("a provenance the form does not have", ["RM06"], True, 'm["reference_findings"]["left_out"][2]["provenance"] = "both"'),
    ("an entry attribution with a field it does not have", ["RM06"], True,
     'f1 = next(f for f in sn if f.get("id") == "F-001")\nf1["attribution"]["note"] = "x"'),
    ("an input attribution sha256 in uppercase", ["RM06"], True, 'inp["attribution"]["sha256"] = inp["attribution"]["sha256"].upper()'),
    ("input attribution rows a mapping", ["RM06"], True, 'inp["attribution"]["rows"] = {}'),
]
PY
python3 "$T/battery.py" "$kit" "$T/drive.py" "$C" sre "$CSM" "$CS" "$T/cases-sre.py" || fail=1
cpristine

exit $fail
