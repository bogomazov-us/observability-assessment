# SPDX-License-Identifier: Apache-2.0
"""Prepared workspace preflight for launch (#150).

Outside the runner call expectations with the verified manifest, original
state bytes, kit_at result and prepared ledger entry. Abort on any error.
Pass only its return value via a trusted channel, never the store, ledger,
manifest or a file supplied by the workspace. Run check_workspace as the
agent's user in its mount namespace, with the canonical absolute workspace
path and the selected ledger identity. Keep the tree quiescent until launch.
"""
import errno
import os
import posixpath
import stat

import yaml

import replay
import replay_instructions


def expectations(manifest, state: bytes, kit, entry):
    """Build a JSON-compatible tree of directories and [mode, SHA-256] leaves."""
    assessment, arm, run = (entry[key] for key in ("assessment", "arm", "run"))
    match = replay.RUN_OF.fullmatch(run)
    if (not match or match[1] != arm or assessment not in replay.TYPES
            or manifest["assessment"] != assessment or not kit["files"]
            or (kit["commit"], kit["tree"]) != (entry["kit_commit"], entry["kit_tree"])):
        raise ValueError("inconsistent run inputs")
    tree = {}

    def folder(path):
        node = tree
        for name in path.split("/") if path else ():
            node = node.setdefault(name, {})
            if not isinstance(node, dict):
                raise ValueError("overlapping workspace paths")
        return node

    def file(path, mode, digest):
        parent, name = posixpath.split(path)
        node = folder(parent)
        if name in node:
            raise ValueError("duplicate workspace path")
        node[name] = [mode, digest]

    work, writable = replay.workspace_layout(manifest, assessment)
    folder(posixpath.join(work, "findings"))
    found = False
    for item in manifest["snapshot"]["files"]:
        path, kind, digest = item["path"], item["class"], item["sha256"]
        if (not replay.is_git_path(path) or path.split("/")[0] in (replay.KIT_DIR, replay.INSTRUCTIONS)
                or kind not in replay.SNAPSHOT_CLASSES):
            raise ValueError("invalid snapshot entry")
        if kind == "state":
            if found or path != manifest["state"] or digest != replay.sha256(state):
                raise ValueError("invalid input state")
            text, why = replay.working_state(state, arm, run)
            if why or replay.state_type(yaml.load(text, Loader=replay.Loader)) != assessment:
                raise ValueError("incompatible input state")
            digest = replay.sha256(text.encode())
            found = True
        file(path, 0o644 if path in writable else 0o444, digest)
    if not found:
        raise ValueError("missing input state")

    template = None
    for path, mode, data in kit["files"]:
        if not replay.is_git_path(path) or mode not in ("100644", "100755"):
            raise ValueError("invalid kit entry")
        if path == "templates/replay-instructions.md":
            template = data
        file(f"kit/{path}", 0o555 if mode == "100755" else 0o444, replay.sha256(data))
    instructions = replay_instructions.render(assessment, manifest["state"], template_bytes=template)
    file(replay.INSTRUCTIONS, 0o444, replay.sha256(instructions.encode()))
    file(".git/HEAD", 0o644, replay.sha256(b"ref: refs/heads/main\n"))
    file(".git/config", 0o644, replay.sha256(replay.GIT_CONFIG))
    for path in ("objects/info", "objects/pack", "refs/heads", "refs/tags"):
        folder(".git/" + path)
    return {"assessment": assessment, "arm": arm, "run": run, "tree": tree,
            "state": manifest["state"]}



def _access(parent, name, writable):
    # No O_CREAT, O_TRUNC or writes. Only a permission or read-only filesystem
    # refusal establishes read-only access. A busy file proves nothing.
    try:
        fd = os.open(name, os.O_WRONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=parent)
    except OSError as exc:
        return not writable and exc.errno in (errno.EACCES, errno.EPERM, errno.EROFS)
    os.close(fd)
    return writable


def _check(fd, tree, working_dirs, path=""):
    # Check the runner's effective permissions on the opened directory, including
    # empty folders where reading the existing entries would not prove traversal.
    required = os.X_OK | (os.W_OK if path in working_dirs else 0)
    if not os.access(".", required, dir_fd=fd, effective_ids=True):
        return ("workspace directory lacks required access",)
    kit = path == replay.KIT_DIR or path.startswith(replay.KIT_DIR + "/")
    if set(os.listdir(fd)) != tree.keys():
        return ("missing or unexpected workspace entries",)
    if kit and (stat.S_IMODE(os.fstat(fd).st_mode) != 0o555
                or os.access(".", os.W_OK, dir_fd=fd, effective_ids=True)):
        return ("kit directory is writable or has changed permissions",)
    for name, expected in tree.items():
        info = os.stat(name, dir_fd=fd, follow_symlinks=False)
        ident = info.st_dev, info.st_ino
        if isinstance(expected, dict):
            child, why = replay.open_folder(name, fd, name, ident=ident)
            if why:
                return ("unsafe or inaccessible workspace directory",)
            try:
                refused = _check(child, expected, working_dirs, posixpath.join(path, name))
                if refused:
                    return refused
            finally:
                os.close(child)
            continue
        mode, digest = expected
        if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
            return ("unsafe workspace file",)
        if stat.S_IMODE(info.st_mode) != mode or not _access(fd, name, mode == 0o644):
            return ("workspace file permissions differ from prepare",)
        actual, why = replay.stored_hash(fd, name, ident)
        if why or actual != digest:
            return ("workspace file unreadable or changed",)
    return ()


def check_workspace(workspace, *, assessment, arm, run, expected) -> tuple[str, ...]:
    """Return () only for the exact prepared tree. Refusals contain no paths or data."""
    try:
        path = os.fspath(workspace)
        match = replay.RUN_OF.fullmatch(run)
        tree = expected["tree"]
        if (not match or match[1] != arm or assessment not in replay.TYPES
                or (assessment, arm, run) != (expected["assessment"], expected["arm"], expected["run"])
                or not tree.get("kit") or not tree.get(".git") or not tree.get(replay.INSTRUCTIONS)
                or not os.path.isabs(path) or ".." in path.split("/")):
            return ("invalid workspace or run expectations",)
        # Derive output locations from the trusted state path, including
        # non-default layouts. Input-only directories need no write access.
        state = expected["state"]
        if not isinstance(state, str) or not replay.is_git_path(state):
            return ("invalid workspace state path",)
        stage = posixpath.dirname(state)
        work = posixpath.dirname(stage) if assessment == "sre" else stage
        working_dirs = {work, stage, posixpath.join(work, "findings"), posixpath.join(stage, "progress"),
                        ".git", ".git/objects", ".git/refs", ".git/refs/heads"}
        fd, why = replay.open_folders("/", path)
        if why:
            return ("workspace inaccessible or unsafe",)
        try:
            return _check(fd, tree, working_dirs)
        finally:
            os.close(fd)
    except (OSError, ValueError, TypeError, KeyError, AttributeError, NotImplementedError, RecursionError):
        return ("workspace integrity unknown",)
