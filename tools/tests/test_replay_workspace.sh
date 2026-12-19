#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PY'
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import replay
import replay_instructions
from replay_workspace import check_workspace, expectations

# Root can write through 0444. Exercise the actual unprivileged runner view.
if os.geteuid() == 0:
    os.setgroups([])
    os.setgid(65534)
    os.setuid(65534)


def exercise(root, assessment, combined, arm):
    state = replay.STATES[assessment]
    run = arm + "-1"
    original = f"assessment: {assessment}\nstages:\n  - number: 4\n    status: pending\n".encode()
    questions = "assessment/owner-questions.md"
    finding = "assessment/findings/supplied.md"
    context = "assessment/findings/context.md"
    snapshot = {state: ("state", original), questions: ("register", b"questions"),
                "inputs/register.md": ("register", b"frozen")}
    if combined:
        snapshot.update({finding: ("supplied_finding", b"supplied"), context: ("context_finding", b"context")})
    files = [{"path": p, "class": kind, "sha256": replay.sha256(data)} for p, (kind, data) in snapshot.items()]
    manifest = dict(assessment=assessment, state=state, snapshot=dict(files=files))
    kit = dict(commit="commit", tree="tree", files=[("bin/run", "100755", b"script"), ("README.md", "100644", b"kit")])
    identity = dict(assessment=assessment, arm=arm, run=run)
    entry = dict(**identity, kit_commit="commit", kit_tree="tree")
    expected = json.loads(json.dumps(expectations(manifest, original, kit, entry)))
    for bad in [(manifest, original+b" ", kit, entry), (manifest, original, kit, dict(entry, kit_tree="other"))]:
        try:
            expectations(*bad)
        except ValueError:
            pass
        else:
            raise AssertionError("accepted mismatched source")

    def place(path, data, mode):
        target = root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        target.chmod(mode)

    for path, (_, data) in snapshot.items():
        if path == state:
            data = original.replace(b"pending", b"draft") + f"replay:\n  arm: {arm}\n  run: {run}\n".encode()
        place(path, data, 0o444 if path == "inputs/register.md" else 0o644)
    for folder in ("assessment/findings", ".git/objects/info", ".git/objects/pack", ".git/refs/heads", ".git/refs/tags"):
        (root / folder).mkdir(parents=True, exist_ok=True)
    place(".git/HEAD", b"ref: refs/heads/main\n", 0o644)
    place(".git/config", replay.GIT_CONFIG, 0o644)
    place("CLAUDE.md", replay_instructions.render(assessment, state).encode(), 0o444)
    place("kit/bin/run", b"script", 0o555)
    place("kit/README.md", b"kit", 0o444)
    for path in ("kit", "kit/bin"):
        (root / path).chmod(0o555)

    def check(**changes):
        return check_workspace(root, **dict(identity, expected=expected) | changes)

    def refuse(**changes):
        result = check(**changes)
        assert isinstance(result, tuple) and result and "private" not in str(result), result

    try:
        assert check() == (), check()
        inputs = root / "inputs"
        saved_mode = inputs.stat().st_mode & 0o777
        try:
            inputs.chmod(0o555)
            assert check() == ()
        finally:
            inputs.chmod(saved_mode)
        # Files can remain writable even when the runner cannot create a
        # finding, replace state, or commit to the prepared local repository.
        for folder in (root / "assessment/findings", root / ".git/objects",
                       root / ".git", root / ".git/refs", root / ".git/refs/heads", root / "assessment",
                       (root / state).parent):
            saved_mode = folder.stat().st_mode & 0o777
            try:
                for mode in (0o555, 0o666):
                    folder.chmod(mode)
                    assert not os.access(folder, os.W_OK | os.X_OK, effective_ids=True)
                    refuse()
            finally:
                folder.chmod(saved_mode)
            assert check() == ()
        refuse(assessment="sre" if assessment == "observability" else "observability")
        refuse(run=arm+"-2")
        refuse(expected=None)
        with patch("os.open", side_effect=OSError("private")):
            refuse()
        for path in [*snapshot, "CLAUDE.md", "kit/bin/run", "kit/README.md", ".git/config"]:
            target = root / path
            data, mode = target.read_bytes(), target.stat().st_mode & 0o777
            target.chmod(0o444 if mode == 0o644 else 0o644)
            refuse()
            target.chmod(0o644)
            target.write_bytes(data + b"# private\n")
            target.chmod(mode)
            refuse()
            assert target.read_bytes() == data + b"# private\n"
            target.chmod(0o644)
            place(path, data, mode)
        for path in ("assessment/findings/private.md", "assessment/progress.md", ".git/refs/heads/private"):
            place(path, b"private", 0o644)
            refuse()
            (root / path).unlink()
        for path in (questions, "assessment/findings"):
            target = root / path
            saved = root.parent / "private"
            target.rename(saved)
            refuse()
            target.symlink_to(saved)
            refuse()
            target.unlink()
            saved.rename(target)
        os.link(root / questions, root.parent / "private")
        refuse()
        (root.parent / "private").unlink()
        assert check() == ()
    finally:
        for path in ("kit", "kit/bin"):
            (root / path).chmod(0o755)


for case in [("observability", False, "baseline"), ("sre", False, "candidate"),
             ("sre", True, "baseline"), ("observability", True, "candidate")]:
    with TemporaryDirectory() as tmp:
        exercise(Path(tmp).resolve() / "workspace", *case)
print("workspace preflight passed")
PY
