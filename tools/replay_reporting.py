# SPDX-License-Identifier: Apache-2.0
"""Publish Replay reports and verify them for harness metrics under the same lock."""
from difflib import unified_diff
import posixpath
import stat

import recordcheck
import replay as r
import replay_collect as collect
import replay_group as group
from replay_comparison import QuestionEvent
from replay_lifecycle import LifecycleError
from replay_report import Frozen, Run, report
from replay_report_markdown import render_report


def _models(texts):
    return {fid: match[1].lower() for fid, text in texts.items()
            if (match := recordcheck.finding_model(text))}


def _frozen(manifest, item):
    inputs = manifest["input"]
    context = frozenset(inputs["context"]) | frozenset(inputs["unresolved"])
    attribution = manifest["frozen"]["attribution"]
    unresolved = frozenset(inputs["unresolved"]) | frozenset(
        row["id"] for row in (attribution or {}).get("rows", []) if row["type"] == "unresolved")
    return Frozen(item["eligibility"], item["verdicts"], frozenset(item["supplied_ids"]),
                  context, unresolved, _models(item["reference"]))


def _changes(store, manifest, seen, data, receipt):
    changes = {}
    folder = r.store_folder(manifest["assessment"])
    for item in manifest["snapshot"]["files"]:
        path = item["path"]
        if receipt["findings"].get(path) != "changed":
            continue
        before, why = r.stored_file(store, f"{folder}/{r.SNAPSHOT_DIR}/{path}", seen)
        if why or r.sha256(before) != item["sha256"]:
            raise LifecycleError("frozen finding changed")
        diff = unified_diff(before.decode().splitlines(True), data[path].decode().splitlines(True),
                            fromfile="input", tofile="run", n=0)
        changes[item["id"]] = "".join(diff)
    return changes


def _compute(retention, manifest, seen, tick, runs):
    kind, store = manifest["assessment"], retention.store
    folder = r.store_folder(kind)
    arms = {"candidate": {}}
    details = {}

    def load(entry):
        name = entry["run"]
        data, receipt = collect.verified_publication(
            f"{store}/{folder}/runs/{name}", manifest, entry, store, seen, tick)
        if entry["outcome"] == "completed":
            present = frozenset(item["id"] for item in manifest["snapshot"]["files"]
                                if item["class"] in ("context_finding", "unattributed_finding")
                                and item["path"] in data)
            details[name] = dict(context_present=present, changes=_changes(store, manifest, seen, data, receipt),
                                 asks=tuple(QuestionEvent(**event) for event in receipt["would_ask"]),
                                 checks=tuple(receipt["would_check"]))
        return data

    if not runs:
        raise LifecycleError("no runs to report")
    for entry in runs:
        name, outcome = entry["run"], entry["outcome"]
        arm = arms.setdefault(entry["arm"], {})
        if entry["collection"] == "collected":
            if outcome == "completed":
                continue
            load(entry)
        elif (entry["collection"], outcome) != ("discarded", "stopped"):
            raise LifecycleError(f"unfinished or inconsistent run: {name}")
        arm[name] = Run(outcome)

    items = group.grouped_runs(store, manifest, seen, tick, runs, load)
    frozen = _frozen(manifest, items[0]) if items else Frozen({}, {}, frozenset())
    for item in items:
        tick()
        name = item["run"]
        review = group.read_review(store, seen, item)
        arms[item["arm"]][name] = Run("completed", review, item["groups"],
                                     models=_models(item["replay"]), **details[name])
    return report(kind, frozen, arms)


def _existing(store, kind, seen):
    base = f"{store}/{r.store_folder(kind)}"
    with collect._folder(base, seen) as fd:
        st, why = r.entry_in(fd, "report.md")
        if why or (st and not stat.S_ISREG(st[2])):
            raise LifecycleError("unsafe or unreadable report.md")
        if st is None:
            return None, None
        return collect._read(base, "report.md", seen, st[:2]), st[:2]


def publish(a, retention, manifest, seen, today):
    """After consumer(lock=True) and frozen_check, replace only the generated report."""
    tick = group.retention_guard(a, retention, seen, today)
    runs = group.verified_ledger(retention, manifest, seen)
    _, ident = _existing(retention.store, a.assessment, seen)
    text = render_report(_compute(retention, manifest, seen, tick, runs))
    tick(full=True)
    r.leftovers_note(r.publish_control(retention.store, "report.md", text, ident, 0o600, seen,
                                       r.store_folder(a.assessment)))


def read_results(a, today=None):
    """For one manifest use a.repo, a.assessment, a.decisions as in replay.consumer.

    With a.states (git path to type), skip unrelated state files.
    Return ledger entries and the report engine result (None before publication).
    Keep workspace paths and raw findings private. Never parse metrics from Markdown.
    """
    retention, manifest, seen, held, _ = r.consumer(a, today, lock=True)
    try:
        if hasattr(a, "states"):
            # An engagement may share a git root with unrelated state files.
            kind = a.assessment
            if a.states.get(manifest["state"]) != kind:
                work, _ = r.workspace_layout(manifest, kind)
                other = r.OTHER[kind]
                companion = posixpath.join(work, r.TYPE_DIRS[other], r.STATE_NAME)
                if a.states.get(companion) != other:
                    return [], None
        tick = group.retention_guard(a, retention, seen, today)
        runs = group.verified_ledger(retention, manifest, seen)
        data, _ = _existing(retention.store, a.assessment, seen)
        if manifest.get("frozen") or runs or data is not None:
            bad = r.frozen_check(retention, a.assessment, manifest, seen)
            if bad:
                raise LifecycleError(str(bad[0]))
        result = None
        if data is not None:
            result = _compute(retention, manifest, seen, tick, runs)
            if render_report(result).encode() != data:
                raise LifecycleError("report.md differs from verified results")
        tick(full=True)
        return runs, result
    finally:
        r.release(held)
