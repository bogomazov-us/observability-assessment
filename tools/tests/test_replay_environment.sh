#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
PYTHONPATH=tools python3 - <<'PY'
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
import subprocess

from replay_environment import check_environment

marker = "synthetic-private-marker"


def refuse(**changes):
    reasons = check_environment(**{**inputs, **changes})
    assert isinstance(reasons, tuple) and reasons, changes.keys()
    assert all(isinstance(reason, str) and marker not in reason and str(root) not in reason
               for reason in reasons)


for assessment, arm, tool, key in (("observability", "baseline", "claude", "mcpServers"),
                                   ("sre", "candidate", "codex", "mcp_servers")):
    with TemporaryDirectory() as tmp:
        root = Path(tmp).resolve()
        home = root / "home"
        context = home / ("." + tool)
        context.mkdir(parents=True)
        run = arm + "-1"
        workspace = root / "runner" / f"{assessment}-{run}"
        workspace.mkdir(parents=True)
        git = workspace / ".git"
        for folder in ("objects", "refs/heads"):
            (git / folder).mkdir(parents=True)
        (git / "HEAD").write_text("ref: refs/heads/main\n")
        config = git / "config"
        config.write_text("[core]\n\tbare = false\n")
        store = root / "store"
        inputs = dict(assessment=assessment, arm=arm, run=run, workspace=workspace,
                      home=home, environment_names=("HOME", "PATH"), credential_files=(),
                      tool=tool, servers={key: ()}, repositories=(workspace,),
                      store_roots=(store,), network_attested=True)
        assert check_environment(**inputs) == ()
        for name in inputs:
            refuse(**{name: None})
        for name in ("AWS_ACCESS_KEY_ID", "GITHUB_TOKEN", "KUBECONFIG", marker):
            refuse(environment_names=("HOME", name))
        refuse(network_attested=1)
        refuse(network_attested=False)
        refuse(credential_files=(root / marker,))
        refuse(tool=marker)
        refuse(servers={})
        refuse(servers={key: (marker,)})
        refuse(servers={key: (), "unknown": ()})
        refuse(repositories=(workspace, root / marker))
        refuse(store_roots=())
        refuse(run="baseline-2")
        with patch("replay_environment.subprocess.run", side_effect=subprocess.TimeoutExpired(marker, 5)):
            refuse()
        with config.open("a") as stream:
            stream.write(f'[remote "{marker}"]\n\turl = ../local\n')
        refuse()
        config.write_text("[include]\\n\\tpath = ../missing\\n")
        refuse()
        config.write_text("invalid [\n")
        refuse()
        config.write_text("[core]\n\tbare = false\n")
        for path in (home / ".netrc", home / ".git-credentials", context / "auth.json"):
            path.touch()
            refuse()
            path.unlink()
        for name in ("memory", "sessions"):
            path = context / name
            path.touch()
            assert check_environment(**inputs) == ()
            path.write_text(marker)
            refuse()
            path.unlink()
            path.mkdir()
            (path / marker).touch()
            refuse()
            (path / marker).unlink()
            path.rmdir()
        sibling = workspace.parent / (assessment + "-candidate-2")
        sibling.mkdir()
        refuse()
        sibling.rmdir()
        store.symlink_to(root / "missing")
        refuse()
        store.unlink()
        store.mkdir()
        assert check_environment(**inputs) == ()
        for prefix in ("stage-4", "sre/stage-4"):
            for leaf in ("reference/F-001.md", "reference-evidence.yml", "snapshot/input",
                         "eligibility.yml", "attribution.yml", "runs/baseline-2/output",
                         "groups.yml", "reviews/one", "report.md"):
                with TemporaryDirectory(dir=root) as export:
                    partial = Path(export)
                    item = partial / prefix / leaf
                    item.parent.mkdir(parents=True)
                    item.touch()
                    refuse(store_roots=(store, partial))
        assert check_environment(**inputs) == ()
print("✓ isolated replay environments for both assessments")
PY
