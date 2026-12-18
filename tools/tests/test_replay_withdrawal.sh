#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/replay.py withdraw, purge-check, the deletion inventory (replay/inventory.yml)
# and register_workspace() (story 1.2a of planning/replay), on the fixture engagement
# (fixtures/replay): the leave D-14, its withdrawal D-15 (the register of the branch
# `withdrawal`), with D-16 and a D-17 listed twice added here. `withdraw D-NN` checks the
# decision against the register and records the withdrawal under the engagement's lock, in the
# inventory first, then in the record; a restored copy of the record never authorizes processing
# again (RT16). The snapshot records its store in the inventory before it copies anything;
# register_workspace() records a workspace before anything is made at its path. purge-check
# lists both types' store folders, every registered workspace and the attested items with the
# record expired, withdrawn, missing or damaged, refuses while anything listed is left, and
# records one dated confirmation; retries keep the first decision and its date. Every assertion
# has a stable id ([E-NNN]); the driver prints nothing but the command's own output, so results
# and instrumentation never mix. No network.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
kit="$here/../.."
T="$(mktemp -d)"; trap 'chmod -R u+rwx "$T" 2>/dev/null; rm -rf "$T"' EXIT
fail=0
ok() { local id="$1"; shift; LAST="$id"; echo "✓ [$id] $*"; }
ko() { local id="$1"; shift; LAST="$id"; echo "✗ [$id] $*"; fail=1; }
run() { set +e; out="$("$@" 2>&1)"; code=$?; set -e; }
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME="Replay Fixture" GIT_AUTHOR_EMAIL=fixture@replay GIT_COMMITTER_NAME="Replay Fixture" \
  GIT_COMMITTER_EMAIL=fixture@replay GIT_AUTHOR_DATE=2027-05-01T09:00:00+00:00 GIT_COMMITTER_DATE=2027-05-01T09:00:00+00:00
# The driver: replay.main() on a fixed day (argv[2]), which no option or variable of the command
# line reaches. Failures are injected from the environment, each a glob (fnmatch) of the full path
# of the file published: DENY_LINK (os.link), DENY_RENAME (os.rename) fail with a permission error;
# CRASH_RENAME ends the process (exit 3) at that rename, as a crash would; DENY_UNLINK (os.unlink
# of a temporary file) fails; DENY_FSYNC, a glob of a folder's path, fails the flush of that
# folder (os.fsync of a folder descriptor) with an I/O error. ORDER_STORE, a folder, and
# ORDER_FILE: the first time anything is made below ORDER_STORE (os.mkdir), whether the
# inventory then lists ORDER_STORE is written to ORDER_FILE (instrumentation apart from the
# command's output). SWAP_CONTROL, a file's full path: just before it is first opened, it is
# replaced by a copy (the same bytes, a new inode). DENY_LSTAT, a full path: os.lstat of it fails
# with a permission error. DENY_GIT=cat-file: that git command fails (exit 128). LOCK_WAIT sets
# replay.LOCK_WAIT (seconds); BUSY_FILE is created the first time the command finds the lock held
# by another (a handshake: the command is waiting, its repository folder already opened).
# SWAP_PUBLISH=1: the first time the command publishes a control file (publish_control()), the
# repository folder is first moved to REPO.old and a copy put in its place: a replacement after the
# lock was checked, before the publication. AFTER_NOTE=store|repo: once note_store() has
# registered the store, before the copy, the store (moved to STORE.old, an empty folder made in
# its place) or the repository (as SWAP_PUBLISH) is replaced. BEFORE_NOTE=FILE: just before
# note_store() reads the inventory, FILE is copied over it (an older copy restored meanwhile).
# SWAP_STORE_AT=write|rename|link|marker with SWAP_STORE=PATH: during the snapshot's publication,
# the store PATH is moved to PATH.old and an empty folder made in its place: as the marker is
# created (write), right after the stage-4 folder is renamed into place (rename), at the
# manifest's link, which then fails (link), or right after the marker is removed (marker).
# MOVE_AT_RENAME="SRC|DEST|MODE": right after the stage-4 folder is renamed into place, SRC is
# moved to DEST; MODE copy puts a copy back at SRC, empty an empty folder, move nothing.
# DENY_SCANDIR=GLOB: listing a folder opened at a path matching GLOB fails (EIO).
# DENY_OPEN_NEW=GLOB: the first opening of a folder this process made (os.mkdir) at a path matching
# GLOB fails (EMFILE), the folder made.
# READ_LOG=FILE: each call of a function that reads retained data appends its name to FILE.
cat >"$T/drive.py" <<'PY'
import datetime, errno, fcntl, fnmatch, os, sys
sys.path.insert(0, sys.argv[1])
import replay
def fdpath(fd):
    try:
        return os.readlink(f"/proc/self/fd/{fd}")
    except OSError:
        return os.fsdecode(fcntl.fcntl(fd, fcntl.F_GETPATH, bytes(1024)).rstrip(b"\0"))
def full(p, dir_fd):
    p = os.fsdecode(p)
    return os.path.join(fdpath(dir_fd), p) if dir_fd is not None and not os.path.isabs(p) else p
def hit(var, p):
    return bool(os.environ.get(var)) and fnmatch.fnmatchcase(p, os.environ[var])
real_link, real_rename, real_mkdir = os.link, os.rename, os.mkdir
def swap_store(at):
    st = os.environ.get("SWAP_STORE")
    if os.environ.get("SWAP_STORE_AT") == at and st and not os.path.exists(st + ".old"):
        real_rename(st, st + ".old")
        real_mkdir(st)
        return True
    return False
def o_link(a, b, *, src_dir_fd=None, dst_dir_fd=None, follow_symlinks=True):
    if os.fsdecode(b) == "manifest.yml" and swap_store("link"):
        raise PermissionError(errno.EACCES, "Permission denied (injected)", full(b, dst_dir_fd))
    if hit("DENY_LINK", full(b, dst_dir_fd)):
        raise PermissionError(errno.EACCES, "Permission denied", full(b, dst_dir_fd))
    result = real_link(a, b, src_dir_fd=src_dir_fd, dst_dir_fd=dst_dir_fd, follow_symlinks=follow_symlinks)
    if os.fsdecode(b) == "manifest.yml" and os.environ.get("REPLACE_PART"):
        real_rename(full(a, src_dir_fd), os.environ["REPLACE_PART"])
        open(full(a, src_dir_fd), "w").write("foreign")
    if os.fsdecode(b) == "manifest.yml" and os.environ.get("ALIAS_MARKER"):
        marker = os.environ["ALIAS_MARKER"]
        real_rename(marker, marker + ".saved")
        real_link(full(b, dst_dir_fd), marker)
    if os.fsdecode(b) == "manifest.yml" and os.environ.get("ALIAS_PART"):
        part = full(a, src_dir_fd)
        real_rename(part, part + ".saved")
        real_link(os.environ["ALIAS_PART"], part)
    return result
def o_rename(a, b, *, src_dir_fd=None, dst_dir_fd=None):
    f = full(b, dst_dir_fd)
    if hit("CRASH_RENAME", f):
        os._exit(3)
    if hit("DENY_RENAME", f):
        raise PermissionError(errno.EACCES, "Permission denied", f)
    got = real_rename(a, b, src_dir_fd=src_dir_fd, dst_dir_fd=dst_dir_fd)
    if os.fsdecode(b) == "stage-4":
        swap_store("rename")
        if os.environ.get("EXTRA_STAGE"):
            open(os.path.join(f, "extra"), "w").write("foreign")
        spec = os.environ.get("MOVE_AT_RENAME")
        if spec:
            src, dest, mode = spec.split("|")
            if not os.path.lexists(dest):
                real_rename(src, dest)
                if mode == "copy":
                    import shutil
                    shutil.copytree(dest, src, symlinks=True)
                elif mode == "file":
                    open(src, "w").write("foreign")
                elif mode == "empty":
                    real_mkdir(src)
                    open(os.path.join(src, "foreign"), "w").write("not the snapshot's\n")
    return got
real_unlink, real_fsync = os.unlink, os.fsync
def o_unlink(p, *, dir_fd=None):
    if hit("DENY_UNLINK", full(p, dir_fd)):
        raise PermissionError(errno.EACCES, "Permission denied", full(p, dir_fd))
    got = real_unlink(p, dir_fd=dir_fd)
    if os.fsdecode(p) == ".incomplete":
        swap_store("marker")
        if os.environ.get("LATE_MOVE"):
            path = full("snapshot", dir_fd)
            real_rename(path, os.environ["LATE_MOVE"])
            real_mkdir(path)
            open(os.path.join(path, "other"), "w").write("foreign")
    return got
def o_fsync(fd):
    import stat
    if stat.S_ISDIR(os.fstat(fd).st_mode) and hit("DENY_FSYNC", fdpath(fd)):
        raise OSError(errno.EIO, "Input/output error")
    return real_fsync(fd)
NEW = set()
def o_mkdir(p, mode=0o777, *, dir_fd=None):
    f, top = full(p, dir_fd), os.environ.get("ORDER_STORE")
    NEW.add(f)
    if top and f.startswith(top + "/") and not os.path.exists(os.environ["ORDER_FILE"]):
        inv = os.path.join(os.environ["ORDER_REPO"], "replay", "inventory.yml")
        listed = os.path.exists(inv) and f"store: {top}\n" in open(inv).read()
        open(os.environ["ORDER_FILE"], "w").write(f"listed={listed}\n")
    return real_mkdir(p, mode, dir_fd=dir_fd)
real_open = os.open
def o_open(p, flags, *a, dir_fd=None, **k):
    swap = os.environ.get("SWAP_CONTROL")
    if swap and not isinstance(p, int) and full(p, dir_fd) == swap and not os.path.exists(swap + ".was"):
        import shutil
        os.rename(swap, swap + ".was")
        shutil.copyfile(swap + ".was", swap)
    if not isinstance(p, int) and os.fsdecode(p) == ".incomplete" and flags & os.O_CREAT:
        if os.environ.get("DENY_RESTORE") and os.path.exists(os.environ["DENY_RESTORE"]):
            raise PermissionError(errno.EACCES, "Permission denied restoring marker")
        swap_store("write")
    if not isinstance(p, int) and full(p, dir_fd) in NEW and hit("DENY_OPEN_NEW", full(p, dir_fd)):
        NEW.discard(full(p, dir_fd))
        raise OSError(errno.EMFILE, "Too many open files (injected)")
    return real_open(p, flags, *a, dir_fd=dir_fd, **k)
real_lstat = os.lstat
def o_lstat(p, *a, **k):
    if os.environ.get("DENY_LSTAT") and os.fsdecode(p) == os.environ["DENY_LSTAT"]:
        raise PermissionError(errno.EACCES, "Permission denied", p)
    return real_lstat(p, *a, **k)
os.link, os.rename, os.unlink, os.fsync, os.mkdir, os.open = o_link, o_rename, o_unlink, o_fsync, o_mkdir, o_open
os.lstat = o_lstat
real_scandir = os.scandir
def o_scandir(p=".", *a, **k):
    if isinstance(p, int) and hit("DENY_SCANDIR", fdpath(p)):
        raise OSError(errno.EIO, "Input/output error (injected)")
    return real_scandir(p, *a, **k)
os.scandir = o_scandir
if os.environ.get("DENY_GIT"):
    import subprocess
    real_run = subprocess.run
    def o_run(args, *a, **k):
        if os.environ["DENY_GIT"] in args:
            return subprocess.CompletedProcess(args, 128, b"", b"fatal: injected")
        return real_run(args, *a, **k)
    subprocess.run = o_run
if os.environ.get("LOCK_WAIT"):
    replay.LOCK_WAIT = float(os.environ["LOCK_WAIT"])
real_flock = fcntl.flock
def o_flock(fd, op):
    try:
        return real_flock(fd, op)
    except BlockingIOError:
        busy = os.environ.get("BUSY_FILE")
        if busy and not os.path.exists(busy):
            open(busy, "w").close()
        raise
fcntl.flock = o_flock
if os.environ.get("SWAP_PUBLISH"):
    import shutil
    real_publish = replay.publish_control
    def o_publish(root, *a, **k):
        if not os.path.exists(root + ".old"):
            os.rename(root, root + ".old")
            shutil.copytree(root + ".old", root, symlinks=True)
        return real_publish(root, *a, **k)
    replay.publish_control = o_publish
if os.environ.get("AFTER_NOTE") or os.environ.get("BEFORE_NOTE"):
    import shutil
    real_note = replay.note_store
    def o_note(retention, *a, **k):
        if os.environ.get("BEFORE_NOTE"):
            shutil.copyfile(os.environ["BEFORE_NOTE"], os.path.join(retention.root, "replay", "inventory.yml"))
        got = real_note(retention, *a, **k)
        if got is None and os.environ.get("AFTER_NOTE") == "store":
            os.rename(retention.store, retention.store + ".old")
            os.mkdir(retention.store)
        elif got is None and os.environ.get("AFTER_NOTE") == "repo":
            os.rename(retention.root, retention.root + ".old")
            shutil.copytree(retention.root + ".old", retention.root, symlinks=True)
        return got
    replay.note_store = o_note
if os.environ.get("READ_LOG"):
    def logged(name):
        real = getattr(replay, name)
        def f(*a, **k):
            with open(os.environ["READ_LOG"], "a") as log:
                log.write(name + "\n")
            return real(*a, **k)
        setattr(replay, name, f)
    for name in ("verify_store", "publication_refusals", "read_manifest", "walk_store", "stored_hash", "stage_file"):
        logged(name)
sys.exit(replay.main(sys.argv[3:], today=datetime.date.fromisoformat(sys.argv[2])))
PY
# The registration driver, as story 3.1's prepare will call it: the engagement's lock, then, under
# it, the retention check for the type, then register_workspace(); argv: tools, repo, type, run,
# path. DENY_LINK fails every link; DENY_FSYNC=1 fails the flush of every folder; REG_STALE_REF
# replaces the decision_ref of the Retention the caller passes (a stale one). REG_LOCK
# says which descriptor is passed: held (the lock taken, the default), other (a descriptor of
# another folder, its identity recorded as the root's) or unlocked (the root opened, not locked).
# REG_CHECK=lenient takes the Retention from the check stop and purge-check use (processing=False):
# a check the caller got wrong, which register_workspace() must not trust (it checks again). SWAP_ROOT moves the
# repository folder away after the lock is taken, and makes an empty folder in its place.
# REG_SWAP_PUBLISH=1 does that at the publication instead (as SWAP_PUBLISH for drive.py), the
# folder moved to REPO.old and a copy put in its place. REG_BREAK_INV=TEXT writes TEXT over the
# inventory just after register_workspace()'s own retention check holds: what it reads next.
cat >"$T/reg.py" <<'PY'
import datetime, errno, fcntl, fnmatch, os, sys
sys.path.insert(0, sys.argv[1])
import replay
repo, assessment, run, path = sys.argv[2:6]
day = datetime.date(2027, 7, 1)
if os.environ.get("DENY_LINK"):
    real_link = os.link
    def o_link(a, b, *, src_dir_fd=None, dst_dir_fd=None, follow_symlinks=True):
        raise PermissionError(errno.EACCES, "Permission denied", b)
    os.link = o_link
if os.environ.get("DENY_FSYNC"):
    import stat
    real_fsync = os.fsync
    def o_fsync(fd):
        if stat.S_ISDIR(os.fstat(fd).st_mode):
            raise OSError(errno.EIO, "Input/output error")
        return real_fsync(fd)
    os.fsync = o_fsync
root = replay.repo_root(repo)
seen, mode = {}, os.environ.get("REG_LOCK", "held")
if mode == "held":
    held, why = replay.engagement_lock(root, seen)
    assert why is None, why
elif mode == "other":
    held = os.open(os.environ["OTHER"], os.O_RDONLY | os.O_DIRECTORY)
    st = os.stat(root)
    seen[root] = (st.st_dev, st.st_ino)
else:
    held = os.open(root, os.O_RDONLY | os.O_DIRECTORY)
    st = os.fstat(held)
    seen[root] = (st.st_dev, st.st_ino)
if os.environ.get("REG_CHECK") == "lenient":  # a stale or lenient check: register_workspace() checks again
    retention, refusals = replay.check_retention(repo, today=day, processing=False)
    assert retention is not None, refusals
else:
    retention = replay.require_retention(repo, today=day, assessment=assessment if assessment in replay.TYPES else None)
if os.environ.get("REG_STALE_REF"):
    retention.record = dict(retention.record, decision_ref=os.environ["REG_STALE_REF"])
replay.LOCK_WAIT = 0.2
if os.environ.get("SWAP_ROOT"):  # the repository folder replaced after the lock was taken
    os.rename(retention.root, retention.root + ".old")
    os.mkdir(retention.root)
if os.environ.get("REG_BREAK_INV"):
    real_check = replay.check_retention
    def o_check(*a, **k):
        got = real_check(*a, **k)
        open(os.path.join(retention.root, "replay", "inventory.yml"), "w").write(os.environ["REG_BREAK_INV"])
        return got
    replay.check_retention = o_check
if os.environ.get("REG_SWAP_PUBLISH"):
    import shutil
    real_publish = replay.publish_control
    def o_publish(root, *a, **k):
        if not os.path.exists(root + ".old"):
            os.rename(root, root + ".old")
            shutil.copytree(root + ".old", root, symlinks=True)
        return real_publish(root, *a, **k)
    replay.publish_control = o_publish
got, refusals = replay.register_workspace(retention, assessment, run, path, held, seen, today=day)
for r in refusals:
    print(r, file=sys.stderr)
if got:
    print(f"REGISTERED {got}")
sys.exit(1 if refusals else 0)
PY
# A holder of the engagement's lock in the background: it takes the flock on FOLDER, creates
# $T/held, and keeps it until $T/release appears (a handshake, no sleep standing in for an order).
cat >"$T/hold.py" <<'PY'
import fcntl, os, sys, time
fd = os.open(sys.argv[1], os.O_RDONLY | os.O_DIRECTORY)
fcntl.flock(fd, fcntl.LOCK_EX)
open(sys.argv[2] + "/held", "w").close()
end = time.monotonic() + 120
while not os.path.exists(sys.argv[2] + "/release") and time.monotonic() < end:
    time.sleep(0.01)
PY
wait_for() { local i=0; while [ ! -e "$1" ]; do i=$((i + 1)); [ $i -lt 6000 ] || return 1; sleep 0.01; done; }
hold() { rm -f "$T/held" "$T/release"; python3 "$T/hold.py" "$1" "$T" & HOLDER=$!; wait_for "$T/held"; }
unhold() { touch "$T/release"; wait "$HOLDER" 2>/dev/null || true; }
# swapped ARGS...: replay.py ARGS run while another command holds the lock; once it is waiting
# (its repository folder opened), the repository is moved away and a copy put in its place, then
# the lock released. The outcome in $out and $code; the original is put back.
swapped() {
  rm -f "$T/busy"; hold "$E"
  { c=0; BUSY_FILE="$T/busy" LOCK_WAIT=60 python3 "$T/drive.py" "$kit/tools" 2027-07-01 "$@" >"$T/sw.out" 2>&1 || c=$?; echo $c >"$T/sw.code"; } &
  local bg=$!
  wait_for "$T/busy"
  mv "$E" "$E.old"; cp -Rp "$E.old" "$E"
  unhold; wait $bg || true
  out="$(cat "$T/sw.out")"; code="$(cat "$T/sw.code")"
  chmod -R u+w "$E"; rm -rf "$E"; mv "$E.old" "$E"
}

E="$T/eng"
run "$here/fixtures/replay/build.sh" "$E"
[ $code -eq 0 ] || { ko E-000 "the fixture does not build: $out"; exit 1; }
E="$(cd "$E" && pwd -P)"
mkdir -p "$E/replay"
R="$E/replay/retention.yml"
INV="$E/replay/inventory.yml"
STORE="$T/store"; mkdir -p "$STORE"; STORE="$(cd "$STORE" && pwd -P)"
TP="$(cd "$T" && pwd -P)"   # T, canonical (as the tool names paths)
WS="$T/runner"; mkdir -p "$WS"; WS="$(cd "$WS" && pwd -P)"
dev() { python3 -c 'import os, sys; print(os.stat(sys.argv[1]).st_dev)' "$1"; }
DEV="$(dev "$STORE")"; WDEV="$(dev "$WS")"
# the register: the branch `withdrawal`'s (D-15 withdraws D-14), with D-16 and a D-17 listed twice
git -C "$E" show withdrawal:decisions.md \
  | perl -pe 's/^(\| D-15 \|.*\n)/$1| D-16 | Another decision | sponsor | 2027-06-02 |\n| D-18 | A later decision | sponsor | 2027-06-04 |\n| D-17 | Listed twice | sponsor | 2027-06-03 |\n| D-17 | Listed twice | lead | 2027-06-03 |\n/' >"$T/decisions.md"
cp "$T/decisions.md" "$E/decisions.md"
grep -q "^| D-16 |" "$E/decisions.md" || { ko E-000 "the register was not extended"; exit 1; }
base() {
  cat >"$R" <<EOF
# The leave D-14, as the sponsor gave it in writing.
decision_ref: D-14
store: $STORE
environment: an isolated runner with no client credentials
model_provider: the provider approved in D-02
responsible: the engagement lead
data_categories: [evidence exports, the scan report, findings, transcripts]
delete_by: 2027-08-31
withdrawn_ref: null   # until a later decision withdraws the leave
assessments: [observability, sre]
EOF
  rm -f "$INV"
}
# rp ARGS...: replay.py through the driver on day DAY (default 2027-07-01)
rp() { run python3 "$T/drive.py" "$kit/tools" "${DAY:-2027-07-01}" "$@"; }
reg() { run python3 "$T/reg.py" "$kit/tools" "$E" "$@"; }
# has RULE TEXT: exit 1 and a line holding `: RULE ` and TEXT, both fixed strings
has() { [ $code -eq 1 ] && grep -F ": $1 " <<<"$out" | grep -qF -- "$2"; }
# only RULE...: the refusals in $out name exactly these rules
only() {
  local got want
  got="$({ grep -oE ': R[TBSMWIPA][0-9]{2} ' <<<"$out" || true; } | tr -d ': ' | sort -u | tr '\n' ' ')"
  want="$(printf '%s\n' "$@" | sort -u | tr '\n' ' ')"
  local id="$LAST/only"
  [ "$got" = "$want" ] && ok "$id" "  and no other reason" || ko "$id" "  reasons $got, expected $want: $out"
}
fp() { { [ -e "$1" ] && (cd "$1" && find . -print0 | sort -z | xargs -0 ls -ld | awk '{print $1, $NF}'; find . -type f -print0 | sort -z | xargs -0 shasum -a 256); } || echo absent; }
state() { fp "$E/replay"; fp "$STORE"; fp "$WS"; }
inv_has() { python3 - "$INV" "$1" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
sys.exit(0 if eval(sys.argv[2], {"doc": doc}) else 1)
PY
}
inventory() { cat >"$INV"; }
yes_store() { printf 'inventory: 1\nstores:\n- store: %s\n  device: %s\n  decision_ref: D-14\n  recorded: 2027-07-01\n' "$STORE" "$DEV"; }

# ---- the snapshot records its store in the inventory before it copies anything ----
base
rp snapshot --repo "$E" --input-commit input --reference-commit reference --reason-input a --reason-reference b \
  --supplied F-001,F-002
[ $code -eq 0 ] && [ -d "$STORE/stage-4/snapshot" ] \
  && inv_has "doc['stores'] == [{'store': '$STORE', 'device': $DEV, 'decision_ref': 'D-14', 'recorded': '2027-07-01'}] and doc['workspaces'] == doc['withdrawals'] == doc['purges'] == []" \
  && ok E-001 "the snapshot records its store and leave in replay/inventory.yml, then writes the store" \
  || ko E-001 "snapshot: exit $code: $out; $(cat "$INV" 2>/dev/null)"
python3 - "$kit/tools" "$E" "$INV" <<'PY' && ok E-002 "the store is recorded once: a second note under the same leave writes nothing" || ko E-002 "note_store twice"
import datetime, os, sys
sys.path.insert(0, sys.argv[1])
import replay
held, refusals = replay.check_retention(sys.argv[2], today=datetime.date(2027, 7, 1))
before = os.stat(sys.argv[3])
assert replay.note_store(held, datetime.date(2027, 7, 2)) is None
after = os.stat(sys.argv[3])
sys.exit(0 if (before.st_ino, before.st_mtime_ns) == (after.st_ino, after.st_mtime_ns) else 1)
PY
cp -Rp "$STORE" "$T/store-snapshot"   # the snapshot, kept to put back later
cp "$INV" "$T/inv-store"; cp "$E/replay/manifest.yml" "$T/manifest-1"
rm -rf "${STORE:?}/stage-4" "$E/replay/manifest.yml"; rm -f "$INV"
before="$(state)"
DENY_LINK="$E/replay/inventory.yml" rp snapshot --repo "$E" --input-commit input --reference-commit reference \
  --reason-input a --reason-reference b --supplied F-001,F-002
has RS30 "the store cannot be recorded in the deletion inventory" && [ "$before" = "$(state)" ] \
  && ok E-003 "the store cannot be recorded: RS30, and nothing is copied into the store" || ko E-003 "RS30: exit $code: $out"
only RS30

# ---- withdraw ----
base; cp "$T/inv-store" "$INV"
want="$(sed 's/^withdrawn_ref:.*/withdrawn_ref: D-15/' "$R")"
rp withdraw D-15 --repo "$E"
[ $code -eq 0 ] && grep -qF "withdrawn: the leave D-14, by D-15, on 2027-07-01" <<<"$out" \
  && [ "$(cat "$R")" = "$want" ] \
  && inv_has "doc['withdrawals'] == [{'decision_ref': 'D-14', 'withdrawn_ref': 'D-15', 'date': '2027-07-01'}] and len(doc['stores']) == 1" \
  && ok E-010 "withdraw D-15: the inventory records it with its date, the record's withdrawn_ref is D-15, every other line (comments too) kept" \
  || ko E-010 "withdraw: exit $code: $out; $(cat "$R"); $(cat "$INV")"
cp "$R" "$T/r-withdrawn"; cp "$INV" "$T/inv-withdrawn"
rp retention --repo "$E"
has RT10 "withdrawn by D-15" && has RT16 "records the withdrawal of the leave D-14 by D-15 on 2027-07-01" \
  && ok E-011 "after it, processing refuses (RT10 and RT16)" || ko E-011 "retention after withdraw: $out"
only RT10 RT16
base; cp "$T/inv-withdrawn" "$INV"
rp retention --repo "$E"
has RT16 "a record that says otherwise is a stale copy" && ok E-012 "the old record restored (withdrawn_ref null): processing still refuses, RT16" \
  || ko E-012 "restored record: exit $code: $out"
only RT16
rp verify --repo "$E"
has RT16 "records the withdrawal of the leave D-14" && ok E-013 "  and so does verify, a command that reads client data" || ko E-013 "verify restored: $out"
cp "$T/r-withdrawn" "$R"; before="$(state)"
DAY=2027-07-09 rp withdraw D-15 --repo "$E"
[ $code -eq 0 ] && grep -qF "was withdrawn by D-15 on 2027-07-01; nothing is written" <<<"$out" && grep -qF "record: replay/retention.yml says so already" <<<"$out" \
  && [ "$before" = "$(state)" ] && ok E-014 "withdraw D-15 again, a week later: nothing written, the first date kept" || ko E-014 "retry: $code $out"
DAY=2027-07-09 rp withdraw D-16 --repo "$E"
has RW07 "was withdrawn by D-15 on 2027-07-01: that withdrawal and its date are kept" && [ "$before" = "$(state)" ] \
  && ok E-015 "withdraw D-16 after D-15: refused, the first withdrawal kept, nothing written" || ko E-015 "another: $out"
only RW07
base; cp "$T/inv-withdrawn" "$INV"; before="$(state)"
DAY=2027-07-09 rp withdraw D-15 --repo "$E"
[ $code -eq 0 ] && grep -qF "withdrawn: the leave D-14, by D-15, on 2027-07-01 (recorded then, kept)" <<<"$out" \
  && [ "$(cat "$R")" = "$want" ] && cmp -s "$INV" "$T/inv-withdrawn" \
  && ok E-016 "the old record restored, withdraw D-15 again: the record is completed, the inventory's entry and date kept" \
  || ko E-016 "complete: $code $out"

base; perl -pi -e 's/^withdrawn_ref:.*/withdrawn_ref: D-16/' "$R"; cp "$T/inv-store" "$INV"; before="$(state)"
rp withdraw D-15 --repo "$E"
has RW07 "the record says the leave D-14 is withdrawn by D-16" && [ "$before" = "$(state)" ] \
  && ok E-017 "the record names another withdrawal: refused, nothing written" || ko E-017 "record other: $out"
only RW07
base; cp "$T/inv-store" "$INV"; before="$(state)"
rp withdraw D-14 --repo "$E"
has RW02 "D-14 is the leave itself" && [ "$before" = "$(state)" ] && ok E-018 "withdraw the leave's own decision: RW02" || ko E-018 "own: $out"
rp withdraw D-99 --repo "$E"
has RW04 "D-99 is not in the decision register" && [ "$before" = "$(state)" ] && ok E-019 "a decision not in the register: RW04, nothing written" || ko E-019 "absent: $out"
rp withdraw D-17 --repo "$E"
has RW05 "D-17 is in the decision register" && [ "$before" = "$(state)" ] && ok E-020 "a decision listed twice: RW05" || ko E-020 "twice: $out"
rp withdraw D-15 --repo "$E" --decisions "$T/no-register.md"
has RW03 "cannot read the register" && [ "$before" = "$(state)" ] && ok E-021 "the register cannot be read: RW03" || ko E-021 "register: $out"
rp withdraw "[D-NN]" --repo "$E"
has RW02 "names one decision of the register, as text" && [ "$before" = "$(state)" ] && ok E-022 "a placeholder for the decision: RW02" || ko E-022 "placeholder: $out"
rm -f "$R"; before="$(state)"
rp withdraw D-15 --repo "$E"
has RW06 "there is no record at" && [ "$before" = "$(state)" ] && ok E-023 "no record: RW06, nothing written" || ko E-023 "no record: $out"
base; cp "$T/inv-store" "$INV"; mv "$R" "$T/r-elsewhere"; ln -s "$T/r-elsewhere" "$R"; before="$(state)"; rbefore="$(cat "$T/r-elsewhere")"
rp withdraw D-15 --repo "$E"
has RW06 "is a symbolic link" && [ "$before" = "$(state)" ] && [ "$rbefore" = "$(cat "$T/r-elsewhere")" ] \
  && ok E-024 "the record a symbolic link: RW06, nothing written through it" || ko E-024 "link: $out"
rm -f "$R"; base; cp "$T/inv-store" "$INV"
perl -pi -e 's/^decision_ref:.*/decision_ref: 14/' "$R"; before="$(state)"
rp withdraw D-15 --repo "$E"
has RW06 "decision_ref is missing or not usable text" && [ "$before" = "$(state)" ] && ok E-025 "a record without a usable decision_ref: RW06" || ko E-025 "ref: $out"
base; cp "$T/inv-store" "$INV"; perl -ni -e 'print unless /^environment:/' "$R"
rp withdraw D-15 --repo "$E"
[ $code -eq 0 ] && grep -q "^withdrawn_ref: D-15$" "$R" && ! grep -q "^environment:" "$R" && inv_has "doc['withdrawals'][0]['withdrawn_ref'] == 'D-15'" \
  && ok E-026 "a damaged record (a field missing) that names its leave is withdrawn all the same, the damage left as it is" || ko E-026 "damaged: $out"
base; cp "$T/inv-store" "$INV"; perl -pi -e 's/^withdrawn_ref:.*/withdrawn_ref:\n  - D-1/' "$R"; rbefore="$(cat "$R")"
rp withdraw D-15 --repo "$E"
[ $code -eq 0 ] && grep -qF "left as it is (withdrawn_ref's value runs over more than one line)" <<<"$out" && [ "$rbefore" = "$(cat "$R")" ] \
  && inv_has "doc['withdrawals'][0]['withdrawn_ref'] == 'D-15'" && ok E-027 "a withdrawn_ref the line rewrite cannot hold: the record is left, the inventory records it" || ko E-027 "multiline: $out"
perl -pi -e 's/^withdrawn_ref:\n//; s/^  - D-1\n//' "$R"
rp retention --repo "$E"
has RT16 "records the withdrawal" && ok E-028 "  and processing refuses on the inventory alone" || ko E-028 "inventory alone: $out"
base; cp "$T/inv-store" "$INV"; perl -ni -e 'print unless /^withdrawn_ref:/' "$R"
rp withdraw D-15 --repo "$E"
[ $code -eq 0 ] && [ "$(tail -1 "$R")" = "withdrawn_ref: D-15" ] && ok E-029 "a record without withdrawn_ref: the line is added" || ko E-029 "added: $out; $(cat "$R")"
base; cp "$T/inv-store" "$INV"; perl -pi -e 's/^withdrawn_ref:.*/withdrawn_ref: null\nwithdrawn_ref: null/' "$R"; before="$(state)"
rp withdraw D-15 --repo "$E"
has RW06 "withdrawn_ref is given twice" && [ "$before" = "$(state)" ] && ok E-030 "a record with a key given twice: RW06, never rewritten" || ko E-030 "twice: $out"

base; printf 'inventory: 1\nstores: []\nworkspaces: []\ntransitions: []\nwithdrawals: []\n' >"$INV"; before="$(state)"
rp withdraw D-15 --repo "$E"
has RI02 "purges is missing" && [ "$before" = "$(state)" ] && ok E-031 "an inventory that is not whole: withdraw refuses (RI02), nothing written" || ko E-031 "inv: $out"
only RI02
base; cp "$T/inv-store" "$T/inv-elsewhere"; ln -s "$T/inv-elsewhere" "$INV"; before="$(state)"
rp withdraw D-15 --repo "$E"
has RI01 "is a symbolic link" && [ "$before" = "$(state)" ] && cmp -s "$T/inv-elsewhere" "$T/inv-store" \
  && ok E-032 "the inventory a symbolic link: RI01, nothing written through it" || ko E-032 "inv link: $out"
rm -f "$INV"
base; cp "$T/inv-store" "$INV"; before="$(state)"
DENY_RENAME="$E/replay/inventory.yml" rp withdraw D-15 --repo "$E"
has RW09 "the withdrawal cannot be recorded" && grep -qF "nothing is left of it" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-033 "the inventory cannot be written: RW09, the record untouched, no temporary file left" || ko E-033 "inv write: $out"
DENY_RENAME="$E/replay/retention.yml" rp withdraw D-15 --repo "$E"
has RW09 "the withdrawal is recorded in replay/inventory.yml, which refuses processing under D-14 (RT16)" \
  && grep -q "^withdrawn_ref: null" "$R" && inv_has "len(doc['withdrawals']) == 1" && [ -z "$(find "$E/replay" -name '.*.partial')" ] \
  && ok E-034 "the record cannot be rewritten after the inventory: RW09 says the withdrawal holds, the record is as it was" || ko E-034 "record write: $out"
rp retention --repo "$E"
has RT16 "records the withdrawal" && ok E-035 "  and processing refuses (RT16)" || ko E-035 "after partial: $out"
base; cp "$T/inv-store" "$INV"
CRASH_RENAME="$E/replay/retention.yml" rp withdraw D-15 --repo "$E"
[ $code -eq 3 ] && grep -q "^withdrawn_ref: null" "$R" && inv_has "doc['withdrawals'][0]['date'] == '2027-07-01'" \
  && ok E-036 "a crash between the inventory and the record: the inventory holds the withdrawal" || ko E-036 "crash: $code $out"
rp retention --repo "$E"
has RT16 "records the withdrawal" && ok E-037 "  processing refuses after the crash (RT16)" || ko E-037 "after crash: $out"
find "$E/replay" -name '.retention.yml.*.partial' -delete
DAY=2027-07-03 rp withdraw D-15 --repo "$E"
[ $code -eq 0 ] && grep -q "^withdrawn_ref: D-15$" "$R" && inv_has "doc['withdrawals'] == [{'decision_ref': 'D-14', 'withdrawn_ref': 'D-15', 'date': '2027-07-01'}]" \
  && ok E-038 "  and withdraw again completes the record, the first date kept" || ko E-038 "after crash retry: $out"
base; cp "$T/inv-store" "$INV"
DAY=2027-09-30 rp withdraw D-15 --repo "$E"
[ $code -eq 0 ] && grep -q "^withdrawn_ref: D-15$" "$R" && ok E-039 "an expired leave is withdrawn too" || ko E-039 "expired: $out"
base; cp "$T/inv-store" "$INV"; before="$(state)"
hold "$E"
LOCK_WAIT=0.3 rp withdraw D-15 --repo "$E"
unhold
has RW08 "did not release it within 0.3 seconds" && [ "$before" = "$(state)" ] && ok E-040 "the lock held by another command: RW08, nothing written" || ko E-040 "lock: $out"
mkdir -p "$T/nogit"
rp withdraw D-15 --repo "$T/nogit"
has RW01 "not inside a git repository" && ok E-041 "outside a git repository: RW01" || ko E-041 "nogit: $out"
base; cp "$T/inv-store" "$INV"; mv "$E/replay" "$T/replay-outside"; ln -s "$T/replay-outside" "$E/replay"; before="$(fp "$T/replay-outside")"
rp withdraw D-15 --repo "$E"
has RI01 "a control file is read in the repository's own folders only" && [ "$before" = "$(fp "$T/replay-outside")" ] \
  && ok E-042 "replay/ a symbolic link: RI01, nothing read or written through it" || ko E-042 "replay link: $out"
rm "$E/replay"; mv "$T/replay-outside" "$E/replay"
base; cp "$T/inv-store" "$INV"; perl -pi -e 's/^withdrawn_ref:.*/"withdrawn_ref": null/' "$R"; rbefore="$(cat "$R")"
rp withdraw D-15 --repo "$E"
[ $code -eq 0 ] && grep -qF "left as it is (the rewritten record would not read as the same record with withdrawn_ref set)" <<<"$out" \
  && [ "$rbefore" = "$(cat "$R")" ] && inv_has "doc['withdrawals'][0]['withdrawn_ref'] == 'D-15'" \
  && ok E-043 "a withdrawn_ref written so that the line rewrite would change the record: the record is left, the inventory records it" || ko E-043 "quoted: $out"
base; cp "$T/inv-store" "$INV"
swapped withdraw D-15 --repo "$E"
has RW08 "is not the folder the engagement's lock is held on" && grep -q "^withdrawn_ref: null" "$R" && cmp -s "$INV" "$T/inv-store" \
  && ok E-044 "the repository replaced while withdraw waited for the lock: RW08, nothing written in either" || ko E-044 "swap: $code $out"

# ---- the retention check reads the inventory ----
base
rp retention --repo "$E"
[ $code -eq 0 ] && ok E-050 "no inventory yet: the record holds" || ko E-050 "no inventory: $out"
printf 'inventory: 1\nstores: oops\nworkspaces: []\ntransitions: []\nwithdrawals: []\npurges: []\n' >"$INV"
rp retention --repo "$E"
has RT17 "RI02" && grep -qF "processing refuses until the inventory is whole again" <<<"$out" && ok E-051 "an inventory not whole: processing refuses (RT17)" \
  || ko E-051 "RT17: $out"
only RT17
rm -f "$INV"; ln -s "$T/inv-store" "$INV"
rp retention --repo "$E"
has RT17 "is a symbolic link" && ok E-052 "the inventory a symbolic link: RT17" || ko E-052 "RT17 link: $out"
rm -f "$INV"
{ yes_store; printf 'workspaces: []\ntransitions: []\nwithdrawals:\n- decision_ref: D-13\n  withdrawn_ref: D-15\n  date: 2027-06-01\npurges: []\n'; } | inventory
rp retention --repo "$E"
[ $code -eq 0 ] && ok E-053 "the withdrawal of another leave (D-13) does not touch D-14" || ko E-053 "other leave: $out"
{ yes_store; printf 'workspaces: []\ntransitions: []\nwithdrawals: []\npurges:\n- date: 2027-07-02\n  attested_by: the lead\n  decision_refs: [D-14]\n  stores: [%s]\n  workspaces: []\n  attested: [backups]\n' "$STORE"; } | inventory
rp retention --repo "$E"
has RT16 "records the purge of the leave D-14's data, confirmed on 2027-07-02" && ok E-054 "a purge recorded: processing under that leave refuses (RT16)" || ko E-054 "purged: $out"
python3 - "$kit/tools" "$E" <<'PY' && ok E-055 "stop and purge-check's check (processing=False) leaves out RT16 and RT17" || ko E-055 "processing=False"
import datetime, sys
sys.path.insert(0, sys.argv[1])
import replay
held, refusals = replay.check_retention(sys.argv[2], today=datetime.date(2027, 7, 1), processing=False)
sys.exit(0 if held is not None and not refusals else 1)
PY

# ---- the inventory is read whole ----
cat >"$T/form.py" <<'PY'
import copy, datetime, sys, yaml
sys.path.insert(0, sys.argv[1])
import replay
good = {"inventory": 1,
        "stores": [{"store": "/s/a", "device": 1, "decision_ref": "D-14", "recorded": "2027-07-01"}],
        "workspaces": [{"path": "/w/a", "device": 1, "assessment": "observability", "run": "baseline-1", "decision_ref": "D-14",
                        "registered": "2027-07-01"}],
        "transitions": [],
        "withdrawals": [{"decision_ref": "D-14", "withdrawn_ref": "D-15", "date": "2027-07-02"}],
        "purges": [{"date": "2027-07-03", "attested_by": "the lead", "decision_refs": ["D-14"], "stores": ["/s/a"],
                    "workspaces": ["/w/a"], "attested": ["backups"]}]}
assert replay.inventory_refusals(good) == [], replay.inventory_refusals(good)
d = copy.deepcopy(good)
exec(sys.argv[2])
got = replay.inventory_refusals(d)
rules = sorted({r for r, _ in got})
want = sys.argv[3]
text = "; ".join(m for _, m in got)
if rules == [want] and sys.argv[4] in text:
    sys.exit(0)
print(rules, text)
sys.exit(1)
PY
form() { local id="$1" what="$2" py="$3" rule="$4" text="$5"; run python3 "$T/form.py" "$kit/tools" "$py" "$rule" "$text"
  [ $code -eq 0 ] && ok "$id" "the inventory $what: $rule" || ko "$id" "$what: $out"; }
form E-060 "with a field it does not have" 'd["extra"] = 1' RI02 "'extra' is not a field of the inventory"
form E-061 "without a field" 'del d["purges"]' RI02 "purges is missing"
form E-062 "of another version" 'd["inventory"] = 2' RI02 "inventory is 1"
form E-063 "with version true" 'd["inventory"] = True' RI02 "inventory is 1"
form E-064 "with a part that is not a list" 'd["workspaces"] = None' RI02 "workspaces is a list"
form E-065 "with an entry of another form" 'd["stores"][0]["note"] = "x"' RI02 "stores entry 1 has exactly the fields"
form E-066 "with a relative store" 'd["stores"][0]["store"] = "s/a"' RI02 "stores entry 1: store is malformed"
form E-067 "with a date that is not one" 'd["withdrawals"][0]["date"] = "2027-02-30"' RI02 "withdrawals entry 1: date is malformed"
form E-068 "with an unknown type" 'd["workspaces"][0]["assessment"] = "security"' RI02 "assessment is malformed"
form E-069 "with a run id of another form" 'd["workspaces"][0]["run"] = "../x"' RI02 "run is malformed"
form E-070 "with no attested item" 'd["purges"][0]["attested"] = []' RI02 "attested is malformed"
form E-071 "with a placeholder for a leave" 'd["stores"][0]["decision_ref"] = "[D-NN]"' RI02 "decision_ref is malformed"
form E-072 "with a store and leave twice" 'd["stores"].append(dict(d["stores"][0]))' RI03 "the store and leave ('/s/a', 'D-14') is listed twice"
form E-073 "with a workspace twice" 'd["workspaces"].append(dict(d["workspaces"][0], run="baseline-2"))' RI03 "the workspace /w/a is listed twice"
form E-074 "with a run twice" 'd["workspaces"].append(dict(d["workspaces"][0], path="/w/b"))' RI03 "the run ('observability', 'baseline-1') is listed twice"
form E-075 "with a workspace inside another" 'd["workspaces"].append(dict(d["workspaces"][0], path="/w/a/in", run="baseline-2"))' RI03 "the workspaces /w/a and /w/a/in overlap"
form E-076 "with a leave withdrawn twice" 'd["withdrawals"].append(dict(d["withdrawals"][0], withdrawn_ref="D-16"))' RI03 "the withdrawal of D-14 is listed twice"
form E-077 "with a leave withdrawn by itself" 'd["withdrawals"][0]["withdrawn_ref"] = "D-14"' RI03 "is withdrawn by its own decision"
form E-078 "with a leave purged twice" 'd["purges"].append(dict(d["purges"][0], workspaces=[]))' RI03 "the purge of the leave D-14 is listed twice"
form E-079 "with a workspace purged twice" 'd["purges"].append(dict(d["purges"][0], decision_refs=[]))' RI03 "the purge of the workspace /w/a is listed twice"
form E-080 "with a purge of a workspace never registered" 'd["purges"][0]["workspaces"] = ["/w/z"]' RI03 "names the workspace /w/z, which is not registered"
form E-081 "with a purge of nothing" 'd["purges"][0]["stores"] = []; d["purges"][0]["workspaces"] = []' RI03 "confirms the deletion of nothing"
form E-169 "with a null leave" 'd["stores"][0]["decision_ref"] = None' RI02 "stores entry 1: decision_ref is malformed: None"
form E-170 "with a null entry in a purge's leaves" 'd["purges"][0]["decision_refs"] = [None]' RI02 "purges entry 1: decision_refs is malformed: [None]"
form E-171 "with a null withdrawing decision" 'd["withdrawals"][0]["withdrawn_ref"] = None' RI02 "withdrawals entry 1: withdrawn_ref is malformed: None"
form E-173 "with a device that is not a number" 'd["stores"][0]["device"] = True' RI02 "stores entry 1: device is malformed: True"
form E-215 "with two transitions from one leave" 'd["transitions"] = [dict(store="/s/a", from_ref="D-14", to_ref="D-16", date="2027-07-01", record_ref="D-14"), dict(store="/s/a", from_ref="D-14", to_ref="D-17", date="2027-07-01", record_ref="D-14")]' RI03 "the transition from ('/s/a', 'D-14') is listed twice"
form E-216 "with two transitions to one leave" 'd["transitions"] = [dict(store="/s/a", from_ref="D-14", to_ref="D-16", date="2027-07-01", record_ref="D-14"), dict(store="/s/a", from_ref="D-15", to_ref="D-16", date="2027-07-01", record_ref="D-15")]' RI03 "the transition to ('/s/a', 'D-16') is listed twice"
form E-217 "with a transition to its own leave" 'd["transitions"] = [dict(store="/s/a", from_ref="D-14", to_ref="D-14", date="2027-07-01", record_ref="D-14")]' RI03 "transitions entry 1 leads from D-14 to itself"
form E-218 "with transitions in a cycle" 'd["transitions"] = [dict(store="/s/a", from_ref="D-14", to_ref="D-16", date="2027-07-01", record_ref="D-14"), dict(store="/s/a", from_ref="D-16", to_ref="D-14", date="2027-07-02", record_ref="D-16")]' RI03 "the transitions of the store /s/a run in a cycle"
form E-224 "with a null leave in a transition" 'd["transitions"] = [dict(store="/s/a", from_ref=None, to_ref="D-16", date="2027-07-01", record_ref="D-14")]' RI02 "transitions entry 1: from_ref is malformed: None"
form E-180 "with a workspace inside a store" 'd["workspaces"][0]["path"] = "/s/a/w"; d["purges"][0]["workspaces"] = ["/s/a/w"]' RI03 "the workspace /s/a/w and the store /s/a overlap"
base; { yes_store; printf 'stores: []\nworkspaces: []\ntransitions: []\nwithdrawals: []\npurges: []\n'; } | inventory
rp purge-check --repo "$E"
has RI01 "stores is given twice" && ok E-082 "a key given twice in the inventory: RI01" || ko E-082 "dup key: $out"
printf 'inventory: 1\nstores: []\nworkspaces: []\ntransitions: []\nwithdrawals: []\npurges: [\n' >"$INV"
rp purge-check --repo "$E"
has RI01 "is not YAML" && ok E-083 "an inventory that is not YAML: RI01" || ko E-083 "not yaml: $out"
rm -f "$INV"; mkdir "$INV"
rp purge-check --repo "$E"
has RI01 "is not a regular file" && ok E-084 "an inventory that is a folder: RI01" || ko E-084 "folder: $out"
rmdir "$INV"

# ---- register_workspace() ----
base; cp "$T/inv-store" "$INV"
reg observability baseline-1 "$WS/obs-1"
[ $code -eq 0 ] && grep -qx "REGISTERED $WS/obs-1" <<<"$out" && [ ! -e "$WS/obs-1" ] \
  && inv_has "doc['workspaces'] == [{'path': '$WS/obs-1', 'device': $WDEV, 'assessment': 'observability', 'run': 'baseline-1', 'decision_ref': 'D-14', 'registered': '2027-07-01'}]" \
  && ok E-090 "a workspace is registered under the lock, before anything is made at its path" || ko E-090 "register: $out; $(cat "$INV")"
cp "$INV" "$T/inv-ws"; before="$(state)"
REG_LOCK=other OTHER="$WS" reg observability baseline-2 "$WS/obs-2"
has RI04 "is not the engagement's lock on its repository folder" && [ "$before" = "$(state)" ] \
  && ok E-091 "a descriptor of another folder: RI04, nothing written" || ko E-091 "other fd: $out"
hold "$E"
REG_LOCK=unlocked reg observability baseline-2 "$WS/obs-2"
unhold
has RI04 "the engagement's lock is not held by the descriptor given" && [ "$before" = "$(state)" ] \
  && ok E-092 "the repository's folder, while another command holds its lock: RI04" || ko E-092 "unlocked: $out"
reg security baseline-2 "$WS/obs-2"
has RI05 "the type is observability or sre" && [ "$before" = "$(state)" ] && ok E-093 "an unknown type: RI05" || ko E-093 "type: $out"
reg observability "../x" "$WS/obs-2"
has RI05 "the run id is letters, digits" && [ "$before" = "$(state)" ] && ok E-094 "a run id of another form: RI05" || ko E-094 "run: $out"
reg observability baseline-2 "runner/obs-2"
has RI06 "the workspace is an absolute path" && [ "$before" = "$(state)" ] && ok E-095 "a relative path: RI06" || ko E-095 "relative: $out"
reg observability baseline-2 "$E/work"
has RI06 "and the engagement repository" && [ "$before" = "$(state)" ] && ok E-096 "a workspace inside the repository: RI06" || ko E-096 "in repo: $out"
reg observability baseline-2 "$STORE/work"
has RI06 "and the store $STORE overlap" && [ "$before" = "$(state)" ] && ok E-097 "a workspace inside the store: RI06" || ko E-097 "in store: $out"
mkdir -p "$T/old-store"; OLD="$(cd "$T/old-store" && pwd -P)"; python3 - "$INV" "$T/old-store" <<'PY'
import os, sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
doc["stores"].append({"store": os.path.realpath(sys.argv[2]), "device": os.stat(sys.argv[2]).st_dev,
                      "decision_ref": "D-01", "recorded": "2027-01-01"})
open(sys.argv[1], "w").write(yaml.safe_dump(doc, sort_keys=False))
PY
cp "$INV" "$T/inv-ws2"; before="$(state)"
reg observability baseline-2 "$OLD/work"
has RI06 "the store $OLD the inventory lists overlap" && [ "$before" = "$(state)" ] \
  && ok E-098 "a workspace inside a store the inventory lists: RI06" || ko E-098 "old store: $out"
cp "$T/inv-ws" "$INV"; before="$(state)"
mkdir "$WS/there"
reg observability baseline-2 "$WS/there"
has RI07 "is there already" && ok E-099 "something at the path already: RI07" || ko E-099 "exists: $out"
rmdir "$WS/there"; before="$(state)"
reg sre baseline-1 "$WS/obs-1"
has RI08 "is the workspace registered for observability baseline-1" && [ "$before" = "$(state)" ] && ok E-100 "a path registered already: RI08" || ko E-100 "path twice: $out"
reg observability baseline-1 "$WS/obs-1b"
has RI08 "the observability run baseline-1 has a workspace registered already" && [ "$before" = "$(state)" ] && ok E-101 "a run registered already: RI08" || ko E-101 "run twice: $out"
reg sre baseline-1 "$WS/obs-1/inner"
has RI08 "overlaps the workspace registered for observability baseline-1" && [ "$before" = "$(state)" ] && ok E-102 "a path inside a registered workspace: RI08" || ko E-102 "nested: $out"
reg sre baseline-1 "$WS/sre-1"
[ $code -eq 0 ] && inv_has "[w['run'] for w in doc['workspaces']] == ['baseline-1', 'baseline-1'] and doc['workspaces'][1]['assessment'] == 'sre'" \
  && ok E-104 "the same run id for the other type: registered (run ids are per ledger)" || ko E-104 "sre: $out"
cp "$INV" "$T/inv-ws3"
python3 - "$INV" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
doc["withdrawals"].append({"decision_ref": "D-14", "withdrawn_ref": "D-15", "date": "2027-07-01"})
open(sys.argv[1], "w").write(yaml.safe_dump(doc, sort_keys=False))
PY
before="$(state)"
REG_CHECK=lenient reg observability baseline-3 "$WS/obs-3"
has RI09 "the retention check under the lock refuses: RT16 the inventory (replay/inventory.yml) records the withdrawal of the leave D-14" \
  && [ "$before" = "$(state)" ] && ok E-105 "the leave withdrawn in the inventory: RI09 (RT16)" || ko E-105 "withdrawn: $out"
rm -f "$INV"; before="$(state)"
DENY_LINK=1 reg observability baseline-1 "$WS/obs-1"
has RI10 "the workspace cannot be registered" && [ "$before" = "$(state)" ] && ok E-106 "the inventory cannot be written: RI10, nothing written" || ko E-106 "write: $out"
printf 'inventory: 1\n' >"$INV"; before="$(state)"
REG_CHECK=lenient reg observability baseline-1 "$WS/obs-1"
has RI09 "RT17 RI02" && grep -qF "stores is missing" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-107 "an inventory that is not whole: RI09 (RT17, RI02)" || ko E-107 "inv: $out"
cp "$T/inv-ws3" "$INV"
SWAP_ROOT=1 reg observability baseline-3 "$WS/obs-3"
swapped_ok=$code; swapped_out="$out"
rmdir "$E"; mv "$E.old" "$E"
code=$swapped_ok; out="$swapped_out"
has RI04 "is not the folder the engagement's lock is held on" && cmp -s "$INV" "$T/inv-ws3" \
  && ok E-108 "the repository folder replaced after the lock was taken: RI04" || ko E-108 "swap: $out"
chmod 000 "$WS"
reg observability baseline-3 "$WS/obs-3"
chmod 755 "$WS"
has RI07 "is there cannot be checked" && cmp -s "$INV" "$T/inv-ws3" && ok E-109 "a path whose presence cannot be checked: RI07, never taken for absent" || ko E-109 "unknown: $out"

# ---- purge-check ----
base; cp "$T/inv-ws3" "$INV"; rm -rf "${STORE:?}"; cp -Rp "$T/store-snapshot" "$STORE"; mkdir -p "$WS/obs-1"
before="$(state)"
rp purge-check --repo "$E"
has RP02 "$STORE/stage-4 is still there" && has RP03 "the observability workspace of baseline-1 is still there" \
  && grep -qF "observability: $STORE/stage-4 left" <<<"$out" && grep -qF "sre: $STORE/sre/stage-4 not there" <<<"$out" \
  && grep -qF "workspace sre baseline-1: $WS/sre-1 deleted" <<<"$out" && grep -qF -- "- backups of the store" <<<"$out" \
  && grep -qF -- "- copies the model provider retains" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-110 "purge-check lists both types' store folders, every workspace and the attested items, and refuses while any is left" \
  || ko E-110 "listing: $out"
only RP02 RP03
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
has RP02 "is still there" && [ "$before" = "$(state)" ] && ok E-111 "--confirm while a listed file is left: refused, nothing written" || ko E-111 "confirm left: $out"
rmdir "$WS/obs-1"
chmod -R u+w "$STORE/stage-4"; rm -rf "${STORE:?}/stage-4/snapshot" "${STORE:?}/stage-4/reference"
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
[ -f "$STORE/stage-4/reference-evidence.yml" ] && has RP02 "$STORE/stage-4 is still there" \
  && ok E-111a "an index left alone prevents purge confirmation" || ko E-111a "index: $out"
touch "$STORE/stray"; chmod -R u+w "$STORE/stage-4"; rm -rf "${STORE:?}/stage-4"; before="$(state)"
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
has RP02 "$STORE/stray is still there" && [ "$before" = "$(state)" ] && ok E-112 "one stray file in the store: refused" || ko E-112 "stray: $out"
only RP02
rm -f "$STORE/stray"; before="$(state)"
rp purge-check --repo "$E"
[ $code -eq 0 ] && grep -qF "once the attested items are deleted too, confirm with --confirm --attested-by NAME" <<<"$out" \
  && [ "$before" = "$(state)" ] && ok E-113 "nothing visible left: purge-check passes, writes nothing" || ko E-113 "clean: $out"
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --attest "the copy in the review tool"
[ $code -eq 0 ] && grep -qF "purge confirmed on 2027-07-01 by the engagement lead" <<<"$out" \
  && inv_has "doc['purges'] == [{'date': '2027-07-01', 'attested_by': 'the engagement lead', 'decision_refs': ['D-14'], 'stores': ['$STORE'], 'workspaces': sorted(['$WS/obs-1', '$WS/sre-1']), 'attested': ['backups of the store, wherever they are kept', 'copies the model provider retains under its own terms, as the leave names them', 'the copy in the review tool']}]" \
  && ok E-114 "--confirm records the dated confirmation: who attests, the leaves, stores, workspaces and attested items" || ko E-114 "confirm: $out; $(cat "$INV")"
cp "$INV" "$T/inv-purged"; before="$(state)"
DAY=2027-07-20 rp purge-check --repo "$E" --confirm --attested-by "someone else" --attest "the copy in the review tool"
[ $code -eq 0 ] && grep -qF "confirmed already: the confirmation above is kept as it is; nothing is written" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-115 "--confirm again, later, by another name: the first confirmation and its date kept, nothing written" || ko E-115 "retry: $out"
rp retention --repo "$E"
has RT16 "records the purge of the leave D-14's data" && ok E-116 "after the purge, processing under the leave refuses (RT16)" || ko E-116 "after purge: $out"
mkdir -p "$STORE/stage-4"; before="$(state)"
DAY=2027-07-20 rp purge-check --repo "$E" --confirm --attested-by "someone else"
has RP02 "$STORE/stage-4 is still there" && grep -qF "purge confirmed on 2027-07-01 by the engagement lead" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-117 "a file back after the confirmation: refused, the confirmation recorded kept" || ko E-117 "back: $out"
rmdir "$STORE/stage-4"

# a preparation pending and never settled, and a cleanup: reconciled by path, in one confirmation
base; cat >"$INV" <<EOF
inventory: 1
stores:
- {store: $STORE, device: $DEV, decision_ref: D-14, recorded: '2027-07-01'}
workspaces:
- {path: $WS/obs-8, device: $WDEV, assessment: observability, run: baseline-8, decision_ref: D-14, registered: '2027-07-01'}
- {path: $WS/obs-9, device: $WDEV, assessment: observability, run: baseline-9, decision_ref: D-14, registered: '2027-07-01'}
transitions: []
withdrawals: []
purges: []
pending:
- {path: $WS/obs-8, assessment: observability, run: baseline-8, recorded: '2027-07-01'}
- {path: $WS/obs-9, assessment: observability, run: baseline-9, recorded: '2027-07-01'}
cleanups:
- {path: $WS/obs-9, assessment: observability, run: baseline-9, residual: [$TP/moved-9], recorded: '2027-07-01'}
EOF
before="$(state)"
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
has RP10 "the preparation of the observability run baseline-8, pending since 2027-07-01, never settled" \
  && has RP10 "a failed prepare of the observability run baseline-9 could not remove: $TP/moved-9" \
  && grep -qF "$WS/obs-8 not verified deleted: unresolved preparation" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-311 "a preparation pending and a cleanup: --confirm refuses (RP10), their paths gone, nothing written" || ko E-311 "unresolved: $out"
only RP10
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --resolved "$WS/obs-9"
has RP10 "baseline-8" && ! grep -qF "$WS/obs-9: RP10" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-312 "--resolved for one of them: the other still refuses (RP10), nothing written" || ko E-312 "partial: $out"
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --resolved "$WS/obs-9" --resolved "$WS/obs-8"
[ $code -eq 0 ] && grep -qF "purge confirmed on 2027-07-01 by the engagement lead" <<<"$out" \
  && python3 - "$kit/tools" "$INV" "$WS" <<'PY' && ok E-313 "--resolved for both: confirmed; the confirmation records their paths in resolved, each described among the items attested, and the inventory is whole" || ko E-313 "reconciled: $out; $(cat "$INV")"
import sys, yaml
sys.path.insert(0, sys.argv[1])
import replay
doc, ws = yaml.safe_load(open(sys.argv[2])), sys.argv[3]
[p] = doc["purges"]
assert p["resolved"] == [f"{ws}/obs-8", f"{ws}/obs-9"], p
assert p["workspaces"] == [f"{ws}/obs-8", f"{ws}/obs-9"], p
assert any(x.startswith(f"reconciled by hand, {ws}/obs-8: the preparation") for x in p["attested"]), p
assert any(x.startswith(f"reconciled by hand, {ws}/obs-9: a failed prepare") for x in p["attested"]), p
assert replay.inventory_refusals(doc) == [], replay.inventory_refusals(doc)
assert replay.preparations_to_reconcile(doc).keys() == {f"{ws}/obs-8", f"{ws}/obs-9"}
PY
cp "$INV" "$T/inv-reconciled"; before="$(state)"
rp purge-check --repo "$E"
[ $code -eq 0 ] && ! grep -qF ": RP10 " <<<"$out" && grep -qF "the purge is confirmed already" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-314 "later, purge-check needs no --resolved: the confirmation's resolved reconciles them" || ko E-314 "later: $out"
DAY=2027-07-20 rp purge-check --repo "$E" --confirm --attested-by "someone else" --resolved "$WS/obs-8" --resolved "$WS/obs-9"
[ $code -eq 0 ] && grep -qF "confirmed already: the confirmation above is kept as it is; nothing is written" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-315 "the same --confirm again with the same --resolved: kept as it is, nothing written (RP09 retry)" || ko E-315 "retry: $out"
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --resolved "$WS/obs-9"
r1=$code; o1="$out"
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
[ $r1 -eq 1 ] && grep -qF ": RP09 " <<<"$o1" && has RP09 "is attested in it and not given now" && [ "$before" = "$(state)" ] \
  && ok E-316 "a retry with fewer --resolved, or none, is not that confirmation: RP09, nothing written" || ko E-316 "changed retry: $o1 / $out"
python3 - "$INV" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1])); del doc["purges"][0]["resolved"]
open(sys.argv[1], "w").write(yaml.safe_dump(doc, sort_keys=False))
PY
rp purge-check --repo "$E"
has RI03 "confirms $WS/obs-8 deleted, whose preparation is not settled, without reconciling it" && has RI03 "$WS/obs-9 deleted" \
  && ! grep -qF "confirmed already" <<<"$out" \
  && ok E-317 "the description attested without the path in resolved reconciles nothing: such a confirmation is not a whole inventory (RI03); the text is never the key" || ko E-317 "text: $out"
cp "$T/inv-reconciled" "$INV"
item="$(python3 -c 'import sys, yaml; d = yaml.safe_load(open(sys.argv[1])); print(next(x for x in d["purges"][0]["attested"] if x.startswith("reconciled by hand, " + sys.argv[2])))' "$INV" "$WS/obs-8")"
before="$(state)"
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --resolved "$WS/obs-9" --attest "$item"
has RP09 "resolved $WS/obs-9' is not attested in it" && [ "$before" = "$(state)" ] \
  && ok E-321 "a retry whose attested text is the confirmation's, word for word, with other --resolved paths: RP09, the paths compared as such" || ko E-321 "resolved set: $out"
python3 - "$kit/tools" "$INV" "$WS" <<'PY' && ok E-318 "the inventory's resolved name only pending or cleaned-up workspaces, each once across confirmations; a settlement has a pending preparation and no cleanup (RI03)" || ko E-318 "relations"
import copy, sys, yaml
sys.path.insert(0, sys.argv[1])
import replay
doc, ws = yaml.safe_load(open(sys.argv[2])), sys.argv[3]
def refused(d, text):
    got = replay.inventory_refusals(d)
    assert any(r == "RI03" and text in m for r, m in got), (text, got)
d = copy.deepcopy(doc); d["purges"][0]["resolved"].append(f"{ws}/obs-1"); refused(d, "reconciles " + f"{ws}/obs-1, which has no preparation pending")
d = copy.deepcopy(doc); d["purges"].append(dict(d["purges"][0])); refused(d, "listed twice")
d = copy.deepcopy(doc)
d["settled"] = [{"path": f"{ws}/obs-9", "assessment": "observability", "run": "baseline-9", "outcome": "prepared", "recorded": "2027-07-01"}]
refused(d, "which has a cleanup")
d = copy.deepcopy(doc); d["pending"] = d["pending"][1:]
d["settled"] = [{"path": f"{ws}/obs-8", "assessment": "observability", "run": "baseline-8", "outcome": "prepared", "recorded": "2027-07-01"}]
refused(d, f"settled entry 1 settles {ws}/obs-8, which has no preparation pending")
d = copy.deepcopy(doc); d["purges"][0]["resolved"] = []
assert any(r == "RI02" and "resolved is malformed" in m for r, m in replay.inventory_refusals(d))
d = copy.deepcopy(doc); d["pending"] = d["pending"][:1]
d["settled"] = [{"path": f"{ws}/obs-8", "assessment": "observability", "run": "baseline-8", "outcome": "done", "recorded": "2027-07-01"}]
assert any(r == "RI02" and "outcome is malformed" in m for r, m in replay.inventory_refusals(d))
PY
python3 - "$kit/tools" "$INV" "$WS" <<'PY' && ok E-320 "a preparation's lifecycle is checked when the inventory is read (RI03): settled or reconciled, never both; reconciled only by the confirmation of its workspace, and that one must; a cleanup only of a pending preparation; each step dated on or after the one before" || ko E-320 "lifecycle"
import copy, sys, yaml
sys.path.insert(0, sys.argv[1])
import replay
doc, ws = yaml.safe_load(open(sys.argv[2])), sys.argv[3]
w8, w9 = f"{ws}/obs-8", f"{ws}/obs-9"
assert replay.inventory_refusals(doc) == []
def only(d, text):
    got = replay.inventory_refusals(d)
    assert len(got) == 1 and got[0][0] == "RI03" and text in got[0][1], (text, got)
def settle(d, path, run, day="2027-07-01"):
    d.setdefault("settled", []).append({"path": path, "assessment": "observability", "run": run, "outcome": "retained",
                                        "recorded": day})
d = copy.deepcopy(doc); settle(d, w8, "baseline-8")
only(d, f"settles {w8}, which purges entry 1 reconciles: a preparation is settled or reconciled, never both")
d = copy.deepcopy(doc); d["purges"][0]["workspaces"].remove(w8)
only(d, f"reconciles {w8}, a workspace it does not confirm deleted")
d = copy.deepcopy(doc); d["purges"][0]["resolved"].remove(w8)
only(d, f"confirms {w8} deleted, whose preparation is not settled, without reconciling it")
d = copy.deepcopy(doc); d["purges"][0]["resolved"].remove(w8); settle(d, w8, "baseline-8")
assert replay.inventory_refusals(d) == [], replay.inventory_refusals(d)
d["settled"][0]["recorded"] = "2027-06-30"; d["workspaces"][0]["registered"] = d["pending"][0]["recorded"] = "2027-06-30"
assert replay.inventory_refusals(d) == [], replay.inventory_refusals(d)
d["pending"][0]["recorded"] = "2027-07-01"
only(d, f"{w8} is recorded on 2027-06-30, before its preparation was pending (2027-07-01)")
d = copy.deepcopy(doc); d["pending"][0]["recorded"] = "2027-06-30"
only(d, f"{w8} is pending from 2027-06-30, before it was registered (2027-07-01)")
d = copy.deepcopy(doc); d["pending"] = d["pending"][:1]; d["purges"][0]["resolved"].remove(w9)
only(d, f"cleanups entry 1 cleans up after {w9}, which has no preparation pending")
d = copy.deepcopy(doc); d["cleanups"][0]["recorded"] = "2027-06-30"
only(d, f"{w9} is recorded on 2027-06-30, before its preparation was pending (2027-07-01)")
d = copy.deepcopy(doc); d["cleanups"][0]["recorded"] = "2027-07-02"
only(d, f"reconciles {w9} on 2027-07-01, before what it reconciles was recorded (2027-07-02)")
# an ordinary confirmation of a settled workspace: on or after the settlement (same day, later day), never before
d = copy.deepcopy(doc); d["purges"][0]["resolved"].remove(w8); settle(d, w8, "baseline-8", "2027-07-01")
assert replay.inventory_refusals(d) == [], replay.inventory_refusals(d)
d["purges"][0]["date"] = "2027-07-05"
assert replay.inventory_refusals(d) == [], replay.inventory_refusals(d)
d["settled"][0]["recorded"] = "2027-07-06"
only(d, f"confirms {w8} deleted on 2027-07-05, before its preparation was settled (2027-07-06)")
PY
python3 - "$INV" "$WS" "$WDEV" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
doc["workspaces"].append({"path": f"{sys.argv[2]}/obs-7", "device": int(sys.argv[3]), "assessment": "observability",
                          "run": "baseline-7", "decision_ref": "D-14", "registered": "2027-07-02"})
open(sys.argv[1], "w").write(yaml.safe_dump(doc, sort_keys=False))
PY
before="$(state)"
DAY=2027-07-03 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --resolved "$WS/obs-8"
has RP06 "--resolved $WS/obs-8: reconciled already by an earlier confirmation" && [ "$before" = "$(state)" ] \
  && ok E-319 "a later confirmation never reconciles again what an earlier one did (RP06): a reconciliation belongs to one deletion event" || ko E-319 "again: $out"
cp "$T/inv-reconciled" "$INV"

# the record expired, withdrawn, missing or damaged: the inventory still lists, checks and confirms
leave_cases() {
  local id="$1" what="$2"
  cp "$T/inv-ws3" "$INV"; mkdir -p "$STORE/stage-4/snapshot"
  rp purge-check --repo "$E"
  local a="$code" o="$out"
  chmod -R u+w "$STORE"; rm -rf "${STORE:?}/stage-4"
  rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
  if [ "$a" -eq 1 ] && grep -qF ": RP02 $STORE/stage-4 is still there" <<<"$o" && [ $code -eq 0 ] && grep -qF "purge confirmed on" <<<"$out" \
    && inv_has "len(doc['purges']) == 1 and '$STORE' in doc['purges'][0]['stores']"; then ok "$id" "$what: purge-check lists the store from the inventory, refuses while it holds the snapshot, then confirms"
  else ko "$id" "$what: $a $o / $code $out"; fi
}
base; DAY=2027-09-30 leave_cases E-118 "the leave expired"
base; perl -pi -e 's/^withdrawn_ref:.*/withdrawn_ref: D-15/' "$R"; leave_cases E-119 "the leave withdrawn"
base; rm -f "$R"; leave_cases E-120 "the record missing"
base; printf 'decision_ref: [\n' >"$R"; leave_cases E-121 "the record not YAML"
base; perl -pi -e 's/^store:.*/store: relative\/store/' "$R"; cp "$T/inv-ws3" "$INV"; before="$(state)"
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
has RP04 "the record's store 'relative/store' is not an absolute path" && [ "$before" = "$(state)" ] \
  && ok E-122 "the record's store unusable: what it names cannot be checked, so nothing is confirmed (RP04)" || ko E-122 "relative store: $out"
only RP04
base; perl -pi -e "s|^store:.*|store: $T/moved-store|" "$R"; cp "$T/inv-ws3" "$INV"; mkdir -p "$T/moved-store/stage-4"
rp purge-check --repo "$E"
has RP02 "$T/moved-store/stage-4 is still there" && ok E-123 "a store the record names that the inventory does not: listed and checked too" || ko E-123 "moved: $out"
rm -rf "$T/moved-store"
base; cp "$T/inv-ws3" "$INV"; mv "$STORE" "$T/store-real"; ln -s "$T/store-real" "$STORE"
rp purge-check --repo "$E"
has RP02 "$STORE (a symbolic link; nothing is followed) is still there" && ok E-124 "the store a symbolic link: left, never followed (RP02)" || ko E-124 "store link: $out"
rm -f "$STORE"; mv "$T/store-real" "$STORE"
chmod 000 "$STORE"
rp purge-check --repo "$E"
chmod 755 "$STORE"
has RP04 "the store cannot be opened" && ok E-125 "a store that cannot be opened: RP04, never taken for deleted" || ko E-125 "unlistable: $out"
chmod 000 "$WS"
rp purge-check --repo "$E"
chmod 755 "$WS"
has RP04 "the workspace cannot be checked" && ok E-126 "a workspace that cannot be checked: RP04" || ko E-126 "ws unknown: $out"
base; perl -pi -e "s|^store:.*|store: $E/store|" "$R"; cp "$T/inv-ws3" "$INV"
rp purge-check --repo "$E"
has RP04 "overlaps the engagement repository" && ok E-127 "a store inside the repository: never listed (RP04)" || ko E-127 "overlap: $out"
base; rm -f "$R"
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
has RP05 "no store and no workspace is known" && [ ! -e "$INV" ] && ok E-128 "nothing known: --confirm refuses (RP05), writes nothing" || ko E-128 "nothing: $out"
base
rp purge-check --repo "$E" --confirm
has RP06 "name them with --attested-by" && ok E-129 "--confirm without --attested-by: RP06" || ko E-129 "no by: $out"
rp purge-check --repo "$E" --attested-by "the lead"
has RP06 "--attested-by goes with --confirm" && ok E-130 "--attested-by without --confirm: RP06" || ko E-130 "by alone: $out"
rp purge-check --repo "$E" --attest " "
has RP06 "an --attest item is empty" && ok E-131 "an empty --attest item: RP06" || ko E-131 "empty attest: $out"
rp purge-check --repo "$T/nogit"
has RP01 "not inside a git repository" && ok E-132 "outside a git repository: RP01" || ko E-132 "nogit: $out"
cp "$T/inv-ws3" "$INV"; before="$(state)"
hold "$E"
LOCK_WAIT=0.3 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
has RP07 "did not release it within 0.3 seconds" && [ "$before" = "$(state)" ] && ok E-133 "--confirm while the lock is held: RP07" || ko E-133 "lock: $out"
LOCK_WAIT=0.3 rp purge-check --repo "$E"
[ $code -eq 0 ] && ok E-134 "  the listing alone takes no lock: it runs while another command holds it" || ko E-134 "listing: $out"
unhold
DENY_RENAME="$E/replay/inventory.yml" rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
has RP08 "the confirmation cannot be written" && [ "$before" = "$(state)" ] && ok E-135 "the confirmation cannot be written: RP08, nothing left" || ko E-135 "write: $out"
printf 'inventory: 1\nstores: []\n' >"$INV"; before="$(state)"
rp purge-check --repo "$E"
has RI02 "workspaces is missing" && [ "$before" = "$(state)" ] && ok E-136 "an inventory that is not whole: purge-check refuses (RI02), never lists from half of it" || ko E-136 "inv: $out"
cp "$T/inv-ws3" "$INV"
swapped purge-check --repo "$E" --confirm --attested-by "the engagement lead"
has RP07 "is not the folder the engagement's lock is held on" && cmp -s "$INV" "$T/inv-ws3" \
  && ok E-137 "the repository replaced while --confirm waited for the lock: RP07, nothing written" || ko E-137 "swap: $code $out"
base; cp "$T/inv-purged" "$INV"; perl -pi -e 's/^decision_ref:.*/decision_ref: D-16/' "$R"
DAY=2027-08-02 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
[ $code -eq 0 ] && inv_has "len(doc['purges']) == 2 and doc['purges'][0] == $(python3 -c 'import sys, yaml; print(yaml.safe_load(open(sys.argv[1]))["purges"][0])' "$T/inv-purged") and doc['purges'][1]['decision_refs'] == ['D-16'] and doc['purges'][1]['workspaces'] == [] and doc['purges'][1]['date'] == '2027-08-02'" \
  && ok E-138 "a new leave on the same store: a second confirmation for it alone, the first kept" || ko E-138 "second: $out; $(cat "$INV")"

# ---- the inventory trusted: continuity, the leave's binding, durability, pinned checks ----
fresh_store() { chmod -R u+w "$STORE" 2>/dev/null || true; rm -rf "$STORE"; mkdir "$STORE"; }
with_data() { fresh_store; cp -Rp "$T/store-snapshot/." "$STORE/"; cp "$T/manifest-1" "$E/replay/manifest.yml"; }
# a missing inventory is never an empty one while replay activity is known
base; fresh_store; cp "$T/manifest-1" "$E/replay/manifest.yml"
rp retention --repo "$E"
has RT17 "the inventory is missing, and replay activity is known (the observability manifest)" \
  && ok E-150 "no inventory, a manifest there: processing refuses (RT17)" || ko E-150 "missing, manifest: $out"
only RT17
rm -f "$E/replay/manifest.yml"; mkdir -p "$E/replay/sre"; cp "$T/manifest-1" "$E/replay/sre/manifest.yml"
rp retention --repo "$E"
has RT17 "replay activity is known (the sre manifest)" && ok E-151 "no inventory, the other type's manifest there: processing refuses (RT17)" || ko E-151 "missing, sre: $out"
only RT17
rm -rf "$E/replay/sre"
DENY_LSTAT="$E/replay/manifest.yml" rp retention --repo "$E"
has RT17 "replay activity is known (the observability manifest)" \
  && ok E-182 "no inventory, whether a manifest is there cannot be told: taken as there, processing refuses (RT17)" || ko E-182 "lstat denied: $out"
only RT17
# entries are only ever added: an older copy restored over a committed one, or none, refuses
base; cp "$T/inv-withdrawn" "$INV"; git -C "$E" add -f replay/inventory.yml; git -C "$E" commit -q -m "the inventory" -- replay/inventory.yml
cp "$T/inv-store" "$INV"
rp retention --repo "$E"
has RT17 "its withdrawals do not continue the copy committed at" && ok E-152 "an older inventory restored over the committed one (the withdrawal gone): processing refuses (RT17)" || ko E-152 "restored: $out"
only RT17
rm -f "$INV"
rp retention --repo "$E"
has RT17 "HEAD holds the inventory and the working tree has none" && ok E-153 "the inventory deleted while git holds it: processing refuses (RT17)" || ko E-153 "deleted: $out"
only RT17
base; cp "$T/inv-store" "$INV"
DENY_GIT=cat-file rp retention --repo "$E"
has RT17 "whether the inventory continues the copy committed at HEAD cannot be checked (git cat-file fails" \
  && ok E-183 "git cannot tell what is committed: never taken for a continuation (RT17)" || ko E-183 "git fails: $out"
only RT17
git -C "$E" reset -q --soft HEAD~1; git -C "$E" reset -q -- replay/inventory.yml
# retained data is bound to the leave it was retained under
base; with_data; cp "$T/inv-store" "$INV"
rp retention --repo "$E"
[ $code -eq 0 ] && ok E-156 "data in the store, the manifest and the inventory's entry under the leave: processing goes on" || ko E-156 "bound: $out"
perl -pi -e 's/^decision_ref:.*/decision_ref: D-16/' "$R"
rp retention --repo "$E"
has RT18 "the store $STORE holds data retained under the leave D-14, not D-16: a leave reaches data retained under another only by a recorded transition" \
  && ok E-154 "the record repointed to another decision: the data retained under D-14 is never processed under D-16 (RT18)" || ko E-154 "repointed: $out"
only RT18
base; with_data; printf 'inventory: 1\nstores: []\nworkspaces: []\ntransitions: []\nwithdrawals: []\npurges: []\n' >"$INV"
rp retention --repo "$E"
has RT18 "data retained before the inventory recorded it (fresh engagements only)" \
  && ok E-155 "a store and manifest from before the inventory (an earlier release): processing refuses (RT18)" || ko E-155 "legacy: $out"
only RT18
# the folder's flush failing is not a durable registration
base; fresh_store; rm -f "$E/replay/manifest.yml"; sbefore="$(fp "$STORE")"
DENY_FSYNC="$E/replay" rp snapshot --repo "$E" --input-commit input --reference-commit reference --reason-input a --reason-reference b \
  --supplied F-001,F-002
has RS30 "replay/ cannot be flushed to disk" && grep -qF "it may be there, and is not taken as written" <<<"$out" \
  && [ "$sbefore" = "$(fp "$STORE")" ] && [ ! -e "$E/replay/manifest.yml" ] \
  && ok E-157 "the inventory's folder cannot be flushed: the snapshot refuses (RS30) and copies nothing" || ko E-157 "fsync snapshot: $out"
only RS30
base; cp "$T/inv-store" "$INV"
DENY_FSYNC="$E/replay" rp withdraw D-15 --repo "$E"
has RW09 "the withdrawal cannot be recorded" && grep -qF "it may be there, and is not taken as written" <<<"$out" && grep -q "^withdrawn_ref: null" "$R" \
  && ok E-158 "withdraw: the inventory's folder cannot be flushed: RW09, the record not rewritten" || ko E-158 "fsync withdraw: $out"
only RW09
base; cp "$T/inv-store" "$INV"
DENY_FSYNC=1 reg observability baseline-9 "$WS/obs-9"
has RI10 "it may be there, and is not taken as written" && [ ! -e "$WS/obs-9" ] \
  && ok E-159 "a registration whose folder cannot be flushed: RI10, the caller makes nothing" || ko E-159 "fsync reg: $out"
only RI10
# registration comes before the snapshot copies anything
base; fresh_store; rm -f "$E/replay/manifest.yml" "$T/order"
ORDER_STORE="$STORE" ORDER_FILE="$T/order" ORDER_REPO="$E" rp snapshot --repo "$E" --input-commit input --reference-commit reference \
  --reason-input a --reason-reference b --supplied F-001,F-002
[ $code -eq 0 ] && [ "$(cat "$T/order" 2>/dev/null)" = "listed=True" ] \
  && ok E-160 "when the snapshot makes its first folder in the store, the inventory already lists the store" || ko E-160 "order: $code $(cat "$T/order" 2>/dev/null) $out"
# a temporary file left after a publication is reported apart
base; fresh_store; rm -f "$E/replay/manifest.yml"
DENY_UNLINK="$E/replay/.inventory.yml.*.partial" rp snapshot --repo "$E" --input-commit input --reference-commit reference \
  --reason-input a --reason-reference b --supplied F-001,F-002
[ $code -eq 0 ] && grep -qF "written; a temporary file could not be removed and is left: $E/replay/.inventory.yml." <<<"$out" \
  && inv_has "len(doc['stores']) == 1" && [ -e "$E/replay/manifest.yml" ] \
  && ok E-175 "the inventory published, its temporary name not removed: reported apart, the snapshot goes on" || ko E-175 "cleanup: $code $out"
find "$E/replay" -name '.inventory.yml.*.partial' -delete; rm -f "$E/replay/manifest.yml"; fresh_store
# every control file under one policy
base; cp "$T/inv-store" "$INV"; mv "$R" "$T/r-away"; ln -s "$T/r-away" "$R"
rp retention --repo "$E"
has RT01 "is a symbolic link: a control file is never read through one" && ok E-161 "the record a symbolic link: the retention check refuses (RT01)" || ko E-161 "record link: $out"
only RT01
rm -f "$R"; base; cp "$T/inv-store" "$INV"
SWAP_CONTROL="$R" rp retention --repo "$E"
has RT01 "changed while it was checked" && ok E-181 "the record replaced between its check and its opening: RT01, the file read is the one checked" || ko E-181 "control swap: $out"
only RT01
rm -f "$R.was"; mv "$R" "$T/r-away"; ln -s "$T/r-away" "$R"
mkdir -p "$T/other-store/stage-4"; perl -pi -e "s|^store:.*|store: $T/other-store|" "$T/r-away"
rp purge-check --repo "$E"
grep -qF "retention record: cannot be read (RT01)" <<<"$out" && ! grep -qF "$T/other-store" <<<"$out" \
  && ok E-162 "purge-check: the record a symbolic link is not read through it, the store it names not listed" || ko E-162 "purge record link: $out"
rm -f "$R"; rm -rf "$T/other-store" "$T/r-away"
# purge-check: a deletion is verified on the folder and device recorded, never on a path alone
pinned() { python3 - "$T/inv-store" "$INV" "$1" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
exec(sys.argv[3])
open(sys.argv[2], "w").write(yaml.safe_dump(doc, sort_keys=False))
PY
}
base; fresh_store; pinned "doc['stores'][0]['store'] = '$T/volume/store'"
rp purge-check --repo "$E"
has RP04 "the store is not there, nor is its folder $T/volume" && grep -qF "store $T/volume/store: cannot be checked" <<<"$out" \
  && ok E-163 "a store whose folder is gone (a volume not mounted): unavailable (RP04), never deleted" || ko E-163 "unmounted: $out"
pinned "doc['stores'][0]['device'] = 999999"
rp purge-check --repo "$E"
has RP04 "is on another device than the one recorded" && ok E-164 "a store there on another device than recorded: changed (RP04)" || ko E-164 "device: $out"
rmdir "$STORE"
rp purge-check --repo "$E"
has RP04 "on another device than the one recorded: changed or unavailable" && ok E-165 "a store gone, its folder on another device than recorded: not verified deleted (RP04)" || ko E-165 "device gone: $out"
mkdir "$STORE"
pinned "doc['workspaces'] = [{'path': '$WS/obs-1', 'device': 999999, 'assessment': 'observability', 'run': 'baseline-1', 'decision_ref': 'D-14', 'registered': '2027-07-01'}]"
rp purge-check --repo "$E"
has RP04 "the workspace is not there, and its folder $WS is on another device" && ok E-166 "a workspace gone, its folder on another device: not verified deleted (RP04)" || ko E-166 "ws device: $out"
mkdir -p "$T/real-vol/store"; ln -s "$T/real-vol" "$T/vol-link"
pinned "doc['stores'][0]['store'] = '$T/vol-link/store'"
rp purge-check --repo "$E"
has RP04 "is reached through a symbolic link now" && ok E-167 "a store reached through a symbolic link now: changed (RP04), never listed through it" || ko E-167 "parent link: $out"
rm -rf "$T/vol-link" "$T/real-vol"
mkdir -p "$T/real-vol/sub"; ln -s "$T/real-vol" "$T/vol-link"
pinned "doc['stores'][0]['store'] = '$T/vol-link/sub/store'"
rp purge-check --repo "$E"
has RP04 "its folder $T/vol-link/sub is not the folder recorded" && ok E-227 "a store gone, its folder reached through a symbolic link now: not verified deleted (RP04)" || ko E-227 "gone via link: $out"
rm -rf "$T/vol-link" "$T/real-vol"
# containment is checked each time the inventory is read
pinned "doc['workspaces'] = [{'path': '$E/work', 'device': $WDEV, 'assessment': 'observability', 'run': 'baseline-1', 'decision_ref': 'D-14', 'registered': '2027-07-01'}]"
rp purge-check --repo "$E"
has RI03 "$E/work and the engagement repository $E overlap" && ok E-168 "a workspace inside the repository in the inventory: RI03 when read" || ko E-168 "ws in repo: $out"
only RI03
pinned "doc['stores'][0]['store'] = '$E/store'"
rp purge-check --repo "$E"
has RI03 "$E/store and the engagement repository $E overlap" && ok E-174 "a store inside the repository in the inventory: RI03 when read" || ko E-174 "store in repo: $out"
only RI03
# a null leave is never taken for one
pinned "doc['withdrawals'] = [{'decision_ref': None, 'withdrawn_ref': 'D-15', 'date': '2027-07-01'}]"
rp retention --repo "$E"
has RT17 "withdrawals entry 1: decision_ref is malformed: None" && ok E-172 "a null leave in the inventory: processing refuses (RT17, RI02)" || ko E-172 "null: $out"
only RT17
# withdraw again with a record the line rewrite cannot hold: says why
base; cp "$T/inv-withdrawn" "$INV"; perl -pi -e 's/^withdrawn_ref:.*/withdrawn_ref:\n  - D-1/' "$R"; before="$(state)"
DAY=2027-07-09 rp withdraw D-15 --repo "$E"
[ $code -eq 0 ] && grep -qF "nothing is written" <<<"$out" && grep -qF "left as it is (withdrawn_ref's value runs over more than one line)" <<<"$out" \
  && [ "$before" = "$(state)" ] && ok E-176 "withdraw again, the record not rewritable: says why it is left, writes nothing" || ko E-176 "retry why: $out"
# register_workspace() checks the leave again under the lock
base; cp "$T/inv-store" "$INV"; perl -pi -e 's/^withdrawn_ref:.*/withdrawn_ref: D-15/' "$R"; before="$(state)"
REG_CHECK=lenient reg observability baseline-9 "$WS/obs-9"
has RI09 "the retention check under the lock refuses: RT10" && [ "$before" = "$(state)" ] \
  && ok E-177 "a caller's check that let a withdrawn leave through: register_workspace() refuses on its own (RI09)" || ko E-177 "stale: $out"
only RI09 RT10  # RT10 is named inside RI09
# the caller's retention is never trusted: the entry carries the leave the fresh check read
base; fresh_store; rm -f "$E/replay/manifest.yml"; cp "$T/inv-store" "$INV"
REG_STALE_REF=D-13 reg observability baseline-8 "$WS/obs-8"
[ $code -eq 0 ] && inv_has "doc['workspaces'][-1]['decision_ref'] == 'D-14'" \
  && ok E-228 "a caller's Retention naming another leave: the workspace is registered under the leave the record names now" || ko E-228 "stale ref: $out; $(cat "$INV")"
# a confirmation is never changed: an item attested later is refused, not reported confirmed
base; cp "$T/inv-purged" "$INV"; before="$(state)"
DAY=2027-07-20 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --attest "the copy in the review tool" --attest "a printed copy"
has RP09 "on 2027-07-01, and the items given now are not the items of that confirmation: 'a printed copy' is not attested in it" && [ "$before" = "$(state)" ] \
  && ok E-178 "--confirm again with an item the confirmation does not hold: RP09, nothing written" || ko E-178 "attest later: $out"
only RP09
DAY=2027-07-20 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --attest "the copy in the review tool"
[ $code -eq 0 ] && grep -qF "confirmed already" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-179 "--confirm again with the items it holds: confirmed already, nothing written" || ko E-179 "same items: $out"
DAY=2027-07-20 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
has RP09 "'the copy in the review tool' is attested in it and not given now" && [ "$before" = "$(state)" ] \
  && ok E-291 "--confirm again with an item fewer: RP09 (a retry gives exactly the items confirmed), nothing written" || ko E-291 "item fewer: $out"
only RP09

# ---- reauthorize: the retained data passes to a later decision, by a recorded transition ----
TR="{'store': '$STORE', 'from_ref': 'D-14', 'to_ref': 'D-16', 'date': '2027-07-01', 'record_ref': 'D-14'}"
base; with_data; cp "$T/inv-store" "$INV"
want="$(sed 's/^decision_ref:.*/decision_ref: D-16/' "$R")"
rp reauthorize D-16 --repo "$E"
[ $code -eq 0 ] && grep -qF "reauthorized: the data in $STORE, from D-14 to D-16, on 2027-07-01" <<<"$out" && [ "$(cat "$R")" = "$want" ] \
  && inv_has "doc['transitions'] == [$TR]" \
  && ok E-190 "reauthorize D-16: the inventory records the transition (store, from, to, date, what the record said), then the record names D-16, every other line kept" \
  || ko E-190 "reauthorize: $code $out; $(cat "$INV")"
grep -qF "processing under D-16 still needs the retention check to hold" <<<"$out" && ! grep -qF "processing goes on" <<<"$out" \
  && ok E-254 "  it says the transfer is recorded, and that processing under D-16 still needs the retention check, never that it goes on" \
  || ko E-254 "reauthorize wording: $out"
cp "$R" "$T/r-reauth"; cp "$INV" "$T/inv-reauth"
rp retention --repo "$E"
[ $code -eq 0 ] && ok E-191 "  processing goes on under D-16: the transitions lead from the manifest's leave to the record's" || ko E-191 "chain: $out"
base; cp "$T/inv-reauth" "$INV"
rp retention --repo "$E"
has RT18 "transferred to D-16 (D-14 -> D-16), not D-14" && ok E-192 "  the old record restored: the data is never processed under D-14 again (RT18)" || ko E-192 "old: $out"
only RT18
before="$(state)"
DAY=2027-07-05 rp reauthorize D-16 --repo "$E"
[ $code -eq 0 ] && grep -qF "on 2027-07-01 (recorded then, kept)" <<<"$out" && [ "$(cat "$R")" = "$want" ] && cmp -s "$INV" "$T/inv-reauth" \
  && ok E-195 "  reauthorize D-16 again: the record completed, the inventory's entry and its date kept" || ko E-195 "complete: $out"
before="$(state)"
DAY=2027-07-06 rp reauthorize D-16 --repo "$E"
[ $code -eq 0 ] && grep -qF "the record and the inventory say so already, nothing is written" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-196 "  and once more: nothing written" || ko E-196 "done: $out"
# a crash between the inventory and the record
base; with_data; cp "$T/inv-store" "$INV"
CRASH_RENAME="$E/replay/retention.yml" rp reauthorize D-16 --repo "$E"
[ $code -eq 3 ] && grep -q "^decision_ref: D-14" "$R" && inv_has "doc['transitions'] == [$TR]" \
  && ok E-193 "a crash between the inventory and the record: the inventory holds the transition, the record names D-14" || ko E-193 "crash: $code $out"
find "$E/replay" -name '.retention.yml.*.partial' -delete
rp retention --repo "$E"
has RT18 "transferred to D-16" && ok E-194 "  processing refuses: the data is no longer usable under D-14, not yet under D-16 (RT18)" || ko E-194 "after crash: $out"
before="$(state)"
rp reauthorize D-15 --repo "$E"
has RA10 "was transferred from D-14 to D-16 on 2027-07-01, and the record does not name it yet" && [ "$before" = "$(state)" ] \
  && ok E-197 "  reauthorize another decision meanwhile: RA10, nothing written" || ko E-197 "pending other: $out"
only RA10
# the leave transferred only from the record's leave to one other decision of the register
base; with_data; cp "$T/inv-store" "$INV"; before="$(state)"
rp reauthorize D-14 --repo "$E"
has RA02 "D-14 is the record's leave already" && [ "$before" = "$(state)" ] && ok E-198 "reauthorize the record's own leave: RA02" || ko E-198 "same: $out"
only RA02
rp reauthorize D-99 --repo "$E"
has RA04 "D-99 is not in the decision register" && [ "$before" = "$(state)" ] && ok E-199 "a decision not in the register: RA04" || ko E-199 "absent: $out"
only RA04
rp reauthorize D-17 --repo "$E"
has RA05 "D-17 is in the decision register" && [ "$before" = "$(state)" ] && ok E-200 "a decision listed twice: RA05" || ko E-200 "twice: $out"
only RA05
rp reauthorize D-16 --repo "$E" --decisions "$T/no-register.md"
has RA03 "cannot read the register" && [ "$before" = "$(state)" ] && ok E-201 "the register cannot be read: RA03" || ko E-201 "register: $out"
only RA03
rp reauthorize "[D-NN]" --repo "$E"
has RA02 "names one decision of the register, as text" && [ "$before" = "$(state)" ] && ok E-202 "a placeholder: RA02" || ko E-202 "placeholder: $out"
rp reauthorize D-16 --repo "$T/nogit"
has RA01 "not inside a git repository" && ok E-203 "outside a git repository: RA01" || ko E-203 "nogit: $out"
hold "$E"
LOCK_WAIT=0.3 rp reauthorize D-16 --repo "$E"
unhold
has RA11 "did not release it within 0.3 seconds" && [ "$before" = "$(state)" ] && ok E-204 "the lock held by another command: RA11, nothing written" || ko E-204 "lock: $out"
swapped reauthorize D-16 --repo "$E"
has RA11 "is not the folder the engagement's lock is held on" && cmp -s "$INV" "$T/inv-store" && grep -q "^decision_ref: D-14" "$R" \
  && ok E-222 "the repository replaced while reauthorize waited for the lock: RA11, nothing written" || ko E-222 "swap: $out"
perl -pi -e 's/^store:.*/store: relative\/store/' "$R"; before="$(state)"
rp reauthorize D-16 --repo "$E"
has RA06 "the record's store 'relative/store' is not an absolute path" && [ "$before" = "$(state)" ] && ok E-205 "a record without an absolute store: RA06" || ko E-205 "store: $out"
only RA06
# withdrawal means deletion: a withdrawn or purged leave is never transferred
base; with_data; cp "$T/inv-store" "$INV"; perl -pi -e 's/^withdrawn_ref:.*/withdrawn_ref: D-15/' "$R"; before="$(state)"
rp reauthorize D-16 --repo "$E"
has RA07 "the record says the leave D-14 is withdrawn by D-15" && [ "$before" = "$(state)" ] && ok E-206 "the record withdrawn: RA07, never transferred" || ko E-206 "rec withdrawn: $out"
only RA07
base; with_data; cp "$T/inv-withdrawn" "$INV"; before="$(state)"
rp reauthorize D-16 --repo "$E"
has RA07 "records the withdrawal of the leave D-14 by D-15" && [ "$before" = "$(state)" ] && ok E-207 "the inventory records the withdrawal (the record restored): RA07" || ko E-207 "inv withdrawn: $out"
only RA07
base; with_data; pinned "doc['purges'] = [{'date': '2027-07-01', 'attested_by': 'the lead', 'decision_refs': ['D-16'], 'stores': ['$T/old'], 'workspaces': [], 'attested': ['backups']}]"; before="$(state)"
rp reauthorize D-16 --repo "$E"
has RA08 "records the purge of the leave D-16's data" && [ "$before" = "$(state)" ] && ok E-208 "a decision whose data is purged: RA08" || ko E-208 "to purged: $out"
only RA08
base; with_data; cp "$T/inv-reauth" "$INV"; cp "$T/r-reauth" "$R"; before="$(state)"
rp reauthorize D-14 --repo "$E"
has RA08 "passed through D-14 already" && [ "$before" = "$(state)" ] && ok E-209 "back to a decision the data passed through: RA08 (no cycle)" || ko E-209 "cycle: $out"
only RA08
# a chain: D-14 to D-16 to D-15
rp reauthorize D-15 --repo "$E"
[ $code -eq 0 ] && grep -q "^decision_ref: D-15" "$R" && inv_has "[(t['from_ref'], t['to_ref']) for t in doc['transitions']] == [('D-14', 'D-16'), ('D-16', 'D-15')]" \
  && ok E-213 "a chain D-14, D-16, D-15: recorded one transition at a time" || ko E-213 "chain: $out"
rp retention --repo "$E"
[ $code -eq 0 ] && ok E-223 "  processing goes on under D-15 along the chain" || ko E-223 "chain processing: $out"
cp "$INV" "$T/inv-chain"; cp "$R" "$T/r-chain"
python3 - "$INV" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
doc["withdrawals"].append({"decision_ref": "D-14", "withdrawn_ref": "D-17", "date": "2027-07-02"})
open(sys.argv[1], "w").write(yaml.safe_dump(doc, sort_keys=False))
PY
rp retention --repo "$E"
has RT16 "records the withdrawal of the leave D-14" && ok E-214 "  a leave the data passed through recorded withdrawn: processing refuses (RT16)" || ko E-214 "chain withdrawn: $out"
only RT16
# nothing retained, or not bound to the leave
base; fresh_store; rm -f "$E/replay/manifest.yml"; cp "$T/inv-store" "$INV"; before="$(state)"
rp reauthorize D-16 --repo "$E"
has RA09 "no data is retained in $STORE: no manifest is there" && [ "$before" = "$(state)" ] && ok E-210 "no data retained: RA09" || ko E-210 "none: $out"
only RA09
base; with_data; printf 'inventory: 1\nstores: []\nworkspaces: []\ntransitions: []\nwithdrawals: []\npurges: []\n' >"$INV"; before="$(state)"
rp reauthorize D-16 --repo "$E"
has RA09 "the inventory has no entry of $STORE leading to D-14" && [ "$before" = "$(state)" ] && ok E-211 "data from before the inventory: RA09, never transferred" || ko E-211 "legacy: $out"
only RA09
base; with_data; cp "$T/inv-store" "$INV"; before="$(state)"
DENY_RENAME="$E/replay/inventory.yml" rp reauthorize D-16 --repo "$E"
has RA12 "the transition cannot be recorded" && [ "$before" = "$(state)" ] && ok E-212 "the inventory cannot be written: RA12, the record untouched" || ko E-212 "write: $out"
only RA12
# a purged leave's entry is set aside: a new leave snapshots into the same store, and only its own
# snapshot is processed there
base; fresh_store; rm -f "$E/replay/manifest.yml"; cp "$T/inv-purged" "$INV"; perl -pi -e 's/^decision_ref:.*/decision_ref: D-16/' "$R"
snap() { rp snapshot --repo "$E" --input-commit input --reference-commit reference --reason-input a --reason-reference b \
  --supplied F-001,F-002; }
DAY=2027-08-02 snap
s_code=$code; s_out="$out"
DAY=2027-08-02 rp verify --repo "$E"
[ $s_code -eq 0 ] && [ $code -eq 0 ] && grep -q "^decision_ref: D-16" "$E/replay/manifest.yml" \
  && inv_has "doc['stores'][-1] == {'store': '$STORE', 'device': $DEV, 'decision_ref': 'D-16', 'recorded': '2027-08-02'} and doc['purges'][0]['decision_refs'] == ['D-14']" \
  && ok E-225 "the store's data under D-14 purged, a new snapshot written under D-16 (its entry recorded first): verify reads it under D-16" \
  || ko E-225 "after purge: $s_code $s_out / $code $out; $(cat "$INV")"
fresh_store; cp -Rp "$T/store-snapshot/." "$STORE/"; cp "$T/manifest-1" "$E/replay/manifest.yml"
DAY=2027-08-02 rp verify --repo "$E"
has RT18 "the manifest was written under D-14, whose data the inventory records purged" \
  && ok E-238 "  the purged D-14 snapshot restored from a backup in its place: verify refuses it (RT18), though the store is D-16's" || ko E-238 "restored: $out"
only RT18
base; with_data; printf 'inventory: 1\n' >"$INV"; before="$(state)"
rp reauthorize D-16 --repo "$E"
has RI02 "stores is missing" && [ "$before" = "$(state)" ] && ok E-226 "reauthorize with an inventory that is not whole: RI02, nothing written" || ko E-226 "inv: $out"
only RI02
# purge-check lists by store whatever the chain, and its confirmation covers every decision in it
base; cp "$T/inv-chain" "$INV"; cp "$T/r-chain" "$R"; fresh_store
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
[ $code -eq 0 ] && inv_has "sorted(doc['purges'][0]['decision_refs']) == ['D-14', 'D-15', 'D-16'] and doc['purges'][0]['stores'] == ['$STORE']" \
  && ok E-219 "a purge confirmed after a chain covers D-14, D-16 and D-15" || ko E-219 "purge chain: $out; $(cat "$INV")"

# ---- the transaction's boundaries: retries, continuity, provenance, devices, the lock ----
# a retry relies on an entry found only once it is established on disk
base; fresh_store; rm -f "$E/replay/manifest.yml"; cp "$T/inv-store" "$INV"; sbefore="$(fp "$STORE")"
DENY_FSYNC="$E/replay" snap
has RS30 "cannot be flushed to disk" && [ "$sbefore" = "$(fp "$STORE")" ] && [ ! -e "$E/replay/manifest.yml" ] \
  && ok E-229 "the snapshot again, its store entry found but not established on disk: RS30, nothing copied" || ko E-229 "settle snapshot: $out"
only RS30
base; cp "$T/inv-withdrawn" "$INV"; cp "$T/r-withdrawn" "$R"; before="$(state)"
DENY_FSYNC="$E/replay" rp withdraw D-15 --repo "$E"
has RW09 "the withdrawal is in the inventory, but it is not established on disk" && [ "$before" = "$(state)" ] \
  && ok E-230 "withdraw again, all recorded but the inventory not established on disk: RW09, never reported as done" || ko E-230 "settle withdraw done: $out"
only RW09
base; cp "$T/inv-withdrawn" "$INV"; before="$(state)"
DENY_FSYNC="$E/replay" rp withdraw D-15 --repo "$E"
has RW09 "it is not established on disk" && grep -q "^withdrawn_ref: null" "$R" && [ "$before" = "$(state)" ] \
  && ok E-231 "withdraw again to complete the record, the inventory not established on disk: RW09, the record not rewritten" || ko E-231 "settle withdraw record: $out"
only RW09
base; with_data; cp "$T/inv-reauth" "$INV"; before="$(state)"
DENY_FSYNC="$E/replay" rp reauthorize D-16 --repo "$E"
has RA12 "the transition is in the inventory, but it is not established on disk" && grep -q "^decision_ref: D-14" "$R" && [ "$before" = "$(state)" ] \
  && ok E-232 "reauthorize again to complete a pending transition not established on disk: RA12, the record not rewritten" || ko E-232 "settle reauth: $out"
only RA12
base; fresh_store; rm -f "$E/replay/manifest.yml"; rm -rf "$WS/obs-1" "$WS/sre-1"; cp "$T/inv-purged" "$INV"; before="$(state)"
DENY_FSYNC="$E/replay" DAY=2027-07-20 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --attest "the copy in the review tool"
has RP08 "the confirmation is in the inventory, but it is not established on disk" && [ "$before" = "$(state)" ] \
  && ok E-233 "--confirm again, the confirmation found but not established on disk: RP08, never reported as confirmed" || ko E-233 "settle purge: $out"
only RP08
# the authoritative entries are appended only to an inventory that continues the committed copy
base; with_data; cp "$T/inv-ws3" "$INV"; git -C "$E" add -f replay/inventory.yml; git -C "$E" commit -q -m "the inventory" -- replay/inventory.yml
cp "$T/inv-store" "$INV"; before="$(state)"
rp withdraw D-15 --repo "$E"
has RI11 "its workspaces do not continue the copy committed at HEAD" && [ "$before" = "$(state)" ] \
  && ok E-234 "withdraw on an older inventory restored over the committed one: RI11, nothing written" || ko E-234 "continuity withdraw: $out"
only RI11
rp reauthorize D-16 --repo "$E"
has RI11 "its workspaces do not continue the copy committed at HEAD" && [ "$before" = "$(state)" ] \
  && ok E-235 "reauthorize on it: RI11, nothing written" || ko E-235 "continuity reauth: $out"
only RI11
fresh_store; rm -f "$E/replay/manifest.yml"; before="$(state)"
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
has RI11 "a confirmation is never recorded against it" && [ "$before" = "$(state)" ] \
  && ok E-236 "--confirm on it (the workspaces it omits would never be confirmed): RI11, nothing written" || ko E-236 "continuity purge: $out"
only RI11
rp purge-check --repo "$E"
[ $code -eq 0 ] && grep -qF "listed as it is, and --confirm refuses until it is restored (RI11)" <<<"$out" && grep -qF "store $STORE: deleted" <<<"$out" \
  && ok E-237 "  the listing alone still runs on it, for recovery, and says the confirmation refuses" || ko E-237 "continuity listing: $code $out"
git -C "$E" reset -q --soft HEAD~1; git -C "$E" reset -q -- replay/inventory.yml
# the snapshot read is bound to its own entry: leave, date, device
base; with_data; cp "$T/inv-store" "$INV"
perl -pi -e 's/^decision_ref:.*/decision_ref: D-16/' "$E/replay/manifest.yml"
rp verify --repo "$E"
has RT18 "the manifest was written under D-16, and the inventory records no store $STORE under it" \
  && ok E-239 "a manifest written under a leave the inventory records no store for: verify refuses (RT18)" || ko E-239 "no entry: $out"
only RT18
cp "$T/manifest-1" "$E/replay/manifest.yml"; pinned "doc['stores'][0]['recorded'] = '2027-07-05'"
DAY=2027-07-06 rp verify --repo "$E"
has RT18 "before the store's entry under D-14 was recorded (2027-07-05)" \
  && ok E-240 "a manifest dated before its store's entry was recorded (an older snapshot): verify refuses (RT18)" || ko E-240 "older: $out"
only RT18
pinned "doc['stores'][0]['device'] = 999999"
rp verify --repo "$E"
has RT18 "on device 999999, and it is on device $DEV now" \
  && ok E-241 "the store on another device than its entry records: verify refuses to use it (RT18)" || ko E-241 "device use: $out"
only RT18
fresh_store; rm -f "$E/replay/manifest.yml"; sbefore="$(fp "$STORE")"
snap
has RS30 "on device 999999, and it is on device $DEV now" && [ "$sbefore" = "$(fp "$STORE")" ] && [ ! -e "$E/replay/manifest.yml" ] \
  && ok E-242 "the snapshot, its store entry found on another device: RS30, nothing copied" || ko E-242 "device note: $out"
only RS30
base; with_data; cp "$T/inv-reauth" "$INV"; cp "$T/r-reauth" "$R"
rp verify --repo "$E"
[ $code -eq 0 ] && ok E-243 "a snapshot written under D-14, transferred to D-16: verify reads it under D-16" || ko E-243 "chain verify: $out"
# completing a pending transition checks again what may have changed since it was recorded
pend() { base; with_data; python3 - "$T/inv-reauth" "$INV" "$1" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
exec(sys.argv[3])
open(sys.argv[2], "w").write(yaml.safe_dump(doc, sort_keys=False))
PY
before="$(state)"; }
pend "doc['withdrawals'].append({'decision_ref': 'D-14', 'withdrawn_ref': 'D-15', 'date': '2027-07-02'})"
rp reauthorize D-16 --repo "$E"
has RA07 "records the withdrawal of the leave D-14 by D-15" && grep -q "^decision_ref: D-14" "$R" && [ "$before" = "$(state)" ] \
  && ok E-244 "a pending transition, the leave withdrawn since: completing it refuses (RA07), the record not rewritten" || ko E-244 "pending withdrawn: $out"
only RA07
pend "doc['purges'].append({'date': '2027-07-02', 'attested_by': 'the lead', 'decision_refs': ['D-16'], 'stores': ['$T/old'], 'workspaces': [], 'attested': ['backups']})"
rp reauthorize D-16 --repo "$E"
has RA08 "records the purge of the leave D-16's data" && grep -q "^decision_ref: D-14" "$R" && [ "$before" = "$(state)" ] \
  && ok E-245 "a pending transition, the new decision's data purged since: RA08" || ko E-245 "pending purged: $out"
only RA08
pend "pass"; fresh_store; rm -f "$E/replay/manifest.yml"; before="$(state)"
rp reauthorize D-16 --repo "$E"
has RA09 "no data is retained in $STORE" && grep -q "^decision_ref: D-14" "$R" && [ "$before" = "$(state)" ] \
  && ok E-246 "a pending transition, the data deleted since: RA09" || ko E-246 "pending gone: $out"
only RA09
# a workspace that is there is a deletion target only at the location registered
base; fresh_store; mkdir -p "$T/real-vol/ws"; ln -s "$T/real-vol" "$T/vol-link"
pinned "doc['workspaces'] = [{'path': '$T/vol-link/ws', 'device': $WDEV, 'assessment': 'observability', 'run': 'baseline-1', 'decision_ref': 'D-14', 'registered': '2027-07-01'}]"
rp purge-check --repo "$E"
has RP04 "the workspace is there, but its folder $T/vol-link is not the folder recorded" && grep -qF "not verified as the location registered" <<<"$out" \
  && ok E-247 "a workspace there, its folder reached through a symbolic link now: unverified (RP04), never named the registered one" || ko E-247 "ws link: $out"
only RP04
rm -rf "$T/vol-link" "$T/real-vol"; mkdir -p "$WS/obs-1"
pinned "doc['workspaces'] = [{'path': '$WS/obs-1', 'device': 999999, 'assessment': 'observability', 'run': 'baseline-1', 'decision_ref': 'D-14', 'registered': '2027-07-01'}]"
rp purge-check --repo "$E"
has RP04 "the workspace is there, but its folder $WS is on another device than the one recorded" \
  && ok E-248 "a workspace there, its folder on another device than recorded: unverified (RP04), not RP03" || ko E-248 "ws device: $out"
only RP04
rmdir "$WS/obs-1"
# the publication stays in the repository the lock is held on
repo_back() { chmod -R u+w "$E" 2>/dev/null; rm -rf "$E"; mv "$E.old" "$E"; }
base; cp "$T/inv-store" "$INV"
SWAP_PUBLISH=1 rp withdraw D-15 --repo "$E"
has RW09 "changed while it was checked" && cmp -s "$INV" "$T/inv-store" && cmp -s "$E.old/replay/inventory.yml" "$T/inv-store" \
  && grep -q "^withdrawn_ref: null" "$E.old/replay/retention.yml" \
  && ok E-249 "withdraw, the repository replaced after the lock was checked, before the publication: RW09, nothing written in either" || ko E-249 "swap publish withdraw: $out"
repo_back
base; with_data; cp "$T/inv-store" "$INV"
SWAP_PUBLISH=1 rp reauthorize D-16 --repo "$E"
has RA12 "changed while it was checked" && cmp -s "$INV" "$T/inv-store" && cmp -s "$E.old/replay/inventory.yml" "$T/inv-store" \
  && ok E-250 "reauthorize, the repository replaced before the publication: RA12, nothing written in either" || ko E-250 "swap publish reauth: $out"
repo_back
base; fresh_store; rm -f "$E/replay/manifest.yml"; cp "$T/inv-store" "$INV"
SWAP_PUBLISH=1 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
has RP08 "changed while it was checked" && cmp -s "$INV" "$T/inv-store" && cmp -s "$E.old/replay/inventory.yml" "$T/inv-store" \
  && ok E-251 "--confirm, the repository replaced before the publication: RP08, nothing written in either" || ko E-251 "swap publish purge: $out"
repo_back
base; fresh_store; rm -f "$E/replay/manifest.yml"; sbefore="$(fp "$STORE")"
SWAP_PUBLISH=1 snap
has RS30 "changed while it was checked" && [ ! -e "$INV" ] && [ ! -e "$E.old/replay/inventory.yml" ] && [ "$sbefore" = "$(fp "$STORE")" ] \
  && ok E-260 "the snapshot, the repository replaced before its store entry is published: RS30, nothing written or copied" || ko E-260 "swap publish snapshot: $out"
repo_back
base; cp "$T/inv-store" "$INV"
REG_SWAP_PUBLISH=1 reg observability baseline-7 "$WS/obs-7"
has RI10 "changed while it was checked" && cmp -s "$INV" "$T/inv-store" && cmp -s "$E.old/replay/inventory.yml" "$T/inv-store" \
  && ok E-261 "register_workspace(), the repository replaced before the publication: RI10, nothing written in either" || ko E-261 "swap publish reg: $out"
repo_back
base; cp "$T/inv-store" "$INV"
REG_BREAK_INV="inventory: 1
" reg observability baseline-7 "$WS/obs-7"
has RI02 "stores is missing" && [ "$(cat "$INV")" = "inventory: 1" ] && [ ! -e "$WS/obs-7" ] \
  && ok E-263 "register_workspace(): the inventory not whole when it reads it, after its check held: RI02, nothing written" || ko E-263 "reg inv read: $out"
only RI02
# the checks a direct caller cannot get past: the chain in provenance_refusals(), the identity in settle()
base; cp "$T/inv-store" "$INV"
python3 - "$kit/tools" "$E" "$STORE" <<'PY' && ok E-259 "provenance_refusals() on its own: a manifest whose leave does not lead to the record's refuses (RT18)" || ko E-259 "provenance chain"
import sys
sys.path.insert(0, sys.argv[1])
import replay
ret = replay.Retention({"decision_ref": "D-16"}, sys.argv[2], sys.argv[3])
got = replay.provenance_refusals(ret, {"decision_ref": "D-14", "written_on": "2027-07-01"})
sys.exit(0 if [r.rule for r in got] == ["RT18"] and "written under D-14, not D-16" in str(got[0]) else 1)
PY
python3 - "$kit/tools" "$E" <<'PY' && ok E-262 "settle(): an inventory that is not the file read is never flushed and relied on" || ko E-262 "settle ident"
import sys
sys.path.insert(0, sys.argv[1])
import replay
why = replay.settle(sys.argv[2], (0, 0))
sys.exit(0 if why and why.endswith(replay.CHANGED) else 1)
PY
# a transition carries retained data, and records the leave it leads from
form E-252 "with a transition whose record_ref is not its from_ref" 'd["transitions"] = [dict(store="/s/a", from_ref="D-14", to_ref="D-16", date="2027-07-01", record_ref="D-13")]' RI03 "transitions entry 1: record_ref D-13 is not its from_ref D-14"
form E-253 "with a transition of data it does not hold" 'd["transitions"] = [dict(store="/s/b", from_ref="D-14", to_ref="D-16", date="2027-07-01", record_ref="D-14")]' RI03 "transitions entry 1 carries data the inventory does not hold: its chain starts at D-14, and the store /s/b has no entry under it"
# attestations belong to the deletion they were recorded with
base; cp "$T/inv-purged" "$INV"; perl -pi -e 's/^decision_ref:.*/decision_ref: D-16/' "$R"; fresh_store; rm -f "$E/replay/manifest.yml"
DAY=2027-08-02 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
before="$(state)"
DAY=2027-08-03 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --attest "the copy in the review tool"
has RP09 "on 2027-08-02, and the items given now are not the items of that confirmation: 'the copy in the review tool' is not attested in it" && [ "$before" = "$(state)" ] \
  && ok E-255 "an item attested with the first purge only, given again after a second: RP09, never taken as attested for the second" || ko E-255 "per event: $out; $(cat "$INV")"
only RP09
# the store's folders, as listed
base; cp "$T/inv-ws3" "$INV"; fresh_store; mkdir -p "$T/store-real/stage-4"; rmdir "$STORE"; ln -s "$T/store-real" "$STORE"
rp purge-check --repo "$E"
has RP02 "(a symbolic link; nothing is followed)" && ! grep -qF "observability: $STORE/stage-4" <<<"$out" \
  && ok E-256 "the store a symbolic link: no type's folder is reported through it (nothing listed, nothing said)" || ko E-256 "link folders: $out"
rm -f "$STORE"; rm -rf "$T/store-real"; mkdir "$STORE"
# a record nested deeper than the parser goes is not YAML, and purge-check goes on
base; cp "$T/inv-ws3" "$INV"; python3 -c 'import sys; open(sys.argv[1], "w").write("decision_ref: " + "[" * 5000 + "]" * 5000 + "\n")' "$R"
rp purge-check --repo "$E"
grep -qF "retention record: cannot be read (RT02)" <<<"$out" && grep -qF "store $STORE: deleted" <<<"$out" && ! grep -q Traceback <<<"$out" \
  && ok E-257 "a record nested too deep for the parser: purge-check lists from the inventory (RT02), never a traceback" || ko E-257 "deep: $out"
rp retention --repo "$E"
has RT02 "not YAML" && ! grep -q Traceback <<<"$out" && ok E-258 "  and the retention check refuses it (RT02)" || ko E-258 "deep retention: $out"
only RT02

# ---- across decisions and purges: retries, store incarnations, the data itself ----
# the retry of a confirmation is checked against that confirmation, not every earlier one
base; cp "$T/inv-purged" "$INV"; perl -pi -e 's/^decision_ref:.*/decision_ref: D-16/' "$R"; fresh_store; rm -f "$E/replay/manifest.yml"
rm -rf "$WS/obs-1" "$WS/sre-1"
DAY=2027-08-02 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --attest "a printed copy"
first=$code; before="$(state)"
DAY=2027-08-09 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --attest "a printed copy"
[ $first -eq 0 ] && [ $code -eq 0 ] && grep -qF "confirmed already" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-264 "a second purge with an item the first lacks, retried identically: confirmed already, nothing written" || ko E-264 "identical retry: $first / $out"
DAY=2027-08-09 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --attest "a printed copy" --attest "a copy on a laptop"
has RP09 "on 2027-08-02, and the items given now are not the items of that confirmation: 'a copy on a laptop' is not attested in it" && [ "$before" = "$(state)" ] \
  && ok E-265 "  the same retry with an item more: RP09 against the confirmation retried, nothing written" || ko E-265 "changed retry: $out"
only RP09
# a store's incarnation: its entries not purged, on one device
base; fresh_store; rm -f "$E/replay/manifest.yml"; perl -pi -e 's/^decision_ref:.*/decision_ref: D-16/' "$R"
python3 - "$T/inv-purged" "$INV" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
doc["stores"][0]["device"] = 999999  # the purged data was on a volume since replaced
open(sys.argv[2], "w").write(yaml.safe_dump(doc, sort_keys=False))
PY
DAY=2027-08-02 snap
s_code=$code; s_out="$out"
fresh_store
DAY=2027-08-03 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
[ $s_code -eq 0 ] && [ $code -eq 0 ] && inv_has "len(doc['purges']) == 2 and doc['purges'][1]['decision_refs'] == ['D-16']" \
  && ok E-266 "a new leave's snapshot on a new volume at the purged store's path, deleted: purge-check confirms it (the purged entry's device is history)" \
  || ko E-266 "incarnation: $s_code $s_out / $code $out"
base; fresh_store; rm -f "$E/replay/manifest.yml"; cp "$T/r-reauth" "$R"
python3 - "$T/inv-reauth" "$INV" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
doc["stores"][0]["device"] = 999999  # D-14's data, not purged, recorded on another volume
open(sys.argv[2], "w").write(yaml.safe_dump(doc, sort_keys=False))
PY
sbefore="$(fp "$STORE")"
snap
has RS30 "not yet purged on device 999999, and the store is on device $DEV now" && [ "$sbefore" = "$(fp "$STORE")" ] \
  && ok E-267 "a snapshot registering a leave while data not purged is recorded on another device at that path: RS30, nothing copied" || ko E-267 "mixed devices: $out"
only RS30
# reauthorize checks the data itself, not only its manifest
base; fresh_store; cp "$T/manifest-1" "$E/replay/manifest.yml"; cp "$T/inv-reauth" "$INV"; before="$(state)"
rp reauthorize D-16 --repo "$E"
has RA09 "the observability publication in $STORE is incomplete or cannot be checked" && grep -q "^decision_ref: D-14" "$R" && [ "$before" = "$(state)" ] \
  && ok E-268 "completing a pending transition, the data deleted and the manifest kept: RA09, the record not rewritten" || ko E-268 "pending, data gone: $out"
base; fresh_store; cp "$T/manifest-1" "$E/replay/manifest.yml"; cp "$T/inv-store" "$INV"; before="$(state)"
rp reauthorize D-16 --repo "$E"
has RA09 "the observability publication in $STORE is incomplete" && [ "$before" = "$(state)" ] \
  && ok E-269 "a first transition, the data deleted and the manifest kept: RA09, nothing written" || ko E-269 "first, data gone: $out"
# reauthorize reads the retained data only under a leave that holds: the whole retention check first
base; with_data; cp "$T/inv-store" "$INV"; before="$(state)"; rm -f "$T/reads"
DAY=2027-09-05 READ_LOG="$T/reads" rp reauthorize D-16 --repo "$E"
has RA13 "the retained observability data cannot be read under D-14" && grep -F ": RA13 " <<<"$out" | grep -qF "RT09" \
  && [ ! -s "$T/reads" ] && [ "$before" = "$(state)" ] \
  && ok E-285 "reauthorize after delete_by: RA13 (RT09) before anything of the data is read (no reading function called), nothing written" || ko E-285 "expired: $out; reads: $(cat "$T/reads" 2>/dev/null)"
only RA13 RT09  # RT09 is named inside RA13
base; with_data; cp "$T/inv-store" "$INV"; perl -pi -e 's/^assessments:.*/assessments: [sre]/' "$R"; before="$(state)"; rm -f "$T/reads"
READ_LOG="$T/reads" rp reauthorize D-16 --repo "$E"
has RA13 "the retained observability data cannot be read under D-14" && grep -F ": RA13 " <<<"$out" | grep -qF "RT15" \
  && [ ! -s "$T/reads" ] && [ "$before" = "$(state)" ] \
  && ok E-286 "reauthorize, the leave no longer covering the type retained: RA13 (RT15), nothing read, nothing written" || ko E-286 "scope: $out; reads: $(cat "$T/reads" 2>/dev/null)"
only RA13 RT15  # RT15 is named inside RA13
base; with_data; cp "$T/inv-reauth" "$INV"; before="$(state)"; rm -f "$T/reads"
DAY=2027-09-05 READ_LOG="$T/reads" rp reauthorize D-16 --repo "$E"
has RA13 "the retained observability data cannot be read under D-16" && [ ! -s "$T/reads" ] && grep -q "^decision_ref: D-14" "$R" \
  && [ "$before" = "$(state)" ] \
  && ok E-287 "completing a pending transition after delete_by: RA13 under the leave the data passed to, nothing read, the record not rewritten" || ko E-287 "pending expired: $out"
only RA13 RT09  # RT09 is named inside RA13
base; with_data; cp "$T/inv-store" "$INV"; rm -f "$T/reads"
READ_LOG="$T/reads" rp reauthorize D-16 --repo "$E"
[ $code -eq 0 ] && grep -qx "verify_store" "$T/reads" \
  && ok E-288 "  the leave holding, the data is read and verified (the reading functions are called) and the transition recorded" || ko E-288 "authorized: $out"
# a complete publication whose data was altered: verified whole, every hash (RA09)
base; with_data; cp "$T/inv-store" "$INV"; f="$(find "$STORE/stage-4/snapshot" -type f | sort | head -1)"
chmod u+w "$f"; printf 'altered\n' >>"$f"; before="$(state)"
rp reauthorize D-16 --repo "$E"
has RA09 "the observability snapshot retained in $STORE is not there whole" && [ "$before" = "$(state)" ] && grep -q "^decision_ref: D-14" "$R" \
  && ok E-294 "a complete snapshot with a file altered: RA09 from the verification (its hash), nothing written" || ko E-294 "altered: $out"
# both types' publications: absent, complete, or incomplete (refused)
base; with_data; cp "$T/inv-store" "$INV"; mkdir -p "$STORE/sre/stage-4"; : >"$STORE/sre/stage-4/.incomplete"; before="$(state)"
rp reauthorize D-16 --repo "$E"
has RA09 "the sre publication in $STORE is incomplete or cannot be checked" && grep -q "^decision_ref: D-14" "$R" && [ "$before" = "$(state)" ] \
  && ok E-289 "a complete observability snapshot beside an interrupted SRE publication with no manifest: RA09, nothing written" || ko E-289 "sre incomplete: $out"
only RA09 RM07  # RM07 is named inside RA09
base; with_data; cp "$T/inv-store" "$INV"; mkdir -p "$STORE/sre/.stage-4.abc.partial"; before="$(state)"
rp reauthorize D-16 --repo "$E"
has RA09 "the sre publication in $STORE is incomplete" && grep -F ": RA09 " <<<"$out" | grep -qF ".stage-4.abc.partial" && [ "$before" = "$(state)" ] \
  && ok E-290 "  an SRE temporary folder left by an interrupted publication: RA09, nothing written" || ko E-290 "sre partial: $out"
only RA09 RM07  # RM07 is named inside RA09
# the copy goes where the store was registered
base; fresh_store; rm -f "$E/replay/manifest.yml"
AFTER_NOTE=store snap
has RS31 "the store $STORE is not the folder registered in the inventory (another folder is there now; found before the copy): nothing is copied" && [ -z "$(ls -A "$STORE")" ] && [ -z "$(ls -A "$STORE.old")" ] \
  && [ ! -e "$E/replay/manifest.yml" ] && inv_has "len(doc['stores']) == 1" \
  && ok E-270 "the store replaced between its registration and the copy: RS31 before the copy, no publication attempted, nothing copied into either" || ko E-270 "store swap: $out"
only RS31
if [ -e "$STORE.old" ]; then rm -rf "$STORE"; mv "$STORE.old" "$STORE"; fi
base; fresh_store; rm -f "$E/replay/manifest.yml"
SWAP_STORE="$STORE" SWAP_STORE_AT=rename snap
has RS31 "found before the marker is removed): the snapshot was written only in the folders registered, by handle, and undone there: what it had written is removed" \
  && [ -z "$(ls -A "$STORE")" ] && [ -z "$(ls -A "$STORE.old")" ] && [ ! -e "$E/replay/manifest.yml" ] \
  && [ -z "$(find "$E/replay" -name '*.partial*')" ] \
  && ok E-282 "the store moved while the snapshot is published: every write went to the registered folder (moved), and is undone there; RS31, nothing left in either" || ko E-282 "store moved during: $out; $(find "$STORE" "$STORE.old")"
only RS31
if [ -e "$STORE.old" ]; then rm -rf "$STORE"; mv "$STORE.old" "$STORE"; fi
base; fresh_store; rm -f "$E/replay/manifest.yml"
SWAP_STORE="$STORE" SWAP_STORE_AT=link snap
has RS31 "found after the failure): the snapshot was written only in the folders registered, by handle, and undone there: what it had written is removed" \
  && has RS12 "Permission denied (injected)" && [ -z "$(ls -A "$STORE")" ] && [ -z "$(ls -A "$STORE.old")" ] \
  && [ ! -e "$E/replay/manifest.yml" ] && [ -z "$(find "$E/replay" -name '*.partial*')" ] \
  && ok E-283 "the store moved, then the publication fails (PublishError): RS31 and RS12, undone in the registered folder, nothing left in either" || ko E-283 "store moved, failed: $out; $(find "$STORE" "$STORE.old")"
only RS12 RS31
if [ -e "$STORE.old" ]; then rm -rf "$STORE"; mv "$STORE.old" "$STORE"; fi
# every folder the publication writes in is checked, not only the roots
base; fresh_store; rm -f "$E/replay/manifest.yml"; sbefore="$(fp "$STORE")"
MOVE_AT_RENAME="$E/replay|$E/replay.old|copy" snap
has RS31 "$E/replay is not the folder the publication opened" && [ ! -e "$E/replay/manifest.yml" ] && [ ! -e "$E/replay.old/manifest.yml" ] \
  && [ ! -e "$STORE/stage-4" ] && [ -z "$(find "$E/replay" "$E/replay.old" "$STORE" -name '*.partial*')" ] \
  && grep -qF "what it had written is removed" <<<"$out" \
  && ok E-295 "replay/ moved while the snapshot is published (the repository and the store unchanged): RS31, undone in the folders opened, nothing left" || ko E-295 "replay moved: $out"
only RS31
if [ -e "$E/replay.old" ]; then rm -rf "$E/replay"; mv "$E/replay.old" "$E/replay"; fi
base; fresh_store; rm -f "$E/replay/manifest.yml"; rm -rf "$TP/moved-stage-4"
MOVE_AT_RENAME="$STORE/stage-4|$TP/moved-stage-4|move" snap
has RS31 "$STORE/stage-4 is not the folder the publication opened" \
  && grep -F ": RS31 " <<<"$out" | grep -qF "$STORE/stage-4 (the one made is no longer at its name: it is now at $TP/moved-stage-4)" \
  && [ -d "$TP/moved-stage-4/snapshot" ] && [ ! -e "$E/replay/manifest.yml" ] && ! grep -qF "what it had written is removed" <<<"$out" \
  && ! grep -qF "whether and where it remains cannot be told" <<<"$out" \
  && ok E-296 "the stage-4 folder made, moved away during the publication: RS31; never taken for removed, named where it is now with what it holds, nothing deleted there" || ko E-296 "stage-4 moved: $out"
only RS31
chmod -R u+w "$TP/moved-stage-4"; rm -rf "$TP/moved-stage-4"
base; fresh_store; rm -f "$E/replay/manifest.yml"; rm -rf "$TP/moved-stage-4"
MOVE_AT_RENAME="$STORE/stage-4|$TP/moved-stage-4|empty" snap
grep -F ": RS31 " <<<"$out" | grep -qF "$STORE/stage-4 (another object is at its name now, left as it is; the one made is no longer at its name: it is now at $TP/moved-stage-4)" \
  && [ "$(cat "$STORE/stage-4/foreign")" = "not the snapshot's" ] && [ -d "$TP/moved-stage-4/snapshot" ] \
  && ok E-297 "the stage-4 folder made, replaced by another during the publication: the other left as it is, the one made named where it is" || ko E-297 "stage-4 replaced: $out"
only RS31
chmod -R u+w "$TP/moved-stage-4"; rm -rf "$TP/moved-stage-4" "${STORE:?}/stage-4"
# a cleanup failure (a folder made that cannot be listed) never hides the original failure, nor stops the rest
base; fresh_store; rm -f "$E/replay/manifest.yml"
DENY_LINK="*/replay/manifest.yml" DENY_SCANDIR="*/stage-4" snap
has RS12 "the snapshot cannot be written ([Errno 13] Permission denied" \
  && grep -F ": RS12 " <<<"$out" | grep -qF "these could not be removed and are left: $STORE/stage-4 (stage-4 cannot be listed (Input/output error (injected)))" \
  && [ -d "$STORE/stage-4" ] && [ -z "$(find "$E/replay" -name '*.partial*')" ] && [ ! -e "$E/replay/manifest.yml" ] \
  && ok E-298 "the undo cannot list the stage-4 folder it made: the original failure kept, the rest cleaned up, the folder named as left (RS12)" || ko E-298 "scandir in cleanup: $out"
only RS12
chmod -R u+w "$STORE"; rm -rf "${STORE:?}/stage-4"
# an object made is recorded at once: a folder made whose opening then fails is never taken for removed
base; fresh_store; rm -f "$E/replay/manifest.yml"
DENY_OPEN_NEW="*/.stage-4.*.partial" snap
has RS12 "Too many open files (injected)" && grep -F ": RS12 " <<<"$out" | grep -qE "these could not be removed and are left: $STORE/\.stage-4\.[0-9a-f]+\.partial \(made here, but its identity could not be read" \
  && [ -n "$(find "$STORE" -maxdepth 1 -name '.stage-4.*.partial')" ] && ! grep -qF "what it had written is removed" <<<"$out" \
  && ok E-300 "the temporary stage-4 folder made, its opening failing: recorded as made, left as unverified and named, never counted removed (RS12)" || ko E-300 "open after mkdir: $out"
only RS12
base; fresh_store; rm -f "$E/replay/manifest.yml"
DENY_OPEN_NEW="*/.stage-4.*.partial/snapshot" snap
grep -F ": RS12 " <<<"$out" | grep -qE "$STORE/\.stage-4\.[0-9a-f]+\.partial/snapshot \(made here, but its identity could not be read" \
  && grep -F ": RS12 " <<<"$out" | grep -qE "$STORE/\.stage-4\.[0-9a-f]+\.partial \(([^,]*; )?\.stage-4\.[0-9a-f]+\.partial/snapshot is left as it is" \
  && [ -n "$(find "$STORE" -path '*/.stage-4.*.partial/snapshot' -type d)" ] && [ -n "$(find "$STORE" -path '*/.stage-4.*.partial/.incomplete')" ] \
  && ! grep -qF "what it had written is removed" <<<"$out" \
  && ok E-301 "  a folder made inside it, its opening failing: left as unverified, and the folder holding it left with its marker, never removed over it" || ko E-301 "nested open after mkdir: $out"
only RS12
# a rollback that succeeds is never taken for a folder moved
base; fresh_store; rm -f "$E/replay/manifest.yml"
DENY_LINK="*/replay/manifest.yml" snap
has RS12 "the snapshot cannot be written ([Errno 13] Permission denied" && grep -F ": RS12 " <<<"$out" | grep -qF "what it had written is removed" \
  && ! grep -qF ": RS31 " <<<"$out" && [ -z "$(ls -A "$STORE")" ] && [ ! -e "$E/replay/manifest.yml" ] && [ -z "$(find "$E/replay" -name '*.partial*')" ] \
  && ok E-302 "the manifest's link fails, the rollback removes all it made: RS12 alone, no RS31 for the folders it removed itself" || ko E-302 "plain failure: $out"
only RS12
# Publication must leave replacements alone, even on its success path.
base; fresh_store; rm -f "$E/replay/manifest.yml"
MOVE_AT_RENAME="$STORE/stage-4/.incomplete|$TP/original-marker|file" snap
has RS12 ".incomplete: no longer the file made here" && [ -f "$TP/original-marker" ] \
  && [ "$(cat "$STORE/stage-4/.incomplete")" = foreign ] && [ ! -e "$E/replay/manifest.yml" ] \
  && ok E-303 "a replacement marker survives publication and undo" || ko E-303 "replacement marker: $out"
only RS12
base; fresh_store; rm -f "$E/replay/manifest.yml"
REPLACE_PART="$TP/original-part" snap
has RS12 ".partial: no longer the file made here" && [ -s "$TP/original-part" ] \
  && [ "$(cat "$E"/replay/.manifest.*.partial)" = foreign ] && [ ! -e "$E/replay/manifest.yml" ] \
  && ok E-304 "a temporary manifest replaced after linking survives" || ko E-304 "replacement part: $out"
only RS12
rm -f "$E"/replay/.manifest.*.partial
# Fail after removing the marker, leaving both the manifest and a partial stage.
base; fresh_store; rm -f "$E/replay/manifest.yml"
LATE_MOVE="$TP/saved-snapshot" DENY_UNLINK="*/replay/manifest.yml" snap
has RS31 "restored after incomplete rollback" && [ -f "$STORE/stage-4/.incomplete" ] \
  && [ "$(cat "$STORE/stage-4/snapshot/other")" = foreign ] && [ -f "$E/replay/manifest.yml" ] \
  && ok E-305 "late rollback restores the marker without touching a replaced folder" || ko E-305 "late rollback: $out"
snap
has RS18 "incomplete" && ok E-306 "retry refuses a partial publication with both halves" || ko E-306 "retry: $out"
base; fresh_store; rm -f "$E/replay/manifest.yml"
LATE_MOVE="$TP/saved-again" DENY_RESTORE="$TP/saved-again" DENY_UNLINK="*/replay/manifest.yml" snap
has RS31 "could not confirm or restore the incomplete marker" && has RS31 "Permission denied restoring marker" \
  && ok E-307 "marker restoration failure is reported alongside the original error" || ko E-307 "marker restoration: $out"
base; fresh_store; rm -f "$E/replay/manifest.yml"
EXTRA_STAGE=1 DENY_LINK="*/replay/manifest.yml" snap
has RS12 "kept incomplete marker" && [ -f "$STORE/stage-4/.incomplete" ] && [ "$(cat "$STORE/stage-4/extra")" = foreign ] \
  && ok E-308 "untracked contents keep the original marker in place" || ko E-308 "untracked stage entry: $out"
base; fresh_store; rm -f "$E/replay/manifest.yml"
ALIAS_MARKER="$STORE/stage-4/.incomplete" snap
has RS12 ".incomplete: no longer the file made here" && [ -s "$STORE/stage-4/.incomplete" ] \
  && [ ! -e "$E/replay/manifest.yml" ] && ok E-309 "a replacement marker linked to the manifest survives undo" \
  || ko E-309 "replacement hard link: $out"
# an SRE publication: its type folders are made, and a folder made below stage-4 is replaced during it
SE="$T/sre-eng"
run "$here/fixtures/replay/build.sh" --engagement sre "$SE"
[ $code -eq 0 ] || { ko E-000 "the SRE fixture does not build: $out"; exit 1; }
SE="$(cd "$SE" && pwd -P)"; mkdir -p "$SE/replay" "$T/store-sre"; SS="$(cd "$T/store-sre" && pwd -P)"
cat >"$SE/replay/retention.yml" <<EOF
decision_ref: D-11
store: $SS
environment: an isolated runner with no client credentials
model_provider: the provider approved in D-02
responsible: the engagement lead
data_categories: [incident, paging, deploy and backup exports, findings, transcripts]
delete_by: 2027-10-31
withdrawn_ref: null
assessments: [sre]
EOF
MOVE_AT_RENAME="$SS/sre/stage-4/snapshot|$SS/sre/moved-snapshot|empty" DAY=2027-07-15 rp snapshot --repo "$SE" --assessment sre \
  --input-commit input --reference-commit reference --reason-input a --reason-reference b --supplied F-001,F-002
line="$(grep -F ": RS31 " <<<"$out" || true)"
has RS31 "$SS/sre/stage-4/snapshot is not the folder the publication opened" \
  && grep -qF "$SS/sre (" <<<"$line" && grep -qF "sre/moved-snapshot is left as it is" <<<"$line" \
  && grep -qF "$SS/sre/stage-4 (" <<<"$line" && grep -qF "stage-4/snapshot is left as it is" <<<"$line" \
  && grep -qF "$SS/sre/stage-4/snapshot (another object is at its name now, left as it is; the one made is no longer at its name: it is now at $SS/sre/moved-snapshot)" <<<"$line" \
  && [ "$(cat "$SS/sre/stage-4/snapshot/foreign")" = "not the snapshot's" ] && [ "$(find "$SS/sre/moved-snapshot" -type f | wc -l | tr -d ' ')" = 17 ] \
  && [ -e "$SS/sre/stage-4/.incomplete" ] && [ ! -e "$SS/sre/stage-4/reference" ] \
  && [ ! -e "$SE/replay/sre" ] && ! grep -qF "what it had written is removed" <<<"$out" \
  && ok E-299 "SRE: a folder made below stage-4 replaced during the publication: RS31; the other left as it is, the one made named where it is with all it holds, every folder holding either left, the rest removed, nothing claimed removed" \
  || ko E-299 "sre descendant replaced: $out; $(find "$SS" "$SE/replay" | sed "s|$TP||")"
only RS31
alias_store="$TP/alias-store"
mkdir "$alias_store"
sed "s|^store: .*|store: $alias_store|" "$SE/replay/retention.yml" >"$TP/alias-retention"
cp "$TP/alias-retention" "$SE/replay/retention.yml"
rm -f "$SE/replay/inventory.yml"
ALIAS_PART="$alias_store/sre/stage-4/.incomplete" DAY=2027-07-15 rp snapshot --repo "$SE" --assessment sre \
  --input-commit input --reference-commit reference --reason-input a --reason-reference b --supplied F-001,F-002
has RS12 ".partial: no longer the file made here" && [ -n "$(find "$SE/replay/sre" -type f -name '.manifest.*.partial')" ] \
  && [ ! -e "$SE/replay/sre/manifest.yml" ] && ok E-310 "a temporary SRE manifest linked to the marker survives undo" \
  || ko E-310 "replacement SRE hard link: $out"
for at in write marker; do
  base; fresh_store; rm -f "$E/replay/manifest.yml"
  SWAP_STORE="$STORE" SWAP_STORE_AT=$at snap
  case $at in write) when="before the snapshot is renamed into place"; id="E-292";; marker) when="after the snapshot was published"; id="E-293";; esac
  has RS31 "found $when): the snapshot was written only in the folders registered, by handle, and undone there: what it had written is removed" \
    && [ -z "$(ls -A "$STORE")" ] && [ -z "$(ls -A "$STORE.old")" ] && [ ! -e "$E/replay/manifest.yml" ] \
    && ok $id "the store moved $( [ $at = write ] && echo "as the snapshot's first file is written" || echo "once the marker is removed" ): RS31 $when, undone in the registered folder, nothing left in either" \
    || ko $id "store moved at $at: $out; $(find "$STORE" "$STORE.old")"
  only RS31
  if [ -e "$STORE.old" ]; then rm -rf "$STORE"; mv "$STORE.old" "$STORE"; fi
done
base; fresh_store; rm -f "$E/replay/manifest.yml"
DENY_UNLINK="*/stage-4/.incomplete" SWAP_STORE="$STORE" SWAP_STORE_AT=link snap
has RS12 "these could not be removed and are left: $STORE/stage-4 (its folder is no longer there: it is now at $STORE.old)" \
  && [ -e "$STORE.old/stage-4/.incomplete" ] && [ -z "$(ls -A "$STORE")" ] \
  && ok E-284 "  what cannot be removed is named where it is now, the folder it was written in having moved" || ko E-284 "residual moved: $out"
if [ -e "$STORE.old" ]; then rm -rf "$STORE"; mv "$STORE.old" "$STORE"; fi; chmod -R u+w "$STORE"; rm -rf "${STORE:?}/stage-4"
base; fresh_store; rm -f "$E/replay/manifest.yml"; sbefore="$(fp "$STORE")"
AFTER_NOTE=repo snap
has RS31 "is not the folder the engagement's lock is held on" && [ "$sbefore" = "$(fp "$STORE")" ] \
  && [ ! -e "$E/replay/manifest.yml" ] && [ ! -e "$E.old/replay/manifest.yml" ] \
  && ok E-271 "the repository replaced between the registration and the copy: RS31, nothing copied or written" || ko E-271 "repo swap: $out"
repo_back
# continuity is checked on the very inventory each writer appends to
base; fresh_store; rm -f "$E/replay/manifest.yml"; cp "$T/inv-ws3" "$INV"
git -C "$E" add -f replay/inventory.yml; git -C "$E" commit -q -m "the inventory" -- replay/inventory.yml
sbefore="$(fp "$STORE")"
BEFORE_NOTE="$T/inv-store" snap
has RS30 "RI11 its workspaces do not continue the copy committed at HEAD" && [ "$sbefore" = "$(fp "$STORE")" ] \
  && ok E-272 "an older inventory restored after the retention check, before the snapshot registers its store: RS30 (RI11), nothing copied" || ko E-272 "note continuity: $out"
only RS30
cp "$T/inv-ws3" "$INV"
REG_BREAK_INV="$(cat "$T/inv-store")" reg observability baseline-7 "$WS/obs-7"
has RI11 "its workspaces do not continue the copy committed at HEAD" && [ ! -e "$WS/obs-7" ] && ! grep -q "obs-7" "$INV" \
  && ok E-273 "an older inventory restored after register_workspace()'s check, before it appends: RI11, nothing registered" || ko E-273 "reg continuity: $out"
only RI11
git -C "$E" reset -q --soft HEAD~1; git -C "$E" reset -q -- replay/inventory.yml
# purge-check says only what the listing showed
base; cp "$T/inv-ws3" "$INV"; fresh_store; mkdir "$STORE/sre"
rp purge-check --repo "$E"
grep -qF "sre: $STORE/sre left (what it holds is not looked at)" <<<"$out" && ! grep -qF "it holds $STORE/sre/stage-4" <<<"$out" \
  && ok E-274 "an empty sre/ left in the store: reported as sre/ left, nothing said of what it holds" || ko E-274 "sre wording: $out"
# a lifecycle: snapshot, withdraw, purge, a new leave, snapshot, reauthorize, purge; each step retried as it was
base; fresh_store; rm -f "$E/replay/manifest.yml"
snap; a="$code"; before="$(state)"; snap
[ "$a" -eq 0 ] && has RS09 "a snapshot is written once" && [ "$before" = "$(state)" ] \
  && ok E-275 "lifecycle: the D-14 snapshot, and the same snapshot again: refused (written once), nothing written" || ko E-275 "lifecycle snapshot: $a $out"
DAY=2027-07-02 rp withdraw D-15 --repo "$E"; a="$code"; before="$(state)"
DAY=2027-07-03 rp withdraw D-15 --repo "$E"
[ "$a" -eq 0 ] && [ $code -eq 0 ] && grep -qF "nothing is written" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-276 "lifecycle: withdraw D-15, and again: nothing written" || ko E-276 "lifecycle withdraw: $a $out"
fresh_store
DAY=2027-07-04 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --attest "the copy in the review tool"; a="$code"; before="$(state)"
DAY=2027-07-05 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --attest "the copy in the review tool"
[ "$a" -eq 0 ] && [ $code -eq 0 ] && grep -qF "confirmed already" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-277 "lifecycle: the purge confirmed, and confirmed again: nothing written" || ko E-277 "lifecycle purge 1: $a $out"
perl -pi -e 's/^decision_ref:.*/decision_ref: D-16/; s/^withdrawn_ref:.*/withdrawn_ref: null/' "$R"; rm -f "$E/replay/manifest.yml"
DAY=2027-08-02 snap; a="$code"; before="$(state)"
DAY=2027-08-02 snap; b="$code"; b_out="$out"; again="$(state)"
DAY=2027-08-02 rp verify --repo "$E"
[ "$a" -eq 0 ] && [ "$b" -eq 1 ] && grep -qF ": RS09 " <<<"$b_out" && [ "$before" = "$again" ] && [ $code -eq 0 ] \
  && ok E-278 "lifecycle: a new leave D-16, its snapshot in the same store, the same snapshot again refused with nothing written, verified" || ko E-278 "lifecycle snapshot 2: $a $b $b_out / $out"
DAY=2027-08-03 rp reauthorize D-18 --repo "$E"; a="$code"; before="$(state)"
DAY=2027-08-04 rp reauthorize D-18 --repo "$E"; b="$code"; b_out="$out"
DAY=2027-08-04 rp verify --repo "$E"
[ "$a" -eq 0 ] && [ "$b" -eq 0 ] && grep -qF "nothing is written" <<<"$b_out" && [ "$before" = "$(state)" ] && [ $code -eq 0 ] \
  && ok E-279 "lifecycle: reauthorize D-18, and again: nothing written; the snapshot verifies under D-18" || ko E-279 "lifecycle reauth: $a $b $b_out / $out"
fresh_store
DAY=2027-08-10 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --attest "a printed copy"; a="$code"; before="$(state)"
DAY=2027-08-11 rp purge-check --repo "$E" --confirm --attested-by "the engagement lead" --attest "a printed copy"
[ "$a" -eq 0 ] && [ $code -eq 0 ] && grep -qF "confirmed already" <<<"$out" && [ "$before" = "$(state)" ] \
  && inv_has "[sorted(p['decision_refs']) for p in doc['purges']] == [['D-14'], ['D-16', 'D-18']]" \
  && ok E-280 "lifecycle: the second purge (D-16 and D-18, an item the first lacks) confirmed, and confirmed again: nothing written" || ko E-280 "lifecycle purge 2: $a $out; $(cat "$INV")"
DAY=2027-08-11 rp retention --repo "$E"
has RT16 "records the purge of the leave D-18's data" && ok E-281 "lifecycle: processing under D-18 refuses for good (RT16)" || ko E-281 "lifecycle end: $out"

# ---- publication ----
base; cp "$T/inv-store" "$INV"
python3 - "$kit/tools" "$E" <<'PY' && ok E-142 "publishing over a file the writer did not read (ident None, a file there): refused, the file kept" || ko E-142 "appeared"
import os, sys
sys.path.insert(0, sys.argv[1])
import replay
before = open(os.path.join(sys.argv[2], "replay", "inventory.yml")).read()
try:
    replay.publish_control(sys.argv[2], "inventory.yml", "x: 1\n", None, 0o644)
except replay.PublishError as e:
    ok = "appeared while it was written" in str(e) and not e.residual
else:
    ok = False
left = [n for n in os.listdir(os.path.join(sys.argv[2], "replay")) if n.endswith(".partial")]
sys.exit(0 if ok and not left and open(os.path.join(sys.argv[2], "replay", "inventory.yml")).read() == before else 1)
PY
python3 - "$kit/tools" "$E" <<'PY' && ok E-143 "publishing over a file other than the one read: refused, the file kept" || ko E-143 "other file"
import os, sys
sys.path.insert(0, sys.argv[1])
import replay
where = os.path.join(sys.argv[2], "replay", "inventory.yml")
before = open(where).read()
st = os.stat(where)
try:
    replay.publish_control(sys.argv[2], "inventory.yml", "x: 1\n", (st.st_dev, st.st_ino + 1), 0o644)
except replay.PublishError as e:
    ok = "is not the file read" in str(e)
else:
    ok = False
sys.exit(0 if ok and open(where).read() == before else 1)
PY
python3 - "$kit/tools" "$E" <<'PY' && ok E-144 "an inventory that is not whole is never written" || ko E-144 "not whole"
import os, sys
sys.path.insert(0, sys.argv[1])
import replay
where = os.path.join(sys.argv[2], "replay", "inventory.yml")
before = open(where).read()
_, ident, _ = replay.read_inventory(sys.argv[2])
doc = replay.empty_inventory()
doc["withdrawals"] = [{"decision_ref": "D-14", "withdrawn_ref": "D-14", "date": "2027-07-01"}]
try:
    replay.write_inventory(sys.argv[2], doc, ident)
except replay.PublishError as e:
    ok = "the inventory would not be whole" in str(e)
else:
    ok = False
sys.exit(0 if ok and open(where).read() == before else 1)
PY

# ---- schema ----
python3 - "$kit/schemas/replay-inventory.schema.yml" "$T/inv-purged" "$kit/tools" <<'PY' && ok E-140 "the schema's fields are the tool's, and the inventory written validates" || ko E-140 "schema"
import os, sys, yaml
sys.path.insert(0, sys.argv[3])
import replay
schema = yaml.safe_load(open(sys.argv[1]))
assert tuple(schema["required"]) == replay.INVENTORY_FIELDS, schema["required"]
for part, fields in replay.INVENTORY_ENTRIES.items():
    assert tuple(schema["properties"][part]["items"]["required"]) == fields, part
try:
    from jsonschema import Draft7Validator
except ImportError:
    if os.environ.get("KIT_REQUIRE_SCHEMA_TOOLS", "0") not in ("", "0"):
        sys.exit(1)
    print("- skipped: jsonschema not installed")
    sys.exit(0)
doc = yaml.safe_load(open(sys.argv[2]))
errors = list(Draft7Validator(schema).iter_errors(doc))
sys.exit(1 if errors else 0)
PY
python3 - "$kit/tools" <<'PY' && ok E-141 "the rule tables: RI01 to RI11, RW01 to RW09, RP01 to RP10, RA01 to RA13" || ko E-141 "rules"
import sys
sys.path.insert(0, sys.argv[1])
import replay
assert set(replay.INVENTORY_RULES) == {f"RI{n:02d}" for n in range(1, 12)}
assert set(replay.WITHDRAW_RULES) == {f"RW{n:02d}" for n in range(1, 10)}
assert set(replay.PURGE_RULES) == {f"RP{n:02d}" for n in range(1, 11)}
assert set(replay.REAUTHORIZE_RULES) == {f"RA{n:02d}" for n in range(1, 14)}
PY

[ $fail -eq 0 ] && echo "all withdrawal and deletion tests passed" || { echo "some withdrawal and deletion tests failed"; exit 1; }
