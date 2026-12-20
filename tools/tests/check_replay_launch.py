# SPDX-License-Identifier: Apache-2.0
"""Run the offline fixture pipeline through the supervised worker (Replay 3.5a)."""
import os
from pathlib import Path
import subprocess
import sys
import time

import yaml
import replay
import replay_lifecycle

HERE = Path(__file__).resolve().parent
FIXTURE = HERE / "fixtures/replay"


def read(path):
    return yaml.safe_load(path.read_bytes())


def write(path, data):
    path.write_text(yaml.safe_dump(data, sort_keys=False))


def commit(repo, tag):
    return subprocess.check_output(["git", "-C", repo, "rev-parse", tag + "^{commit}"], text=True).strip()


def fill(stage, fixture):
    path = stage / "eligibility.yml"
    sheet = read(path)
    truth = read(fixture / "reference.yml")["findings"]
    sheet["findings"] = [row for row in sheet["findings"]
                         if row["id"] in truth and truth[row["id"]].get("class", "reference_finding")
                         in ("reference_finding", "supplied_finding")]
    for row in sheet["findings"]:
        row["eligibility"] = truth[row["id"]]["eligibility"]
        row["reason"] = None if row["eligibility"] == "eligible" else "depends on a stage 4 read"
    write(path, sheet)
    if fixture == FIXTURE / "combined":
        given = {row["id"]: row for row in read(fixture / "attribution.yml")["rows"]}
        path = stage / "attribution.yml"
        doc = read(path)
        for row in doc["rows"]:
            for key in ("type", "reason", "actor", "date"):
                row[key] = given[row["id"]][key]
        write(path, doc)


def command(repo, kind, cmd, *args):
    argv = [cmd, "--repo", str(repo), "--assessment", kind, *map(str, args)]
    status = replay.main(argv)
    assert status == 0, (argv, status)


def launch(repo, kind, kit, expected, stub):
    name = expected["run"]
    base = repo.parent / f"{kind}-{name}"
    runner, home = base / "runner", base / "home"
    runner.mkdir(parents=True)
    home.mkdir()
    workspace = runner / f"{kind}-{name}"
    ledger = repo / replay.LEDGERS[kind]
    command(repo, kind, "prepare", "--runner", runner, "--kit", kit,
            "--arm", expected["arm"], "--kit-commit", commit(kit, "HEAD"))
    prepared = read(ledger)
    entry = prepared["runs"][-1]
    assert prepared["assessment"] == entry["assessment"] == kind
    assert entry["run"] == name and entry["workspace"] == str(workspace)
    assert entry["collection"] == "prepared" and entry["outcome"] is None

    # setup-python on Linux needs its libpython to bootstrap the adapter.
    replay_lifecycle.RUNNER = ["/usr/bin/env", "LD_LIBRARY_PATH=" + sys.base_prefix + "/lib",
                               sys.executable, "-B", str(HERE / "replay_smoke_adapter.py"), str(home), str(stub)]
    command(repo, kind, "launch", name, "--kit", kit, "--attest-model-only")
    # launch returns asynchronously. Only the watchdog remains a direct child.
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        try:
            pid, status = os.waitpid(-1, os.WNOHANG)
        except ChildProcessError:
            # Popen may have reaped a fast child when the CLI dropped its handle.
            break
        if pid:
            assert status == 0, status
            break
        time.sleep(0.05)
    else:
        replay.main(["stop", "--repo", str(repo)])
        raise AssertionError(f"watchdog still running for {workspace}")

    entry.update(collection="running", outcome=expected["outcome"],
                 preflight=dict(result="passed", network_attested=True))
    assert read(ledger) == prepared, read(ledger)
    assert (workspace / ".git/replay-started").exists()
    try:
        os.kill(int((home / "worker.pid").read_text()), 0)
    except ProcessLookupError:
        pass
    else:
        raise AssertionError(f"live worker for {workspace}")
    return workspace


def check_outputs(workspace, kind, stub):
    other = "observability" if kind == "sre" else "sre"
    assert not (workspace / replay.STATES[other]).exists()
    assert not (workspace / replay.STATES[other]).with_name("stage-4-notes.md").exists()
    assert (workspace / "transcript.md").read_text() == "synthetic\n"
    for path in stub.rglob("*"):
        if path.is_file():
            assert (workspace / path.relative_to(stub)).read_bytes() == path.read_bytes(), path


def smoke(root, engagement, kinds, decision, after_launch=None):
    """Hand off finished workspaces and fixture expectations before shell cleanup."""
    repo, store = root / engagement / "repo", root / engagement / "store"
    store.mkdir(parents=True)
    subprocess.run([FIXTURE / "build.sh", "--engagement", engagement, repo], check=True)
    (repo / "replay").mkdir(exist_ok=True)
    write(repo / "replay/retention.yml",
          dict(decision_ref=decision, store=str(store), environment="offline", model_provider="synthetic",
               responsible="fixture", data_categories=["findings"], delete_by="2099-12-01",
               withdrawn_ref=None, assessments=list(kinds)))
    if engagement == "combined":
        data = read(FIXTURE / "combined/attribution-input.yml")
        for row in data["rows"]:
            row["creation_commit"] = commit(repo, row["creation_commit"])
        (store / "sre").mkdir()
        write(store / "sre/attribution-input.yml", data)

    runs = []
    for kind in kinds:
        other = "observability" if kind == "sre" else "sre"
        untouched = [repo / replay.MANIFESTS[other], repo / replay.LEDGERS[other]]
        before = [path.read_bytes() if path.exists() else None for path in untouched]
        fixture = FIXTURE if kind == "observability" else FIXTURE / engagement
        prefix = "sre-" if fixture == FIXTURE / "combined" else ""
        command(repo, kind, "snapshot", "--input-commit", prefix + "input",
                "--reference-commit", prefix + "reference", "--reason-input", "before stage 4",
                "--reason-reference", "confirmed stage 4", *([] if prefix else ["--supplied", "F-001,F-002"]))
        command(repo, kind, "verify")
        command(repo, kind, "eligibility")
        fill(store / replay.store_folder(kind), fixture)
        for expected in read(fixture / "stub/runs.yml")["runs"]:
            if expected["arm"] == "baseline":
                stub = fixture / "stub" / expected["run"]
                workspace = launch(repo, kind, root / "kit", expected, stub)
                runs.append((kind, workspace, expected, stub))
        assert [path.read_bytes() if path.exists() else None for path in untouched] == before
    # Check at the end so a later launch cannot silently overwrite an earlier run.
    assert len(runs) == (3 if engagement == "combined" else 2)
    for kind, workspace, expected, stub in runs:
        check_outputs(workspace, kind, stub)
        print(engagement, kind, expected["run"], expected["outcome"])
    if after_launch:
        after_launch(repo, store, root / "kit", runs)


if __name__ == "__main__":
    root = Path(sys.argv[1]).resolve()
    smoke(root, "observability", ("observability",), "D-14")
    smoke(root, "sre", ("sre",), "D-11")
    smoke(root, "combined", ("observability", "sre"), "D-22")
