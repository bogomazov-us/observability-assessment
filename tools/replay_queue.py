# SPDX-License-Identifier: Apache-2.0
"""Private second-pass review. Never read decisions into the reviewer packet."""
from dataclasses import asdict
import json
import re
import secrets
import stat

import replay as r
import replay_collect as collect
import replay_group as group
from replay_composites import composites_from_fragments, suggest_fragments
from replay_grouping import explain_link
from replay_lifecycle import LifecycleError

_KEY = "review-key.json"
_QUEUE = "review-queue.json"


def _encode(obj):
    return json.dumps(obj, ensure_ascii=False, sort_keys=True, indent=2) + "\n"


def _mask(text):
    """Hide common explicit labels. The operator still checks free text before handoff."""
    text = re.sub(r"(?i)(?<![^\W_])(?:baseline|candidate)(?:[-_ ]\d+)?(?![^\W_])", "[arm]", text)
    text = re.sub(r"(?i)((?:model|kit)\s+version\s+)\d+(?:\.\d+)*", r"\1[version]", text)
    return re.sub(r"(?i)(?<![^\W_])v?\d+\.\d+\.\d+(?![^\W_])", "[version]", text)


def _case(item, review, left, right, catalogues):
    # Keep every original decision row, even if no candidate is suggested.
    pairs = suggest_fragments(item["reference"], item["replay"], item["groups"],
                              gap_ids=catalogues["gap_ids"])
    links = []
    possible = set()
    for pair in pairs:
        trace = explain_link(item["assessment"], left[pair.reference], right[pair.replay], **catalogues)
        row = asdict(pair)
        if row["alternative"]:
            row["alternative"]["terms"] = [_mask(t) for t in row["alternative"]["terms"]]
        # Distinguish corroborated suggestions without dropping single-signal
        # candidates. SRE has stage 3 gaps, observability uses function IDs.
        anchor = pair.reference_gaps if item["assessment"] == "sre" else trace["shared_units"]
        review_first = bool(pair.alternative and anchor)
        links.append(dict(row, strict_link=trace, review_first=review_first))
        if pair.replay_shape == "new":
            possible.add(pair.replay)
    links.sort(key=lambda link: not link["review_first"])
    composites = [{"shape": c.shape, "pairs": [[p.reference, p.replay] for p in c.fragments]}
                  for c in composites_from_fragments(pairs)]
    tasks = [{"side": c.key.side, "finding": c.key.finding, "choices": c.choices,
              "check_novelty": c.kind == "new" and c.key.finding in possible,
              "supplied": c.supplied, "decision": None, "rationale": None}
             for c in review.cells]
    return {
        "findings": {side: {fid: _mask(body) for fid, body in item[side].items()}
                     for side in ("reference", "replay")},
        "groups": [{"shape": g.shape, "reference": g.reference, "replay": g.replay}
                   for g in item["groups"]],
        "tasks": tasks, "links": links, "composites": composites,
    }


def _cases(retention, manifest, seen, tick, legacy, *, observe=None):
    store = retention.store
    folder = r.store_folder(manifest["assessment"])
    runs = group.verified_ledger(retention, manifest, seen)
    details = {}

    def remember(name, left, right, **catalogues):
        details[name] = left, right, catalogues

    def load(entry):
        path = f"{store}/{folder}/runs/{entry['run']}"
        return collect.verified_publication(path, manifest, entry, store, seen, tick, legacy=legacy)[0]

    for entry in runs:
        if entry["collection"] == "collected":
            if entry["outcome"] != "completed":
                load(entry)
        elif (entry["collection"], entry["outcome"]) != ("discarded", "stopped"):
            raise LifecycleError("unfinished or inconsistent run")
    items = group.grouped_runs(store, manifest, seen, tick, runs, load, inspect_run=remember)
    if not items:
        raise LifecycleError("no completed runs to review")
    cases = {}
    for item in items:
        tick()
        name = item["run"]
        review = group.read_review(store, seen, item)
        if observe:
            observe(item, review, next(e for e in runs if e["run"] == name))
        cases[name] = _case(item, review, *details[name])
    return cases


def _existing(store, folder, name, seen):
    base = f"{store}/{folder}"
    with collect._folder(base, seen) as fd:
        info, why = r.entry_in(fd, name)
        if why or (info and (not stat.S_ISREG(info[2]) or info[2] & 0o077)):
            raise LifecycleError(f"unsafe review file: {name}")
        if info is None:
            return None
        return collect._read(base, name, seen, info[:2])


def _packet(cases, kind, receipt_format, saved):
    # One random, private seed per export. Recreate the same opaque labels on retry.
    if saved is None:
        seed = secrets.token_hex(32)
    else:
        try:
            seed = json.loads(saved)["seed"]
            if not isinstance(seed, str) or not re.fullmatch("[a-f0-9]{64}", seed):
                raise ValueError
        except (ValueError, TypeError, KeyError, RecursionError):
            raise LifecycleError("invalid review key") from None
    codes = {r.sha256((seed + ":" + name).encode())[:32]: name for name in cases}
    packet = _encode({"schema": 1, "assessment": kind, "cases": {k: cases[v] for k, v in codes.items()}})
    key = _encode({"schema": 1, "seed": seed, "runs": codes, "receipt_format": receipt_format,
                   "packet_sha256": r.sha256(packet.encode())})
    if saved is not None and key.encode() != saved:
        raise LifecycleError("review key or inputs changed")
    return key, packet


def publish(a, retention, manifest, seen, today):
    """Under the engagement lock, after retention and the original freeze are verified."""
    tick = group.retention_guard(a, retention, seen, today)
    store, folder = retention.store, r.store_folder(a.assessment)
    cases = _cases(retention, manifest, seen, tick, a.receipt_format == "0.24.3")
    tick(full=True)
    saved = _existing(store, folder, _KEY, seen)
    current = _existing(store, folder, _QUEUE, seen)
    key, packet = _packet(cases, a.assessment, a.receipt_format, saved)
    if current is not None and (saved is None or current != packet.encode()):
        raise LifecycleError("review queue differs, leaving existing files untouched")
    # A failure after the key is published can resume with the same labels.
    for name, old, text in ((_KEY, saved, key), (_QUEUE, current, packet)):
        tick(full=True)
        if old is None:
            r.leftovers_note(r.publish_control(store, name, text, None, 0o600, seen, folder))
    return len(cases)
