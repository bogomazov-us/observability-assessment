#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
T="$(mktemp -d)"
trap 'chmod -R u+w "$T"; rm -rf "$T"' EXIT
tools/tests/fixtures/replay/build.sh "$T/repo"
git -C "$T/repo" show withdrawal:decisions.md > "$T/repo/decisions.md"
PYTHONPATH=tools python3 -B - "$T" <<'PY'
import fcntl
import os
from pathlib import Path
import subprocess
import sys
import time
from types import SimpleNamespace
from unittest.mock import patch

import yaml
import replay as r
import replay_lifecycle as life

base = Path(sys.argv[1]).resolve()
root = str(base / "repo")
folder = base / "repo/replay"
(folder / "sre").mkdir(parents=True, exist_ok=True)
record = folder / "retention.yml"
store = base / "store"
store.mkdir()
leave = dict(decision_ref="D-14", store=str(store), environment="isolated",
             model_provider="approved", responsible="lead", data_categories=["findings"],
             delete_by="2099-12-01", withdrawn_ref=None, assessments=list(r.TYPES))
day = r.today_utc().isoformat()
manifest = {"frozen": {"date": day, "sheet": {"sha256": "a"*64}, "attribution": None}}
# Only the store and the preflight adapter are doubles. Use real locks, ledgers,
# register, inventory, withdrawal, command processes and a separate supervisor.
r.verify_store = lambda *args, **kw: (manifest, None, [])
r.frozen_check = lambda *args: []
name = "candidate-1"


def setup():
    record.write_text(yaml.safe_dump(leave))
    inv = dict(r.empty_inventory(), pending=[], settled=[])
    for kind in r.TYPES:
        path = base / kind
        path.mkdir(exist_ok=True)
        (path / "worker.pid").unlink(missing_ok=True)
        (path / ".git").mkdir(exist_ok=True)
        (path / ".git/replay-started").unlink(missing_ok=True)
        location = dict(path=str(path), assessment=kind, run=name)
        inv["workspaces"].append(dict(location, decision_ref="D-14", registered=day, device=path.stat().st_dev))
        inv["pending"].append(dict(location, recorded=day))
        inv["settled"].append(dict(location, recorded=day, outcome="prepared"))
        entry = dict(assessment=kind, arm="candidate", run=name, kit_version="1.0.0",
                     kit_commit="a"*40, kit_tree="b"*40, workspace=str(path), decision_ref="D-14",
                     prepared=day, frozen=r.frozen_of(manifest), collection="prepared", outcome=None)
        (Path(root) / r.LEDGERS[kind]).write_text(yaml.safe_dump(dict(ledger=1, assessment=kind, runs=[entry])))
    (folder / "inventory.yml").write_text(yaml.safe_dump(inv))
    assert not r.inventory_refusals(inv, root), r.inventory_refusals(inv, root)


def cli(*args):
    return subprocess.run([sys.executable, "-B", "tools/replay.py", *args, "--repo", root],
                          capture_output=True, text=True, timeout=15)


def status(kind):
    entry = life._entry(life._ledger(root, kind)[0], name)
    return entry["collection"], entry["outcome"]


adapter = None


def synthetic_request(a, held, entry, *_):
    # Exercise the same two-phase supervision as the installed adapter.
    # setup-python on Linux needs its own libpython to start the test interpreter.
    life.RUNNER = ["/usr/bin/env", "LD_LIBRARY_PATH=" + sys.base_prefix + "/lib", sys.executable, "-c",
                   "import os,sys; sys.stdin.buffer.readline(); os.write(1,b'replay-v1:P\\n'); "
                   "assert os.read(0,1)==b'+'; os.execv(sys.argv[1],sys.argv[1:])",
                   *adapter(held, entry)]
    return {}


life._request = synthetic_request


def launch(kind):
    return life.launch(SimpleNamespace(repo=root, assessment=kind, run=name, decisions=None,
                                       attest_model_only=adapter is not None))


def stub(held, entry):
    return [sys.executable, "-c",
            "import os,time,pathlib; pathlib.Path('worker.pid').write_text(str(os.getpid())); time.sleep(20)"]


def stopped(kind):
    assert status(kind) == ("discarded", "stopped"), status(kind)
    inv = r.read_inventory(root)[0]
    assert any(w["path"] == str(base / kind) for w in inv["workspaces"])


setup()
obs = "observability"
try:
    launch(obs)
except life.LifecycleError as exc:
    assert "preflight" in str(exc), exc
else:
    raise AssertionError("missing preflight accepted")
assert status(obs) == ("prepared", None)

# A replacement with identical bytes still belongs to a different ledger inode.
ledger = folder / "runs.yml"
replacement = folder / "replacement.yml"
replacement.write_bytes(ledger.read_bytes())
replacement_id = replacement.stat().st_ino


def replace_ledger(*_):
    replacement.replace(ledger)
    raise life.LifecycleError("preflight refused")


with patch.object(life, "preflight", replace_ledger):
    try:
        life.launch(SimpleNamespace(repo=root, assessment=obs, run=name, decisions=None, attest_model_only=True))
    except life.LifecycleError as exc:
        assert str(exc) == "preflight refused"
    else:
        raise AssertionError("replaced ledger accepted")
assert ledger.stat().st_ino == replacement_id
assert life._ledger(root, obs)[0]["runs"][0]["preflight"]["network_attested"] is False

# A child can outlive the worker while retaining the same process group.
# A held lock detects live descendants even on systems that retain zombie PIDs.
descendant = """
import fcntl, os, time
with open('descendant.lock', 'w') as f:
    fcntl.flock(f, fcntl.LOCK_EX)
    os.write(1, b'!')
    time.sleep(8)
"""
for code, expected in ((0, "completed"), (2, "blocked"), (1, "failed")):
    setup()
    def tree(held, entry):
        return [sys.executable, "-c",
                "import subprocess, sys; p = subprocess.Popen([sys.executable, '-c', sys.argv[1]], "
                "stdout=subprocess.PIPE); assert p.stdout.read(1) == b'!'; sys.exit(int(sys.argv[2]))",
                descendant, str(code)]
    adapter = tree
    w = launch(obs)
    assert w.wait(timeout=6) == 0
    assert status(obs) == ("running", expected), status(obs)
    with (base / obs / "descendant.lock").open() as proof:
        fcntl.flock(proof, fcntl.LOCK_EX | fcntl.LOCK_NB)
    assert cli("withdraw", "D-15").returncode == cli("stop").returncode == 0
print("no live descendants after worker exit, including blocked and failed runs")

adapter = stub
for manual in (False, True):
    setup()
    ledger = folder / "runs.yml"
    prepared = ledger.read_bytes()
    w = launch(obs)
    ledger.write_bytes(prepared)
    if manual:
        result = cli("stop")
        assert result.returncode == 0 and str(base / obs) in result.stdout, result
    assert w.wait(timeout=8) == 0
    stopped(obs)
    ledger.write_bytes(prepared)
    try:
        launch(obs)
    except life.LifecycleError as exc:
        assert "already started" in str(exc)
    else:
        raise AssertionError("restored ledger allowed a second launch")
    assert cli("stop").returncode == 0
    stopped(obs)
print("restoring prepared neither loses a stop nor permits reuse")

setup()
# The leader must not hide a worker closing its progress pipe and continuing.
adapter = lambda *_: [sys.executable, "-c", "import os,time; os.close(1); time.sleep(1.4)"]
w = launch(obs)
assert w.wait(timeout=6) == 0
stopped(obs)
print("loss of worker progress pipe stops the run")

# Every round needs an explicit permit, and normal outcomes survive stop.
for code, expected in ((0, "completed"), (2, "blocked"), (1, "failed")):
    setup()
    def rounds(held, entry):
        return [sys.executable, "-c", "import os; " + "os.write(1,b'?'); assert os.read(0,1)==b'+'; " * 2
                + f"raise SystemExit({code})"]
    adapter = rounds
    w = launch(obs)
    assert w.wait(timeout=10) == 0
    assert status(obs) == ("running", expected), status(obs)
    assert cli("stop").returncode == 0 and status(obs)[1] == expected

setup()
def missing(*_):
    raise OSError("missing runner")


adapter = missing
try:
    launch(obs)
except life.LifecycleError:
    assert status(obs) == ("prepared", None)
    assert not (base / obs / ".git/replay-started").exists()
else:
    raise AssertionError("missing worker accepted")

setup()
adapter = stub
watchers = [launch(kind) for kind in r.TYPES]
for kind in r.TYPES:
    assert status(kind) == ("running", None)
    life.progress(root, kind, name)
pids = []
for kind in r.TYPES:
    marker = base / kind / "worker.pid"
    for _ in range(100):
        if marker.exists() and marker.read_text():
            break
        time.sleep(0.02)
    pid = int(marker.read_text())
    os.kill(pid, 0)
    pids.append(pid)
withdraw = cli("withdraw", "D-15")
assert withdraw.returncode == 0, withdraw
for pid in pids:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        continue
    raise AssertionError("worker still live after withdrawal")
for w in watchers:
    assert w.wait(timeout=8) == 0
for kind in r.TYPES:
    stopped(kind)
assert cli("withdraw", "D-15").returncode == 0
assert cli("stop").returncode == 0
print("withdraw stops both types, retains registration and is repeatable")

for content in (None, "[broken", yaml.safe_dump(dict(leave, delete_by="2000-01-01"))):
    setup()
    w = launch(obs)
    if content is None:
        record.unlink()
    else:
        record.write_text(content)
    assert cli("stop").returncode == cli("stop").returncode == 0
    assert w.wait(timeout=8) == 0
    stopped(obs)

setup()
w = launch(obs)
record.write_text(yaml.safe_dump(dict(leave, delete_by="2000-01-01")))
assert w.wait(timeout=8) == 0
stopped(obs)

setup()
# A damaged sibling must not interrupt stopping a running entry in the same ledger.
w = launch(obs)
ledger = folder / "runs.yml"
doc = yaml.safe_load(ledger.read_text())
bad = base / "missing-git"
bad.mkdir()
doc["runs"].insert(0, dict(doc["runs"][0], workspace=str(bad), run="candidate-2", collection="prepared"))
ledger.write_text(yaml.safe_dump(doc))
result = cli("stop")
assert result.returncode == 1 and "candidate-2" in result.stderr, result
assert w.wait(timeout=8) == 0
stopped(obs)

setup()
# Bring just the launch deadline forward. No stop, progress call or subsequent CLI.
with patch.object(life, "_deadline", return_value=time.time() + 1.5):
    w = launch(obs)
assert w.wait(timeout=7) == 0
stopped(obs)
assert life._deadline({"delete_by": "1970-01-01"}) == 86400
print("UTC expiry works without a controller command")

setup()
# A controller that exits abruptly cannot take the detached watchdog with it.
pid = os.fork()
if pid == 0:
    try:
        launch(obs)
    except BaseException:
        os._exit(1)
    os._exit(0)
assert os.waitpid(pid, 0)[1] == 0
assert status(obs) == ("running", None)
assert cli("stop").returncode == 0
stopped(obs)
print("a restarted controller stops the previous run")

setup()
w = launch(obs)
# The first controller dies immediately after writing the inventory.
crash = subprocess.run([sys.executable, "-B", "-c",
    "import os,replay,replay_lifecycle; replay_lifecycle.stop_locked=lambda *a: os._exit(33); "
    "replay.main(['withdraw','D-15','--repo',replay.sys.argv[1]])", root])
assert crash.returncode == 33
assert cli("withdraw", "D-15").returncode == 0
assert w.wait(timeout=8) == 0
stopped(obs)
print("retry after durable withdrawal and before stop")

setup()
def racing(held, entry):
    global other
    other = subprocess.Popen([sys.executable, "-B", "tools/replay.py", "withdraw", "D-15", "--repo", root])
    time.sleep(0.2)
    assert other.poll() is None
    return stub(held, entry)

adapter = racing
w = launch(obs)
assert other.wait(timeout=10) == 0 and w.wait(timeout=8) == 0
stopped(obs)
try:
    launch("sre")
except SystemExit as exc:
    assert exc.code == 1
else:
    raise AssertionError("launched after withdrawal")
assert status("sre") == ("prepared", None)
print("launch and withdrawal serialize in either order")
PY

# Run the launcher on a real prepared workspace, without replacing store validation.
if git rev-parse --verify -q HEAD >/dev/null; then
  tools/tests/fixtures/replay/build.sh "$T/real"
  mkdir -p "$T/real/replay" "$T/real-store" "$T/runner"
  PYTHONPATH=tools python3 -B - "$T" <<'PY'
from pathlib import Path
import sys
from types import SimpleNamespace
from unittest.mock import patch
import subprocess

import yaml
import replay as r
import replay_lifecycle as life

base = Path(sys.argv[1]).resolve()
root = str(base / "real")
store = base / "real-store"
record = yaml.safe_load((base / "repo/replay/retention.yml").read_text())
record.update(store=str(store), withdrawn_ref=None, assessments=["observability"])
(base / "real/replay/retention.yml").write_text(yaml.safe_dump(record))
assert r.main(["snapshot", "--repo", root, "--input-commit", "input", "--reference-commit", "reference",
               "--reason-input", "before stage 4", "--reason-reference", "first confirmation",
               "--supplied", "F-001,F-002"]) == 0
assert r.main(["eligibility", "--repo", root]) == 0
sheet = store / "stage-4/eligibility.yml"
doc = yaml.safe_load(sheet.read_text())
truth = yaml.safe_load(Path("tools/tests/fixtures/replay/reference.yml").read_text())["findings"]
for row in doc["findings"]:
    row["eligibility"] = truth[row["id"]]["eligibility"]
    row["reason"] = None if row["eligibility"] == "eligible" else "stage 4 read"
sheet.write_text(yaml.safe_dump(doc, sort_keys=False))
assert r.main(["prepare", "--repo", root, "--arm", "candidate", "--kit-commit", "HEAD",
               "--runner", str(base / "runner")]) == 0
args = ["--repo", root]
refusal = subprocess.run([sys.executable, "tools/replay.py", "launch", "candidate-1", *args],
                         capture_output=True, text=True)
assert refusal.returncode == 1 and "preflight unavailable" in refusal.stderr, refusal
# The site adapter is the only double. It runs the real checks in the same
# process and cwd as the controlled worker, with a synthetic mount inventory.
workspace = base / "runner/observability-candidate-1"
home = base / "runner-home"
home.mkdir()
hidden = base / "runner-store"
worker = home / "started"
marker = workspace / ".git/replay-started"
gate = """
import os, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
import replay_preflight as gate
home, store, case = sys.argv[2:]
# Set the actual final worker environment, including on macOS where the
# runtime can add platform-specific names during Python startup.
os.environ.clear()
os.environ.update(HOME=home, PATH=os.defpath)
if case == "credential":
    os.environ["GITHUB_TOKEN"] = "private-marker"
if case == "incomplete":
    gate.check_workspace = lambda *a, **kw: None
if case == "error":
    raise RuntimeError("private-marker")
if case == "partial":
    os.write(1, b"P")
    sys.exit(0)
if case == "missing":
    sys.exit(0)
gate.run(["/bin/sh", "-c", 'test -z "${LD_LIBRARY_PATH-}" && : > "$HOME/started" && exec /bin/sleep 15'],
         tool="codex", servers={"mcp_servers": ("client",) if case == "server" else ()},
         repositories=(Path.cwd(),), store_roots=(Path(store),), credential_files=())
"""
a = SimpleNamespace(repo=root, assessment="observability", run="candidate-1", decisions=None,
                    kit=r.KIT, attest_model_only=True)


def runner(case):
    # Only the test interpreter needs its library path. The gate clears
    # its startup environment before checking the final worker environment.
    life.RUNNER = ["/usr/bin/env", "LD_LIBRARY_PATH=" + sys.base_prefix + "/lib",
                   sys.executable, "-I", "-B", "-c", gate, r.KIT + "/tools", str(home), str(hidden), case]


def refused(case="clean", reason="runner isolation"):
    runner(case)
    try:
        life.launch(a)
    except life.LifecycleError as exc:
        assert reason in str(exc) and "private-marker" not in str(exc), exc
    else:
        raise AssertionError(case)
    entry = life._ledger(root, a.assessment)[0]["runs"][0]
    assert entry["collection"] == "prepared" and entry["outcome"] is None
    assert entry["preflight"] == dict(result="refused", network_attested=True)
    assert not marker.exists() and not worker.exists()


assert life._ledger(root, a.assessment)[0]["runs"][0]["preflight"] == dict(result="refused", network_attested=False)

# Retry with attestation immediately after the unattested refusal. Expiry
# after both checks must update the ledger even though no run starts.
runner("clean")
original = life.preflight


def expire(*args):
    watcher = original(*args)
    retention_path.write_text(yaml.safe_dump(dict(record, delete_by="2000-01-01")))
    return watcher


retention_path = base / "real/replay/retention.yml"
with patch.object(life, "preflight", expire):
    try:
        life.launch(a)
    except SystemExit as exc:
        assert exc.code == 1
    else:
        raise AssertionError("expired leave allowed launch")
assert not worker.exists() and not marker.exists()
entry = life._ledger(root, a.assessment)[0]["runs"][0]
assert entry["collection"] == "prepared" and entry["outcome"] is None
assert entry["preflight"] == dict(result="refused", network_attested=True), entry["preflight"]
retention_path.write_text(yaml.safe_dump(record))

for case in ("credential", "server"):
    refused(case)
refused("incomplete", "workspace integrity")
for case in ("error", "missing", "partial"):
    refused(case, "incomplete runner check")
for name in ("stage-4/reference", "stage-4/reference-evidence.yml", "sre/stage-4/reference",
             "sre/stage-4/reference-evidence.yml", "sre/stage-4/snapshot", "sre/stage-4/eligibility.yml",
             "sre/stage-4/attribution.yml", "sre/stage-4/runs", "sre/stage-4/groups",
             "sre/stage-4/reviews", "sre/stage-4/report", "stage-4/runs"):
    target = hidden / name
    target.parent.mkdir(parents=True)
    target.write_text("synthetic")
    refused()
    target.unlink()
    for parent in target.parents:
        parent.rmdir()
        if parent == hidden:
            break
for name, extra in ((".git/config", b'[remote "client"]\n  url = /fixture/local\n'), (r.STATES[a.assessment], b"# changed\n"),
                    ("assessment/findings/prior.md", b"output")):
    path = workspace / name
    saved = path.read_bytes() if path.exists() else None
    path.write_bytes((saved or b"") + extra)
    refused(reason="runner isolation" if name == ".git/config" else "workspace integrity")
    if saved is None:
        path.unlink()
    else:
        path.write_bytes(saved)
frozen = workspace / "CLAUDE.md"
frozen.chmod(0o644)
refused(reason="workspace integrity")
frozen.chmod(0o444)
runner("clean")
watch = life.launch(a)
import time
for _ in range(100):
    if worker.exists():
        break
    time.sleep(.05)
assert worker.exists() and marker.exists()
assert life._ledger(root, a.assessment)[0]["runs"][0]["preflight"] == dict(result="passed", network_attested=True)
assert r.main(["stop", *args]) == 0 and watch.wait(timeout=8) == 0
run = r.read_ledger(root, "observability")[0]["runs"][0]
assert (run["outcome"], run["collection"]) == ("stopped", "discarded")
assert Path(run["workspace"]).is_dir()
print("real prepare, preflight refusal, stub launch and stop passed")
PY
fi
