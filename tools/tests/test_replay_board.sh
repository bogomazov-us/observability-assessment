#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 - <<'PY'
import runpy
from uuid import uuid4

board = runpy.run_path("scripts/replay-board.py")
outcome = board["outcome"]
repo = {"nameWithOwner": "bogomazov-us/observability-assessment"}


for number, story in [(143, "2.4"), (168, "4.2a"), (169, "3.3a"), (999, "7.1")]:
    item = dict(number=number, repository=repo, title=f"[Replay {story}] Test")
    assert board["replay_issue"](item)
    assert not board["replay_issue"](dict(item, title="Other project"))
    assert not board["replay_issue"](dict(item, repository={"nameWithOwner": "other/repo"}))
assert not board["replay_issue"](None)
assert not board["replay_issue"]({})
for title in ("[DT-01] First", "[DT-08] Integration"):
    assert board["replay_issue"](dict(item, title=title))
    assert not board["replay_issue"](dict(item, title=title, repository={"nameWithOwner":"other/repo"}))
for title in ("DT-01", "[DT-00] X", "[DT-09] X", "[DT-01]other"):
    assert not board["replay_issue"](dict(item, title=title))


def page(rows, cursor):
    items = dict(nodes=rows, pageInfo=dict(hasNextPage=bool(cursor), endCursor=cursor))
    return {"organization":{"projectV2":dict(id="board", closed=False, items=items)}}


fetch = board["project_data"]
original = fetch.__globals__["api"]
try:
    fetch.__globals__["api"] = lambda q, cursor=None: (
        page(list(range(50)), "next") if cursor is None else page(list(range(50,56)), None))
    result = fetch()["organization"]["projectV2"]["items"]
    assert board["nodes"](result) == list(range(56))
    fetch.__globals__["api"] = lambda q, **kw: page([], "stuck")
    try:
        fetch()
    except RuntimeError:
        pass
    else:
        raise AssertionError("repeated cursor accepted")
finally:
    fetch.__globals__["api"] = original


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
          labels=connection(), headRefOid="a" * 40, isDraft=True, reviewDecision=None, latestOpinionatedReviews=connection(),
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
marker = {"name": "replay:changes-requested:" + "a" * 20}
pr["labels"] = connection(marker)
check("Changes Requested", a)
rollup["state"] = "SUCCESS"
check("Changes Requested", a)
pr["labels"] = connection()
check("Review", a)
pr["labels"] = connection(marker, {"name": "unrelated"})
pr["headRefOid"] = "b" * 40
check("Review", a)
pr["latestOpinionatedReviews"] = connection({"state": "CHANGES_REQUESTED"})
check("Changes Requested", a)
pr["latestOpinionatedReviews"] = connection({"state": "APPROVED"})
check("CI", a)
pr["labels"] = connection({"name": "replay:changes-requested:" + "b" * 20})
check("Changes Requested", a)
pr["labels"] = connection()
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

# The workflow holding the project token must always run trusted code.
python3 - <<'PY'
from pathlib import Path
import yaml

folder = Path(".github/workflows")
def workflow(name):
    return yaml.load((folder / name).read_text(), Loader=yaml.BaseLoader)

board = workflow("replay-board.yml")
events = workflow("replay-events.yml")
ci = workflow("ci.yml")
assert set(board["on"]) == {"workflow_run", "workflow_dispatch", "schedule", "issues"}
trigger = board["on"]["workflow_run"]
assert set(trigger["workflows"]) == {ci["name"], events["name"]}
assert set(trigger["types"]) == {"requested", "completed"}
assert "pull_request" in ci["on"]
assert set(events["on"]["pull_request"]["types"]) == {
    "edited", "ready_for_review", "converted_to_draft", "labeled", "unlabeled", "closed"}
assert set(events["on"]["pull_request_review"]["types"]) == {"submitted", "dismissed", "edited"}
assert events["permissions"] == {}
assert "secrets." not in str(events) and "uses" not in events["jobs"]["notify"]["steps"][0]
steps = board["jobs"]["sync"]["steps"]
assert steps[0]["with"]["ref"] == "refs/heads/main"
assert steps[0]["with"]["persist-credentials"] == "false"
print("✓ Replay PR events and trusted workflow separation")
PY

# Exercise the helper without a network or a real PR.
(
  export reviewed=0123456789abcdef0123456789abcdef01234567
  export label="replay:changes-requested:0123456789abcdef0123"
  function gh() {
    case "$1 $2" in
      "pr view") echo "$reviewed" ;;
      "api --paginate") echo "${existing:-unrelated}" ;;
      "label create") test "$3" = "$label" && echo created ;;
      "pr edit") test "$3" = 166 && test "$7" = "$label" && echo applied ;;
      *) return 1 ;;
    esac
  }
  export -f gh
  helper=scripts/replay-review.sh
  if bash "$helper" 166 "${reviewed:0:7}" 2>/dev/null; then exit 1; fi
  if bash "$helper" 166 "a${reviewed:1}" 2>/dev/null; then exit 1; fi
  result=$(bash "$helper" 166 "$reviewed")
  test "$result" = $'created\napplied'
  result=$(existing="$label" bash "$helper" 166 "$reviewed")
  test "$result" = applied
  echo "✓ External review labels match the reviewed revision"
)
