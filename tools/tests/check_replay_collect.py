# SPDX-License-Identifier: Apache-2.0
"""Exercise collect on the real workspaces built by test_replay_prepare.sh."""
import contextlib
import datetime
import io
import json
import os
from pathlib import Path
import shutil
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch

import yaml
import replay as r
import replay_lifecycle as life
import replay_collect


def check_nested_retry():
    # No files directly under client/ would otherwise force a directory flush.
    with TemporaryDirectory() as tmp:
        base = Path(tmp).resolve()
        parent = base / ".candidate-1.partial/client"
        data = {"client/assessment/engagement-state.yml": b"state", "collection.json": b"receipt"}
        sync = os.fsync

        def fail_nested(fd):
            if (parent / "assessment").exists() and os.path.samestat(os.fstat(fd), parent.stat()):
                raise OSError("nested directory sync failed")
            sync(fd)

        def stage():
            replay_collect._stage(str(base), "candidate-1", data, {}, lambda full=False: None)

        with patch.object(os, "fsync", fail_nested):
            for _ in range(2):
                try:
                    stage()
                except OSError as exc:
                    assert "nested directory sync failed" in str(exc), exc
                else:
                    raise AssertionError("published after a failed directory flush")
                assert not (base / "candidate-1").exists()
        stage()
        for path, content in data.items():
            assert (base / "candidate-1" / path).read_bytes() == content




repo, kit, fixture = sys.argv[1:]
kind = "observability" if fixture == "stub" else "sre"
name = "candidate-1"
ledger = Path(repo, r.LEDGERS[kind])
inventory = Path(repo, r.INVENTORY)
registration = inventory.read_bytes()
doc = yaml.safe_load(ledger.read_bytes())
entry = doc["runs"][0]
assert entry["run"] == name
work = Path(entry["workspace"])
store = Path(yaml.safe_load(Path(repo, "replay/retention.yml").read_bytes())["store"])
runs = store / r.store_folder(kind) / "runs"
final = runs / name
args = ["collect", name, "--assessment", kind, "--repo", repo, "--kit", kit]
day = datetime.date(2027, 7, 17)


def invoke(status, reason="", argv=args):
    output = io.StringIO()
    with contextlib.redirect_stderr(output), contextlib.redirect_stdout(output):
        with patch.object(r, "today_utc", lambda: day):
            result = r.main(argv)
    assert result == status and reason in output.getvalue(), output.getvalue()


invoke(1, "finished run")
invoke(1, "unknown run", ["collect", "../candidate-1", *args[2:]])
entry.update(outcome="stopped", collection="discarded")
ledger.write_text(yaml.safe_dump(doc))
invoke(1, "finished run")
entry.update(outcome="blocked" if kind == "observability" else "completed", collection="running",
             preflight=dict(result="passed", network_attested=True))
ledger.write_text(yaml.safe_dump(doc))
before = ledger.read_bytes()
(work / ".git/replay-started").touch()
stub = Path(__file__).parent / "fixtures/replay" / fixture / name
shutil.copytree(stub, work, dirs_exist_ok=True)
(work / "transcript.md").write_text("synthetic")
if fixture == "combined/stub":
    (work / "assessment/findings/F-001.md").unlink()
bad = work / "assessment/findings"
for path in (bad / "unexpected.md", work / "unknown", work / ".git/unknown", bad / "..\\escape"):
    path.touch()
    invoke(1, "unknown workspace file")
    path.unlink()
link = bad / "F-901.md"
link.symlink_to(ledger)
invoke(1, "unsafe")
link.unlink()
os.link(ledger, link)
invoke(1, "unsafe")
link.unlink()
runs.symlink_to(work)
invoke(1, "symbolic link")
runs.unlink()
assert ledger.read_bytes() == before and not final.exists()

# A UTC rollover after the first staged file leaves no collected result.
write = r.write_at


def expire(*args):
    global day
    write(*args)
    day = datetime.date(2027, 11, 1)


with patch.object(r, "write_at", expire):
    invoke(1, "expired during collection")
assert (runs / f".{name}.partial").is_dir() and work.exists() and ledger.read_bytes() == before
invoke(1, str(work), ["purge-check", "--repo", repo])
invoke(1, str(store), ["purge-check", "--repo", repo])
day = datetime.date(2027, 7, 17)
with patch.object(life, "_publish", side_effect=OSError("interrupted after rename")):
    invoke(1, "interrupted after rename")
assert ledger.read_bytes() == before and work.exists() and list(runs.iterdir()) == [final]
saved = (final / "transcript.md").read_bytes()
(final / "transcript.md").write_text("other")
invoke(1, "output bytes differ")
assert ledger.read_bytes() == before and work.exists()
(final / "transcript.md").write_bytes(saved)
# A rollover during the final ledger read must prevent the status change.
read_ledger = life._ledger
reads = 0


def expire_on_recheck(*args):
    global day, reads
    result = read_ledger(*args)
    reads += 1
    if reads == 2:
        day = datetime.date(2027, 11, 1)
    return result


with patch.object(life, "_ledger", expire_on_recheck):
    invoke(1, "expired during collection")
assert reads == 2 and ledger.read_bytes() == before and work.exists()
day = datetime.date(2027, 7, 17)
publish = life._publish


def tamper_after_commit(*args):
    publish(*args)
    (final / "transcript.md").write_text("changed")


if fixture == "stub":
    check_nested_retry()
    # The renamed ledger is visible but not durable. Retrying while the
    # directory flush still fails must not start cleanup.
    sync = os.fsync
    failures = 0

    def fail_directory(fd):
        global failures
        if os.path.samestat(os.fstat(fd), ledger.parent.stat()):
            failures += 1
            raise OSError("ledger directory sync failed")
        sync(fd)

    with patch.object(os, "fsync", fail_directory):
        invoke(1, "cannot be flushed")
        assert yaml.safe_load(ledger.read_bytes())["runs"][0]["collection"] == "collected"
        invoke(1, "cannot be flushed")
    assert failures == 2 and (work / "transcript.md").read_bytes() == saved
    (final / "transcript.md").write_text("changed")
    invoke(1, "publication or workspace changed")
else:
    with patch.object(life, "_publish", tamper_after_commit):
        invoke(1, "publication or workspace changed")
assert work.exists() and (work / "transcript.md").read_bytes() == saved
(final / "transcript.md").write_bytes(saved)
with patch.object(r, "remove_tree", return_value=["busy"]):
    invoke(1, "cleanup incomplete")
assert work.exists() and inventory.read_bytes() == registration
entry["collection"] = "collected"
assert yaml.safe_load(ledger.read_bytes()) == doc
invoke(0)
invoke(0)
assert not work.exists() and inventory.read_bytes() == registration
assert list(runs.iterdir()) == [final] and saved == b"synthetic"
assert not any((final / p).exists() for p in ("kit", "CLAUDE.md", ".git"))
for p in stub.rglob("*"):
    rel = p.relative_to(stub)
    if fixture == "combined/stub" and str(rel) == "assessment/findings/F-001.md":
        assert not (final / rel).exists()
    elif p.is_file():
        assert (final / rel).read_bytes() == p.read_bytes(), rel
if fixture == "combined/stub":
    changes = json.loads((final / "collection.json").read_bytes())["findings"]
    assert changes["assessment/findings/F-006.md"] == "changed"
    assert changes["assessment/findings/F-001.md"] == "dropped"
    assert changes["assessment/findings/F-002.md"] == "kept"
print(f"✓ collect {fixture} passed")
