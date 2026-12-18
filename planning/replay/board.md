# Replay board

[Board](https://github.com/orgs/bogomazov-us/projects/1/views/1) ·
[Session IDs and status](https://github.com/orgs/bogomazov-us/projects/1/views/2)

## Before starting work

Run `bash scripts/replay-session.sh claim 145` from the agent's session, replacing 145
with the issue number. Wait for the final confirmation before editing. Each Codex thread
gets a stable public UUID derived from its thread ID. Outside Codex set REPLAY_SESSION to
a fresh UUID once per session. Never share a session between concurrent workers.

The Actions concurrency group serializes the check and write. A pending run can be
superseded. Retry with the same ID after cancellation or a lost response. A failed,
skipped or unconfirmed run gives no permission to start. The same owner can reclaim.
Only use the workflow to write Session ID. This is cooperative coordination between
agents with repository write access. A public UUID is not authentication.

Use `Closes #145` in the PR body. Keep the claim through review. To hand off before a
PR exists, run `bash scripts/replay-session.sh release 145` from the original session.
An open PR itself blocks new claims. For an abandoned session, first verify the worker
has stopped, then have the coordinator dispatch release with the recorded UUID.
Do not rerun old claim or release jobs. Start a new dispatch.

## External review

When an external reviewer requests changes, run this from a checkout with GitHub
label permissions. Supply the PR number and the **full SHA the reviewer read**.

```sh
bash scripts/replay-review.sh 166 "$reviewed_sha"
```

The helper refuses a stale SHA and adds a PR label named
`replay:changes-requested:<first 20 SHA characters>`. Only the label for the
current head counts. Adding or removing a label triggers reconciliation.
A new head ignores the old label automatically, even if the old review arrived
during a push. Remove the matching label from the PR to retract a request on
the same revision. Old labels can be removed without changing the new verdict.

Use GitHub reviews for approvals. Moving the card manually only lasts until
the next sync. The label affects the board only and does not block a merge.

## Rules

The workflow reconciles issues on the Replay 0.24.0 project in this repository whose
titles start with `[Replay `. Add new issues to the project with that prefix and set
their GitHub dependencies before claiming them. There is no issue number allowlist.
The reader rejects incomplete pages (currently over 50 project items).
The workflow reads current GitHub data, including internal PRs
targeting main. PR 142 predates issue 143 and counts as its closing link. Other PRs
need a GitHub closing link.

| Condition | Status |
| --- | --- |
| Issue closed or linked PR merged | Done, clear Session ID |
| GitHub or current external review requests changes, or non-draft checks failed | Changes Requested |
| Draft PR | In Progress |
| Ready PR awaiting approval | Review |
| Approved, checks pending or passed, awaiting merge | CI |
| No open PR, claimed | In Progress |
| Unclaimed, no PR, any open blocker | Backlog |
| Unclaimed, no PR, all blockers closed | Ready |

A closed unmerged PR retains its session until release. Multiple open PRs use the
first applicable PR state above. Blockers prevent new claims. Adding a blocker
does not evict an existing worker. The workflow never merges, closes issues or tags.

## Setup

Configure REPLAY_PROJECT_TOKEN in repository Actions secrets for project write and
repository read access to issues, PRs and checks. Merge the workflow to main.
Run the Replay board workflow with sync for the initial reconciliation.
The ci workflow triggers reconciliation on PR open, reopen and push, and again when
checks finish. Replay events covers PR edits, draft transitions, closure, labels and reviews.
It runs without permissions, checkout or secrets. Its completion triggers Replay board
on main, which queries GitHub directly and consumes no PR artifacts. Issue closure
and reopening also trigger updates. A half-hourly schedule repairs missed events
and dependency edits. Run `python3 scripts/replay-board.py`
with an authorized gh session for a read-only preview. Use the serialized workflow
for writes. Run `bash tools/tests/test_replay_board.sh` for offline tests.
