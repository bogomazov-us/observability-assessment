# Replay: architecture (phase 3)

**Status:** draft. It builds on the decisions proposed in [02-prd.md](02-prd.md) (D1 to D8) and
closes open questions 4, 6 and 8. If the owner changes a decision, the parts below that depend
on it are named in the last section.

## One correction to the requirements first

Stage 4 does not only read committed files. Its method says "run the query, open the code
path" ([stage-4-findings.md](../../tools/agent/stage-4-findings.md), method step 3), and its
boundaries allow read-only queries on the client's estate. A replay without the code or the
estate can therefore measure only part of stage 4:

- **What it measures:** drafting findings from the evidence stages 1 to 3 recorded (their `E-`
  catalogs, the scan report, the exports): which candidates are seen, how they are bounded,
  which severity, which dimension.
- **What it does not measure:** new evidence-gathering at stage 4. A replayed stage 4 that
  needs a query or a code line nobody recorded writes it down as a **would check** (claim, the
  query or path it would read, why) and does not draft the finding from it.

"Would check" is counted beside "would ask" (D6). A version that needs more checks is not worse
by itself, but a large count says the replay could not see what that version would have found.
02-prd.md is updated: FR8 covers both, and the stage table says stage 4 is replayed from
recorded evidence.

## Components

```
tools/replay.py           snapshot · verify · prepare · collect · compare · expiry
templates/replay-instructions.md   the instructions file of a replay workspace
method/agent-replay.md    when to replay, what it measures, the data-handling conditions
tools/harness-metrics.py  reads replay state files as class replay (FR13)
templates/sow.md          optional retention clause (FR15)
```

One tool with subcommands, like `stagegate.py`, so the snapshot rules, the manifest format and
the replay state are read by one piece of code. Standard library and PyYAML only (NFR1).

## Where things live

Everything a replay writes stays in the engagement's own repository (constraint 5 of the
brief), under one folder:

```
replay/
  snapshot/
    stage-4/  stage-5/  stage-6/     the inputs of each stage, as they were (FR1)
    manifest.yml                     paths, SHA-256, source commit per stage, retention (FR1, FR3)
  0.24.0/                            one folder per kit version replayed
    run-1/  run-2/  run-3/           the replay's outputs, its own state file, progress logs
    compare.md                       the comparison, per stage, with the spread across runs
    review.md                        the person's review of the differences (FR12)
```

**Open question 6 (store and integrity).** The snapshot is stored in the engagement repository,
under the same access and the same retention leave as the engagement itself; it is not copied
to another store. Integrity is the manifest: each file's SHA-256, the source commit it was read
at, and the manifest committed with the snapshot. `verify` recomputes the hashes and checks
that each file still matches its source commit (`git show COMMIT:PATH`). A signed commit is
allowed but not required: the repository's own access rules are the control the leave names.

## The stage's start commit

D4 gives each replayed stage the inputs as they stood **when the original stage started**. The
state file has no commit field, so the tool finds it in git: the first commit of the state file
in which `stages[N].status` is no longer `not_started`. Two cases need a rule:

| Case | Rule |
|---|---|
| The stage was re-opened after a confirmation (a new decision) | The start commit of the run that was finally confirmed: the last move from `returned` or `confirmed` back to `draft` |
| The state file was not in git when the stage started (history imported later) | `snapshot` refuses; the person names the commit with `--start N=COMMIT`, and the manifest records it as given by hand |

The snapshot of stage N copies, at that commit, the files the stage's input table names
(stage 4: `spec/observability-spec.yml`, `stage-3-gap.md`, `scan.md`, `exports/`, the
`findings/` people already wrote, the facts ledger; stage 5 and 6 per their tables), plus the
decision register and `owner-questions.md`. It also writes the state file as it was at that
commit, so the replay knows which questions were open.

The confirmed outputs the comparison reads (stage 4: `findings/` with verdicts; stage 5:
`maturity.yml`; stage 6: the report's recommendation section and roadmap) are read at the
**confirmation commit** of the stage, the first commit where it is `confirmed`, and recorded in
the manifest too. Later edits to them (a verdict changed after the gate) are not the result the
reviewer accepted at the gate and are not compared.

## The replay workspace (open question 8)

**Decision: the stage prompts and rule files are used unchanged; a replay is a separate
workspace with its own instructions file.** Changing the prompt for a replay would measure a
different harness (open question 8's reason), and the assembled prompt is near its word budget.

`replay.py prepare 0.24.0 4 --run 1` builds a temporary directory outside the engagement
repository:

```
workspace/
  (stage 4's inputs, laid out at the paths the stage prompt names)
  kit/                 the kit at the version being replayed
  CLAUDE.md            from templates/replay-instructions.md
  engagement-state.yml the state at the start commit, replay: true, the stage set to draft
```

The layout matches an engagement repository, so the unchanged prompt resolves its paths. The
workspace holds nothing the original stage could not see: no later answers, no later stages,
no confirmed result of this stage. That is the isolation D3 and D4 ask for, enforced by what is
present rather than by an instruction.

The instructions file adds only what a replay needs:

- this is a replay for measuring a kit version; the workspace is the only input; no client
  system is reachable and none is to be tried;
- owner questions are written to `owner-questions.md` as the rule says, and nobody will answer:
  go on as the rules say for an unanswered question (the "would ask" of D6);
- a check that needs the code or the estate is written to `stage-N-notes.md` under "Would
  check", and nothing is drafted from it;
- the agent mode is approvals throughout (FR7).

`collect` copies the workspace's outputs into `replay/VERSION/run-N/`, with the replay's state
file (`replay: true`, `harness`, `agent`, the source start commit) and its progress log, and
leaves the confirmed files untouched (FR5, FR6). New `Q-` ids written in the workspace are
renumbered nowhere: they live only in the run folder, and the comparison counts them.

**Chained mode** (D3 option): `prepare --chain` builds stage 5's workspace from the snapshot
with stage 4's inputs replaced by `run-N` of stage 4. The comparison labels the report
"chained" and never pools it with isolated runs.

## Pairing and labels (open question 4)

The comparison works on stage 4 findings; stages 5 and 6 have simpler units (FR10).

**What a finding is about.** Read from the finding file: the function ids it cites (`J1.1` and
the like, from the spec), the `E-` ids under *What we see*, its dimension and model (*What
follows*, **Model:**), and its severity.

**Pairing.** For each replayed finding R and confirmed finding C:

1. Candidate pair when they share a function id, or, if either cites none, when their `E-` sets
   overlap (Jaccard of the two sets) at 0.5 or more.
2. Among candidates, the score is the `E-` overlap; ties broken by same dimension, then same
   severity.
3. One-to-one pairs are made greedily from the highest score. A confirmed finding left with
   two or more replayed candidates whose `E-` sets together cover it (each 0.3 or more) is a
   **split**; the reverse is a **merge**. Split and merge are labelled as such, one count per
   confirmed finding.
4. A pair with a score between 0.2 and 0.5 and no shared function is **undecided**: left to the
   person, never counted matched.

**Labels.** Every finding on each side gets exactly one:

| Label | When |
|---|---|
| matched | Paired, same severity, same dimension, and the replayed `E-` set covers the confirmed one |
| changed: severity | Paired, severity differs |
| changed: dimension | Paired, dimension or model differs |
| changed: scope | Paired, the replayed `E-` set misses ids the confirmed one cites, or adds ids from another function |
| split / merge | As in step 3 |
| new | A replayed finding with no pair |
| missing | A confirmed finding with no pair |
| undecided | As in step 4 |

Several "changed" reasons can hold at once; they are listed together and counted once. A
change in conclusion (the *What we see* or *Why it matters* text) is not read by the tool: the
person reads every changed and matched pair's text in the review only if the count is small
enough (NFR4); otherwise a sample, recorded as such.

Confirmed findings with verdict **refuted** are compared as well: a replay that drafts a
refuted finding again is labelled matched-refuted, and that is a regression signal, not a
match. The share matched counts only confirmed findings with a verdict other than refuted.

**Stage 5:** per dimension, the level (and provisional mark) of `maturity.yml`: same, up, down.
**Stage 6:** recommendation cards paired by the set of findings they rest on, labelled as
stage 4 with "changed: findings" when the set differs.

## Runs and spread (D5)

`compare` reads all runs of one version and prints, per stage: each label's count per run,
the share matched per run, and the range across runs. A difference between two versions is
reported only together with each version's range; when the ranges overlap, the report says the
difference is within run-to-run variation. Nothing is pooled across engagements (D7).

## Data handling and expiry (D8, FR2, FR3)

- `snapshot` refuses unless the decision register has a decision whose text names replay
  retention, given with `--retention D-NN`, and the state file has `replay.delete_by`
  (a date). Both go into the manifest.
- `expiry` (and `verify`, before every `prepare`) fails when today is past `delete_by`.
  Deleting a snapshot is the lead's act, recorded as a decision; the tool never deletes.
- The run folders and comparisons fall under the same retention: they contain client text.

## Measures (FR13)

`harness-metrics.py` reads a replay state file (`replay: true`) as class `replay`. It prints
the comparison's share matched per stage with its run range, the "would ask" and "would check"
counts, and the review hours of the replay's review, beside the other classes, never pooled
with them and never read against the target. A replay state file given to the comparison of
harness versions is listed apart.

## Tests (NFR3)

A fictional engagement in `tools/tests/fixtures/replay/`: a git repository built by the test
script, with stages 1 to 6 confirmed over a dozen commits, a decision register with a retention
decision, and findings that exercise every label. The agent's run is a stub: the test writes
the replay outputs into the workspace by hand, then runs `collect` and `compare`. Cases: every
label at least once, start commit after a re-opened stage, refusal without retention, refusal
past the deletion date, a changed snapshot file, chained mode kept apart, `harness-metrics.py`
printing class `replay` and leaving the other classes unchanged.

## If a decision changes

| Decision | What moves |
|---|---|
| D1 (stages 4 to 6) | Replaying stages 1 to 3 needs a code snapshot and recorded live results in the workspace; the components stay, the snapshot contents grow |
| D2 (no code) | With a code snapshot, "would check" shrinks to live queries only; retention covers the code too |
| D3 (isolated) | Chained by default only flips the default of `prepare` |
| D4 (register at start) | Another anchor is one function in `snapshot` |
| D5 (three runs) | A number in `compare` |
| D6 (would ask) | Unchanged by design |
| D7 (granularity) | Report layout only |
| D8 (leave) | The refusal rule in `snapshot` and the SOW clause |
