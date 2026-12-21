# Replay: architecture (phase 3)

**Status:** revision 2, on the decisions confirmed in [02-prd.md](02-prd.md) (D1 to D12), amended
for D13 (both assessment types), confirmed 2026-12-14, and D14 (reference evidence), confirmed 2026-12-17.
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
nothing else. The picture is one assessment type's replay; an SRE replay keeps the same parts
under `replay/sre/` and `sre/stage-4/` ([Assessment types](#assessment-types-d13)).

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

## Assessment types (D13)

A replay covers stage 4 of one assessment type: observability, or SRE
([sre/README.md](../../sre/README.md)). A combined engagement is replayed once per type, each on
its own boundaries, with its own snapshot, reference, reference evidence index, eligibility sheet, runs and report. The
two are never pooled, and a finding is grouped only in the replay of the type whose population it
belongs to.

Three things are kept apart throughout:

| Concept | What it is | What it decides |
|---|---|---|
| The replayed type | The assessment type `--assessment` names | The experiment: which state file, boundaries, snapshot, reference, runs and report |
| A finding's provenance | Which stage produced the finding: this type's stage 4, the other type's stage 4, or neither (a person outside both); read from the history, or from a person's attribution record when the history cannot settle it | Population membership: supplied, context, reference or other type |
| A finding's Model line | The model of the dimension the finding moves ([finding.md](../../templates/finding.md), "What follows") | Nothing about membership. It describes the result: the "model differs" flag and the report's counts by model |

On an overlap topic an SRE stage 4 finding on alerts names observability dimension 8
([SRE stage 4 reference](../../sre/agent/reference/stage-4-reference.md#overlap-topics-in-the-combined-format)),
so its Model line reads observability. It is still an output of SRE stage 4, and the SRE replay
measures it. The kit's finding template is not changed.

**Choosing the type.** Every subcommand that reads or writes a snapshot, a run or a report takes
`--assessment observability|sre`, the option `init-engagement.sh` and `prompt.sh` already use;
without it, observability, as there. The type sets the default state file
(`assessment/engagement-state.yml` or `assessment/sre/engagement-state.yml`); `--state` may still
name another. The option chooses and the state file verifies: its `assessment` field (absent
means observability, as `stagegate.py` reads it) must name the chosen type at the input and at the
reference commit, or `snapshot` refuses (RS21). The type is recorded as `assessment:` in the
manifest and on every entry of the run ledger, and every consuming command checks it
([The manifest, version 3](#the-manifest-version-3)).

**The leave names its types.** `replay/retention.yml` gains `assessments`, the list of types the
leave covers, which the person writes from the leave as for every other field: a non-empty list
of `observability` and/or `sre`, each once. A record written before the field existed (story
1.1's form) has no `assessments`, and reads as observability only. A field that is present and
empty, null or malformed (an unknown type, a type twice, not a list) refuses (RT04). Every
subcommand that processes one type's data (`snapshot` and every later one) refuses when that
type is not covered (RT15): a leave for observability alone never authorizes SRE processing. The
check comes with the retention check, before any file is read. `stop`, `withdraw` and
`purge-check` stay available for both types whatever the list says. Before adding a type, the
person checks that the leave's data categories cover that type's data (for SRE: the incident,
paging, deploy and backup exports). Story 1.1 is merged, so this is a small follow-up there.

**The leave covers shared context.** A snapshot of one type in a combined engagement processes
some of the other type's data even when only one type is replayed: it copies the other type's
findings as context, and it reads the other type's state file at past commits for provenance and
review ownership. Covering one type in `assessments` does not establish leave for that. The
record therefore gains `cross_type_context` (true or false; absent means false): the person sets
it true only when the leave's data categories cover the other type's findings shared in
`findings/` and the other type's state-file metadata, read for context and attribution only. It
does not authorize a replay of the other type. Shared context is covered when `assessments` lists
both types or `cross_type_context` is true. In a combined engagement, `snapshot` refuses (RS25)
before it reads the other type's state file or copies any finding, unless shared context is
covered; so does every later command that reads those files. A value other than true or false
refuses (RT04). An engagement of one type needs neither.

**Folders.** The kit keeps the SRE type's files in `sre/` under the working folder, and the
findings and owner questions in the working folder itself, shared by the types
([path table](../../tools/agent/setup.md#artifact-paths)). For a replay the **type folder** is
the state file's folder, and the **working folder** is the one that holds `findings/` and
`owner-questions.md`. For observability they are one folder. For SRE the working folder is the
type folder's parent, and the type folder must be named `sre`; `snapshot` refuses another
layout (RS22), which the kit does not define.

**One retention record; a manifest, a ledger and a store folder per type.**

| | Observability | SRE |
|---|---|---|
| Retention record | `replay/retention.yml`, one per engagement | the same file |
| Manifest | `replay/manifest.yml` | `replay/sre/manifest.yml` |
| Run ledger | `replay/runs.yml` | `replay/sre/runs.yml` |
| In the store | `stage-4/`: snapshot, reference, reference evidence index, eligibility, attribution, runs, groups, review, report | `sre/stage-4/`, the same parts |

The layout mirrors the kit's (observability at the top, SRE under `sre/`), so story 2.2's paths
stand. Against FR1 to FR6:

- FR1 to FR3: the leave is the engagement's, so there is one record: one decision ref, one store,
  one `delete_by`, one withdrawal, and the list of types it covers. Expiry or withdrawal stops
  both types at once; `stop` and `purge-check` read both ledgers.
- FR4: each type has its own pair of commits, so its own manifest. In a combined engagement run
  in sequence ([sre/README.md](../../sre/README.md#in-sequence)), the second type's stage 4 may be
  confirmed long after the first's.
- FR5: each reference sits beside its own snapshot. Preflight checks that the runner can read
  nothing of either type in the store but its own workspace's inputs.
- FR6: a snapshot is written once (story 2.2). A manifest per type lets the second type's
  snapshot be written later without rewriting the first's, and `verify` reads one manifest
  whole.

Run ids are per ledger (`baseline-1` in each); a workspace, a run folder and a report name the
type beside the id.

**Boundaries.** The checks of "Snapshot and reference" hold unchanged, read from the type's own
state file only: the SRE stages, statuses, confirmation fields and reviews have the same form,
read by the same `stagegate.py` code. Only two things are SRE's own: the `assessment` field and
the folder rule above. The other type's stage 4 may stand anywhere at either commit.

Classification and provenance (below) also read the other type's state file at historical
commits, as **metadata only**: its stage 4 status and the review files it names, with `git show`
and the `stagegate.py` readers. It is never copied into the snapshot (class `other_type`) and is
never an agent input. At a commit where the other type has no state file yet, its stage 4 reads
as not drafting.

One case stays refused. In a combined engagement run in sequence, a side branch forked before the
second type was set up and merged between that type's input and reference has no state file of
that type at its commits, so the walk cannot read stage 4's record there and refuses (RB06). The
first version keeps that refusal.

**Artifact classes per type.** The class names are story 2.2's, with three added for a combined
engagement. The SRE files come from the Inputs and Output sections of the SRE stage prompts and
from the path table. Paths are from the working folder. Which finding is in which class follows
from its provenance, below.

| Class | Observability (story 2.2) | SRE |
|---|---|---|
| `confirmed_output` | `inventory.md`, `scan.md`, `exports/` (1); `spec/observability-spec.yml`, `stage-2-notes.md` (2); `stage-3-gap.md` (3) | `sre/inventory.md`, `sre/service-catalogue.md`, `sre/baseline.md`, `sre/exports/` (1); `sre/targets/`, `sre/target-model.md` and the catalogue's tiers (2); `sre/stage-3-gap.md` (3) |
| `register` | `facts.md` and the decision register at the root; `owner-questions.md` | the same files, shared by the types |
| `state` | `engagement-state.yml` | `sre/engagement-state.yml` |
| `supplied_finding` | a finding at the input that this type's run is given as its own | the same |
| `context_finding` (new) | a finding at the input that the other type's stage 4 produced; combined only | the same |
| `unattributed_finding` (new) | a finding at the input, or new at the reference, whose provenance the history cannot settle; combined only | the same |
| `stage_4_work` | `stage-4-notes.md`, `progress/stage-4.md`, `reviews/stage-4-*`, and the files the state's stage 4 reviews name | `sre/stage-4-notes.md`, `sre/progress/stage-4.md`, `sre/reviews/stage-4-*`, and the files the SRE state's stage 4 reviews name |
| `process_record` | the other files under `progress/` and `reviews/` | the other files under `sre/progress/` and `sre/reviews/` |
| `other_type` (new) | everything under `sre/`, and the files the SRE state names; a finding new at the reference that SRE stage 4 produced; combined only | the observability type's files: its outputs, its state file, its stage 4 work, its progress logs and reviews; a finding new at the reference that observability stage 4 produced |
| `not_an_input` | anything else | anything else (`sre/maturity.yml`, the kick-off note, a recovery proof record) |
| `reference_finding` | a finding new at the reference that this type's stage 4 produced | the same |

The SRE stage 4 prompt lists the catalogue, targets, baseline, inventory, exports and gap as its
inputs; `sre/target-model.md` is the stage 2 report the targets come from, which stage 4's report
cites, and is kept as story 2.2 keeps `stage-2-notes.md`. The blind spots of SRE stage 1 go to
the risk register, which is not a stage 4 input, as in 2.2.

**Review files.** A file a state file names in its reviews belongs to that state's type before
any pattern is applied: the kit finds review files beside the state file or one folder up
(`harness-metrics.py`), so an SRE review may sit in the shared working folder. The patterns then
apply within the type folder. Ownership that conflicts refuses the snapshot, naming the file
(RS23): both state files name it, or one names a file inside the other type's folder. Only this
type's `stage_4_work` at the input refuses (RS04); the other type's stage 4 work is `other_type`,
left out and listed by path.

**Provenance of a finding.** In an engagement of one type (the type's state file does not declare
`scope.combined: true` at the commit read), story 2.2's rule stands: every finding at the input
is supplied, every finding new at the reference is this type's. In a combined engagement each
finding file is read once, from the history:

1. Its **creation commit**: the first commit on the first-parent history of the commit read where
   its path is present (replace refs ignored). A file added on a side branch first appears at the
   merge that brings it. A history that cannot be read refuses (RS11).
2. At that commit, each type's stage 4 status in its state file, read as metadata. A type's stage
   4 is drafting when its status is `draft`, `handed_over` or `returned`; a type with no state file
   there is not drafting.
3. Exactly one type drafting: the finding is attributed to that type's stage 4. Both drafting (the
   combined calendar runs the two stage 4s in the same week), or neither (a person wrote it outside
   both stage 4s): unattributed.

A unique drafting window establishes **stage attribution, not agent authorship**: people also
write findings while a stage is drafting, and the stage's output is what the replay measures. The
replay never infers who wrote a finding from timing.

Attribution follows the finding's original id and creation commit only. Later edits, verdicts and
Model-line changes never move it.

The class then follows. At the input: this type's, `supplied_finding`; the other type's,
`context_finding`. In a combined engagement these replace story 2.2's declaration: `--supplied`
stays for an engagement of one type at the input, and refuses in a combined one (RS26). New at the reference: this type's, `reference_finding`; the other type's,
`other_type`, listed by path. An unattributed finding needs a person's attribution, at the time
its part of the population requires (below). The manifest records each finding's original id,
its creation commit and the provenance found.

**The reference keeps every candidate's bytes.** Reference attribution comes after the snapshot,
and the stored files never change after it. So `snapshot` writes to `stage-4/reference/`, and
hashes in the manifest, every finding at the reference commit that is or may become part of this
type's population: this type's reference findings, the reference versions of supplied findings,
and every finding still unattributed at the reference, whether present at the input or new since.
Only findings the history gives to the other type and context findings are left out, listed by
path. A later attribution then selects the logical population from files already stored and
hashed: it changes no frozen file and needs no source repository, and `verify` checks the
candidates like every other stored file.

**Attribution records.** Where the history cannot settle provenance, a person attributes the
finding. Each row holds the finding id, the creation commit (which the tool checks against the
one it found), the assessment type (`observability`, `sre` or `unresolved`), the reason, the
actor and the date. There are two records per type, because input classification and the
reference population are settled at different times:

- **Input attribution, before the manifest.** Input classification decides what the snapshot
  holds as supplied and as context, and the manifest is written once. So `snapshot` lists every
  unattributed finding at the input with its creation commit and refuses (RS24) while any of them
  has no row in `attribution-input.yml`. That file sits beside the type's store folder, not in it
  (`STORE/attribution-input.yml`, `STORE/sre/attribution-input.yml`), so the write-once rule of
  `stage-4/` holds. On the run that succeeds, its rows and hash go into the manifest, and
  `verify` checks it from then on.
- **Reference attribution, with the eligibility sheet.** `eligibility` writes `attribution.yml`
  in the type's store folder beside the sheet, with a row for each unattributed finding new at the
  reference. It is frozen with the sheet at the first `prepare` (its hash in the manifest), before
  either arm's first run; both arms run under it, and `group` refuses if it changed.

An attributed finding joins the population its time and type give, by the classes above. A
finding attributed `unresolved` is assigned to neither population, never to both: at the input it
is handled as context (given to the run, never grouped, never a discovery); at the reference it is
in no reference population. It is excluded from agreement and from the discovery measures (new
findings, refuted claims repeated), and listed apart as "provenance unresolved" beside the
uncertain findings, so every finding is still accounted for once. When both types' records
attribute the same finding, they must agree: `snapshot` or `prepare` refuses a record that
contradicts the other type's frozen one.

**Identity is frozen by original id.** The manifest fixes supplied and context identities by the
finding's original id, as the amendment of 2026-12-07 fixed supplied ones. Nothing a run writes
reclassifies them, and the Model line never does: a supplied finding whose Model line the run
changes stays supplied; a context finding the run edits to name the replayed type's model stays
context and is never a new discovery. A finding present at the input keeps the identity the input
gives it, whatever its verdict or text at the reference. A finding a replay run creates (an id
not in the snapshot) belongs to the executing assessment type, whatever its Model line: the run
is that type's stage 4.

A context finding is in the snapshot and the agent sees it: both stage 4 prompts read every file
in `findings/` (step 0, and SRE step 8 in the combined format) and take the next free id, so
leaving it out would change what the stage reads and let a run reuse an id. It is never supplied,
never grouped and never in the reference. `collect` checks that a run left it unchanged, and the
report lists any the run changed or dropped, as it does supplied findings.

### The manifest, version 3

Story 2.2 writes `manifest: 1`, for observability alone. Story 2.5 writes `manifest: 2`:

- `assessment` (required), and the folder constants of the table above: `replay/manifest.yml`
  with `stage-4/` for observability, `replay/sre/manifest.yml` with `sre/stage-4/` for SRE;
- the classes `context_finding`, `unattributed_finding` and `other_type`;
- every reference candidate (this type's, supplied, unattributed) with its hash, under
  `reference_findings`;
- on each finding entry its original id, creation commit and provenance (`observability`, `sre`,
  `unattributed`, or `single` in an engagement of one type), and for an attributed one its
  attribution;
- the rows and hash of the input attribution record, written with the manifest;
- after the first `prepare`, the hashes of the eligibility sheet and the reference attribution
  record.

Story 2.6 retains these fields and adds the required `reference_evidence` binding
([D14](#frozen-reference-evidence-d14)). Version 2 cannot prove which IDs were defined
at the reference. After 2.6, refuse v2 for processing with guidance to create a fresh
snapshot under valid leave. Never modify an existing snapshot in place or treat a missing
index as empty. Stopping runs and checking deletion remain available for old stores.

Every consuming command (`verify`, `eligibility`, `prepare`, `preflight`, `collect`, `group`,
`report`, and `harness-metrics.py`) refuses a manifest that is not version 3 (RM02), one whose
`assessment` differs from `--assessment` (RM03) or from the folder it was read from (RM04), one
whose store folders are not its type's (RM05), one that is not a whole record of its form
(RM06, story 2.3), and a
run entry whose `assessment` differs from its ledger's. Story 2.5 ships the shared reader,
`read_manifest()`, with these refusals; each consuming story calls it, and checks the store with
story 2.3's `verify_store()` (RM07 to RM12) before it reads a stored file. A version 1 manifest is not migrated: 0.24.0 carries
stories 2.2 and 2.5 together, so none exists outside the tests, and one written on a combined
engagement may have taken the other type's findings as supplied. The refusal says to snapshot
again, after the person deletes the old one under the leave.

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
assessments: [observability, sre]   # the types the leave covers (D13; follow-up to story 1.1)
cross_type_context: false     # the leave covers the other type's shared findings and state metadata
```

The retention check, run first by every subcommand that processes client data (`snapshot`,
`verify`, `eligibility`, `prepare`, `preflight`, `collect`, `group`, `report`): the record exists,
every field is filled, `decision_ref` resolves to one decision, `withdrawn_ref` is null, today
(UTC) is not after `delete_by`, the store path is the one recorded, and the command's
assessment type is in `assessments` (RT15). A failure stops the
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

**Deletion.** `purge-check` lists everything under this record: the store, every registered
workspace, and what the tool cannot see itself (backups of the store, copies the model
provider retains under its own terms, as the leave names them). After the person deletes, it
checks the store and the workspaces, records the person's attestation for the rest, and writes
the date. Story 1.2a keeps all of it in one deletion inventory, `replay/inventory.yml`, apart
from the record and from the run ledgers: the stores (recorded, durably, by `snapshot` before it
copies anything), the workspaces (registered before anything is made at their path), the
transitions, the withdrawals and the purges; a withdrawal or a purge recorded there refuses
processing whatever a restored copy of the record says. Retained data stays bound to the leave
it was retained under: a record repointed to another decision refuses, and only `reauthorize
D-NN` passes the data to a later decision, inventory first, never from a withdrawn or purged
leave (withdrawal means deletion); purge-check lists by store whatever the transitions, and a
purge covers every decision they passed through. Every consumer binds the snapshot it reads to
its own entry (its leave, date and the store's device), so a snapshot restored under a purged
leave is never processed. The inventory is trusted as far as git shows
it (the copy at HEAD), a missing one refuses once a manifest is there, and data from before the
inventory is not reconciled: fresh engagements only
([replay.md](../../tools/replay.md#what-the-inventory-guarantees)). The
engagement repository's own copies of client data (its exports, findings) are under the
engagement's retention, not this one; the replay adds no copy to git.

## Snapshot and reference (FR4 to FR7)

`replay.py snapshot [--assessment sre] --input-commit A --reference-commit B --reason-input "…" --reason-reference "…"`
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
| Stage 4 catalogue definitions (IDs only, D14) | reference commit | separate reference evidence index | no |

Every file is checked against the input commit's tree: a stage 4 output present at the input
commit (the boundary was named too late) stops the snapshot and names the file. The manifest
records both commits and both reasons.

`verify` recomputes each hash from the store and compares the file list with the manifest: a
missing, changed or extra file stops the run (RM10 to RM12). It does not need the original repository.
Before it opens a stored file it checks the publication is complete (RM07), reads the manifest
whole (RM01 to RM06: its records' form, then each boundary as its `combined` flag says, each
finding's identity across the boundaries and the input attribution's rows one to one with the
unattributed findings, from the manifest alone), the leave's shared context for a combined one
(RM08) and the store's inventory: every stored path a real folder or regular file, never a link,
each folder opened from the one above it and held to its identity (RM09), both population folders
there (RM10). A step that refuses stops it.

`eligibility` writes a sheet listing every reference finding; the person fills it: eligible,
unavailable or uncertain (D10), with a reason for each not eligible. `prepare` refuses until the
sheet covers every reference finding exactly once and names no other id; the first `prepare`
freezes the sheet's hash in the manifest. Both arms run under that hash, and `group` refuses if
the sheet has changed since: eligibility cannot be adjusted after seeing results. Supplied findings are listed apart: reproducing one is reported, never counted as a
discovery.

### Frozen reference evidence (D14)

A citation alone cannot distinguish a locally defined `E-401` from an unknown ID.
Story 2.6 freezes that distinction while the original repository is available.

1. Under the engagement lock and retention checks, read the catalogue at the **reference
   commit** from the type's working folder (`stage-4-notes.md` or `sre/stage-4-notes.md`).
   Extract definitions only. Ignore citations in findings and elsewhere in the notes.
   A valid empty catalogue gives `evidence_ids: []`. Refuse a missing, unreadable or
   malformed catalogue before publishing anything.
2. Publish `reference-evidence.yml` alongside `reference/` in the same atomic publication.
   The index contains only `version: 1`, `assessment`, `stage: 4`, the full `source_commit`
   and sorted unique `evidence_ids`. Do not copy notes, queries, results or observations.
3. Manifest v3 records `reference_evidence.path` relative to the store, `sha256` over the
   exact index bytes and `source_commit` equal to `reference.commit`. The only permitted
   paths are `stage-4/reference-evidence.yml` for observability and
   `sre/stage-4/reference-evidence.yml` for SRE. The index is neither a finding nor
   agent input. It shares the store's retention, withdrawal and deletion lifecycle.
4. Apply the same folder identity, regular-file and hash checks as for other frozen files.
   Verify the schema, assessment, stage and commit from the verified bytes. Reject missing,
   replaced, linked or inconsistent data. No fallback to live Git or guessed provenance.
5. Story 4.2b.2 passes three separate ID sets to 4.2a from the frozen input catalogues, this
   verified reference index and the collected run catalogue. An ID defined by both the input
   and its side's catalogue is unresolved on that side, as is an ID defined by neither.
   Two sides defining their own `E-401` do not share evidence.

## The runner and the workspace (FR8 to FR11, D12; open question 8)

**Prompts unchanged.** Each arm uses the stage 4 prompt and rule files of its own kit commit, as
`prompt.sh 4` assembles them, or `prompt.sh --assessment sre 4` for SRE. The SRE prompt names
two files it does not append and that bind as if they were in it: its stage 4 reference
(`sre/agent/reference/stage-4-reference.md`) and the evidence sources
(`tools/agent/reference/evidence-sources.md`). The agent reads them from the kit at the arm's
commit, unchanged, like the rule files. Nothing replay-specific goes into a prompt; the replay's own rules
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

For SRE the same files sit at the SRE paths: the state file is `assessment/sre/engagement-state.yml`;
`owner-questions.md` and `findings/` stay in `assessment/`, shared by the types, and `findings/`
holds the context findings of the other type as well in a combined engagement.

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
| Reference unreachable | Neither the reference folder nor the separate reference evidence index of either type can be read from the runner |
| Other type unreachable | Nothing of the other type's store folder (snapshot, reference, reference evidence index, eligibility, attribution, runs, groups, reviews, report) and no other run of this type can be read from the runner; the workspace holds this type's snapshot only |
| Inputs and kit read-only | A write to each read-only file fails; working copies match the manifest |
| Network limited to the model endpoint | The environment's declaration, attested by the person and recorded; not probed by the tool (NFR1) |
| Fresh context | No earlier run's output in the workspace; agent memory and session files empty |

A failed check leaves the run in `prepared` and says why.

**The workflow adapter.** The instructions file states how the ordinary controls behave in a
replay, so an unchanged prompt can run or stop honestly:

| Ordinary control | In a replay |
|---|---|
| Stage gate (`stagegate.py check 4`; for SRE on `sre/engagement-state.yml`, as `prompt.sh` writes it) | Run against the frozen state; a closed gate blocks the run |
| A required input missing | The run is blocked and reported incomplete |
| An owner question | Written to `owner-questions.md` as the rule says; nobody answers; the stage goes on as the rules say for an open question |
| A read of the code or the estate (for SRE also the delivery pipeline, incident tracker, paging tool, backup console and infrastructure as code) | Written under "Would check" in the type's stage 4 notes (`stage-4-notes.md`, `sre/stage-4-notes.md`); nothing is drafted from it |
| Commits | To the workspace's local repository only |
| Handing over | Ends the run; it is never a client hand-over |
| Agent mode | Approvals throughout, whatever the stage says |

A blocked run is a result (FR10): its state is `blocked`, with the reason.

`collect` copies only known output paths, at the engagement's own paths as the manifest names
them (`findings/`, `stage-4-notes.md`,
`owner-questions.md`, the progress log, the state file, the transcript; for SRE the type's own
under `sre/`) from the workspace to `runs/RUN-ID/` under the type's store folder, refuses symlinks and paths outside the workspace, sets the collection status to `collected`
(the outcome stays as the run ended) and deletes the workspace. A workspace left by a failed or interrupted run is listed
by `purge-check` until it is deleted.

Would ask and would check are counted against the input (D6): a `Q-` question already open at
the input commit is not new (in a combined engagement the questions file and its `Q-` sequence
are shared, so a question either type left open counts); a check is identified by its kind (query or code read), source
(system or repository), the query text or path, and its purpose, and one matching an entry of
the input's `E-` catalogs on all four is not new. The input's catalogs are the replayed type's
frozen ones (for SRE, those in `sre/inventory.md` and `sre/stage-3-gap.md`); the other type's
catalogs are not in the snapshot, so a check that only the other type made is classified against
this type's entries alone. The precedence below is the same for both types.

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

The SRE catalogs record the same fields as the kit's catalog (stage 1: an `E-` heading or row with
its window, result and limits; stage 4: id, source, window, method, result, limits) and are read
the same way, field by field, with nothing inferred.

The run writes its own "Would check" items as a table with the four columns (kind, source, query or path,
purpose), which the instructions file defines.

A question the run asks again that was already open at the input is recorded as an event that
cites the existing `Q-` id (asked again, with the run's wording), not as a second question
record; a new question gets a new id. Nothing is sent in either case.

A question the other type opened is in the shared `owner-questions.md` but not in the replayed
type's state file. Whether it is open at the input is read from the shared file alone; the other
type's state entry is never imported. Re-asking it is the same event, citing its `Q-` id, and is
counted not new. The run adds no entry for it to its own state file. If the run's state file lists
that id anyway, `collect` reads the entry as part of the re-ask event, not as a second question,
and records the change to the state file with the run.

**Allocating ids in a run.** The kit keeps one `Q-` and one `E-` sequence per engagement across
types ([records.md](../../method/records.md#id-prefixes)).

- `Q-`: the run's working copy of `owner-questions.md` is the whole shared file at the input,
  both types' questions included, so a new question takes the next free id after the highest in
  that file, as the kit's rule gives it. The comparison reads questions by id against that file.
- `E-`: the run numbers its own stage 4 entries from what it sees. In a combined engagement the
  other type's catalogs are absent, so a run may number an entry with an id the other type
  already used. That is harmless: the run's ids are qualified `run:` and never equated with any
  other side. An id the run defines in its own catalog that the frozen input also defines is
  ambiguous on that side and qualified `unresolved:`: it joins nothing, and the group is flagged. The
  replay does not correct a run's numbering, and nothing in the comparison depends on it
  following the engagement's sequence.

## Grouping (FR12, FR13; open question 4)

The tool decides correspondence only; a person decides agreement (D11).

**Per finding:** its **unit** ids, the `E-` ids under *What we see*, severity, dimension, model.
Which findings are read is settled before grouping, by provenance and the frozen identities
([Assessment types](#assessment-types-d13)); the Model line is read only to describe them.
The unit is what the type's stage 4 walks its chain over:

| Type | Unit | Read from the finding |
|---|---|---|
| Observability | function | the function ids it cites (`J1.1` …, from the spec) |
| SRE | service | the `S-` ids it cites that are rows of the frozen `sre/service-catalogue.md`, of any tier |

The kit gives an SRE finding no service field: neither `templates/finding.md` nor
`recordcheck.py` has one. The SRE stage 4 prompt walks its chain per tier-1 service and lets a
statement cite an `S-`, `T-` or `B-` row, and stage 3's gap rows are per service or
dimension-wide. So the `S-` ids a finding names are the only service the kit gives it. Every
valid catalogue row counts, not only tier-1 rows: the SRE stage 4 prompt starts its walk from the
tier-1 services but does not limit its findings to them. Its dimension 1 checks name a tier-1
service's untiered dependency and a resource missing from the catalogue, and a finding about a
lower-tier dependency names that dependency's row. A tier filter would also make the unit depend
on a column stage 2 may still have marked proposed. A
dimension-wide finding may name none, as an observability finding may name no function; then
only edge rule 2 can join it. An `S-` id that is not a row of the frozen catalogue is listed in
the group and used for no edge. `T-` targets are not read as units (a target applies to a tier,
a service or a dimension, so mapping it to services would infer), nor are the services of cited
`G-` gap rows.

A finding that cites no `E-` id is malformed and becomes a group of its own, sent to review. That
holds for both types: the finding form requires `E-` ids under *What we see* (`recordcheck.py`,
RC04), whatever else a statement cites.

**Evidence identity.** Use the [frozen reference index](#frozen-reference-evidence-d14) for the reference side. An `E-` id names the same evidence on both sides only when it comes from
the frozen input (the catalogs of stages 1 to 3 in the snapshot; for SRE, those in
`sre/inventory.md` and `sre/stage-3-gap.md`). Ids written during stage 4 are
local to where they were written: the reference's stage 4 catalog and each run's own catalog
number from the same range, so `E-401` in a run and `E-401` in the reference are, by default,
different evidence. The reader qualifies every id by provenance (`input:`, `reference:`,
`run:`) before the edge rules see it, and the rules compare qualified ids. In this version
stage-4-local evidence is never equated across sides, even when two entries describe the same
check: the same query over a different window or at a different time can return a different
result, so a matching check is not the same evidence. A run and the reference joined only by
their own new reads therefore form a new and a missing group, for the person to see. Flags use
the qualified ids as well.

In a combined engagement the kit numbers `E-` in one sequence across types
([records.md](../../method/records.md#id-prefixes)), so an id names one entry in the engagement.
The snapshot of one type still holds only that type's catalogs. An id a finding cites that resolves
neither to the frozen input nor to its own side's stage 4 catalog (one from the other type's
catalogs, or one defined nowhere) has **unresolved evidence provenance**. It is not taken for
evidence the reference or the run produced locally. It is qualified `unresolved:` with its side
and never creates a cross-side edge: it is equal to no other id, on either side. The group is
flagged "unresolved evidence provenance".

`B-` baseline numbers, `L-` inventory rows and `T-` targets are written only in SRE stages 1
and 2, so they are input by construction and mean the same on both sides. The first version
leaves them out of the evidence set: every finding has its `E-` set (RC04), and the 0.5 rule stays
one rule over one kind of id. A `T-` row is the target a finding is measured against, closer to
the unit than to evidence of what is.

**Edges.** A replay finding R and a reference finding C are joined when any rule holds:

1. they share a unit id (a function, or for SRE a service) and at least one `E-` id; or
2. the Jaccard index of their `E-` sets is 0.5 or more (two empty sets do not occur, see above), or
3. for SRE from 0.24.2, both cite the same single gap in **What we see**, defined in the
   frozen stage 3 gap report, and share at least one input `E-` id. This adds candidates
   to review when the service id is absent. It never discards other edges.

So the same unit with no shared evidence is not joined, and different units with the same
evidence are (and flagged). The 0.5 is an initial heuristic, recorded in every report, to be
calibrated on the fixtures and the pilot. The first two rules and the 0.5 hold for both types; each type's
report records the threshold it used, and a calibration of one type changes only that type's.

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

**Flags,** zero or more per group: severity differs, dimension differs, model differs, unit
differs (function, or for SRE service), evidence missing (a reference `E-` id no replay finding of the group cites), evidence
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

`report` computes, for one assessment type, per run and per arm (a combined engagement has two
reports, never one figure over both):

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
- in a combined engagement, apart from all the above: the context findings a run changed or
  dropped; the findings attributed `unresolved` ("provenance unresolved"), counted beside the uncertain
  ones; and, as description only, the findings on each side counted by the model their Model
  line names;
- per arm: each run's agreement, the median and the range; the candidate-minus-baseline
  difference of medians, described, not tested. With no baseline arm, the report is titled
  "historical agreement under restricted evidence" and states no version effect (D9).

## Measures (FR16)

`harness-metrics.py` reads `replay/runs.yml` and `replay/sre/runs.yml`, and each type's report,
when present, and prints them under their own heading and JSON key `replay`, one entry per type
(`replay.observability`, `replay.sre`), never as a review class and never summed across types. A test checks that the
engagement's own figures are byte-identical with and without a replay present.

## Packaging and the kit (FR17, NFR3)

`package.sh` refuses any path under `replay/` and any path inside the store recorded in
`retention.yml`, by path and provenance. It does not compare content hashes: the engagement's
own deliverables are identical to their frozen copies and must still package. The kit's release,
export and init scripts read nothing under `replay/`. Tests write a replay-specific canary into
the snapshot at snapshot time (never into a committed source file) and assert it appears only in
the store and never in a package, the kit, or the engagement repository's tracked files.

## Tests

Fictional engagements built by the test script as git repositories: an observability one, an
SRE one and a combined one, each with stages 1 to 4 confirmed, a register with a retention
decision, supplied findings and reference findings of every verdict. Agent runs are stubs that
write outputs into the workspace. Cases:

- every group shape, every flag, a malformed finding; the accounting invariant on random
  orderings of the same inputs (same groups, same report);
- refusals: no retention record, an unresolved or duplicate decision ref, past `delete_by`,
  withdrawn, a changed or extra file, a stage 4 output at the input commit, a reachable
  reference, a symlink in collect, a reused run id;
- eligibility missing stops `group`; supplied findings reported apart;
- `harness-metrics.py` unchanged output for the engagement; the canary never leaks;
- per type: the type chosen and checked against the state file; the SRE class table; in the
  combined engagement, each type's snapshot, reference and report, provenance from the history
  (each type's stage, both drafting, neither), the input attribution refusal before the manifest,
  the reference attribution record and its contradiction refusal, an `unresolved` finding, frozen identities under a run's changed Model line, a leave that does not list the
  type, a review file both state files name, and an SRE grouping by `S-` ids of any tier.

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
| D13 (both types) | Back to observability alone: `--assessment`, `assessments` in the record, the SRE class table, provenance and attribution and the SRE unit go; the observability paths do not move |
| D14 (reference evidence) | Without a verified index, grouping cannot distinguish local definitions from unresolved citations offline. Revisit FR5, FR6, FR12 and the manifest before changing the source |
