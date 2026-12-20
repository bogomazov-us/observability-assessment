# SPDX-License-Identifier: Apache-2.0
"""Synthetic site adapter for the offline smoke test. No host isolation is installed."""
import os
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import replay_preflight

home, stub = map(Path, sys.argv[1:])
os.environ.clear()
os.environ.update(HOME=str(home), PATH=os.defpath)
# Model only the fixture boundary. The synthetic store mount is absent.
# The real gate checks cwd and the prepared tree before exec'ing the worker.
worker = """
set -eu
echo "$$" > "$HOME/worker.pid"
printf '?'
test "$(dd bs=1 count=1 2>/dev/null)" = +
cp -R "$1/assessment" .
echo synthetic > transcript.md
if grep -Fq '**Blocked.**' "$2"; then exit 2; fi
"""
notes, = stub.rglob("stage-4-notes.md")
replay_preflight.run(
    ["/bin/sh", "-c", worker, "worker", str(stub), str(notes.relative_to(stub))],
    tool="claude", servers={"mcpServers": ()}, credential_files=(),
    repositories=(Path.cwd(),), store_roots=(home.parent / "unmounted-store",))
