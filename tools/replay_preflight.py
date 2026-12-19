# SPDX-License-Identifier: Apache-2.0
"""Trusted runner entry point. Call inside the fixed boundary before starting the agent.

The site adapter sets the final environment and working directory and supplies
the complete inventories described by replay_environment. Keep the boundary
and workspace exclusive until exec. Only the supervisor can grant permission.
"""
import json
import os
from pathlib import Path
import sys

from replay_environment import check_environment
from replay_workspace import check_workspace


def check(request, *, tool, servers, credential_files, repositories, store_roots):
    workspace = Path.cwd()
    if str(workspace) != request["workspace"]:
        return b"W"
    identity = {key: request[key] for key in ("assessment", "arm", "run")}
    environment = check_environment(
        **identity, workspace=workspace, home=Path(os.environ["HOME"]),
        environment_names=tuple(os.environ), tool=tool, servers=servers,
        credential_files=credential_files, repositories=repositories, store_roots=store_roots,
        network_attested=request["network_attested"])
    if environment != ():
        return b"E"
    integrity = check_workspace(workspace, **identity, expected=request["expected"])
    return b"P" if integrity == () else b"W"


def run(argv, **inventory):
    """Replace this process with the approved worker only after a second permit."""
    try:
        if not argv or not all(isinstance(x, str) and x and "\0" not in x for x in argv) or not os.path.isabs(argv[0]):
            raise ValueError
        if not os.path.isfile(argv[0]) or not os.access(argv[0], os.X_OK, effective_ids=True):
            raise ValueError
        request = json.loads(sys.stdin.buffer.readline())
        verdict = check(request, **inventory)
    except Exception:
        verdict = b"X"
    os.write(1, b"replay-v1:" + verdict + b"\n")
    if verdict != b"P" or os.read(0, 1) != b"+":
        raise SystemExit(1)
    os.execv(argv[0], argv)
