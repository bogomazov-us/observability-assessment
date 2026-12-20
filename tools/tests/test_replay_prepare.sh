#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/replay.py prepare --arm (story 3.1 of planning/replay), on the observability, SRE
# and combined engagements of stories 5.4 and 5.5 (fixtures/replay), each snapshotted and its
# eligibility sheet filled from the ground truth first. prepare runs its phases in order and stops
# at the first that refuses: the run ledger (RL01 to RL05: read whole, continuing HEAD, every run
# registered in the inventory and prepared under the manifest's freeze), the kit at --kit-commit
# (RL06), the eligibility gate of story 2.4 (frozen, or the first freeze), the run id, the
# workspace registered (register_workspace(), story 1.2a) before anything is made, then made by
# handle and verified (RL08 to RL10), then the run appended to the type's ledger (RL07, RL11). A
# failure before publication undoes what was made. A ledger that may hold the run keeps its
# workspace. The registration stays, so purge-check lists the path. A driver
# injects failures and interruptions (below). No network.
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
# The driver: replay.main() on a fixed day (argv[2]). Each variable injects one event:
#   CRASH_AT=FUNCTION[:N]  the process ends at once (os._exit(3), as a crash: no undo runs) at the
#                          Nth call of replay.FUNCTION (default the first), before it runs
#   STOP_AT=FUNCTION[:N]   KeyboardInterrupt there instead: an interruption the command handles
#   TAMPER_STORE=PATH      just before the first stored_file() read, a byte is appended to PATH
#   DROP_QUESTIONS=1       remove a working copy once the instructions have been written
#   SWAP_LATE=PATH         replace a kit file when ledger validation starts
#   LEDGER_EVENT=EVENT     interrupt or fail after the ledger's rename (or, on a first run, its
#                          link), fail the ledger directory flush, or (refuse) fail the rename
#                          itself, nothing renamed
#   TAMPER_COPY=GLOB       after write_at() writes a file whose full path matches, a byte is
#                          appended to it, so the copy read back differs from what was written
#   GIT_REMOTE=1           the workspace's .git/config is written with a remote
#   FAIL_RENDER=1          the 3.3a renderer raises ValueError
#   NO_REGISTER=1          register_workspace() returns the path and registers nothing
#   MAKE_FIRST=1           once register_workspace() returns, a folder is made at the workspace's path
#   DENY_LEDGER=1          the publication of a runs.yml fails (PublishError)
#   LEDGER_SWAP=PATH       just before the run is appended, the ledger's bytes become PATH's
#   WRONG_DEVICE=1         make_workspace() reads the registration with another device recorded
#   RELOCATE=PATH          at the 5th write_at(), the workspace being made is moved to PATH
#   READ_LOG=FILE          every file os.open() opens (not a folder) is logged to FILE, by its path
#   FAKE_FCHMOD=1          fchmod() of a file does nothing (a mode the umask narrowed stays)
#   DENY_DIRSYNC=1         flushing a folder under the runner fails (EIO)
#   DENY_NOTE=PART         the inventory write that records the preparation's PART (pending,
#                          settled, cleanups) fails (PublishError, nothing written)
#   MOVE_WS=SRC|DST        once the ledger's rename or link has happened, SRC is moved to DST
#                          (and, with MOVE_WS_REPLACE=1, an empty folder made at SRC)
#   SETTLE_EVENT=flush     the settlement's inventory is renamed in place, then flushing replay/
#                          fails (EIO): published, durability uncertain
#   NOTE_IO=PART           the inventory write recording PART (pending, settled, cleanups) takes
#                          effect (renamed in place), then reports an I/O error
#   UNREGISTER=FILE        just before make_workspace() runs (the pending record written), the
#                          inventory is saved to FILE and its registration of the workspace
#                          removed from it, by hand (not a whole inventory then); the inventory
#                          so edited is saved to FILE.edited
#   NOTE_STUCK=PART[:unreadable]  the inventory write recording PART fails: its rename is refused
#                          (nothing renamed) and its temporary file cannot be removed; with
#                          :unreadable, the inventory read again after that cannot be read (RI01)
#   MOVE_RUNNER=PATH       at the 5th write_at(), the runner folder is moved to PATH and an empty
#                          folder made in its place
cat >"$T/drive.py" <<'PY'
import datetime, errno, fcntl, fnmatch, os, sys
sys.path.insert(0, sys.argv[1])
import replay
env = os.environ.get
def fdpath(fd):
    try:
        return os.readlink(f"/proc/self/fd/{fd}")
    except OSError:
        return os.fsdecode(fcntl.fcntl(fd, fcntl.F_GETPATH, bytes(1024)).rstrip(b"\0"))
def at_call(var, act):
    if not env(var):
        return
    name, _, n = env(var).partition(":")
    real, count = getattr(replay, name), [0]
    def f(*a, **k):
        count[0] += 1
        if count[0] == int(n or 1):
            act()
        return real(*a, **k)
    setattr(replay, name, f)
at_call("CRASH_AT", lambda: os._exit(3))
def stop():
    raise KeyboardInterrupt
at_call("STOP_AT", stop)
if env("TAMPER_STORE"):
    real_stored = replay.stored_file
    def o_stored(*a, **k):
        p = env("TAMPER_STORE")
        if os.path.exists(p) and not os.path.exists(p + ".tampered"):
            os.chmod(p, 0o644)
            open(p, "ab").write(b" ")
            open(p + ".tampered", "w").close()
        return real_stored(*a, **k)
    replay.stored_file = o_stored
real_write_at, writes = replay.write_at, [0]
def o_write_at(dir_fd, name, data, mode, made=None):
    full = os.path.join(fdpath(dir_fd), name)
    if env("GIT_REMOTE") and full.endswith("/.git/config"):
        data = data + b'[remote "origin"]\n\turl = /elsewhere\n'
    writes[0] += 1
    if env("MOVE_RUNNER") and writes[0] == 5:
        os.rename(os.environ["RUNNER"], env("MOVE_RUNNER"))
        os.mkdir(os.environ["RUNNER"])
    if env("RELOCATE") and writes[0] == 5:
        top = full
        while os.path.dirname(top) != os.environ["RUNNER"]:
            top = os.path.dirname(top)
        os.rename(top, env("RELOCATE"))
    got = real_write_at(dir_fd, name, data, mode, made)
    if env("DROP_QUESTIONS") and name == "CLAUDE.md":
        os.unlink("assessment/owner-questions.md", dir_fd=dir_fd)
    if env("TAMPER_COPY") and fnmatch.fnmatchcase(full, env("TAMPER_COPY")):
        os.chmod(full, 0o644)
        open(full, "ab").write(b" ")
    return got
replay.write_at = o_write_at
if env("FAIL_RENDER"):
    import replay_instructions
    def no_render(*a, **k):
        raise ValueError("injected: the template cannot be rendered")
    replay_instructions.render = no_render
    sys.modules.setdefault("replay", replay)
if env("DENY_NOTE"):
    import inspect
    real_wi = replay.write_inventory
    def o_wi(*a, **k):
        for f in inspect.stack():
            part = {"record_cleanup": "cleanups"}.get(f.function, f.frame.f_locals.get("part")
                                                     if f.function == "preparation_note" else None)
            if part == env("DENY_NOTE"):
                raise replay.PublishError("injected: the inventory cannot be written", [])
        return real_wi(*a, **k)
    replay.write_inventory = o_wi
if env("UNREGISTER"):
    import shutil, yaml
    real_mw = replay.make_workspace
    def o_mw(retention, m, seen, path, *a, **k):
        inv = os.path.join(retention.root, "replay", "inventory.yml")
        shutil.copyfile(inv, env("UNREGISTER"))
        doc = yaml.safe_load(open(inv))
        doc["workspaces"] = [w for w in doc["workspaces"] if w["path"] != path]
        open(inv, "w").write(yaml.safe_dump(doc, sort_keys=False))
        shutil.copyfile(inv, env("UNREGISTER") + ".edited")
        return real_mw(retention, m, seen, path, *a, **k)
    replay.make_workspace = o_mw
real_register = replay.register_workspace
def o_register(retention, assessment, run, path, held, seen, *a, **k):
    if env("NO_REGISTER"):
        return os.path.realpath(path), []
    got = real_register(retention, assessment, run, path, held, seen, *a, **k)
    if env("MAKE_FIRST") and got[0]:
        os.mkdir(got[0])
        open(os.path.join(got[0], "foreign"), "w").write("not the replay's\n")
    return got
replay.register_workspace = o_register
if env("LEDGER_SWAP"):
    real_pl = replay.publish_ledger
    def o_pl(retention, *a, **k):
        open(os.path.join(retention.root, "replay", "runs.yml"), "wb").write(open(env("LEDGER_SWAP"), "rb").read())
        return real_pl(retention, *a, **k)
    replay.publish_ledger = o_pl
if env("WRONG_DEVICE"):
    import inspect
    real_ri = replay.read_inventory
    def o_ri(*a, **k):
        got = real_ri(*a, **k)
        if inspect.stack()[1].function == "make_workspace" and got[0]:
            for w in got[0]["workspaces"]:
                w["device"] += 1
        return got
    replay.read_inventory = o_ri
if env("SWAP_LATE"):
    real_pl = replay.publish_ledger
    def late(*a, **k):
        path = env("SWAP_LATE")
        os.chmod(os.path.dirname(path), 0o755)
        os.rename(path, path + ".saved")
        open(path, "w").write("replacement")
        return real_pl(*a, **k)
    replay.publish_ledger = late
if env("MOVE_WS"):
    src, _, dst = env("MOVE_WS").partition("|")
    def mover(real):
        def f(a, b, **kw):
            got = real(a, b, **kw)
            if b == "runs.yml" and os.path.exists(src):
                os.rename(src, dst)
                if env("MOVE_WS_REPLACE"):
                    os.mkdir(src)
            return got
        return f
    os.rename, os.link = mover(os.rename), mover(os.link)
if env("NOTE_IO"):
    import inspect
    real_rename3 = os.rename
    def n_rename(a, b, **kw):
        got = real_rename3(a, b, **kw)
        if b == "inventory.yml" and any(f.function == "preparation_note" and f.frame.f_locals.get("part") == env("NOTE_IO")
                                        for f in inspect.stack()):
            raise OSError(5, "injected: I/O error after the rename")
        return got
    os.rename = n_rename
if env("NOTE_STUCK"):
    import inspect
    stuck_part, _, stuck_how = env("NOTE_STUCK").partition(":")
    real_rename4, real_unlink4, real_ri4, stuck = os.rename, os.unlink, replay.read_inventory, [False]
    def in_part():
        return any(f.function == "preparation_note" and f.frame.f_locals.get("part") == stuck_part for f in inspect.stack())
    def st_rename(a, b, **kw):
        if b == "inventory.yml" and in_part():
            stuck[0] = True
            raise OSError(5, "injected: the inventory rename is refused, nothing renamed")
        return real_rename4(a, b, **kw)
    def st_unlink(name, **kw):
        if stuck[0] and os.fsdecode(name).startswith(".inventory.yml."):
            raise PermissionError(1, "injected: the temporary file cannot be removed")
        return real_unlink4(name, **kw)
    def st_ri(*a, **k):
        if stuck[0] and stuck_how == "unreadable" and in_part():
            return None, None, [("RI01", "injected: the inventory cannot be read again")]
        return real_ri4(*a, **k)
    os.rename, os.unlink, replay.read_inventory = st_rename, st_unlink, st_ri
if env("SETTLE_EVENT") == "flush":
    import inspect, stat as _st
    real_rename2, real_fsync2, armed = os.rename, os.fsync, [False]
    def s_rename(a, b, **kw):
        got = real_rename2(a, b, **kw)
        if b == "inventory.yml" and any(f.function == "settle_preparation" for f in inspect.stack()):
            armed[0] = True
        return got
    def s_fsync(fd):
        if armed[0] and _st.S_ISDIR(os.fstat(fd).st_mode):
            armed[0] = False
            raise OSError(5, "injected: replay/ cannot be flushed")
        return real_fsync2(fd)
    os.rename, os.fsync = s_rename, s_fsync
if env("LEDGER_EVENT"):
    real_rename, real_fsync, real_unlink = os.rename, os.fsync, os.unlink
    renamed = False
    def rename(a, b, **kw):
        global renamed
        if b == "runs.yml" and env("LEDGER_EVENT") == "refuse":
            raise OSError(5, "injected: the rename is refused, nothing renamed")
        got = real_rename(a, b, **kw)
        if b == "runs.yml":
            renamed = True
            if env("LEDGER_EVENT") == "interrupt":
                raise KeyboardInterrupt
            if env("LEDGER_EVENT") == "io":
                raise OSError(5, "I/O error after rename")
        return got
    real_link = os.link
    def link(a, b, **kw):  # the first run: the ledger published by a hard link
        global renamed
        got = real_link(a, b, **kw)
        if b == "runs.yml":
            renamed = True
            if env("LEDGER_EVENT") == "interrupt":
                raise KeyboardInterrupt
            if env("LEDGER_EVENT") == "io":
                raise OSError(5, "I/O error after link")
        return got
    os.link = link
    def fsync(fd):
        if env("LEDGER_EVENT").startswith("partial") and "/.runs.yml." in fdpath(fd):
            raise KeyboardInterrupt
        if renamed and env("LEDGER_EVENT") == "flush":
            raise OSError("injected ledger directory flush failure")
        return real_fsync(fd)
    def unlink(name, **kw):
        if env("LEDGER_EVENT") == "partial-stuck" and name.startswith(".runs.yml."):
            raise PermissionError("temporary file is stuck")
        return real_unlink(name, **kw)
    os.rename, os.fsync, os.unlink = rename, fsync, unlink
if env("READ_LOG"):
    real_open = os.open
    def o_open(path, flags, *a, **k):
        fd = real_open(path, flags, *a, **k)
        if not flags & os.O_DIRECTORY:
            try:
                full = fdpath(fd)
            except OSError:
                full = str(path)
            with open(env("READ_LOG"), "a") as log:
                log.write(full + "\n")
        return fd
    os.open = o_open
if env("FAKE_FCHMOD"):
    import stat as _st
    real_fchmod = os.fchmod
    def o_fchmod(fd, mode):
        if not _st.S_ISDIR(os.fstat(fd).st_mode):
            return None
        return real_fchmod(fd, mode)
    os.fchmod = o_fchmod
if env("DENY_DIRSYNC"):
    import stat as _stat
    real_dsync = os.fsync
    def o_dsync(fd):
        if _stat.S_ISDIR(os.fstat(fd).st_mode) and fdpath(fd).startswith(os.environ["RUNNER"]):
            raise OSError(errno.EIO, "injected: a workspace folder cannot be flushed")
        return real_dsync(fd)
    os.fsync = o_dsync
if env("DENY_LEDGER"):
    real_publish = replay.publish_control
    def o_publish(root, name, *a, **k):
        if name == "runs.yml":
            raise replay.PublishError("Permission denied (injected)", [])
        return real_publish(root, name, *a, **k)
    replay.publish_control = o_publish
sys.exit(replay.main(sys.argv[3:], today=datetime.date.fromisoformat(sys.argv[2])))
PY
rp() { local day="${DAY:-2027-07-16}"; run python3 "$T/drive.py" "$kit/tools" "$day" "$@"; }
# prep REPO TYPE [ARGS...]: prepare for the type
prep() { local repo="$1" type="$2"; shift 2; rp prepare --repo "$repo" --assessment "$type" "$@"; }
# only RULE...: the refusals in $out name exactly these rules
only() {
  local got want
  got="$({ grep -oE ': R[A-Z][0-9]{2} ' <<<"$out" || true; } | tr -d ': ' | sort -u | tr '\n' ' ')"
  want="$(printf '%s\n' "$@" | sort -u | tr '\n' ' ')"
  local id="$LAST/only"
  [ "$got" = "$want" ] && ok "$id" "  and no other reason" || ko "$id" "  reasons $got, expected $want: $out"
}
# has RULE TEXT: exit 1 and a line holding `: RULE ` and TEXT
has() { [ $code -eq 1 ] && grep -F ": $1 " <<<"$out" | grep -qF -- "$2"; }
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
snapshot() {
  local repo="$1" type="$2" a="$3" b="$4"; shift 4
  DAY=2027-07-15 rp snapshot --repo "$repo" --assessment "$type" --input-commit "$a" --reference-commit "$b" \
    --reason-input "the last commit before stage 4 began drafting" --reason-reference "the confirmation that closed that run" "$@"
}
# fill SHEET TRUTH: the sheet as a person fills it from the ground truth (story 2.4's tests)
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
open(path, "w").write(yaml.safe_dump(doc, sort_keys=False, allow_unicode=True))
PY
fill() { python3 "$T/fill.py" "$@"; }
# schema_ok FILE SCHEMA: FILE validates (skipped without jsonschema, unless KIT_REQUIRE_SCHEMA_TOOLS)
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
# A kit repository of its own: K1 a kit commit (a version, an executable, a nested folder), K2 one
# with a symbolic link, K3 one whose README states no version.
K="$T/kit"; mkdir -p "$K/tools/agent" "$K/docs"
git -C "$K" init -q -b main
printf '# A kit\n\n| Author | Version | Licence |\n|---|---|---|\n| someone | 9.1.0 | none |\n' >"$K/README.md"
mkdir -p "$K/sre/agent/reference" "$K/tools/agent/reference" "$K/templates"
cp "$kit/tools/agent/prompt.sh" "$kit"/tools/agent/stage-4-*.md "$K/tools/agent/"
cp -R "$kit/tools/agent/rules" "$K/tools/agent/"
cp "$kit"/sre/agent/stage-4-*.md "$K/sre/agent/"
for ref in sre/agent/reference/stage-4-reference.md tools/agent/reference/evidence-sources.md; do
  cp "$kit/$ref" "$K/$ref"
done
cp "$kit/templates/replay-instructions.md" "$K/templates/"
echo 'Arm fixture' >> "$K/templates/replay-instructions.md"
printf 'a page\n' >"$K/docs/page.md"
git -C "$K" add -A; git -C "$K" commit -qm "kit"; K1="$(git -C "$K" rev-parse HEAD)"
ln -s ../README.md "$K/docs/link.md"; git -C "$K" add -A; git -C "$K" commit -qm "link"; K2="$(git -C "$K" rev-parse HEAD)"
git -C "$K" rm -q docs/link.md; printf '# A kit with no version\n' >"$K/README.md"; git -C "$K" commit -qam "no version"
K3="$(git -C "$K" rev-parse HEAD)"
printf '# A kit\n\n| Author | Version | Licence |\n|---|---|---|\n| someone | 9.2.0 | none |\n' >"$K/README.md"
git -C "$K" commit -qam "another version"; K4="$(git -C "$K" rev-parse HEAD)"
echo 'Uncommitted change' >> "$K/templates/replay-instructions.md"
check_arm() {
  local w="$1" type="$2" ref
  local args=(4) prefix=""
  if [ "$type" = sre ]; then
    args=(--assessment sre 4); prefix=sre-
    for ref in sre/agent/reference/stage-4-reference.md tools/agent/reference/evidence-sources.md; do
      git -C "$K" show "$K1:$ref" | cmp - "$w/kit/$ref"
    done
  fi
  (cd "$w" && KIT_HARNESS=0.0.0+golden kit/tools/agent/prompt.sh "${args[@]}") > "$T/inside"
  KIT_HARNESS=0.0.0+golden "$kit/tools/agent/prompt.sh" "${args[@]}" > "$T/outside"
  cmp "$T/inside" "$T/outside"
  cmp "$T/inside" "$kit/tools/tests/fixtures/prompts/${prefix}stage-4.md"
}
mkdir "$T/runner"; R="$(cd "$T/runner" && pwd -P)"
export RUNNER="$R"
# arm ARM [ARGS...]: prepare --arm ARM with the kit at K1 and the runner R, for observability on E
arm() { local a="$1"; shift; prep "$E" observability --arm "$a" "--kit-commit=${KC:-$K1}" --runner "$R" --kit "$K" "$@"; }
# snap: the inventory's workspaces, the ledger, the runner's listing and the manifest, to see that
# nothing changed
snap() { cat "$E/replay/inventory.yml" "$E/replay/runs.yml" "$E/replay/manifest.yml" 2>/dev/null; ls -a "$R"; }
regs() { python3 -c 'import sys, yaml; print(" ".join(w["run"] for w in yaml.safe_load(open(sys.argv[1]))["workspaces"]))' "$1/replay/inventory.yml"; }
runs() { python3 -c 'import sys, yaml; d = yaml.safe_load(open(sys.argv[1])) if __import__("os").path.exists(sys.argv[1]) else None; print(" ".join(r["run"] for r in d["runs"]) if d else "")' "$1"; }
frozen_in() { python3 -c 'import sys, yaml; sys.exit(0 if "frozen" in yaml.safe_load(open(sys.argv[1])) else 1)' "$1"; }

# ---- the observability fixture ----
E="$T/eng"
run "$fx/build.sh" "$E"; [ $code -eq 0 ] || { ko P-000 "the fixture does not build: $out"; exit 1; }
mkdir -p "$E/replay" "$T/store"
ST="$(cd "$T/store" && pwd -P)"
record "$E" D-14 "$ST"
snapshot "$E" observability input reference --supplied F-001,F-002
[ $code -eq 0 ] || { ko P-000 "the observability snapshot is not written: $out"; exit 1; }
M="$E/replay/manifest.yml" L="$E/replay/runs.yml"
rp eligibility --repo "$E"; [ $code -eq 0 ] || { ko P-000 "eligibility: $out"; exit 1; }
cp "$M" "$T/m-unfrozen"

before="$(snap)"
: >"$T/reads"; READ_LOG="$T/reads" arm baseline
has RM15 "eligibility is not filled" && [ "$before" = "$(snap)" ] && [ ! -e "$L" ] \
  && ok P-001 "prepare --arm before the sheet is filled refuses in the eligibility gate (RM15): nothing registered, made or appended" || ko P-001 "gate: $out"
only RM15
# payload: what prepare opened of the snapshot, the reference, the reference evidence index (D14)
# and the input attribution record
payload() { grep -E "^$1/(sre/)?(stage-4/(snapshot|reference)/|stage-4/reference-evidence\.yml$|attribution-input\.yml$)" "$2" || true; }
grep -qx "$ST/stage-4/eligibility.yml" "$T/reads" && [ -z "$(payload "$ST" "$T/reads")" ] \
  && ok P-073 "the eligibility gate refuses before any client payload is read: the sheet is opened, and no file of the snapshot, the reference or the reference evidence index (verify_store_metadata() first, verify_payload() after the gate)" \
  || ko P-073 "payload read before the gate: $(payload "$ST" "$T/reads" | head -3)"
: >"$T/reads"; DAY=2027-11-01 READ_LOG="$T/reads" arm baseline
has RT09 "after delete_by" && [ -s "$T/reads" ] && ! grep -q "^$ST/" "$T/reads" \
  && ok P-074 "a retention refusal (RT09) opens no file of the store" || ko P-074 "retention: $(grep "^$ST/" "$T/reads" | head -3): $out"
fill "$ST/stage-4/eligibility.yml" "$fx/reference.yml"

arm baseline
W="$R/observability-baseline-1"
[ $code -eq 0 ] && frozen_in "$M" && grep -qF "run baseline-1 prepared (observability, arm baseline): workspace $W" <<<"$out" \
  && ok P-002 "the first prepare --arm freezes the sheet, then makes the workspace TYPE-RUN in the runner: baseline-1" || ko P-002 "first prepare: $out"
python3 - "$kit/tools" "$E" "$W" "$ST" "$K" "$K1" <<'PY' && ok P-003 "the workspace: every snapshot file at the engagement's path, each the manifest's bytes; read-only (0444) but the working copies (0644): the state, owner-questions.md, the findings; the state with stage 4 in draft and the replay block only, every other byte kept; nothing of the reference; CLAUDE.md the 3.3a renderer's, read-only; the kit at K1, its files read-only (0555 when executable) and its folders 0555; a git repository of its own with no remote" || ko P-003 "workspace contents"
import hashlib, os, stat, subprocess, sys, yaml
sys.path.insert(0, sys.argv[1])
import replay, replay_instructions
repo, w, store, kitrepo, k1 = sys.argv[2:7]
m = yaml.safe_load(open(f"{repo}/replay/manifest.yml"))
mode = lambda p: stat.S_IMODE(os.lstat(p).st_mode)  # noqa: E731
writable = {"assessment/engagement-state.yml", "assessment/owner-questions.md", "assessment/findings/F-001.md",
            "assessment/findings/F-002.md"}
listed = set()
for e in m["snapshot"]["files"]:
    p = os.path.join(w, e["path"])
    listed.add(e["path"])
    data = open(p, "rb").read()
    if e["class"] == "state":
        src = open(os.path.join(store, "stage-4/snapshot", e["path"]), "rb").read().decode()
        new = data.decode()
        assert new.endswith("replay:\n  arm: baseline\n  run: baseline-1\n"), new[-80:]
        body = new[:-len("replay:\n  arm: baseline\n  run: baseline-1\n")]
        a, b = src.splitlines(), body.splitlines()
        diff = [(x, y) for x, y in zip(a, b) if x != y]
        assert len(a) == len(b) and len(diff) == 1 and diff[0][1] == diff[0][0].replace("not_started", "draft"), diff
        got, want = yaml.safe_load(new), yaml.safe_load(src)
        want["replay"] = {"arm": "baseline", "run": "baseline-1"}
        next(s for s in want["stages"] if s["number"] == 4)["status"] = "draft"
        assert got == want
    else:
        assert hashlib.sha256(data).hexdigest() == e["sha256"], e["path"]
    assert mode(p) == (0o644 if e["path"] in writable else 0o444), (e["path"], oct(mode(p)))
assert {e["path"] for e in m["snapshot"]["files"] if e["path"] in writable} == writable
everything = set()
for top, dirs, files in os.walk(w):
    dirs[:] = [d for d in dirs if not (top == w and d in (".git", "kit"))]
    everything |= {os.path.relpath(os.path.join(top, f), w) for f in files}
assert everything == listed | {"CLAUDE.md"}, everything ^ (listed | {"CLAUDE.md"})
assert not any("F-003" in x for x in everything)
assert open(f"{w}/CLAUDE.md").read() == replay_instructions.render("observability", "assessment/engagement-state.yml") + "Arm fixture\n"
assert mode(f"{w}/CLAUDE.md") == 0o444
tree = subprocess.run(["git", "-C", kitrepo, "ls-tree", "-r", "--full-tree", k1], capture_output=True, text=True, check=True).stdout
want = {line.split("\t")[1]: line.split()[0] for line in tree.splitlines()}
got = set()
for top, dirs, files in os.walk(f"{w}/kit"):
    assert mode(top) == 0o555, top
    got |= {os.path.relpath(os.path.join(top, f), f"{w}/kit") for f in files}
assert got == set(want), got
for p, md in want.items():
    blob = subprocess.run(["git", "-C", kitrepo, "show", f"{k1}:{p}"], capture_output=True, check=True).stdout
    assert open(f"{w}/kit/{p}", "rb").read() == blob, p
    assert mode(f"{w}/kit/{p}") == (0o555 if md == "100755" else 0o444), (p, oct(mode(f"{w}/kit/{p}")))
top = subprocess.run(["git", "-C", w, "rev-parse", "--show-toplevel"], capture_output=True, text=True, check=True).stdout.strip()
assert os.path.realpath(top) == w, top
assert subprocess.run(["git", "-C", w, "remote"], capture_output=True, text=True, check=True).stdout == ""
PY
python3 - "$E" "$W" "$K1" "$(git -C "$K" rev-parse "$K1^{tree}")" "$M" <<'PY' && ok P-004 "the ledger replay/runs.yml: the run with its type, arm, kit version, commit and tree hash, workspace, leave, day, the freeze it runs under, outcome null and collection prepared; the inventory registers the same workspace" || ko P-004 "ledger: $(cat "$L")"
import sys, yaml
repo, w, k1, tree, mpath = sys.argv[1:6]
doc = yaml.safe_load(open(f"{repo}/replay/runs.yml"))
fz = yaml.safe_load(open(mpath))["frozen"]
assert doc["ledger"] == 1 and doc["assessment"] == "observability", doc
assert doc["runs"] == [{"run": "baseline-1", "assessment": "observability", "arm": "baseline", "kit_version": "9.1.0",
                        "kit_commit": k1, "kit_tree": tree, "workspace": w, "decision_ref": "D-14",
                        "prepared": "2027-07-16", "frozen": {"sheet": fz["sheet"]["sha256"], "attribution": None},
                        "outcome": None, "collection": "prepared"}], doc
inv = yaml.safe_load(open(f"{repo}/replay/inventory.yml"))
assert [(x["path"], x["assessment"], x["run"], x["decision_ref"], x["registered"]) for x in inv["workspaces"]] == \
    [(w, "observability", "baseline-1", "D-14", "2027-07-16")], inv["workspaces"]
PY
schema_ok "$L" replay-ledger.schema.yml && ok P-005 "  the ledger validates against schemas/replay-ledger.schema.yml" || ko P-005 "  schema"
rp purge-check --repo "$E"
grep -qF "$W: RP03 the observability workspace of baseline-1 is still there" <<<"$out" \
  && ok P-006 "purge-check lists the workspace prepare made (RP03)" || ko P-006 "purge-check: $out"

arm baseline; c1=$code
arm candidate; c2=$code
[ $c1 -eq 0 ] && [ $c2 -eq 0 ] && [ "$(runs "$L")" = "baseline-1 baseline-2 candidate-1" ] \
  && [ "$(regs "$E")" = "baseline-1 baseline-2 candidate-1" ] && [ -d "$R/observability-candidate-1/kit" ] \
  && ok P-007 "later prepares run under the freeze: baseline-2, then candidate-1; each id once in the ledger and the inventory" || ko P-007 "ids: $(runs "$L"): $out"
prep "$E" observability
[ $code -eq 0 ] && grep -qF "the sheet is the frozen one" <<<"$out" && [ "$(runs "$L")" = "baseline-1 baseline-2 candidate-1" ] \
  && ok P-008 "prepare without --arm checks the freeze and makes no run (story 2.4's check)" || ko P-008 "no arm: $out"
rp prepare --repo "$E" --arm baseline --runner "$R"
[ $code -eq 2 ] && grep -qF -- "--kit-commit" <<<"$out" && ok P-009 "--arm without --kit-commit is a usage error (exit 2)" || ko P-009 "usage: $out"
rp prepare --repo "$E" --runner "$R"
[ $code -eq 2 ] && grep -qF "go with --arm" <<<"$out" && ok P-010 "--runner without --arm is a usage error (exit 2)" || ko P-010 "usage: $out"
cp "$L" "$T/ledger-3"

# ---- the ledger, read whole before anything else (RL01 to RL05) ----
# ledger_case ID RULE TEXT PYTHON: the ledger changed by PYTHON (doc, its runs r), then prepare
# --arm refuses with RULE and TEXT; nothing registered, made or appended
cat >"$T/edit.py" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1])); r = doc["runs"]
exec(sys.argv[2])
open(sys.argv[1], "w").write(yaml.safe_dump(doc, sort_keys=False))
PY
ledger_case() {
  local id="$1" rule="$2" text="$3"
  cp "$T/ledger-3" "$L"; python3 "$T/edit.py" "$L" "$4"
  local b; b="$(snap)"
  arm baseline
  has "$rule" "$text" && [ "$b" = "$(snap)" ] && [ "$(grep -oE ': R[A-Z][0-9]{2} ' <<<"$out" | tr -d ': ' | sort -u)" = "$rule" ] \
    && ok "$id" "a ledger with $5 refuses prepare ($rule) and stops there: nothing registered, no later phase reached" || ko "$id" "$5: $out"
  only "$rule"
}
ledger_case P-011 RL02 "runs entry 2: collection is malformed: 'done'" 'r[1]["collection"] = "done"' "a status outside its set"
ledger_case P-012 RL02 "runs entry 1 has exactly the fields" 'del r[0]["kit_tree"]' "a field missing"
ledger_case P-013 RL03 "the run baseline-1 is listed twice: a run id is never reused" 'r.append(dict(r[0], workspace=r[0]["workspace"] + "x"))' "a run id given twice"
ledger_case P-014 RL03 "the run baseline-7 has no workspace registered in the inventory" 'r.append(dict(r[0], run="baseline-7", workspace=r[0]["workspace"] + "-7"))' "a run no workspace is registered for"
ledger_case P-015 RL03 "the run baseline-1 is not the workspace the inventory registered for it" 'r[0]["workspace"] = r[0]["workspace"] + "-elsewhere"' "a run whose workspace is not the one registered"
ledger_case P-016 RL03 "the ledger is the sre type's, and it is read for observability" 'doc["assessment"] = "sre"; [x.update(assessment="sre") for x in r]' "the other type's runs"
ledger_case P-017 RL03 "the run id candidate-1 is not of its arm, baseline" 'r[2]["arm"] = "baseline"' "a run id not of its arm"
ledger_case P-018 RL05 "the run baseline-2 was prepared under the freeze" 'r[1]["frozen"]["sheet"] = "0" * 64' "a run prepared under another freeze"
ledger_case P-076 RL12 "an arm's runs share one kit commit and tree" 'r[1]["kit_commit"] = "f" * 40' "two runs of one arm on different kit commits"
cp "$T/ledger-3" "$L"; cp "$M" "$T/m-frozen-16"
python3 - "$M" <<'PY'
import sys, yaml
m = yaml.safe_load(open(sys.argv[1])); m["frozen"]["date"] = "2027-07-17"
open(sys.argv[1], "w").write(yaml.safe_dump(m, sort_keys=False))
PY
b="$(snap)"
arm baseline
has RL05 "the run baseline-1 was prepared on 2027-07-16, before the freeze of 2027-07-17" && [ "$b" = "$(snap)" ] \
  && ok P-019 "a run prepared before the manifest's freeze refuses (RL05)" || ko P-019 "before the freeze: $out"
only RL05
cp "$T/m-frozen-16" "$M"
cp "$T/ledger-3" "$L"; printf 'runs: []\n' >>"$L"; b="$(snap)"
arm baseline
has RL01 "runs is given twice" && [ "$b" = "$(snap)" ] && ok P-020 "a ledger with a key given twice refuses (RL01)" || ko P-020 "dup key: $out"
only RL01
rm -f "$L"; mv "$T/ledger-3" "$T/ledger-elsewhere"; ln -s "$T/ledger-elsewhere" "$L"
arm baseline
has RL01 "is a symbolic link" && ok P-021 "a ledger that is a symbolic link refuses (RL01); it is never followed" || ko P-021 "link: $out"
only RL01
rm "$L"; mv "$T/ledger-elsewhere" "$T/ledger-3"; cp "$T/ledger-3" "$L"

# The gate of story 2.4, extended: a ledger with runs and a manifest with no freeze refuses before
# anything is frozen again.
cp "$M" "$T/m-frozen"; cp "$T/m-unfrozen" "$M"
prep "$E" observability
has RL05 "the ledger holds 3 run(s), and the manifest has no freeze" && ! frozen_in "$M" \
  && ok P-022 "a manifest restored from before the freeze, with runs in the ledger, refuses prepare (RL05): eligibility is never frozen again after a run" || ko P-022 "unfrozen: $out"
only RL05
b="$(snap)"
arm candidate
has RL05 "and the manifest has no freeze" && [ "$b" = "$(snap)" ] && ok P-023 "  and prepare --arm too, nothing registered" || ko P-023 "unfrozen arm: $out"
only RL05
cp "$T/m-frozen" "$M"

# The ledger continues the copy committed at HEAD: runs are only appended, their identity kept.
git -C "$E" add replay/runs.yml replay/inventory.yml; git -C "$E" commit -qm "the run ledger"
python3 "$T/edit.py" "$L" 'r[0]["collection"] = "running"'
arm baseline; c=$code
[ $c -eq 0 ] && [ "$(runs "$L")" = "baseline-1 baseline-2 candidate-1 baseline-3" ] \
  && ok P-024 "a status field changed since HEAD (collection running) continues the ledger: prepare appends baseline-3" || ko P-024 "status: $out"
cp "$L" "$T/ledger-4"
python3 "$T/edit.py" "$L" 'del r[1]'; b="$(snap)"
arm baseline
has RL04 "the run baseline-2 committed at HEAD is not the run at its place now" && [ "$b" = "$(snap)" ] \
  && ok P-025 "a run removed from the ledger since HEAD refuses (RL04), nothing registered" || ko P-025 "continuity: $out"
only RL04
cp "$T/ledger-4" "$L"; python3 "$T/edit.py" "$L" 'del r[2:]'; b="$(snap)"
arm baseline
has RL04 "the run candidate-1 committed at HEAD is not the run at its place now" && [ "$b" = "$(snap)" ] \
  && ok P-062 "a ledger cut short since HEAD (its last committed run gone) refuses (RL04), nothing registered" || ko P-062 "cut short: $out"
only RL04
cp "$T/ledger-4" "$L"; python3 "$T/edit.py" "$L" 'r[0]["kit_version"] = "9.9.9"'
arm baseline
has RL04 "the run baseline-1 committed at HEAD is not the run at its place now" && ok P-026 "a run's identity changed since HEAD refuses (RL04)" || ko P-026 "identity: $out"
only RL04
rm "$L"
arm baseline
has RL04 "HEAD holds the ledger and the working tree has none" && ok P-027 "a ledger missing while HEAD holds one refuses (RL04), never taken for empty" || ko P-027 "missing: $out"
only RL04
cp "$T/ledger-4" "$L"

# ---- the kit (RL06), before the gate and the registration ----
b="$(snap)"
KC=0123456789abcdef0123456789abcdef01234567 arm baseline
has RL06 "has no commit" && [ "$b" = "$(snap)" ] && ! grep -q Traceback <<<"$out" && ! grep -qF "eligibility" <<<"$out" && ok P-028 "a kit commit the kit repository does not have refuses (RL06)" || ko P-028 "unknown: $out"
only RL06
KC="$K2" arm baseline
has RL06 "holds a symbolic link, docs/link.md" && [ "$b" = "$(snap)" ] && ok P-029 "a kit commit with a symbolic link refuses (RL06): never followed or written" || ko P-029 "link: $out"
only RL06
KC="$K3" arm baseline
has RL06 "states no version" && [ "$b" = "$(snap)" ] && ok P-030 "a kit commit whose README states no version refuses (RL06)" || ko P-030 "version: $out"
only RL06
KC=--output=x arm baseline
has RL06 "names no commit" && ok P-031 "a kit commit that reads as an option refuses (RL06), never passed to git" || ko P-031 "option: $out"
only RL06

# ---- the other type's manifest ----
python3 - "$M" <<'PY'
import sys, yaml
m = yaml.safe_load(open(sys.argv[1])); m["assessment"] = "sre"
open(sys.argv[1] + ".other", "w").write(yaml.safe_dump(m, sort_keys=False))
PY
cp "$M" "$T/m-own"; cp "$M.other" "$M"; b="$(snap)"
arm baseline
has RM03 "the manifest's assessment is 'sre', not observability" && grep -qF ": RM04 " <<<"$out" && [ "$b" = "$(snap)" ] \
  && ok P-032 "an observability run is not prepared from an SRE manifest (RM03, RM04): nothing registered" || ko P-032 "other manifest: $out"
cp "$T/m-own" "$M"; rm -f "$M.other"

# ---- interruptions: before and after the registration, before the ledger ----
b="$(snap)"
CRASH_AT=register_workspace arm baseline
[ $code -eq 3 ] && [ "$b" = "$(snap)" ] && ok P-033 "interrupted before the registration: nothing registered, made or appended" || ko P-033 "crash before: $code $out"
CRASH_AT=stored_file:3 arm baseline
W5="$R/observability-baseline-5"
[ $code -eq 3 ] && [ "$(regs "$E")" = "baseline-1 baseline-2 candidate-1 baseline-3 baseline-4" ] && [ -f "$R/observability-baseline-4/assessment/exports/alerts-2027-03-07.yml" ] \
  && [ "$(runs "$L")" = "baseline-1 baseline-2 candidate-1 baseline-3" ] \
  && ok P-034 "interrupted after the registration, client data copied: the workspace is registered (baseline-4 took the id the crash before did not consume) and holds what was copied; the ledger has no entry" || ko P-034 "crash after: $code $(regs "$E"): $out"
rp purge-check --repo "$E"
grep -qF "$R/observability-baseline-4: RP03 the observability workspace of baseline-4 is still there" <<<"$out" \
  && ok P-035 "  purge-check lists the partial workspace (RP03)" || ko P-035 "  purge-check: $out"
CRASH_AT=publish_ledger arm baseline
[ $code -eq 3 ] && [ -f "$W5/CLAUDE.md" ] && [ -f "$W5/.git/HEAD" ] && [ "$(runs "$L")" = "baseline-1 baseline-2 candidate-1 baseline-3" ] \
  && ok P-036 "interrupted before the ledger's publication: the whole workspace (baseline-5) is there and registered, no ledger entry" || ko P-036 "crash before ledger: $code $out"
rp purge-check --repo "$E"
grep -qF "$W5: RP03 the observability workspace of baseline-5 is still there" <<<"$out" \
  && ok P-037 "  purge-check lists it (RP03)" || ko P-037 "  purge-check: $out"
STOP_AT=publish_ledger arm baseline
W6="$R/observability-baseline-6"
[ $code -ne 0 ] && [ ! -e "$W6" ] && grep -qF "baseline-6" <<<"$(regs "$E")" && [ "$(runs "$L")" = "baseline-1 baseline-2 candidate-1 baseline-3" ] \
  && ok P-038 "an interruption the command handles before the ledger: what it made is removed (baseline-6 gone), the registration stays, nothing appended" || ko P-038 "stop: $code $out"
rp purge-check --repo "$E"
grep -qF "workspace observability baseline-6: $W6 deleted" <<<"$out" && ! grep -qF "$W6: RP03" <<<"$out" \
  && ok P-039 "  purge-check finds it deleted" || ko P-039 "  purge-check: $out"
arm baseline
[ $code -eq 0 ] && [ "$(runs "$L")" = "baseline-1 baseline-2 candidate-1 baseline-3 baseline-7" ] \
  && ok P-040 "the next run is baseline-7: an id registered by a preparation that failed is never given again" || ko P-040 "next id: $(runs "$L"): $out"
chmod -R u+w "$R/observability-baseline-4" "$W5"; rm -rf "$R/observability-baseline-4" "$W5"

# ---- the workspace: verified on creation (RL08 to RL10), the ledger last (RL11) ----
# made_case ID RULE TEXT WHAT VAR=VALUE...: prepare --arm with the injection refuses with RULE and
# TEXT; the run's workspace is removed, its registration stays, and the ledger is unchanged
next_id() {
  python3 -c 'import sys, yaml; print(max(int(w["run"].split("-")[1]) for w in yaml.safe_load(open(sys.argv[1]))["workspaces"] if w["run"].startswith("baseline-")) + 1)' "$E/replay/inventory.yml"
}
made_case() {
  local id="$1" rule="$2" text="$3" what="$4"; shift 4
  local n b; b="$(runs "$L")"; n="$(next_id)"
  set +e; out="$(env "$@" python3 "$T/drive.py" "$kit/tools" 2027-07-16 prepare --repo "$E" --assessment observability \
    --arm baseline --kit-commit "$K1" --runner "$R" --kit "$K" 2>&1)"; code=$?; set -e
  has "$rule" "$text" && [ ! -e "$R/observability-baseline-$n" ] && grep -qw "baseline-$n" <<<"$(regs "$E")" \
    && [ "$b" = "$(runs "$L")" ] && grep -qF "what it had made is removed" <<<"$out" \
    && ok "$id" "$what ($rule): what was made is removed, the registration kept, nothing appended" || ko "$id" "$what: $out"
  only "$rule"
}
made_case P-041 RL08 "has the SHA-256" "a stored file changed after verify, before it is copied, refuses" \
  "TAMPER_STORE=$ST/stage-4/snapshot/assessment/scan.md"
chmod u+w "$ST/stage-4/snapshot/assessment/scan.md"; rm -f "$ST/stage-4/snapshot/assessment/scan.md.tampered"
python3 - "$ST/stage-4/snapshot/assessment/scan.md" <<'PY'
import sys
p = sys.argv[1]; d = open(p, "rb").read()
assert d.endswith(b" "); open(p, "wb").write(d[:-1])
PY
chmod 444 "$ST/stage-4/snapshot/assessment/scan.md"
made_case P-042 RL08 "the copy written has the SHA-256" "a working copy that is not the manifest's bytes when read back refuses" \
  "TAMPER_COPY=*/assessment/findings/F-001.md"
made_case P-043 RL09 "the copy written has the SHA-256" "the state's working copy not the transformed text when read back refuses" \
  "TAMPER_COPY=*/assessment/engagement-state.yml"
made_case P-044 RL10 "the instructions cannot be rendered" "the 3.3a renderer failing refuses" FAIL_RENDER=1
made_case P-045 RL10 "is not a git repository of its own with no remote" "a workspace repository with a remote refuses" GIT_REMOTE=1
made_case P-046 RL11 "the run cannot be appended to replay/runs.yml" "a ledger that cannot be written refuses" DENY_LEDGER=1
made_case P-047 RL10 "is not the folder the publication opened" "the runner folder moved while the workspace is made refuses" \
  "MOVE_RUNNER=$T/runner-moved"
rmdir "$R"; mv "$T/runner-moved" "$R"
n="$(next_id)"; b="$(runs "$L")"
NO_REGISTER=1 arm baseline
has RL10 "the preparation cannot be recorded as pending" && grep -qF "not the workspace registered" <<<"$out" && [ ! -e "$R/observability-baseline-$n" ] && [ "$b" = "$(runs "$L")" ] \
  && ok P-048 "a workspace the inventory does not register is never made (RL10): nothing at a path purge-check cannot list" || ko P-048 "unregistered: $out"
only RL10
n="$(next_id)"
MAKE_FIRST=1 arm baseline
has RL10 "$R/observability-baseline-$n is there already" && [ -f "$R/observability-baseline-$n/foreign" ] && [ "$b" = "$(runs "$L")" ] \
  && ok P-049 "something made at the path after the registration refuses (RL10), and is left as it is: never taken for the workspace" || ko P-049 "made first: $out"
only RL10
rm -rf "$R/observability-baseline-$n"
made_case P-060 RL10 "is not on the device the inventory recorded" "a runner folder not on the device the registration recorded refuses" \
  WRONG_DEVICE=1
# The ledger is checked again on the read the run is appended to: a run removed since HEAD (RL04),
# or a run that no longer holds with the freeze (RL05), found only then, refuses.
swap_case() {
  local id="$1" rule="$2" text="$3" what="$4" edit="$5"
  local n; n="$(next_id)"; cp "$L" "$T/ledger-before"; cp "$L" "$T/ledger-swap"; python3 "$T/edit.py" "$T/ledger-swap" "$edit"
  LEDGER_SWAP="$T/ledger-swap" arm baseline
  has "$rule" "$text" && grep -qF "$L: $rule " <<<"$out" && [ ! -e "$R/observability-baseline-$n" ] \
    && grep -qw "baseline-$n" <<<"$(regs "$E")" && cmp -s "$L" "$T/ledger-swap" \
    && ok "$id" "$what ($rule): nothing appended, the workspace removed, the registration kept" || ko "$id" "$what: $out"
  only "$rule"
  cp "$T/ledger-before" "$L"
}
swap_case P-059 RL04 "the run baseline-2 committed at HEAD is not the run at its place now" \
  "a run removed from the ledger after it was first read, found on the read the run is appended to," 'del r[1]'
swap_case P-061 RL05 "the ledger would not hold with the run appended" \
  "a run whose freeze changed after the ledger was first read, found on the whole ledger the run is appended to," \
  'r[-1]["frozen"]["sheet"] = "1" * 64'

# A run id already in the ledger, or registered for another workspace, is never appended (RL07):
# prepare's own assignment never gives one, so the guard is called directly.
python3 - "$kit/tools" "$E" "$L" <<'PY' && ok P-050 "the ledger's publication refuses a run id the ledger holds, or the inventory registers for another workspace (RL07)" || ko P-050 "reused id"
import datetime, sys, yaml
sys.path.insert(0, sys.argv[1])
import replay
retention = replay.require_retention(sys.argv[2], today=datetime.date(2027, 7, 16))
m, _, bad = replay.verify_store(retention, "observability")
assert not bad, bad
first = yaml.safe_load(open(sys.argv[3]))["runs"][0]
for entry, text in ((dict(first), "the run baseline-1 is in the ledger already: a run id is never reused"),
                    (dict(first, run="baseline-4", workspace=first["workspace"] + "-new"),
                     "the run baseline-4 is registered for another workspace")):
    try:
        replay.publish_ledger(retention, m, {}, "observability", entry)
    except replay.PrepareError as e:
        assert e.rule == "RL07" and text in str(e), (e.rule, str(e))
    else:
        raise AssertionError("appended")
PY

# The state's working copy (RL09): every other byte kept, or refused.
python3 - "$kit/tools" <<'PY' && ok P-051 "the state's working copy keeps every other byte, comments included, and refuses a state it cannot change with only the permitted changes (RL09's cases)" || ko P-051 "working_state"
import sys
sys.path.insert(0, sys.argv[1])
import replay
base = ("# a comment kept\nscope: {decision_ref: D-01}\nstages:\n  - number: 3\n    status: confirmed\n"
        "  - {number: 4, status: 'not_started'}  # flow style\n")
text, why = replay.working_state(base.encode(), "candidate", "candidate-2")
assert why is None and text == base.replace("'not_started'", "draft") + "replay:\n  arm: candidate\n  run: candidate-2\n", text
for data, want in ((base + "replay: {arm: x}\n", "has a replay block already"),
                   ("{stages: [{number: 4, status: draft}]}\n", "not a block mapping"),
                   (base.replace("'not_started'", "confirmed"), "stage 4 is confirmed in it"),
                   ("stages:\n  - number: 3\n    status: confirmed\n", "no single stage 4 with a status"),
                   (base + "  - number: 4\n    status: draft\n", "no single stage 4 with a status"),
                   ("stages: []\nstages: []\n", "not YAML"),
                   ("stages: [\n", "not YAML"),
                   (base + "...\nmore: 1\n", "not YAML"),
                   ("stages:\n  - number: 4\n    status: |\n      not_started\n  - number: 5\n    status: x\n",
                    "would not read as the input's state with only stage 4's status")):
    got, why = replay.working_state(data.encode(), "baseline", "baseline-1")
    assert got is None and want in why, (data, why)
PY

# ---- the SRE fixture ----
S="$T/sre"
run "$fx/build.sh" --engagement sre "$S"; [ $code -eq 0 ] || { ko P-052 "the SRE fixture does not build: $out"; exit 1; }
mkdir -p "$S/replay" "$T/store-sre"; SS="$(cd "$T/store-sre" && pwd -P)"
record "$S" D-11 "$SS" "assessments: [sre]"
snapshot "$S" sre input reference --supplied F-001,F-002
[ $code -eq 0 ] || { ko P-052 "the SRE snapshot is not written: $out"; exit 1; }
rp eligibility --repo "$S" --assessment sre; fill "$SS/sre/stage-4/eligibility.yml" "$fx/sre/reference.yml"
prep "$S" sre --arm baseline --kit-commit "$K1" --runner "$R" --kit "$K"
SW="$R/sre-baseline-1"
[ $code -eq 0 ] && [ -f "$S/replay/sre/runs.yml" ] && [ ! -e "$S/replay/runs.yml" ] && python3 - "$kit/tools" "$S" "$SW" <<'PY' \
  && ok P-052 "sre: the workspace keeps the SRE paths: the state in assessment/sre/ (stage 4 in draft, the replay block), the findings and owner-questions.md in assessment/, each writable; the SRE instructions; the run in replay/sre/runs.yml" || ko P-052 "sre: $out"
import os, stat, sys, yaml
sys.path.insert(0, sys.argv[1])
import replay_instructions
repo, w = sys.argv[2:4]
m = yaml.safe_load(open(f"{repo}/replay/sre/manifest.yml"))
assert m["state"] == "assessment/sre/engagement-state.yml"
st = yaml.safe_load(open(f"{w}/assessment/sre/engagement-state.yml"))
assert st["replay"] == {"arm": "baseline", "run": "baseline-1"} and st["assessment"] == "sre"
assert next(s for s in st["stages"] if s["number"] == 4)["status"] == "draft"
mode = lambda p: stat.S_IMODE(os.lstat(p).st_mode)  # noqa: E731
for e in m["snapshot"]["files"]:
    want = 0o644 if (e["class"] in ("state", "supplied_finding", "context_finding", "unattributed_finding")
                     or e["path"] == "assessment/owner-questions.md") else 0o444
    assert mode(f"{w}/{e['path']}") == want, e["path"]
assert os.path.isfile(f"{w}/assessment/findings/F-001.md") and os.path.isfile(f"{w}/assessment/owner-questions.md")
assert not os.path.exists(f"{w}/assessment/sre/findings")
assert open(f"{w}/CLAUDE.md").read() == replay_instructions.render("sre", "assessment/sre/engagement-state.yml") + "Arm fixture\n"
doc = yaml.safe_load(open(f"{repo}/replay/sre/runs.yml"))
assert doc["assessment"] == "sre" and [(r["run"], r["assessment"]) for r in doc["runs"]] == [("baseline-1", "sre")]
PY
schema_ok "$S/replay/sre/runs.yml" replay-ledger.schema.yml && ok P-053 "  the SRE ledger validates against the schema" || ko P-053 "  schema"
cp "$S/replay/sre/runs.yml" "$T/sre-ledger"; cp "$L" "$S/replay/sre/runs.yml"
prep "$S" sre --arm baseline --kit-commit "$K1" --runner "$R" --kit "$K"
has RL03 "the ledger is the observability type's, and it is read for sre" && [ ! -e "$R/sre-baseline-2" ] \
  && ok P-054 "sre: the observability ledger at the SRE ledger's path refuses (RL03)" || ko P-054 "sre: other ledger: $out"
cp "$T/sre-ledger" "$S/replay/sre/runs.yml"

# ---- the combined engagement: the SRE run, the context findings writable in findings/ ----
C="$T/combined"
run "$fx/build.sh" --engagement combined "$C"; [ $code -eq 0 ] || { ko P-055 "the combined fixture does not build: $out"; exit 1; }
mkdir -p "$C/replay" "$T/store-combined/sre"; CS="$(cd "$T/store-combined" && pwd -P)"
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
snapshot "$C" observability input reference --supplied F-001,F-002; c1=$code
snapshot "$C" sre sre-input sre-reference; c2=$code
[ $c1 -eq 0 ] && [ $c2 -eq 0 ] || { ko P-055 "combined: the snapshots are not written: $out"; exit 1; }
rp eligibility --repo "$C" --assessment sre
python3 - "$CS/sre/stage-4/eligibility.yml" "$fx/combined/reference.yml" "$CS/sre/stage-4/attribution.yml" "$fx/combined/attribution.yml" <<'PY'
import sys, yaml
path, truth = sys.argv[1], yaml.safe_load(open(sys.argv[2]))["findings"]
doc = yaml.safe_load(open(path))
rows = [r for r in doc["findings"] if r["id"] in truth and truth[r["id"]].get("class", "reference_finding")
        in ("reference_finding", "supplied_finding")]
for r in rows:
    r["eligibility"] = truth[r["id"]]["eligibility"]
    r["reason"] = None if r["eligibility"] == "eligible" else "the claim rests on a read stage 4 made"
doc["findings"] = rows
open(path, "w").write(yaml.safe_dump(doc, sort_keys=False))
given = {r["id"]: r for r in yaml.safe_load(open(sys.argv[4]))["rows"]}
rec = yaml.safe_load(open(sys.argv[3]))
for row in rec["rows"]:
    for k in ("type", "reason", "actor", "date"):
        row[k] = given[row["id"]][k]
open(sys.argv[3], "w").write(yaml.safe_dump(rec, sort_keys=False))
PY
obs_before="$(cat "$C/replay/manifest.yml"; ls "$C/replay")"
: >"$T/creads"; READ_LOG="$T/creads" prep "$C" sre --arm candidate --kit-commit "$K1" --runner "$R" --kit "$K"
CW="$R/sre-candidate-1"
[ $code -eq 0 ] && [ "$obs_before" = "$(cat "$C/replay/manifest.yml"; ls "$C/replay")" ] && python3 - "$C" "$CW" <<'PY' \
  && ok P-055 "combined: the SRE run's workspace holds the observability findings as context in the writable assessment/findings/, each the manifest's bytes; its ledger is replay/sre/runs.yml, the observability type's manifest untouched and no observability ledger" || ko P-055 "combined: $out"
import hashlib, os, stat, sys, yaml
repo, w = sys.argv[1:3]
m = yaml.safe_load(open(f"{repo}/replay/sre/manifest.yml"))
context = [e for e in m["snapshot"]["files"] if e["class"] == "context_finding"]
assert context, "no context finding in the combined SRE snapshot"
for e in context:
    p = f"{w}/{e['path']}"
    assert e["path"].startswith("assessment/findings/"), e["path"]
    assert stat.S_IMODE(os.lstat(p).st_mode) == 0o644 and hashlib.sha256(open(p, "rb").read()).hexdigest() == e["sha256"]
doc = yaml.safe_load(open(f"{repo}/replay/sre/runs.yml"))
assert [(r["run"], r["frozen"]["attribution"] is not None) for r in doc["runs"]] == [("candidate-1", True)], doc
assert not os.path.exists(f"{repo}/replay/runs.yml")
PY
cp "$C/replay/manifest.yml" "$T/c-obs"; cp "$C/replay/sre/manifest.yml" "$C/replay/manifest.yml"
b="$(cat "$C/replay/inventory.yml"; ls "$R")"
prep "$C" observability --arm baseline --kit-commit "$K1" --runner "$R" --kit "$K"
has RM03 "the manifest's assessment is 'sre', not observability" && grep -qF ": RM04 " <<<"$out" && [ "$b" = "$(cat "$C/replay/inventory.yml"; ls "$R")" ] \
  && ok P-056 "combined: an observability run is not prepared from the SRE manifest (RM03, RM04): nothing registered or made" || ko P-056 "combined: other manifest: $out"
cp "$T/c-obs" "$C/replay/manifest.yml"

# combined: the payload is read once the gate holds, and not when the frozen sheet refuses
for f in "$CS/sre/attribution-input.yml" "$CS/sre/stage-4/reference-evidence.yml"; do
  grep -qx "$f" "$T/creads" || ko P-095 "combined: $f not read by a prepare that holds (the read log): $(head -3 "$T/creads")"
done
[ -n "$(payload "$CS" "$T/creads" | grep '/snapshot/')" ] || ko P-095 "combined: no snapshot file in the read log"
chmod u+w "$CS/sre/stage-4/eligibility.yml"; cp "$CS/sre/stage-4/eligibility.yml" "$T/c-sheet"
printf '# changed after the freeze\n' >>"$CS/sre/stage-4/eligibility.yml"
b="$(cat "$C/replay/inventory.yml" "$C/replay/sre/runs.yml"; ls "$R")"
: >"$T/creads"; READ_LOG="$T/creads" prep "$C" sre --arm candidate --kit-commit "$K1" --runner "$R" --kit "$K"
has RM18 "changed since the first prepare" && grep -qx "$CS/sre/stage-4/eligibility.yml" "$T/creads" && [ -z "$(payload "$CS" "$T/creads")" ] \
  && [ "$b" = "$(cat "$C/replay/inventory.yml" "$C/replay/sre/runs.yml"; ls "$R")" ] \
  && ok P-095 "combined: a prepare that holds reads the input attribution record, the D14 index and the snapshot; once the frozen sheet changes, it refuses with the sheet read and none of them opened" \
  || ko P-095 "combined frozen gate: $(payload "$CS" "$T/creads" | head -3): $out"
only RM18
cp "$T/c-sheet" "$CS/sre/stage-4/eligibility.yml"

check_arm "$W" observability
check_arm "$SW" sre
ok P-ARM "prepared instructions, both golden prompts and both SRE binding references match the arm commit"

# ---- the default kit: this kit, at a commit of its own repository ----
if git -C "$kit" rev-parse --verify -q HEAD >/dev/null; then
  mkdir "$T/runner-2"
  rp prepare --repo "$S" --assessment sre --arm candidate --kit-commit HEAD --runner "$(cd "$T/runner-2" && pwd -P)"
  python3 - "$S/replay/sre/runs.yml" "$kit" <<'PY' && [ $code -eq 0 ] && ok P-057 "without --kit, the kit is this one's repository: its commit, tree and version (scripts/version.sh) recorded" || ko P-057 "default kit: $out"
import subprocess, sys, yaml
run = yaml.safe_load(open(sys.argv[1]))["runs"][-1]
git = lambda *a: subprocess.run(["git", "-C", sys.argv[2], *a], capture_output=True, text=True, check=True).stdout.strip()  # noqa: E731
assert run["run"] == "candidate-1" and run["kit_commit"] == git("rev-parse", "HEAD") and run["kit_tree"] == git("rev-parse", "HEAD^{tree}")
assert run["kit_version"] == subprocess.run(["bash", f"{sys.argv[2]}/scripts/version.sh"], capture_output=True, text=True, check=True).stdout.strip()
PY
else
  echo "- skipped: P-057, the kit is not a git repository here"
fi

# ---- workspace rechecks and the ledger commit boundary ----
before="$(runs "$L")"; n="$(next_id)"
DROP_QUESTIONS=1 arm baseline
has RL10 "owner-questions.md" && [ "$(runs "$L")" = "$before" ] && [ ! -e "$R/observability-baseline-$n" ] \
  && ok P-063 "a working copy removed after read-back stops prepare" || ko P-063 "missing working copy: $out"
n="$(next_id)"; late="$R/observability-baseline-$n/kit/docs/page.md"
SWAP_LATE="$late" arm baseline
has RL10 "page.md" && [ "$(runs "$L")" = "$before" ] && [ "$(cat "$late")" = replacement ] \
  && ok P-064 "a kit file replaced during ledger validation survives rollback" || ko P-064 "late replacement: $out"
made_case P-069 RL10 "changed after copying" "a kit file with altered bytes refuses" "TAMPER_COPY=*/kit/docs/page.md"
made_case P-065 RL10 "what it had made is removed" "interrupted before ledger write" STOP_AT=publish_control:3
made_case P-098 RL11 "injected: the rename is refused" "a ledger rename that fails with the old ledger confirmed in place rolls back" LEDGER_EVENT=refuse
made_case P-070 RL11 "KeyboardInterrupt" "temporary ledger flush interrupted" LEDGER_EVENT=partial
[ -z "$(find "$E/replay" -name '.runs.yml.*.partial')" ] || ko P-070 "unreported temporary ledger"
n="$(next_id)"; before="$(runs "$L")"
LEDGER_EVENT=partial-stuck arm baseline
partial="$(find "$E/replay" -name '.runs.yml.*.partial')"
[ -n "$partial" ] && has RL11 "$partial" && [ "$(runs "$L")" = "$before" ] && [ ! -e "$R/observability-baseline-$n" ] \
  && ok P-071 "interrupted write names a temporary ledger it cannot remove" || ko P-071 "ledger residual: $out"
if [ -n "$partial" ]; then rm -f "$partial"; fi
for event in interrupt flush committed io; do
  n="$(next_id)"; before="$(runs "$L")"
  case $event in
    io) id=P-072; expected="durability is uncertain"; LEDGER_EVENT=io arm baseline ;;
    interrupt) id=P-066; expected="durability is uncertain"; LEDGER_EVENT=interrupt arm baseline ;;
    flush) id=P-067; expected="cannot be flushed"; LEDGER_EVENT=flush arm baseline ;;
    committed) id=P-068; expected="durably published"; STOP_AT=leftovers_note:3 arm baseline ;;
  esac
  has RL11 "$expected" && grep -qF "workspace retained" <<<"$out" && ! grep -qF "workspace is removed" <<<"$out" \
    && [ "$(runs "$L")" = "$before baseline-$n" ] && [ -f "$R/observability-baseline-$n/assessment/owner-questions.md" ] \
    && ok "$id" "workspace retained after ledger event $event" || ko "$id" "ledger event $event: $out"
done

# the first run: the ledger published by a hard link, the same commit boundary
for event in io flush; do
  F="$T/first-$event"
  run "$fx/build.sh" "$F"; [ $code -eq 0 ] || { ko P-096 "the fixture does not build: $out"; break; }
  mkdir -p "$F/replay" "$T/store-$event" "$T/runner-$event"; FS="$(cd "$T/store-$event" && pwd -P)"; FR="$(cd "$T/runner-$event" && pwd -P)"
  record "$F" D-14 "$FS"
  snapshot "$F" observability input reference --supplied F-001,F-002
  rp eligibility --repo "$F"; fill "$FS/stage-4/eligibility.yml" "$fx/reference.yml"
  case $event in
    io) id=P-096; expected="durability is uncertain"; settled=retained; what="its preparation settled as retained"
        LEDGER_EVENT=io prep "$F" observability --arm baseline --kit-commit "$K1" --runner "$FR" --kit "$K" ;;
    flush) id=P-097; expected="cannot be flushed"; settled=""; what="the folder still failing, its settlement cannot be written either: the preparation stays pending"
        LEDGER_EVENT=flush prep "$F" observability --arm baseline --kit-commit "$K1" --runner "$FR" --kit "$K" ;;
  esac
  has RL11 "$expected" && grep -qF "workspace retained" <<<"$out" && [ "$(runs "$F/replay/runs.yml")" = "baseline-1" ] \
    && { [ -n "$settled" ] || grep -qF "the preparation stays pending" <<<"$out"; } \
    && [ -f "$FR/observability-baseline-1/assessment/owner-questions.md" ] \
    && python3 -c 'import sys, yaml; d = yaml.safe_load(open(sys.argv[1])); sys.exit(0 if [c["outcome"] for c in d.get("settled", [])] == sys.argv[2:] and len(d["pending"]) == 1 else 1)' "$F/replay/inventory.yml" $settled \
    && ok "$id" "first run, ledger linked then $event fails: the workspace retained; $what" || ko "$id" "first run $event: $out"
done

# ---- an arm on one kit (RL12), modes whatever the umask, the workspace flushed first ----
b="$(snap)"
KC="$K4" arm baseline
has RL12 "an arm's runs share one kit commit and tree" && [ "$b" = "$(snap)" ] \
  && ok P-077 "a baseline run on a second valid kit commit refuses (RL12) before anything is registered: an arm runs one kit" || ko P-077 "two kits: $out"
only RL12
# modes N: the run just prepared has the documented modes
modes() {
  local w="$R/observability-baseline-$1"
  python3 - "$w" <<'PY'
import os, stat, sys
w = sys.argv[1]
want = {"assessment/findings/F-001.md": 0o644, "assessment/scan.md": 0o444, "CLAUDE.md": 0o444,
        "kit/tools/agent/prompt.sh": 0o555, "kit/README.md": 0o444}
got = {k: stat.S_IMODE(os.stat(os.path.join(w, k)).st_mode) for k in want}
sys.exit(0 if got == want else print({k: oct(v) for k, v in got.items()}) or 1)
PY
}
mask="$(umask)"
for um in 077 000; do
  n="$(next_id)"
  umask "$um"; arm baseline; umask "$mask"
  [ "$um" = 077 ] && id=P-078 || id=P-079
  [ $code -eq 0 ] && modes "$n" && ok "$id" "under umask $um the working copies are 0644, the rest 0444, the kit's executables 0555: each set on its descriptor" \
    || ko "$id" "umask $um: $(ls -l "$R/observability-baseline-$n/assessment/findings/" 2>&1 | head -3): $out"
done
umask 077; set +e; out="$(FAKE_FCHMOD=1 python3 "$T/drive.py" "$kit/tools" 2027-07-16 prepare --repo "$E" --assessment observability \
  --arm baseline --kit-commit "$K1" --runner "$R" --kit "$K" 2>&1)"; code=$?; set -e; umask "$mask"
has RL10 "has the mode 600, not 644" && grep -qF "what it had made is removed" <<<"$out" \
  && ok P-088 "a file whose mode is not the one set (read back from its descriptor) refuses (RL10)" || ko P-088 "mode check: $out"
made_case P-080 RL10 "the workspace cannot be flushed to disk" "a workspace folder that cannot be flushed before the ledger is written refuses" DENY_DIRSYNC=1

# ---- what rollback cannot remove stays in the inventory (RI cleanups, RP10) ----
n="$(next_id)"; W9="$R/observability-baseline-$n"; b="$(runs "$L")"
RELOCATE="$T/relocated" arm baseline
python3 - "$E/replay/inventory.yml" "$W9" <<'PY' && has RL10 "recorded in the inventory as an unresolved cleanup" && [ -d "$T/relocated" ] && [ ! -e "$W9" ] && [ "$b" = "$(runs "$L")" ] \
  && ok P-081 "a workspace moved while it is made, which rollback cannot remove, is recorded in the inventory's cleanups with what is left" || ko P-081 "relocated: $out"
import sys, yaml
inv = yaml.safe_load(open(sys.argv[1]))
c = [x for x in inv.get("cleanups", []) if x["path"] == sys.argv[2]]
assert len(c) == 1 and c[0]["residual"] and c[0]["recorded"] == "2027-07-16", inv.get("cleanups")
PY
schema_ok "$E/replay/inventory.yml" replay-inventory.schema.yml && ok P-082 "  the inventory with its cleanups validates against schemas/replay-inventory.schema.yml" || ko P-082 "  schema"
rp purge-check --repo "$E"
grep -qF "$W9: RP10 a failed prepare of the observability run baseline-$n could not remove" <<<"$out" \
  && grep -qF "$W9 not verified deleted: unresolved preparation" <<<"$out" && ! grep -qF "$W9 deleted" <<<"$out" \
  && ok P-083 "purge-check lists the unresolved cleanup (RP10) and never takes the workspace for deleted, though its path is gone" || ko P-083 "purge-check: $out"
rp purge-check --repo "$E" --resolved "$R/observability-baseline-1"
[ $code -eq 1 ] && grep -qF "RP06 --resolved $R/observability-baseline-1: the inventory records no preparation pending or cleanup" <<<"$out" \
  && ok P-084 "--resolved for a workspace with no cleanup recorded refuses (RP06)" || ko P-084 "resolved unknown: $out"
chmod -R u+w "$T/relocated"; rm -rf "$T/relocated"
rp purge-check --repo "$E" --resolved "$W9"
! grep -qF "$W9: RP10 " <<<"$out" && grep -qF "$W9 deleted" <<<"$out" && grep -qF "reconciled by hand, $W9: a failed prepare" <<<"$out" \
  && ok P-085 "once a person deletes what was left and gives --resolved, the cleanup is an attested item and the workspace is checked as any other" || ko P-085 "resolved: $out"
python3 - "$kit/tools" "$E/replay/inventory.yml" <<'PY' && ok P-089 "the inventory's cleanups name registered workspaces only, with their type and run, each once (RI03)" || ko P-089 "cleanups relations"
import sys, yaml
sys.path.insert(0, sys.argv[1])
import replay
inv = yaml.safe_load(open(sys.argv[2]))
c = inv["cleanups"][0]
for change, text in ((dict(c, path=c["path"] + "-x"), "which is not the workspace registered"),
                     (dict(c, run="baseline-999"), "which is not the workspace registered")):
    got = replay.inventory_refusals(dict(inv, cleanups=[change]))
    assert any(r == "RI03" and text in m for r, m in got), got
got = replay.inventory_refusals(dict(inv, cleanups=[c, c]))
assert any(r == "RI03" and "listed twice" in m for r, m in got), got
assert not replay.inventory_refusals(dict(inv, cleanups=[c]))
PY
git -C "$E" add replay/inventory.yml replay/runs.yml; git -C "$E" commit -qm "the inventory with its cleanups"
cp "$E/replay/inventory.yml" "$T/inv-cleanups"
python3 - "$E/replay/inventory.yml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p)); d["cleanups"] = d["cleanups"][1:]
open(p, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
rp purge-check --repo "$E" --confirm --attested-by "the engagement lead"
has RI11 "its cleanups do not continue the copy committed at HEAD" \
  && ok P-090 "a cleanup removed from the inventory since HEAD is caught by its continuity (RI11): never dropped quietly" || ko P-090 "cleanup removed: $out"
cp "$T/inv-cleanups" "$E/replay/inventory.yml"

# ---- the preparation pending before anything is made, settled after (RI pending, settled; RP10) ----
python3 - "$E/replay/inventory.yml" <<'PY' && ok P-094 "each preparation is recorded pending before anything is made, and settled once the run is prepared, the workspace retained or what was made removed" || ko P-094 "settled: $(cat "$E/replay/inventory.yml")"
import sys, yaml
inv = yaml.safe_load(open(sys.argv[1]))
pending = [c["path"] for c in inv["pending"]]
assert len(pending) == len(set(pending)) and set(pending) <= {w["path"] for w in inv["workspaces"]}
settled = {c["path"]: c["outcome"] for c in inv["settled"]}
assert set(settled) <= set(pending) and {"prepared", "retained", "rolled_back"} <= set(settled.values()), settled
assert not set(settled) & {c["path"] for c in inv["cleanups"]}
PY
n="$(next_id)"; b="$(runs "$L")"
DENY_NOTE=pending arm baseline
has RL10 "the preparation cannot be recorded as pending" && [ ! -e "$R/observability-baseline-$n" ] \
  && grep -qw "baseline-$n" <<<"$(regs "$E")" && [ "$b" = "$(runs "$L")" ] \
  && ok P-092 "a preparation that cannot be recorded pending is not made (RL10): nothing at its path, the run id spent" || ko P-092 "no pending: $out"
only RL10
n="$(next_id)"; W10="$R/observability-baseline-$n"; b="$(runs "$L")"
RELOCATE="$T/relocated-2" DENY_NOTE=cleanups arm baseline
python3 - "$E/replay/inventory.yml" "$W10" <<'PY' && has RL10 "it could not be recorded in the inventory" && [ -d "$T/relocated-2" ] && [ ! -e "$W10" ] && [ "$b" = "$(runs "$L")" ] \
  && ok P-091 "a cleanup that cannot be recorded leaves the preparation pending, never settled" || ko P-091 "cleanup unrecorded: $out"
import sys, yaml
inv = yaml.safe_load(open(sys.argv[1]))
assert sys.argv[2] in [c["path"] for c in inv["pending"]]
assert sys.argv[2] not in [c["path"] for c in inv.get("settled", [])] + [c["path"] for c in inv.get("cleanups", [])]
PY
rp purge-check --repo "$E"
grep -qF "$W10: RP10 the preparation of the observability run baseline-$n, pending since 2027-07-16, never settled" <<<"$out" \
  && grep -qF "$W10 not verified deleted: unresolved preparation" <<<"$out" && ! grep -qF "$W10 deleted" <<<"$out" \
  && ok P-091a "  purge-check then refuses it (RP10), its path gone or not" || ko P-091a "  purge-check: $out"
chmod -R u+w "$T/relocated-2"; rm -rf "$T/relocated-2"
n="$(next_id)"; W11="$R/observability-baseline-$n"; b="$(runs "$L")"
CRASH_AT=write_at:5 arm baseline
crashed=$code
[ -d "$W11" ] && { chmod -R u+w "$W11"; rm -rf "$W11"; }
rp purge-check --repo "$E"
[ "$crashed" -eq 3 ] && [ "$b" = "$(runs "$L")" ] \
  && grep -qF "$W11: RP10 the preparation of the observability run baseline-$n, pending since 2027-07-16, never settled" <<<"$out" \
  && ! grep -qF "$W11 deleted" <<<"$out" \
  && ok P-093 "a crash once copying has started leaves the preparation pending: purge-check refuses (RP10), never takes the gone path for deleted" || ko P-093 "crash: $crashed $out"
# state W: "pending" when W's preparation is pending and not settled, else its outcome
state() { python3 -c 'import sys, yaml; d = yaml.safe_load(open(sys.argv[1])); s = {c["path"]: c["outcome"] for c in d.get("settled", [])}; p = {c["path"] for c in d.get("pending", [])}; print(s.get(sys.argv[2], "pending" if sys.argv[2] in p else "none"))' "$E/replay/inventory.yml" "$1"; }
refuses() { rp purge-check --repo "$E"; grep -qF "$1: RP10 the preparation of the observability run" <<<"$out" && ! grep -qF "$1 deleted" <<<"$out"; }
for branch in committed uncertain; do
  n="$(next_id)"; W12="$R/observability-baseline-$n"; b="$(runs "$L")"
  if [ $branch = committed ]; then
    MOVE_WS="$W12|$T/moved-$branch" arm baseline
    has RL10 "the run baseline-$n is appended to the ledger, but once it was the workspace was no longer established at $W12: nothing is at that path" \
      && ! grep -qF "run baseline-$n prepared" <<<"$out"; ok_msg=$?; id=P-099
  else
    MOVE_WS="$W12|$T/moved-$branch" MOVE_WS_REPLACE=1 LEDGER_EVENT=io arm baseline
    has RL11 "the workspace is not undone, and is not established at $W12: what is at that path is not the folder prepare made" \
      && ! grep -qF "workspace retained" <<<"$out"; ok_msg=$?; id=P-100
  fi
  [ $ok_msg -eq 0 ] && grep -qF "The preparation stays pending in replay/inventory.yml" <<<"$out" \
    && [ "$(runs "$L")" = "$b baseline-$n" ] && [ -d "$T/moved-$branch" ] && [ "$(state "$W12")" = pending ] && refuses "$W12" \
    && ok "$id" "the workspace moved (another folder put in its place, when uncertain) once the ledger is $branch: never undone, the preparation left pending and purge-check refusing (RP10)" \
    || ko "$id" "moved, $branch: $(state "$W12") $out"
  chmod -R u+w "$T/moved-$branch"; rm -rf "$T/moved-$branch"; [ ! -d "$W12" ] || rmdir "$W12"
done
n="$(next_id)"; W13="$R/observability-baseline-$n"
DENY_NOTE=settled arm baseline
[ $code -eq 0 ] && grep -qF "The settlement could not be written to replay/inventory.yml" <<<"$out" && grep -qF "the preparation stays pending" <<<"$out" \
  && [ "$(state "$W13")" = pending ] && refuses "$W13" \
  && ok P-101 "a settlement that is not written: the preparation said, and left, pending; purge-check refuses (RP10)" || ko P-101 "settle unwritten: $(state "$W13") $out"
n="$(next_id)"; W14="$R/observability-baseline-$n"
SETTLE_EVENT=flush arm baseline
[ $code -eq 0 ] && grep -qF "Whether the settlement (prepared) is recorded in replay/inventory.yml is not established" <<<"$out" \
  && ! grep -qF "stays pending" <<<"$out" && [ "$(state "$W14")" = prepared ] \
  && ok P-102 "a settlement published whose flush fails: said to be uncertain, never said to be pending (it is in the inventory)" || ko P-102 "settle uncertain: $(state "$W14") $out"
# A write that reports a failure yet is found on a fresh read: the same words for each part
UNDURABLE="yet the inventory read again holds it: whether it survives a crash is not established"
n="$(next_id)"; W15="$R/observability-baseline-$n"
NOTE_IO=settled arm baseline
rp_out="$out"; rp_code=$code
rp purge-check --repo "$E"
[ $rp_code -eq 0 ] && grep -qF "The settlement (prepared) is in replay/inventory.yml as read again, though its write reported a failure" <<<"$rp_out" \
  && grep -qF "$UNDURABLE" <<<"$rp_out" \
  && ! grep -qF "could not be written" <<<"$rp_out" && ! grep -qF "stays pending" <<<"$rp_out" && [ "$(state "$W15")" = prepared ] \
  && ! grep -qF "$W15: RP10" <<<"$out" \
  && ok P-103 "a settlement write that takes effect, then reports an I/O error: read again, said to be in the inventory, its survival across a crash not established, never \"not written\"; purge-check takes it as settled" \
  || ko P-103 "settle written, error: $(state "$W15") $rp_out"
n="$(next_id)"; W16="$R/observability-baseline-$n"; b="$(runs "$L")"
NOTE_IO=pending arm baseline
has RL10 "the inventory read again holds it pending" && has RL10 "$UNDURABLE" && ! grep -qF "it is not written" <<<"$out" \
  && [ ! -e "$W16" ] && [ "$b" = "$(runs "$L")" ] && [ "$(state "$W16")" = pending ] && refuses "$W16" \
  && ok P-104 "a pending record that takes effect, then reports an I/O error: nothing made, said to be pending as read again, its survival across a crash not established; purge-check refuses (RP10)" \
  || ko P-104 "pending written, error: $(state "$W16") $out"
n="$(next_id)"; W17="$R/observability-baseline-$n"; b="$(runs "$L")"
UNREGISTER="$T/inv-before-make" arm baseline
untouched=0; cmp -s "$T/inv-before-make.edited" "$E/replay/inventory.yml" || untouched=$?
cp "$T/inv-before-make" "$E/replay/inventory.yml"   # the registration back: the inventory whole again
has RL10 "the inventory holds no registration of $W17 for the observability run baseline-$n: nothing is made at a path purge-check cannot list" \
  && [ $untouched -eq 0 ] && [ ! -e "$W17" ] && [ "$b" = "$(runs "$L")" ] && [ "$(state "$W17")" = pending ] && refuses "$W17" \
  && ok P-105 "the registration gone between the pending record and make_workspace()'s read: nothing made (RL10, make_workspace()'s own check), the inventory left as the hand edit made it (nothing settled); once the registration is restored, the preparation is pending and purge-check refuses (RP10)" \
  || ko P-105 "unregistered before make (inventory as edited: $untouched): $(state "$W17") $out"
# pending PART W: W is in the inventory's PART (pending, cleanups); settled W: W is settled there
inpart() { python3 -c 'import sys, yaml; d = yaml.safe_load(open(sys.argv[1])); sys.exit(0 if sys.argv[3] in [c["path"] for c in d.get(sys.argv[2], [])] else 1)' "$E/replay/inventory.yml" "$1" "$2"; }
# stuck: the temporary files of the inventory left in replay/, by their full path
stuck() { find "$(cd "$E" && pwd -P)/replay" -maxdepth 1 -name '.inventory.yml.*' | sort; }
# unstuck: those files deleted, and nothing else
unstuck() { find "$(cd "$E" && pwd -P)/replay" -maxdepth 1 -type f -name '.inventory.yml.*' -exec rm -f {} +; }
n="$(next_id)"; W18="$R/observability-baseline-$n"; b="$(runs "$L")"
RELOCATE="$T/relocated-3" NOTE_IO=cleanups arm baseline
has RL10 "it is in the inventory as read again, though its write failed" && has RL10 "$UNDURABLE" \
  && has RL10 "either way the preparation stays pending there, never settled" && [ ! -e "$W18" ] && [ "$b" = "$(runs "$L")" ] \
  && inpart cleanups "$W18" && [ "$(state "$W18")" = pending ] && rp purge-check --repo "$E" \
  && grep -qF "$W18: RP10 a failed prepare of the observability run baseline-$n could not remove" <<<"$out" \
  && ! grep -qF "$W18 deleted" <<<"$out" \
  && ok P-106 "a cleanup record that takes effect, then reports an I/O error: said to be in the inventory as read again, its survival across a crash not established (the words of P-103 and P-104); the preparation left pending, purge-check refusing (RP10)" \
  || ko P-106 "cleanup written, error: $(state "$W18") $out"
chmod -R u+w "$T/relocated-3"; rm -rf "$T/relocated-3"
n="$(next_id)"; W19="$R/observability-baseline-$n"; b="$(runs "$L")"
NOTE_STUCK=pending:unreadable arm baseline
left="$(stuck)"
[ "$(wc -l <<<"$left")" -eq 1 ] && [ -n "$left" ] && has RL10 "the preparation cannot be recorded as pending" \
  && has RL10 "a temporary file could not be removed and is left: $left: delete it" \
  && has RL10 "whether it was published cannot be told: the inventory cannot be read again (RI01" \
  && has RL10 "whether it is recorded pending is not established" && [ ! -e "$W19" ] && [ "$b" = "$(runs "$L")" ] \
  && ok P-107 "a pending record whose write fails, leaves its temporary file and cannot be read again: uncertain, and the file left named; nothing made" \
  || ko P-107 "pending stuck, unreadable ($left): $out"
unstuck
n="$(next_id)"; W20="$R/observability-baseline-$n"; b="$(runs "$L")"
RELOCATE="$T/relocated-4" NOTE_STUCK=cleanups:unreadable arm baseline
left="$(stuck)"
[ "$(wc -l <<<"$left")" -eq 1 ] && [ -n "$left" ] && has RL10 "whether it is recorded in the inventory is not established" \
  && has RL10 "a temporary file could not be removed and is left: $left: delete it" \
  && has RL10 "whether it was published cannot be told: the inventory cannot be read again (RI01" \
  && [ ! -e "$W20" ] && [ "$b" = "$(runs "$L")" ] && ! inpart cleanups "$W20" && [ "$(state "$W20")" = pending ] \
  && ok P-108 "a cleanup record whose write fails, leaves its temporary file and cannot be read again: uncertain, and the file left named; the preparation left pending" \
  || ko P-108 "cleanup stuck, unreadable ($left): $(state "$W20") $out"
unstuck; chmod -R u+w "$T/relocated-4"; rm -rf "$T/relocated-4"
refuses "$W20" && ok P-108a "  purge-check then refuses it (RP10)" || ko P-108a "  purge-check: $out"
chmod u+w "$ST/stage-4/snapshot/assessment/scan.md"; cp "$ST/stage-4/snapshot/assessment/scan.md" "$T/scan-saved"
printf ' ' >>"$ST/stage-4/snapshot/assessment/scan.md"
b="$(snap)"
arm baseline
has RM11 "scan.md: RM11 changed" && [ "$b" = "$(snap)" ] \
  && ok P-087 "a stored file changed is refused once the gate holds (RM11, verify_payload()) before anything is registered" || ko P-087 "payload: $out"
cp "$T/scan-saved" "$ST/stage-4/snapshot/assessment/scan.md"; chmod 444 "$ST/stage-4/snapshot/assessment/scan.md"

# ---- an SRE run is not prepared from an observability manifest ----
cp "$S/replay/sre/manifest.yml" "$T/s-own"; cp "$M" "$S/replay/sre/manifest.yml"
b="$(cat "$S/replay/inventory.yml"; ls "$R")"
prep "$S" sre --arm baseline --kit-commit "$K1" --runner "$R" --kit "$K"
has RM03 "the manifest's assessment is 'observability', not sre" && [ "$b" = "$(cat "$S/replay/inventory.yml"; ls "$R")" ] \
  && ok P-086 "an SRE run is not prepared from an observability manifest (RM03): nothing registered or made" || ko P-086 "sre from obs: $out"
cp "$T/s-own" "$S/replay/sre/manifest.yml"

# A commit with all variables but a missing control must fail before a run is appended.
adapter=templates/replay-instructions.md
sed '/^| Agent mode |/d' "$kit/$adapter" > "$K/$adapter"
git -C "$K" commit -qam "drop the approvals row"
broken="$(git -C "$K" rev-parse HEAD)"
git -C "$K" rm -q "$adapter"
git -C "$K" commit -qm "historical kit with no adapter"
legacy="$(git -C "$K" rev-parse HEAD)"
for kind in observability sre; do
  repo="$T/arm-$kind"
  mkdir "$repo-store" "$repo-runner"
  store="$(cd "$repo-store" && pwd -P)"
  runner="$(cd "$repo-runner" && pwd -P)"
  ref=D-14; sub=""
  if [ "$kind" = sre ]; then ref=D-11; sub=sre/; fi
  "$fx/build.sh" --engagement "$kind" "$repo"
  mkdir -p "$repo/replay"
  record "$repo" "$ref" "$store" "assessments: [$kind]"
  snapshot "$repo" "$kind" input reference --supplied F-001,F-002
  [ "$code" = 0 ] || { ko P-ARM "snapshot: $out"; exit 1; }
  rp eligibility --repo "$repo" --assessment "$kind"
  [ "$code" = 0 ] || { ko P-ARM "eligibility: $out"; exit 1; }
  fill "$store/${sub}stage-4/eligibility.yml" "$fx/${sub}reference.yml"
  prep "$repo" "$kind" --arm baseline --kit-commit "$broken" --kit "$K" --runner "$runner"
  if has RL10 "workflow adapter" && [ ! -e "$repo/replay/${sub}runs.yml" ] && [ ! -e "$runner/$kind-baseline-1" ]; then
    ok P-ARM-BAD "$kind rejects a committed template missing Agent mode"
  else
    ko P-ARM-BAD "$kind: $out"
  fi
  prep "$repo" "$kind" --arm candidate --kit-commit "$legacy" --kit "$K" --runner "$runner"
  python3 "$kit/tools/replay_instructions.py" --assessment "$kind" > "$T/expected"
  if [ "$code" = 0 ] && cmp "$T/expected" "$runner/$kind-candidate-1/CLAUDE.md"; then
    ok P-ARM-OLD "$kind uses the current adapter when the arm has no template"
  else
    ko P-ARM-OLD "$kind: $out"
  fi
done

# Historical SRE layout, both commits built from synthetic fixtures. Exercise a real
# baseline too when the local checkout has the tag (no network in shallow CI).
historical="$T/historical"
mkdir "$T/archive" "$T/runners"
archive="$(cd "$T/archive" && pwd -P)"
runners="$(cd "$T/runners" && pwd -P)"
"$fx/build.sh" --engagement sre "$historical"
git -C "$historical" checkout -q input
mkdir -p "$historical/records" "$historical/replay"
git -C "$historical" mv facts.md "records/checked facts.md"
git -C "$historical" commit -qm "Store the ledger in records"
boundary="$(git -C "$historical" rev-parse HEAD)"
confirmed="$(git -C "$historical" commit-tree 'reference^{tree}' -p "$boundary" -m Confirmed)"
git -C "$historical" checkout -q -
record "$historical" D-11 "$archive" "assessments: [sre]"
snapshot "$historical" sre "$boundary" "$confirmed" --supplied F-001,F-002 --facts "records/checked facts.md"
[ "$code" = 0 ] || { ko P-HISTORY "snapshot: $out"; exit 1; }
schema_ok "$historical/replay/sre/manifest.yml" replay-manifest.schema.yml || ko P-HISTORY schema
rp verify --repo "$historical" --assessment sre
[ "$code" = 0 ] || ko P-HISTORY "verify: $out"
manifest="$historical/replay/sre/manifest.yml"
cp "$manifest" "$T/original.yml"
for replacement in ../bad.md decisions.md assessment/owner-questions.md absent.md; do
  sed "s|^facts: .*|facts: $replacement|" "$T/original.yml" >"$manifest"
  rp verify --repo "$historical" --assessment sre
  has RM06 "facts must name" || ko P-HISTORY "altered ledger: $out"
done
cp "$T/original.yml" "$manifest"
rp eligibility --repo "$historical" --assessment sre
[ "$code" = 0 ] || { ko P-HISTORY "eligibility: $out"; exit 1; }
fill "$archive/sre/stage-4/eligibility.yml" "$fx/sre/reference.yml"
prep "$historical" sre --arm candidate --kit-commit "$legacy" --kit "$K" --runner "$runners"
workspace="$runners/sre-candidate-1"
if [ "$code" = 0 ] && grep -Fq 'Read-only facts ledger: `records/checked facts.md`' "$workspace/CLAUDE.md" \
    && [ ! -e "$workspace/facts.md" ] \
    && python3 -c 'import os, sys; assert os.stat(sys.argv[1]).st_mode & 0o777 == 0o444' "$workspace/records/checked facts.md" \
    && cmp "$workspace/records/checked facts.md" "$historical/facts.md"; then
  ok P-HISTORY "verify and prepare keep the frozen custom ledger"
else
  ko P-HISTORY "custom ledger: $out"
fi
if git -C "$kit" rev-parse --verify -q 'refs/tags/v0.16.0^{commit}' >/dev/null; then
  prep "$historical" sre --arm baseline --kit-commit refs/tags/v0.16.0 --kit "$kit" --runner "$runners"
  workspace="$runners/sre-baseline-1"
  if [ "$code" = 0 ] && grep -Fq 'stage-4-reference.md' "$workspace/CLAUDE.md" \
      && ! grep -Fq 'evidence-sources.md' "$workspace/CLAUDE.md"; then
    ok P-HISTORY "the v0.16.0 adapter names the available SRE reference"
  else
    ko P-HISTORY "v0.16.0: $out"
  fi
fi

python3 - "$kit" "$manifest" "$archive" "$K" <<'PY' || ko P-HISTORY "workspace integrity"
from pathlib import Path
import sys, yaml
sys.path.insert(0, sys.argv[1] + "/tools")
import replay, replay_workspace
path = Path(sys.argv[2])
manifest = yaml.safe_load(path.read_bytes())
state = (Path(sys.argv[3]) / manifest["snapshot"]["folder"] / manifest["state"]).read_bytes()
for entry in yaml.safe_load(path.with_name("runs.yml").read_bytes())["runs"]:
    kit, why = replay.kit_at(sys.argv[4 if entry["arm"] == "candidate" else 1], entry["kit_commit"])
    assert not why, why
    expected = replay_workspace.expectations(manifest, state, kit, entry)
    failures = replay_workspace.check_workspace(entry["workspace"], assessment="sre", arm=entry["arm"],
                                                run=entry["run"], expected=expected)
    assert not failures, failures
PY

# Use the synthetic prepared workspaces above with stub worker outputs.
for fixture in stub sre/stub combined/stub; do
  case "$fixture" in
    stub) repo="$T/arm-observability" ;;
    sre/stub) repo="$T/arm-sre" ;;
    combined/stub) repo="$C" ;;
  esac
  PYTHONPATH="$kit/tools" python3 -B "$here/check_replay_collect.py" "$repo" "$K" "$fixture"
done

# ---- the rule table and the schema ----
python3 - "$kit/tools" "$kit/tools/replay.md" "$kit/schemas/replay-ledger.schema.yml" <<'PY' && ok P-058 "the rule table RL01 to RL12 is the tool's and tools/replay.md's; the schema's fields and values are the tool's" || ko P-058 "rules"
import re, sys, yaml
sys.path.insert(0, sys.argv[1])
import replay
assert set(replay.PREPARE_RULES) == {f"RL{n:02d}" for n in range(1, 13)}
doc = open(sys.argv[2]).read()
for rule in replay.PREPARE_RULES:
    assert re.search(rf"^\| {rule} \|", doc, re.M), rule
s = yaml.safe_load(open(sys.argv[3]))
assert tuple(s["required"]) == replay.LEDGER_FIELDS
item = s["properties"]["runs"]["items"]
assert tuple(item["required"]) == replay.RUN_FIELDS and set(item["properties"]) == set(replay.RUN_FIELDS) | {"preflight"}
assert tuple(item["properties"]["arm"]["enum"]) == replay.ARMS
assert tuple(item["properties"]["outcome"]["enum"]) == (None,) + replay.OUTCOMES
assert tuple(item["properties"]["collection"]["enum"]) == replay.COLLECTIONS
assert tuple(s["properties"]["assessment"]["enum"]) == replay.TYPES
PY

[ $fail -eq 0 ] && echo "all prepare tests passed" || { echo "some prepare tests failed"; exit 1; }
