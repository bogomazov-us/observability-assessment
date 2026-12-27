#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# The original stage 4 entry point, before any model receives the prompt.
set -euo pipefail
cd "$(dirname "$0")/../.."
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@replay GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@replay
python3 - <<'PY'
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory

import yaml


def git(*args):
    return run(["git", "-C", repo, *args], check=True, capture_output=True, text=True).stdout.strip()


def commit():
    git("add", "-A")
    git("commit", "-qm", "Synthetic stage transition")


def prompt(kind, error=None):
    before = git("rev-parse", "HEAD")
    existing = record.read_bytes() if record.exists() else None
    p = run(["tools/agent/prompt.sh", "--assessment", kind, "--replay", repo, "4"],
            capture_output=True, text=True)
    assert git("rev-parse", "HEAD") == before
    if error:
        assert p.returncode == 1 and error in p.stderr and not p.stdout, p
        assert (record.read_bytes() if record.exists() else None) == existing
    else:
        assert p.returncode == 0 and p.stdout.startswith("# "), p.stderr
    assert not list(store.iterdir())


def edit(path, number, **values):
    doc = yaml.safe_load(path.read_text())
    next(s for s in doc["stages"] if s["number"] == number).update(values)
    path.write_text(yaml.safe_dump(doc))


for mode in ("observability", "sre", "combined"):
    with TemporaryDirectory() as tmp:
        repo, store = Path(tmp) / "engagement", Path(tmp) / "store"
        store.mkdir()
        run(["tools/tests/fixtures/replay/build.sh", "--engagement", mode, repo], check=True)
        git("checkout", "-q", "input")
        work = repo / "assessment"
        obs, sre = work / "engagement-state.yml", work / "sre/engagement-state.yml"
        kind = "sre" if mode == "sre" else "observability"
        state = sre if kind == "sre" else obs
        if mode == "combined":
            git("checkout", "sre-input", "--", "assessment/sre")
            doc = yaml.safe_load(obs.read_text())
            doc["scope"]["combined"] = True
            obs.write_text(yaml.safe_dump(doc))
        git("checkout", "leave", "--", "decisions.md")
        record = repo / ".git/replay-checkpoint.yml"
        (repo / "replay").mkdir()
        types = ["observability", "sre"] if mode == "combined" else [kind]
        (repo / "replay/retention.yml").write_text(yaml.safe_dump(dict(
            decision_ref=git("log", "-1", "--format=%s", "leave").split("(")[-1].rstrip(")"),
            assessments=types, store=str(store), environment="isolated runner", model_provider="approved",
            responsible="lead", data_categories=["findings"], delete_by="2099-08-31", withdrawn_ref=None)))
        commit()
        clean = git("rev-parse", "HEAD")
        # Ignored permissions can look clean but must be part of the checked commit.
        git("rm", "--cached", "replay/retention.yml")
        (repo / ".git/info").mkdir(exist_ok=True)
        (repo / ".git/info/exclude").write_text("replay/retention.yml\n")
        commit()
        prompt(kind, "commit the current replay/retention.yml")
        git("checkout", "-q", clean)
        other = sre if mode == "combined" else state
        for flag in ("assume-unchanged", "skip-worktree"):
            git("update-index", "--" + flag, str(other.relative_to(repo)))
            edit(other, 4, status="draft")
            prompt(kind, "cannot verify a working tree")
            git("update-index", "--no-" + flag, str(other.relative_to(repo)))
            git("checkout", "--", str(other))
        # Metadata, outputs and acceptance must all be clean in the same commit.
        edit(other, 3, decision_ref="D-999999")
        commit()
        prompt(kind, "absent in the committed register")
        git("checkout", clean, "--", str(other))
        ref = next(s for s in yaml.safe_load(other.read_text())["stages"] if s["number"] == 3)["decision_ref"]
        register = repo / "decisions.md"
        row = next(line for line in register.read_text().splitlines() if line.startswith(f"| {ref} |"))
        register.write_text(register.read_text().replace(row, row + "\n" + row))
        commit()
        prompt(kind, "duplicate in the committed register")
        git("checkout", clean, "--", "decisions.md")
        edit(other, 3, status="draft")
        commit()
        prompt(kind, "RB07")
        git("checkout", clean, "--", str(other))
        prompt(kind, "uncommitted")
        edit(other, 4, status="draft")
        commit()
        prompt(kind, "RS05")
        for field in ("agent", "harness", "reviews"):
            git("checkout", clean, "--", str(other))
            edit(other, 4, **{field: ["review"] if field == "reviews" else "recorded"})
            commit()
            prompt(kind, "RS05")
        git("checkout", "-q", clean)
        log = other.parent / "progress/stage-4.md"
        log.parent.mkdir(exist_ok=True)
        log.write_text("started")
        prompt(kind, "uncommitted")
        (repo / ".git/info").mkdir(exist_ok=True)
        (repo / ".git/info/exclude").write_text("stage-4.md\n")
        prompt(kind, "RS04")
        git("add", "-f", str(log))
        commit()
        prompt(kind, "RS04")
        assert log.read_text() == "started"
        git("checkout", "-q", clean)
        prompt(kind)
        assert git("status", "--porcelain") == ""
        scopes = yaml.safe_load(record.read_text())["scopes"]
        assert set(scopes) == set(types)
        for scope in types:
            path = sre if scope == "sre" else obs
            assert scopes[scope] == dict(state=str(path.relative_to(repo)), commit=clean,
                                          tree=git("rev-parse", "HEAD^{tree}"))
        inode = record.stat().st_ino
        prompt(types[-1])
        assert record.stat().st_ino == inode
        edit(state, 4, status="draft")
        prompt(kind, "uncommitted")
        git("checkout", "--", str(state))
        git("checkout", "sre-reference" if mode == "combined" else "reference", "--", "assessment")
        commit()
        if mode == "combined":
            attr = yaml.safe_load(Path("tools/tests/fixtures/replay/combined/attribution-input.yml").read_text())
            for row in attr["rows"]:
                row["creation_commit"] = git("rev-parse", row["creation_commit"] + "^{commit}")
            (store / "sre").mkdir(exist_ok=True)
            for folder in (store, store / "sre"):
                (folder / "attribution-input.yml").write_text(yaml.safe_dump(attr))
        supplied = [] if mode == "combined" else ["--supplied", "F-001,F-002"]
        for kind in types:
            run(["tools/replay.py", "snapshot", "--repo", repo, "--assessment", kind,
                 "--input-commit", scopes[kind]["commit"], "--reference-commit", "HEAD",
                 "--reason-input", "verified checkpoint", "--reason-reference", "first confirmation",
                 *supplied], check=True, stdout=-1)
        print("✓ original stage 4 checkpoint", mode)
PY
