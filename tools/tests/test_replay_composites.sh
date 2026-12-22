#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 - <<'PY'
from copy import deepcopy
import sys

sys.path.insert(0, "tools")
from replay_composites import composites_from_fragments, suggest_composites, suggest_fragments
from replay_gap_hints import GapHint
from replay_grouping import Group

ref = {"A": "Archive snapshots\n**Links.** G-01 G-02 G-99", "B": "Archive snapshots"}
run = {"Z": "**What we see.** G-01 G-99\n**Links.** G-01",
       "X": "Archive snapshots\n**Links.** G-02", "A": ""}
groups = [Group("one_to_one", ("A",), ("A",), (), ()),
          Group("missing", ("B",), (), (), ()),
          Group("malformed", (), ("X",), (), ()),
          Group("new", (), ("Z",), (), ())]
ids = {"G-01", "G-02"}
original = deepcopy((ref, run, groups, ids))
pairs = suggest_fragments(ref, run, iter(groups), gap_ids=ids)
strict, both, gap, lexical = pairs
assert strict.original and strict.reference == strict.replay == "A"
assert strict.alternative is None and not strict.competing
assert both.replay_shape == "malformed" and both.competing and not both.original
assert both.alternative.terms == ("archive", "snapshots")
assert both.reference_gaps == both.replay_gaps == (GapHint("G-02", "Links", 2, False),)
assert gap.alternative is None and not gap.original and gap.replay_shape == "new"
assert gap.reference_gaps == (GapHint("G-01", "Links", 2, False),)
assert gap.replay_gaps == (GapHint("G-01", "What we see", 1, True), GapHint("G-01", "Links", 2, False))
assert lexical.reference_shape == "missing" and lexical.alternative.similarity == 1
assert not lexical.reference_gaps and not lexical.replay_gaps
split, merge = composites_from_fragments(reversed(pairs))
assert split.shape == "split" and split.fragments == (strict, both, gap)
assert merge.shape == "merge" and merge.fragments == (both, lexical)
assert suggest_composites(dict(reversed(list(ref.items()))), dict(reversed(list(run.items()))),
                          reversed(groups), gap_ids=ids) == (split, merge)
assert (ref, run, groups, ids) == original

# Fresh run with reused IDs, no lexical overlap. Gap-only hints cannot
# change strict membership. Without verified definitions they disappear.
other = {"A": "", "X": "**Links.** G-01", "Z": ""}
only, = suggest_composites(ref, other, groups, gap_ids=ids)
assert only.fragments[0] == strict
assert not only.fragments[1].original and only.fragments[1].alternative is None
assert suggest_fragments(ref, other, groups) == (strict,)
assert suggest_composites(ref, other, groups) == ()
assert (ref, run, groups, ids) == original

# Ties and existing splits stay intact. A single alternative is still
# available to the review queue, without being presented as a composite.
one = {"B": ref["B"]}
ties = {"X": one["B"], "Z": one["B"]}
tied, = suggest_composites(one, ties, groups[1:], limit=1)
assert [p.replay for p in tied.fragments] == ["X", "Z"]
assert not suggest_composites(one, ties, [Group("split", ("B",), ("X", "Z"), (), ())])
single, = suggest_fragments(one, {"X": one["B"]}, groups[1:3])
assert single.alternative and not composites_from_fragments([single])
assert not suggest_composites({}, {}, [])
for invalid in (groups[1:], groups[:-1], groups + groups[1:2]):
    try:
        suggest_composites(ref, run, invalid)
    except ValueError as error:
        assert "exactly once" in str(error)
    else:
        raise AssertionError("accepted inconsistent groups")
PY
