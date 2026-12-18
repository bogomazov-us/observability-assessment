# Replaying stage 4

**What is here:** how to compare two versions of the [agent harness](agent-harness.md)
on the same evidence after a person has confirmed stage 4. **Read it when:** deciding
whether to keep a snapshot with the client's permission, before the evidence is deleted.

**Available now.** The [replay tool](../tools/replay.md) checks retention, takes and
verifies a snapshot, records the reference and checks eligibility. It also records
withdrawal and helps check deletion. The isolated runs, automatic stopping, comparison
and reporting described below are planned. The checks alone cannot run a comparison.

## Before keeping a copy

Permission to run the assessment does not cover replay. Apply the
[data handling checks](agent-data-handling.md) again for this purpose. Get the client's
written agreement to [section 12 of the statement of work](../templates/sow.md) or its
equivalent, including who may run a replay and how every copy will be deleted. Record
the decision in the engagement register before taking a snapshot. The lead checks that
the record matches the agreement. A tool can check the fields and dates only against
what was recorded.

Keep one [retention record](../schemas/replay-retention.schema.yml) in
`replay/retention.yml` for the engagement.

| Field | What to enter |
|---|---|
| `decision_ref` | The id of exactly one decision granting permission in the register. |
| `store` | The absolute path of the approved store. Neither the store nor the engagement repository may contain the other. |
| `environment`, `model_provider` | The approved processing environment and the provider approved for that environment. |
| `responsible` | The person responsible for the retained data. |
| `data_categories` | A non-empty list covering the actual inputs, reference, run outputs and logs. |
| `delete_by` | The last permitted day of processing, inclusive, in UTC (YYYY-MM-DD). |
| `withdrawn_ref` | Initially `null`. On withdrawal, the id of the later decision withdrawing permission. |
| `assessments` | List `observability`, `sre` or both, each once. Omission covers observability alone. |
| `cross_type_context` | Set to `true` for explicit permission to use the other type's shared context. Defaults to `false`. |

In a combined assessment, even a single replay uses the other type's findings as
context and reads its state metadata to establish which stage produced a finding.
Check that the categories cover both. Permission for both types covers this use.
With permission for one type only, require explicit consent to shared context.
That consent alone never permits a run of the other type.

Keep replay copies in the approved store, outside git. Only control records such as
the manifest, retention record and deletion inventory belong in the engagement
repository. Exclude replay material from client deliveries.

## What to freeze

For each type separately, use its state file and record two commits and the reason
for each. Take the inputs from the last commit before drafting began, including the
confirmed work of stages 1 to 3. Keep the confirmation that closed that same stage 4
as the reference, out of the agent's reach. A finding already supplied at the start
cannot count as a discovery. In a combined engagement, use the stage that produced
the finding to assign it, even when its Model line names both types.

Before seeing any run, a person marks each reference finding eligible if the snapshot
supports it, unavailable if it depends on a later read, or uncertain if they cannot
tell. For example, a gap visible only in a query run during stage 4 is unavailable.
Freeze that sheet for both versions. Each type has its own snapshot, reference,
eligibility sheet, runs and report. Never pool results across types or engagements.

## How the planned comparison works

Run the original harness (baseline) and the proposed version (candidate) with the
same snapshot, model settings, workspace layout and review rules. Before each run,
verify the snapshot and check isolation. Give the agent a fresh workspace and context,
with the kit and inputs read-only, no memory of previous runs, no original drafts,
reviews or verdicts, no client code checkout, credentials, client tool servers or git
remotes. Allow network access only to the approved model endpoint. Record what the
agent would ask an owner or check live. Send no questions and perform no live checks.

Start with three runs per version. Show each value, median and range and the change
between versions. Count blocked, failed and stopped runs separately. Only completed
runs contribute to agreement. Without a runnable baseline, label the result
"historical agreement under restricted evidence". No difference can then be
attributed to the harness version.

A person reviews each reference finding alongside its possible matches, including
splits and merges. **Agreement** is the share of eligible confirmed or resolved
reference findings judged equivalent, excluding supplied findings from both counts.
Report "not measured" for an empty denominator. For a sample, give its size, the
share within it and the lower bound across all eligible findings. Show unavailable,
uncertain, disputed and inconclusive findings apart. Check repeated refuted claims
and support for new findings separately.

Agreement measures how much of the reference can be reproduced with frozen evidence.
It cannot tell whether the reference was complete, whether a new finding is correct
or whether a client would accept a draft. Keep it separate from the engagement's
review figures and the harness acceptance target.

## When permission ends

On withdrawal or expiry, stop all active runs for both types, collect no further
output and start no more processing. The responsible person must arrange the stop
even where there is no automatic stop.

On withdrawal, record the decision in the register and immediately follow the
[withdrawal procedure](../tools/replay.md#withdrawal-and-deletion). Run
`tools/replay.py withdraw D-NN` with the withdrawal decision's ID. The command
records the withdrawal in `replay/inventory.yml` before updating `withdrawn_ref`
in `replay/retention.yml`. Do not edit that field by hand.

Use the deletion inventory to account for the store, every workspace, logs, caches,
backups and provider copies. Delete under the agreed terms, check the locations
the tool can see and obtain confirmation for the others. Record who confirmed
deletion and when. The original engagement records follow their own retention terms.
