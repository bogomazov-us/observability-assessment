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
# CRASH_RENAME ends the process (exit 3) at that rename, as a crash would. LOCK_WAIT sets
# replay.LOCK_WAIT (seconds); BUSY_FILE is created the first time the command finds the lock held
# by another (a handshake: the command is waiting, its repository folder already opened).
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
real_link, real_rename = os.link, os.rename
def o_link(a, b, *, src_dir_fd=None, dst_dir_fd=None, follow_symlinks=True):
    if hit("DENY_LINK", full(b, dst_dir_fd)):
        raise PermissionError(errno.EACCES, "Permission denied", full(b, dst_dir_fd))
    return real_link(a, b, src_dir_fd=src_dir_fd, dst_dir_fd=dst_dir_fd, follow_symlinks=follow_symlinks)
def o_rename(a, b, *, src_dir_fd=None, dst_dir_fd=None):
    f = full(b, dst_dir_fd)
    if hit("CRASH_RENAME", f):
        os._exit(3)
    if hit("DENY_RENAME", f):
        raise PermissionError(errno.EACCES, "Permission denied", f)
    return real_rename(a, b, src_dir_fd=src_dir_fd, dst_dir_fd=dst_dir_fd)
os.link, os.rename = o_link, o_rename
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
sys.exit(replay.main(sys.argv[3:], today=datetime.date.fromisoformat(sys.argv[2])))
PY
# The registration driver, as story 3.1's prepare will call it: the retention check for the type,
# the engagement's lock, then register_workspace(); argv: tools, repo, type, run, path. REG_LOCK
# says which descriptor is passed: held (the lock taken, the default), other (a descriptor of
# another folder, its identity recorded as the root's) or unlocked (the root opened, not locked).
# REG_CHECK=lenient takes the Retention from the check stop and purge-check use (processing=False),
# so that register_workspace()'s own checks of the inventory are reached. SWAP_ROOT moves the
# repository folder away after the lock is taken, and makes an empty folder in its place.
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
if os.environ.get("REG_CHECK") == "lenient":  # the leave's own checks left to register_workspace()
    retention, refusals = replay.check_retention(repo, today=day, processing=False)
    assert retention is not None, refusals
else:
    retention = replay.require_retention(repo, today=day, assessment=assessment if assessment in replay.TYPES else None)
seen, mode = {}, os.environ.get("REG_LOCK", "held")
if mode == "held":
    held, why = replay.engagement_lock(retention.root, seen)
    assert why is None, why
elif mode == "other":
    held = os.open(os.environ["OTHER"], os.O_RDONLY | os.O_DIRECTORY)
    st = os.stat(retention.root)
    seen[retention.root] = (st.st_dev, st.st_ino)
else:
    held = os.open(retention.root, os.O_RDONLY | os.O_DIRECTORY)
    st = os.fstat(held)
    seen[retention.root] = (st.st_dev, st.st_ino)
replay.LOCK_WAIT = 0.2
if os.environ.get("SWAP_ROOT"):  # the repository folder replaced after the lock was taken
    os.rename(retention.root, retention.root + ".old")
    os.mkdir(retention.root)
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
WS="$T/runner"; mkdir -p "$WS"; WS="$(cd "$WS" && pwd -P)"
# the register: the branch `withdrawal`'s (D-15 withdraws D-14), with D-16 and a D-17 listed twice
git -C "$E" show withdrawal:decisions.md \
  | perl -pe 's/^(\| D-15 \|.*\n)/$1| D-16 | Another decision | sponsor | 2027-06-02 |\n| D-17 | Listed twice | sponsor | 2027-06-03 |\n| D-17 | Listed twice | lead | 2027-06-03 |\n/' >"$T/decisions.md"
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
  got="$({ grep -oE ': R[TBSMWIP][0-9]{2} ' <<<"$out" || true; } | tr -d ': ' | sort -u | tr '\n' ' ')"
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
yes_store() { printf 'inventory: 1\nstores:\n- store: %s\n  decision_ref: D-14\n  recorded: 2027-07-01\n' "$STORE"; }

# ---- the snapshot records its store in the inventory before it copies anything ----
base
rp snapshot --repo "$E" --input-commit input --reference-commit reference --reason-input a --reason-reference b \
  --supplied F-001,F-002
[ $code -eq 0 ] && [ -d "$STORE/stage-4/snapshot" ] \
  && inv_has "doc['stores'] == [{'store': '$STORE', 'decision_ref': 'D-14', 'recorded': '2027-07-01'}] and doc['workspaces'] == doc['withdrawals'] == doc['purges'] == []" \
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
cp "$INV" "$T/inv-store"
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
[ $code -eq 0 ] && grep -qF "was withdrawn by D-15 on 2027-07-01; the record and the inventory say so already, nothing is written" <<<"$out" \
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

base; printf 'inventory: 1\nstores: []\nworkspaces: []\nwithdrawals: []\n' >"$INV"; before="$(state)"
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
has RI01 "the inventory is in the repository's own replay/ folder" && [ "$before" = "$(fp "$T/replay-outside")" ] \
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
printf 'inventory: 1\nstores: oops\nworkspaces: []\nwithdrawals: []\npurges: []\n' >"$INV"
rp retention --repo "$E"
has RT17 "RI02" && grep -qF "processing refuses until the inventory is whole again" <<<"$out" && ok E-051 "an inventory not whole: processing refuses (RT17)" \
  || ko E-051 "RT17: $out"
only RT17
rm -f "$INV"; ln -s "$T/inv-store" "$INV"
rp retention --repo "$E"
has RT17 "is a symbolic link" && ok E-052 "the inventory a symbolic link: RT17" || ko E-052 "RT17 link: $out"
rm -f "$INV"
{ yes_store; printf 'workspaces: []\nwithdrawals:\n- decision_ref: D-13\n  withdrawn_ref: D-15\n  date: 2027-06-01\npurges: []\n'; } | inventory
rp retention --repo "$E"
[ $code -eq 0 ] && ok E-053 "the withdrawal of another leave (D-13) does not touch D-14" || ko E-053 "other leave: $out"
{ yes_store; printf 'workspaces: []\nwithdrawals: []\npurges:\n- date: 2027-07-02\n  attested_by: the lead\n  decision_refs: [D-14]\n  stores: [%s]\n  workspaces: []\n  attested: [backups]\n' "$STORE"; } | inventory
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
        "stores": [{"store": "/s/a", "decision_ref": "D-14", "recorded": "2027-07-01"}],
        "workspaces": [{"path": "/w/a", "assessment": "observability", "run": "baseline-1", "decision_ref": "D-14",
                        "registered": "2027-07-01"}],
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
base; { yes_store; printf 'stores: []\nworkspaces: []\nwithdrawals: []\npurges: []\n'; } | inventory
rp purge-check --repo "$E"
has RI01 "stores is given twice" && ok E-082 "a key given twice in the inventory: RI01" || ko E-082 "dup key: $out"
printf 'inventory: 1\nstores: []\nworkspaces: []\nwithdrawals: []\npurges: [\n' >"$INV"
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
  && inv_has "doc['workspaces'] == [{'path': '$WS/obs-1', 'assessment': 'observability', 'run': 'baseline-1', 'decision_ref': 'D-14', 'registered': '2027-07-01'}]" \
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
doc["stores"].append({"store": os.path.realpath(sys.argv[2]), "decision_ref": "D-01", "recorded": "2027-01-01"})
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
has RI09 "records the withdrawal of the leave D-14" && [ "$before" = "$(state)" ] && ok E-105 "the leave withdrawn in the inventory: RI09" || ko E-105 "withdrawn: $out"
rm -f "$INV"; before="$(state)"
DENY_LINK=1 reg observability baseline-1 "$WS/obs-1"
has RI10 "the workspace cannot be registered" && [ "$before" = "$(state)" ] && ok E-106 "the inventory cannot be written: RI10, nothing written" || ko E-106 "write: $out"
printf 'inventory: 1\n' >"$INV"; before="$(state)"
REG_CHECK=lenient reg observability baseline-1 "$WS/obs-1"
has RI02 "stores is missing" && [ "$before" = "$(state)" ] && ok E-107 "an inventory that is not whole: RI02" || ko E-107 "inv: $out"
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
rmdir "$WS/obs-1"; touch "$STORE/stray"; chmod -R u+w "$STORE/stage-4"; rm -rf "${STORE:?}/stage-4"; before="$(state)"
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
DAY=2027-07-20 rp purge-check --repo "$E" --confirm --attested-by "someone else"
[ $code -eq 0 ] && grep -qF "confirmed already: the confirmation above is kept as it is; nothing is written" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-115 "--confirm again, later, by another name: the first confirmation and its date kept, nothing written" || ko E-115 "retry: $out"
rp retention --repo "$E"
has RT16 "records the purge of the leave D-14's data" && ok E-116 "after the purge, processing under the leave refuses (RT16)" || ko E-116 "after purge: $out"
mkdir -p "$STORE/stage-4"; before="$(state)"
DAY=2027-07-20 rp purge-check --repo "$E" --confirm --attested-by "someone else"
has RP02 "$STORE/stage-4 is still there" && grep -qF "purge confirmed on 2027-07-01 by the engagement lead" <<<"$out" && [ "$before" = "$(state)" ] \
  && ok E-117 "a file back after the confirmation: refused, the confirmation recorded kept" || ko E-117 "back: $out"
rmdir "$STORE/stage-4"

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
has RP04 "the store cannot be listed" && ok E-125 "a store that cannot be listed: RP04, never taken for deleted" || ko E-125 "unlistable: $out"
chmod 000 "$WS"
rp purge-check --repo "$E"
chmod 755 "$WS"
has RP04 "whether the workspace is there cannot be checked" && ok E-126 "a workspace that cannot be checked: RP04" || ko E-126 "ws unknown: $out"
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
python3 - "$kit/tools" <<'PY' && ok E-141 "the rule tables: RI01 to RI10, RW01 to RW09, RP01 to RP08" || ko E-141 "rules"
import sys
sys.path.insert(0, sys.argv[1])
import replay
assert set(replay.INVENTORY_RULES) == {f"RI{n:02d}" for n in range(1, 11)}
assert set(replay.WITHDRAW_RULES) == {f"RW{n:02d}" for n in range(1, 10)}
assert set(replay.PURGE_RULES) == {f"RP{n:02d}" for n in range(1, 9)}
PY

[ $fail -eq 0 ] && echo "all withdrawal and deletion tests passed" || { echo "some withdrawal and deletion tests failed"; exit 1; }
