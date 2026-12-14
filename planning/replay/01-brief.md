# Replay: analyst brief (phase 1)

**Status:** draft for review. **Backlog:** item 33. **Next phase:** requirements, [02-prd.md](02-prd.md).

## Problem

A kit release changes the stage prompts, the rule files and the tools. Today the only measure
of whether a release made the agent better or worse is the next real engagement:

- it comes weeks after the release;
- it is a different client, a different codebase and a different scope, so a change in the
  results cannot be told apart from a change in the inputs;
- by the time a regression shows, more releases have shipped on top of it.

`tools/harness-metrics.py` already compares harness versions across engagements
([harness-metrics.md](../../tools/harness-metrics.md#comparing-harness-versions)), and says
itself that such a difference is "a signal to look at, not a measured" effect: the inputs differ.

## Idea

Run the stages of a **confirmed** engagement again, with the new harness, on the inputs that
engagement froze, and compare the new draft with the confirmed result finding by finding.

- **Frozen inputs:** what the agent read the first time, kept as a snapshot: the evidence
  records and the exports and captures they cite, and the owner's answers as the decision
  register recorded them. No client system is queried and no new question is asked.
- **Separate output:** the replay writes into a store the client's leave names, outside the
  engagement's git history; the confirmed result is read, never written. (Revised in
  [02-prd.md](02-prd.md), D8.)
- **Comparison:** a tool groups each replayed finding with the confirmed ones that may
  correspond, by the evidence it cites and the function it is about; a person decides whether
  they agree. (Revised in [03-architecture.md](03-architecture.md#grouping-fr12-fr13-open-question-4).)
- **Review of correspondence groups:** a person adjudicates each reference finding against the
  replay findings grouped with it, and each new replay finding, not the whole report again.

## What it measures, and what it does not

| It measures | It does not measure |
|---|---|
| How close a harness version comes to a result a reviewer already accepted, on the same inputs | Whether the confirmed result was right: the reviewer saw it, so it is not an independent check |
| Which findings a version gains or loses, and where severity or scope moves | Live behaviour: a finding that rested on the state of a system at the time cannot be re-checked from a snapshot |
| Whether a version needs information the earlier one did not ask for (a question it cannot answer from the snapshot) | The 70 % target in [agent-harness.md](../../method/agent-harness.md#measuring-the-harness): replay results are reported in a section of their own and never count towards it |

The last row is the main guard against misuse. A replay share is a regression signal for the
kit's authors, not a quality figure for a client or a sales claim.

## Who uses it

| Who | Uses it to |
|---|---|
| Kit maintainer | Check a release candidate before tagging it, and see what changed |
| Engagement lead | Learn what a newer harness would have found on their engagement, as input to lessons ([backlog 19](../../backlog.md)) |
| Practice | Track, over releases, whether the harness converges on reviewed results |

The client does not use it and does not receive it. A replay is an internal measurement.

## Constraints

1. **Data handling decides.** A replay keeps client inputs after the engagement ends, which
   the current data-handling checks do not allow by default: retention and deletion cover every
   copy ([agent-data-handling.md](../../method/agent-data-handling.md), section 4). A replay
   needs the client's written leave to keep the snapshot, for this purpose, for a stated time,
   in a stated store. Without it, a replay runs only on a synthetic or fully sanitized
   engagement.
2. **No client access during a replay.** The replay reads the snapshot only. Its agent mode
   follows the same rule as stages 1 to 5 ([tools/agent/README.md](../../tools/agent/README.md#agent-mode)):
   approvals throughout, though every read is local.
3. **No new questions.** A replayed stage that would ask the owner something records the
   question as "would ask" and goes on as the stage rules say for an unanswered question. The
   number of such questions is itself a result.
4. **The confirmed engagement is not changed.** Its state file, reviews and reports stay as
   they are. The replay keeps its own state, progress logs and outputs in its store.
5. **Generic kit, private runs.** The method and the tools go into the kit. Snapshots, replay
   outputs and their reviews stay in the store the client's leave names, under the client's
   rules, and never enter the kit; the engagement repository keeps only control metadata.

## Success criteria for the first version

- A replay of stage 4 of one confirmed engagement runs on the engagement's own kit version and
  on a new one, under the same conditions, without any client access, from the snapshot alone
  (scope narrowed in [02-prd.md](02-prd.md), D1 and D9; stage 4 of either assessment type,
  observability or SRE, D13).
- The grouping tool places every finding of both sides in exactly one group, and a person
  adjudicates agreement.
- A person reviews the differences in a fraction of the original review time; the time is
  recorded as review hours, as for any review.
- The replay results are printed by `harness-metrics.py` in a section of their own, outside the
  review classes and the target.
- The snapshot's retention is recorded as a decision with the client's leave, and its deletion
  date is in the state file.

## Risks

| Risk | Effect | Mitigation to design |
|---|---|---|
| Matching by evidence and function is ambiguous (one finding split into two, two merged into one) | Labels wrong, review shows noise | Allow one-to-many pairs, and leave a pair the tool cannot decide to the person |
| Replay overfits the kit to one confirmed engagement | Prompts tuned to reproduce one reviewer's result | Use more than one engagement before treating a share as a trend; report per engagement, never pooled across versions |
| The snapshot is incomplete (a capture was not kept) | Replay misses a finding for a reason other than the harness | Snapshot manifest with hashes, checked before the replay starts; a missing input is reported as such |
| Retention outlives its leave | Data kept without a basis | Deletion date in the state file, checked by a tool |
| Model nondeterminism | Two replays of one version differ | Record the model, settings and run count; read differences between versions against differences between runs of one version |

## Open questions

See [open-questions.md](open-questions.md).
