# Replaying stage 4

**What is here:** how to compare two versions of the [agent harness](agent-harness.md)
on the same evidence after a person has confirmed stage 4. **Read it when:** deciding
whether to keep a snapshot with the client's permission, before the evidence is deleted.

Use the [replay tool](../tools/replay.md) from the kit with `--repo DIR` pointing to
the engagement repository. For each type-specific command, pass
`--assessment observability` (the default) or `--assessment sre`. A combined
engagement needs a separate cycle for each type you have permission to replay.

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

Run `retention` to check the record. Keep snapshots, references, outputs and reports
in the approved store outside git. Use temporary workspaces in the approved runner.
Commit only replay control records under `replay/`, including the retention record,
inventory, manifests and run ledgers.

The [delivery build](report.md) protects `replay/`, the recorded store and all stores
and workspaces in the inventory, even for drafts. It checks both committed and working
records. Original deliverables still belong in the package even if a snapshot contains
identical copies. Never copy replay results into a deliverable.

## Before the original stage 4

- [ ] Confirm stage 3 and commit its state, decision, inputs and retention record by
      path. In a combined assessment, do this for both types before either starts.
      Leave stage 4 at `not_started` with no harness, agent, reviews or outputs.
- [ ] Run `tools/agent/prompt.sh --replay DIR 4` for Observability or
      `tools/agent/prompt.sh --assessment sre --replay DIR 4` for SRE. Use the
      engagement root for DIR. Assemble all authorised prompts before either type
      begins. Check success before sending any prompt to a model. Never pipe the
      command into an agent or start a skill first.
- [ ] On refusal stop before any state change, progress log, draft, report, review
      or model call. If work has not begun, finish the separate stage 3 commit and
      retry. If acceptance and drafting already landed together without an eligible
      input, record the limitation in the private decision register. Preserve history
      and outputs. Do not reconstruct a clean commit or claim Replay eligibility.
- [ ] Keep [the checkpoint](../tools/replay.md#checkpoint) private. Use the recorded
      commit for that type as `--input-commit` when the reference is confirmed.

## What to freeze

Choose two commits for the selected type and record a reason for each. Take the
inputs from the last commit before drafting began, including the
confirmed work of stages 1 to 3. Keep the confirmation that closed that same stage 4
as the reference, out of the agent's reach. A finding already supplied at the start
cannot count as a discovery. In a combined engagement, use the stage that produced
the finding to assign it, even when its Model line names both types.

Run `snapshot` with the commits and reasons. For a combined input, if the command
lists findings that history cannot attribute, complete the [input attribution
record](../tools/replay.md#snapshot) and retry. Run `verify` to check the stored
files against the manifest, then `eligibility` to generate the sheet. For a combined
reference, complete the [reference attribution record](../tools/replay.md#eligibility)
alongside the sheet.

Before seeing any run, a person marks each reference finding eligible if the snapshot
supports it, unavailable if it depends on a later read, or uncertain if they cannot
tell. For example, a gap visible only in a query run during stage 4 is unavailable.
Run `prepare` to freeze the sheet for both versions. Each type has its own snapshot, reference,
eligibility sheet, runs and report. Never pool results across types or engagements.

## How to run the comparison

Run the original harness (baseline) and the proposed version (candidate) with the
same snapshot, model settings, workspace layout and review rules. Before each run,
verify the snapshot and check isolation. Give the agent a fresh workspace and context,
with the kit and inputs read-only, no memory of previous runs, no original drafts,
reviews or verdicts, no client code checkout, credentials, client tool servers or git
remotes. Allow network access only to the approved model endpoint. Record what the
agent would ask an owner or check live. Send no questions and perform no live checks.

Start with three runs per version. Repeat these steps for each run.

1. Use `prepare --arm baseline` or `prepare --arm candidate` with `--kit-commit` and
   `--runner`. Keep the assigned run id, for example `candidate-1`.
2. Configure the [site adapter](../tools/replay.md#site-adapter) to isolate the worker.
   Verify network access yourself before using `launch candidate-1 --attest-model-only`
   with the assigned id. The tool checks the workspace and environment before launch.
   It does not test network access.
3. Wait for the watchdog to finish. Use `collect` with the same id for completed,
   blocked and failed runs. A stopped run is discarded.

After collection, run `group` to create the review sheets for completed runs. Edit
only Decision and Sample. Then run `report` to write `stage-4/report.md` for
observability or `sre/stage-4/report.md` for SRE inside the store. Review each value,
median, range and change between versions. Count blocked, failed and stopped runs
separately. Only completed runs contribute to agreement. Without a runnable baseline, label the result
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
review figures and the harness acceptance target. [Harness metrics](../tools/harness-metrics.md#replay)
show replay results separately for each assessment type.

## When permission ends

On withdrawal or expiry, stop all active runs for both types, collect no further
output and start no more processing. Run `tools/replay.py stop` and verify the stop
even if the watchdog has already detected the loss of permission. The command
covers both types and lists discarded workspaces for deletion.

On withdrawal, record the decision in the register and immediately follow the
[withdrawal procedure](../tools/replay.md#withdrawal-and-deletion). Run
`tools/replay.py withdraw D-NN` with the withdrawal decision's ID. The command
records the withdrawal in `replay/inventory.yml` before updating `withdrawn_ref`
in `replay/retention.yml`. Do not edit that field by hand.

Run `purge-check` to list stores and workspaces. Arrange deletion under the agreed
terms, including logs, caches, backups and provider copies. Obtain confirmation for
copies the tool cannot check. Use `purge-check --confirm --attested-by NAME` with
the required attestations to record deletion. The command never deletes files.
The original engagement records follow their own retention terms.
