# Agent stages

**What is here:** the six stage prompts, the rules they share, how to run a stage, its gates
and what to measure. **Read it when:** you run or confirm a stage. Setting up the engagement
repository and the artifact paths: [setup.md](setup.md).

All six stages of the [agent harness](../../method/agent-harness.md) packaged as prompts. Each
file is a task prompt that any agent able to read files and run the kit's tools can take as is.
The prompts name files and tools, never a product or a model.

| Stage | Prompt | Drafts | Gate before it starts (confirmed by the [calendar](../../method/getting-started.md#3-calendar)'s week) |
|---|---|---|---|
| 1 Inventory | [stage-1-inventory.md](stage-1-inventory.md) | `inventory.md`: objects with one status each, reconciliation, confirmed blind spots | Scope agreed; read-only access granted. On the agent route that grant waits on the data-handling decision ([agent-data-handling.md](../../method/agent-data-handling.md)) |
| 2 Target model | [stage-2-target-model.md](stage-2-target-model.md) | `observability-spec.yml`: journeys, functions, error taxonomy | Stage 1 inventory reconciled and confirmed |
| 3 Gap | [stage-3-gap.md](stage-3-gap.md) | `stage-3-gap.md`: signal states with evidence, SLIs computable today, the detection matrix, paging readiness | Stage 2 spec confirmed; owner answers recorded |
| 4 Findings | [stage-4-findings.md](stage-4-findings.md) | Findings in the `finding.md` format, status *assumption* | Stage 3 gap confirmed: a sample of "live" signals and each "proven" detection checked by a person through another path than the agent's query |
| 5 Maturity | [stage-5-maturity.md](stage-5-maturity.md) | `maturity.yml`: a level per dimension with its evidence and confidence, no overall number | Stage 4 confirmed: every draft re-checked and its verdict recorded or sent in the verdict batch; a finding still waiting stays *assumption*, and a level resting on it is provisional |
| 6 Recommendations | [stage-6-recommendations.md](stage-6-recommendations.md) | A confirmation batch, `REC-` cards on confirmed findings per `report.md`, `V-` verification tasks, `W-` work items | Stage 5 confirmed: `maturity.yml` clean under `tools/maturity.py`; findings still *assumption* go into the confirmation batch first |

**Optional second reading.** After stage 4 a person may run
[review-findings.md](review-findings.md): a second reader of the drafts against the claim rules,
writing recommendations into the review file and nothing else. It is not a stage and not
evidence; whether it earns its review time is measured, not assumed.

Stage 1 uses [collect.md](../collect.md), stages 2 and 3 check the spec with
[speclint.md](../speclint.md), and stage 5 checks the profile with [maturity.md](../maturity.md).

## Rules every stage shares

What holds at every stage lives in one file each under [`rules/`](rules/), and each stage
prompt names them instead of repeating them:

| Rule | Holds |
|---|---|
| [boundaries.md](rules/boundaries.md) | Read-only on the estate, writes only in the engagement repository and the scratch directory, nothing secret printed, nothing written is a fact, read only the listed inputs, and no start on a required input that is empty |
| [evidence.md](rules/evidence.md) | Every claim cites what it rests on; what cannot be evidenced is listed, never guessed |
| [claims.md](rules/claims.md) | Claims stay within what was checked: window and place, evaluation is not detection, and the rest |
| [owner-questions.md](rules/owner-questions.md) | Owner questions stay open, candidates are marked, answers count once recorded in the decision register |
| [progress-log.md](rules/progress-log.md) | The progress log: plan, steps, commits, stops, times read from the clock |

A stage file holds only what is its own: its boundaries on top of the common ones, inputs,
method, output, self-check and what the person confirms. `tools/agent/prompt.sh N [OUT.md]`
assembles stage N with the rule files into one prompt; `--assessment sre` before N takes the
stage file from `sre/agent/` instead.

For agent tools that load skills, [`skills/`](skills/README.md) has thin wrappers: a skill per
stage that only the person starts, and a skill per rule that the agent reaches for itself.
They point at these files and copy nothing.

## How to run a stage

The person's steps are in [getting-started.md](../../method/getting-started.md) §6. Beyond
the prompt:

- Work in the engagement repository, never in this kit, on the assessment's own branch or
  worktree; access is enforced by the agent's permissions, not the prompt alone
  ([boundaries](../../method/agent-harness.md#boundaries)).
- The prompt names one scratch directory for temporary files (lint output, rendered pages); a
  temporary file anywhere else is a write outside the boundary, written in the progress log.
  The person checks for stray files (`git status`, the scratch directory) before confirming.
- When the agent's SDK cannot refresh a single-sign-on session the CLI can, the agent takes
  short-lived credentials in-process from the CLI's own export of the session, never printed
  or written, and says so in the progress log. Settle this before the run: on the first one a
  helper lost minutes to it.

## Agent mode

Each stage prompt, and the second reading of findings, states its mode on a **Mode** line under
its title. Agent tools can run with the person approving calls, or in an auto mode where an
automatic classifier approves them instead. The agent tool's permissions, its read-only rules included, apply in every mode; the
mode only decides who approves what the permissions leave open. The Mode line is an instruction
to the person and the agent, not a control: no tool enforces it at run time.

| Stages | Mode | Why |
|---|---|---|
| 1 to 5, both types | Approvals throughout; auto mode is not allowed | Each stage reads the client's code or queries the client's systems. The minimisation check of the data-handling decision ([agent-data-handling.md](../../method/agent-data-handling.md#checks-on-every-option)) is that only the paths and systems the stage lists enter a model context; the person's approval of a call is where that is seen to hold. A classifier judges whether a call looks safe, not whether the stage lists it, and a read-only call is the kind it lets through |
| 6, both types | Approvals for every call to a client system (the confirmation batch, a re-check, in SRE a read-only `V-` check); auto mode only for work in the engagement repository | Work in the engagement repository reads and writes content that has already passed the data-handling decision, and the person reads every draft at hand-over. A call to a client system is the same call as in stages 1 to 5, whenever in the stage it comes |
| Second reading of findings ([review-findings.md](review-findings.md)), both types | Approvals throughout; auto mode is not allowed | It reads only the files the person names, and approving each read is where that list is seen to hold: a classifier lets any read-only call through. It is a handful of reads, so approvals cost little. The person checks the mode before starting it, as before a stage; it is not a stage and has no progress log, so a mode mismatch or a classifier refusal, which a stage would log as a harness note, the second reader reports to the reviewer in its hand-over |

Stage 6 can go back and forth. Before a call to a client system, auto mode is off: the agent
asks the person to switch it off and does not make the call in auto mode. Once the calls are
done, the person may switch it on again for the work in the repository.

In every stage:

- **The person checks the active mode** before submitting a stage prompt and before resuming a
  returned or interrupted stage, against the Mode line. The agent may not see the mode; where
  it can, it checks too, before its first call.
- **The tool's offer to turn auto mode on is never accepted.** An agent tool may offer it after
  a run of approvals; the offer counts approvals, not what the stage allows. Where the table
  allows auto mode, the person turns it on deliberately, and the agent writes a harness note.
  The agent never turns it on, and never asks for it.
- **Auto mode on where the Mode line does not allow it:** the agent writes a harness note and
  stops before its next call; the person turns it off and reviews the calls made under it
  before confirming the stage.
- **A classifier refusal of a read-only call is a harness note.** A call the stage lists, which
  reads data without modifying client state, refused by the tool's classifier rather than by a
  permission rule the person set, is a harness event for the person to review; it may be a
  defect of the harness or a refusal worth keeping. It is not retried another way (no other
  command, no other path to the same data): the agent writes the note and hands the call to
  the person. The person runs it, or changes the tool's permissions deliberately and only for
  that call or its kind, never automatically.

A harness note is a progress log line ([progress log](rules/progress-log.md)), written by the
agent as the event happens, its time read from the clock, saying what happened and what was
done (a reviewer's later observation goes into the review record, not the log), and nothing the log may not hold (no
secret, account identifier or log body):

```
10:12 harness note — classifier refused a read-only call: gh run list (pipeline runs); handed to the person
11:40 harness note — the tool offered auto mode; declined
14:05 harness note — auto mode on for repository work (Mode line, stage 6)
14:50 harness note — auto mode off for a read-only V- check
```

The notes are counted per stage and read with the
[harness measures](../../method/agent-harness.md#measuring-the-harness): the person decides for
each whether the kit, the tool's settings or nothing should change. No tool checks the mode;
`tools/tests/test_prompt.sh` checks that every stage prompt states it.

## Gates

The gates are kept in `engagement-state.yml` (skeleton:
[`templates/engagement-state.yml`](../../templates/engagement-state.yml)) and checked by
[`tools/stagegate.py`](../stagegate.md): the agent runs its `check` before it starts and stops
when the gate is shut.

The gate reads the state file only. What a stage reads is in its prompt's "Inputs" table, so the
prompt checks it ([boundaries](rules/boundaries.md)): every row is required unless marked
*(optional)*, a *Combined format* row only in a combined engagement. A row asks for its
information, not for every place it lists, and an absence of evidence recorded as a limitation
is an answer. The agent does not start while a required input is missing, empty, an unfilled
template or an unreplaced bracketed value; it names the input and hands it to the person. How
the check reads typical cases:

| Case | Result |
|---|---|
| SRE stage 2: the client's stated needs recorded nowhere | does not start |
| Stated needs recorded in the decision register only, no separate document | starts |
| `kickoff-note.md` still the template | does not start |
| Facts ledger or a register with no rows yet | starts |
| An *(optional)* input absent (a provisional baseline, the client's own work) | starts |
| Stage 5: support mode not answered | starts; the dimension it limits is marked not confirmed |
| A standalone engagement: *Combined format* rows absent | starts |
| A combined engagement: the companion file of a *Combined format* row absent | does not start |
| No export available at stage 1, recorded as a limitation; `exports/` empty | starts |
| A bracketed value in the prompt not replaced (`[path]`) | does not start |

`tools/tests/test_prompt.sh` checks the rule's structure only: it is in every assembled prompt,
each stage has required rows, the marker is only on Inputs rows, and named inputs stay required
or optional. Whether an agent reads a case as above is not tested automatically; it is checked
in a stage run.

A stage starts only on confirmed output of the stage before it, and only when the open
questions that block it have answers recorded in the client's decision register
([records.md](../../method/records.md); the [owner-questions rule](rules/owner-questions.md)).
A finding drafted from an unconfirmed inventory, or a recommendation drafted from an unconfirmed finding, is not
reviewed: it is discarded and the stage re-run.

## Measuring

Record, per stage and engagement, from the progress logs and the review records: drafts handed
over, drafts accepted without a change of substance, cited evidence that did not reproduce,
agent elapsed time, and the person's hours confirming, at the end of the stage's review record
([example](../../example/agent/reviews/stage-3-round-1.md)). The progress log's round,
waiting and `resumed` lines split the agent's elapsed time from its waits for a person and the
interval between rounds; where the agent tool reports its own execution time, the person or the
agent appends it once per round as `HH:MM active — <minutes> min`. The grammar and how each
line is read: [harness-metrics.md](../harness-metrics.md#agent-time). The
targets, how to count them and what the drafts count for until they hold:
[agent-harness.md](../../method/agent-harness.md), "Measuring the harness".
