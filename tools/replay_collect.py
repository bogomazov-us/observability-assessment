# SPDX-License-Identifier: Apache-2.0
"""Collect a finished replay under the engagement and workspace locks."""
from contextlib import contextmanager, ExitStack
from dataclasses import asdict
import json
import os
import posixpath
import re
import stat

import replay as r
import replay_comparison as comparison
import replay_comparison_inputs as inputs
import replay_lifecycle as life
from replay_lifecycle import LifecycleError


@contextmanager
def _folder(path, seen):
    fd, why = r.open_folders("/", path, seen)
    if why:
        raise LifecycleError(why)
    try:
        yield fd
    finally:
        os.close(fd)


def _mkdir(fd, name):
    try:
        os.mkdir(name, 0o700, dir_fd=fd)
    except FileExistsError:
        pass
    os.fsync(fd)


def _parents(paths):
    folders = set()
    for path in paths:
        while (path := posixpath.dirname(path)):
            folders.add(path)
    return folders


def _scan(base, seen, tick):
    with _folder(base, seen) as fd:
        files, folders, problems = r.walk_store(fd, base, seen)
    device = seen[base][0]
    if problems or any(seen[f"{base}/{p}"][0] != device for p in folders):
        raise LifecycleError("unsafe or unreadable collection tree")
    for path, ident in files.items():
        tick()
        with _folder(os.path.dirname(f"{base}/{path}"), seen) as parent:
            info = os.stat(posixpath.basename(path), dir_fd=parent, follow_symlinks=False)
            if (not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or info.st_dev != device
                    or (info.st_dev, info.st_ino) != ident):
                raise LifecycleError("unsafe or changed collection file")
    return files, folders


def _read(base, path, seen, ident):
    with _folder(os.path.dirname(f"{base}/{path}"), seen) as parent:
        fd = os.open(posixpath.basename(path), os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=parent)
        with os.fdopen(fd, "rb") as stream:
            info = os.fstat(fd)
            if (not stat.S_ISREG(info.st_mode) or info.st_nlink != 1
                    or (info.st_dev, info.st_ino) != ident):
                raise LifecycleError("collection file changed")
            return stream.read()


def _layout(manifest, kind):
    work, writable = r.workspace_layout(manifest, kind)
    stage = posixpath.dirname(manifest["state"])
    findings = posixpath.join(work, "findings")
    writable.update({"transcript.md", posixpath.join(work, "owner-questions.md"),
                     posixpath.join(stage, "stage-4-notes.md"), posixpath.join(stage, "progress/stage-4.md")})

    def output(path):
        parent, name = posixpath.split(path)
        return path in writable or (parent == findings and r.FINDING.fullmatch(name))

    return output, _parents(writable)


def _outputs(manifest, expected, files, folders, seen, tick, entry):
    base = entry["workspace"]
    output, dirs = _layout(manifest, entry["assessment"])
    known = set()

    def visit(tree, prefix=""):
        for name, value in tree.items():
            path = posixpath.join(prefix, name)
            if isinstance(value, dict):
                dirs.add(path)
                visit(value, path)
            else:
                known.add(path)

    visit(expected["tree"])
    # Local commits can add Git metadata. Inspect its file types but never
    # interpret it, run Git here or publish anything under .git.
    known.update({".git/replay-started", ".git/index", ".git/COMMIT_EDITMSG",
                  ".git/logs/HEAD", ".git/logs/refs/heads/main", ".git/refs/heads/main"})
    dirs.update(_parents(known))
    if any(p not in dirs and not re.fullmatch(r"\.git/objects/[a-f0-9]{2}", p) for p in folders):
        raise LifecycleError("unknown workspace folder")
    data = {}
    for path, ident in files.items():
        if re.fullmatch(r"\.git/objects/[a-f0-9]{2}/[a-f0-9]{38}", path):
            continue
        if output(path):
            tick()
            data[path] = _read(base, path, seen, ident)
        elif path not in known:
            raise LifecycleError("unknown workspace file")
    return data


def _compare(manifest, data, kind, store, seen, tick, *, legacy=False):
    """Compare only the checked run bytes and the selected snapshot."""
    work, _ = r.workspace_layout(manifest, kind)
    state = manifest["state"]
    stage = posixpath.dirname(state)
    register = posixpath.join(work, "owner-questions.md")
    notes = posixpath.join(stage, "stage-4-notes.md")
    digests = {item["path"]: item["sha256"] for item in manifest["snapshot"]["files"]}

    def frozen(path):
        if path not in digests:
            return None
        tick()
        content, why = r.stored_file(store, f"{r.store_folder(kind)}/{r.SNAPSHOT_DIR}/{path}", seen)
        if why or r.sha256(content) != digests[path]:
            raise LifecycleError("comparison input changed or unavailable")
        try:
            return content.decode()
        except UnicodeDecodeError:
            return None

    if register not in data:
        raise LifecycleError("missing run question register")
    shared, original = frozen(register), frozen(state)
    if shared is None or original is None:
        raise LifecycleError("unreadable frozen questions or state")
    try:
        questions = inputs.question_inputs(shared, data[register].decode(), original, data[state].decode())
        events = comparison.compare_questions(*questions)
        checks = inputs.would_checks(data.get(notes, b"").decode(), legacy=legacy)
    except (ValueError, RecursionError, OverflowError):
        raise LifecycleError("invalid comparison questions, state or notes") from None

    gap = frozen(posixpath.join(stage, "stage-3-gap.md"))
    if kind == "sre":
        catalogs = inputs.catalogs(kind, sre_inventory=frozen(posixpath.join(stage, "inventory.md")), sre_gap=gap)
    else:
        catalogs = inputs.catalogs(kind, scan=frozen(posixpath.join(stage, "scan.md")), gap=gap)
    return [asdict(event) for event in events], comparison.compare_checks(kind, checks, catalogs)


def _receipt(manifest, data, entry, workspace_id, store, seen, tick, *, legacy=False):
    asks, checks = _compare(manifest, data, entry["assessment"], store, seen, tick, legacy=legacy)
    hashes = {p: r.sha256(value) for p, value in data.items()}
    statuses, context = {}, {}
    for item in manifest["snapshot"]["files"]:
        if item["class"] in r.FINDING_CLASSES:
            path = item["path"]
            statuses[path] = ("dropped" if path not in hashes else
                              "kept" if hashes[path] == item["sha256"] else "changed")
            if item["class"] == "context_finding":
                context[item["id"]] = statuses[path]
    receipt = dict(outcome=entry["outcome"], context=context, would_ask=asks, would_check=checks,
                   run=entry["run"], assessment=entry["assessment"], workspace_id=workspace_id,
                   sha256=hashes, findings=statuses)
    return (json.dumps(receipt, sort_keys=True, indent=2) + "\n").encode()


def _stage(runs, name, data, seen, tick):
    """Resume a partial copy only if every existing byte matches the source."""
    partial = f".{name}.partial"
    base = f"{runs}/{partial}"
    with _folder(runs, seen) as fd:
        _mkdir(fd, partial)
    files, folders = _scan(base, seen, tick)
    parents = _parents(data)
    if files.keys() - data.keys() or folders - parents:
        raise LifecycleError("unexpected staging contents")
    # A prior mkdir may have succeeded just before its parent failed to
    # flush. _mkdir also syncs the parent of an already visible directory.
    for path in sorted(parents):
        tick()
        with _folder(os.path.dirname(f"{base}/{path}"), seen) as parent:
            _mkdir(parent, posixpath.basename(path))
    for path, content in data.items():
        tick()
        with _folder(os.path.dirname(f"{base}/{path}"), seen) as parent:
            leaf = posixpath.basename(path)
            if path in files:
                if not content.startswith(_read(base, path, seen, files[path])):
                    raise LifecycleError("staged output differs from workspace")
                os.unlink(leaf, dir_fd=parent)
            r.write_at(parent, leaf, content, 0o600)
            os.fsync(parent)
    _verify(base, data, seen, tick)
    tick(full=True)
    with _folder(runs, seen) as fd, _folder(base, seen):
        if r.entry_in(fd, name) != (None, None):
            raise LifecycleError("publication path occupied")
        os.rename(partial, name, src_dir_fd=fd, dst_dir_fd=fd)
        os.fsync(fd)


def _verify(base, data, seen, tick):
    files, folders = _scan(base, seen, tick)
    if files.keys() != data.keys() or folders != _parents(data):
        raise LifecycleError("output paths differ")
    for path, ident in files.items():
        tick()
        if _read(base, path, seen, ident) != data[path]:
            raise LifecycleError("output bytes differ")


def _published(final, manifest, entry, store, seen, tick, workspace_id=None):
    return verified_publication(final, manifest, entry, store, seen, tick, workspace_id)[0]


def verified_publication(final, manifest, entry, store, seen, tick, workspace_id=None, *, legacy=False):
    """Return output bytes and their verified, recomputed comparison receipt."""
    files, folders = _scan(final, seen, tick)
    receipt = files.pop("collection.json", None)
    allowed, _ = _layout(manifest, entry["assessment"])
    if (not receipt or manifest["state"] not in files or folders != _parents(files)
            or any(not allowed(p) for p in files)):
        raise LifecycleError("incomplete or unexpected publication")
    saved = _read(final, "collection.json", seen, receipt)
    if workspace_id is None:
        try:
            workspace_id = json.loads(saved)["workspace_id"]
        except (ValueError, TypeError, KeyError, RecursionError):
            raise LifecycleError("invalid collection receipt") from None
    data = {}
    for path, ident in files.items():
        tick()
        data[path] = _read(final, path, seen, ident)
    if saved != _receipt(manifest, data, entry, workspace_id, store, seen, tick, legacy=legacy):
        raise LifecycleError("publication or workspace changed")
    return data, json.loads(saved)


def _delete(base, files, folders, seen, tick):
    # Only unlink the entries inspected under the workspace lock. The kit
    # directories prepare made read-only must first be writable by their owner.
    for path in sorted(folders):
        tick()
        with _folder(f"{base}/{path}", seen) as fd:
            os.fchmod(fd, 0o700)
    for path, ident in files.items():
        tick()
        with _folder(os.path.dirname(f"{base}/{path}"), seen) as parent:
            name = posixpath.basename(path)
            got, why = r.entry_in(parent, name)
            if why or not got or got[:2] != ident:
                raise LifecycleError("workspace file changed during cleanup")
            os.unlink(name, dir_fd=parent)
    for path in [f"{base}/{p}" for p in sorted(folders, reverse=True)] + [base]:
        tick()
        with _folder(os.path.dirname(path), seen) as parent:
            if r.remove_tree(parent, os.path.basename(path), seen[path]):
                raise LifecycleError("workspace cleanup incomplete")


def collect(a, today=None):
    with ExitStack() as stack:
        retention, manifest, seen, lock, _ = r.consumer(a, today, lock=True)
        stack.callback(r.release, lock)
        root, kind = retention.root, a.assessment
        doc, ident = life._ledger(root, kind, seen)
        entry = life._entry(doc, a.run)
        inv, _, wrong = r.read_inventory(root, seen)
        if (wrong or not inv or r.ledger_continuity(root, kind, doc) or r.ledger_relations(doc, inv, manifest, kind)
                or r.frozen_check(retention, kind, manifest, seen)):
            raise LifecycleError("ledger, inventory or frozen inputs do not match")
        path = entry["workspace"]
        done = entry["collection"] == "collected"
        if (entry["collection"] not in ("running", "collected") or entry["outcome"] not in ("completed", "blocked", "failed")
                or entry["decision_ref"] != retention.record["decision_ref"].strip()
                or not any(s["path"] == path and s["outcome"] == "prepared" for s in inv.get("settled", []))):
            raise LifecycleError("expected a finished run under the current leave")

        def tick(full=False):
            if (today or r.today_utc()) > r.as_day(retention.record["delete_by"]):
                raise LifecycleError("retention expired during collection")
            if full:
                current = r.require_retention(root, a.decisions, retention.store, today, assessment=kind)
                if current.record != retention.record or r.copy_target_refusal(retention, current.root, seen, "during collection"):
                    raise LifecycleError("leave, repository or store changed")

        tick(full=True)
        stage = f"{retention.store}/{r.store_folder(kind)}"
        runs = f"{stage}/runs"
        final = f"{runs}/{a.run}"
        parent = stack.enter_context(_folder(os.path.dirname(path), seen))
        if done:
            # A visible rename may precede a failed directory flush. Never
            # delete the workspace until the collected ledger is durable.
            why = r.settle(root, ident, seen, rel=r.LEDGERS[kind])
            if why:
                raise LifecycleError(why)
        if done and r.entry_in(parent, os.path.basename(path)) == (None, None):
            _published(final, manifest, entry, retention.store, seen, tick)
            return
        fd = stack.enter_context(_folder(path, seen))
        r.fcntl.flock(fd, r.fcntl.LOCK_EX | r.fcntl.LOCK_NB)
        registered = next(w for w in inv["workspaces"] if w["path"] == path)
        if os.fstat(fd).st_dev != registered["device"]:
            raise LifecycleError("workspace device changed")
        try:
            expected = life._request(a, retention, entry, manifest, seen)["expected"]
        except ValueError:
            raise LifecycleError("cannot verify prepared workspace layout") from None
        files, folders = _scan(path, seen, tick)
        data = _outputs(manifest, expected, files, folders, seen, tick, entry)
        if not done:
            if manifest["state"] not in data:
                raise LifecycleError("missing run state")
            data["collection.json"] = _receipt(manifest, data, entry, seen[path], retention.store, seen, tick)
            tick(full=True)
            with _folder(stage, seen) as stage_fd:
                _mkdir(stage_fd, "runs")
            with _folder(runs, seen) as runs_fd:
                if r.entry_in(runs_fd, a.run) == (None, None):
                    _stage(runs, a.run, data, seen, tick)
                os.fsync(runs_fd)
            _verify(final, data, seen, tick)
        tick(full=True)
        if life._ledger(root, kind, seen) != (doc, ident):
            raise LifecycleError("ledger changed during collection")
        if not done:
            tick(full=True)
            entry["collection"] = "collected"
            life._publish(root, doc, ident, seen)
        tick(full=True)
        published = _published(final, manifest, entry, retention.store, seen, tick, seen[path])
        # On retry only a subset may remain. Never delete a changed copy.
        current, dirs = _scan(path, seen, tick)
        if (current, dirs) != (files, folders):
            raise LifecycleError("workspace changed during collection")
        remaining = _outputs(manifest, expected, current, dirs, seen, tick, entry)
        if any(published.get(p) != content for p, content in remaining.items()):
            raise LifecycleError("workspace differs from publication")
        tick(full=True)
        _delete(path, files, folders, seen, tick)
