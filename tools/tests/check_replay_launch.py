# SPDX-License-Identifier: Apache-2.0
"""Run the offline fixture pipeline through grouping (Replay 4.2b.2)."""
import hashlib
import json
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
            "--arm", expected["arm"], "--kit-commit", commit(kit, expected["arm"]))
    prepared = read(ledger)
    entry = prepared["runs"][-1]
    assert prepared["assessment"] == entry["assessment"] == kind
    assert entry["run"] == name and entry["workspace"] == str(workspace)
    assert entry["arm"] == expected["arm"] and entry["kit_version"] == expected["harness"]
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
            stub = fixture / "stub" / expected["run"]
            workspace = launch(repo, kind, root / "kit", expected, stub)
            runs.append((kind, workspace, expected, stub))
        assert [path.read_bytes() if path.exists() else None for path in untouched] == before
    # Check at the end so a later launch cannot silently overwrite an earlier run.
    assert len(runs) == {"observability": 4, "sre": 3, "combined": 6}[engagement]
    for kind, workspace, expected, stub in runs:
        check_outputs(workspace, kind, stub)
        print(engagement, kind, expected["run"], expected["outcome"])
    if after_launch:
        after_launch(repo, store, root / "kit", runs)


def check_publication(final, kind, expected, stub):
    outputs = {str(path.relative_to(stub)): path.read_bytes() for path in stub.rglob("*") if path.is_file()}
    outputs["transcript.md"] = b"synthetic\n"
    assert {str(path.relative_to(final)) for path in final.rglob("*") if path.is_file()} == {
        *outputs, "collection.json"}, final
    for path, data in outputs.items():
        assert (final / path).read_bytes() == data, final / path
    receipt = json.loads((final / "collection.json").read_bytes())
    assert receipt["sha256"] == {path: hashlib.sha256(data).hexdigest() for path, data in outputs.items()}
    assert receipt["assessment"] == kind and receipt["run"] == expected["run"]
    assert receipt["outcome"] == expected["outcome"]
    assert receipt["context"] == expected.get("context", {})
    assert receipt["findings"] == {f"assessment/findings/{fid}.md": status
                                   for fid, status in (expected["supplied"] | receipt["context"]).items()}
    assert receipt["would_check"] == ["not new" if c.startswith("E-") else c for c in expected["would_check"]]
    assert [(q["qid"], q["asked_again"]) for q in receipt["would_ask"]] == [
        (qid, group == "old") for group in ("new", "old") for qid in expected["would_ask"][group]]


def collect(repo, store, kit, runs):
    kinds = {kind for kind, *_ in runs}
    ledgers = {kind: read(repo / replay.LEDGERS[kind]) for kind in kinds}
    for kind, doc in ledgers.items():
        assert [row["run"] for row in doc["runs"]] == [e["run"] for k, _, e, _ in runs if k == kind]
    for kind, workspace, expected, _ in runs:
        command(repo, kind, "collect", expected["run"], "--kit", kit)
        assert not workspace.exists(), workspace
        entry = next(row for row in ledgers[kind]["runs"] if row["run"] == expected["run"])
        entry["collection"] = "collected"
        for assessment, doc in ledgers.items():
            assert read(repo / replay.LEDGERS[assessment]) == doc, (assessment, expected["run"])
    for kind, doc in ledgers.items():
        published = store / replay.store_folder(kind) / "runs"
        assert {p.name for p in published.iterdir()} == {row["run"] for row in doc["runs"]}
    for kind, _, expected, stub in runs:
        check_publication(store / replay.store_folder(kind) / "runs" / expected["run"], kind, expected, stub)


def group(repo, store, kit, runs):
    collect(repo, store, kit, runs)
    for kind in sorted({kind for kind, *_ in runs}):
        command(repo, kind, "group")
        folder = store / replay.store_folder(kind) / "groups"
        completed = {e["run"]: e for k, _, e, _ in runs if k == kind and e["outcome"] == "completed"}
        assert {path.name for path in folder.iterdir()} == {name + ".md" for name in completed}
        for name, expected in completed.items():
            text = (folder / (name + ".md")).read_text()
            sections = text.split("\n## Group ")[1:]
            assert len(sections) == len(expected["groups"])
            for section, wanted in zip(sections, expected["groups"], strict=True):
                assert section.splitlines()[0].endswith(f"`{wanted['shape']}`")
                flags = ", ".join(f"`{flag}`" for flag in sorted(wanted["flags"])) or "none"
                assert f"Flags: {flags}\n" in section
                for side in ("reference", "replay"):
                    assert section.count(f"### {side} ") == len(wanted[side])
                    for fid in wanted[side]:
                        assert f"### {side} `{fid}`" in section


def fixtures(root, after_launch=group):
    """A later stage can call collect in its callback, then read the verified publications."""
    smoke(root, "observability", ("observability",), "D-14", after_launch)
    smoke(root, "sre", ("sre",), "D-11", after_launch)
    smoke(root, "combined", ("observability", "sre"), "D-22", after_launch)


if __name__ == "__main__":
    fixtures(Path(sys.argv[1]).resolve())
