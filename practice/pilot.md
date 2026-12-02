# Pilot — the first assessment led by someone else

The kit is meant to let a new lead run an assessment under review once, and then alone. The
pilot tests that claim on a real, bounded engagement and turns every gap it finds into kit
work. Run it once per new lead until a pilot ends without a blocking gap.

## Shape

| | |
|---|---|
| Format | Focused assessment, inside its limits ([offerings.md](../offerings.md)), when the lead's first engagement allows it; when it is sold as full, the pilot runs on the full format with the same logs and review points |
| Lead | The pilot lead: accountable to the client, writes the report |
| Reviewer | The kit's author or a lead who has run one alone; reviews in rounds with [review.md](../templates/review.md), does not take over |
| Engineer | As in the format; may be the reviewer's usual engineer |
| Estimate | From [estimation.md](../method/estimation.md), with the "new lead" contingency |

## Before day one

1. The pilot lead reads, in order: [getting-started.md](../method/getting-started.md), the
   [worked example](../example/worked-example.md), [lessons.md](../method/lessons.md).
2. Agree with the reviewer the review points: findings preview, draft report, final report, in
   the weeks of the [calendar](../method/getting-started.md#3-calendar). Nothing else is
   reviewed unless the pilot lead asks.
3. Open the two logs below in the engagement repository.

## Help log

Every time the pilot lead asks the reviewer anything, or stops because the kit did not say what
to do, one row. A question answered from the kit without help is not logged.

| # | Date | Step (playbook #) | Question or stop | Answered by | What the kit lacked | Kit action |
|---|---|---|---|---|---|---|
| H1 | YYYY-MM-DD | [5 Score maturity] | [how to score a dimension where only one of three functions has evidence] | reviewer, in chat | [rule existed but no example] | [backlog item / edit to file] |

*What the kit lacked*, one of: missing (the kit is silent), unclear (it says it but it was not
understood), wrong (following it gave a bad result), template (a template did not fit the
situation). *Kit action* is filled by the reviewer within a week.

## Actuals log

Days per role and phase, recorded weekly, next to the estimate. This is what calibrates the
estimation model.

| Phase | Role | Estimated days | Actual days | Why the difference |
|---|---|--:|--:|---|
| [Inventory] | [Obs. engineer] | [3] | [4.5] | [tenant export needed a second access request] |

With the agent route, the stage-level hours are recorded too, as each round happens: the
reviewer's hours in the review's block of the engagement state file, the lead's rework hours with
the stage's confirmation ([engagement-state.yml](../templates/engagement-state.yml)). They measure
the harness; this log calibrates the estimate. Keep both; neither replaces the other.

## Review results

Keep each round record. At the end, count: rounds per deliverable, blocking items per round,
blocking items by checklist section. A section that collects blocking items in every pilot is a
gap in the method, not in the lead.

## On the agent route: before stage 1

When the pilot runs the [agent stages](../tools/agent/README.md), it is also a measurement of
the harness. Its result is a [harness pilot report](../templates/harness-pilot-report.md). These
are settled before stage 1, because none of them can be rebuilt afterwards:

- [ ] Hours are recorded as the work happens: `review_hours` on each review block when it is
      appended, `rework_hours` with each confirmation
      ([engagement-state.yml](../templates/engagement-state.yml)). Who writes them is named.
- [ ] Every stage 4 review round fills its "Finding outcomes" table, and every round its
      "Re-checks" table ([review.md](../templates/review.md)); how re-checks are selected is
      written down first.
- [ ] The kit version, the agent tool and the model are recorded per stage (`harness` and
      `agent`, set by the agent with `draft`), and a change is recorded when it happens.
- [ ] The reviewer is named, and whether they drafted or saw the findings before reviewing them.
      `scope.lead` names the lead, and each review records `prepared`: otherwise the target
      cannot be read on this engagement. A stage 4 reviewer who is not the lead and works
      without an assistant is recommended, and gives the strongest reading; with one person,
      the lead reviews without an assistant where the time allows.
- [ ] Whether the [second reading](../tools/agent/review-findings.md) runs is decided now, not
      after the drafts look weak.
- [ ] The client's data stays in the engagement repository; the report there names the client,
      the summary for the kit does not.
- [ ] `tools/harness-metrics.py` runs clean on the state file after stage 1, so a broken record
      is found while it can still be fixed.

## Done when

The pilot ends with the client's report accepted, and four answers written down:

1. **Could the pilot lead run the next one alone?** Yes / yes with review of the report only /
   not yet, and why.
2. **Help log:** number of rows by kind; every row has a kit action, done or in the backlog.
3. **Actuals vs estimate** per role; the estimation model updated if a role differs by more
   than 20 %.
4. **Kit release** with the changes the pilot produced, and its version noted in the pilot's
   record.

On the agent route, a fifth: the [harness pilot report](../templates/harness-pilot-report.md)
with the owner's decision on what the next engagement relies on.

## What the pilot is not

Not a training course (the pilot lead learns by doing, the reviewer does not lecture), and not
a way to staff an engagement with the reviewer's time: if the reviewer is writing the report,
the pilot has failed and the help log says where.
