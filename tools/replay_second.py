# SPDX-License-Identifier: Apache-2.0
"""Audited second review under the existing Replay lock and retention checks."""
from collections import Counter
import json

import replay as r
import replay_audit as audit
import replay_group as group
import replay_novelty as novelty
import replay_queue as queue
from replay_coverage import coverage
from replay_report import Frozen


def _digest(value):
    return r.sha256(queue._encode(value).encode())


def _unique(pairs):
    obj = dict(pairs)
    if len(obj) != len(pairs):
        raise ValueError("duplicate review field")
    return obj


def _load(raw):
    try:
        obj = json.loads(raw, object_pairs_hook=_unique)
        if isinstance(obj, dict):
            return obj
    except (ValueError, RecursionError):
        pass
    raise ValueError("invalid review object")


def _tasks(cases, originals, runs, supplied):
    tasks, controls = {}, []
    for code, case in cases.items():
        item, _, _ = originals[runs[code]]
        def add(side, fid, choices):
            alias = _digest([code, side, fid])
            tasks[alias] = dict(case=code, side=side, finding=fid, choices=list(choices))
            if side == "reference" and item["eligibility"][fid] == "uncertain":
                controls.append(alias)
        for task in case["tasks"]:
            if task["side"] == "reference" and not task["supplied"]:
                add("reference", task["finding"], task["choices"])
        for fid, choices in novelty.targets(case, supplied).items():
            add("replay", fid, choices)
    return tasks, controls


def _validate(tasks, cases, supplied, answers):
    """Check every reviewer and the final answers, even when a human overrode a row."""
    replay = {code: {} for code in cases}
    for alias, task in tasks.items():
        code, fid = task["case"], task["finding"]
        row = answers[alias]
        if row["decision"] not in task["choices"]:
            raise ValueError("decision outside task choices")
        if task["side"] == "replay":
            replay[code][fid] = row
            continue
        peers = row["peers"]
        options = {code + "/" + f for f in cases[code]["findings"]["replay"] if f not in supplied}
        if (row["novelty"] is not None or len(set(peers)) != len(peers)
                or not set(peers) <= options
                or bool(peers) != (row["decision"] in ("equivalent", "partial", "claim_repeated"))):
            raise ValueError("invalid reference peers or novelty")
    return {code: novelty.validate(code, cases[code], supplied, rows) for code, rows in replay.items()}


def _group_rates(counts):
    total = sum(counts.values())
    return dict(groups=total, ambiguous_share=counts.get("ambiguous", 0) / total if total else None,
                malformed_share=counts.get("malformed", 0) / total if total else None)


def _report(tasks, originals, runs, result, totals):
    """Unblind only after signed adjudication. Keep the automatic groups unchanged."""
    arms = {}
    for code, name in runs.items():
        item, review, commit = originals[name]
        arm = arms.setdefault(item["arm"], {})
        ids = [k for k, task in tasks.items() if task["case"] == code]
        prior = {c.key.finding: c.value for c in review.cells
                 if c.key.side == "reference" and not c.supplied and c.kind == "reference"}
        current = {tasks[k]["finding"]: result["decisions"][k]["decision"] for k in ids
                   if tasks[k]["side"] == "reference" and tasks[k]["finding"] in prior}
        inspected = sum(result["records"][k]["source"] == "inspected" for k in ids)
        shapes = Counter(g.shape for g in item["groups"])
        arm[name] = dict(kit_commit=commit, before=prior, after=current, tasks=len(ids),
                         inspected=inspected, inspected_share=inspected / len(ids) if ids else None,
                         automatic=dict(shapes), **_group_rates(shapes), **totals[code])

    first = next(iter(originals.values()))[0]
    frozen = Frozen(first["eligibility"], first["verdicts"], frozenset(first["supplied_ids"]))
    output = {}
    for label, members in arms.items():
        summary = {phase: coverage(frozen, {n: row[phase] for n, row in members.items()})
                   for phase in ("before", "after")}
        for field in ("automatic", "support", "novelty", "format"):
            counts = Counter()
            for row in members.values():
                counts.update(row[field])
            summary[field] = dict(counts)
        size = sum(row["tasks"] for row in members.values())
        n = sum(row["inspected"] for row in members.values())
        output[label] = dict(runs=members, tasks=size, inspected=n, inspected_share=n / size if size else None,
                             **_group_rates(summary["automatic"]), **summary)
    return output


def publish(a, retention, manifest, seen, today):
    store, folder = retention.store, r.store_folder(a.assessment)
    tick = group.retention_guard(a, retention, seen, today)

    def read(name):
        raw = queue._existing(store, folder, name, seen)
        if raw is None:
            raise ValueError(f"missing {name}")
        return raw

    def write(name, obj):
        text = queue._encode(obj)
        old = queue._existing(store, folder, name, seen)
        tick(full=True)
        if old is None:
            r.leftovers_note(r.publish_control(store, name, text, None, 0o600, seen, folder))
        elif old != text.encode():
            raise ValueError(f"{name} differs, earlier review preserved")
        return name

    raw = read("review-key.json")
    key = _load(raw)
    fmt = key.get("receipt_format")
    if fmt not in ("current", "0.24.3"):
        raise ValueError("unsupported review receipt format")
    originals = {}

    def remember(item, review, entry):
        originals[item["run"]] = item, review, entry["kit_commit"]

    verified = queue._cases(retention, manifest, seen, tick, fmt == "0.24.3", observe=remember)
    _, packet = queue._packet(verified, a.assessment, fmt, raw)
    if read("review-queue.json") != packet.encode():
        raise ValueError("review packet changed")
    cases = json.loads(packet)["cases"]
    runs = key["runs"]
    supplied = set(manifest["input"]["supplied"])
    tasks, controls = _tasks(cases, originals, runs, supplied)
    # Bind prior human decisions and sample as well as the masked, decision-free queue.
    basis = _digest([manifest, key, {name: [commit, item["arm"],
                     [[c.key.side, c.key.finding, c.value, c.selected] for c in review.cells]]
                     for name, (item, review, commit) in originals.items()}])
    plan_name = "review-plan-v2.json"
    if a.phase == "prepare":
        per, budget = a.sample_per_stratum, a.budget_minutes
    else:
        if a.sample_per_stratum is not None or a.budget_minutes is not None:
            raise ValueError("set audit thresholds only at prepare")
        saved = _load(read(plan_name))
        per, budget = saved.get("per_stratum"), saved.get("budget_minutes")
    if type(per) is not int or type(budget) is not int or min(per, budget) < 1:
        raise ValueError("positive sample size and budget required")
    plan = dict(schema=2, basis=basis, rule="sha256-v1", per_stratum=per, budget_minutes=budget, tasks=tasks)
    if a.phase == "prepare":
        return write(plan_name, plan)
    if read(plan_name) != queue._encode(plan).encode():
        raise ValueError("review inputs or plan changed")
    binding = _digest(plan)

    def submission(name, expected, fields):
        doc = _load(read(name))
        if doc.keys() != set(fields) | {"binding"} or doc["binding"] != expected:
            raise ValueError(f"wrong review binding or fields in {name}")
        return doc

    a1, a2 = [submission(f"review-{label}.json", binding, ["answers"])["answers"] for label in ("a", "b")]
    opts = dict(seed=binding, per_stratum=per)
    sample = audit.selection(tasks, controls, a1, a2, **opts)
    for answers in (a1, a2):
        _validate(tasks, cases, supplied, answers)
    selection = dict(schema=2, plan=binding, answers=_digest([a1, a2]), sample=sample)
    name = "review-selection-v2.json"
    if a.phase == "select":
        return write(name, selection)
    if read(name) != queue._encode(selection).encode():
        raise ValueError("review selection or answers changed")
    human = submission("review-signoff.json", _digest(selection), ["resolutions", "minutes", "signed_off"])
    result = audit.audit(tasks, controls, a1, a2, human["resolutions"], **opts,
                         minutes=human["minutes"], budget_minutes=budget, signed_off=human["signed_off"])
    totals = _validate(tasks, cases, supplied, result["decisions"])
    arms = _report(tasks, originals, runs, result, totals)
    return write("review-report-v2.json", dict(schema=2, plan=binding, selection=_digest(selection),
                 assessment=a.assessment, packet=key["packet_sha256"], arms=arms, runs=runs, audit=result))
