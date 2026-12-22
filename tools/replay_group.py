# SPDX-License-Identifier: Apache-2.0
"""Group collected outputs under the engagement lock. Never replace a reviewer's work."""
import posixpath
import re
import stat

import yaml

import recordcheck
import replay as r
import replay_collect as collect
from replay_comparison_inputs import sre_gap_ids
import replay_lifecycle as life
from replay_findings import FindingReader
from replay_group_sheet import parse_group_sheet, render_group_sheet
from replay_grouping import group_findings
from replay_lifecycle import LifecycleError


def _definitions(data):
    # Unlike the reference, a run may have just prose saying no checks were made.
    # Use recordcheck definition positions, never an E- mention in an observation.
    ids = set()
    for line in r.catalogue_lines(data) or ():
        heading = re.match(r"^#{3,4} (E-[0-9]{2,4})\b", line)
        row = recordcheck.cells(line)
        if heading:
            ids.add(heading[1])
        elif row and r.EVIDENCE_ID.fullmatch(row[0]):
            ids.add(row[0])
    return ids


def _verdict(text):
    for head, rows in recordcheck.tables(text.splitlines()):
        for column, name in enumerate(head):
            if name.startswith("status"):
                if not rows or len(rows[0][1]) <= column:
                    raise ValueError("empty reference status")
                return rows[0][1][column].strip().lower()
    raise ValueError("missing reference status")


def verified_ledger(retention, manifest, seen):
    """Bind every run to this snapshot, inventory and current leave under the lock."""
    root, store = retention.root, retention.store
    kind = manifest["assessment"]
    doc, _ = life._ledger(root, kind, seen)
    inv, _, wrong = r.read_inventory(root, seen)
    if (wrong or r.ledger_continuity(root, kind, doc)
            or (doc and r.ledger_relations(doc, inv, manifest, kind))):
        raise LifecycleError("ledger, inventory or frozen inputs do not match")
    prepared = {s["path"] for s in (inv or {}).get("settled", []) if s["outcome"] == "prepared"}
    registered = {w["path"] for w in (inv or {}).get("workspaces", []) if w["assessment"] == kind}
    runs = doc["runs"] if doc else []
    if (prepared & registered) != {entry["workspace"] for entry in runs}:
        raise LifecycleError("missing ledger entry or unsettled preparation")
    for entry in runs:
        if r.chain(inv, store, entry["decision_ref"])[-1] != r.ref_text(retention.record["decision_ref"]):
            raise LifecycleError("run not covered by the current leave")
        collection, outcome = entry["collection"], entry["outcome"]
        if collection == "collected" and outcome not in ("completed", "blocked", "failed"):
            raise LifecycleError("invalid collected run")
        if ((collection == "discarded") != (outcome == "stopped")
                or (collection == "prepared" and outcome is not None)):
            raise LifecycleError("inconsistent run outcome and collection")
    return runs


def verified_runs(retention, manifest, seen, tick):
    """After consumer(lock=True) and frozen_check, return render_group_sheet kwargs per run."""
    runs = verified_ledger(retention, manifest, seen)
    store = retention.store
    folder = r.store_folder(manifest["assessment"])

    def load(entry):
        return collect._published(f"{store}/{folder}/runs/{entry['run']}", manifest, entry, store, seen, tick)

    return grouped_runs(store, manifest, seen, tick, runs, load)


def grouped_runs(store, manifest, seen, tick, runs, load, *, inspect_run=None):
    """Use a verified ledger and load each completed publication exactly once."""
    kind = manifest["assessment"]
    entries = [e for e in runs if e["collection"] == "collected" and e["outcome"] == "completed"]
    if not entries:
        return []

    folder = r.store_folder(kind)
    stage = posixpath.dirname(manifest["state"])
    work, _ = r.workspace_layout(manifest, kind)
    snapshot = {item["path"]: item for item in manifest["snapshot"]["files"]}

    def checked(sub, item):
        tick()
        data, why = r.stored_file(store, f"{folder}/{sub}/{item['path']}", seen)
        if why or r.sha256(data) != item["sha256"]:
            raise LifecycleError("frozen grouping input changed")
        return data

    def frozen(name):
        item = snapshot.get(posixpath.join(stage, name))
        if not item:
            raise LifecycleError(f"missing frozen {name}")
        return checked(r.SNAPSHOT_DIR, item)

    sheet, bad = r.stage_file(store, kind, r.ELIGIBILITY, seen)
    if bad or sheet is None or r.sha256(sheet) != manifest["frozen"]["sheet"]["sha256"]:
        raise LifecycleError("frozen eligibility changed")
    eligibility = {row["id"]: row["eligibility"] for row in yaml.load(sheet.decode(), Loader=r.Loader)["findings"]}
    reference_ids, bad = r.reference_evidence_ids(store, kind, manifest, seen)
    if bad:
        raise LifecycleError(str(bad))
    sre = kind == "sre"
    gap = frozen("stage-3-gap.md")
    input_ids = _definitions(frozen("inventory.md" if sre else "scan.md")) | _definitions(gap)
    gap_ids = sre_gap_ids(gap.decode()) if sre else set()
    if not sre:
        for name in ("inventory.md", "stage-2-notes.md"):
            if posixpath.join(stage, name) in snapshot:
                input_ids.update(_definitions(frozen(name)))
    reader = FindingReader(manifest, frozen("service-catalogue.md").decode() if sre else None)
    texts = {fid: checked(r.REFERENCE_DIR, item).decode() for fid, item in reader.entries.items()}
    reference = reader.reference(lambda item: texts[item["id"]])
    verdicts = {fid: _verdict(text) for fid, text in texts.items()}
    result = []
    for entry in sorted(entries, key=lambda e: e["run"]):
        name = entry["run"]
        data = load(entry)
        local = _definitions(data.get(posixpath.join(stage, "stage-4-notes.md"), b""))
        outputs = {match[1]: content.decode() for path, content in data.items()
                   if posixpath.dirname(path) == posixpath.join(work, "findings")
                   and (match := r.FINDING.fullmatch(posixpath.basename(path)))}
        found = reader.run(outputs)
        groups = group_findings(kind, reference, found, input_ids=input_ids, reference_ids=reference_ids,
                                run_ids=local, gap_ids=gap_ids)
        if inspect_run is not None:
            inspect_run(name, reference, found, input_ids=input_ids, reference_ids=reference_ids,
                        run_ids=local, gap_ids=gap_ids)
        result.append(dict(assessment=kind, run=name, arm=entry["arm"], groups=groups,
                           reference=texts, replay={fid: outputs[fid] for fid in found},
                           eligibility=eligibility, verdicts=verdicts, supplied_ids=set(manifest["input"]["supplied"])))
    return result


def read_review(store, seen, item):
    """Under the same lock, pass one verified_runs item. Return Review for Run.review."""
    folder = r.store_folder(item["assessment"]) + "/groups"
    name = item["run"] + ".md"
    base = f"{store}/{folder}"
    with collect._folder(base, seen) as fd:
        st, why = r.entry_in(fd, name)
        if why or st is None or not stat.S_ISREG(st[2]):
            raise LifecycleError(f"missing or unsafe group sheet: {folder}/{name}")
        data = collect._read(base, name, seen, st[:2])
    try:
        return parse_group_sheet(data.decode(), **item)
    except ValueError as exc:
        raise LifecycleError(f"invalid group sheet {folder}/{name}: {exc}") from exc


def retention_guard(a, retention, seen, today):
    kind, store = a.assessment, retention.store

    def tick(full=False):
        if (today or r.today_utc()) > r.as_day(retention.record["delete_by"]):
            raise LifecycleError("retention expired during processing")
        if full:
            current = r.require_retention(retention.root, a.decisions, store, today, assessment=kind)
            if current.record != retention.record or r.copy_target_refusal(retention, current.root, seen, "during processing"):
                raise LifecycleError("leave, repository or store changed")

    return tick


def publish(a, retention, manifest, seen, today):
    kind, store = a.assessment, retention.store
    tick = retention_guard(a, retention, seen, today)
    sheets = {item["run"] + ".md": render_group_sheet(**item)
              for item in verified_runs(retention, manifest, seen, tick)}
    if not sheets:
        return 0
    tick(full=True)
    stage = r.store_folder(kind)
    folder = stage + "/groups"
    with collect._folder(f"{store}/{stage}", seen) as parent:
        collect._mkdir(parent, "groups")
    pending = {}
    with collect._folder(f"{store}/{folder}", seen) as fd:
        for name, text in sheets.items():
            st, why = r.entry_in(fd, name)
            if why:
                raise LifecycleError(why)
            if st is not None and not stat.S_ISREG(st[2]):
                raise LifecycleError(f"unsafe group sheet: {name}")
            if st is None:
                pending[name] = text
            elif collect._read(f"{store}/{folder}", name, seen, st[:2]) != text.encode():
                raise LifecycleError(f"{folder}/{name} differs, leaving existing decisions untouched")
    for name, text in pending.items():
        tick(full=True)
        r.leftovers_note(r.publish_control(store, name, text, None, 0o600, seen, folder))
    return len(sheets)
