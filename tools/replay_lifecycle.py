# SPDX-License-Identifier: Apache-2.0
"""Replay lifecycle. Only the runner owns a process handle. Never signal a stored PID.

The launcher and withdrawal serialize on the engagement lock. The detached runner
inherits that lock through startup and holds a separate lock on the workspace
until its worker group has been stopped. Stop publishes discarded under the engagement lock.
The watchdog reads that signal without taking the lock, releases the workspace
before final bookkeeping, and cannot overwrite a concurrent stop.
"""
import datetime as dt
import json
import os
import posixpath
import select
import signal
import subprocess
import sys
import threading
import time

import yaml

import replay as r


class LifecycleError(Exception):
    pass


def _ledger(root, assessment, seen=None):
    doc, ident, wrong = r.read_ledger(root, assessment, seen)
    if wrong:
        raise LifecycleError(wrong[0][1])
    return doc, ident


def _publish(root, doc, ident, seen):
    folder = posixpath.dirname(r.LEDGERS[doc["assessment"]])
    text = r.LEDGER_HEAD + yaml.safe_dump(doc, sort_keys=False, allow_unicode=True, width=10000)
    r.leftovers_note(r.publish_control(root, r.LEDGER_NAME, text, ident, 0o644, seen, folder))


def _workspace(path):
    if os.path.realpath(path) != path:
        raise LifecycleError("workspace path changed")
    fd, why = r.open_folder(path, None, path)
    if why:
        raise LifecycleError(why)
    return fd


def _started(fd, *, reserve=False):
    """One durable launch per prepared workspace, even if runs.yml is restored."""
    git = os.open(".git", r.FOLDER_FLAGS, dir_fd=fd)
    try:
        if reserve:
            try:
                marker = os.open("replay-started", os.O_WRONLY | os.O_CREAT | os.O_EXCL,
                                 0o400, dir_fd=git)
            except FileExistsError:
                raise LifecycleError("workspace already started") from None
            try:
                os.fsync(marker)
                os.fsync(git)
            finally:
                os.close(marker)
        else:
            try:
                os.stat("replay-started", dir_fd=git, follow_symlinks=False)
            except FileNotFoundError:
                return False
        return True
    finally:
        os.close(git)


def _restored(entry):
    if entry["collection"] != "prepared" or entry["outcome"] is not None:
        return False
    path = entry["workspace"]
    try:
        os.lstat(path)
    except FileNotFoundError:
        return False
    fd = _workspace(path)
    try:
        return _started(fd)
    finally:
        os.close(fd)


def _wait_idle(path):
    try:
        os.lstat(path)
    except FileNotFoundError:
        return
    fd = _workspace(path)
    try:
        end = time.monotonic() + 5
        while True:
            try:
                r.fcntl.flock(fd, r.fcntl.LOCK_EX | r.fcntl.LOCK_NB)
                return
            except BlockingIOError:
                if time.monotonic() >= end:
                    raise LifecycleError(f"stop not confirmed for {path}, retry stop")
                time.sleep(0.05)
    finally:
        os.close(fd)


def stop_locked(root, seen):
    """No leave required. Attempt both types even if a ledger is damaged."""
    failed = False
    pending = []
    for assessment in r.TYPES:
        try:
            doc, ident = _ledger(root, assessment, seen)
            if not doc:
                continue
            changed = False
            for entry in doc["runs"]:
                try:
                    restored = _restored(entry)
                except (LifecycleError, OSError) as exc:
                    # One damaged prepared workspace must not suppress a stop
                    # for another run in this ledger.
                    print(f"stop: {assessment} {entry['run']}: {exc}", file=sys.stderr)
                    failed = True
                    continue
                if restored or (entry["collection"] == "running" and entry["outcome"] is None):
                    entry.update(collection="discarded", outcome="stopped")
                    changed = True
                if entry["outcome"] == "stopped":
                    pending.append(entry["workspace"])
            if changed:
                _publish(root, doc, ident, seen)
        except (LifecycleError, OSError, r.PublishError) as exc:
            print(f"stop: {assessment}: {exc}", file=sys.stderr)
            failed = True
    for path in pending:
        print(f"stop: delete workspace {path} (purge-check)")
        try:
            _wait_idle(path)
        except (LifecycleError, OSError) as exc:
            print(f"stop: {exc}", file=sys.stderr)
            failed = True
    return int(failed)


def stop(repo):
    root = r.repo_root(repo)
    if root is None:
        raise LifecycleError("expected an engagement repository")
    seen = {}
    held, why = r.engagement_lock(root, seen)
    if why:
        raise LifecycleError(why)
    try:
        why = r.lock_holds(root, r.repo_root(repo), seen, "before stop")
        if why:
            raise LifecycleError(why)
        return stop_locked(root, seen)
    finally:
        r.release(held)


def preflight(retention, entry):
    """3.2 must return the approved runner argv after all checks pass."""
    raise LifecycleError("preflight unavailable: the run stays prepared")


def _entry(doc, name):
    for entry in (doc or {}).get("runs", []):
        if entry["run"] == name:
            return entry
    raise LifecycleError(f"unknown run {name}")


def _deadline(record):
    day = r.as_day(record["delete_by"])
    return dt.datetime.combine(day, dt.time(), tzinfo=dt.timezone.utc).timestamp() + 86400


def progress(root, assessment, name, decisions=None):
    """The runner must call this before each progress round. Refusal ends the run."""
    held, wrong = r.check_retention(root, decisions, assessment=assessment)
    if wrong:
        raise LifecycleError(str(wrong[0]))
    entry = _entry(_ledger(root, assessment)[0], name)
    if (held.root != root or held.record["decision_ref"].strip() != entry["decision_ref"]
            or entry["collection"] != "running" or entry["outcome"] is not None):
        raise LifecycleError("run stopped or leave changed")
    return _deadline(held.record)


def launch(a):
    """Return the watchdog handle. No CLI command, flag or environment bypasses preflight."""
    retention, manifest, seen, lock, _ = r.consumer(a, None, lock=True)
    root, kind = retention.root, a.assessment
    fd = None
    try:
        doc, ident = _ledger(root, kind, seen)
        entry = _entry(doc, a.run)
        inv, _, wrong = r.read_inventory(root, seen)
        if (wrong or not inv or r.ledger_continuity(root, kind, doc) or r.ledger_relations(doc, inv, manifest, kind)
                or r.frozen_check(retention, kind, manifest, seen)):
            raise LifecycleError("ledger, inventory or frozen inputs do not match")
        path = entry["workspace"]
        if (entry["collection"] != "prepared" or entry["outcome"] is not None
                or entry["decision_ref"] != retention.record["decision_ref"].strip()
                or not any(s["path"] == path and s["outcome"] == "prepared" for s in inv.get("settled", []))):
            raise LifecycleError("expected a settled, prepared run under the current leave")
        fd = _workspace(path)
        r.fcntl.flock(fd, r.fcntl.LOCK_EX | r.fcntl.LOCK_NB)
        registered = next(w for w in inv["workspaces"] if w["path"] == path)
        if os.fstat(fd).st_dev != registered["device"]:
            raise LifecycleError("workspace device changed")
        if _started(fd):
            raise LifecycleError("workspace already started")
        argv = preflight(retention, dict(entry))
        if not isinstance(argv, list) or not argv or not all(isinstance(x, str) and x for x in argv):
            raise LifecycleError("preflight did not approve a runner")
        current = r.require_retention(root, a.decisions, retention.store, assessment=kind)
        if current.record != retention.record or r.lock_holds(root, current.root, seen, "before launch"):
            raise LifecycleError("leave or repository changed during preflight")
        if not os.path.samestat(os.fstat(fd), os.stat(path, follow_symlinks=False)):
            raise LifecycleError("workspace changed during preflight")
        if _ledger(root, kind, seen) != (doc, ident):
            raise LifecycleError("ledger changed during preflight")
        # Reserve under both locks before publishing. A crash here consumes the
        # workspace. Stop can reconcile it without ever launching the same run twice.
        _started(fd, reserve=True)
        entry["collection"] = "running"
        _publish(root, doc, ident, seen)
        decisions = os.path.abspath(a.decisions) if a.decisions else None
        config = [root, kind, a.run, decisions, argv, lock, fd, _deadline(current.record)]
        try:
            # The private runner entry point is only invoked with inherited lock handles.
            bootstrap = ("import sys, json; sys.path.insert(0, sys.argv[1]); "
                         "import replay_lifecycle as life; life._watch(*json.load(sys.stdin))")
            watcher = subprocess.Popen([sys.executable, "-B", "-c", bootstrap, r.KIT + "/tools"],
                                       start_new_session=True, pass_fds=(lock, fd),
                                       stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            with watcher.stdin:
                watcher.stdin.write(json.dumps(config).encode())
            with watcher.stdout:
                if not select.select([watcher.stdout], [], [], 15)[0] or watcher.stdout.readline() != b"started\n":
                    raise LifecycleError("runner failed to start")
            return watcher
        except (LifecycleError, OSError):
            latest, current_id = _ledger(root, kind, seen)
            latest_run = _entry(latest, a.run)
            if latest_run["collection"] == "running" and latest_run["outcome"] is None:
                latest_run.update(outcome="stopped", collection="discarded")
                _publish(root, latest, current_id, seen)
            raise
    finally:
        if fd is not None:
            os.close(fd)
        r.release(lock)


def _finish(root, kind, name, outcome, decisions):
    seen = {}
    lock, why = r.engagement_lock(root, seen)
    if why:
        raise LifecycleError(why)
    try:
        doc, ident = _ledger(root, kind, seen)
        entry = _entry(doc, name)
        if _restored(entry):
            outcome = "stopped"
        elif entry["collection"] != "running" or entry["outcome"] is not None:
            return
        try:
            progress(root, kind, name, decisions)
        except LifecycleError:
            outcome = "stopped"
        if outcome == "stopped":
            entry["collection"] = "discarded"
        entry["outcome"] = outcome
        _publish(root, doc, ident, seen)
    finally:
        r.release(lock)


def _lead():
    """Keep the group leader alive after the worker exits, until watchdog cleanup."""
    report = int(sys.argv[2])
    # The worker inherits the round pipes. Only the leader owns the status pipe.
    workspace = int(sys.argv[3])
    os.fchdir(workspace)
    os.close(workspace)
    worker = subprocess.Popen(sys.argv[4:], close_fds=True)
    # Only the worker owns the round pipes now. The leader must not hide EOF.
    os.close(sys.stdin.fileno())
    os.close(sys.stdout.fileno())
    os.write(report, b"+")
    status = worker.wait()
    os.write(report, {0: b"C", 2: b"B"}.get(status, b"F"))
    while True:
        signal.pause()


def _start_group(argv, report, fd):
    # No code from the workspace is imported by the leader. Start a new
    # session and retain the leader as an unreaped direct child throughout.
    bootstrap = ("import sys; sys.path.insert(0, sys.argv[1]); "
                 "import replay_lifecycle as life; life._lead()")
    return subprocess.Popen([sys.executable, "-B", "-c", bootstrap, r.KIT + "/tools", str(report), str(fd), *argv],
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0,
                            stderr=subprocess.DEVNULL, start_new_session=True, pass_fds=(report, fd))


def _monitor(child, report, root, kind, name, decisions, deadline):
    # Keep the UTC timer independent of potentially slow Git and register I/O.
    # A worker exit is reported over a private pipe, separate from progress requests.
    stop = threading.Event()
    limit = [deadline]

    def rounds():
        try:
            while not stop.is_set():
                ready = select.select([child.stdout], [], [], 0.25)[0]
                if ready:
                    token = child.stdout.read(1)
                    if not token:
                        # A closed control pipe is not proof of process exit.
                        if not stop.wait(0.2):
                            stop.set()
                        return
                    if token != b"?":
                        raise LifecycleError("unknown round request")
                limit[0] = min(limit[0], progress(root, kind, name, decisions))
                if time.time() >= limit[0]:
                    raise LifecycleError("expired")
                if ready:
                    child.stdin.write(b"+")
                    child.stdin.flush()
        except Exception:
            stop.set()

    threading.Thread(target=rounds, daemon=True).start()
    try:
        while not stop.is_set() and time.time() < limit[0]:
            if not select.select([report], [], [], min(0.05, max(0, limit[0] - time.time())))[0]:
                continue
            status = os.read(report, 1)
            if not stop.is_set() and time.time() < limit[0]:
                return {b"C": "completed", b"B": "blocked", b"F": "failed"}.get(status, "stopped")
            break
        return "stopped"
    finally:
        stop.set()


def _watch(root, kind, name, decisions, argv, lock, fd, deadline):
    child = report = None
    outcome = "stopped"
    try:
        deadline = min(deadline, progress(root, kind, name, decisions))
        if time.time() >= deadline:
            return
        report, write_end = os.pipe()
        try:
            child = _start_group(argv, write_end, fd)
        finally:
            os.close(write_end)
        timeout = min(10, max(0, deadline - time.time()))
        if not select.select([report], [], [], timeout)[0] or os.read(report, 1) != b"+":
            return
        print("started", flush=True)
        os.close(lock)
        lock = None
        outcome = _monitor(child, report, root, kind, name, decisions, deadline)
    except (OSError, LifecycleError):
        pass
    finally:
        if report is not None:
            os.close(report)
        if child is not None:
            # Do not poll or wait before killpg. Keeping the direct child
            # unreaped prevents reuse of its group ID, even after a crash.
            try:
                os.killpg(child.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            except PermissionError:
                # Darwin returns EPERM for a group containing only a zombie
                # (for example if exec failed). Never ignore a live leader.
                if child.poll() is None:
                    raise
            child.wait()
        os.close(fd)
        if lock is not None:
            # Before acknowledgement the launcher still holds the lock and
            # handles startup failure. Never finish a later run on its behalf.
            os.close(lock)
        else:
            _finish(root, kind, name, outcome, decisions)
