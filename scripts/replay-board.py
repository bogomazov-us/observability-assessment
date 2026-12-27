# SPDX-License-Identifier: Apache-2.0
"""Reconcile Replay and Diagnostic Traceability issues. Only the serialized Actions job may write the board."""
import json
import os
import re
import subprocess

REPO = "bogomazov-us/observability-assessment"
PR = """
number state isDraft headRefOid baseRefName isCrossRepository repository { nameWithOwner }
labels(first:100) { nodes { name } pageInfo { hasNextPage } }
reviewDecision latestOpinionatedReviews(first:50) { nodes { state } pageInfo { hasNextPage } }
commits(last:1) { nodes { commit { statusCheckRollup { state } } } }
"""
QUERY = """
query($cursor:String) {
  organization(login:"bogomazov-us") { projectV2(number:1) {
    id title closed
    status:field(name:"Status"){...on ProjectV2SingleSelectField{id options{id name}}}
    session:field(name:"Session ID"){...on ProjectV2Field{id}}
    items(first:50,after:$cursor){ pageInfo{hasNextPage endCursor} nodes {
      id
      status:fieldValueByName(name:"Status"){...on ProjectV2ItemFieldSingleSelectValue{name}}
      session:fieldValueByName(name:"Session ID"){...on ProjectV2ItemFieldTextValue{text}}
      content{...on Issue{
        number title state repository{nameWithOwner}
        blockedBy(first:50){pageInfo{hasNextPage} nodes{number state repository{nameWithOwner}}}
        links:closedByPullRequestsReferences(first:10,includeClosedPrs:true){
          pageInfo{hasNextPage} nodes{...Pr}
        }
      }}
    }}
  }}
  repository(owner:"bogomazov-us",name:"observability-assessment"){
    legacy:pullRequest(number:142){...Pr}
  }
}
fragment Pr on PullRequest {""" + PR + "}"


def api(query, **variables):
    args = ["gh", "api", "graphql", "-f", "query=" + query]
    for key, value in variables.items():
        args.extend(["-f", key + "=" + value])
    return json.loads(subprocess.check_output(args))["data"]


def nodes(connection):
    if connection["pageInfo"]["hasNextPage"]:
        raise RuntimeError("Incomplete GitHub response. Extend pagination before syncing.")
    return connection["nodes"]


def phase(pr):
    reviews = {r["state"] for r in nodes(pr["latestOpinionatedReviews"])}
    decision = pr["reviewDecision"]
    checks = pr["commits"]["nodes"][-1]["commit"]["statusCheckRollup"]
    if decision == "CHANGES_REQUESTED" or "CHANGES_REQUESTED" in reviews:
        return "Changes Requested"
    # External reviewers can request changes only for the revision they read.
    marker = "replay:changes-requested:" + pr["headRefOid"][:20]
    if any(label["name"] == marker for label in nodes(pr["labels"])):
        return "Changes Requested"
    if pr["isDraft"]:
        return "In Progress"
    if checks and checks["state"] in ("FAILURE", "ERROR"):
        return "Changes Requested"
    if decision == "APPROVED" or (not decision and "APPROVED" in reviews):
        return "CI"
    return "Review"


def outcome(issue, owner, legacy, action="sync", session=""):
    # PR 142 predates its issue. All other stories use GitHub closing links.
    prs = nodes(issue["links"]) + ([legacy] if issue["number"] == 143 else [])
    prs = [p for p in prs if p["repository"]["nameWithOwner"] == REPO
           and p["baseRefName"] == "main" and not p["isCrossRepository"]]
    done = issue["state"] == "CLOSED" or any(p["state"] == "MERGED" for p in prs)
    blocked = any(b["state"] != "CLOSED" and not (
        b["repository"]["nameWithOwner"] == REPO and b["number"] == 143 and legacy["state"] == "MERGED"
    ) for b in nodes(issue["blockedBy"]))
    active = [p for p in prs if p["state"] == "OPEN"]
    if action != "sync":
        if not re.fullmatch(r"[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}", session):
            raise ValueError("Expected a session UUID")
        if owner and owner != session:
            raise ValueError("Another session owns this issue")
        if action == "claim":
            if done or blocked or (active and not owner):
                raise ValueError("Issue is closed, blocked or already has an active PR")
            owner = session
        elif action == "release" and owner:
            owner = ""
        else:
            raise ValueError("Invalid operation or no active claim")
    if done:
        return "Done", ""
    if active:
        phases = {phase(p) for p in active}
        return next(s for s in ("Changes Requested", "In Progress", "Review", "CI") if s in phases), owner
    if owner:
        return "In Progress", owner
    return ("Backlog" if blocked else "Ready"), ""


def write(project, item, field, key, value):
    args = dict(p=project["id"], i=item["id"], f=project[field]["id"])
    if not value:
        api("""mutation($p:ID!,$i:ID!,$f:ID!){clearProjectV2ItemFieldValue(
            input:{projectId:$p,itemId:$i,fieldId:$f}){__typename}}""", **args)
    else:
        api("""mutation($p:ID!,$i:ID!,$f:ID!,$v:String!){updateProjectV2ItemFieldValue(
            input:{projectId:$p,itemId:$i,fieldId:$f,value:{""" + key +
            """:$v}}){__typename}}""", **args, v=value)


def replay_issue(issue):
    """Only explicitly scoped stories from this repository on the configured project."""
    return bool(issue and issue.get("repository", {}).get("nameWithOwner") == REPO
                and (issue.get("title", "").startswith("[Replay ")
                     or re.match(r"^\[DT-0[1-8]\] ", issue.get("title", ""))))


def project_data():
    """Collect all pages before writing any field, including a pending claim."""
    data = api(QUERY)
    project = data["organization"]["projectV2"]
    items = project["items"]
    seen = set()
    while items["pageInfo"]["hasNextPage"]:
        cursor = items["pageInfo"]["endCursor"]
        if not cursor or cursor in seen:
            raise RuntimeError("Invalid project cursor")
        seen.add(cursor)
        page = api(QUERY, cursor=cursor)["organization"]["projectV2"]
        if page["id"] != project["id"] or page["closed"]:
            raise RuntimeError("Project changed during sync")
        items["nodes"].extend(page["items"]["nodes"])
        items["pageInfo"] = page["items"]["pageInfo"]
    return data


def main():
    action = os.getenv("OPERATION") or "sync"
    target = int(os.getenv("ISSUE") or 0)
    session = os.getenv("SESSION_ID", "")
    data = project_data()
    project = data["organization"]["projectV2"]
    if project["title"] != "Replay 0.24.0" or project["closed"]:
        raise RuntimeError("Unexpected or closed project")
    options = {o["name"]: o["id"] for o in project["status"]["options"]}
    changes = []
    matched = False
    for item in nodes(project["items"]):
        issue = item["content"]
        if not replay_issue(issue):
            continue
        number = issue["number"]
        if action != "sync" and target != number:
            continue
        owner = (item["session"] or {}).get("text", "")
        old = (item["status"] or {}).get("name")
        status, new = outcome(issue, owner, data["repository"]["legacy"], action, session)
        print(f"#{number} {old} -> {status}")
        if owner != new:
            changes.append((item, "session", "text", new))
        if old != status:
            changes.append((item, "status", "singleSelectOptionId", options[status]))
        if action != "sync":
            matched = True
            break
    if action != "sync" and not matched:
        raise ValueError("Unknown Replay issue")
    if os.getenv("APPLY") == "yes":
        for change in changes:
            write(project, *change)
        if action == "claim":
            check = api("""query($id:ID!){node(id:$id){...on ProjectV2Item{
              fieldValueByName(name:"Session ID"){...on ProjectV2ItemFieldTextValue{text}}
            }}}""", id=item["id"])
            if check["node"]["fieldValueByName"]["text"] != session:
                raise RuntimeError("Claim was not confirmed")
            print("Claim confirmed")
    print(f"{len(changes)} field changes")


if __name__ == "__main__":
    main()
