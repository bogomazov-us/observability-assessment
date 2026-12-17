#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 - <<'PY'
import runpy
from uuid import uuid4

outcome = runpy.run_path("scripts/replay-board.py")["outcome"]
repo = {"nameWithOwner": "bogomazov-us/observability-assessment"}


def connection(*items):
    return {"nodes": list(items), "pageInfo": {"hasNextPage": False}}


def check(status, owner="", **kw):
    assert outcome(issue, owner, pr, **kw) == (status, owner)


def refuse(owner, action, session):
    try:
        outcome(issue, owner, pr, action, session)
    except ValueError:
        return
    raise AssertionError("accepted invalid claim or release")


a, b = str(uuid4()), str(uuid4())
blocker = {"number": 144, "state": "OPEN", "repository": repo}
issue = dict(number=147, state="OPEN", links=connection(), blockedBy=connection(
    dict(blocker, number=143), blocker))
rollup = {"state": "PENDING"}
pr = dict(repository=repo, baseRefName="main", isCrossRepository=False, state="MERGED",
          isDraft=True, reviewDecision=None, latestOpinionatedReviews=connection(),
          commits={"nodes": [{"commit": {"statusCheckRollup": rollup}}]})
check("Backlog")
refuse("", "claim", a)
blocker["state"] = "CLOSED"
check("Ready")
refuse("", "claim", "")
status, first = outcome(issue, "", pr, "claim", a)
assert (status, first) == ("In Progress", a)
check("In Progress", a)
check("In Progress", a, action="claim", session=a)
refuse(first, "claim", b)
refuse(first, "release", b)
assert outcome(issue, a, pr, "release", a) == ("Ready", "")
issue["blockedBy"] = connection(blocker)
pr["state"] = "OPEN"
issue["links"] = connection(pr)
check("In Progress")
refuse("", "claim", b)
pr["isDraft"] = False
check("Review", a)
pr["latestOpinionatedReviews"] = connection({"state": "CHANGES_REQUESTED"})
check("Changes Requested", a)
pr["latestOpinionatedReviews"] = connection({"state": "APPROVED"})
check("CI", a)
rollup["state"] = "FAILURE"
check("Changes Requested", a)
rollup["state"] = "SUCCESS"
check("CI", a)
pr["state"] = "CLOSED"
check("Ready")
check("In Progress", a)
pr["state"] = "MERGED"
assert outcome(issue, a, pr) == ("Done", "")
issue["links"] = connection()
issue["state"] = "CLOSED"
assert outcome(issue, a, pr) == ("Done", "")
issue.update(number=143, state="OPEN")
check("Done")
print("✓ Replay board transitions and serialized session claims")
PY
