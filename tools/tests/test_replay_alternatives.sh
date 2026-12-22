#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 - <<'PY'
from copy import deepcopy
import sys

sys.path.insert(0, "tools")
from replay_alternatives import suggest_alternatives
from replay_grouping import Group


def group(shape, left=(), right=()):
    return Group(shape, tuple(left), tuple(right), (), ())


ref = {"F-001": "Restore archive snapshots", "F-002": "Archive snapshots",
       "F-003": "Banner colour", "F-004": ""}
run = {"F-004": "ARCHIVE snapshots restore", "F-001": "Restore archive snapshots",
       "F-003": "restore archive snapshots", "F-002": "archive snapshots",
       "F-005": "Restore archive snapshots", "F-006": "archive expiry", "F-007": ""}
groups = [
    group("split", ["F-001"], ["F-003", "F-005"]),
    group("missing", ["F-002"]),
    group("one_to_one", ["F-003"], ["F-004"]),
    group("malformed", ["F-004"]),
    group("new", right=["F-001"]),
    group("malformed", right=["F-002"]),
    group("new", right=["F-006"]),
    group("malformed", right=["F-007"]),
]
original = deepcopy((ref, run, groups))
hints = suggest_alternatives(ref, run, groups)
assert (ref, run, groups) == original
assert hints == suggest_alternatives(dict(reversed(list(ref.items()))),
                                     dict(reversed(list(run.items()))), reversed(groups))
assert [(a.replay, a.shape) for a in hints if a.reference == "F-001"] == [
    ("F-001", "new"), ("F-004", "one_to_one"), ("F-002", "malformed")]
assert hints[0].similarity == hints[1].similarity == 1
assert 0 < hints[2].similarity < 1
assert hints[0].terms == ("restore", "snapshots", "archive")
assert {h.reference for h in hints} == {"F-001", "F-002"}
# Ties cross both the first and the default cutoff. Do not silently choose.
assert [h.replay for h in hints if h.reference == "F-002"] == [
    "F-002", "F-001", "F-003", "F-004", "F-005"]
assert suggest_alternatives(ref, run, groups, limit=1) == hints[:2] + hints[3:4]


def compare(a, b):
    return suggest_alternatives({"X": a}, {"X": b},
                                [group("missing", ["X"]), group("new", right=["X"])])


schema = """# F-001
| Status | Date | Source | Evidence level |
| assumption | 2020-01-01 | release log | agent |
**Severity:** P2 · **Implementation:** absent
**What we see.** E-001, G-01 S-01 J1.2, F-001
**Confidence and limits.** Medium, review pending
**Why it matters.** The
**What follows.** Moves SRE dimension 6. **Model:** sre
**Closing criterion.**
**Links.** Release log
"""
assert not compare(schema, schema)
assert not compare(schema + "\n", "")
assert not compare("No archive snapshots", "No archive inventory")
assert not compare("Storage quota exhausted", "Frontend navigation")
for layout in ("*What we see:* E-01. *Why it matters:*",
               "## What we see\nE-01\n## Closing criterion",
               "**What we see.** E-01 **Why it matters.**"):
    assert not compare("# F-001 Disk\n" + layout,
                       "# F-002 Clock\n" + layout.replace("E-01", "E-02"))
plain = "Restore archive snapshots"
for layout in ("**Severity:** P2\n\n", "*Limits:* Other notes. *Why it matters:* ",
               "## Severity\nP2\n## What we see\n"):
    assert compare(layout + plain, plain)[0].similarity == 1
compact = ("**F-011 · Disk.** confirmed, 2027-06-22, tenant · P2: missing check · "
           "Model: sre, dimension 6 · proposed, absent, untested. *What we see:* E-01. "
           "*Limits:* Unknown. *Why it matters:* ")
assert not compare(compact, compact.replace("Disk", "Clock"))
assert compare(compact + plain, plain)[0].terms == ("archive", "restore", "snapshots")
observed = schema.replace("E-001", "Archive snapshots E-001")
assert compare(observed, "Snapshots archive")[0].similarity == 1
assert compare("restore backup", "restore backup")[0].terms == ("backup", "restore")
assert len(compare("alpha beta gamma delta epsilon zeta", "alpha beta gamma delta epsilon zeta")[0].terms) == 5
assert not suggest_alternatives({}, {}, [])
assert not suggest_alternatives({}, run, [group("new", right=run)])
assert not suggest_alternatives(ref, {}, [group("missing", ref)])
for gs, limit in [(groups[:-1], 3), (groups + groups, 3), (groups, 0), (groups, True)]:
    try:
        suggest_alternatives(ref, run, gs, limit=limit)
    except ValueError:
        pass
    else:
        raise AssertionError("accepted bad accounting or limit")
PY
