#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 - <<'PY'
import sys

sys.path.insert(0, "tools")
from replay_comparison import Ask, Check, QuestionEvent, compare_checks, compare_questions


def rejects(function, *args):
    try:
        function(*args)
    except ValueError:
        return
    raise AssertionError(f"Expected rejection of {args}")


# Combined SRE run. Q-03 was opened by observability and absent from SRE state.
shared = {"Q-03": True, "Q-05": False, "Q-06": True}
again = Ask("Q-03", "Who is paged when a wallet top-up fails?")
new = Ask("Q-07", "Is an incident without severity minor?")
state = [Ask("Q-03", "Old wording"), new]
expected = (
    QuestionEvent("Q-03", again.wording, True),
    QuestionEvent("Q-07", new.wording, False),
)
assert compare_questions(shared, [again, new]) == expected
assert compare_questions(shared, [again, again, new], state) == expected
assert compare_questions(shared, [Ask("Q-06", "Paging route?"), Ask(None, again.wording)]) == (
    QuestionEvent("Q-06", "Paging route?", True),
    QuestionEvent("Q-07", again.wording, False),
)
assert compare_questions({}, [Ask(None, "First?")]) == (QuestionEvent("Q-01", "First?", False),)
assert compare_questions({"Q-100": False, "Q-99": True}, [Ask(None, "A?"), Ask(None, "B?")]) == (
    QuestionEvent("Q-101", "A?", False), QuestionEvent("Q-102", "B?", False),
)
rejects(compare_questions, shared, [Ask("Q-05", "Closed?")])
rejects(compare_questions, shared, [Ask("Q-08", "Skipped?")])

query = Check("query", "metrics", "sum(errors)", "count failures")
code = Check("code read", "wallet", "src/errors.py", "verify handling")
unknown = "comparability unknown"
for assessment in ("observability", "sre"):
    def compare(entries):
        return compare_checks(assessment, [query], {assessment: entries})[0]

    assert compare([]) == "new"
    assert compare(None) == unknown
    assert compare_checks(assessment, [query], {}) == (unknown,)
    assert compare([Check()]) == unknown
    assert compare([Check(source="metrics", purpose=" ")]) == unknown
    for field in query._fields:
        partial = query._replace(**{field: None})
        different = query._replace(**{field: "other"})
        assert compare([different, Check(**{field: "other"})]) == "new"
        assert compare([different, partial]) == unknown
        assert compare([partial, different, query]) == "not new"
        assert compare([query, partial]) == "not new"

both = {"observability": [query], "sre": [code]}
rows = [query, code, query]
assert compare_checks("observability", rows, both) == ("not new", "new", "not new")
assert compare_checks("sre", rows, both) == ("new", "not new", "new")
assert compare_checks("sre", [query], {"observability": [query], "sre": [Check()]}) == (unknown,)
rejects(compare_checks, "combined", rows, both)
rejects(compare_checks, "sre", [Check(source="wallet")], both)
print("Replay D6 question and check comparisons passed")
PY
