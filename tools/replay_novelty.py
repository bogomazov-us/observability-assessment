# SPDX-License-Identifier: Apache-2.0
"""Private second-review overlay for a verified schema-1 queue. Never mutate the packet."""

NOVELTY = ("duplicate", "overlap", "new", "unclear")
SUPPORT = ("supported", "unsupported", "not_reviewed")


def targets(case, supplied):
    """Return support targets and separate format checks. Include unlinked findings."""
    tasks = {t["finding"]: SUPPORT for t in case["tasks"]
             if t["side"] == "replay" and not t["supplied"] and t["finding"] not in supplied}
    for group in case["groups"]:
        if group["shape"] == "malformed":
            for fid in group["replay"]:
                if fid not in supplied:
                    tasks[fid] = ("format",)
    return tasks


def validate(code, case, supplied, answers):
    """Validate one complete case, keyed by Replay finding ID, and count each target once.

    Peers use the opaque case prefix even if the local F-number is unique today.
    The caller supplies the original frozen supplied IDs and verified case.
    """
    expected = targets(case, supplied)
    if not isinstance(answers, dict) or answers.keys() != expected.keys():
        raise ValueError("missing or unexpected Replay answers")
    references = {f"{code}/{fid}" for fid in case["findings"]["reference"]}
    counts = {"support": dict.fromkeys(SUPPORT, 0), "novelty": dict.fromkeys(NOVELTY, 0),
              "format": dict.fromkeys(NOVELTY, 0)}
    for fid, choices in expected.items():
        row = answers[fid]
        if not isinstance(row, dict):
            raise ValueError("expected Replay answer")
        decision, novelty = row.get("decision"), row.get("novelty")
        peers, rationale = row.get("peers"), row.get("rationale")
        if (decision not in choices or novelty not in NOVELTY
                or not isinstance(rationale, str) or not rationale.strip()):
            raise ValueError("invalid support, novelty or rationale")
        if (not isinstance(peers, list)
                or not all(isinstance(p, str) and p in references for p in peers)
                or len(peers) != len(set(peers))
                or (novelty in ("duplicate", "overlap") and not peers)
                or (novelty == "new" and peers)):
            raise ValueError("invalid novelty peers")
        if decision == "format":
            counts["format"][novelty] += 1
        else:
            counts["support"][decision] += 1
            counts["novelty"][novelty] += 1
    return counts
