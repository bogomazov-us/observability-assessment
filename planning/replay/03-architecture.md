# Replay: architecture (phase 3)

**Status:** revision 2, on the decisions confirmed in [02-prd.md](02-prd.md) (D1 to D12).
It proposes answers to open questions 4, 6 and 8; they are proposals until the decisions are
confirmed. The last section says what moves if a decision changes.

## Shape of a replay

```
 engagement repository            approved store (client data)            isolated runner
 ---------------------            ----------------------------            ---------------
 replay/retention.yml   ─┐        stage-4/snapshot/   ──(read-only)──▶   workspace per run
 replay/manifest.yml     ├─refs─▶ stage-4/reference/  (never mounted)     kit at arm's commit
 replay/runs.yml        ─┘        stage-4/eligibility.yml                 model endpoint only
                                  stage-4/runs/RUN-ID/ ◀──(collect)──     outputs, transcript
                                  stage-4/groups/, review/, report.md
```

Three places, three rules: the engagement repository keeps control metadata only; the approved
store keeps everything that carries client text; the runner sees the snapshot and the kit and
nothing else.

## Components

```
tools/replay.py   retention · snapshot · verify · eligibility · prepare · preflight
                  collect · group · report · withdraw · stop · purge-check
templates/replay-instructions.md   the instructions file of a replay workspace
method/agent-replay.md             when to replay, what it measures, the conditions
tools/harness-metrics.py           a separate replay section (FR16)
tools/package.sh                   refuses replay paths (FR17)
templates/sow.md                   optional retention clause (FR18)
```

One tool with subcommands, like `stagegate.py`. Standard library and PyYAML; no network
(NFR1). Every subcommand that reads or writes the store first runs the retention check below.

## Retention and storage (FR1 to FR3; open question 6)

**`replay/retention.yml`**, in the engagement repository:

```yaml
decision_ref: D-41            # resolves to exactly one register decision (register rules of the gate)
store: "/Volumes/client-replay/engagement-x"   # the approved store, as the leave names it
environment: "isolated runner, no client credentials"   # as the leave names it
model_provider: "the provider the leave names"
responsible: "Name"
data_categories: [evidence exports, scan report, findings, transcripts]
delete_by: 2027-06-30         # inclusive, UTC
withdrawn_ref: null           # a later decision that withdraws the leave
```

The retention check, run first by every subcommand that processes client data (`snapshot`,
`verify`, `eligibility`, `prepare`, `preflight`, `collect`, `group`, `report`): the record exists,
every field is filled, `decision_ref` resolves to one decision, `withdrawn_ref` is null, today
(UTC) is not after `delete_by`, and the store path is the one recorded. A failure stops the
command; there is no override flag. Whether the fields reflect the client's real permission is
the person's responsibility; the tool does not read the decision's wording.

`stop` and `purge-check` are exempt: deletion must stay possible precisely when processing is
not. On expiry or withdrawal, `stop` ends every run whose status is `running` (the runner's
process is ended and the run's outcome set to `stopped`); its workspace is not collected but
listed for deletion.

Stopping does not wait for someone to run another command: the runner's own lifecycle reads the
retention record when a run starts and at every round of the progress log, and a watchdog in the
runner ends the run at the end of `delete_by` (UTC). A withdrawal is recorded with `withdraw
D-NN`, which writes `withdrawn_ref` and calls `stop` at once.

**What goes where.** The store holds the snapshot, the reference, the eligibility sheet, every
run (outputs, the agent's transcript and caches, the run's state), the groups, the reviews and
the report. The engagement repository holds `retention.yml`, `manifest.yml` (paths, artifact
classes, SHA-256, source commits; no file content) and `runs.yml` (the run ledger). Nothing from
the store is committed, unless the leave names git history and its purge, which the record then
says. That exception is deferred: the first version supports an external store only, and the
retention check refuses a store that overlaps the engagement repository either way.

**Deletion.** `purge-check` lists everything under this record: the store, every workspace
`runs.yml` registers, and what the tool cannot see itself (backups of the store, copies the model
provider retains under its own terms, as the leave names them). After the person deletes, it
checks the store and the workspaces, records the person's attestation for the rest, and writes
the date into `runs.yml`. The
engagement repository's own copies of client data (its exports, findings) are under the
engagement's retention, not this one; the replay adds no copy to git.

## Snapshot and reference (FR4 to FR7)

`replay.py snapshot --input-commit A --reference-commit B --reason-input "…" --reason-reference "…"`
reads the engagement repository at the two commits the person names (D4). It first checks that
they belong to one run of the stage: the input commit is on the first-parent history of the reference commit
(ancestry alone is not enough); at the input commit stages 1 to 3 are confirmed and stage 4 is
not; at the reference commit stage 4 is confirmed, and no commit on the first-parent path between
them confirms it earlier. A merge on that path whose side branch changes stage 4's state is
refused as ambiguous. A failed check stops the snapshot;
the reasons are recorded beside the checks, not instead of them. Then:

| Artifact class | From | Where it goes | Agent sees it |
|---|---|---|---|
| Confirmed outputs of stages 1 to 3 (spec, gap notes, scan report, exports, inventory) | input commit | snapshot | yes |
| Facts ledger, decision register, owner questions, the state file | input commit | snapshot | yes |
| Findings a person wrote before stage 4 started | input commit | snapshot, marked `supplied` | yes |
| Stage 4 drafts, notes, reviews, progress logs | — | nowhere | no |
| Stage 4 findings with verdicts | reference commit | reference | no |

Every file is checked against the input commit's tree: a stage 4 output present at the input
commit (the boundary was named too late) stops the snapshot and names the file. The manifest
records both commits and both reasons.

`verify` recomputes each hash from the store and compares the file list with the manifest: a
missing, changed or extra file stops the run. It does not need the original repository.

`eligibility` writes a sheet listing every reference finding; the person fills it: eligible,
unavailable or uncertain (D10), with a reason for each not eligible. `prepare` refuses until the
sheet covers every reference finding exactly once and names no other id; the first `prepare`
freezes the sheet's hash in the manifest. Both arms run under that hash, and `group` refuses if
the sheet has changed since: eligibility cannot be adjusted after seeing results. Supplied findings are listed apart: reproducing one is reported, never counted as a
discovery.

## The runner and the workspace (FR8 to FR11, D12; open question 8)

**Prompts unchanged.** Each arm uses the stage 4 prompt and rule files of its own kit commit, as
`prompt.sh 4` assembles them. Nothing replay-specific goes into a prompt; the replay's own rules
live in the workspace's instructions file.

`prepare --arm baseline|candidate --kit-commit C` creates a workspace in the runner:

```
workspace/
  (snapshot files at the engagement's own paths: assessment/, registers at the root;
   read-only)
  owner-questions.md      working copy, writable: the stage appends to it
  engagement-state.yml    working copy, writable: the state at the input commit,
                          replay: {arm, run}, stage 4 in draft
  findings/               working copy, writable: the supplied findings, if any
  kit/                    the kit at commit C, read-only
  CLAUDE.md               from templates/replay-instructions.md
  .git/                   a local repository with no remote, for the workflow's own commits
```

The canonical snapshot in the store is never written. The files the workflow must change are
copied in as working copies, each verified against the manifest when it is created; everything
else is read-only. The state file is verified against the manifest before it is transformed;
afterwards `preflight` checks that it differs from the snapshot only in the permitted changes
(the `replay` block and stage 4's status), rather than expecting byte equality.

It assigns the run id (`baseline-1`, `candidate-1` …; never reused) and appends the run to
`runs.yml` with the arm, kit version, commit and tree hash. A run has two fields that never
overwrite each other: the **outcome** (completed, blocked, failed, stopped) and the **collection
status** (prepared, running, collected, discarded).

**Preflight** runs in the runner before the agent starts and records its result in the run:

| Check | How |
|---|---|
| No client credentials | Environment variables and credential files from a known list absent |
| No client tool servers | The agent tool's server configuration lists none (an adapter per agent tool) |
| No git remote | `git remote` in the workspace is empty; no other repository mounted |
| Reference unreachable | The reference path in the store cannot be read from the runner |
| Inputs and kit read-only | A write to each read-only file fails; working copies match the manifest |
| Network limited to the model endpoint | The environment's declaration, attested by the person and recorded; not probed by the tool (NFR1) |
| Fresh context | No earlier run's output in the workspace; agent memory and session files empty |

A failed check leaves the run in `prepared` and says why.

**The workflow adapter.** The instructions file states how the ordinary controls behave in a
replay, so an unchanged prompt can run or stop honestly:

| Ordinary control | In a replay |
|---|---|
| Stage gate (`stagegate.py check 4`) | Run against the frozen state; a closed gate blocks the run |
| A required input missing | The run is blocked and reported incomplete |
| An owner question | Written to `owner-questions.md` as the rule says; nobody answers; the stage goes on as the rules say for an open question |
| A read of the code or the estate | Written under "Would check" in `stage-4-notes.md`; nothing is drafted from it |
| Commits | To the workspace's local repository only |
| Handing over | Ends the run; it is never a client hand-over |
| Agent mode | Approvals throughout, whatever the stage says |

A blocked run is a result (FR10): its state is `blocked`, with the reason.

`collect` copies only known output paths, at the engagement's own paths as the manifest names
them (`findings/`, `stage-4-notes.md`,
`owner-questions.md`, the progress log, the state file, the transcript) from the workspace to
`runs/RUN-ID/` in the store, refuses symlinks and paths outside the workspace, sets the collection status to `collected`
(the outcome stays as the run ended) and deletes the workspace. A workspace left by a failed or interrupted run is listed
by `purge-check` until it is deleted.

Would ask and would check are counted against the input (D6): a `Q-` question already open at
the input commit is not new; a check is identified by its kind (query or code read), source
(system or repository), the query text or path, and its purpose, and one matching an entry of
the input's `E-` catalogs on all four is not new.

The kit's evidence catalog (stage report, Appendix A) records a source, a method and the query
or command, but no kind and no purpose as fields, and older engagements may record less. The
comparison reads a field only where the catalog states it: source from *Source*, query or path
from the entry's command block or a path named in *Method*, kind only where *Method* says it is
a query or a code read, purpose only where the entry states one. Nothing is inferred from the
entry's name or filled from later knowledge: historical inputs are not enriched, and a field the
entry does not state is unknown. Each would-check is classified against the input's entries, in
this order:

| Comparison with the input's catalog entries | Class |
|---|---|
| At least one entry matches on all four fields | not new |
| Otherwise, at least one entry has an unknown field and no known field that differs | comparability unknown |
| Otherwise (every entry differs on a known field, or the catalogs are present and empty) | new |
| The catalogs cannot be read | comparability unknown |

The run writes its own "Would check" items as a table with the four columns (kind, source, query or path,
purpose), which the instructions file defines.

A question the run asks again that was already open at the input is recorded as an event that
cites the existing `Q-` id (asked again, with the run's wording), not as a second question
record; a new question gets a new id. Nothing is sent in either case.

## Grouping (FR12, FR13; open question 4)

The tool decides correspondence only; a person decides agreement (D11).

**Per finding:** the function ids it cites (`J1.1` …, from the spec), the `E-` ids under *What
we see*, severity, dimension, model. A finding that cites no `E-` id is malformed and becomes a
group of its own, sent to review.

**Evidence identity.** An `E-` id names the same evidence on both sides only when it comes from
the frozen input (the catalogs of stages 1 to 3 in the snapshot). Ids written during stage 4 are
local to where they were written: the reference's stage 4 catalog and each run's own catalog
number from the same range, so `E-401` in a run and `E-401` in the reference are, by default,
different evidence. The reader qualifies every id by provenance (`input:`, `reference:`,
`run:`) before the edge rules see it, and the rules compare qualified ids. In this version
stage-4-local evidence is never equated across sides, even when two entries describe the same
check: the same query over a different window or at a different time can return a different
result, so a matching check is not the same evidence. A run and the reference joined only by
their own new reads therefore form a new and a missing group, for the person to see. Flags use
the qualified ids as well.

**Edges.** A replay finding R and a reference finding C are joined when either holds:

1. they share a function id and at least one `E-` id; or
2. the Jaccard index of their `E-` sets is 0.5 or more (two empty sets do not occur, see above).

So the same function with no shared evidence is not joined, and different functions with the
same evidence are (and flagged). The 0.5 is an initial heuristic, recorded in every report, to
be calibrated on the fixtures and the pilot.

**Groups** are the connected components of the graph, built in full before anything is
labelled. Each finding belongs to exactly one:

| Component | Group |
|---|---|
| 1 reference, 1 replay | one to one |
| 1 reference, 2 or more replay, each replay joined only to it | split |
| 2 or more reference, 1 replay, each reference joined only to it | merge |
| any other shape | ambiguous |
| 1 replay alone | new |
| 1 reference alone | missing |

No score and no tie-breaking: when it is not clear, the group is ambiguous and goes to the
person.

**Flags,** zero or more per group: severity differs, dimension differs, model differs, function
differs, evidence missing (a reference `E-` id no replay finding of the group cites), evidence
added. Flags describe; they never set agreement.

The output per run is `groups/RUN-ID.md`: each group with its findings, flags, the reference
finding's eligibility and verdict, and an empty adjudication cell. Invariant, checked by the
tool: the reference findings across groups equal the reference set and the replay findings equal
the run's set, each exactly once.

## Adjudication and the report (FR14, FR15)

The person adjudicates **each reference finding** within its group, not the group as a whole:
equivalent, partial, different, or not reviewed; for a refuted reference finding, "claim
repeated" or "claim not repeated", read from the replay findings' text. A merge of two confirmed
findings and a refuted one therefore gets three cells. Each replay finding of a `new` group is
adjudicated supported (its evidence holds it), unsupported, or not reviewed. A sample is allowed
and recorded (which findings, how many).

`report` computes per run and per arm:

- reference counts: eligible (confirmed or resolved), unavailable, uncertain, refuted, left out
  (disputed, inconclusive), supplied;
- **supplied findings** (written by a person before stage 4 and given to the run) stay in the
  grouping, so the accounting invariant holds, but they are never in the agreement denominator,
  never "new", and never a discovery. Supplied status comes from the manifest and the finding's
  original id, not from its group: a changed supplied finding left alone in its group is still
  supplied. The report lists them apart, per run: kept as supplied,
  changed by the run (with what changed), or dropped;
- replay findings and groups (N_C, N_R, N_G);
- **agreement** = eligible reference findings adjudicated equivalent ÷ eligible reference
  findings, where eligible means: not supplied, eligibility "eligible" on the frozen sheet, and
  verdict confirmed or resolved, the three read separately; partial and not reviewed shown beside it, never added; "not measured" when there
  are no eligible findings; with a sample, the share within the sample and the lower bound over
  all eligible findings, each labelled;
- per arm, agreement over completed runs only; blocked, failed and stopped runs counted beside
  it;
- new findings (with their adjudication when reviewed), refuted claims repeated, would ask and
  would check;
- per arm: each run's agreement, the median and the range; the candidate-minus-baseline
  difference of medians, described, not tested. With no baseline arm, the report is titled
  "historical agreement under restricted evidence" and states no version effect (D9).

## Measures (FR16)

`harness-metrics.py` reads `replay/runs.yml` and the report when present and prints them under
their own heading and JSON key `replay`, never as a review class. A test checks that the
engagement's own figures are byte-identical with and without a replay present.

## Packaging and the kit (FR17, NFR3)

`package.sh` refuses any path under `replay/` and any path inside the store recorded in
`retention.yml`, by path and provenance. It does not compare content hashes: the engagement's
own deliverables are identical to their frozen copies and must still package. The kit's release,
export and init scripts read nothing under `replay/`. Tests write a replay-specific canary into
the snapshot at snapshot time (never into a committed source file) and assert it appears only in
the store and never in a package, the kit, or the engagement repository's tracked files.

## Tests

A fictional engagement built by the test script as a git repository, with stages 1 to 4
confirmed, a register with a retention decision, supplied findings and reference findings of
every verdict. Agent runs are stubs that write outputs into the workspace. Cases:

- every group shape, every flag, a malformed finding; the accounting invariant on random
  orderings of the same inputs (same groups, same report);
- refusals: no retention record, an unresolved or duplicate decision ref, past `delete_by`,
  withdrawn, a changed or extra file, a stage 4 output at the input commit, a reachable
  reference, a symlink in collect, a reused run id;
- eligibility missing stops `group`; supplied findings reported apart;
- `harness-metrics.py` unchanged output for the engagement; the canary never leaks.

## If a decision changes

| Decision | What moves |
|---|---|
| D1 (stage 4 only) | Stages 5 and 6 need their own comparison contracts (stage 5: applicability, level, provisional mark, model version per dimension; stage 6: action, findings, priority, owner, success criterion) before they are added |
| D4 (boundaries by hand) | Automatic discovery replaces two arguments of `snapshot`; the late-boundary check stays |
| D5 (three runs) | A number in `report` |
| D9 (two arms) | Without the baseline arm only the historical label is possible |
| D10 (eligibility by a person) | Unchanged by design: the agent never decides what it is measured on |
| D11 (person adjudicates) | A model judge would be a second instrument to validate first |
| D12 (enforced boundary) | Preflight checks follow the chosen runner |
