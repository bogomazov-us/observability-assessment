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
# driver keeps four logs apart (the control metadata opened in the engagement repository; in the
# store, the metadata checked, the folders listed and the files opened for their content), so a
# refusal that comes after a read is seen, and which read. No network.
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
# The driver: replay.main on a fixed day, with four logs kept apart, printed on standard error:
# `CONTROL open PATH`, a file opened in the engagement repository REPO_WATCH (the control
# metadata: the manifest, the record, the register); and in the store STORE_WATCH, `STAT PATH`, an
# entry's metadata checked (lstat, stat without following a link) or a folder opened as a handle,
# `LIST PATH`, a folder listed, and `CONTENT PATH`, a stored file opened for its content. A call
# made from a folder handle (dir_fd) is logged at its full path. The operations named in
# DENY_OPEN, DENY_LIST, DENY_SCANDIR, DENY_LSTAT (lstat, and stat without following a link) and
# DENY_FSTAT (fstat of a descriptor open on that path) fail with a permission error, which the
# driver raises itself whatever the privileges of the process. SWAP="WHEN|TARGET[|N[|MODE]]" swaps
# TARGET just before WHEN (a file or folder of the store or the repository) is opened the Nth time
# (1), or with MODE stat just after WHEN is checked (stat) the Nth time; MODE stat-gone moves TARGET
# away and puts nothing in its place. A swap puts a folder for a new one holding hard links to the
# same files (the same inodes, so only the folder's identity changes), a file for a copy (the same
# bytes, a new inode).
# Every git command is recorded too (`GIT args`).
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
    opened(f, bool(flags & getattr(os, "O_DIRECTORY", 0)))
    deny("DENY_OPEN", f)
    return real["open"](p, flags, *a, dir_fd=dir_fd, **k)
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
# unread: no stored file was opened for its content; unlisted: no folder under the type's stage-4
# folder was listed either; untouched: nothing in the store was checked, listed or opened (the
# store itself is checked by the retention check); unmanifested: the type's manifest was never
# opened (the control log)
unread() { ! grep -q "^CONTENT " <<<"$out"; }
unlisted() { unread && ! grep -q "^LIST .*/stage-4" <<<"$out"; }
untouched() { ! grep -qE "^((STAT|LIST|CONTENT) $STORE_WATCH/|LIST $STORE_WATCH$)" <<<"$out"; }
unmanifested() { ! grep -qE "^CONTROL open .*/replay/(sre/)?manifest\.yml$" <<<"$out"; }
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
export STORE_WATCH="$ST" REPO_WATCH="$ER"
record "$E" D-14 "$ST"
snapshot "$E" observability input reference --supplied F-001,F-002
[ $code -eq 0 ] || { ko "the observability snapshot is not written: $out"; exit 1; }
M="$E/replay/manifest.yml" S4="$ST/stage-4" SN="$ST/stage-4/snapshot" RF="$ST/stage-4/reference"
cp -Rp "$ST" "$T/pristine-store"; cp "$M" "$T/pristine-manifest"
# pristine: the store and the manifest as the snapshot wrote them; nothing else in replay/
pristine() {
  chmod -R u+w "$ST"; rm -rf "$ST"; cp -Rp "$T/pristine-store" "$ST"; rm -f "$M"; cp "$T/pristine-manifest" "$M"
  find "$E/replay" \( -name '.manifest.*' -o -name '*.swapped' \) -exec rm -rf {} +; record "$E" D-14 "$ST"
}
w() { chmod u+w "$(dirname "$1")"; [ ! -e "$1" ] || chmod u+w "$1"; }   # w FILE: make FILE and its folder writable

before="$(fp "$ST")"
verify "$E" observability
[ $code -eq 0 ] && grep -qF "verify holds: the observability snapshot in $S4 is the one replay/manifest.yml lists" <<<"$out" \
  && grep -qF "  snapshot: 13 files, each hash matches" <<<"$out" && grep -qF "  reference: 9 files, each hash matches" <<<"$out" \
  && [ "$before" = "$(fp "$ST")" ] \
  && ok "observability: the snapshot verifies, every hash from the store, and verify writes nothing" || ko "observability: verify: $out"
[ "$(grep -c "^CONTENT $SN/" <<<"$out")" -eq 13 ] && [ "$(grep -c "^CONTENT $RF/" <<<"$out")" -eq 9 ] \
  && ok "  each of the 22 stored files is opened and hashed" || ko "  files opened: $(grep -c '^CONTENT' <<<"$out")"
# Each instrument sees what it watches, so its silence elsewhere means something.
[ "$(grep -c "^CONTROL open $ER/replay/manifest.yml$" <<<"$out")" -eq 1 ] && grep -q "^LIST $SN/assessment$" <<<"$out" \
  && grep -q "^STAT $SN/assessment/findings/F-001.md$" <<<"$out" && grep -q "^LIST $ST$" <<<"$out" \
  && ok "  the four logs see the manifest opened once, the folders listed and every entry checked" || ko "  logs: $out"
FIRST="$(grep -m1 '^CONTENT ' <<<"$out" | cut -d' ' -f2-)"   # the first stored file hashed

# ---- missing, changed, extra (the story's three cases) ----
F1=assessment/findings/F-001.md F5=assessment/findings/F-005.md
w "$SN/$F1"; rm "$SN/$F1"
verify "$E" observability
has RM10 "$SN/$F1: RM10 missing" && unread \
  && ok "a snapshot file missing from the store refuses (RM10), named; the inventory fails, so no stored file is opened" || ko "missing snapshot file: $out"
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
has RM12 "$SN/assessment/findings/F-099.md: RM12 the store holds a file the manifest does not list" && unread \
  && ok "an extra file in the snapshot refuses (RM12); no stored file is opened" || ko "extra: $out"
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

# ---- an empty population: its folder is there all the same ----
# A valid manifest with no reference finding (each finding of the input gone by the reference), its
# reference/ folder empty: it verifies. The folder absent refuses, named, though nothing is listed in it.
python3 - "$M" <<'PY'
import sys, yaml
p = sys.argv[1]; m = yaml.safe_load(open(p)); m["reference_findings"]["files"] = []
open(p, "w").write(yaml.safe_dump(m, sort_keys=False))
PY
chmod -R u+w "$RF"; find "$RF" -mindepth 1 -delete
verify "$E" observability
[ $code -eq 0 ] && grep -qF "  reference: 0 files, each hash matches" <<<"$out" \
  && ok "an empty reference population with its folder there verifies (zero candidates)" || ko "empty population: $out"
rmdir "$RF"
verify "$E" observability
has RM10 "$RF: RM10 missing: the manifest's reference_findings folder stage-4/reference is not in the store" && unread \
  && ok "  and with the folder missing it refuses (RM10), named, though the manifest lists nothing in it" || ko "empty population, no folder: $out"
only RM10
pristine

# ---- the source repository absent ----
# A repository with the control metadata alone (the record, the register and the manifest), at a
# new path; the engagement repository is moved away, so no source path exists and none of the
# manifest's commits can be read. The driver records every git command verify runs.
N="$T/control"; mkdir -p "$N/replay"; git -C "$N" init -q
cp "$E/replay/retention.yml" "$M" "$E/replay/inventory.yml" "$N/replay/"; cp "$E/decisions.md" "$N/"
mv "$E" "$T/engagement-away"
verify "$N" observability
IC="$(python3 -c 'import sys, yaml; print(yaml.safe_load(open(sys.argv[1]))["input"]["commit"])' "$N/replay/manifest.yml")"
[ $code -eq 0 ] && grep -q "verify holds" <<<"$out" && [ ! -e "$E" ] && ! git -C "$N" cat-file -e "$IC" 2>/dev/null \
  && [ "$(grep '^GIT ' <<<"$out")" = "GIT rev-parse --show-toplevel
GIT cat-file --batch" ] \
  && ok "verify works with the source repository absent: no source path, no commit of the manifest readable, git asked only for the root and the inventory's committed copy" \
  || ko "source absent: $out"
w "$SN/assessment/scan.md"; printf ' ' >>"$SN/assessment/scan.md"
verify "$N" observability
has RM11 "$SN/assessment/scan.md" && ok "  and a changed file still refuses there (RM11)" || ko "  source absent, changed: $out"
mv "$T/engagement-away" "$E"; pristine

# ---- an incomplete publication (RM07), before anything is read ----
w "$S4/.incomplete"; : >"$S4/.incomplete"
verify "$E" observability
has RM07 "its marker .incomplete is still in place" && unlisted && unmanifested \
  && ok "the marker stage-4/.incomplete refuses (RM07) and verify stops: the manifest is not opened, no stored file listed or opened" || ko "marker: $out"
only RM07
pristine
mkdir "$ST/.stage-4.x1y2.partial"
verify "$E" observability
has RM07 "$ST/.stage-4.x1y2.partial: RM07 a temporary file of an interrupted snapshot" && unlisted && unmanifested \
  && ok "a temporary .stage-4.*.partial in the store refuses (RM07)" || ko "store partial: $out"
only RM07
pristine
: >"$E/replay/.manifest.abc.partial"
verify "$E" observability
has RM07 "$ER/replay/.manifest.abc.partial" && unlisted && unmanifested && ok "a temporary .manifest.*.partial in replay/ refuses (RM07)" || ko "manifest partial: $out"
only RM07
pristine
mv "$S4" "$T/stage-4-away"
verify "$E" observability
has RM07 "$ER/replay/manifest.yml is there and $S4 is not" && ! grep -q "RM10" <<<"$out" && unlisted && unmanifested \
  && ok "the manifest without the store's stage-4 folder refuses as incomplete (RM07), not as files missing; the manifest is not opened" || ko "half (manifest): $out"
only RM07
mv "$T/stage-4-away" "$S4"
rm "$M"
verify "$E" observability
has RM07 "$S4 is there and $ER/replay/manifest.yml is not" && unlisted \
  && ok "the stage-4 folder without the manifest refuses (RM07) alone: verify stops before the manifest is read (no RM01)" || ko "half (folder): $out"
only RM07
pristine
DENY_LIST="$ST" verify "$E" observability
has RM09 "$ST cannot be listed (Permission denied): whether the snapshot was left incomplete cannot be checked" && unlisted \
  && ok "a store folder that cannot be listed for leftovers refuses (RM09), never taken for empty" || ko "leftover listing denied: $out"
only RM09
DENY_LSTAT="$S4/.incomplete" verify "$E" observability
has RM09 "its marker .incomplete: whether it is there cannot be checked" && unlisted \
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
def swapped(fd, base, seen):
    files, folders, problems = walk(fd, base, seen)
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
def swapped(fd, base, seen):
    files, folders, problems = walk(fd, base, seen)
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
DENY_OPEN="$ST" verify "$E" observability
has RM09 "$ST: RM09 $ST cannot be opened (Permission denied): the store is a real folder" && unlisted && unmanifested \
  && ok "a store that cannot be opened as a folder refuses (RM09)" || ko "store open denied: $out"
only RM09
# Every folder is opened from the one above it and must stay the folder checked, from the
# publication check to the last file hashed. Each swap below puts a new folder holding the very same
# files (hard links: the same inodes) in place of the one checked, so only the folder's identity
# tells them apart.
SWAP="$FIRST|$RF/assessment/findings" verify "$E" observability
has RM09 "$RF/assessment/findings changed while it was checked (another folder is there now)" && [ -d "$RF/assessment/findings.swapped" ] \
  && ok "a folder swapped during the hashing, after the walk checked it, refuses (RM09)" || ko "folder swap, hashing: $out"
only RM09
pristine
SWAP="$SN/assessment/findings|$SN/assessment/findings" verify "$E" observability
has RM09 "$SN/assessment/findings: RM09 changed while it was checked" && unread \
  && ok "a folder swapped between its check and its opening in the walk refuses at the inventory (RM09); no file is opened" || ko "folder swap, walk: $out"
only RM09
pristine
SWAP="$ER/replay/manifest.yml|$S4" verify "$E" observability
has RM09 "$S4 changed while it was checked (another folder is there now)" && unread \
  && ok "the stage-4 folder swapped after the publication check refuses (RM09); no file is opened" || ko "folder swap, stage-4: $out"
only RM09
pristine
SWAP="$ER/replay/manifest.yml|$ER/replay/manifest.yml" verify "$E" observability
has RM01 "the manifest changed while it was read" && unlisted \
  && ok "the manifest swapped for a copy between its check and its opening refuses (RM01)" || ko "manifest swap: $out"
only RM01
pristine
# The publication check opens every folder as a handle and records it; the manifest reader and the
# inventory take those identities over.
SWAP="$S4|$S4" verify "$E" observability
has RM09 "$S4: RM09 $S4 changed while it was checked" && unlisted && unmanifested \
  && ok "the stage-4 folder swapped between its check and its opening in the publication check refuses (RM09); the manifest is not read" \
  || ko "folder swap, publication: $out"
only RM09
pristine
# The publication check looks at the stage-4 folder once; the folder it opens must be that one.
SWAP="$S4|$S4|1|stat" verify "$E" observability
has RM09 "$S4: RM09 $S4 changed while it was checked" && grep -qF "though the check found it there" <<<"$out" && unlisted && unmanifested \
  && ok "the stage-4 folder swapped just after the publication check looked at it refuses (RM09): no second look replaces the first" \
  || ko "stage-4 swapped after its look: $out"
only RM09
pristine
SWAP="$S4|$S4|1|stat-gone" verify "$E" observability
has RM09 "$S4: RM09 $S4 does not exist, though the check found it there" && unlisted && unmanifested \
  && ok "the stage-4 folder gone just after the publication check found it refuses (RM09), never read as absent" \
  || ko "stage-4 gone after its look: $out"
only RM09
pristine
# the root is opened twice by the retention check (the record, the inventory: story 1.2a), then by
# the publication check, then by the manifest reader: the 4th open is the handoff
SWAP="$ER|$ER/replay|4" verify "$E" observability
has RM09 "$ER/replay changed while it was checked" && unlisted && unmanifested \
  && ok "replay/ swapped after the publication check, before the manifest reader opens it, refuses (RM09)" || ko "folder swap, handoff: $out"
only RM09
pristine
SWAP="$ER|$ER/replay/manifest.yml|4" verify "$E" observability
has RM09 "the manifest is not the file the publication check found there" && unlisted \
  && ok "the manifest swapped for a copy after the publication check refuses (RM09): the reader reads the file checked" || ko "manifest swap, handoff: $out"
only RM09
pristine
# The store and the repository root are opened without following a link too.
mkdir -p "$T/links"; ln -s "$ST" "$T/links/store"
run python3 - "$kit/tools" "$T/links/store" "$ER" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import replay
for r in replay.publication_refusals(sys.argv[2], sys.argv[3], "observability", {}):
    print(r)
PY
grep -qF "$T/links/store: RM09 $T/links/store is a symbolic link" <<<"$out" \
  && ok "the store given through a symbolic link is never opened through it (RM09)" || ko "store link: $out"
rm -rf "$T/links"
# A descriptor whose metadata cannot be read refuses, named, and is closed: never a traceback.
DENY_FSTAT="$S4" verify "$E" observability
has RM09 "$S4 cannot be checked (Permission denied)" && unmanifested && ! grep -q Traceback <<<"$out" \
  && ok "fstat failing on a folder in the publication check refuses (RM09)" || ko "fstat, publication: $out"
only RM09
DENY_FSTAT="$ER/replay/manifest.yml" verify "$E" observability
has RM01 "the manifest cannot be read" && unlisted && ! grep -q Traceback <<<"$out" \
  && ok "fstat failing on the manifest refuses (RM01)" || ko "fstat, manifest: $out"
only RM01
DENY_FSTAT="$SN" verify "$E" observability
has RM09 "$SN cannot be checked (Permission denied)" && unread && ! grep -q Traceback <<<"$out" \
  && ok "fstat failing on snapshot/ in the inventory refuses (RM09)" || ko "fstat, inventory: $out"
only RM09
DENY_FSTAT="$SN/assessment" verify "$E" observability
has RM09 "$SN/assessment: RM09 cannot be checked (Permission denied)" && unread && ! grep -q Traceback <<<"$out" \
  && ok "fstat failing on a folder in the walk refuses (RM09)" || ko "fstat, walk: $out"
only RM09
# The four fstat failure paths tested above each refuse with their own family and close what they
# opened: the open descriptors are counted around each run (TARGET=RULE: the rule expected first).
run python3 - "$kit/tools" "$E" "$S4=RM09" "$SN=RM09" "$SN/assessment=RM09" "$ER/replay/manifest.yml=RM01" <<'PY'
import datetime, errno, os, sys
sys.path.insert(0, sys.argv[1])
import replay
def fdpath(fd):
    try:
        return os.readlink(f"/proc/self/fd/{fd}")
    except OSError:
        import fcntl
        return os.fsdecode(fcntl.fcntl(fd, fcntl.F_GETPATH, bytes(1024)).rstrip(b"\0"))
def count():
    return len(os.listdir("/dev/fd"))
real, bad = os.fstat, 0
retention = replay.require_retention(sys.argv[2], None, None, datetime.date(2027, 7, 15), assessment="observability")
for arg in sys.argv[3:]:
    target, want = arg.rsplit("=", 1)
    def fstat(fd, target=target):
        if fdpath(fd) == target:
            raise PermissionError(errno.EACCES, "Permission denied", target)
        return real(fd)
    os.fstat = fstat
    before = count()
    m, _, out = replay.verify_store(retention, "observability")
    os.fstat = real
    after = count()
    rules = sorted({r.rule for r in out})
    ok = m is None and rules == [want] and after == before
    print(("✓" if ok else "✗") + f"   fstat failing on {target}: refused ({', '.join(rules) or 'none'}, expected {want}), "
          f"{before} descriptors before and {after} after")
    bad |= not ok
sys.exit(bad)
PY
[ $code -eq 0 ] && ok "the four tested fstat failure paths (stage-4, snapshot/, a folder in the walk: RM09; the manifest: RM01) each refuse with their own family and close their descriptors" || ko "descriptor count: $out"
echo "$out" | grep "^✓   " || true
# Nesting deeper than the walk goes is refused, named; the walk keeps one descriptor per level.
d="$SN/deep"; for _ in $(seq 1 105); do d="$d/d"; done; w "$SN/deep"; mkdir -p "$d"
verify "$E" observability
has RM09 "is nested deeper than 100 folders: not walked" && unread && ! grep -q Traceback <<<"$out" \
  && ok "a folder nested more than 100 deep refuses (RM09), never a traceback" || ko "deep nesting: $out"
only RM09 RM12
pristine
# Without opening from a folder handle and without following a link, nothing is read: no degraded mode.
cat >"$T/no-dir-fd.py" <<'PY'
import datetime, os, sys
sys.path.insert(0, sys.argv[1])
import replay
if sys.argv[3] != "all":  # the support goes after the publication check, or after the manifest and its provenance
    step = replay.publication_refusals if sys.argv[3] == "after-publication" else replay.provenance_refusals
    def late(*a, **k):
        got = step(*a, **k)
        replay.DIR_FD = False
        return got
    setattr(replay, step.__name__, late)
else:
    replay.DIR_FD = False
sys.exit(replay.main(["verify", "--repo", sys.argv[2]], today=datetime.date(2027, 7, 15)))
PY
run python3 "$T/no-dir-fd.py" "$kit/tools" "$E" all
has RT01 "this system cannot open a folder without following a symbolic link" \
  && ok "without O_NOFOLLOW, O_DIRECTORY and dir_fd not even the record is read (RT01, story 1.2a): nothing is read" || ko "no dir_fd: $out"
only RT01
run python3 "$T/no-dir-fd.py" "$kit/tools" "$E" after-publication
has RM01 "this system cannot open a folder without following a symbolic link" \
  && ok "  nor the manifest (RM01)" || ko "no dir_fd, manifest: $out"
only RM01
run python3 "$T/no-dir-fd.py" "$kit/tools" "$E" after-manifest
has RM09 "this system cannot open a folder without following a symbolic link" \
  && ok "  and the store is not read either (RM09)" || ko "no dir_fd, store: $out"
only RM09

# D14: the index is checked from the store even when the manifest hash matches.
index="$S4/reference-evidence.yml"
for mode in missing symlink hardlink replaced assessment source_commit stage version duplicate order malformed extra; do
  pristine; w "$index"; rule=RM24
  case "$mode" in
    missing) rm "$index"; rule=RM10 ;;
    symlink) rm "$index"; ln -s "$T/pristine-store/stage-4/reference-evidence.yml" "$index"; rule=RM09 ;;
    hardlink) ln "$index" "$T/index-link"; rule=RM09 ;;
    replaced) echo changed >"$index"; rule=RM11 ;;
    *) python3 - "$M" "$index" "$mode" <<'PY'
import hashlib, pathlib, sys, yaml
m, i = map(pathlib.Path, sys.argv[1:3])
manifest = yaml.safe_load(m.read_bytes())
doc = yaml.safe_load(i.read_bytes())
mode = sys.argv[3]
if mode in ("duplicate", "order", "malformed"):
    doc["evidence_ids"] = {"duplicate": ["E-401"] * 2, "order": ["E-402", "E-401"], "malformed": ["F-001"]}[mode]
else:
    doc[mode] = dict(assessment="sre", source_commit="a"*40, stage=4.0, version=True, extra="secret")[mode]
i.write_text(yaml.safe_dump(doc))
manifest["reference_evidence"]["sha256"] = hashlib.sha256(i.read_bytes()).hexdigest()
m.write_text(yaml.safe_dump(manifest))
PY
    ;;
  esac
  verify "$E" observability
  has "$rule" "reference evidence" || grep -F "$index: $rule " <<<"$out" || ko "index $mode: $out"
  only "$rule"
done
pristine
python3 - "$M" <<'PY'
import sys, yaml
p = sys.argv[1]; m = yaml.safe_load(open(p)); m["manifest"] = 2
del m["reference_evidence"]
open(p, "w").write(yaml.safe_dump(m))
PY
verify "$E" observability
has RM02 "the manifest is version 2, not 3" && grep -qF "snapshot again" <<<"$out" && unlisted \
  && ok "v2 refuses before the store is read" || ko "version 2: $out"
pristine

# ---- the manifest (RM01 to RM06), through read_manifest() ----
python3 - "$M" <<'PY'
import sys, yaml
p = sys.argv[1]; m = yaml.safe_load(open(p)); m["manifest"] = 1
open(p, "w").write(yaml.safe_dump(m, sort_keys=False))
PY
verify "$E" observability
has RM02 "the manifest is version 1, not 3" && grep -qF "snapshot again" <<<"$out" && unlisted \
  && ok "a version 1 manifest refuses in verify (RM02), before the store is read" || ko "version 1: $out"
only RM02
pristine
rm "$M"; ln -s "$T/pristine-manifest" "$M"
verify "$E" observability
has RM01 "the manifest is not a regular file" && unlisted && ok "a manifest that is a symbolic link refuses (RM01)" || ko "manifest link: $out"
pristine

# The RM06 battery: each change to the manifest refuses before the store is read. The schema
# column says whether the JSON schema refuses it as well (the form), or the change breaks only an
# invariant the schema cannot state; the pristine manifests validate against it. Each case names the
# message (a regular expression) of the rule it breaks, which must be among the refusals, so a case
# is never passed by another rule's refusal. The battery is a
# sample: it shows read_manifest() refusing each case the schema refuses in it, not every manifest
# the schema refuses. Without jsonschema the schema verdicts are skipped, unless
# KIT_REQUIRE_SCHEMA_TOOLS is set (and not 0), as in CI, where they fail instead. Each case starts
# from the valid pristine manifest and breaks one relationship; a case's code may use the helpers
# its cases file defines.
cat >"$T/battery.py" <<'PY'
import copy, datetime, os, re, subprocess, sys
import yaml
kit, drive, repo, typ, manifest, store, cases_file = sys.argv[1:8]
sys.path.insert(0, os.path.join(kit, "tools"))
try:
    from jsonschema import Draft7Validator
    schema = Draft7Validator(yaml.safe_load(open(os.path.join(kit, "schemas/replay-manifest.schema.yml"))))
except ImportError:
    schema = None
    if os.environ.get("KIT_REQUIRE_SCHEMA_TOOLS", "0") not in ("", "0"):
        print(f"✗ {typ}: jsonschema not installed, and KIT_REQUIRE_SCHEMA_TOOLS={os.environ['KIT_REQUIRE_SCHEMA_TOOLS']}: "
              "the schema verdicts of the RM06 battery are required")
        sys.exit(1)
    print("- skipped: the schema verdicts of the RM06 battery: jsonschema not installed")
keep = open(manifest).read()
base = yaml.safe_load(keep)
bad = 0
counts = {True: 0, False: 0}
def check(cond, msg):
    global bad
    print(("✓ " if cond else "✗ ") + msg)
    bad |= not cond
if schema is not None:
    check(not list(schema.iter_errors(base)), f"{typ}: the pristine manifest validates against the schema")
ns = {}
exec(open(cases_file).read(), ns)
for name, rules, form, change, expect in ns["CASES"]:
    m = copy.deepcopy(base)
    sn, rf, inp = m["snapshot"]["files"], m["reference_findings"]["files"], m["input"]
    finding = next(f for f in sn if "id" in f)
    plain = next(f for f in sn if "id" not in f)
    try:
        exec(change, dict(ns, m=m, sn=sn, rf=rf, inp=inp, finding=finding, plain=plain, copy=copy, datetime=datetime))
        with open(manifest, "w") as f:
            f.write(yaml.safe_dump(m, sort_keys=False, allow_unicode=True))
        r = subprocess.run([sys.executable, drive, os.path.join(kit, "tools"), "2027-07-15", "verify", "--repo", repo,
                            "--assessment", typ], capture_output=True, text=True,
                           env=dict(os.environ, STORE_WATCH=store))
        got = sorted({l.split(": ")[1].split(" ")[0] for l in r.stderr.splitlines() if ": RM" in l})
        # no stored file opened, and nothing under the type's stage-4 folder listed
        read = [l for l in r.stderr.splitlines() if l.startswith("CONTENT ") or
                (l.startswith("LIST ") and "/stage-4" in l)]
        # the refusal of the rule the case breaks, by its message: not another rule's on the way
        said = re.search(expect, r.stderr) is not None
        ok_ = r.returncode == 1 and got == sorted(rules) and not read and said
        verdict = ""
        if schema is not None:
            errs = list(schema.iter_errors(yaml.safe_load(yaml.safe_dump(m))))
            ok_ = ok_ and (bool(errs) == form)
            verdict = "; the schema refuses it too" if form else "; an invariant beyond the schema"
        check(ok_, f"{typ}: {name}: {', '.join(rules)}, before the store is read{verdict}"
                   + ("" if ok_ else f" [got {got}, exit {r.returncode}, read {read[:2]}"
                                     + ("" if said else f", no refusal matching {expect!r}") + f", {r.stderr[-600:]}]"))
        counts[form] += 1
    finally:
        open(manifest, "w").write(keep)
# Valid manifests the battery's cases start from or lead to: each is accepted whole.
for name, change in ns.get("VALID", []):
    m = copy.deepcopy(base)
    exec(change, dict(ns, m=m, copy=copy))
    with open(manifest, "w") as f:
        f.write(yaml.safe_dump(m, sort_keys=False, allow_unicode=True))
    import replay
    got, out = replay.read_manifest(repo, typ)
    open(manifest, "w").write(keep)
    errs = list(schema.iter_errors(yaml.safe_load(yaml.safe_dump(m)))) if schema is not None else []
    check(got is not None and not out and not errs, f"{typ}: {name}: accepted whole (read_manifest)"
          + ("" if got is not None and not out and not errs else f" [{[str(x) for x in out]} {errs[:1]}]"))
print(f"- {typ}: {counts[True]} cases the schema refuses too, {counts[False]} invariants beyond it, "
      f"{counts[True] + counts[False]} in all")
sys.exit(bad)
PY
cat >"$T/cases-obs.py" <<'PY'
def ref_f(m, fid):
    return next(f for f in m["reference_findings"]["files"] if f["id"] == fid)
def new_f(m):  # the reference findings not at the input
    return [f for f in m["reference_findings"]["files"] if f["id"] not in m["input"]["supplied"]]
def mixed(m):
    """The input of one type, the reference combined (SRE set up between them), as snapshot writes
    it: each new finding observability's, one the other type's left out, one unattributed stored."""
    m["combined"]["reference"] = True
    new = new_f(m)
    for f in new:
        f["provenance"] = "observability"
    sre = new[-1]
    m["reference_findings"]["files"].remove(sre)
    m["reference_findings"]["left_out"].append({k: sre[k] for k in ("path", "id", "creation_commit")}
                                               | {"class": "other_type", "provenance": "sre"})
    new[-2].update({"class": "unattributed_finding", "provenance": "unattributed"})
VALID = [
    ("a mixed boundary: the input of one type, the reference combined", "mixed(m)"),
    ("no reference finding at all (zero candidates)", 'm["reference_findings"]["files"] = []'),
]
CASES = [
    ("a field the form does not have", ["RM06"], True, 'm["content"] = "the scan report"',
     "the\\ manifest:\\ 'content'\\ is\\ not\\ one\\ of\\ its\\ fields"),
    ("a required field missing (written_on)", ["RM06"], True, 'del m["written_on"]',
     'the\\ manifest\\ has\\ no\\ written_on'),
    ("the version 3.0, not the integer 3", ["RM02"], False, 'm["manifest"] = 3.0',
     'the\\ manifest\\ is\\ version\\ 3\\.0,\\ not\\ 3'),
    ("the version as text", ["RM02"], True, 'm["manifest"] = "2"',
     "the\\ manifest\\ is\\ version\\ '2',\\ not\\ 3"),
    ("stage as text", ["RM06"], True, 'm["stage"] = "4"',
     "stage\\ is\\ '4',\\ not\\ 4"),
    ("stage 4.0", ["RM06"], False, 'm["stage"] = 4.0',
     'stage\\ is\\ 4\\.0,\\ not\\ 4'),
    ("written_on a date YAML reads unquoted", ["RM06"], True, 'm["written_on"] = datetime.date(2027, 7, 15)',
     'not\\ a\\ date\\ written\\ as\\ text'),
    ("decision_ref blank", ["RM06"], True, 'm["decision_ref"] = " "',
     'decision_ref\\ is\\ not\\ text'),
    ("combined.input the text false", ["RM06"], True, 'm["combined"]["input"] = "false"',
     'never\\ text'),
    ("combined.input 0, not false", ["RM06"], True, 'm["combined"]["input"] = 0',
     'never\\ text'),
    ("combined not a mapping", ["RM06"], True, 'm["combined"] = False',
     'combined\\ is\\ not\\ a\\ mapping\\ of\\ input,\\ reference'),
    ("a sha256 in uppercase hex", ["RM06"], True, 'sn[0]["sha256"] = sn[0]["sha256"].upper()',
     'sha256\\ is\\ not\\ a\\ 64\\-character\\ lowercase\\ hex\\ hash'),
    ("a sha256 of 63 characters", ["RM06"], True, 'sn[0]["sha256"] = sn[0]["sha256"][:63]',
     'sha256\\ is\\ not\\ a\\ 64\\-character\\ lowercase\\ hex\\ hash'),
    ("an abbreviated commit", ["RM06"], True, 'sn[0]["commit"] = sn[0]["commit"][:12]',
     'commit\\ is\\ not\\ a\\ full\\ commit\\ id'),
    ("a snapshot file read at the reference commit", ["RM06"], False, 'sn[0]["commit"] = m["reference"]["commit"]',
     'is\\ not\\ the\\ input\\ commit:\\ a\\ snapshot\\ file\\ is\\ read\\ at\\ the\\ input'),
    ("a reference file read at the input commit", ["RM06"], False, 'rf[0]["commit"] = inp["commit"]',
     'is\\ not\\ the\\ reference\\ commit:\\ a\\ reference\\ file\\ is\\ read\\ there'),
    ("the input and the reference the same commit", ["RM06"], False,
     'm["reference"]["commit"] = inp["commit"]\nfor f in rf: f["commit"] = inp["commit"]',
     'input\\.commit\\ and\\ reference\\.commit\\ are\\ the\\ same\\ commit'),
    ("a path listed twice in the snapshot", ["RM06"], False, 'sn.append(dict(sn[0]))',
     'assessment/engagement\\-state\\.yml\\ is\\ listed\\ at\\ the\\ input\\ already,\\ in\\ snapshot\\.files'),
    ("a path both stored and left out", ["RM06"], False, 'm["left_out"].append({"path": plain["path"], "class": "not_an_input"})',
     'assessment/engagement\\-state\\.yml\\ is\\ listed\\ at\\ the\\ input\\ already,\\ in\\ snapshot\\.files'),
    ("two stored paths that differ only in case", ["RM06"], False,
     'sn.append(dict(plain, path=plain["path"].upper()))',
     'ASSESSMENT/ENGAGEMENT\\-STATE\\.YML\\ and\\ assessment/engagement\\-state\\.yml\\ differ\\ only\\ in\\ case\\ or\\ Unicode\\ form:\\ one\\ store\\ cannot\\ hold\\ both'),
    ("a path with a .. component", ["RM06"], True, 'plain["path"] = "../outside/" + plain["path"]',
     'is\\ not\\ a\\ safe\\ path\\ from\\ the\\ repository\\ root'),
    ("an absolute path", ["RM06"], True, 'plain["path"] = "/etc/hosts"',
     'is\\ not\\ a\\ safe\\ path\\ from\\ the\\ repository\\ root'),
    ("a path into .git", ["RM06"], True, 'plain["path"] = ".git/config"',
     'is\\ not\\ a\\ safe\\ path\\ from\\ the\\ repository\\ root'),
    ("a path with a backslash", ["RM06"], True, 'plain["path"] = "assessment\\\\scan.md"',
     'is\\ not\\ a\\ safe\\ path\\ from\\ the\\ repository\\ root'),
    ("a class the form does not have", ["RM06"], True, 'plain["class"] = "secret"',
     "class\\ 'secret'\\ is\\ not\\ one\\ of"),
    ("an entry with a field the form does not have", ["RM06"], True, 'plain["content"] = "x"',
     "'content'\\ is\\ not\\ one\\ of\\ its\\ fields\\ \\(path"),
    ("an entry that is not a mapping", ["RM06"], True, 'sn.append(plain["path"])',
     'is\\ not\\ a\\ mapping\\ of\\ path,\\ class,\\ sha256,\\ commit'),
    ("snapshot.files a mapping", ["RM06"], True, 'm["snapshot"]["files"] = {"a": 1}',
     'snapshot\\.files\\ is\\ not\\ a\\ list'),
    ("an entry that is not a finding with an id", ["RM06"], False, 'plain["id"] = "F-090"',
     'only\\ a\\ finding\\ has\\ an\\ id,\\ a\\ creation\\ commit,\\ a\\ provenance\\ or\\ an\\ attribution'),
    ("a finding listed twice at the input, under two paths", ["RM06"], False,
     'sn.append(dict(finding, path="assessment/findings-old/" + finding["path"].rsplit("/", 1)[1]))',
     'F\\-001\\ is\\ listed\\ at\\ the\\ input\\ already,\\ in\\ snapshot\\.files'),
    ("an abbreviated creation commit", ["RM06"], True, 'finding["creation_commit"] = finding["creation_commit"][:12]',
     'creation_commit\\ is\\ not\\ a\\ full\\ commit\\ id'),
    ("a supplied flag 1, not true", ["RM06"], True, 'rf[0]["supplied"] = 1',
     'supplied\\ is\\ 1,\\ not\\ true\\ or\\ false'),
    ("unresolved a mapping", ["RM06"], True, 'inp["unresolved"] = {}',
     'input\\.unresolved\\ is\\ not\\ a\\ list\\ of\\ finding\\ ids\\ F\\-NNN'),
    ("state an unsafe path", ["RM06"], True, 'm["state"] = "../engagement-state.yml"',
     "state\\ is\\ '\\.\\./engagement\\-state\\.yml',\\ not\\ a\\ safe\\ path"),
    ("input.reason blank", ["RM06"], True, 'inp["reason"] = ""',
     'input\\.reason\\ is\\ not\\ text'),
    ("no reference file and an abbreviated reference commit", ["RM06"], True,
     'm["reference_findings"]["files"] = []\nm["reference"]["commit"] = m["reference"]["commit"][:12]',
     "reference\\.commit\\ is\\ '"),
    ("an entry with no sha256", ["RM06"], True, 'del plain["sha256"]',
     'has\\ no\\ sha256'),
    ("a finding with no creation commit", ["RM06"], False, 'del finding["creation_commit"]',
     'a\\ finding\\ has\\ creation_commit\\ too'),
    ("a finding whose id is not its file's name", ["RM06"], False, 'finding["id"] = "F-077"',
     "is\\ not\\ the\\ file's\\ name"),
    ("supplied that is not the supplied_finding ids", ["RM06"], False, 'inp["supplied"] = ["F-002"]',
     "is\\ not\\ the\\ snapshot's\\ supplied_finding\\ ids"),
    ("a reference finding's supplied flag flipped", ["RM06"], False, 'rf[0]["supplied"] = not rf[0]["supplied"]',
     'supplied\\ is\\ False,\\ but\\ F\\-001\\ is\\ in\\ input\\.supplied'),
    ("a supplied flag as text", ["RM06"], True, 'rf[0]["supplied"] = "true"',
     "supplied\\ is\\ 'true',\\ not\\ true\\ or\\ false"),
    ("supplied_by not one of the form's", ["RM06"], True, 'inp["supplied_by"] = "declared"',
     'not\\ declaration\\ or\\ provenance'),
    ("an id listed twice in supplied", ["RM06"], True, 'inp["supplied"].append(inp["supplied"][0])',
     'input\\.supplied\\ lists\\ an\\ id\\ more\\ than\\ once'),
    ("checks empty", ["RM06"], True, 'm["checks"] = []',
     'checks\\ is\\ not\\ a\\ list\\ of\\ the\\ checks\\ that\\ held,\\ at\\ least\\ one'),
    ("a check of another rule family", ["RM06"], True, 'm["checks"][0]["rule"] = "RX01"',
     'is\\ not\\ a\\ rule\\ RB\\ or\\ RS\\ with\\ text'),
    ("a context finding in a manifest that is not combined", ["RM06"], False,
     'finding["class"] = "context_finding"\ninp["context"] = [finding["id"]]\ninp["supplied"] = [i for i in inp["supplied"] if i != finding["id"]]\n'
     'for f in rf:\n    f["supplied"] = f["id"] in inp["supplied"]',
     'a\\ finding\\ is\\ a\\ supplied_finding\\ with\\ provenance\\ single'),
    ("a provenance sre in a manifest that is not combined", ["RM06"], False, 'rf[0]["provenance"] = "sre"',
     "provenance\\ sre\\ is\\ not\\ the\\ input's"),
    ("an other_type file left out of a manifest that is not combined", ["RM06"], False,
     'm["left_out"].append({"path": "assessment/sre/engagement-state.yml", "class": "other_type"})',
     "the\\ other\\ type's\\ file\\ left\\ out,\\ but\\ the\\ input\\ is\\ of\\ one\\ type"),
    ("an entry attribution at an input of one type", ["RM06"], False, 'finding["attribution"] = {"record": "input", "type": "observability"}',
     'and\\ no\\ attribution,\\ not\\ a\\ supplied_finding\\ with\\ provenance\\ single\\ and\\ an\\ attribution'),
    ("an input attribution record at an input of one type", ["RM06"], False,
     'inp["attribution"] = {"file": "attribution-input.yml", "sha256": "a" * 64, "rows": []}',
     'input\\ attribution\\ is\\ a\\ record,\\ but\\ the\\ input\\ is\\ of\\ one\\ type'),
    ("a finding at both boundaries whose creation commit differs at the reference", ["RM06"], False,
     'ref_f(m, "F-001")["creation_commit"] = m["reference"]["commit"]',
     "creation_commit [0-9a-f]{40} is not the input's"),
    ("a finding at both boundaries whose provenance differs at the reference", ["RM06"], False,
     'ref_f(m, "F-001")["provenance"] = "observability"',
     "provenance\\ observability\\ is\\ not\\ the\\ input's"),
    ("a finding at both boundaries stored under another path at the reference", ["RM06"], False,
     'ref_f(m, "F-001")["path"] = "assessment/findings-old/F-001.md"',
     "path\\ assessment/findings\\-old/F\\-001\\.md\\ is\\ not\\ the\\ input's"),
    ("a supplied finding left out at the reference, not stored", ["RM06"], False,
     'e = ref_f(m, "F-001")\nrf.remove(e)\nm["reference_findings"]["left_out"].append({k: e[k] for k in ("path", "id", "creation_commit", "provenance")} | {"class": "context_finding"})',
     'F\\-001\\ is\\ a\\ supplied_finding\\ at\\ the\\ input'),
    ("a combined reference (input of one type) whose new findings are left single", ["RM06"], False,
     'm["combined"]["reference"] = True',
     'F\\-003\\ is\\ new\\ at\\ the\\ reference,\\ which\\ is\\ combined'),
    ("a mixed boundary, the reference combined, one new finding left single", ["RM06"], False,
     'mixed(m)\nnew_f(m)[0]["provenance"] = "single"',
     'F\\-003\\ is\\ new\\ at\\ the\\ reference,\\ which\\ is\\ combined'),
    ("a mixed boundary, the reference combined, a new finding attributed", ["RM06"], False,
     'mixed(m)\nnew_f(m)[0]["attribution"] = {"record": "input", "type": "observability"}',
     'F\\-003\\ is\\ new\\ at\\ the\\ reference\\ and\\ has\\ an\\ attribution:\\ only\\ the\\ input\\ attribution\\ gives\\ one,\\ to\\ a\\ finding\\ at\\ the\\ input'),
    ("a mixed boundary, the reference combined, an input finding taken as the other type's", ["RM06"], False,
     'mixed(m)\ne = ref_f(m, "F-001")\nrf.remove(e)\nm["reference_findings"]["left_out"].append({k: e[k] for k in ("path", "id", "creation_commit")} | {"class": "other_type", "provenance": "sre"})',
     'F\\-001\\ is\\ a\\ supplied_finding\\ at\\ the\\ input'),
    ("the input attribution naming the SRE type's record", ["RM05"], False,
     'inp["attribution"] = {"file": "sre/attribution-input.yml", "sha256": "a" * 64, "rows": []}',
     "input\\ attribution\\ file\\ is\\ 'sre/attribution\\-input\\.yml'"),
    ("an input attribution row with a date YAML reads unquoted", ["RM06"], True,
     'inp["attribution"] = {"file": "attribution-input.yml", "sha256": "a" * 64, "rows": [{"id": "F-001", '
     '"creation_commit": inp["commit"], "type": "observability", "reason": "r", "actor": "a", "date": datetime.date(2027, 7, 2)}]}',
     'id\\ and\\ date\\ are\\ written\\ as\\ text'),
    ("no input attribution", ["RM06"], True, 'del inp["attribution"]',
     'input\\ attribution\\ is\\ missing'),
    ("input attribution rows a mapping, no entry attributed", ["RM06"], True,
     'inp["attribution"] = {"file": "attribution-input.yml", "sha256": "a" * 64, "rows": {}}',
     'input\\ attribution:\\ rows\\ is\\ not\\ a\\ list'),
    ("an input attribution row with an abbreviated commit, no entry attributed", ["RM06"], True,
     'inp["attribution"] = {"file": "attribution-input.yml", "sha256": "a" * 64, "rows": [{"id": "F-001", '
     '"creation_commit": inp["commit"][:12], "type": "observability", "reason": "r", "actor": "a", "date": "2027-07-02"}]}',
     'row\\ 1\\ \\(F\\-001\\):\\ creation_commit\\ is\\ not\\ a\\ full\\ commit\\ id'),
    ("two input attribution rows for one finding, no entry attributed", ["RM06"], False,
     'row = {"id": "F-001", "creation_commit": inp["commit"], "type": "observability", "reason": "r", "actor": "a", '
     '"date": "2027-07-02"}\ninp["attribution"] = {"file": "attribution-input.yml", "sha256": "a" * 64, "rows": [row, dict(row)]}',
     'input\\ attribution\\ gives\\ F\\-001\\ more\\ than\\ one\\ row'),
    ("a store folder not the type's", ["RM05"], False, 'm["snapshot"]["folder"] = "sre/stage-4/snapshot"',
     "snapshot\\.folder\\ is\\ 'sre/stage\\-4/snapshot'"),
]
PY
python3 "$T/battery.py" "$kit" "$T/drive.py" "$E" observability "$M" "$ST" "$T/cases-obs.py" || fail=1
pristine

# ---- retention first ----
w "$SN/$F1"; rm "$SN/$F1"; : >"$S4/.incomplete"
DAY=2027-11-01 verify "$E" observability
has RT09 "" && untouched && unmanifested && ok "past delete_by, verify refuses with RT09 alone, before anything in the store or the manifest is looked at" || ko "RT09: $out"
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
  && ! grep -q "^CONTENT $CS/stage-4" <<<"$out" && ! grep -q "^CONTENT $SS" <<<"$o" \
  && ! grep -q "^CONTROL open $CR/replay/manifest.yml" <<<"$out" && ! grep -q "^CONTROL open $CR/replay/sre/manifest.yml" <<<"$o" \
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
has RM09 "$CS/sre is a symbolic link" && unlisted && ! grep -q "^LIST $CS/sre" <<<"$out" && ok "combined: STORE/sre a symbolic link refuses (RM09) before anything in it is listed or opened" || ko "combined: sre link: $out"
only RM09
rm "$CS/sre"; mv "$T/sre-away" "$CS/sre"; cpristine
SWAP="$CS/sre|$CS/sre" verify "$C" sre
has RM09 "$CS/sre changed while it was checked" && unlisted && unmanifested \
  && ok "combined: STORE/sre swapped between its check and its opening in the publication check refuses (RM09)" || ko "combined: sre swap: $out"
only RM09
cpristine
# The manifest's path in an RM07 message is the type's, however far the folders above it go.
mkdir -p "$T/bare"
run python3 - "$kit/tools" "$CS" "$T/bare" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import replay
for r in replay.publication_refusals(sys.argv[2], sys.argv[3], "sre", {}):
    print(r)
PY
grep -qF "RM07 $CS/sre/stage-4 is there and $T/bare/replay/sre/manifest.yml is not" <<<"$out" \
  && ok "with replay/ absent, the RM07 message names ROOT/replay/sre/manifest.yml for SRE" || ko "RM07 path: $out"
rm -rf "$T/bare"
# STORE/sre a link to a folder without the stage-4 folder: never listed through the link for leftovers.
mkdir "$T/sre-elsewhere"; cp "$AI" "$T/sre-elsewhere/"; chmod -R u+w "$CS/sre"; rm -rf "$CS/sre"; ln -s "$T/sre-elsewhere" "$CS/sre"
verify "$C" sre
has RM09 "$CS/sre is a symbolic link" && ! grep -q "^LIST $CS/sre" <<<"$out" \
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
def snap_f(m, fid):
    return next(f for f in m["snapshot"]["files"] if f.get("id") == fid)
def lo_f(m, fid):
    return next(f for f in m["reference_findings"]["left_out"] if f["id"] == fid)
def ref_f(m, fid):
    return next(f for f in m["reference_findings"]["files"] if f["id"] == fid)
def row(m, fid):
    return next(r for r in m["input"]["attribution"]["rows"] if r["id"] == fid)
def unresolve(m, fid):
    """fid's row made unresolved, consistently: the finding unattributed at the input, left out so."""
    row(m, fid)["type"] = "unresolved"
    for e in (snap_f(m, fid), lo_f(m, fid)):
        e["class"], e["attribution"]["type"] = "unattributed_finding", "unresolved"
    m["input"]["context"].remove(fid)
    m["input"]["unresolved"].append(fid)
def store_it(m, e, cls):
    """The left-out entry e stored at the reference as cls instead (a hash and the reference commit)."""
    m["reference_findings"]["left_out"].remove(e)
    m["reference_findings"]["files"].append(dict(e, **{"class": cls, "supplied": False, "sha256": "0" * 64,
                                                       "commit": m["reference"]["commit"]}))
def single_reference(m):
    """The input combined, the reference of one type, as snapshot writes it: each new finding single,
    none unattributed stored, no other type's left out; the input's findings keep their identity."""
    m["combined"]["reference"] = False
    ref = m["reference_findings"]
    ref["files"] = [f for f in ref["files"] if f["class"] == "reference_finding"]
    for f in ref["files"]:
        f["provenance"] = "single"
    ref["left_out"] = [f for f in ref["left_out"] if f["class"] != "other_type"]
VALID = [
    ("a mixed boundary: the input combined, the reference of one type", "single_reference(m)"),
    ("F-002 attributed unresolved (the base of the unresolved cases)", 'unresolve(m, "F-002")'),
]
CASES = [
    ("the combined flags set false", ["RM06"], False, 'm["combined"] = {"input": False, "reference": False}',
     'input\\.supplied_by\\ is\\ provenance,\\ but\\ the\\ input\\ is\\ of\\ one\\ type'),
    ("a combined input supplied by declaration", ["RM06"], False, 'inp["supplied_by"] = "declaration"',
     'input\\.supplied_by\\ is\\ declaration,\\ but\\ the\\ input\\ is\\ combined'),
    ("a combined input finding with provenance single", ["RM06"], False, 'finding["provenance"] = "single"',
     'provenance\\ single\\ at\\ a\\ combined\\ input:\\ sre,\\ observability\\ or\\ unattributed'),
    ("an entry's attribution that is not its row's type", ["RM06"], False,
     'f1 = next(f for f in sn if f.get("id") == "F-001")\nf1["attribution"] = {"record": "input", "type": "sre"}',
     "are\\ not\\ its\\ row's\\ in\\ the\\ input\\ attribution"),
    ("an attribution of another record", ["RM06"], True,
     'f1 = next(f for f in sn if f.get("id") == "F-001")\nf1["attribution"] = {"record": "reference", "type": "observability"}',
     'record\\ input,\\ type\\ one\\ of'),
    ("the input attribution naming the observability record", ["RM05"], False, 'inp["attribution"]["file"] = "attribution-input.yml"',
     "input\\ attribution\\ file\\ is\\ 'attribution\\-input\\.yml'"),
    ("an input attribution row with an abbreviated commit", ["RM06"], True,
     'r = inp["attribution"]["rows"][0]\nr["creation_commit"] = r["creation_commit"][:12]',
     'row\\ 1\\ \\(F\\-001\\):\\ creation_commit\\ is\\ not\\ a\\ full\\ commit\\ id'),
    ("two input attribution rows for one finding", ["RM06"], False, 'inp["attribution"]["rows"].append(dict(inp["attribution"]["rows"][0]))',
     'input\\ attribution\\ gives\\ F\\-001\\ more\\ than\\ one\\ row'),
    ("an input attribution row with a field it does not have", ["RM06"], True, 'inp["attribution"]["rows"][0]["note"] = "x"',
     "'note'\\ is\\ not\\ a\\ field\\ of\\ a\\ row"),
    ("context that is not the context_finding ids", ["RM06"], False, 'inp["context"] = inp["context"][1:]',
     "is\\ not\\ the\\ snapshot's\\ context_finding\\ ids"),
    ("a left-out finding id that is not F-NNN", ["RM06"], True,
     'lo = m["reference_findings"]["left_out"][2]\nlo["id"] = "X-003"\nlo["path"] = "assessment/findings/X-003.md"',
     'is\\ not\\ a\\ finding\\ id\\ F\\-NNN'),
    ("a left-out finding whose id is not its file's name", ["RM06"], False, 'm["reference_findings"]["left_out"][2]["id"] = "F-098"',
     "is\\ not\\ the\\ file's\\ name"),
    ("a provenance the form does not have", ["RM06"], True, 'm["reference_findings"]["left_out"][2]["provenance"] = "both"',
     'is\\ not\\ one\\ of\\ single,\\ observability,\\ sre,\\ unattributed'),
    ("an entry attribution with a field it does not have", ["RM06"], True,
     'f1 = next(f for f in sn if f.get("id") == "F-001")\nf1["attribution"]["note"] = "x"',
     "attribution:\\ 'note'\\ is\\ not\\ one\\ of\\ its\\ fields"),
    ("an input attribution sha256 in uppercase", ["RM06"], True, 'inp["attribution"]["sha256"] = inp["attribution"]["sha256"].upper()',
     'input\\ attribution:\\ sha256\\ is\\ not\\ a\\ 64\\-character\\ lowercase\\ hex\\ hash'),
    ("input attribution rows a mapping", ["RM06"], True, 'inp["attribution"]["rows"] = {}',
     'input\\ attribution:\\ rows\\ is\\ not\\ a\\ list'),
    ("a wrong input attribution file and an unrelated RM06 defect", ["RM05"], True,
     'inp["attribution"]["file"] = "attribution-input.yml"\nm["stage"] = "4"',
     "input\\ attribution\\ file\\ is\\ 'attribution\\-input\\.yml'"),
    ("a context finding whose creation commit differs at the reference", ["RM06"], False,
     'lo_f(m, "F-003")["creation_commit"] = m["reference"]["commit"]',
     "creation_commit [0-9a-f]{40} is not the input's"),
    ("a context finding whose provenance differs at the reference", ["RM06"], False, 'lo_f(m, "F-003")["provenance"] = "sre"',
     'provenance\\ sre\\ is\\ not\\ the\\ input'),
    ("an attributed finding whose attribution differs at the reference", ["RM06"], False,
     'lo_f(m, "F-001")["attribution"] = {"record": "input", "type": "sre"}',
     "its\\ attribution\\ is\\ not\\ the\\ input's"),
    ("an attributed finding whose attribution is dropped at the reference", ["RM06"], False, 'del lo_f(m, "F-001")["attribution"]',
     'its\\ attribution\\ is\\ not\\ the\\ input'),
    ("a context finding of the input stored at the reference", ["RM06"], False,
     'store_it(m, lo_f(m, "F-003"), "reference_finding")',
     'F\\-003\\ is\\ a\\ context_finding\\ at\\ the\\ input'),
    ("an unresolved finding of the input stored as a new unattributed finding", ["RM06"], False,
     'unresolve(m, "F-002")\nstore_it(m, lo_f(m, "F-002"), "unattributed_finding")',
     'F\\-002\\ is\\ a\\ unattributed_finding\\ at\\ the\\ input'),
    ("a context finding left out at the reference that is not at the input", ["RM06"], False,
     'm["reference_findings"]["left_out"].append(dict(lo_f(m, "F-003"), id="F-097", path="assessment/findings/F-097.md"))',
     'F\\-097\\ is\\ left\\ out\\ as\\ a\\ context_finding,\\ which\\ only\\ a\\ finding\\ at\\ the\\ input\\ is,\\ and\\ F\\-097\\ is\\ not\\ one'),
    ("an attribution row for a finding not at the input (orphan)", ["RM06"], False,
     'inp["attribution"]["rows"].append(dict(row(m, "F-001"), id="F-099"))',
     'input\\ attribution\\ gives\\ F\\-099\\ a\\ row,\\ but\\ F\\-099\\ is\\ not\\ a\\ finding\\ at\\ the\\ input'),
    ("an attribution row for a finding the history settles", ["RM06"], False,
     'inp["attribution"]["rows"].append(dict(row(m, "F-001"), id="F-003", creation_commit=snap_f(m, "F-003")["creation_commit"]))',
     'input\\ attribution\\ gives\\ F\\-003\\ a\\ row,\\ but\\ its\\ provenance\\ at\\ the\\ input\\ is\\ observability:\\ the\\ history\\ settles\\ it,\\ so\\ it\\ takes\\ no\\ row'),
    ("an unattributed finding of the input without its row", ["RM06"], False, 'inp["attribution"]["rows"].remove(row(m, "F-002"))',
     'F\\-002\\ is\\ unattributed\\ at\\ the\\ input\\ and\\ the\\ input\\ attribution\\ has\\ no\\ row\\ for\\ it'),
    ("a row whose creation commit is not its finding's", ["RM06"], False, 'row(m, "F-001")["creation_commit"] = m["reference"]["commit"]',
     'its\\ creation\\ commit\\ and\\ attribution\\ type\\ are\\ not\\ its\\ row'),
    ("an effective attribution (sre, the row and both entries) that contradicts the class context_finding", ["RM06"], False,
     'row(m, "F-001")["type"] = "sre"\nsnap_f(m, "F-001")["attribution"]["type"] = "sre"\nlo_f(m, "F-001")["attribution"]["type"] = "sre"',
     'class\\ context_finding,\\ but\\ its\\ attribution'),
    ("an unattributed finding without its attribution, at both boundaries", ["RM06"], False,
     'del snap_f(m, "F-001")["attribution"]\ndel lo_f(m, "F-001")["attribution"]',
     'provenance\\ unattributed\\ and\\ no\\ attribution:\\ a\\ finding\\ the\\ history\\ leaves\\ unattributed\\ has\\ its\\ row'),
    ("a finding the history settles with an attribution, at both boundaries", ["RM06"], False,
     'snap_f(m, "F-003")["attribution"] = {"record": "input", "type": "observability"}\nlo_f(m, "F-003")["attribution"] = {"record": "input", "type": "observability"}',
     'provenance\\ observability\\ and\\ an\\ attribution:\\ only\\ a\\ finding\\ the\\ history\\ leaves\\ unattributed\\ has\\ one'),
    ("a finding new at the reference with an attribution", ["RM06"], False,
     'ref_f(m, "F-010")["attribution"] = {"record": "input", "type": "sre"}',
     'F\\-010\\ is\\ new\\ at\\ the\\ reference\\ and\\ has\\ an\\ attribution:\\ only\\ the\\ input\\ attribution\\ gives\\ one,\\ to\\ a\\ finding\\ at\\ the\\ input'),
    ("a finding new at a combined reference with provenance single", ["RM06"], False, 'ref_f(m, "F-010")["provenance"] = "single"',
     'F\\-010\\ is\\ new\\ at\\ the\\ reference,\\ which\\ is\\ combined'),
    ("the reference made of one type alone (combined.reference false)", ["RM06"], False, 'm["combined"]["reference"] = False',
     'F\\-010\\ is\\ new\\ at\\ the\\ reference,\\ which\\ is\\ of\\ one\\ type'),
    ("the input made of one type alone (combined.input false)", ["RM06"], False, 'm["combined"]["input"] = False',
     'input\\.supplied_by\\ is\\ provenance,\\ but\\ the\\ input\\ is\\ of\\ one\\ type'),
    ("a mixed boundary, the reference of one type, a new finding left sre", ["RM06"], False,
     'single_reference(m)\nref_f(m, "F-010")["provenance"] = "sre"',
     'F\\-010\\ is\\ new\\ at\\ the\\ reference,\\ which\\ is\\ of\\ one\\ type'),
    ("a mixed boundary, the reference of one type, an unattributed finding stored", ["RM06"], False,
     'single_reference(m)\nref_f(m, "F-011").update({"class": "unattributed_finding", "provenance": "unattributed"})',
     'F\\-011\\ is\\ new\\ at\\ the\\ reference,\\ which\\ is\\ of\\ one\\ type'),
]
PY
python3 "$T/battery.py" "$kit" "$T/drive.py" "$C" sre "$CSM" "$CS" "$T/cases-sre.py" || fail=1
cpristine

exit $fail
