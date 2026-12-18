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
ok() { local id="$1"; shift; LAST="$id"; echo "✓ [$id] $*"; }
ko() { local id="$1"; shift; LAST="$id"; echo "✗ [$id] $*"; fail=1; }
run() { set +e; out="$("$@" 2>&1)"; code=$?; set -e; }
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME="Replay Fixture" GIT_AUTHOR_EMAIL=fixture@replay GIT_COMMITTER_NAME="Replay Fixture" \
  GIT_COMMITTER_EMAIL=fixture@replay GIT_AUTHOR_DATE=2027-07-10T09:00:00+00:00 GIT_COMMITTER_DATE=2027-07-10T09:00:00+00:00
# The driver of test_replay_verify.sh (its comment says what each log and DENY_ variable does), with
# a fifth log: `WRITE PATH`, a file created (O_CREAT) or renamed into place in the store or the
# repository; DENY_WRITE and DENY_RENAME make that fail with a permission error. Here every DENY_
# value is a glob (fnmatch) of the full path, and four more fail one call: DENY_FDWRITE (os.write
# to a file whose path matches), DENY_FSYNC (os.fsync), DENY_UNLINK (os.unlink) and DENY_FLOCK
# (any flock, with "operation not supported"). LOCK_WAIT sets replay.LOCK_WAIT (seconds). Two
# handshakes make races deterministic, with no sleep standing in for an order: PAUSE=FUNCTION and
# PAUSE_DIR stop the command when it calls replay.FUNCTION (inside the engagement's lock, after
# its checks, before it publishes): it creates PAUSE_DIR/reached, then waits for PAUSE_DIR/go;
# BUSY_FILE is created the first time the command finds the lock held by another. NO_FCNTL runs
# replay with no fcntl module, NO_DIR_FD as on a system without O_NOFOLLOW, O_DIRECTORY or dir_fd
# (replay.DIR_FD false once the retention check has run). LOCK_CHECK=FOLDER: when the command has ended, in its own process, whether
# FOLDER's flock can be taken at once from another descriptor: `LOCK free` or `LOCK held`.
# RETENTION_LOG=1: `RETENTION N delete_by DAY` for the Nth retention check's result
# (require_retention()), and `USED N delete_by DAY` for the result the store check
# (verify_store(), verify_store_metadata()) is given.
cat >"$T/drive.py" <<'PY'
import builtins, datetime, errno, fcntl, fnmatch, os, stat, subprocess, sys, time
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
    if os.environ.get(var) and fnmatch.fnmatchcase(p, os.environ[var]):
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
for name, var in (("write", "DENY_FDWRITE"), ("fsync", "DENY_FSYNC")):
    def fd_hook(fd, *a, _real=getattr(os, name), _var=var):
        if os.environ.get(_var):
            try:
                p = fdpath(fd)
            except OSError:
                p = ""
            deny(_var, p)
        return _real(fd, *a)
    setattr(os, name, fd_hook)
real["unlink"] = os.unlink
def o_unlink(p, *, dir_fd=None):
    deny("DENY_UNLINK", full(p, dir_fd))
    return real["unlink"](p, dir_fd=dir_fd)
os.unlink = o_unlink
if os.environ.get("LOCK_WAIT"):
    replay.LOCK_WAIT = float(os.environ["LOCK_WAIT"])
real["flock"] = fcntl.flock
def o_flock(fd, op):
    if os.environ.get("DENY_FLOCK"):
        raise OSError(errno.EOPNOTSUPP, "Operation not supported")
    try:
        return real["flock"](fd, op)
    except BlockingIOError:
        busy = os.environ.get("BUSY_FILE")
        if busy and not os.path.exists(busy):
            open(busy, "w").close()
        raise
fcntl.flock = o_flock
if os.environ.get("NO_FCNTL"):
    replay.fcntl = None
if os.environ.get("NO_DIR_FD"):  # after the retention check, which reads the record that way too (story 1.2a)
    real_check = replay.check_retention
    def late_check(*a, **k):
        got = real_check(*a, **k)
        replay.DIR_FD = False
        return got
    replay.check_retention = late_check
if os.environ.get("RETENTION_LOG"):  # each retention check's result, numbered, and the one the store check is given
    real_req, checks = replay.require_retention, [0]
    def o_req(*a, **k):
        got = real_req(*a, **k)
        checks[0] += 1
        got.check = checks[0]
        print(f"RETENTION {checks[0]} delete_by {got.record['delete_by']}", file=sys.stderr)
        return got
    replay.require_retention = o_req
    for name in ("verify_store", "verify_store_metadata"):
        def used(retention, *a, _real=getattr(replay, name), **k):
            print(f"USED {getattr(retention, 'check', '?')} delete_by {retention.record['delete_by']}", file=sys.stderr)
            return _real(retention, *a, **k)
        setattr(replay, name, used)
def until(path, limit=60):  # a handshake: wait for path, bounded
    end = time.monotonic() + limit
    while not os.path.exists(path):
        if time.monotonic() > end:
            raise SystemExit(f"PAUSE: {path} did not appear within {limit} seconds")
        time.sleep(0.01)
if os.environ.get("PAUSE"):
    paused = getattr(replay, os.environ["PAUSE"])
    def pause(*a, **k):
        d = os.environ["PAUSE_DIR"]
        open(os.path.join(d, "reached"), "w").close()
        until(os.path.join(d, "go"))
        return paused(*a, **k)
    setattr(replay, os.environ["PAUSE"], pause)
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
if os.environ.get("LOCK_CHECK"):
    lfd = real["open"](os.environ["LOCK_CHECK"], os.O_RDONLY | os.O_DIRECTORY)
    try:
        real["flock"](lfd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        print("LOCK free", file=sys.stderr)
    except BlockingIOError:
        print("LOCK held", file=sys.stderr)
    os.close(lfd)
sys.exit(code)
PY
# cmd COMMAND REPO TYPE [ARGS...]: eligibility, prepare, group or verify on day DAY (default 2027-07-16)
cmd() {
  local c="$1" repo="$2" type="$3"; shift 3
  run python3 "$T/drive.py" "$kit/tools" "${DAY:-2027-07-16}" "$c" --repo "$repo" --assessment "$type" "$@"
}
# bgrun NAME DAY ARGS...: the driver in the background, its output in $T/NAME.out and its exit code,
# when it ends, in $T/NAME.code; wait_for PATH [SECONDS]: a handshake, PATH waited for (default 60
# seconds; 1 when it never appears); outcome NAME: $out and $code from a background run
bgrun() {
  local n="$1" day="$2"; shift 2
  rm -f "$T/$n.out" "$T/$n.code"
  { c=0; python3 "$T/drive.py" "$kit/tools" "$day" "$@" >"$T/$n.out" 2>&1 || c=$?; echo $c >"$T/$n.code"; } &
}
wait_for() {
  local i=0 n=$(( ${2:-60} * 100 ))
  while [ ! -e "$1" ]; do i=$((i + 1)); [ $i -lt $n ] || return 1; sleep 0.01; done
}
outcome() { wait_for "$T/$1.code" 120 || echo 9 >"$T/$1.code"; out="$(cat "$T/$1.out")"; code="$(cat "$T/$1.code")"; }
# mode FILE: its permission bits, in octal
mode() { python3 -c 'import os, stat, sys; print(oct(stat.S_IMODE(os.stat(sys.argv[1]).st_mode)))' "$1"; }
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
  local id="$LAST/only"
  [ "$got" = "$want" ] && ok "$id" "  and no other reason" || ko "$id" "  reasons $got, expected $want: $out"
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
run "$fx/build.sh" "$E"; [ $code -eq 0 ] || { ko E-001 "the fixture does not build: $out"; exit 1; }
mkdir -p "$E/replay" "$T/store"
ST="$(cd "$T/store" && pwd -P)"; ER="$(cd "$E" && pwd -P)"
export STORE_WATCH="$ST" REPO_WATCH="$ER"
record "$E" D-14 "$ST"
snapshot "$E" observability input reference --supplied F-001,F-002
[ $code -eq 0 ] || { ko E-002 "the observability snapshot is not written: $out"; exit 1; }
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
  && ok E-003 "observability: eligibility writes the sheet: every reference finding once (F-001 to F-009), the supplied ones marked, nothing filled; no reference attribution record for a reference of one type; nothing stored and not the manifest changed" \
  || ko E-003 "observability: eligibility: $out"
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
python3 - "$T/out.log" <<'PY' && ok E-004 "  every stored file is verified (22 hashed) before the sheet is written" || ko E-004 "  order: $out"
import sys
lines = open(sys.argv[1]).read().splitlines()
content = [i for i, l in enumerate(lines) if l.startswith("CONTENT ") and ("/snapshot/" in l or "/reference/" in l)]
write = [i for i, l in enumerate(lines) if l.startswith("WRITE ")]
sys.exit(0 if len(content) == 22 and write and max(content) < min(write) else 1)
PY
schema_ok "$SH" replay-eligibility.schema.yml && ok E-005 "  the sheet eligibility writes validates against schemas/replay-eligibility.schema.yml" || ko E-005 "  schema: blank sheet"
cp "$SH" "$T/o-sheet-blank"

cmd eligibility "$E" observability
has RM20 "$SH: RM20 is already there" && unwritten && ok E-006 "observability: eligibility refuses to write over a sheet already there (RM20)" || ko E-006 "observability: second eligibility: $out"
only RM20
w "$SH"; mv "$SH" "$T/sheet-aside"
DENY_LSTAT="$SH" cmd eligibility "$E" observability
has RM09 "$SH: RM09 whether it is there cannot be checked" && unwritten \
  && ok E-007 "observability: eligibility refuses when the sheet's presence cannot be checked (RM09), never taken for absent" || ko E-007 "observability: eligibility lstat: $out"
only RM09
mv "$T/sheet-aside" "$SH"

cmd prepare "$E" observability
has RM15 "row 1 (F-003): eligibility is not filled" && unwritten && ! frozen_in "$M" \
  && ok E-008 "observability: prepare refuses a sheet not filled (RM15) and freezes nothing" || ko E-008 "observability: blank sheet: $out"
only RM15
cmd group "$E" observability
has RM19 "nothing is frozen" && sheetless && ok E-009 "observability: group refuses before the first prepare (RM19), reading neither file" || ko E-009 "observability: group before prepare: $out"
only RM19

fill "$SH" "$fx/reference.yml"; cp "$SH" "$T/o-sheet-filled"
schema_ok "$SH" replay-eligibility.schema.yml && ok E-010 "  the filled sheet validates against the schema" || ko E-010 "  schema: filled sheet"
# sheet_case NAME RULE TEXT PYTHON: the filled sheet changed by PYTHON, then prepare refuses with RULE
# and TEXT, freezes nothing and writes nothing
sheet_case() {
  cp "$T/o-sheet-filled" "$SH"; fill "$SH" "$fx/reference.yml" "$4"
  cmd prepare "$E" observability
  has "$2" "$3" && unwritten && ! frozen_in "$M" && ok "$ID" "observability: $1 refuses prepare ($2)" || ko "$ID" "observability: $1: $out"
  only "$2"
}
ID=E-011 sheet_case "a missing row" RM14 "F-005 has no row" 'doc["findings"] = [r for r in rows if r["id"] != "F-005"]'
ID=E-012 sheet_case "a duplicate row" RM14 "row 10 (F-003): F-003 has a row already (row 1 (F-003))" 'rows.append(dict(rows[0]))'
ID=E-013 sheet_case "an unknown id" RM14 "row 10 (F-099): F-099 is an unknown id here" 'rows.append(dict(rows[0], id="F-099"))'
ID=E-014 sheet_case "a supplied finding marked not supplied" RM14 "supplied is false, but the manifest has F-001 supplied" \
  'next(r for r in rows if r["id"] == "F-001")["supplied"] = False'
ID=E-015 sheet_case "a finding marked supplied that is not" RM14 "supplied is true, but the manifest has F-003 not supplied" \
  'rows[0]["supplied"] = True'
ID=E-016 sheet_case "an eligibility other than D10's" RM15 "row 1 (F-003): eligibility is 'maybe'" 'rows[0]["eligibility"] = "maybe"'
ID=E-017 sheet_case "an eligibility written as a boolean" RM15 "row 1 (F-003): eligibility is True" 'rows[0]["eligibility"] = True'
ID=E-018 sheet_case "an unavailable finding with no reason" RM15 "(F-007): eligibility unavailable needs a reason" \
  'next(r for r in rows if r["id"] == "F-007")["reason"] = None'
ID=E-019 sheet_case "an uncertain finding with no reason" RM15 "row 1 (F-003): eligibility uncertain needs a reason" 'rows[0]["eligibility"] = "uncertain"'
ID=E-020 sheet_case "a reason that is not text" RM15 "row 1 (F-003): reason is text, or null for an eligible finding; not 5" 'rows[0]["reason"] = 5'
ID=E-021 sheet_case "a reason still a template placeholder" RM15 "(F-007): reason is text, or null for an eligible finding; not '[why]'" \
  'next(r for r in rows if r["id"] == "F-007")["reason"] = "[why]"'
ID=E-022 sheet_case "the other type's sheet" RM13 "the sheet's assessment is 'sre', not observability" 'doc["assessment"] = "sre"'
ID=E-023 sheet_case "a sheet of another reference commit" RM13 "the sheet's reference_commit is" 'doc["reference_commit"] = doc["reference_commit"][::-1]'
ID=E-024 sheet_case "a row with a field the form does not have" RM13 "row 1: 'verdict' is not one of its fields" 'rows[0]["verdict"] = "confirmed"'
ID=E-025 sheet_case "a row without its reason field" RM13 "row 1 has no reason" 'del rows[0]["reason"]'
ID=E-026 sheet_case "a row whose id is not F-NNN" RM13 "row 1: id is a finding id F-NNN, not 'f-3'" 'rows[0]["id"] = "f-3"'
ID=E-027 sheet_case "supplied written as text" RM13 "row 1 (F-003): supplied is true or false, not 'false'" 'rows[0]["supplied"] = "false"'
ID=E-028 sheet_case "findings not a list" RM13 "findings is not a list of rows" 'doc["findings"] = {}'
ID=E-029 sheet_case "a sheet with a key the form does not have" RM13 "the sheet: 'notes' is not one of its fields" 'doc["notes"] = "x"'
# raw_case NAME RULE TEXT CONTENT: the sheet replaced by CONTENT (printf format)
raw_case() {
  w "$SH"; printf "$4" >"$SH"
  cmd prepare "$E" observability
  has "$2" "$3" && unwritten && ! frozen_in "$M" && ok "$ID" "observability: $1 refuses prepare ($2)" || ko "$ID" "observability: $1: $out"
  only "$2"
}
ID=E-030 raw_case "a sheet with a key given twice" RM13 "assessment is given twice" 'assessment: observability\nassessment: observability\n'
ID=E-031 raw_case "a sheet that is not YAML" RM13 "the sheet is not YAML" 'findings: [unclosed\n'
ID=E-032 raw_case "a sheet that is not UTF-8" RM13 "the sheet cannot be read" '\377\376\n'
w "$SH"; python3 - "$T/o-sheet-filled" >"$SH" <<'PY2'
import sys
t = open(sys.argv[1]).read()
assert "eligibility: eligible" in t
sys.stdout.write(t.replace("eligibility: eligible", "eligibility: !!bool maybe", 1))
PY2
cmd prepare "$E" observability
has RM15 "row 1 (F-003): eligibility is !!bool 'maybe' (not a bool)" && unwritten && ! frozen_in "$M" \
  && ok E-033 "observability: an eligibility its YAML tag cannot hold refuses prepare (RM15), never read as a value" || ko E-033 "observability: malformed tag: $out"
only RM15
w "$SH"; rm "$SH"
cmd prepare "$E" observability
has RM13 "there is no eligibility sheet" && unwritten && ok E-034 "observability: no sheet refuses prepare (RM13)" || ko E-034 "observability: no sheet: $out"
only RM13
cp "$T/o-sheet-filled" "$T/sheet-elsewhere"; ln -s "$T/sheet-elsewhere" "$SH"
cmd prepare "$E" observability
has RM09 "$SH: RM09 is not a regular file (a symbolic link is never followed)" && ! grep -q "^CONTENT .*sheet-elsewhere" <<<"$out" && sheetless && unwritten \
  && ok E-035 "observability: the sheet a symbolic link refuses (RM09); it is never followed" || ko E-035 "observability: sheet link: $out"
only RM09
rm "$SH"; mkdir "$SH"
cmd prepare "$E" observability
has RM09 "$SH: RM09 is not a regular file" && unwritten && ok E-036 "observability: the sheet a folder refuses (RM09)" || ko E-036 "observability: sheet folder: $out"
only RM09
rmdir "$SH"; cp "$T/o-sheet-filled" "$SH"
DENY_LSTAT="$SH" cmd prepare "$E" observability
has RM09 "$SH: RM09 whether it is there cannot be checked (Permission denied): never taken for absent" && sheetless && unwritten \
  && ok E-037 "observability: a sheet whose presence cannot be checked refuses (RM09), never taken for missing" || ko E-037 "observability: sheet lstat: $out"
only RM09
DENY_OPEN="$SH" cmd prepare "$E" observability
has RM09 "$SH: RM09 cannot be opened (Permission denied), though the check found it there" && unwritten \
  && ok E-038 "observability: a sheet that cannot be opened refuses (RM09), never taken for missing" || ko E-038 "observability: sheet open: $out"
only RM09
w "$AT"; printf 'rows: []\n' >"$AT"
cmd prepare "$E" observability
has RM16 "a reference attribution record is there, and the reference is of one type" && unwritten && ! frozen_in "$M" \
  && ok E-039 "observability: a reference attribution record for a reference of one type refuses prepare (RM16)" || ko E-039 "observability: record in single: $out"
only RM16
rm -f "$AT"

# ---- the first prepare freezes; group refuses after an edit ----
# The manifest swapped for a copy after verify read it, before the freeze replaces it.
cp "$T/o-sheet-filled" "$SH"; cp "$M" "$T/m-before-swap"
SWAP="$SH|$M|1|stat" cmd prepare "$E" observability
has RM21 "is not the manifest read (another file is there now)" && ! frozen_in "$M" && cmp -s "$M" "$T/m-before-swap" \
  && [ -z "$(find "$E/replay" -name '.freeze.*')" ] \
  && ok E-040 "observability: a manifest swapped between verify and the freeze refuses prepare (RM21); it is left as it was" || ko E-040 "observability: manifest swap: $out"
only RM21
rm -f "$M.swapped"; cp "$T/o-sheet-filled" "$SH"
cmd prepare "$E" observability
[ $code -eq 0 ] && grep -qF "eligibility frozen in replay/manifest.yml on 2027-07-16" <<<"$out" \
  && [ "$(grep '^WRITE ' <<<"$out" | grep -c "^WRITE $ER/replay/")" -eq 2 ] && [ "$(grep -c '^WRITE ' <<<"$out")" -eq 2 ] \
  && [ -z "$(find "$E/replay" -name '.freeze.*')" ] \
  && python3 - "$kit/tools" "$E" "$M" "$T/o-manifest" "$SH" <<'PY' \
  && ok E-041 "observability: the first prepare freezes the sheet's hash in the manifest (no reference attribution record: one type); the rest of the manifest is the snapshot's, read_manifest() takes it whole, nothing is written in the store" \
  || ko E-041 "observability: first prepare: $out"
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
schema_ok "$M" replay-manifest.schema.yml && ok E-042 "  the frozen manifest validates against schemas/replay-manifest.schema.yml" || ko E-042 "  schema: frozen manifest"
cp "$M" "$T/o-manifest-frozen"; cp -Rp "$ST" "$T/o-frozen-store"
ofrozen() {
  chmod -R u+w "$ST"; rm -rf "$ST"; cp -Rp "$T/o-frozen-store" "$ST"; cp "$T/o-manifest-frozen" "$M"; record "$E" D-14 "$ST"
}
cmd verify "$E" observability
[ $code -eq 0 ] && ok E-043 "  and verify still holds on the frozen manifest" || ko E-043 "  verify after the freeze: $out"
cmd prepare "$E" observability
[ $code -eq 0 ] && grep -qF "eligibility frozen on 2027-07-16: the sheet is the frozen one" <<<"$out" && unwritten && cmp -s "$M" "$T/o-manifest-frozen" \
  && ok E-044 "observability: a later prepare runs under the frozen hash and writes nothing" || ko E-044 "observability: second prepare: $out"
cmd group "$E" observability
[ $code -eq 0 ] && grep -qF "group: the eligibility sheet is the one frozen on 2027-07-16" <<<"$out" && unwritten \
  && ok E-045 "observability: group holds with the frozen sheet" || ko E-045 "observability: group: $out"
cmd eligibility "$E" observability
has RM20 "the sheet was frozen on 2027-07-16 by the first prepare" && unwritten && sheetless \
  && ok E-046 "observability: eligibility refuses once the sheet is frozen (RM20)" || ko E-046 "observability: eligibility after freeze: $out"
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
  && ok E-047 "observability: an edit of the sheet after the first prepare makes group refuse (RM18)" || ko E-047 "observability: group after edit: $out"
only RM18
cmd prepare "$E" observability
has RM18 "the eligibility sheet changed since the first prepare" && unwritten && cmp -s "$M" "$T/o-manifest-frozen" \
  && ok E-048 "  and prepare refuses too (RM18): both arms run under the frozen hash, never a new one" || ko E-048 "  prepare after edit: $out"
only RM18
ofrozen
w "$SH"; rm "$SH"
cmd group "$E" observability
has RM18 "the eligibility sheet frozen on 2027-07-16 is gone" && ok E-049 "observability: the frozen sheet deleted makes group refuse (RM18)" || ko E-049 "observability: sheet gone: $out"
only RM18
ofrozen
printf 'rows: []\n' >"$AT"
cmd group "$E" observability
has RM18 "the reference attribution record is there, and none was frozen" && ok E-050 "observability: a record added after a freeze of one type makes group refuse (RM18)" || ko E-050 "observability: record added: $out"
only RM18
ofrozen
DENY_OPEN="$SH" cmd group "$E" observability
has RM09 "$SH: RM09 cannot be opened (Permission denied)" && ok E-051 "observability: a frozen sheet that cannot be opened refuses group (RM09), never a pass" || ko E-051 "observability: group open denied: $out"
only RM09
# The stage-4 folder swapped after verify_store() checked it, before the frozen files are read: the
# folder read is the one verified. The swap comes at the stage-4 folder's last open of a group
# run, which reads one of the frozen files.
cmd group "$E" observability
n="$(grep -c "^STAT $S4$" <<<"$out")"
SWAP="$S4|$S4|$((n - 1))" cmd group "$E" observability
has RM09 "$S4 changed while it was checked" && grep -qE "^$S4/(eligibility|attribution)\.yml: RM09 " <<<"$out" && ! grep -q ": RM18 " <<<"$out" \
  && ok E-052 "observability: the stage-4 folder swapped between verify and the sheet's read refuses group (RM09)" || ko E-052 "observability: swap ($n): $out"
only RM09
ofrozen
# The sheet swapped for a copy (a new file) just after its check, before it is opened.
SWAP="$SH|$SH|1|stat" cmd group "$E" observability
has RM09 "$SH: RM09 is not the regular file the check found there" \
  && ok E-053 "observability: the sheet swapped between its check and its open refuses group (RM09)" || ko E-053 "observability: sheet swap: $out"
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
  has "$2" "$3" && sheetless && ! grep -q "^CONTENT $S4/" <<<"$out" && ok "$ID" "observability: $1 refuses ($2), before the store is read" || ko "$ID" "observability: $1: $out"
  only "$2"
}
ID=E-054 frozen_case "a freeze that is not a mapping" RM06 "frozen is not a mapping of date, sheet, attribution" 'm["frozen"] = "yes"'
ID=E-055 frozen_case "a freeze with a field the form does not have" RM06 "frozen: 'by' is not one of its fields" 'fz["by"] = "x"'
ID=E-056 frozen_case "a freeze without its attribution field" RM06 "frozen has no attribution" 'del fz["attribution"]'
ID=E-057 frozen_case "a freeze date YAML reads as a date" RM06 "frozen.date is datetime.date(2027, 7, 16)" 'fz["date"] = datetime.date(2027, 7, 16)'
ID=E-058 frozen_case "a frozen sheet hash in uppercase" RM06 "frozen.sheet: sha256 is not a 64-character lowercase hex hash" 'fz["sheet"]["sha256"] = fz["sheet"]["sha256"].upper()'
ID=E-059 frozen_case "a frozen sheet of the other type" RM05 "frozen sheet file is 'sre/stage-4/eligibility.yml'" 'fz["sheet"]["file"] = "sre/stage-4/eligibility.yml"'
ID=E-060 frozen_case "a frozen record for a reference of one type" RM06 "frozen reference attribution is a record, but the reference is of one type" \
  'fz["attribution"] = {"file": "stage-4/attribution.yml", "sha256": "a" * 64, "rows": []}'
ID=E-061 frozen_case "a frozen record file that is not the type's" RM05 "frozen attribution file is 'attribution-input.yml'" \
  'fz["attribution"] = {"file": "attribution-input.yml", "sha256": "a" * 64, "rows": []}'
ofrozen

# ---- one publication at a time: the engagement's lock (RM22, RS29) ----
# The commands that publish take an exclusive flock on the engagement repository's top folder and
# hold it from before the manifest is read until they publish. Races are made deterministic with the
# driver's handshakes: A stops inside the lock, after its checks, before it publishes (PAUSE); B is
# started then and found waiting for the lock (BUSY_FILE); only then is A let go.
# race NAME: a fresh handshake folder $P, its handshakes not yet failed (ready=1). setup ID WHY: a
# handshake that did not happen, reported under its own id (ID-setup), never under the
# assertion's: the assertions that depend on it are then not made (ready=0), so a setup failure
# is never counted as the result of the rule they check.
race() { P="$T/race-$1"; rm -rf "$P"; mkdir -p "$P"; ready=1; }
setup() { ko "$1-setup" "$2"; ready=0; }
opristine; cp "$T/o-sheet-filled" "$SH"
race same
PAUSE=replace_manifest PAUSE_DIR="$P" bgrun ra 2027-07-16 prepare --repo "$E" --assessment observability
wait_for "$P/reached" || setup E-119 "observability: the first prepare never reached its publication"
BUSY_FILE="$P/busy" bgrun rb 2027-07-16 prepare --repo "$E" --assessment observability
wait_for "$P/busy" 15 || setup E-120 "observability: the second prepare was never found waiting for the lock"
if [ $ready -eq 1 ]; then
  LOCK_WAIT=0.2 cmd prepare "$E" observability
  has RM22 "another replay command of this engagement holds its lock ($ER) and did not release it within 0.2 seconds" && unmanifested && unwritten \
    && ok E-119 "observability: prepare while another holds the engagement's lock refuses after its bounded wait (RM22), before the manifest is read, writing nothing" \
    || ko E-119 "observability: lock busy: $out"
  only RM22
fi
touch "$P/go"
outcome ra; oa="$out" ca=$code; outcome rb; ob="$out" cb=$code
if [ $ready -eq 1 ]; then
  [ $ca -eq 0 ] && [ $cb -eq 0 ] && grep -qF "eligibility frozen in replay/manifest.yml" <<<"$oa" \
    && grep -qF "eligibility frozen on 2027-07-16: the sheet is the frozen one" <<<"$ob" && ! grep -q "^WRITE " <<<"$ob" \
    && [ "$(printf '%s\n%s\n' "$oa" "$ob" | grep -c "^WRITE $ER/replay/manifest.yml$")" -eq 1 ] \
    && python3 - "$M" "$SH" <<'PY' \
    && ok E-120 "observability: two competing first prepares: the one that holds the lock freezes, the other waits for it, then runs under that freeze and writes nothing; one freeze" \
    || ko E-120 "observability: competing first prepares: A $ca: $oa / B $cb: $ob"
import hashlib, sys, yaml
fz = yaml.safe_load(open(sys.argv[1]))["frozen"]
assert fz["sheet"]["sha256"] == hashlib.sha256(open(sys.argv[2], "rb").read()).hexdigest(), fz
PY
  [ "$(mode "$M")" = 0o644 ] && ok E-121 "  the frozen manifest keeps the snapshot's mode, 0644" || ko E-121 "  mode $(mode "$M")"
fi

opristine; cp "$T/o-sheet-filled" "$SH"; cp "$M" "$T/m-unfrozen"
race edit
PAUSE=replace_manifest PAUSE_DIR="$P" bgrun ra 2027-07-16 prepare --repo "$E" --assessment observability
wait_for "$P/reached" || setup E-123 "observability: the first prepare never reached its publication"
python3 - "$SH" <<'PY'
import sys, yaml
p = sys.argv[1]; doc = yaml.safe_load(open(p))
r = next(r for r in doc["findings"] if r["id"] == "F-007"); r["eligibility"], r["reason"] = "eligible", None
open(p, "w").write(yaml.safe_dump(doc, sort_keys=False))
PY
BUSY_FILE="$P/busy" bgrun rb 2027-07-16 prepare --repo "$E" --assessment observability
wait_for "$P/busy" 15 || setup E-123 "observability: the second prepare was never found waiting for the lock"
touch "$P/go"
outcome ra; oa="$out" ca=$code; cp "$M" "$T/m-after-a"; outcome rb
if [ $ready -eq 1 ]; then
  [ $ca -eq 0 ] && has RM18 "the eligibility sheet changed since the first prepare" && unwritten && cmp -s "$M" "$T/m-after-a" \
    && python3 - "$M" "$T/o-sheet-filled" <<'PY' \
    && ok E-123 "observability: a prepare with a different eligibility, waiting while the first freezes, refuses under that freeze (RM18); the freeze is the first one's, unchanged" \
    || ko E-123 "observability: competing prepare, other eligibility: A $ca: $oa / B: $out"
import hashlib, sys, yaml
fz = yaml.safe_load(open(sys.argv[1]))["frozen"]
assert fz["sheet"]["sha256"] == hashlib.sha256(open(sys.argv[2], "rb").read()).hexdigest(), fz
PY
  only RM18
fi

opristine; cp "$T/o-sheet-filled" "$SH"
DENY_FLOCK=1 cmd prepare "$E" observability
has RM22 "cannot be locked (Operation not supported): flock is not supported there" && unmanifested && unwritten && ! frozen_in "$M" \
  && ok E-124 "observability: where flock is not supported prepare refuses (RM22), never run unlocked" || ko E-124 "observability: no flock: $out"
only RM22
w "$SH"; rm "$SH"
DENY_FLOCK=1 cmd eligibility "$E" observability
has RM22 "flock is not supported there" && unmanifested && unwritten && [ ! -e "$SH" ] \
  && ok E-125 "observability: and eligibility too (RM22)" || ko E-125 "observability: eligibility no flock: $out"
only RM22
cp "$T/o-sheet-filled" "$SH"
DENY_FLOCK=1 cmd group "$E" observability
has RM19 "nothing is frozen" && ok E-126 "observability: group, which publishes nothing, takes no lock" || ko E-126 "observability: group no flock: $out"
only RM19
cp "$M" "$T/m-keep"; chmod -R u+w "$ST"; mv "$ST" "$T/store-aside"; mkdir "$ST"; mv "$M" "$T/m-aside"
DENY_FLOCK=1 snapshot "$E" observability input reference --supplied F-001,F-002
has RS29 "flock is not supported there" && [ ! -e "$M" ] && [ -z "$(ls -A "$ST")" ] \
  && ok E-127 "observability: where flock is not supported snapshot refuses (RS29) and writes nothing" || ko E-127 "observability: snapshot no flock: $out"
only RS29
chmod -R u+w "$ST"; rm -rf "$ST"; mv "$T/store-aside" "$ST"; rm -f "$M"; mv "$T/m-aside" "$M"
# Where the system cannot lock at all, the command refuses: no fcntl module, or no way to open the
# folder without following a symbolic link.
opristine; cp "$T/o-sheet-filled" "$SH"
NO_FCNTL=1 cmd prepare "$E" observability
has RM22 "this system has no flock, so the engagement's replay lock cannot be held" && unmanifested && unwritten && ! frozen_in "$M" \
  && ok E-166 "observability: with no fcntl module prepare refuses (RM22), never run unlocked" || ko E-166 "observability: no fcntl: $out"
only RM22
NO_FCNTL=1 snapshot "$E" observability input reference --supplied F-001,F-002
has RS29 "this system has no flock" && unwritten && ok E-167 "  and snapshot refuses (RS29), writing nothing" || ko E-167 "  snapshot, no fcntl: $out"
only RS29
NO_DIR_FD=1 cmd prepare "$E" observability
has RM22 "this system cannot open a folder without following a symbolic link (O_NOFOLLOW, O_DIRECTORY and dir_fd), so the engagement's replay lock is not taken" \
  && unmanifested && unwritten && ! frozen_in "$M" \
  && ok E-168 "observability: without O_NOFOLLOW, O_DIRECTORY or dir_fd prepare refuses (RM22) before the lock" || ko E-168 "observability: no dir_fd: $out"
only RM22
NO_DIR_FD=1 snapshot "$E" observability input reference --supplied F-001,F-002
has RS29 "this system cannot open a folder without following a symbolic link" && unwritten \
  && ok E-169 "  and snapshot refuses (RS29), writing nothing" || ko E-169 "  snapshot, no dir_fd: $out"
only RS29

# A refusal under the lock releases it at once (LOCK_CHECK: in the same process, after the command).
opristine; cp "$T/o-sheet-filled" "$SH"; touch "$E/replay/.freeze.1.0a.partial"
LOCK_CHECK="$ER" cmd prepare "$E" observability
has RM07 ".freeze.1.0a.partial" && grep -qx "LOCK free" <<<"$out" && unwritten \
  && ok E-162 "observability: prepare refused by verification under the lock (RM07) releases the lock" || ko E-162 "observability: lock after a verification refusal: $out"
LOCK_CHECK="$ER" cmd eligibility "$E" observability
has RM07 ".freeze.1.0a.partial" && grep -qx "LOCK free" <<<"$out" && unwritten \
  && ok E-163 "  and eligibility too" || ko E-163 "  eligibility: $out"
rm -f "$E/replay/.freeze.1.0a.partial"; cp "$T/o-sheet-blank" "$SH"
LOCK_CHECK="$ER" cmd prepare "$E" observability
[ $code -eq 1 ] && grep -qE ": RM1[345] " <<<"$out" && grep -qx "LOCK free" <<<"$out" && unwritten \
  && ok E-164 "observability: prepare refused on the sheet under the lock releases it" || ko E-164 "observability: lock after a sheet refusal: $out"
cp "$T/o-sheet-filled" "$SH"
LOCK_CHECK="$ER" cmd prepare "$E" observability
[ $code -eq 0 ] && frozen_in "$M" && grep -qx "LOCK free" <<<"$out" \
  && ok E-165 "observability: a prepare that freezes releases the lock as it returns" || ko E-165 "observability: lock after a freeze: $out"

# hold FOLDER DIR: another process holds FOLDER's flock (DIR/held when it does) until DIR/go
cat >"$T/hold.py" <<'PY'
import fcntl, os, sys, time
fd = os.open(sys.argv[1], os.O_RDONLY | os.O_DIRECTORY)
fcntl.flock(fd, fcntl.LOCK_EX)
open(os.path.join(sys.argv[2], "held"), "w").close()
end = time.monotonic() + 60
while not os.path.exists(os.path.join(sys.argv[2], "go")) and time.monotonic() < end:
    time.sleep(0.01)
PY
hold() { python3 "$T/hold.py" "$1" "$2" & }
# withdraw RECORD: the leave withdrawn (withdrawn_ref filled)
withdraw() { python3 -c 'import sys; p = sys.argv[1]; t = open(p).read(); assert "withdrawn_ref: null" in t; open(p, "w").write(t.replace("withdrawn_ref: null", "withdrawn_ref: D-15"))' "$1"; }
# lockwait NAME REPO CHECK: snapshot ($c is snapshot) or $c, in the background, waiting for the lock
lockwait() {
  if [ $c = snapshot ]; then
    LOCK_CHECK="$3" BUSY_FILE="$P/busy" bgrun "$1" 2027-07-15 snapshot --repo "$2" --assessment observability --input-commit input \
      --reference-commit reference --reason-input "the last commit before stage 4 began drafting" \
      --reason-reference "the confirmation that closed that run" --supplied F-001,F-002
  else
    LOCK_CHECK="$3" BUSY_FILE="$P/busy" bgrun "$1" 2027-07-16 $c --repo "$2" --assessment observability
  fi
}
# The leave withdrawn while a command waits for the lock: the retention check runs again under the
# lock, and the command refuses before it reads a manifest or the store.
for c in prepare eligibility snapshot; do
  opristine; cp "$T/o-sheet-filled" "$SH"; before="$(fp "$ST"; shasum -a 256 "$M")"
  race "withdrawn-$c"
  hold "$ER" "$P"
  wait_for "$P/held" || setup "E-155-$c" "$c: the lock was never held"
  lockwait rb "$E" "$ER"
  wait_for "$P/busy" 15 || setup "E-155-$c" "$c was never found waiting for the lock"
  withdraw "$E/replay/retention.yml"
  touch "$P/go"
  outcome rb
  [ $ready -eq 1 ] || continue
  has RT10 "" && unmanifested && untouched && sheetless && unwritten && grep -qx "LOCK free" <<<"$out" \
    && [ "$before" = "$(fp "$ST"; shasum -a 256 "$M")" ] \
    && ok "E-155-$c" "observability: the leave withdrawn while $c waits for the lock: it refuses under the lock (RT10) before it reads a manifest or the store, and releases the lock" \
    || ko "E-155-$c" "observability: $c, leave withdrawn during the wait: $out"
  only RT10
done
opristine
# The leave changed while a command waits for the lock, and still holding (a later delete_by): the
# command goes on with the retention check made under the lock, never the one made before it.
for c in prepare eligibility; do
  opristine; cp "$T/o-sheet-filled" "$SH"
  [ $c = prepare ] || { w "$SH"; rm "$SH"; }   # eligibility writes the sheet, prepare freezes it
  race "refreshed-$c"
  hold "$ER" "$P"
  wait_for "$P/held" || setup "E-172-$c" "$c: the lock was never held"
  export RETENTION_LOG=1; lockwait rb "$E" "$ER"; unset RETENTION_LOG
  wait_for "$P/busy" 15 || setup "E-172-$c" "$c was never found waiting for the lock"
  python3 -c 'import sys; p = sys.argv[1]; t = open(p).read(); assert "delete_by: 2027-10-31" in t; open(p, "w").write(t.replace("delete_by: 2027-10-31", "delete_by: 2027-11-30"))' "$E/replay/retention.yml"
  touch "$P/go"
  outcome rb
  [ $ready -eq 1 ] || continue
  [ $code -eq 0 ] && grep -qx "RETENTION 1 delete_by 2027-10-31" <<<"$out" && grep -qx "RETENTION 2 delete_by 2027-11-30" <<<"$out" \
    && grep -qx "USED 2 delete_by 2027-11-30" <<<"$out" && ! grep "^USED " <<<"$out" | grep -qvx "USED 2 delete_by 2027-11-30" \
    && grep -qx "LOCK free" <<<"$out" \
    && ok "E-172-$c" "observability: the leave changed while $c waits for the lock, still holding: it goes on with the retention check made under the lock (its later delete_by), never the one before" \
    || ko "E-172-$c" "observability: $c, leave changed during the wait: $out"
done
opristine

# The repository relinked, or another folder put at its path, while a command waits for the lock:
# it refuses, never processing a folder other than the one it locked.
E2="$T/eng-relinked"; rm -rf "$E2"; cp -Rp "$E" "$E2"; E2R="$(cd "$E2" && pwd -P)"; L="$T/eng-link"
for c in prepare snapshot; do
  opristine; cp "$T/o-sheet-filled" "$SH"; before="$(fp "$ST"; fp "$E/replay"; fp "$E2/replay")"
  rm -f "$L"; ln -s "$E" "$L"
  [ $c = snapshot ] && rule=RS29 || rule=RM22
  race "relink-$c"
  hold "$ER" "$P"
  wait_for "$P/held" || setup "E-158-$c" "$c: the lock was never held"
  lockwait rb "$L" "$ER"
  wait_for "$P/busy" 15 || setup "E-158-$c" "$c was never found waiting for the lock"
  rm "$L"; ln -s "$E2" "$L"
  touch "$P/go"
  outcome rb
  [ $ready -eq 1 ] || continue
  has $rule "the engagement repository is now $E2R, and the engagement's lock is held on $ER (found after the lock was taken)" && unmanifested && untouched \
    && unwritten && grep -qx "LOCK free" <<<"$out" && [ "$before" = "$(fp "$ST"; fp "$E/replay"; fp "$E2/replay")" ] \
    && ok "E-158-$c" "observability: the repository path relinked to another repository while $c waits for the lock: it refuses ($rule), processing neither" \
    || ko "E-158-$c" "observability: $c, relinked during the wait: $out"
  only $rule
done
E3="$T/eng-replaced"
for c in prepare snapshot; do
  opristine; cp "$T/o-sheet-filled" "$SH"
  rm -rf "$E3" "$E3-old"; cp -Rp "$E" "$E3"; E3R="$(cd "$E3" && pwd -P)"; before="$(fp "$ST")"
  [ $c = snapshot ] && rule=RS29 || rule=RM22
  race "replace-$c"
  hold "$E3R" "$P"
  wait_for "$P/held" || setup "E-160-$c" "$c: the lock was never held"
  lockwait rb "$E3" "$E3-old"
  wait_for "$P/busy" 15 || setup "E-160-$c" "$c was never found waiting for the lock"
  mv "$E3" "$E3-old"; cp -Rp "$E3-old" "$E3"; after_copy="$(fp "$E3/replay")"
  touch "$P/go"
  outcome rb
  [ $ready -eq 1 ] || continue
  has $rule "$E3R is not the folder the engagement's lock is held on (another folder is there now; found after the lock was taken)" \
    && ! grep -q "^CONTROL open .*/replay/manifest\.yml$" <<<"$out" && untouched && grep -qx "LOCK free" <<<"$out" \
    && [ "$before" = "$(fp "$ST")" ] && [ "$after_copy" = "$(fp "$E3/replay")" ] \
    && ok "E-160-$c" "observability: another folder put at the repository's path while $c waits for the lock: it refuses ($rule), processing neither" \
    || ko "E-160-$c" "observability: $c, replaced during the wait: $out"
  only $rule
done
# snapshot looks again after its boundary checks and once more just before it publishes: another
# folder put at the path while it runs refuses there (RS29), and nothing is written.
for x in "check_boundaries E-159 after the boundary checks" "manifest E-161 before publishing"; do
  set -- $x; fn=$1 id=$2; shift 2; when="$*"
  opristine; chmod -R u+w "$ST"; mv "$ST" "$T/store-aside"; mkdir "$ST"
  rm -rf "$E3" "$E3-old"; cp -Rp "$E" "$E3"; rm "$E3/replay/manifest.yml"; E3R="$(cd "$E3" && pwd -P)"
  race "late-$fn"
  LOCK_CHECK="$E3-old" PAUSE=$fn PAUSE_DIR="$P" bgrun rb 2027-07-15 snapshot --repo "$E3" --assessment observability --input-commit input \
    --reference-commit reference --reason-input "the last commit before stage 4 began drafting" \
    --reason-reference "the confirmation that closed that run" --supplied F-001,F-002
  wait_for "$P/reached" || setup "$id" "snapshot never reached $fn"
  mv "$E3" "$E3-old"; cp -Rp "$E3-old" "$E3"
  touch "$P/go"
  outcome rb
  if [ $ready -eq 1 ]; then
    has RS29 "$E3R is not the folder the engagement's lock is held on (another folder is there now; found $when)" \
      && [ -z "$(ls -A "$ST")" ] && [ ! -e "$E3/replay/manifest.yml" ] && [ ! -e "$E3-old/replay/manifest.yml" ] && grep -qx "LOCK free" <<<"$out" \
      && ok "$id" "observability: another folder put at the repository's path while snapshot runs is found $when: it refuses (RS29), writing nothing" \
      || ko "$id" "observability: snapshot, replaced while it ran ($fn): $out"
    only RS29
  fi
  chmod -R u+w "$ST"; rm -rf "$ST"; mv "$T/store-aside" "$ST"
done
# The path given relinked while snapshot runs, after it locked: the boundary checks and the
# publication use the root it validated and locked, never the path again.
opristine; chmod -R u+w "$ST"; mv "$ST" "$T/store-aside"; mkdir "$ST"
rm -rf "$E3" "$E2"; cp -Rp "$E" "$E3"; cp -Rp "$E" "$E2"; rm "$E3/replay/manifest.yml" "$E2/replay/manifest.yml"
rm -f "$L"; ln -s "$E3" "$L"
race "relink-run"
PAUSE=check_boundaries PAUSE_DIR="$P" bgrun rb 2027-07-15 snapshot --repo "$L" --assessment observability --input-commit input \
  --reference-commit reference --reason-input "the last commit before stage 4 began drafting" \
  --reason-reference "the confirmation that closed that run" --supplied F-001,F-002
wait_for "$P/reached" || setup E-171 "snapshot never reached its boundary checks"
rm "$L"; ln -s "$E2" "$L"
touch "$P/go"
outcome rb
[ $ready -eq 1 ] && { [ $code -eq 0 ] && [ -e "$E3/replay/manifest.yml" ] && [ ! -e "$E2/replay/manifest.yml" ] && [ -n "$(ls -A "$ST")" ] \
  && ok E-171 "observability: the path given relinked while snapshot runs: it reads and publishes in the repository it validated and locked" \
  || ko E-171 "observability: snapshot, relinked while it ran: $out"; }
chmod -R u+w "$ST"; rm -rf "$ST"; mv "$T/store-aside" "$ST"
rm -rf "$E2" "$E3" "$E3-old" "$L"
# Two snapshots of one type: the one that holds the lock publishes; the other, waiting, then finds
# the snapshot written and refuses (RS09), writing nothing.
opristine; chmod -R u+w "$ST"; mv "$ST" "$T/store-aside"; mkdir "$ST"; mv "$M" "$T/m-aside"
race snapshots
for n in ra rb; do
  if [ $n = ra ]; then export PAUSE=write_snapshot PAUSE_DIR="$P"; else unset PAUSE PAUSE_DIR; export BUSY_FILE="$P/busy"; fi
  bgrun $n 2027-07-15 snapshot --repo "$E" --assessment observability --input-commit input --reference-commit reference \
    --reason-input "the last commit before stage 4 began drafting" --reason-reference "the confirmation that closed that run" \
    --supplied F-001,F-002
  [ $n = rb ] || wait_for "$P/reached" || setup E-170 "the first snapshot never reached its publication"
done
unset BUSY_FILE
wait_for "$P/busy" 15 || setup E-170 "the second snapshot was never found waiting for the lock"
touch "$P/go"
outcome ra; oa="$out" ca=$code; outcome rb
[ $ready -eq 1 ] && { [ $ca -eq 0 ] && grep -qF "manifest: $ER/replay/manifest.yml" <<<"$oa" && has RS09 "the store already holds" \
  && has RS10 "replay/manifest.yml already exists" && unwritten && [ -e "$M" ] \
  && ok E-170 "observability: two competing snapshots: the one that holds the lock publishes, the other waits, then refuses on that snapshot (RS09), writing nothing" \
  || ko E-170 "observability: competing snapshots: A $ca: $oa / B $code: $out"
only RS09 RS10; }
chmod -R u+w "$ST"; rm -rf "$ST"; mv "$T/store-aside" "$ST"; rm -f "$M"; mv "$T/m-aside" "$M"

# The manifest's mode: the freeze keeps it, never broadens it.
opristine; cp "$T/o-sheet-filled" "$SH"; chmod 0640 "$M"
cmd prepare "$E" observability
[ $code -eq 0 ] && frozen_in "$M" && [ "$(mode "$M")" = 0o640 ] \
  && ok E-128 "observability: the freeze keeps a mode a person narrowed (0640), never broadens it" || ko E-128 "observability: mode: $(mode "$M"): $out"

# ---- the freeze cannot be written (RM21): the manifest is kept ----
# wcase ID NAME VARS...: prepare with the driver's VARS (deny hooks); RM21, the manifest as it was,
# no temporary file left
wcase() {
  local id="$1" name="$2"; shift 2
  opristine; cp "$T/o-sheet-filled" "$SH"; cp "$M" "$T/m-before"
  env "$@" python3 "$T/drive.py" "$kit/tools" 2027-07-16 prepare --repo "$E" --assessment observability >"$T/w.out" 2>&1 && code=0 || code=$?
  out="$(cat "$T/w.out")"
  has RM21 "the freeze cannot be written" && grep -qF "the manifest is as it was; its temporary file is removed" <<<"$out" \
    && cmp -s "$M" "$T/m-before" && [ -z "$(find "$E/replay" -name '.freeze.*')" ] \
    && ok "$id" "observability: $name: prepare refuses (RM21), exit 1, the manifest as it was, no temporary file left" || ko "$id" "observability: $name: $out"
  only RM21
}
wcase E-129 "the temporary manifest cannot be created" DENY_WRITE="$ER/replay/.freeze.*"
wcase E-130 "the temporary manifest cannot be written" DENY_FDWRITE="$ER/replay/.freeze.*"
wcase E-131 "the temporary manifest cannot be flushed" DENY_FSYNC="$ER/replay/.freeze.*"
wcase E-132 "the rename over the manifest fails" DENY_RENAME="$ER/replay/manifest.yml"
# The manifest swapped for a copy just after the first identity check, while the temporary file is
# written: the check just before the rename finds it (RM21). The swap point is the n-th look at the
# manifest's path; the one that comes after the temporary file was made is searched for.
caught=""
for n in 1 2 3 4 5 6 7 8; do
  opristine; cp "$T/o-sheet-filled" "$SH"; rm -f "$M.swapped"
  SWAP="$ER/replay/manifest.yml|$ER/replay/manifest.yml|$n|stat" cmd prepare "$E" observability
  if has RM21 "is not the manifest read (another file is there now)" && grep -q "^WRITE $ER/replay/\.freeze\." <<<"$out"; then caught=$n; break; fi
done
[ -n "$caught" ] && ! frozen_in "$M" && [ -z "$(find "$E/replay" -name '.freeze.*')" ] \
  && ok E-149 "observability: a manifest swapped after the temporary file is made is found just before the rename (RM21); the copy is left as it was, no temporary file" \
  || ko E-149 "observability: late swap not found: $out"
only RM21
rm -f "$M.swapped"
# The temporary file cannot be removed after a failure: it is named, never a claim of a full rollback;
# the next prepare (under the lock) refuses while it is there (RM07); verify and group ignore it.
opristine; cp "$T/o-sheet-filled" "$SH"; cp "$M" "$T/m-before"
DENY_RENAME="$ER/replay/manifest.yml" DENY_UNLINK="$ER/replay/.freeze.*" cmd prepare "$E" observability
left="$(find "$ER/replay" -name '.freeze.*.partial')"
has RM21 "its temporary file could not be removed and is left: $left: delete it" && [ -n "$left" ] && cmp -s "$M" "$T/m-before" \
  && ! grep -qF "temporary file is removed" <<<"$out" \
  && ok E-133 "observability: a temporary file that cannot be removed is reported as left (RM21), never as removed" || ko E-133 "observability: cleanup fails: $out"
only RM21
cmd prepare "$E" observability
has RM07 "$left: RM07 a temporary file of a freeze that failed or was interrupted" && unwritten && ! frozen_in "$M" \
  && ok E-134 "observability: the next prepare refuses while it is left (RM07)" || ko E-134 "observability: leftover: $out"
only RM07
cmd verify "$E" observability; c1=$code
cmd group "$E" observability
[ $c1 -eq 0 ] && has RM19 "nothing is frozen" && ok E-135 "  verify and group, which hold no lock, ignore it: the manifest beside it is the one that counts" || ko E-135 "  leftover, verify $c1 / group: $out"
rm -f "$left"
cmd prepare "$E" observability
[ $code -eq 0 ] && frozen_in "$M" && ok E-136 "  deleted, prepare freezes" || ko E-136 "  after deleting: $out"

# ---- first the retention check, then verify_store() ----
for c in eligibility prepare group; do
  opristine; cp "$T/o-sheet-filled" "$SH"
  DAY=2027-11-01 cmd "$c" "$E" observability
  has RT09 "after delete_by" && untouched && unmanifested && unwritten \
    && ok "E-062-$c" "observability: $c after delete_by refuses with the retention check (RT09) before the manifest or the store is read" || ko "E-062-$c" "observability: $c RT09: $out"
  only RT09
  record "$E" D-14 "$ST" "assessments: [sre]"
  cmd "$c" "$E" observability
  has RT15 "the leave does not cover observability" && untouched && unmanifested && unwritten \
    && ok "E-063-$c" "observability: $c under a leave for SRE alone refuses (RT15) before anything is read" || ko "E-063-$c" "observability: $c RT15: $out"
  only RT15
  record "$E" D-14 "$ST"
  w "$S4/snapshot/assessment/scan.md"; printf ' ' >>"$S4/snapshot/assessment/scan.md"
  cmd "$c" "$E" observability
  # prepare checks the sheet before any stored file is hashed (story 3.1: no client payload
  # before the eligibility gate), then refuses in verify_payload(); the others never read it.
  has RM11 "$S4/snapshot/assessment/scan.md: RM11 changed" && { [ "$c" = prepare ] || sheetless; } && unwritten \
    && ok "E-064-$c" "observability: $c on a store whose snapshot changed refuses (RM11), nothing written; eligibility and group never read the sheet, prepare reads it first (its gate)" || ko "E-064-$c" "observability: $c RM11: $out"
  only RM11
done
opristine

# ---- the SRE fixture ----
S="$T/sre"
run "$fx/build.sh" --engagement sre "$S"; [ $code -eq 0 ] || { ko E-065 "the SRE fixture does not build: $out"; exit 1; }
mkdir -p "$S/replay" "$T/store-sre"
SS="$(cd "$T/store-sre" && pwd -P)"; SR="$(cd "$S" && pwd -P)"
export STORE_WATCH="$SS" REPO_WATCH="$SR"
record "$S" D-11 "$SS" "assessments: [sre]"
snapshot "$S" sre input reference --supplied F-001,F-002
[ $code -eq 0 ] || { ko E-066 "the SRE snapshot is not written: $out"; exit 1; }
SM="$S/replay/sre/manifest.yml" SSH="$SS/sre/stage-4/eligibility.yml"
cmd eligibility "$S" sre
[ $code -eq 0 ] && [ "$(grep '^WRITE ' <<<"$out")" = "WRITE $SSH" ] && [ ! -e "$SS/sre/stage-4/attribution.yml" ] && [ ! -e "$SS/stage-4" ] \
  && python3 - "$SSH" "$fx/sre/reference.yml" <<'PY' \
  && ok E-067 "sre: eligibility writes the SRE sheet in sre/stage-4/, every reference finding once, the supplied ones marked" || ko E-067 "sre: eligibility: $out"
import sys, yaml
sheet, truth = yaml.safe_load(open(sys.argv[1])), yaml.safe_load(open(sys.argv[2]))["findings"]
rows = sheet["findings"]
assert sheet["assessment"] == "sre" and sorted(r["id"] for r in rows) == sorted(truth), rows
assert all(r["supplied"] == truth[r["id"]]["supplied"] for r in rows)
PY
cp "$SSH" "$T/s-blank"
fill "$SSH" "$fx/sre/reference.yml" 'doc["findings"] = [r for r in rows if r["id"] != "F-004"]'
cmd prepare "$S" sre
has RM14 "F-004 has no row" && unwritten && ! frozen_in "$SM" && ok E-068 "sre: a missing row refuses prepare (RM14)" || ko E-068 "sre: missing row: $out"
only RM14
cp "$T/s-blank" "$SSH"; fill "$SSH" "$fx/sre/reference.yml" 'rows.append(dict(rows[2]))'
cmd prepare "$S" sre
has RM14 "F-005 has a row already" && unwritten && ok E-069 "sre: a duplicate row refuses prepare (RM14)" || ko E-069 "sre: duplicate: $out"
only RM14
cp "$T/s-blank" "$SSH"; fill "$SSH" "$fx/sre/reference.yml" 'rows.append(dict(rows[0], id="F-077"))'
cmd prepare "$S" sre
has RM14 "F-077 is an unknown id here" && unwritten && ok E-070 "sre: an unknown id refuses prepare (RM14)" || ko E-070 "sre: unknown: $out"
only RM14
cp "$T/s-blank" "$SSH"; fill "$SSH" "$fx/sre/reference.yml"
cmd prepare "$S" sre
[ $code -eq 0 ] && frozen_in "$SM" && python3 - "$SM" "$SSH" <<'PY' && ok E-071 "sre: the first prepare freezes the SRE sheet's hash in replay/sre/manifest.yml" || ko E-071 "sre: prepare: $out"
import hashlib, sys, yaml
fz = yaml.safe_load(open(sys.argv[1]))["frozen"]
assert fz["sheet"] == {"file": "sre/stage-4/eligibility.yml", "sha256": hashlib.sha256(open(sys.argv[2], "rb").read()).hexdigest()}
assert fz["attribution"] is None
PY
cmd group "$S" sre
[ $code -eq 0 ] && ok E-072 "sre: group holds with the frozen sheet" || ko E-072 "sre: group: $out"
printf '# a note added after the run\n' >>"$SSH"
cmd group "$S" sre
has RM18 "$SSH: RM18 the eligibility sheet changed since the first prepare" && ok E-073 "sre: an edit after the first prepare makes group refuse (RM18)" || ko E-073 "sre: edit: $out"
only RM18

# ---- the combined engagement ----
C="$T/combined"
run "$fx/build.sh" --engagement combined "$C"; [ $code -eq 0 ] || { ko E-074 "the combined fixture does not build: $out"; exit 1; }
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
[ $code -eq 0 ] || { ko E-075 "combined: the observability snapshot is not written: $out"; exit 1; }
snapshot "$C" sre sre-input sre-reference
[ $code -eq 0 ] || { ko E-076 "combined: the SRE snapshot is not written: $out"; exit 1; }
CM="$C/replay/manifest.yml" CSM="$C/replay/sre/manifest.yml" C4="$CS/sre/stage-4"
CSH="$C4/eligibility.yml" CAT="$C4/attribution.yml"
BD="$(git -C "$C" rev-parse 'both-drafting^{commit}')" SI="$(git -C "$C" rev-parse 'sre-input^{commit}')"
obs_before="$(fp "$CS/stage-4"; shasum -a 256 "$CM")"
cmd eligibility "$C" sre
[ $code -eq 0 ] && [ "$(grep '^WRITE ' <<<"$out" | tr '\n' ' ')" = "WRITE $CSH WRITE $CAT " ] \
  && [ "$obs_before" = "$(fp "$CS/stage-4"; shasum -a 256 "$CM")" ] \
  && python3 - "$CSH" "$CAT" "$BD" <<'PY' \
  && ok E-077 "combined: SRE eligibility writes the sheet (F-010 to F-018, then the unattributed F-019 and F-020) and the reference attribution record, a row for each unattributed finding new at the reference with its creation commit; the observability type's manifest and store folder are left as they were" \
  || ko E-077 "combined: eligibility: $out"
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
  && ok E-078 "combined: observability eligibility (its reference of one type) writes its sheet alone, in stage-4/" || ko E-078 "combined: obs eligibility: $out"
rm -f "$CS/stage-4/eligibility.yml"

# The reference attribution record refuses on the input record's row checks (RM16).
# record_case NAME TEXT PYTHON: the filled record changed by PYTHON (doc, rows r), then prepare
record_case() {
  cp "$T/c-sheet-filled" "$CSH"; cp "$T/c-record-blank" "$CAT"; fill_record "$CAT" "$fx/combined/attribution.yml" "$3"
  cmd prepare "$C" sre
  has RM16 "$2" && unwritten && ! frozen_in "$CSM" && ok "$ID" "combined: a reference attribution record with $1 refuses prepare (RM16)" || ko "$ID" "combined: record, $1: $out"
  only RM16
}
ID=E-079 record_case "a duplicate row" "row 3 (F-019): F-019 has a row already: one row per finding" 'r.append(dict(r[0]))'
ID=E-080 record_case "an unknown id" "row 3 (F-099): F-099 is an unknown id here: it is not a finding new at the reference" 'r.append(dict(r[0], id="F-099"))'
ID=E-081 record_case "a row for a finding the history settles" "row 3 (F-010): F-010 is an unknown id here: its provenance is settled by the history" \
  'r.append(dict(r[0], id="F-010"))'
ID=E-082 record_case "a row for a context finding of the input" "row 3 (F-003): F-003 is an unknown id here: it is not a finding new at the reference" \
  'r.append(dict(r[0], id="F-003"))'
ID=E-083 record_case "an invalid type" "row 1 (F-019): type 'both' is not one of observability, sre, unresolved" 'r[0]["type"] = "both"'
ID=E-084 record_case "a missing field" "row 2 (F-020): actor is missing or empty" 'del r[1]["actor"]'
ID=E-085 record_case "a field the row does not have" "row 1 (F-019): 'verdict' is not a field of a row" 'r[0]["verdict"] = "confirmed"'
ID=E-086 record_case "a creation commit that differs from the manifest's" "creation_commit '$SI' is not F-019's creation commit" "r[0]['creation_commit'] = '$SI'"
ID=E-087 record_case "a creation commit given as a tag" "creation_commit 'both-drafting' is not F-019's creation commit" 'r[0]["creation_commit"] = "both-drafting"'
ID=E-088 record_case "a missing row" "F-020 is unattributed at the reference (created at $BD" 'del r[1]'
ID=E-089 record_case "a date that is not a calendar date" "row 1 (F-019): reason and actor are text and date YYYY-MM-DD" 'r[0]["date"] = "2027-02-30"'
cp "$T/c-sheet-filled" "$CSH"; printf 'rows:\n  - id: F-019\nrows: []\n' >"$CAT"
cmd prepare "$C" sre
has RM16 "rows is given twice" && unwritten && ok E-090 "combined: a reference attribution record with a key given twice refuses prepare (RM16)" || ko E-090 "combined: record key twice: $out"
only RM16
printf 'rows: [unclosed\n' >"$CAT"
cmd prepare "$C" sre
has RM16 "the reference attribution record cannot be used: it is not YAML" && unwritten && ok E-091 "combined: a reference attribution record that is not YAML refuses prepare (RM16)" || ko E-091 "combined: record YAML: $out"
only RM16
rm "$CAT"
cmd prepare "$C" sre
has RM16 "there is no reference attribution record, and the reference is combined" && unwritten \
  && ok E-092 "combined: no reference attribution record refuses prepare (RM16)" || ko E-092 "combined: no record: $out"
only RM16
cp "$T/c-record-filled" "$T/record-elsewhere"; ln -s "$T/record-elsewhere" "$CAT"
cmd prepare "$C" sre
has RM09 "$CAT: RM09 is not a regular file (a symbolic link is never followed)" && ! grep -q "^CONTENT .*record-elsewhere" <<<"$out" && unwritten \
  && ok E-093 "combined: the reference attribution record a symbolic link refuses (RM09); it is never followed" || ko E-093 "combined: record link: $out"
only RM09
rm "$CAT"
# Stop at the first phase that refuses: a bad record stops prepare before the sheet is checked.
cp "$T/c-sheet-blank" "$CSH"; cp "$T/c-record-blank" "$CAT"
cmd prepare "$C" sre
has RM16 "row 1 (F-019): type is missing or empty" && ! grep -q ": RM15 " <<<"$out" && ! grep -q "^CONTROL open $CR/replay/manifest.yml$" <<<"$out" \
  && ok E-094 "combined: a record not filled refuses (RM16) and stops there: the sheet, not filled either, is not checked" || ko E-094 "combined: phases: $out"
only RM16

# The sheet against the record: the population is the reference findings and the unattributed ones
# the record gives to the type.
# csheet_case NAME RULE TEXT SHEET-PYTHON [RECORD-PYTHON]
csheet_case() {
  cp "$T/c-sheet-blank" "$CSH"; cp "$T/c-record-blank" "$CAT"
  fill "$CSH" "$fx/combined/reference.yml" "$4"; fill_record "$CAT" "$fx/combined/attribution.yml" "${5:-pass}"
  cmd prepare "$C" sre
  has "$2" "$3" && unwritten && ! frozen_in "$CSM" && ! grep -q "^CONTROL open $CR/replay/manifest.yml$" <<<"$out" \
    && ok "$ID" "combined: $1 refuses prepare ($2); the other type's manifest is not read" || ko "$ID" "combined: $1: $out"
  only "$2"
}
ID=E-095 csheet_case "a row kept for F-020, which the record leaves unresolved" RM14 \
  "F-020 is not in the sre reference population: the reference attribution record gives it to unresolved; delete its row" \
  'rows.append({"id": "F-020", "supplied": False, "eligibility": "eligible", "reason": None})'
ID=E-096 csheet_case "no row for F-019, which the record gives to SRE" RM14 "F-019 has no row" \
  'doc["findings"] = [x for x in rows if x["id"] != "F-019"]'
ID=E-097 csheet_case "a row for F-019 when the record gives it to observability" RM14 \
  "F-019 is not in the sre reference population: the reference attribution record gives it to observability" "pass" 'r[0]["type"] = "observability"'
ID=E-098 csheet_case "a row for a context finding" RM14 "F-003 is an unknown id here" \
  'rows.append({"id": "F-003", "supplied": False, "eligibility": "eligible", "reason": None})'

# The first prepare freezes both.
filled
cmd prepare "$C" sre
[ $code -eq 0 ] && grep -qF "eligibility frozen in replay/sre/manifest.yml on 2027-07-16" <<<"$out" && grep -qF "F-019 sre, F-020 unresolved" <<<"$out" \
  && [ "$obs_before" = "$(fp "$CS/stage-4"; shasum -a 256 "$CM")" ] \
  && python3 - "$kit/tools" "$C" "$CSM" "$T/c-csm" "$CSH" "$CAT" "$BD" <<'PY' \
  && ok E-099 "combined: the first SRE prepare freezes the sheet's and the reference attribution record's hashes, and the record's rows, in replay/sre/manifest.yml; the observability type is left as it was" \
  || ko E-099 "combined: first prepare: $out"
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
schema_ok "$CSM" replay-manifest.schema.yml && ok E-100 "  the frozen SRE manifest validates against the schema" || ko E-100 "  schema: frozen SRE manifest"
cp "$CSM" "$T/c-csm-frozen"; cp -Rp "$CS" "$T/c-frozen-store"
cfrozen() {
  chmod -R u+w "$CS"; rm -rf "$CS"; cp -Rp "$T/c-frozen-store" "$CS"; cp "$T/c-csm-frozen" "$CSM"; cp "$T/c-cm" "$CM"
  record "$C" D-22 "$CS" "assessments: [observability, sre]"
}
cmd group "$C" sre
[ $code -eq 0 ] && grep -qF "the eligibility sheet and the reference attribution record are the ones frozen on 2027-07-16" <<<"$out" \
  && ok E-101 "combined: group holds with both files frozen" || ko E-101 "combined: group: $out"
cmd verify "$C" sre
[ $code -eq 0 ] && ok E-102 "  and verify still holds on the frozen SRE manifest" || ko E-102 "  verify: $out"
fill_record "$CAT" "$fx/combined/attribution.yml" 'r[1]["type"] = "sre"'
cmd group "$C" sre
has RM18 "$CAT: RM18 the reference attribution record changed since the first prepare (2027-07-16)" && ! grep -q "$CSH: RM18" <<<"$out" \
  && ok E-103 "combined: a change to the reference attribution record after the first prepare makes group refuse (RM18)" || ko E-103 "combined: record changed: $out"
only RM18
cmd prepare "$C" sre
has RM18 "the reference attribution record changed since the first prepare" && unwritten && cmp -s "$CSM" "$T/c-csm-frozen" \
  && ok E-104 "  and prepare refuses too (RM18)" || ko E-104 "  prepare after the record changed: $out"
only RM18
cfrozen
w "$CAT"; rm "$CAT"
cmd group "$C" sre
has RM18 "the reference attribution record frozen on 2027-07-16 is gone" && ok E-105 "combined: the frozen record deleted makes group refuse (RM18)" || ko E-105 "combined: record gone: $out"
only RM18
cfrozen
fill "$CSH" "$fx/combined/reference.yml" 'rows[0]["eligibility"] = "unavailable"; rows[0]["reason"] = "on second thought"'
cmd group "$C" sre
has RM18 "$CSH: RM18 the eligibility sheet changed since the first prepare" && ok E-106 "combined: the SRE sheet edited after the first prepare makes group refuse (RM18)" || ko E-106 "combined: sheet changed: $out"
only RM18
cfrozen

# ---- the frozen rows, the frozen record and the frozen sheet agree (RM23) ----
# The other type reads the manifest's frozen rows alone; where the record file is there, its rows
# must be those rows, and the frozen sheet must hold against them.
# fzedit PYTHON: the frozen SRE manifest changed by PYTHON (m, fz, rows; h(path) a file's SHA-256)
fzedit() {
  python3 - "$CSM" "$1" "$CAT" <<'PY'
import hashlib, sys, yaml
p = sys.argv[1]; m = yaml.safe_load(open(p)); fz = m["frozen"]; rows = fz["attribution"]["rows"]
h = lambda q: hashlib.sha256(open(q, "rb").read()).hexdigest()  # noqa: E731
exec(sys.argv[2])
open(p, "w").write(yaml.safe_dump(m, sort_keys=False, allow_unicode=True, width=10000))
PY
}
cfrozen
fzedit 'rows[1]["type"] = "sre"'
cmd group "$C" sre
has RM23 "$CAT: RM23 F-020: the manifest's frozen row is" && grep -qF "'type': 'sre'" <<<"$out" && grep -qF "'type': 'unresolved'" <<<"$out" \
  && ok E-137 "combined: frozen rows that are not the frozen record file's make group refuse (RM23), naming the row" || ko E-137 "combined: rows vs record: $out"
only RM23
cmd prepare "$C" sre
has RM23 "F-020: the manifest's frozen row is" && unwritten && ok E-138 "  and prepare refuses too (RM23)" || ko E-138 "  prepare: $out"
only RM23
cfrozen
fill_record "$CAT" "$fx/combined/attribution.yml" 'r[1]["type"] = "sre"'
fzedit 'rows[1]["type"] = "sre"; fz["attribution"]["sha256"] = h(sys.argv[3])'
cmd group "$C" sre
has RM23 "$CSH: RM23 the sheet frozen on 2027-07-16 does not hold against the frozen reference attribution (RM14): F-020 has no row" \
  && ok E-139 "combined: a frozen sheet whose population disagrees with the frozen attribution makes group refuse (RM23)" || ko E-139 "combined: sheet vs rows: $out"
only RM23
# The rows are matched by id, never by order: the same rows in another order are no difference,
# and the sheet is still checked against them.
cfrozen
fill_record "$CAT" "$fx/combined/attribution.yml" 'r[1]["type"] = "sre"'
fzedit 'rows[1]["type"] = "sre"; rows.reverse(); fz["attribution"]["sha256"] = h(sys.argv[3])'
cmd group "$C" sre
has RM23 "$CSH: RM23 the sheet frozen on 2027-07-16 does not hold against the frozen reference attribution (RM14): F-020 has no row" \
  && ! grep -qF "the manifest's frozen row is" <<<"$out" \
  && ok E-150 "combined: the frozen rows in another order than the record's: the sheet is still checked against them, and group refuses (RM23)" \
  || ko E-150 "combined: reordered rows, sheet vs rows: $out"
only RM23
cmd prepare "$C" sre
has RM23 "$CSH: RM23 the sheet frozen on 2027-07-16 does not hold against the frozen reference attribution (RM14): F-020 has no row" && unwritten \
  && ok E-151 "  and prepare refuses too (RM23)" || ko E-151 "  prepare, reordered rows: $out"
only RM23
cfrozen
fzedit 'rows.reverse()'
cmd group "$C" sre
[ $code -eq 0 ] && grep -qF "are the ones frozen on 2027-07-16" <<<"$out" \
  && ok E-152 "combined: a consistent record and sheet with the frozen rows in another order: group holds" || ko E-152 "combined: reordered frozen rows: $out"
cp "$CSM" "$T/c-csm-reordered"
cmd prepare "$C" sre
[ $code -eq 0 ] && unwritten && cmp -s "$CSM" "$T/c-csm-reordered" \
  && ok E-153 "  and prepare holds, writing nothing" || ko E-153 "  prepare, reordered frozen rows: $out"
cfrozen
fill_record "$CAT" "$fx/combined/attribution.yml" 'r.reverse()'
fzedit 'fz["attribution"]["sha256"] = h(sys.argv[3])'
cmd group "$C" sre
[ $code -eq 0 ] && ok E-154 "combined: the record file's rows in another order than the frozen rows: group holds" || ko E-154 "combined: reordered record: $out"
cfrozen

# ---- eligibility: the pair is written whole or not at all (RM21) ----
cpristine; chmod -R u+w "$C4"; rm -f "$CSH" "$CAT"
DENY_WRITE="$CAT" cmd eligibility "$C" sre
has RM21 "the sheet cannot be written (Permission denied): what it had written is removed" && [ ! -e "$CSH" ] && [ ! -e "$CAT" ] \
  && ok E-140 "combined: the record cannot be created after the sheet was: eligibility refuses (RM21), exit 1, and removes the sheet; no half pair is left" \
  || ko E-140 "combined: eligibility, record not created: $out"
only RM21
DENY_WRITE="$CAT" DENY_UNLINK="$CSH" cmd eligibility "$C" sre
has RM21 "these could not be removed and are left: $CSH" && [ -e "$CSH" ] && [ ! -e "$CAT" ] && ! grep -qF "what it had written is removed" <<<"$out" \
  && ok E-141 "  the sheet cannot be removed either: it is named as left, never claimed removed" || ko E-141 "  left: $out"
only RM21
cpristine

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
  whole || { ko "$ID" "combined: $1: the crafted observability manifest is not whole"; return; }
  cmd prepare "$C" sre
  if [ -z "$4" ]; then
    [ $code -eq 0 ] && frozen_in "$CSM" && ok "$ID" "combined: $1: prepare freezes" || ko "$ID" "combined: $1: $out"
  else
    has "$4" "$5" && unwritten && ! frozen_in "$CSM" && ok "$ID" "combined: $1 refuses prepare ($4)" || ko "$ID" "combined: $1: $out"
    only "$4"
  fi
}
ID=E-110 contra "a record that contradicts the observability type's frozen reference attribution record" reference observability RM17 \
  "$CAT: RM17 F-019 is attributed sre here and observability in the observability manifest's reference attribution record: both types' records must agree"
ID=E-111 contra "a record that agrees with the observability type's frozen reference attribution record" reference sre "" ""
ID=E-112 contra "a record that contradicts the observability type's input attribution record" input observability RM17 \
  "F-019 is attributed sre here and observability in the observability manifest's input attribution record"
cpristine; cp "$T/c-sheet-filled" "$CSH"; cp "$T/c-record-filled" "$CAT"; printf 'manifest: [unclosed\n' >"$CM"
cmd prepare "$C" sre
has RM17 "the observability manifest, whose input attribution must agree with this record, cannot be used (RM01)" && unwritten && ! frozen_in "$CSM" \
  && ok E-113 "combined: an observability manifest that cannot be read refuses prepare (RM17), never read as nothing frozen" || ko E-113 "combined: other unreadable: $out"
only RM17
cpristine; cp "$T/c-sheet-filled" "$CSH"; cp "$T/c-record-filled" "$CAT"; rm "$CM"
cmd prepare "$C" sre
[ $code -eq 0 ] && frozen_in "$CSM" && ok E-114 "combined: with no observability manifest (confirmed absent) nothing is frozen there, and prepare freezes" || ko E-114 "combined: other absent: $out"
cpristine

# snapshot reads the other type's frozen reference record too: the SRE input record, which gives
# F-001 to observability, against an observability freeze that gives it to SRE (RS24).
I1="$(git -C "$C" rev-parse 'input^{commit}')"
python3 "$T/craft.py" "$T/c-cm" moved F-001 "$I1" sre >"$CM"
whole && ok E-115 "combined: the crafted observability manifest (F-001 new at its reference, frozen to SRE) is whole" || ko E-115 "combined: crafted F-001 not whole"
chmod -R u+w "$CS/sre/stage-4"; rm -rf "$CS/sre/stage-4" "$CSM"
snapshot "$C" sre sre-input sre-reference
has RS24 "F-001 is attributed observability here and sre in the observability manifest's reference attribution record" \
  && [ ! -e "$CSM" ] && ok E-116 "combined: snapshot refuses an input record that contradicts the other type's frozen reference attribution record (RS24)" || ko E-116 "combined: snapshot vs frozen reference: $out"
only RS24
cpristine

# ---- both types publishing at once: one engagement lock (RM17, RS24) ----
# An observability reference made combined (craft.py, unfrozen), its store made to match: the
# candidate's file in reference/ with its real hash, a moved finding's snapshot file removed; then
# its eligibility, the sheet filled (every row eligible, the candidate's kept when TYPE is
# observability) and the record (TYPE).
# obs_combined MODE ID COMMIT TYPE
obs_combined() {
  cpristine; chmod -R u+w "$CS/stage-4"
  python3 "$T/craft.py" "$T/c-cm" "$1" "$2" "$3" "$4" >"$CM"
  python3 - "$CM" "$CS/stage-4" "$1" "$2" <<'PY'
import hashlib, os, sys, yaml
p, s4, mode, fid = sys.argv[1:5]
m = yaml.safe_load(open(p)); m.pop("frozen", None)
path = f"assessment/findings/{fid}.md"
f = os.path.join(s4, "reference", *path.split("/"))
if not os.path.exists(f):
    open(f, "w").write(f"# {fid}\n\nA finding new at the reference.\n")
for e in m["reference_findings"]["files"]:
    if e["id"] == fid:
        e["sha256"] = hashlib.sha256(open(f, "rb").read()).hexdigest()
if mode == "moved":
    os.remove(os.path.join(s4, "snapshot", *path.split("/")))
open(p, "w").write(yaml.safe_dump(m, sort_keys=False, allow_unicode=True, width=10000))
PY
  cmd eligibility "$C" observability || true
  python3 - "$CS/stage-4/eligibility.yml" "$CS/stage-4/attribution.yml" "$2" "$4" <<'PY'
import sys, yaml
sheet, rec, fid, typ = sys.argv[1:5]
d = yaml.safe_load(open(sheet))
d["findings"] = [dict(r, eligibility="eligible", reason=None) for r in d["findings"] if r["id"] != fid or typ == "observability"]
open(sheet, "w").write(yaml.safe_dump(d, sort_keys=False))
d = yaml.safe_load(open(rec))
for r in d["rows"]:
    r.update(type=typ, reason="written by a person", actor="engagement lead", date="2027-07-02")
open(rec, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
}
obs_combined reference F-019 "$BD" observability
cmd verify "$C" observability; v=$code
cmd prepare "$C" observability
[ $v -eq 0 ] && [ $code -eq 0 ] && frozen_in "$CM" \
  && ok E-142 "combined: the observability reference made combined (F-019 observability) verifies, and alone its prepare freezes" || ko E-142 "combined: crafted observability: verify $v: $out"
# Two contradicting first prepares, SRE (F-019 sre) and observability (F-019 observability): the
# first to hold the lock freezes; the other reads that freeze under the lock and refuses.
obs_combined reference F-019 "$BD" observability; cp "$T/c-sheet-filled" "$CSH"; cp "$T/c-record-filled" "$CAT"
race cross
PAUSE=replace_manifest PAUSE_DIR="$P" bgrun ra 2027-07-16 prepare --repo "$C" --assessment sre
wait_for "$P/reached" || setup E-144 "combined: the SRE prepare never reached its publication"
BUSY_FILE="$P/busy" bgrun rb 2027-07-16 prepare --repo "$C" --assessment observability
wait_for "$P/busy" 15 || setup E-144 "combined: the second command was never found waiting for the lock"
touch "$P/go"
outcome ra; oa="$out" ca=$code; outcome rb
[ $ready -eq 1 ] && { [ $ca -eq 0 ] && frozen_in "$CSM" \
  && has RM17 "F-019 is attributed observability here and sre in the sre manifest's reference attribution record" && ! frozen_in "$CM" && unwritten \
  && ok E-144 "combined: two contradicting first prepares of the two types: one freezes, the other, waiting for the lock, refuses on that freeze (RM17); never both" \
  || ko E-144 "combined: contradicting prepares: SRE $ca: $oa / observability: $out"
only RM17; }
# A snapshot and a contradicting prepare of the other type, each order. F-001: new at the
# observability reference (moved), its record giving it to SRE; the SRE input record gives it to
# observability.
I1="$(git -C "$C" rev-parse 'input^{commit}')"
cross_snapshot() { chmod -R u+w "$CS/sre/stage-4"; rm -rf "$CS/sre/stage-4" "$CSM"; }
obs_combined moved F-001 "$I1" sre; cross_snapshot
race snap-waits
PAUSE=replace_manifest PAUSE_DIR="$P" bgrun ra 2027-07-16 prepare --repo "$C" --assessment observability
wait_for "$P/reached" || setup E-146 "combined: the observability prepare never reached its publication"
BUSY_FILE="$P/busy" bgrun rb 2027-07-15 snapshot --repo "$C" --assessment sre --input-commit sre-input --reference-commit sre-reference \
  --reason-input "the last commit before stage 4 began drafting" --reason-reference "the confirmation that closed that run"
wait_for "$P/busy" 15 || setup E-146 "combined: the second command was never found waiting for the lock"
touch "$P/go"
outcome ra; oa="$out" ca=$code; outcome rb
[ $ready -eq 1 ] && { [ $ca -eq 0 ] && frozen_in "$CM" \
  && has RS24 "F-001 is attributed observability here and sre in the observability manifest's reference attribution record" && [ ! -e "$CSM" ] \
  && ok E-146 "combined: an SRE snapshot waiting while the observability prepare freezes F-001 to SRE refuses on that freeze (RS24) and publishes nothing" \
  || ko E-146 "combined: prepare then snapshot: prepare $ca: $oa / snapshot: $out"
only RS24; }
obs_combined moved F-001 "$I1" sre; cross_snapshot
race prepare-waits
PAUSE=write_snapshot PAUSE_DIR="$P" bgrun ra 2027-07-15 snapshot --repo "$C" --assessment sre --input-commit sre-input --reference-commit sre-reference \
  --reason-input "the last commit before stage 4 began drafting" --reason-reference "the confirmation that closed that run"
wait_for "$P/reached" || setup E-148 "combined: the SRE snapshot never reached its publication"
BUSY_FILE="$P/busy" bgrun rb 2027-07-16 prepare --repo "$C" --assessment observability
wait_for "$P/busy" 15 || setup E-148 "combined: the second command was never found waiting for the lock"
touch "$P/go"
outcome ra; oa="$out" ca=$code; outcome rb
[ $ready -eq 1 ] && { [ $ca -eq 0 ] && [ -e "$CSM" ] \
  && has RM17 "F-001 is attributed sre here and observability in the sre manifest's input attribution record" && ! frozen_in "$CM" && unwritten \
  && ok E-148 "combined: an observability prepare waiting while the SRE snapshot publishes its input record refuses on it (RM17) and freezes nothing" \
  || ko E-148 "combined: snapshot then prepare: snapshot $ca: $oa / prepare: $out"
only RM17; }
cpristine; cp "$T/c-cm" "$CM"

# ---- the source repository absent ----
# A repository with the control metadata alone (the record, the register, both manifests), at a
# new path; the engagement repository is moved away. eligibility, prepare (the reference
# attribution consumer, which reads the other type's frozen records) and group work from the store
# and the manifests, and git is asked only for the root.
N="$T/control"; mkdir -p "$N/replay/sre"; git -C "$N" init -q
cp "$C/replay/retention.yml" "$CM" "$C/replay/inventory.yml" "$N/replay/"; cp "$CSM" "$N/replay/sre/"; cp "$C/decisions.md" "$N/"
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
  && [ "$(grep '^GIT ' <<<"$o1$o2$out" | sort -u)" = "GIT cat-file --batch
GIT rev-parse --show-toplevel" ] \
  && frozen_in "$N/replay/sre/manifest.yml" \
  && ok E-117 "combined: eligibility, prepare and group work with the source repository absent: the reference attribution is checked and frozen from the store and the manifests, the other type's read for its frozen records; git asked only for the root and the inventory's committed copy (story 1.2a)" \
  || ko E-117 "combined: source absent: $o1 / $o2 / $out"
mv "$T/combined-away" "$C"; export REPO_WATCH="$CR"

exit $fail
