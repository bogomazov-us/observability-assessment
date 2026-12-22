#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 - <<'PY'
import sys
sys.path.insert(0, "tools")
from replay_comparison_inputs import sre_gap_ids
from replay_findings import parse_finding
from replay_gap_hints import GapHint, sre_gap_hints
from replay_grouping import group_findings

gaps = sre_gap_ids("""### G-01 Availability
### G-02 Latency
| ID | Dimension |
|---|---|
| G-003 | Recovery |
| G-1234 | Inventory |
```
### G-99 Example
```
""")
assert gaps == {"G-01", "G-02", "G-003", "G-1234"}
text = """# F-100
**What we see.** E-101, E-102, E-103, G-01, G-01
- `G-02`

A separate paragraph cites G-003.
**Confidence and limits.** G-01
**Why it matters.** G-1234
**What follows.** G-02
**Closing criterion.** G-003
**Links.** G-003, G-01, G-003, G-99
"""
expected = (
    GapHint("G-01", "What we see", 2, True),
    GapHint("G-02", "What we see", 3, True),
    GapHint("G-003", "What we see", 5, False),
    GapHint("G-01", "Confidence and limits", 6, False),
    GapHint("G-1234", "Why it matters", 7, False),
    GapHint("G-02", "What follows", 8, False),
    GapHint("G-003", "Closing criterion", 9, False),
    GapHint("G-003", "Links", 10, False),
    GapHint("G-01", "Links", 10, False),
)
assert sre_gap_hints(text, gaps) == expected
assert sre_gap_hints(text.replace("\n", "\r\n"), gaps) == expected
assert sre_gap_hints(text, set()) == sre_gap_hints("", gaps) == ()
assert parse_finding(text, set()).gaps == {"G-01", "G-02"}
assert sre_gap_hints("""**What we see.** G-01
**What we see.** G-02
## Links
G-003""", gaps) == (
    GapHint("G-01", "What we see", 1, True),
    GapHint("G-02", "What we see", 2, False),
    GapHint("G-003", "Links", 4, False),
)
assert not sre_gap_hints("""**Links:** G-01a G-01_ XG-01 G-01-x G-01.1 G-12345
G-9 g-01 G-99 G-００
> G-01
    G-01
<!-- G-01
G-01 -->
````md
**What we see.** G-02
```
G-01
````
~~~
G-02
~~~
**Example.** G-01
G-003
**Links.** For example, G-02.
## Examples
G-003
### Links
**What we see.** G-01
""", gaps | {"G-9", "G-12345", "G-００"})
assert sre_gap_hints("**Links:** G-01.\n~~~\nG-02", gaps) == (
    GapHint("G-01", "Links", 1, False),)

for marker in ("1. Example:", "2) **Example:**", "- **Example:**", "- Example:", "+ *Example:*"):
    listing = f"**Links.**\n{marker} G-01\n  G-003\n- G-02"
    assert sre_gap_hints(listing, gaps) == (GapHint("G-02", "Links", 4, False),)
assert not sre_gap_hints("**Example.** *Links:* G-01", gaps)
for nested in ("  - G-01", "  **What we see.** G-01", "  ## Links", "  1. *Links:* G-01"):
    listing = f"**Links.**\n- Example:\n{nested}\n- G-02"
    assert sre_gap_hints(listing, gaps) == (GapHint("G-02", "Links", 4, False),)
assert sre_gap_hints("**Links.**\n1. Example:\n\n   - G-01\n2. G-02", gaps) == (
    GapHint("G-02", "Links", 5, False),)
for fence in ("```", "~~~"):
    block = f"**Links.**\n{fence}\nG-01\n    {fence}\nG-02\n   {fence}\nG-003"
    assert sre_gap_hints(block, gaps) == (GapHint("G-003", "Links", 7, False),)
assert sre_gap_hints("**Links.** <!--\n    -->\nG-01", gaps) == (
    GapHint("G-01", "Links", 3, False),)
# Compact italic labels like those in sre/example/worked-example.md.
compact = """Record. *What we see:* G-01. *Limits:* G-02.
*Closing criterion:* G-003. *Links:*
G-1234."""
assert sre_gap_hints(compact, gaps) == (
    GapHint("G-01", "What we see", 1, False),
    GapHint("G-02", "Confidence and limits", 1, False),
    GapHint("G-003", "Closing criterion", 2, False),
    GapHint("G-1234", "Links", 3, False),
)
assert not parse_finding(compact, set()).gaps

# One common input ID and no common unit. A hint cannot activate the
# same-gap exception, even when the other side cites that gap strictly.
left = "**What we see.** E-101 E-102 G-01"
right = "**What we see.** E-101 E-103\n**Links.** G-01"
assert sre_gap_hints(right, gaps) == (GapHint("G-01", "Links", 2, False),)
groups = group_findings("sre", {"F-001": parse_finding(left, set())},
                        {"F-002": parse_finding(right, set())},
                        input_ids={"E-101", "E-102", "E-103"}, reference_ids=set(),
                        run_ids=set(), gap_ids=gaps)
assert sorted(g.shape for g in groups) == ["missing", "new"]
PY
