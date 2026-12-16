#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/replay.py eligibility, prepare and group (story 2.4 of planning/replay), on the
# observability, SRE and combined engagements of stories 5.4 and 5.5 (fixtures/replay), each
# snapshotted first, whose ground truth (reference.yml, sre/reference.yml, combined/reference.yml
# and the combined reference attribution record) fills the sheets a person would fill.
# `eligibility` writes the type's sheet from its reference in the store, and in a combined
# engagement the reference attribution record; `prepare` refuses until the sheet covers every
# reference finding once and no other id (RM13 to RM15) and the record holds row by row (RM16, the
# input record's checks) and agrees with the other type's frozen records (RM17), then freezes both
# hashes in the manifest at its first run; `group` refuses before the freeze (RM19) and when either
# file changed since (RM18). Every command runs the retention check for its type and verify_store()
# first, and works from the store with the source repository absent. A driver keeps five logs apart
# (CONTROL, a file opened in the engagement repository; in the store STAT, LIST and CONTENT, as in
# test_replay_verify.sh; WRITE, a file created or renamed into place in either), so a refusal that
# comes after a read or a write is seen. No network.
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
# The driver of test_replay_verify.sh (its comment says what each log and DENY_ variable does), with
# a fifth log: `WRITE PATH`, a file created (O_CREAT) or renamed into place in the store or the
# repository; DENY_WRITE and DENY_RENAME make that fail with a permission error.
cat >"$T/drive.py" <<'PY'
import builtins, datetime, errno, os, stat, subprocess, sys
sys.path.insert(0, sys.argv[1])
import replay
day = sys.argv[2]
def canon(v):
    return os.path.realpath(v) if v else "\0"
store, repo = canon(os.environ.get("STORE_WATCH")), canon(os.environ.get("REPO_WATCH"))
seen = []
def fdpath(fd):
    try:
        return os.readlink(f"/proc/self/fd/{fd}")
    except OSError:
        import fcntl
        return os.fsdecode(fcntl.fcntl(fd, fcntl.F_GETPATH, bytes(1024)).rstrip(b"\0"))
def full(p, dir_fd=None):
    if isinstance(p, int):
        return fdpath(p)
    p = os.fsdecode(p)
    return os.path.join(fdpath(dir_fd), p) if dir_fd is not None and not os.path.isabs(p) else p
def under(p, top):
    return p == top or p.startswith(top + "/")
def deny(var, p):
    if os.environ.get(var) and p == os.environ[var]:
        raise PermissionError(errno.EACCES, "Permission denied", p)
swap = (os.environ["SWAP"].split("|") + ["1", "open"])[:4] if os.environ.get("SWAP") else None
if swap and len(os.environ["SWAP"].split("|")) == 3:
    swap[3] = "open"
opens = {}
real = {"open": os.open, "listdir": os.listdir, "scandir": os.scandir, "lstat": os.lstat, "stat": os.stat,
        "bopen": builtins.open}
def relink(a, b):  # b a new folder holding hard links to a's files, folder by folder
    os.mkdir(b, 0o700)
    for n in real["listdir"](a):
        if stat.S_ISDIR(real["lstat"](os.path.join(a, n)).st_mode):
            relink(os.path.join(a, n), os.path.join(b, n))
        else:
            os.link(os.path.join(a, n), os.path.join(b, n))
def swapped(p, when="open"):
    global swap
    key = (when, p)
    opens[key] = opens.get(key, 0) + 1
    if swap and p == swap[0] and swap[3].startswith(when) and opens[key] == int(swap[2]):
        target, gone, swap = swap[1], swap[3].endswith("-gone"), None
        os.rename(target, target + ".swapped")
        if gone:
            return
        if stat.S_ISDIR(real["lstat"](target + ".swapped").st_mode):
            relink(target + ".swapped", target)
        else:
            with real["bopen"](target + ".swapped", "rb") as f, real["bopen"](target, "xb") as g:
                g.write(f.read())
def opened(p, folder):
    swapped(p)
    if under(p, store):
        seen.append(f"{'STAT' if folder else 'CONTENT'} {p}")
    elif under(p, repo):
        seen.append(f"CONTROL open {p}")
def o_open(p, flags, *a, dir_fd=None, **k):
    f = full(p, dir_fd)
    if flags & os.O_CREAT:
        if under(f, store) or under(f, repo):
            seen.append(f"WRITE {f}")
        deny("DENY_WRITE", f)
        return real["open"](p, flags, *a, dir_fd=dir_fd, **k)
    opened(f, bool(flags & getattr(os, "O_DIRECTORY", 0)))
    deny("DENY_OPEN", f)
    return real["open"](p, flags, *a, dir_fd=dir_fd, **k)
real["rename"] = os.rename
def o_rename(a_, b_, *, src_dir_fd=None, dst_dir_fd=None):
    f = full(b_, dst_dir_fd)
    if under(f, store) or under(f, repo):
        seen.append(f"WRITE {f}")
    deny("DENY_RENAME", f)
    return real["rename"](a_, b_, src_dir_fd=src_dir_fd, dst_dir_fd=dst_dir_fd)
os.rename = o_rename
def b_open(p, *a, **k):
    f = full(p)
    opened(f, False)
    deny("DENY_OPEN", f)
    return real["bopen"](p, *a, **k)
def o_listdir(p="."):
    f = full(p)
    if under(f, store):
        seen.append(f"LIST {f}")
    deny("DENY_LIST", f)
    return real["listdir"](p)
def o_scandir(p="."):
    f = full(p)
    if under(f, store):
        seen.append(f"LIST {f}")
    deny("DENY_SCANDIR", f)
    return real["scandir"](p)
def o_lstat(p, *a, dir_fd=None, **k):
    f = full(p, dir_fd)
    if under(f, store):
        seen.append(f"STAT {f}")
    deny("DENY_LSTAT", f)
    return real["lstat"](p, *a, dir_fd=dir_fd, **k)
def o_stat(p, *a, dir_fd=None, follow_symlinks=True, **k):
    if not isinstance(p, int):
        f = full(p, dir_fd)
        if under(f, store):
            seen.append(f"STAT {f}")
        if not follow_symlinks:
            deny("DENY_LSTAT", f)
        got = real["stat"](p, *a, dir_fd=dir_fd, follow_symlinks=follow_symlinks, **k)
        swapped(f, "stat")
        return got
    return real["stat"](p, *a, dir_fd=dir_fd, follow_symlinks=follow_symlinks, **k)
real["fstat"] = os.fstat
def o_fstat(fd):
    deny("DENY_FSTAT", fdpath(fd))
    return real["fstat"](fd)
os.open, os.listdir, os.scandir, os.lstat, os.stat, builtins.open = o_open, o_listdir, o_scandir, o_lstat, o_stat, b_open
os.fstat = o_fstat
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
# cmd COMMAND REPO TYPE [ARGS...]: eligibility, prepare, group or verify on day DAY (default 2027-07-16)
cmd() {
  local c="$1" repo="$2" type="$3"; shift 3
  run python3 "$T/drive.py" "$kit/tools" "${DAY:-2027-07-16}" "$c" --repo "$repo" --assessment "$type" "$@"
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
# unwritten: nothing created or renamed in the store or the repository; untouched: nothing in the
# store checked, listed or opened; unmanifested: no manifest opened; sheetless: neither the sheet
# nor the reference attribution record opened for its content
unwritten() { ! grep -q "^WRITE " <<<"$out"; }
untouched() { ! grep -qE "^((STAT|LIST|CONTENT) $STORE_WATCH/|LIST $STORE_WATCH$)" <<<"$out"; }
unmanifested() { ! grep -qE "^CONTROL open .*/replay/(sre/)?manifest\.yml$" <<<"$out"; }
sheetless() { ! grep -qE "^CONTENT .*/stage-4/(eligibility|attribution)\.yml$" <<<"$out"; }
fp() { (cd "$1" && find . -type f -print0 | sort -z | xargs -0 shasum -a 256); }
w() { chmod u+w "$(dirname "$1")"; [ ! -e "$1" ] || chmod u+w "$1"; }
record() {
  local repo="$1" ref="$2" store="$3"; shift 3
  { cat <<REC
decision_ref: $ref
store: $store
environment: an isolated runner with no client credentials
model_provider: the provider approved in D-02
responsible: the engagement lead
data_categories: [evidence exports, the scan report, incident, paging, deploy and backup exports, findings, transcripts]
delete_by: 2027-10-31
withdrawn_ref: null
REC
    printf '%s\n' "$@"; } >"$repo/replay/retention.yml"
}
# frozen_in MANIFEST: the manifest has a freeze
frozen_in() { python3 -c 'import sys, yaml; sys.exit(0 if "frozen" in yaml.safe_load(open(sys.argv[1])) else 1)' "$1"; }
# fill SHEET TRUTH [PYTHON]: the sheet as a person fills it from the ground truth: each finding of
# the type's population its eligibility, a reason for each not eligible, the other rows deleted;
# then PYTHON changes it (doc, its rows)
cat >"$T/fill.py" <<'PY'
import sys, yaml
path, truth = sys.argv[1], yaml.safe_load(open(sys.argv[2]))["findings"]
doc = yaml.safe_load(open(path))
rows = [r for r in doc["findings"] if r["id"] in truth and truth[r["id"]].get("class", "reference_finding")
        in ("reference_finding", "supplied_finding")]
for r in rows:
    r["eligibility"] = truth[r["id"]]["eligibility"]
    r["reason"] = None if r["eligibility"] == "eligible" else "the claim rests on a read stage 4 made"
doc["findings"] = rows
if len(sys.argv) > 3:
    exec(sys.argv[3])
open(path, "w").write(yaml.safe_dump(doc, sort_keys=False, allow_unicode=True))
PY
fill() { python3 "$T/fill.py" "$@"; }
# fill_record RECORD FIXTURE [PYTHON]: the reference attribution record as the fixture's person
# fills it (type, reason, actor, date by id; the creation commit eligibility wrote is kept), then
# PYTHON changes it (doc, its rows r)
cat >"$T/fill_record.py" <<'PY'
import sys, yaml
path, given = sys.argv[1], {r["id"]: r for r in yaml.safe_load(open(sys.argv[2]))["rows"]}
doc = yaml.safe_load(open(path))
r = doc["rows"]
for row in r:
    for k in ("type", "reason", "actor", "date"):
        row[k] = given[row["id"]][k]
if len(sys.argv) > 3:
    exec(sys.argv[3])
open(path, "w").write(yaml.safe_dump(doc, sort_keys=False, allow_unicode=True))
PY
fill_record() { python3 "$T/fill_record.py" "$@"; }
# schema_ok FILE SCHEMA: FILE validates against the schema (skipped without jsonschema, unless
# KIT_REQUIRE_SCHEMA_TOOLS is set and not 0)
schema_ok() {
  python3 - "$1" "$kit/schemas/$2" <<'PY'
import os, sys, yaml
try:
    from jsonschema import Draft7Validator
except ImportError:
    if os.environ.get("KIT_REQUIRE_SCHEMA_TOOLS", "0") not in ("", "0"):
        print("jsonschema not installed, and KIT_REQUIRE_SCHEMA_TOOLS is set"); sys.exit(1)
    print("- skipped: schema validation: jsonschema not installed"); sys.exit(0)
errs = [e.message for e in Draft7Validator(yaml.safe_load(open(sys.argv[2]))).iter_errors(yaml.safe_load(open(sys.argv[1])))]
print(errs[:3]) if errs else None
sys.exit(1 if errs else 0)
PY
}

# ---- the observability fixture ----
E="$T/eng"
run "$fx/build.sh" "$E"; [ $code -eq 0 ] || { ko "the fixture does not build: $out"; exit 1; }
mkdir -p "$E/replay" "$T/store"
ST="$(cd "$T/store" && pwd -P)"; ER="$(cd "$E" && pwd -P)"
export STORE_WATCH="$ST" REPO_WATCH="$ER"
record "$E" D-14 "$ST"
snapshot "$E" observability input reference --supplied F-001,F-002
[ $code -eq 0 ] || { ko "the observability snapshot is not written: $out"; exit 1; }
M="$E/replay/manifest.yml" S4="$ST/stage-4"; SH="$S4/eligibility.yml" AT="$S4/attribution.yml"
cp -Rp "$ST" "$T/o-pristine"; cp "$M" "$T/o-manifest"
# opristine: the store and the manifest as the snapshot wrote them
opristine() {
  chmod -R u+w "$ST"; rm -rf "$ST"; cp -Rp "$T/o-pristine" "$ST"; rm -f "$M"; cp "$T/o-manifest" "$M"
  find "$E/replay" -name '.freeze.*' -exec rm -f {} +; record "$E" D-14 "$ST"
}
stored() { fp "$S4/snapshot"; fp "$S4/reference"; }
before="$(stored; shasum -a 256 "$M")"
cmd eligibility "$E" observability
[ $code -eq 0 ] && [ -f "$SH" ] && [ ! -e "$AT" ] && [ "$before" = "$(stored; shasum -a 256 "$M")" ] \
  && [ "$(grep '^WRITE ' <<<"$out")" = "WRITE $SH" ] \
  && python3 - "$SH" "$M" "$fx/reference.yml" <<'PY' \
  && ok "observability: eligibility writes the sheet: every reference finding once (F-001 to F-009), the supplied ones marked, nothing filled; no reference attribution record for a reference of one type; nothing stored and not the manifest changed" \
  || ko "observability: eligibility: $out"
import sys, yaml
sheet, m, truth = (yaml.safe_load(open(p)) for p in sys.argv[1:4])
rows = sheet["findings"]
assert [r["id"] for r in rows] == ["F-003", "F-004", "F-005", "F-006", "F-007", "F-008", "F-009", "F-001", "F-002"], rows
assert {r["id"]: r["supplied"] for r in rows} == {k: v["supplied"] for k, v in truth["findings"].items()}
assert all(r["eligibility"] is None and r["reason"] is None for r in rows)
assert sheet["assessment"] == "observability" and sheet["reference_commit"] == m["reference"]["commit"]
PY
# Before it writes, every stored file is verified: each is hashed (CONTENT) before the WRITE.
printf '%s\n' "$out" >"$T/out.log"
python3 - "$T/out.log" <<'PY' && ok "  every stored file is verified (22 hashed) before the sheet is written" || ko "  order: $out"
import sys
lines = open(sys.argv[1]).read().splitlines()
content = [i for i, l in enumerate(lines) if l.startswith("CONTENT ") and ("/snapshot/" in l or "/reference/" in l)]
write = [i for i, l in enumerate(lines) if l.startswith("WRITE ")]
sys.exit(0 if len(content) == 22 and write and max(content) < min(write) else 1)
PY
schema_ok "$SH" replay-eligibility.schema.yml && ok "  the sheet eligibility writes validates against schemas/replay-eligibility.schema.yml" || ko "  schema: blank sheet"
cp "$SH" "$T/o-sheet-blank"

cmd eligibility "$E" observability
has RM20 "$SH: RM20 is already there" && unwritten && ok "observability: eligibility refuses to write over a sheet already there (RM20)" || ko "observability: second eligibility: $out"
only RM20
w "$SH"; mv "$SH" "$T/sheet-aside"
DENY_LSTAT="$SH" cmd eligibility "$E" observability
has RM09 "$SH: RM09 whether it is there cannot be checked" && unwritten \
  && ok "observability: eligibility refuses when the sheet's presence cannot be checked (RM09), never taken for absent" || ko "observability: eligibility lstat: $out"
only RM09
mv "$T/sheet-aside" "$SH"

cmd prepare "$E" observability
has RM15 "row 1 (F-003): eligibility is not filled" && unwritten && ! frozen_in "$M" \
  && ok "observability: prepare refuses a sheet not filled (RM15) and freezes nothing" || ko "observability: blank sheet: $out"
only RM15
cmd group "$E" observability
has RM19 "nothing is frozen" && sheetless && ok "observability: group refuses before the first prepare (RM19), reading neither file" || ko "observability: group before prepare: $out"
only RM19

fill "$SH" "$fx/reference.yml"; cp "$SH" "$T/o-sheet-filled"
schema_ok "$SH" replay-eligibility.schema.yml && ok "  the filled sheet validates against the schema" || ko "  schema: filled sheet"
# sheet_case NAME RULE TEXT PYTHON: the filled sheet changed by PYTHON, then prepare refuses with RULE
# and TEXT, freezes nothing and writes nothing
sheet_case() {
  cp "$T/o-sheet-filled" "$SH"; fill "$SH" "$fx/reference.yml" "$4"
  cmd prepare "$E" observability
  has "$2" "$3" && unwritten && ! frozen_in "$M" && ok "observability: $1 refuses prepare ($2)" || ko "observability: $1: $out"
  only "$2"
}
sheet_case "a missing row" RM14 "F-005 has no row" 'doc["findings"] = [r for r in rows if r["id"] != "F-005"]'
sheet_case "a duplicate row" RM14 "row 10 (F-003): F-003 has a row already (row 1 (F-003))" 'rows.append(dict(rows[0]))'
sheet_case "an unknown id" RM14 "row 10 (F-099): F-099 is an unknown id here" 'rows.append(dict(rows[0], id="F-099"))'
sheet_case "a supplied finding marked not supplied" RM14 "supplied is false, but the manifest has F-001 supplied" \
  'next(r for r in rows if r["id"] == "F-001")["supplied"] = False'
sheet_case "a finding marked supplied that is not" RM14 "supplied is true, but the manifest has F-003 not supplied" \
  'rows[0]["supplied"] = True'
sheet_case "an eligibility other than D10's" RM15 "row 1 (F-003): eligibility is 'maybe'" 'rows[0]["eligibility"] = "maybe"'
sheet_case "an eligibility written as a boolean" RM15 "row 1 (F-003): eligibility is True" 'rows[0]["eligibility"] = True'
sheet_case "an unavailable finding with no reason" RM15 "(F-007): eligibility unavailable needs a reason" \
  'next(r for r in rows if r["id"] == "F-007")["reason"] = None'
sheet_case "an uncertain finding with no reason" RM15 "row 1 (F-003): eligibility uncertain needs a reason" 'rows[0]["eligibility"] = "uncertain"'
sheet_case "a reason that is not text" RM15 "row 1 (F-003): reason is text, or null for an eligible finding; not 5" 'rows[0]["reason"] = 5'
sheet_case "a reason still a template placeholder" RM15 "(F-007): reason is text, or null for an eligible finding; not '[why]'" \
  'next(r for r in rows if r["id"] == "F-007")["reason"] = "[why]"'
sheet_case "the other type's sheet" RM13 "the sheet's assessment is 'sre', not observability" 'doc["assessment"] = "sre"'
sheet_case "a sheet of another reference commit" RM13 "the sheet's reference_commit is" 'doc["reference_commit"] = doc["reference_commit"][::-1]'
sheet_case "a row with a field the form does not have" RM13 "row 1: 'verdict' is not one of its fields" 'rows[0]["verdict"] = "confirmed"'
sheet_case "a row without its reason field" RM13 "row 1 has no reason" 'del rows[0]["reason"]'
sheet_case "a row whose id is not F-NNN" RM13 "row 1: id is a finding id F-NNN, not 'f-3'" 'rows[0]["id"] = "f-3"'
sheet_case "supplied written as text" RM13 "row 1 (F-003): supplied is true or false, not 'false'" 'rows[0]["supplied"] = "false"'
sheet_case "findings not a list" RM13 "findings is not a list of rows" 'doc["findings"] = {}'
sheet_case "a sheet with a key the form does not have" RM13 "the sheet: 'notes' is not one of its fields" 'doc["notes"] = "x"'
# raw_case NAME RULE TEXT CONTENT: the sheet replaced by CONTENT (printf format)
raw_case() {
  w "$SH"; printf "$4" >"$SH"
  cmd prepare "$E" observability
  has "$2" "$3" && unwritten && ! frozen_in "$M" && ok "observability: $1 refuses prepare ($2)" || ko "observability: $1: $out"
  only "$2"
}
raw_case "a sheet with a key given twice" RM13 "assessment is given twice" 'assessment: observability\nassessment: observability\n'
raw_case "a sheet that is not YAML" RM13 "the sheet is not YAML" 'findings: [unclosed\n'
raw_case "a sheet that is not UTF-8" RM13 "the sheet cannot be read" '\377\376\n'
w "$SH"; python3 - "$T/o-sheet-filled" >"$SH" <<'PY2'
import sys
t = open(sys.argv[1]).read()
assert "eligibility: eligible" in t
sys.stdout.write(t.replace("eligibility: eligible", "eligibility: !!bool maybe", 1))
PY2
cmd prepare "$E" observability
has RM15 "row 1 (F-003): eligibility is !!bool 'maybe' (not a bool)" && unwritten && ! frozen_in "$M" \
  && ok "observability: an eligibility its YAML tag cannot hold refuses prepare (RM15), never read as a value" || ko "observability: malformed tag: $out"
only RM15
w "$SH"; rm "$SH"
cmd prepare "$E" observability
has RM13 "there is no eligibility sheet" && unwritten && ok "observability: no sheet refuses prepare (RM13)" || ko "observability: no sheet: $out"
only RM13
cp "$T/o-sheet-filled" "$T/sheet-elsewhere"; ln -s "$T/sheet-elsewhere" "$SH"
cmd prepare "$E" observability
has RM09 "$SH: RM09 is not a regular file (a symbolic link is never followed)" && ! grep -q "^CONTENT .*sheet-elsewhere" <<<"$out" && sheetless && unwritten \
  && ok "observability: the sheet a symbolic link refuses (RM09); it is never followed" || ko "observability: sheet link: $out"
only RM09
rm "$SH"; mkdir "$SH"
cmd prepare "$E" observability
has RM09 "$SH: RM09 is not a regular file" && unwritten && ok "observability: the sheet a folder refuses (RM09)" || ko "observability: sheet folder: $out"
only RM09
rmdir "$SH"; cp "$T/o-sheet-filled" "$SH"
DENY_LSTAT="$SH" cmd prepare "$E" observability
has RM09 "$SH: RM09 whether it is there cannot be checked (Permission denied): never taken for absent" && sheetless && unwritten \
  && ok "observability: a sheet whose presence cannot be checked refuses (RM09), never taken for missing" || ko "observability: sheet lstat: $out"
only RM09
DENY_OPEN="$SH" cmd prepare "$E" observability
has RM09 "$SH: RM09 cannot be opened (Permission denied), though the check found it there" && unwritten \
  && ok "observability: a sheet that cannot be opened refuses (RM09), never taken for missing" || ko "observability: sheet open: $out"
only RM09
w "$AT"; printf 'rows: []\n' >"$AT"
cmd prepare "$E" observability
has RM16 "a reference attribution record is there, and the reference is of one type" && unwritten && ! frozen_in "$M" \
  && ok "observability: a reference attribution record for a reference of one type refuses prepare (RM16)" || ko "observability: record in single: $out"
only RM16
rm -f "$AT"

# ---- the first prepare freezes; group refuses after an edit ----
# The manifest swapped for a copy after verify read it, before the freeze replaces it.
cp "$T/o-sheet-filled" "$SH"; cp "$M" "$T/m-before-swap"
SWAP="$SH|$M|1|stat" cmd prepare "$E" observability
has RM21 "is not the manifest read (another file is there now)" && ! frozen_in "$M" && cmp -s "$M" "$T/m-before-swap" \
  && [ -z "$(find "$E/replay" -name '.freeze.*')" ] \
  && ok "observability: a manifest swapped between verify and the freeze refuses prepare (RM21); it is left as it was" || ko "observability: manifest swap: $out"
only RM21
rm -f "$M.swapped"; cp "$T/o-sheet-filled" "$SH"
cmd prepare "$E" observability
[ $code -eq 0 ] && grep -qF "eligibility frozen in replay/manifest.yml on 2027-07-16" <<<"$out" \
  && [ "$(grep '^WRITE ' <<<"$out" | grep -c "^WRITE $ER/replay/")" -eq 2 ] && [ "$(grep -c '^WRITE ' <<<"$out")" -eq 2 ] \
  && [ -z "$(find "$E/replay" -name '.freeze.*')" ] \
  && python3 - "$kit/tools" "$E" "$M" "$T/o-manifest" "$SH" <<'PY' \
  && ok "observability: the first prepare freezes the sheet's hash in the manifest (no reference attribution record: one type); the rest of the manifest is the snapshot's, read_manifest() takes it whole, nothing is written in the store" \
  || ko "observability: first prepare: $out"
import hashlib, sys, yaml
sys.path.insert(0, sys.argv[1])
import replay
m, before = yaml.safe_load(open(sys.argv[3])), yaml.safe_load(open(sys.argv[4]))
fz = m.pop("frozen")
assert m == before, "the snapshot's manifest changed"
assert fz == {"date": "2027-07-16", "sheet": {"file": "stage-4/eligibility.yml",
              "sha256": hashlib.sha256(open(sys.argv[5], "rb").read()).hexdigest()}, "attribution": None}, fz
got, out = replay.read_manifest(sys.argv[2], "observability")
assert got is not None and not out, out
PY
schema_ok "$M" replay-manifest.schema.yml && ok "  the frozen manifest validates against schemas/replay-manifest.schema.yml" || ko "  schema: frozen manifest"
cp "$M" "$T/o-manifest-frozen"; cp -Rp "$ST" "$T/o-frozen-store"
ofrozen() {
  chmod -R u+w "$ST"; rm -rf "$ST"; cp -Rp "$T/o-frozen-store" "$ST"; cp "$T/o-manifest-frozen" "$M"; record "$E" D-14 "$ST"
}
cmd verify "$E" observability
[ $code -eq 0 ] && ok "  and verify still holds on the frozen manifest" || ko "  verify after the freeze: $out"
cmd prepare "$E" observability
[ $code -eq 0 ] && grep -qF "eligibility frozen on 2027-07-16: the sheet is the frozen one" <<<"$out" && unwritten && cmp -s "$M" "$T/o-manifest-frozen" \
  && ok "observability: a later prepare runs under the frozen hash and writes nothing" || ko "observability: second prepare: $out"
cmd group "$E" observability
[ $code -eq 0 ] && grep -qF "group: the eligibility sheet is the one frozen on 2027-07-16" <<<"$out" && unwritten \
  && ok "observability: group holds with the frozen sheet" || ko "observability: group: $out"
cmd eligibility "$E" observability
has RM20 "the sheet was frozen on 2027-07-16 by the first prepare" && unwritten && sheetless \
  && ok "observability: eligibility refuses once the sheet is frozen (RM20)" || ko "observability: eligibility after freeze: $out"
only RM20
# The edit after the first run.
python3 - "$SH" <<'PY'
import sys, yaml
p = sys.argv[1]; doc = yaml.safe_load(open(p))
r = next(r for r in doc["findings"] if r["id"] == "F-007"); r["eligibility"], r["reason"] = "eligible", None
open(p, "w").write(yaml.safe_dump(doc, sort_keys=False))
PY
cmd group "$E" observability
has RM18 "$SH: RM18 the eligibility sheet changed since the first prepare (2027-07-16)" && unwritten \
  && ok "observability: an edit of the sheet after the first prepare makes group refuse (RM18)" || ko "observability: group after edit: $out"
only RM18
cmd prepare "$E" observability
has RM18 "the eligibility sheet changed since the first prepare" && unwritten && cmp -s "$M" "$T/o-manifest-frozen" \
  && ok "  and prepare refuses too (RM18): both arms run under the frozen hash, never a new one" || ko "  prepare after edit: $out"
only RM18
ofrozen
w "$SH"; rm "$SH"
cmd group "$E" observability
has RM18 "the eligibility sheet frozen on 2027-07-16 is gone" && ok "observability: the frozen sheet deleted makes group refuse (RM18)" || ko "observability: sheet gone: $out"
only RM18
ofrozen
printf 'rows: []\n' >"$AT"
cmd group "$E" observability
has RM18 "the reference attribution record is there, and none was frozen" && ok "observability: a record added after a freeze of one type makes group refuse (RM18)" || ko "observability: record added: $out"
only RM18
ofrozen
DENY_OPEN="$SH" cmd group "$E" observability
has RM09 "$SH: RM09 cannot be opened (Permission denied)" && ok "observability: a frozen sheet that cannot be opened refuses group (RM09), never a pass" || ko "observability: group open denied: $out"
only RM09
# The stage-4 folder swapped after verify_store() checked it, before the frozen files are read: the
# folder read is the one verified. The swap comes at the stage-4 folder's last open of a group
# run, which reads one of the frozen files.
cmd group "$E" observability
n="$(grep -c "^STAT $S4$" <<<"$out")"
SWAP="$S4|$S4|$((n - 1))" cmd group "$E" observability
has RM09 "$S4 changed while it was checked" && grep -qE "^$S4/(eligibility|attribution)\.yml: RM09 " <<<"$out" && ! grep -q ": RM18 " <<<"$out" \
  && ok "observability: the stage-4 folder swapped between verify and the sheet's read refuses group (RM09)" || ko "observability: swap ($n): $out"
only RM09
ofrozen
# The sheet swapped for a copy (a new file) just after its check, before it is opened.
SWAP="$SH|$SH|1|stat" cmd group "$E" observability
has RM09 "$SH: RM09 is not the regular file the check found there" \
  && ok "observability: the sheet swapped between its check and its open refuses group (RM09)" || ko "observability: sheet swap: $out"
only RM09
ofrozen; rm -f "$SH.swapped"

# ---- the frozen block, read whole (RM05, RM06), before the store is read ----
# frozen_case NAME RULE TEXT PYTHON: the frozen manifest changed by PYTHON (m, fz), then group
frozen_case() {
  cp "$T/o-manifest-frozen" "$M"
  python3 - "$M" "$4" <<'PY'
import datetime, sys, yaml
p = sys.argv[1]; m = yaml.safe_load(open(p)); fz = m["frozen"]
exec(sys.argv[2])
open(p, "w").write(yaml.safe_dump(m, sort_keys=False, allow_unicode=True, width=10000))
PY
  cmd group "$E" observability
  has "$2" "$3" && sheetless && ! grep -q "^CONTENT $S4/" <<<"$out" && ok "observability: $1 refuses ($2), before the store is read" || ko "observability: $1: $out"
  only "$2"
}
frozen_case "a freeze that is not a mapping" RM06 "frozen is not a mapping of date, sheet, attribution" 'm["frozen"] = "yes"'
frozen_case "a freeze with a field the form does not have" RM06 "frozen: 'by' is not one of its fields" 'fz["by"] = "x"'
frozen_case "a freeze without its attribution field" RM06 "frozen has no attribution" 'del fz["attribution"]'
frozen_case "a freeze date YAML reads as a date" RM06 "frozen.date is datetime.date(2027, 7, 16)" 'fz["date"] = datetime.date(2027, 7, 16)'
frozen_case "a frozen sheet hash in uppercase" RM06 "frozen.sheet: sha256 is not a 64-character lowercase hex hash" 'fz["sheet"]["sha256"] = fz["sheet"]["sha256"].upper()'
frozen_case "a frozen sheet of the other type" RM05 "frozen sheet file is 'sre/stage-4/eligibility.yml'" 'fz["sheet"]["file"] = "sre/stage-4/eligibility.yml"'
frozen_case "a frozen record for a reference of one type" RM06 "frozen reference attribution is a record, but the reference is of one type" \
  'fz["attribution"] = {"file": "stage-4/attribution.yml", "sha256": "a" * 64, "rows": []}'
frozen_case "a frozen record file that is not the type's" RM05 "frozen attribution file is 'attribution-input.yml'" \
  'fz["attribution"] = {"file": "attribution-input.yml", "sha256": "a" * 64, "rows": []}'
ofrozen

# ---- first the retention check, then verify_store() ----
for c in eligibility prepare group; do
  opristine; cp "$T/o-sheet-filled" "$SH"
  DAY=2027-11-01 cmd "$c" "$E" observability
  has RT09 "after delete_by" && untouched && unmanifested && unwritten \
    && ok "observability: $c after delete_by refuses with the retention check (RT09) before the manifest or the store is read" || ko "observability: $c RT09: $out"
  only RT09
  record "$E" D-14 "$ST" "assessments: [sre]"
  cmd "$c" "$E" observability
  has RT15 "the leave does not cover observability" && untouched && unmanifested && unwritten \
    && ok "observability: $c under a leave for SRE alone refuses (RT15) before anything is read" || ko "observability: $c RT15: $out"
  only RT15
  record "$E" D-14 "$ST"
  w "$S4/snapshot/assessment/scan.md"; printf ' ' >>"$S4/snapshot/assessment/scan.md"
  cmd "$c" "$E" observability
  has RM11 "$S4/snapshot/assessment/scan.md: RM11 changed" && sheetless && unwritten \
    && ok "observability: $c on a store whose snapshot changed refuses in verify_store() (RM11); the sheet is never read" || ko "observability: $c RM11: $out"
  only RM11
done
opristine

# ---- the SRE fixture ----
S="$T/sre"
run "$fx/build.sh" --engagement sre "$S"; [ $code -eq 0 ] || { ko "the SRE fixture does not build: $out"; exit 1; }
mkdir -p "$S/replay" "$T/store-sre"
SS="$(cd "$T/store-sre" && pwd -P)"; SR="$(cd "$S" && pwd -P)"
export STORE_WATCH="$SS" REPO_WATCH="$SR"
record "$S" D-11 "$SS" "assessments: [sre]"
snapshot "$S" sre input reference --supplied F-001,F-002
[ $code -eq 0 ] || { ko "the SRE snapshot is not written: $out"; exit 1; }
SM="$S/replay/sre/manifest.yml" SSH="$SS/sre/stage-4/eligibility.yml"
cmd eligibility "$S" sre
[ $code -eq 0 ] && [ "$(grep '^WRITE ' <<<"$out")" = "WRITE $SSH" ] && [ ! -e "$SS/sre/stage-4/attribution.yml" ] && [ ! -e "$SS/stage-4" ] \
  && python3 - "$SSH" "$fx/sre/reference.yml" <<'PY' \
  && ok "sre: eligibility writes the SRE sheet in sre/stage-4/, every reference finding once, the supplied ones marked" || ko "sre: eligibility: $out"
import sys, yaml
sheet, truth = yaml.safe_load(open(sys.argv[1])), yaml.safe_load(open(sys.argv[2]))["findings"]
rows = sheet["findings"]
assert sheet["assessment"] == "sre" and sorted(r["id"] for r in rows) == sorted(truth), rows
assert all(r["supplied"] == truth[r["id"]]["supplied"] for r in rows)
PY
cp "$SSH" "$T/s-blank"
fill "$SSH" "$fx/sre/reference.yml" 'doc["findings"] = [r for r in rows if r["id"] != "F-004"]'
cmd prepare "$S" sre
has RM14 "F-004 has no row" && unwritten && ! frozen_in "$SM" && ok "sre: a missing row refuses prepare (RM14)" || ko "sre: missing row: $out"
only RM14
cp "$T/s-blank" "$SSH"; fill "$SSH" "$fx/sre/reference.yml" 'rows.append(dict(rows[2]))'
cmd prepare "$S" sre
has RM14 "F-005 has a row already" && unwritten && ok "sre: a duplicate row refuses prepare (RM14)" || ko "sre: duplicate: $out"
only RM14
cp "$T/s-blank" "$SSH"; fill "$SSH" "$fx/sre/reference.yml" 'rows.append(dict(rows[0], id="F-077"))'
cmd prepare "$S" sre
has RM14 "F-077 is an unknown id here" && unwritten && ok "sre: an unknown id refuses prepare (RM14)" || ko "sre: unknown: $out"
only RM14
cp "$T/s-blank" "$SSH"; fill "$SSH" "$fx/sre/reference.yml"
cmd prepare "$S" sre
[ $code -eq 0 ] && frozen_in "$SM" && python3 - "$SM" "$SSH" <<'PY' && ok "sre: the first prepare freezes the SRE sheet's hash in replay/sre/manifest.yml" || ko "sre: prepare: $out"
import hashlib, sys, yaml
fz = yaml.safe_load(open(sys.argv[1]))["frozen"]
assert fz["sheet"] == {"file": "sre/stage-4/eligibility.yml", "sha256": hashlib.sha256(open(sys.argv[2], "rb").read()).hexdigest()}
assert fz["attribution"] is None
PY
cmd group "$S" sre
[ $code -eq 0 ] && ok "sre: group holds with the frozen sheet" || ko "sre: group: $out"
printf '# a note added after the run\n' >>"$SSH"
cmd group "$S" sre
has RM18 "$SSH: RM18 the eligibility sheet changed since the first prepare" && ok "sre: an edit after the first prepare makes group refuse (RM18)" || ko "sre: edit: $out"
only RM18

# ---- the combined engagement ----
C="$T/combined"
run "$fx/build.sh" --engagement combined "$C"; [ $code -eq 0 ] || { ko "the combined fixture does not build: $out"; exit 1; }
mkdir -p "$C/replay" "$T/store-combined/sre"
CS="$(cd "$T/store-combined" && pwd -P)"; CR="$(cd "$C" && pwd -P)"
export STORE_WATCH="$CS" REPO_WATCH="$CR"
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
CM="$C/replay/manifest.yml" CSM="$C/replay/sre/manifest.yml" C4="$CS/sre/stage-4"
CSH="$C4/eligibility.yml" CAT="$C4/attribution.yml"
BD="$(git -C "$C" rev-parse 'both-drafting^{commit}')" SI="$(git -C "$C" rev-parse 'sre-input^{commit}')"
obs_before="$(fp "$CS/stage-4"; shasum -a 256 "$CM")"
cmd eligibility "$C" sre
[ $code -eq 0 ] && [ "$(grep '^WRITE ' <<<"$out" | tr '\n' ' ')" = "WRITE $CSH WRITE $CAT " ] \
  && [ "$obs_before" = "$(fp "$CS/stage-4"; shasum -a 256 "$CM")" ] \
  && python3 - "$CSH" "$CAT" "$BD" <<'PY' \
  && ok "combined: SRE eligibility writes the sheet (F-010 to F-018, then the unattributed F-019 and F-020) and the reference attribution record, a row for each unattributed finding new at the reference with its creation commit; the observability type's manifest and store folder are left as they were" \
  || ko "combined: eligibility: $out"
import sys, yaml
sheet, rec = yaml.safe_load(open(sys.argv[1])), yaml.safe_load(open(sys.argv[2]))
assert [r["id"] for r in sheet["findings"]] == [f"F-0{n}" for n in range(10, 21)], sheet
assert [(r["id"], r["creation_commit"], r["type"], r["reason"], r["actor"], r["date"]) for r in rec["rows"]] == \
    [("F-019", sys.argv[3], None, None, None, None), ("F-020", sys.argv[3], None, None, None, None)], rec
PY
cp "$CSH" "$T/c-sheet-blank"; cp "$CAT" "$T/c-record-blank"
cp -Rp "$CS" "$T/c-pristine"; cp "$CM" "$T/c-cm"; cp "$CSM" "$T/c-csm"
cpristine() {
  chmod -R u+w "$CS"; rm -rf "$CS"; cp -Rp "$T/c-pristine" "$CS"; cp "$T/c-cm" "$CM"; cp "$T/c-csm" "$CSM"
  find "$C/replay" -name '.freeze.*' -exec rm -f {} +; record "$C" D-22 "$CS" "assessments: [observability, sre]"
}
# filled: the sheet and record as the combined ground truth gives them (F-019 to SRE, its row kept;
# F-020 unresolved, its row deleted)
filled() {
  cp "$T/c-sheet-blank" "$CSH"; cp "$T/c-record-blank" "$CAT"
  fill "$CSH" "$fx/combined/reference.yml"; fill_record "$CAT" "$fx/combined/attribution.yml"
}
filled
cp "$CSH" "$T/c-sheet-filled"; cp "$CAT" "$T/c-record-filled"
cmd eligibility "$C" observability
[ $code -eq 0 ] && [ "$(grep '^WRITE ' <<<"$out")" = "WRITE $CS/stage-4/eligibility.yml" ] && [ ! -e "$CS/stage-4/attribution.yml" ] \
  && ok "combined: observability eligibility (its reference of one type) writes its sheet alone, in stage-4/" || ko "combined: obs eligibility: $out"
rm -f "$CS/stage-4/eligibility.yml"

# The reference attribution record refuses on the input record's row checks (RM16).
# record_case NAME TEXT PYTHON: the filled record changed by PYTHON (doc, rows r), then prepare
record_case() {
  cp "$T/c-sheet-filled" "$CSH"; cp "$T/c-record-blank" "$CAT"; fill_record "$CAT" "$fx/combined/attribution.yml" "$3"
  cmd prepare "$C" sre
  has RM16 "$2" && unwritten && ! frozen_in "$CSM" && ok "combined: a reference attribution record with $1 refuses prepare (RM16)" || ko "combined: record, $1: $out"
  only RM16
}
record_case "a duplicate row" "row 3 (F-019): F-019 has a row already: one row per finding" 'r.append(dict(r[0]))'
record_case "an unknown id" "row 3 (F-099): F-099 is an unknown id here: it is not a finding new at the reference" 'r.append(dict(r[0], id="F-099"))'
record_case "a row for a finding the history settles" "row 3 (F-010): F-010 is an unknown id here: its provenance is settled by the history" \
  'r.append(dict(r[0], id="F-010"))'
record_case "a row for a context finding of the input" "row 3 (F-003): F-003 is an unknown id here: it is not a finding new at the reference" \
  'r.append(dict(r[0], id="F-003"))'
record_case "an invalid type" "row 1 (F-019): type 'both' is not one of observability, sre, unresolved" 'r[0]["type"] = "both"'
record_case "a missing field" "row 2 (F-020): actor is missing or empty" 'del r[1]["actor"]'
record_case "a field the row does not have" "row 1 (F-019): 'verdict' is not a field of a row" 'r[0]["verdict"] = "confirmed"'
record_case "a creation commit that differs from the manifest's" "creation_commit '$SI' is not F-019's creation commit" "r[0]['creation_commit'] = '$SI'"
record_case "a creation commit given as a tag" "creation_commit 'both-drafting' is not F-019's creation commit" 'r[0]["creation_commit"] = "both-drafting"'
record_case "a missing row" "F-020 is unattributed at the reference (created at $BD" 'del r[1]'
record_case "a date that is not a calendar date" "row 1 (F-019): reason and actor are text and date YYYY-MM-DD" 'r[0]["date"] = "2027-02-30"'
cp "$T/c-sheet-filled" "$CSH"; printf 'rows:\n  - id: F-019\nrows: []\n' >"$CAT"
cmd prepare "$C" sre
has RM16 "rows is given twice" && unwritten && ok "combined: a reference attribution record with a key given twice refuses prepare (RM16)" || ko "combined: record key twice: $out"
only RM16
printf 'rows: [unclosed\n' >"$CAT"
cmd prepare "$C" sre
has RM16 "the reference attribution record cannot be used: it is not YAML" && unwritten && ok "combined: a reference attribution record that is not YAML refuses prepare (RM16)" || ko "combined: record YAML: $out"
only RM16
rm "$CAT"
cmd prepare "$C" sre
has RM16 "there is no reference attribution record, and the reference is combined" && unwritten \
  && ok "combined: no reference attribution record refuses prepare (RM16)" || ko "combined: no record: $out"
only RM16
cp "$T/c-record-filled" "$T/record-elsewhere"; ln -s "$T/record-elsewhere" "$CAT"
cmd prepare "$C" sre
has RM09 "$CAT: RM09 is not a regular file (a symbolic link is never followed)" && ! grep -q "^CONTENT .*record-elsewhere" <<<"$out" && unwritten \
  && ok "combined: the reference attribution record a symbolic link refuses (RM09); it is never followed" || ko "combined: record link: $out"
only RM09
rm "$CAT"
# Stop at the first phase that refuses: a bad record stops prepare before the sheet is checked.
cp "$T/c-sheet-blank" "$CSH"; cp "$T/c-record-blank" "$CAT"
cmd prepare "$C" sre
has RM16 "row 1 (F-019): type is missing or empty" && ! grep -q ": RM15 " <<<"$out" && ! grep -q "^CONTROL open $CR/replay/manifest.yml$" <<<"$out" \
  && ok "combined: a record not filled refuses (RM16) and stops there: the sheet, not filled either, is not checked" || ko "combined: phases: $out"
only RM16

# The sheet against the record: the population is the reference findings and the unattributed ones
# the record gives to the type.
# csheet_case NAME RULE TEXT SHEET-PYTHON [RECORD-PYTHON]
csheet_case() {
  cp "$T/c-sheet-blank" "$CSH"; cp "$T/c-record-blank" "$CAT"
  fill "$CSH" "$fx/combined/reference.yml" "$4"; fill_record "$CAT" "$fx/combined/attribution.yml" "${5:-pass}"
  cmd prepare "$C" sre
  has "$2" "$3" && unwritten && ! frozen_in "$CSM" && ! grep -q "^CONTROL open $CR/replay/manifest.yml$" <<<"$out" \
    && ok "combined: $1 refuses prepare ($2); the other type's manifest is not read" || ko "combined: $1: $out"
  only "$2"
}
csheet_case "a row kept for F-020, which the record leaves unresolved" RM14 \
  "F-020 is not in the sre reference population: the reference attribution record gives it to unresolved; delete its row" \
  'rows.append({"id": "F-020", "supplied": False, "eligibility": "eligible", "reason": None})'
csheet_case "no row for F-019, which the record gives to SRE" RM14 "F-019 has no row" \
  'doc["findings"] = [x for x in rows if x["id"] != "F-019"]'
csheet_case "a row for F-019 when the record gives it to observability" RM14 \
  "F-019 is not in the sre reference population: the reference attribution record gives it to observability" "pass" 'r[0]["type"] = "observability"'
csheet_case "a row for a context finding" RM14 "F-003 is an unknown id here" \
  'rows.append({"id": "F-003", "supplied": False, "eligibility": "eligible", "reason": None})'

# The first prepare freezes both.
filled
cmd prepare "$C" sre
[ $code -eq 0 ] && grep -qF "eligibility frozen in replay/sre/manifest.yml on 2027-07-16" <<<"$out" && grep -qF "F-019 sre, F-020 unresolved" <<<"$out" \
  && [ "$obs_before" = "$(fp "$CS/stage-4"; shasum -a 256 "$CM")" ] \
  && python3 - "$kit/tools" "$C" "$CSM" "$T/c-csm" "$CSH" "$CAT" "$BD" <<'PY' \
  && ok "combined: the first SRE prepare freezes the sheet's and the reference attribution record's hashes, and the record's rows, in replay/sre/manifest.yml; the observability type is left as it was" \
  || ko "combined: first prepare: $out"
import hashlib, sys, yaml
sys.path.insert(0, sys.argv[1])
import replay
m, before = yaml.safe_load(open(sys.argv[3])), yaml.safe_load(open(sys.argv[4]))
fz = m.pop("frozen")
assert m == before
h = lambda p: hashlib.sha256(open(p, "rb").read()).hexdigest()  # noqa: E731
assert fz["sheet"] == {"file": "sre/stage-4/eligibility.yml", "sha256": h(sys.argv[5])}
att = fz["attribution"]
assert att["file"] == "sre/stage-4/attribution.yml" and att["sha256"] == h(sys.argv[6])
assert [(r["id"], r["creation_commit"], r["type"], r["date"]) for r in att["rows"]] == \
    [("F-019", sys.argv[7], "sre", "2027-07-02"), ("F-020", sys.argv[7], "unresolved", "2027-07-02")], att
got, out = replay.read_manifest(sys.argv[2], "sre")
assert got is not None and not out, out
PY
schema_ok "$CSM" replay-manifest.schema.yml && ok "  the frozen SRE manifest validates against the schema" || ko "  schema: frozen SRE manifest"
cp "$CSM" "$T/c-csm-frozen"; cp -Rp "$CS" "$T/c-frozen-store"
cfrozen() {
  chmod -R u+w "$CS"; rm -rf "$CS"; cp -Rp "$T/c-frozen-store" "$CS"; cp "$T/c-csm-frozen" "$CSM"; cp "$T/c-cm" "$CM"
  record "$C" D-22 "$CS" "assessments: [observability, sre]"
}
cmd group "$C" sre
[ $code -eq 0 ] && grep -qF "the eligibility sheet and the reference attribution record are the ones frozen on 2027-07-16" <<<"$out" \
  && ok "combined: group holds with both files frozen" || ko "combined: group: $out"
cmd verify "$C" sre
[ $code -eq 0 ] && ok "  and verify still holds on the frozen SRE manifest" || ko "  verify: $out"
fill_record "$CAT" "$fx/combined/attribution.yml" 'r[1]["type"] = "sre"'
cmd group "$C" sre
has RM18 "$CAT: RM18 the reference attribution record changed since the first prepare (2027-07-16)" && ! grep -q "$CSH: RM18" <<<"$out" \
  && ok "combined: a change to the reference attribution record after the first prepare makes group refuse (RM18)" || ko "combined: record changed: $out"
only RM18
cmd prepare "$C" sre
has RM18 "the reference attribution record changed since the first prepare" && unwritten && cmp -s "$CSM" "$T/c-csm-frozen" \
  && ok "  and prepare refuses too (RM18)" || ko "  prepare after the record changed: $out"
only RM18
cfrozen
w "$CAT"; rm "$CAT"
cmd group "$C" sre
has RM18 "the reference attribution record frozen on 2027-07-16 is gone" && ok "combined: the frozen record deleted makes group refuse (RM18)" || ko "combined: record gone: $out"
only RM18
cfrozen
fill "$CSH" "$fx/combined/reference.yml" 'rows[0]["eligibility"] = "unavailable"; rows[0]["reason"] = "on second thought"'
cmd group "$C" sre
has RM18 "$CSH: RM18 the eligibility sheet changed since the first prepare" && ok "combined: the SRE sheet edited after the first prepare makes group refuse (RM18)" || ko "combined: sheet changed: $out"
only RM18
cfrozen

# ---- the other type's frozen records: both types' attributions must agree (RM17) ----
# craft.py SRC MODE ID COMMIT TYPE: the observability manifest SRC (of one type, as snapshot wrote
# it) rewritten as a valid whole manifest that attributes ID, created at COMMIT, to TYPE:
#   reference: the reference combined, ID a candidate new at it, unattributed, and a freeze whose
#              reference attribution record gives it TYPE;
#   input:     the input combined (F-001 and F-002 unattributed and attributed observability, as
#              snapshot writes a combined input), ID at the input, unattributed, its input
#              attribution row TYPE (observability: supplied; the test uses observability).
#   moved:     as reference, for ID F-001 moved from the input to new at the reference.
cat >"$T/craft.py" <<'PY'
import sys, yaml
src, mode, fid, cc, typ = sys.argv[1:6]
m = yaml.safe_load(open(src))
inp, ref = m["input"], m["reference_findings"]
IC, RC = inp["commit"], m["reference"]["commit"]
def row(i, c, t):
    return {"id": i, "creation_commit": c, "type": t, "reason": "written by a person", "actor": "engagement lead",
            "date": "2027-07-02"}
path = f"assessment/findings/{fid}.md"
if mode in ("reference", "moved"):
    m["combined"]["reference"] = True
    if mode == "moved":
        m["snapshot"]["files"] = [e for e in m["snapshot"]["files"] if e.get("id") != fid]
        inp["supplied"] = [x for x in inp["supplied"] if x != fid]
        ref["files"] = [e for e in ref["files"] if e["id"] != fid]
    for e in ref["files"]:
        if e["id"] not in inp["supplied"]:
            e["provenance"] = "observability"
    ref["files"].append({"path": path, "class": "unattributed_finding", "id": fid, "supplied": False,
                         "creation_commit": cc, "provenance": "unattributed", "sha256": "0" * 64, "commit": RC})
    m["frozen"] = {"date": "2027-07-14", "sheet": {"file": "stage-4/eligibility.yml", "sha256": "1" * 64},
                   "attribution": {"file": "stage-4/attribution.yml", "sha256": "2" * 64, "rows": [row(fid, cc, typ)]}}
elif mode == "input":
    m["combined"] = {"input": True, "reference": True}
    inp["supplied_by"] = "provenance"
    rows = []
    for e in m["snapshot"]["files"] + ref["files"]:
        if "provenance" not in e:
            continue
        if e["id"] in ("F-001", "F-002"):
            e["provenance"], e["attribution"] = "unattributed", {"record": "input", "type": "observability"}
            if e in m["snapshot"]["files"]:
                rows.append(row(e["id"], e["creation_commit"], "observability"))
        else:
            e["provenance"] = "observability"
    att = {"record": "input", "type": typ}
    m["snapshot"]["files"].append({"path": path, "class": "supplied_finding", "id": fid, "creation_commit": cc,
                                   "provenance": "unattributed", "attribution": att, "sha256": "0" * 64, "commit": IC})
    ref["files"].append({"path": path, "class": "reference_finding", "id": fid, "supplied": True, "creation_commit": cc,
                         "provenance": "unattributed", "attribution": dict(att), "sha256": "0" * 64, "commit": RC})
    inp["supplied"].append(fid)
    rows.append(row(fid, cc, typ))
    inp["attribution"] = {"file": "attribution-input.yml", "sha256": "a" * 64, "rows": rows}
sys.stdout.write(yaml.safe_dump(m, sort_keys=False, allow_unicode=True, width=10000))
PY
whole() { python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import replay; m, out = replay.read_manifest(sys.argv[2], "observability"); print(*out); sys.exit(1 if out else 0)' "$kit/tools" "$C"; }
contra() {  # contra NAME MODE TYPE RULE TEXT: the crafted observability manifest, then the SRE prepare
  cpristine; cp "$T/c-sheet-filled" "$CSH"; cp "$T/c-record-filled" "$CAT"
  python3 "$T/craft.py" "$T/c-cm" "$2" F-019 "$BD" "$3" >"$CM"
  whole || { ko "combined: $1: the crafted observability manifest is not whole"; return; }
  cmd prepare "$C" sre
  if [ -z "$4" ]; then
    [ $code -eq 0 ] && frozen_in "$CSM" && ok "combined: $1: prepare freezes" || ko "combined: $1: $out"
  else
    has "$4" "$5" && unwritten && ! frozen_in "$CSM" && ok "combined: $1 refuses prepare ($4)" || ko "combined: $1: $out"
    only "$4"
  fi
}
contra "a record that contradicts the observability type's frozen reference attribution record" reference observability RM17 \
  "$CAT: RM17 F-019 is attributed sre here and observability in the observability manifest's reference attribution record: both types' records must agree"
contra "a record that agrees with the observability type's frozen reference attribution record" reference sre "" ""
contra "a record that contradicts the observability type's input attribution record" input observability RM17 \
  "F-019 is attributed sre here and observability in the observability manifest's input attribution record"
cpristine; cp "$T/c-sheet-filled" "$CSH"; cp "$T/c-record-filled" "$CAT"; printf 'manifest: [unclosed\n' >"$CM"
cmd prepare "$C" sre
has RM17 "the observability manifest, whose input attribution must agree with this record, cannot be used (RM01)" && unwritten && ! frozen_in "$CSM" \
  && ok "combined: an observability manifest that cannot be read refuses prepare (RM17), never read as nothing frozen" || ko "combined: other unreadable: $out"
only RM17
cpristine; cp "$T/c-sheet-filled" "$CSH"; cp "$T/c-record-filled" "$CAT"; rm "$CM"
cmd prepare "$C" sre
[ $code -eq 0 ] && frozen_in "$CSM" && ok "combined: with no observability manifest (confirmed absent) nothing is frozen there, and prepare freezes" || ko "combined: other absent: $out"
cpristine

# snapshot reads the other type's frozen reference record too: the SRE input record, which gives
# F-001 to observability, against an observability freeze that gives it to SRE (RS24).
I1="$(git -C "$C" rev-parse 'input^{commit}')"
python3 "$T/craft.py" "$T/c-cm" moved F-001 "$I1" sre >"$CM"
whole && ok "combined: the crafted observability manifest (F-001 new at its reference, frozen to SRE) is whole" || ko "combined: crafted F-001 not whole"
chmod -R u+w "$CS/sre/stage-4"; rm -rf "$CS/sre/stage-4" "$CSM"
snapshot "$C" sre sre-input sre-reference
has RS24 "F-001 is attributed observability here and sre in the observability manifest's reference attribution record" \
  && [ ! -e "$CSM" ] && ok "combined: snapshot refuses an input record that contradicts the other type's frozen reference attribution record (RS24)" || ko "combined: snapshot vs frozen reference: $out"
only RS24
cpristine

# ---- the source repository absent ----
# A repository with the control metadata alone (the record, the register, both manifests), at a
# new path; the engagement repository is moved away. eligibility, prepare (the reference
# attribution consumer, which reads the other type's frozen records) and group work from the store
# and the manifests, and git is asked only for the root.
N="$T/control"; mkdir -p "$N/replay/sre"; git -C "$N" init -q
cp "$C/replay/retention.yml" "$CM" "$N/replay/"; cp "$CSM" "$N/replay/sre/"; cp "$C/decisions.md" "$N/"
chmod -R u+w "$C4"; rm -f "$CSH" "$CAT"
mv "$C" "$T/combined-away"
NR="$(cd "$N" && pwd -P)"; export REPO_WATCH="$NR"
cmd eligibility "$N" sre; a1=$code; o1="$out"
cp "$T/c-sheet-filled" "$CSH"; cp "$T/c-record-filled" "$CAT"
cmd prepare "$N" sre; a2=$code; o2="$out"
cmd group "$N" sre
IC="$(python3 -c 'import sys, yaml; print(yaml.safe_load(open(sys.argv[1]))["input"]["commit"])' "$N/replay/sre/manifest.yml")"
[ $a1 -eq 0 ] && [ $a2 -eq 0 ] && [ $code -eq 0 ] && [ ! -e "$C" ] && ! git -C "$N" cat-file -e "$IC" 2>/dev/null \
  && grep -qF "F-019 sre, F-020 unresolved" <<<"$o2" && grep -q "^CONTROL open $NR/replay/manifest.yml$" <<<"$o2" \
  && [ "$(grep '^GIT ' <<<"$o1$o2$out" | sort -u)" = "GIT rev-parse --show-toplevel" ] \
  && frozen_in "$N/replay/sre/manifest.yml" \
  && ok "combined: eligibility, prepare and group work with the source repository absent: the reference attribution is checked and frozen from the store and the manifests, the other type's read for its frozen records; git asked only for the root" \
  || ko "combined: source absent: $o1 / $o2 / $out"
mv "$T/combined-away" "$C"; export REPO_WATCH="$CR"

exit $fail
