# Replay: epics and stories (phase 5)

**Status:** ready, on the decisions confirmed 2026-12-07; amended for D13 (both assessment types,
confirmed 2026-12-14) with stories 5.5, 2.5 and 5.6 and a follow-up to 1.1. Each story is one pull request with its tests;
the order below respects the dependencies. Sizes: S (a day), M (two to three days), L (a week).
Requirements and sections: [04-readiness.md](../04-readiness.md).

## Epic 1. Retention and the store

**1.1 Retention record and check (M).** `replay.py retention` validates `replay/retention.yml`:
every field filled, `decision_ref` resolving to exactly one register decision with the gate's
register rules (reused from `stagegate.py`, not a new resolver), `delete_by` a date, inclusive,
UTC, `withdrawn_ref` null, the store path as recorded. A shared function every processing
subcommand calls first.
*Done when:* each field missing or malformed, a duplicate or absent decision ref, the day after
`delete_by`, and a withdrawal each refuse with a named reason; the last day passes.

*Follow-up for D13 (1.1 is merged; a small pull request before 2.5).* `assessments` in the record:
a non-empty list of `observability` and/or `sre`, each once (RT04, the schema). A record without
the field (story 1.1's form) reads as observability only. The shared check takes the command's
type, and every type-specific processing command refuses a type not covered (RT15), so a leave
for observability alone never authorizes SRE processing. `stop` and `purge-check` stay available
for both types whatever the list says. `cross_type_context`: true or false, absent false (RT04).
*Done when:* a field present and empty, null, with an
unknown or repeated type, or not a list, refuses; a record without the field passes
`observability` and refuses `sre` with RT15, as does `[observability]`; `stop` and `purge-check`
work for both types under any list; `cross_type_context` that is not a boolean refuses.

**1.2a Withdrawal and deletion inventory (M).** Validate `withdraw D-NN` against the register.
Publish the withdrawal atomically under the engagement lock. Keep durable evidence of revocation
independent of the replaceable retention file. Register each workspace before copying any client
data. Keep the inventory available independently of the retention file, through deletion.
`purge-check` lists both types' store folders, workspaces and attested items, verifies visible
deletions and records dated confirmation.
*Done when:* restoring an old record cannot resume processing. With expired, revoked, missing
or malformed leave the inventory remains usable. Any remaining listed file prevents confirmation.
Retrying withdrawal or confirmation preserves the original decision and audit trail.

**1.2b Runner lifecycle, stop and watchdog (M).** The launcher owns the transition from
`prepared` to `running`. Require a successful preflight (3.2c) before launching an agent.
Use a stub for lifecycle tests until then. Serialize launch and withdrawal, recheck leave at
launch and each progress round, and call `stop` immediately on withdrawal. End running processes
of both types, record outcome `stopped`, list workspaces for deletion and skip collection.
*Done when:* the watchdog stops a run at the end of delete_by UTC without a command. Race
withdrawal against launch and restart the controller mid-run. No run escapes revocation or
loses its workspace registration. Repeated stop works after expiry or withdrawal and with
missing or malformed leave. Test withdrawal again after a crash between recording it and stop.

## Epic 2. Snapshot

**2.1 Boundary checks (S).** `snapshot --input-commit --reference-commit` with reasons: first-parent ancestry;
stages 1 to 3 confirmed and 4 not at the input; 4 confirmed at the reference and not earlier in
between. The input must be on the reference's first-parent history; "not earlier in between"
walks that path; comparing the two ends cannot see a confirmation that was re-opened in between.
A merge on the path whose side branch changes stage 4's state is refused as ambiguous.
*Done when:* unrelated commits, reversed commits, a reference before confirmation, a reference
after a second confirmation, an input on a side branch, and a stage 4 confirmation on a merged
side branch each refuse.

**2.2 Snapshot, reference, manifest (M).** Copy by artifact class into the store; supplied
findings marked; stage 4 outputs at the input commit stop it; the reference written apart;
`replay/manifest.yml` with paths, classes, SHA-256, commits and reasons, no content. The
workspace keeps the engagement's own layout (`assessment/`, registers at the root); paths in the
manifest are the engagement's paths, with no mapping.
*Done when:* the manifest lists every file once; the reference is outside the snapshot tree; a
late boundary names the offending file.

**2.3 Verify (S).** Recompute hashes from the store; missing, changed or extra file stops. One
manifest at a time, the type's (`--assessment`).
*Done when:* each of the three cases refuses; verification works with the source repository
absent; on the combined fixture, a file changed in one type's store folder refuses that type only.
Ids: the plan named none; `verify` continues the consumers' RM series, RM06 for the manifest
checked whole in `read_manifest()`, RM07 to RM12 for the store (incomplete publication, shared
context, containment, missing, changed, extra), checked before a stored file is opened.

**2.4 Eligibility sheet (S).** Generate the sheet from the type's reference, and in a combined
engagement the reference attribution record (`attribution.yml`) with a row for each
unattributed finding new at the reference (input attribution is settled by 2.5's `snapshot`);
refuse `prepare`
until the sheet covers every reference finding once and no other id; freeze its hash at the first `prepare`;
`group` refuses if it changed.
*Done when:* a missing row, a duplicate, an unknown id and an edit after the first run each
refuse; in a combined engagement the reference attribution record is frozen with the sheet, a change to
it after the first `prepare` makes `group` refuse, and a record that contradicts the other
type's frozen one refuses `prepare`; the reference record refuses on the same row checks as the
input record of 2.5 (duplicate, unknown id, invalid type, missing field, creation commit).
*Status:* merged in #142. Ids: the plan named none; the three commands continue the
consumers' RM series: RM13 to RM15 for the sheet, RM16 (the input record's row checks, the same
code) and RM17 (a contradiction) for the reference attribution record, RM18 (changed since the
freeze) and RM19 (nothing frozen), RM20 and RM21 for writing. `prepare` and `group` are their
first checks only (`eligibility_gate()`, `frozen_check()`), which stories 3.1 and 4.2b.2 extend; the
freeze is a `frozen` field of the manifest. From its review: RM22 and RS29 (the engagement lock
`snapshot`, `eligibility` and `prepare` hold while they check and publish, so a freeze is written
once and the two types' attributions are published one at a time; under it the retention check
runs again and the repository must still be the folder locked) and RM23 (the frozen rows, the
record and the sheet agree, rows matched by id).

**2.5 Both assessment types in the snapshot (M).** Runs right after 2.2 and the 1.1 follow-up,
on the fixtures and ground truth of 5.5; 2.2 ships for observability alone.
- `--assessment observability|sre` on `snapshot` and every later subcommand, default
  observability; the default `--state` follows it; the state file's `assessment` field must name
  the chosen type at both commits (RS21); the leave must list the type (RT15).
- The type and working folder rule (RS22); the SRE manifest, ledger and store folder at
  `replay/sre/` and `sre/stage-4/`, the observability ones where 2.2 put them.
- The boundary checks of 2.1 read the type's state file only, unchanged.
- The SRE class table, from the SRE stage prompts and the path table, with 2.2's sync test
  extended to it.
- In a combined engagement: provenance of each finding from its creation commit (the first on
  the first-parent history where it is present) and both state files read as metadata; the
  classes `supplied_finding`, `context_finding`, `unattributed_finding`, `reference_finding` and
  `other_type` from it, never from the Model line; review files owned by the state file that
  names them, a conflict refused (RS23).
- Input attribution: `snapshot` lists each unattributed finding at the input with its creation
  commit and refuses (RS24) until `attribution-input.yml` beside the type's store folder has a
  row for it (id, creation commit, type, reason, actor, date); the rows and hash go into the
  manifest.
- Shared context: in a combined engagement `snapshot` refuses (RS25) before reading the other
  type's state file or copying a finding, unless `assessments` lists both types or
  `cross_type_context` is true.
- `--supplied` (2.2) stays for an engagement of one type at the input; in a combined one,
  provenance and the input attribution record decide, and `--supplied` refuses (RS26).
- Ids: this amendment first proposed RS13 to RS17, which 2.2 had already given; story 2.5 took
  the next free ones, RS21 to RS25, with RS26 for `--supplied`, and RM01 to RM04 for a consuming
  command's manifest refusals. Its review added RS27 (the combined marker checked against the
  other type's state file in the tree), RS28 (`--decisions` naming the other type's file) and
  RM05 (a manifest's store folders not its type's).
- The reference keeps every candidate: this type's reference findings, supplied findings'
  reference versions and every unattributed finding, stored and hashed at snapshot time.
- Manifest version 2: `assessment`, the new classes, each finding's original id, creation commit,
  provenance and attribution, the input attribution record's hash; every consuming command refuses version 1, and a type that differs from
  `--assessment`, from the manifest's folder or from the ledger's.

*Done when:*
- the SRE fixture snapshots with every file in its class;
- a type that disagrees with the state file's `assessment` refuses; an SRE state outside a folder
  named `sre` refuses; a leave listing observability alone refuses an SRE snapshot (RT15);
- on the combined fixture both types snapshot from their own commits into their own manifests and
  store folders, the second without touching the first;
- the other type's stage 4 notes at the input do not refuse; a review file named by both state
  files refuses;
- an observability stage 4 finding at the SRE input is a context finding, in the snapshot and not
  in `supplied`;
- an SRE stage 4 finding naming observability dimension 8 is an SRE reference finding;
- a finding added while both stage 4s were drafting, and one a person added outside both, are
  unattributed, whatever their Model line; at the input such a finding without a row refuses the
  snapshot (RS24); an input attribution record with a duplicate row, an unknown id, a type other
  than `observability`, `sre` or `unresolved`, a missing field, or a creation commit that differs
  from the history each refuses; one attributed `unresolved` is in neither population and listed
  apart;
- an unattributed reference finding is stored and hashed at snapshot time, and attributing it to
  the type later changes no stored file and needs no source repository;
- on the combined fixture, an SRE snapshot with `assessments: [sre]` and no `cross_type_context`
  refuses (RS25), and passes with it set;
- a side branch forked before the SRE type was set up, merged between its input and reference,
  refuses (RB06);
- a version 1 manifest, and a manifest read with the other type, each refuse in `verify`.

**2.6 Freeze the reference evidence index (M).** Implement [D14](../03-architecture.md#frozen-reference-evidence-d14)
after 1.2a. Publish the per-type ID index with the snapshot, bind it in manifest v3,
update schemas and CLI documentation, and expose verified IDs for 4.2b.2.
*Done when:* all three fixtures verify offline, including both combined passes. An empty
catalogue and an unavailable one give distinct outcomes. Test local ID collisions, absence
of notes and query text, wrong type or commit, malformed, missing, linked and modified indexes.
Reject v2 processing with resnapshot guidance. Prove isolation and deletion coverage under 1.2a.

## Epic 3. Runner

**3.1 Prepare and the run ledger (M).** Build the workspace (read-only snapshot files, writable
working copies verified on creation, kit at the arm's commit read-only, instructions file, local
repository without remote); assign the run id; append to the type's ledger with the type, arm,
kit version, commit, tree hash, and the two status fields. For SRE the workspace keeps the SRE
paths (state file in `assessment/sre/`, findings and questions in `assessment/`), with the
context findings in the writable `findings/`.
*Done when:* run ids never repeat within a ledger; a reused id refuses; working copies match the
manifest when created; a run of one type cannot be prepared from the other type's manifest.
Extend the 2.4 eligibility gate. Interrupt preparation before and after registration and before
ledger publication. Every workspace with client data remains discoverable by purge-check.

**3.2a Runner environment isolation (M).** In `tools/replay_environment.py`, check the
runner's environment, agent configuration and access to data outside the workspace.
Use a server configuration adapter per supported agent tool. Require the person's
network attestation for the approved model endpoint without making network requests.
*Done when:* offline tests reject a credential variable or file, a configured client server,
a Git remote, another mounted repository, agent memory or session data, and missing
attestation. For either assessment, reject access to either reference folder or D14
`reference-evidence.yml` index, any earlier run, or any part of the other type's store.
Test combined snapshots, runs and reports separately. Use synthetic paths and data.

**3.2b Prepared workspace integrity (M).** In `tools/replay_workspace.py`, compare the
workspace with trusted expectations derived from the manifest and the arm commit.
Keep store access outside the runner. Check the kit and read-only inputs without
altering their contents. Verify working copies, supplied and context findings, and
rendered instructions. Allow only the replay block and stage 4 draft change in state.
*Done when:* offline tests for observability, SRE and combined fixtures reject writable
inputs or kit files, unexpected changes, missing or extra files, unsafe links, stale
outputs, a wrong assessment and any additional state change.

**3.2c Integrate preflight with launch (S).** The coordinator connects both checks to
`preflight()` in `tools/replay_lifecycle.py` under the engagement lock. Both checks
return a tuple of safe refusal reasons, empty on success. Neither module can start a
worker or write the ledger. Record the result and network attestation for the run.
*Done when:* test each planted violation above through launch, including both D14
indexes. Refusals, missing results and errors leave the run `prepared` with no launch
marker or worker. Only allow launch after both checks pass for the same runner and
workspace and retention is rechecked. Exercise success with a stub and verify that
withdrawal, stop and watchdog tests still pass. Collection waits for this integration.

**3.3a Instructions template and adapter renderer (S).** Create `templates/replay-instructions.md`
and a standalone renderer. Document its interface for 3.3b. Keep stage prompts, references and rules unchanged.
*Done when:* offline tests cover every adapter row, gate command and path for both types, reject
unknown types, leave no placeholders and match the stage 4 golden prompts byte for byte.

**3.3b Integrate instructions with prepare (S).** Use the 3.3a renderer in the 3.1 workspace
with the adapter table, its paths and gate command filled per type by `prepare`; no change to any
stage prompt, reference or rule file.
*Done when:* the assembled stage 4 prompt is byte-identical with and without a replay for both
types, `prompt.sh 4` and `prompt.sh --assessment sre 4` (golden test); the files the SRE prompt
binds without appending (`sre/agent/reference/stage-4-reference.md`,
`tools/agent/reference/evidence-sources.md`) are byte-identical in the workspace's kit and at the
arm's commit; the template states every row of the adapter table, for each type.

**3.4a Collect outputs (M).** Collect only known output paths for the type, including the
context copies and state needed for 3.4b.2b before workspace deletion. Preserve the
execution outcome in its ledger, including blocked. Publish outputs before marking collected
and deleting the workspace. Keep registration until deletion succeeds.
*Done when:* refuse symlinks, traversal and unknown files. A blocked run collects as blocked.
Interrupt publication and retry without duplicates or loss. Expiry during collection stops
processing, leaves no partial result marked collected and keeps remaining paths discoverable.

**3.4b.1 Comparison engine (M).** Implement D6 in `tools/replay_comparison.py` using
in-memory inputs. Compare questions by shared Q-ID and checks by kind, source, query
or path, and purpose. Document the API for 3.4b.2a in the module.
*Done when:* `tools/tests/test_replay_comparison.sh` covers both types and the combined
fixture. Re-asking an open question records one event with its original ID and the run's
wording, even if the other type opened it or the run also lists it in its state. New IDs
follow the highest shared ID. Compare only with the selected type's frozen catalogs.
An exact match wins over a compatible incomplete entry. The latter alone gives
"comparability unknown", as does an unreadable catalog. A valid empty catalog or a known
difference in every entry gives "new". Never infer missing fields.

**3.4b.2a Parse comparison inputs (M).** In `tools/replay_comparison_inputs.py`, parse
file contents in memory for the 3.4b.1 engine. Document the API for 3.4b.2b. This work
can proceed alongside 3.4a because the caller supplies the contents.
*Done when:* `tools/tests/test_replay_comparison_inputs.sh` exercises D6 for observability,
SRE and combined fixtures. Read the full shared input question index, the run's questions
and its own state. Distinguish unchanged questions from re-asks. Preserve IDs, wording
and order, deduplicate state mentions through the engine and allocate new IDs after both
types' questions. Parse all four Would check columns and only explicit fields from the
selected type's catalogs, including SRE inventory and `sre/stage-3-gap.md`. Test exact
matches, compatible incomplete entries, precedence, known differences, unreadable and
valid empty catalogs, and matches present only in the other type's catalog.

**3.4b.2b Integrate comparison with collected outputs (M).** Read the outputs of 3.4a
and the frozen inputs at the shared questions path and the type's own paths. Pass the
contents to 3.4b.2a, run 3.4b.1 and publish the comparison results for 3.5b.
Use the ledger for the outcome even when notes disagree.
*Done when:* the 3.4b.1 and 3.4b.2a cases pass through collection for all three fixtures. Test exact,
incomplete and unreadable SRE inputs in `sre/stage-3-gap.md`. A check found only in the
other type's catalog is new. Confirm cross-type re-asks and new IDs against the shared
questions file. Compare context findings with the manifest by original ID. Record changed
or dropped context, including an edit naming the SRE model, without reclassification.

**3.5a Offline runner smoke test through launch (S).** Exercise snapshot → verify →
eligibility → prepare → launch through the real command interfaces. Substitute only the
site adapter in test code. Use real preflight, per-run attestation, locks and the watchdog.
*Done when:* observability, SRE and combined fixtures run offline with a synthetic worker.
Check type isolation, expected outcomes including blocked, ledger and preflight records,
output paths and worker termination. Let 3.5b continue from the finished workspace before
test cleanup. This part depends on 3.2c and can run alongside 3.4b.2b.

**3.5b Offline smoke test through collection and comparison (S).** Extend the 3.5a flow
through the real collect command with the comparison from 3.4b.2b.
*Done when:* all three fixtures reproduce expected outcomes, per-type ledger entries,
published outputs and comparison results without network access. Verify blocked outcomes,
type isolation, collection status, workspace removal and worker termination. Preserve the
collected input contract for 4.2b.2. Keep the full report checks in 5.6.

## Epic 4. Comparison

**4.1 Finding reader (M).** Read the unit ids (function ids for observability; for SRE the `S-`
ids that are rows of the frozen catalogue), `E-` ids under *What we see*, severity, dimension
and model from finding files, reusing `recordcheck.py`'s parsing and `harness-metrics.py`'s
reading of the Model line. The Model line is descriptive: which findings are read comes from
the manifest's identities and the attribution record.
*Done when:* the findings of all three fixtures read as expected; a finding without `E-` ids is
reported malformed in both types; an SRE finding that cites only `B-` or `T-` rows has no `E-`
set and is malformed; an `S-` id not in the catalogue is listed and gives no unit; a
dimension-wide SRE finding has no unit; a tier-2 service's `S-` id is a unit like a tier-1's.

**4.2a Grouping algorithm and fixture tests (M).** Build a pure module on the 4.1 reader. Evidence ids qualified by provenance; edges by the two rules; connected
components; the shape table; flags; the accounting invariant; no scores, no tie-breaking. Before
this story, the fixture gains a run whose own `E-4xx` ids collide with the reference's.
*Done when:* every shape and flag appears in the tests, for each type; random orderings of the
inputs give the same groups; the invariant holds on every fixture; matching stage 4 ids, or stage
4 entries that describe the same check, never create an edge by themselves; findings that also
share evidence from the frozen input still join through it; SRE findings sharing an `S-` id and
one input `E-` id join by rule 1, and different services on the same evidence join by rule 2
with "unit differs"; in the combined fixture every group holds only findings of the replayed
type's population, an SRE finding naming observability dimension 8 is grouped in the SRE replay
with "model differs" where it applies, and an `E-` id from the other type's catalogs, or one a run
defines that the input also defines, is `unresolved:` and joins nothing.

**4.2b.1 Render per-run groups in memory (S).** Use 4.2a groups and 4.3a decision cells
to render the Markdown for `groups/RUN-ID.md` for one assessment type, run and arm.
Show findings, flags, unknown services, reference eligibility and verdict. Leave decision
cells empty for each reference and each genuinely new replay finding.
*Done when:* all shapes render deterministically under reordering, including three cells
for a three-reference merge. Check exact membership on each side and isolation between
types and runs. Keep file access in 4.2b.2 and decision read-back in 4.3b.

**4.2b.2 Integrate grouping with collected runs (S).** Use the verified 2.6 index for reference-local IDs. Extend the 2.4 frozen gate in `group`.
Use the ledger and collected outputs from 3.5b with 4.2a and the 4.2b.1 renderer. Publish deterministic
groups separately by type, run and arm for 4.3b.
*Done when:* missing or changed frozen inputs refuse. All three fixtures reproduce 4.2a's
shapes, flags, provenance decisions and accounting under input reordering.

**4.3a Adjudication engine (S).** Use 4.2a groups and reference metadata in memory.
In `tools/replay_adjudication.py`, build one human decision cell per reference finding
and per genuinely new replay finding. Validate decisions by kind, track sample IDs and
counts, and document the API for 4.3b. Keep supplied status by original ID.
*Done when:* `tools/tests/test_replay_adjudication.sh` covers all shapes, including a
merge of two confirmed and one refuted finding with three distinct cells. Reject invalid
or duplicate decisions. Preserve unreviewed cells. Check deterministic results and
isolation across sides, types and runs. Leave scoring to 4.4a.

**4.3b Integrate the adjudication sheet (S).** Use 4.3a with the verified groups from
4.2b.2. Render the sheet and read back decisions and sample membership for 4.4b.2.
*Done when:* cells of each kind, unreviewed entries and sampled IDs and counts round-trip
for both types and the combined fixture. Keep types, arms and runs separate. Refuse
invalid or duplicate decisions and verify the three-cell merge through the sheet.

**4.4a Report engine (M).** Compute FR15 from 4.3a reviews and explicit metadata in
`tools/replay_report.py`. Document the in-memory inputs and outputs for 4.4b.1 and 4.4b.2.
*Done when:* synthetic tests cover the reference and replay counts, agreement with
"not measured" (supplied findings outside the
denominator and listed apart), sample share and lower bound, per arm
over completed runs, blocked and failed runs beside, median and range, the historical label
without a baseline arm. Test stopped runs, differences of medians, new findings, repeated
refuted claims, would ask and would check. Test the supplied, context, unresolved and
per-type cases below before connecting the engine to files.

**4.4b.1 Report Markdown (S).** Render 4.4a results in memory in
`tools/replay_report_markdown.py`. Document the API for 4.4b.2.
*Done when:* tests with real engine output cover both types, all FR15 fields and the grouping
threshold, including historical, sampled and unmeasured cases. Reordering preserves the output.
Preserve text safely and keep supplied, context and unresolved findings separate. Describe
model counts without inference. Leave scoring unchanged.

**4.4b.2 Report integration (M).** Read validated decisions and samples from 4.3b, run ledgers
and comparison outputs. Use 4.4a and 4.4b.1 to render and publish per-type reports for 5.1.
*Done when:* each FR15 case from 4.4a has a fixture and an expected report; supplied findings kept, changed
and dropped are each tested, including a changed supplied finding left alone in its group, which
is not counted as new; stopped runs are counted beside blocked and failed ones; the report never
states significance; the report names its type, and the combined fixture gives two reports with
no figure over both, each listing its context findings changed or dropped and its unattributed
findings as "provenance unresolved", outside agreement and the discovery measures, and counting
findings by Model line as description only.

## Epic 5. Integration

**5.1 Measures (S).** `harness-metrics.py` prints a `replay` section and JSON key from the ledgers
and the reports, one entry per type.
*Done when:* the engagement's own output is byte-identical with and without a replay, for an SRE
engagement and a combined one too; the combined fixture prints `replay.observability` and
`replay.sre` apart, and nothing summed over both.

**5.2 Packaging and the kit (S).** `package.sh` refuses `replay/` paths and the store path;
release, export and init scripts ignore `replay/`.
*Done when:* the engagement's original deliverables still package with a replay present; the
canary written at snapshot time is found only in the store.

**5.3a Method page and SOW clause (S).** `method/agent-replay.md`; a pointer from
`method/agent-data-handling.md`; an optional clause in `templates/sow.md` naming every field of
the retention record.
*Done when:* guardrails and the PDF build pass; the page states what a replay does not measure,
and that each assessment type is replayed and reported apart. Check every retention field
against the schema and distinguish planned features from available behavior.

**5.3b Final documentation verification (S).** Check 5.3a against the completed workflow
from 5.6 and the packaging rules from 5.2.
*Done when:* correct any discrepancies in the method page, data handling link and optional
SOW clause. Verify retention fields and separate reporting on the combined fixture.
Guardrails and the PDF build pass.

**5.4 Fixture engagement (M).** A test script that builds a fictional engagement repository with
stages 1 to 4 confirmed, a re-opened stage, a retention decision, supplied findings and
reference findings of every verdict; stub agent outputs for both arms.
*Done when:* the full flow from snapshot to report runs in `test-tools.sh` without network.
Built first: every other story's tests use it.

**5.5 Fixture engagements for SRE and the combined format (M).** Construction and ground truth
only; the flow over them is 5.6. The same builder, with its fixed author, dates and git
configuration, builds two more engagements; the observability build stays byte-identical, which
its test checks. Each new engagement has its own ground truth, as 5.4 has: `reference.yml` (per
finding its provenance, class, eligibility, verdict and supplied status), the input and reference
attribution records a person would write, and stub runs for both arms, checked against their files by the fixture's
own checker.
- **SRE alone,** the same fictional company: SRE stages 1 to 4 confirmed in
  `assessment/sre/`, a re-opened stage, `S-`, `T-` and `B-` rows (one `B-` *not measured*, one
  tier-2 service), supplied findings, reference findings of every verdict; findings that share an
  `S-` id and one input `E-` id, different services on the same evidence, a finding on the tier-2
  service, a dimension-wide finding with no `S-`, an `S-` id that is not in the catalogue, and a
  finding that cites only `B-` rows (malformed).
- **Combined, in sequence:** the observability engagement of 5.4, then the SRE type set up after
  its stage 4 is confirmed (`scope.combined: true` in both state files), SRE stages 1 to 4, and a
  leave decision naming both types (the tests also write a record listing observability alone,
  for RT15). At the SRE input: observability findings produced by its stage 4 (context), the supplied
  F-001 and F-002, which a person wrote outside both stage 4s (unattributed; the input
  attribution record attributes them to observability, so they are context), and the observability stage 4 notes. Between the SRE input
  and reference: an SRE stage 4 finding on alerts naming observability dimension 8 (SRE
  provenance, in the SRE reference); observability stage 4 re-opened while SRE stage 4 drafts, and
  one finding added then (both drafting: unattributed; the reference attribution record
  attributes it to SRE), and one more added then and left `unresolved`; a
  finding with no Model line added by SRE stage 4 (SRE provenance); a review file named by both
  state files on a tag of its own, for RS23. An SRE stub run re-asks Q-03, which the observability
  type opened and left open. SRE stage 4 ids continue the engagement's `E-4xx`
  block, and one SRE finding cites an observability `E-1xx` id. The side branch forked before the
  SRE set-up is built by the test on these commits' trees, as 2.1's tests build theirs, so the
  main line stays valid.
*Done when:* both builds are deterministic; the observability build's commits are unchanged; the
fixture checker passes on the ground truth and fails on broken copies of it. Built before 2.5,
whose tests use it.

**5.6 SRE and combined end to end (M).** The full flow, snapshot to report and measures, on the
fixtures of 5.5, in `test-tools.sh` without network.
*Done when:* the SRE engagement and each type of the combined one run from snapshot to the
`replay` section of `harness-metrics.py`, and every value of the ground truth is reproduced: the
classes, the attribution, the groups, the reports per type and the two entries of the measures.
Runs after 5.1.

## Epic 6. Pilot (phase 6, in the engagement's repository)

**6.1 First real run (L).** On the pilot engagement, with the leave recorded and an isolated
runner. Before launch, record the review time budget, minimum reviewed share, acceptable
variation across repeats, ambiguity threshold and what improvement would justify reuse.
Run snapshot, eligibility, both arms three runs each, grouping, adjudication, report. Record
finding counts, the reviewed share, the person's hours (NFR4) and every harness note.
*Done when:* the report exists in the store, the kit's lessons are written without client names,
the report compares results with the predeclared criteria and records a reuse decision,
and the store is purged on its date.

## Replay 0.25.0 review queue

Keep the original grouping and report reproducible. A suggestion gives a reviewer another
pair to inspect. It cannot establish common evidence, change a decision or award agreement.
Use synthetic data for development. The engagement owner keeps all review material in the
authorized store, including suggestions, extracted terms and the key to a blind review.

| Story | Depends on | Acceptance check |
| --- | --- | --- |
| [4.5 Alternative matches](https://github.com/bogomazov-us/observability-assessment/issues/229) | #154 | Rank other groups within one run, including isolated findings. Explain the matches and retain ties. |
| [4.6 Additional gap citations](https://github.com/bogomazov-us/observability-assessment/issues/230) | #145 | Locate valid SRE gap IDs by section and distinguish citations inside the current extraction boundary. |
| [4.7 Composite matches](https://github.com/bogomazov-us/observability-assessment/issues/231) | #229, #230 | Show multiple fragments together with their provenance. Keep competing links visible. |
| [4.8 Rejected links](https://github.com/bogomazov-us/observability-assessment/issues/232) | #229, #230 | Trace the strict evidence, service, overlap and gap checks for each proposed link. |
| [4.9 Novelty review](https://github.com/bogomazov-us/observability-assessment/issues/233) | #231, #232 | Validate the run and retention before building a separate queue. Include possible duplicates among new findings and preserve the original records. |
| [Release 0.25.0](https://github.com/bogomazov-us/observability-assessment/issues/234) | #233 | Verify the complete offline path and compatibility with earlier reports before tagging. |
| [6.2 Repeat blind review](https://github.com/bogomazov-us/observability-assessment/issues/235) | #234 | Use verified retained outputs without another generation. Hide arms and earlier decisions, include controls, time the review and report both sets of results separately. |

The pilot follow-up starts from an authorized retained collection. It must happen before
expiry. Closing the earlier pilot after its deletion check is a separate obligation.

## Delivery tracker

Check the [live board](https://github.com/orgs/bogomazov-us/projects/1/views/2) before starting work.
Follow the [session claim procedure](../board.md). Track blockers in [GitHub Issues](https://github.com/bogomazov-us/observability-assessment/issues?q=is%3Aissue+Replay+in%3Atitle).
Use the session prompts for [4.1](../prompts/4.1.md) and [5.2](../prompts/5.2.md).
Mark merged only after merge.
Dependencies govern integration. Independent readers, templates and fixture tests can be drafted
earlier. Coordinate edits to shared CLI code and test registration through one owner at a time.

Merged through [2.4 (#142)](https://github.com/bogomazov-us/observability-assessment/pull/142)
in order: 5.4 → 1.1 → 2.1 → 2.2 → 1.1 follow-up → 5.5 → 2.5 → 2.3 → 2.4.

| Story | Depends on | Status at handoff / owner / PR |
|---|---|---|
| [#143](https://github.com/bogomazov-us/observability-assessment/issues/143) · 2.4 Eligibility | 2.3 | Merged · [#142](https://github.com/bogomazov-us/observability-assessment/pull/142) |
| [#144](https://github.com/bogomazov-us/observability-assessment/issues/144) · 1.2a Withdrawal and inventory | [#143](https://github.com/bogomazov-us/observability-assessment/issues/143) · 2.4 engagement lock | Merged · [#166](https://github.com/bogomazov-us/observability-assessment/pull/166) |
| [#145](https://github.com/bogomazov-us/observability-assessment/issues/145) · 4.1 Finding reader | 2.3, 5.5 | Merged · [#164](https://github.com/bogomazov-us/observability-assessment/pull/164) |
| [#146](https://github.com/bogomazov-us/observability-assessment/issues/146) · 5.2 Packaging | 2.3 | Merged · [#165](https://github.com/bogomazov-us/observability-assessment/pull/165) |
| [#172](https://github.com/bogomazov-us/observability-assessment/issues/172) · 2.6 Reference evidence index | 1.2a, 2.4 | Merged · [#178](https://github.com/bogomazov-us/observability-assessment/pull/178) |
| [#147](https://github.com/bogomazov-us/observability-assessment/issues/147) · 3.1 Prepare | 2.4, 1.2a | Merged · [#179](https://github.com/bogomazov-us/observability-assessment/pull/179) |
| [#169](https://github.com/bogomazov-us/observability-assessment/issues/169) · 3.3a Instructions and renderer | 2.3 | Merged · [#171](https://github.com/bogomazov-us/observability-assessment/pull/171) |
| [#148](https://github.com/bogomazov-us/observability-assessment/issues/148) · 3.3b Prepare integration | 3.1, 3.3a | Merged · [#191](https://github.com/bogomazov-us/observability-assessment/pull/191) |
| [#149](https://github.com/bogomazov-us/observability-assessment/issues/149) · 1.2b Lifecycle | 1.2a, 3.1 | Merged · [#192](https://github.com/bogomazov-us/observability-assessment/pull/192) |
| [#194](https://github.com/bogomazov-us/observability-assessment/issues/194) · 3.2a Runner environment isolation | [#147](https://github.com/bogomazov-us/observability-assessment/issues/147) · 3.1, [#149](https://github.com/bogomazov-us/observability-assessment/issues/149) · 1.2b | Merged · [#197](https://github.com/bogomazov-us/observability-assessment/pull/197) |
| [#195](https://github.com/bogomazov-us/observability-assessment/issues/195) · 3.2b Prepared workspace integrity | [#147](https://github.com/bogomazov-us/observability-assessment/issues/147) · 3.1, [#149](https://github.com/bogomazov-us/observability-assessment/issues/149) · 1.2b | Merged · [#198](https://github.com/bogomazov-us/observability-assessment/pull/198) |
| [#150](https://github.com/bogomazov-us/observability-assessment/issues/150) · 3.2c Integrate preflight with launch | [#147](https://github.com/bogomazov-us/observability-assessment/issues/147) · 3.1, [#149](https://github.com/bogomazov-us/observability-assessment/issues/149) · 1.2b, [#194](https://github.com/bogomazov-us/observability-assessment/issues/194) · 3.2a, [#195](https://github.com/bogomazov-us/observability-assessment/issues/195) · 3.2b | Merged · [#199](https://github.com/bogomazov-us/observability-assessment/pull/199) |
| [#151](https://github.com/bogomazov-us/observability-assessment/issues/151) · 3.4a Collection | [#150](https://github.com/bogomazov-us/observability-assessment/issues/150) · 3.2c, [#148](https://github.com/bogomazov-us/observability-assessment/issues/148) · 3.3b | Merged · [#202](https://github.com/bogomazov-us/observability-assessment/pull/202) |
| [#180](https://github.com/bogomazov-us/observability-assessment/issues/180) · 3.4b.1 Comparison engine | 5.4, 5.5 | Merged · [#183](https://github.com/bogomazov-us/observability-assessment/pull/183) |
| [#200](https://github.com/bogomazov-us/observability-assessment/issues/200) · 3.4b.2a Parse comparison inputs | [#180](https://github.com/bogomazov-us/observability-assessment/issues/180) · 3.4b.1 | Merged · [#203](https://github.com/bogomazov-us/observability-assessment/pull/203) |
| [#152](https://github.com/bogomazov-us/observability-assessment/issues/152) · 3.4b.2b Comparison integration | [#151](https://github.com/bogomazov-us/observability-assessment/issues/151) · 3.4a, [#180](https://github.com/bogomazov-us/observability-assessment/issues/180) · 3.4b.1, [#200](https://github.com/bogomazov-us/observability-assessment/issues/200) · 3.4b.2a | Merged · [#206](https://github.com/bogomazov-us/observability-assessment/pull/206) |
| [#204](https://github.com/bogomazov-us/observability-assessment/issues/204) · 3.5a Offline runner through launch | [#150](https://github.com/bogomazov-us/observability-assessment/issues/150) · 3.2c | Merged · [#207](https://github.com/bogomazov-us/observability-assessment/pull/207) |
| [#153](https://github.com/bogomazov-us/observability-assessment/issues/153) · 3.5b Offline collection and comparison | [#152](https://github.com/bogomazov-us/observability-assessment/issues/152) · 3.4b.2b, [#204](https://github.com/bogomazov-us/observability-assessment/issues/204) · 3.5a | Merged · [#208](https://github.com/bogomazov-us/observability-assessment/pull/208) |
| [#168](https://github.com/bogomazov-us/observability-assessment/issues/168) · 4.2a Grouping algorithm | 4.1 | Merged · [#173](https://github.com/bogomazov-us/observability-assessment/pull/173) |
| [#209](https://github.com/bogomazov-us/observability-assessment/issues/209) · 4.2b.1 Render per-run groups | [#168](https://github.com/bogomazov-us/observability-assessment/issues/168) · 4.2a, [#181](https://github.com/bogomazov-us/observability-assessment/issues/181) · 4.3a | Merged · [#211](https://github.com/bogomazov-us/observability-assessment/pull/211) |
| [#154](https://github.com/bogomazov-us/observability-assessment/issues/154) · 4.2b.2 Group collected runs | 2.4, 2.6, 4.1, 3.5b, 4.2a, [#209](https://github.com/bogomazov-us/observability-assessment/issues/209) · 4.2b.1 | Merged · [#214](https://github.com/bogomazov-us/observability-assessment/pull/214) |
| [#181](https://github.com/bogomazov-us/observability-assessment/issues/181) · 4.3a Adjudication engine | [#145](https://github.com/bogomazov-us/observability-assessment/issues/145) · 4.1, [#168](https://github.com/bogomazov-us/observability-assessment/issues/168) · 4.2a | Merged · [#184](https://github.com/bogomazov-us/observability-assessment/pull/184) |
| [#155](https://github.com/bogomazov-us/observability-assessment/issues/155) · 4.3b Sheet integration | [#154](https://github.com/bogomazov-us/observability-assessment/issues/154) · 4.2b.2, [#181](https://github.com/bogomazov-us/observability-assessment/issues/181) · 4.3a | Merged · [#217](https://github.com/bogomazov-us/observability-assessment/pull/217) |
| [#185](https://github.com/bogomazov-us/observability-assessment/issues/185) · 4.4a Report engine | [#181](https://github.com/bogomazov-us/observability-assessment/issues/181) · 4.3a | Merged · [#189](https://github.com/bogomazov-us/observability-assessment/pull/189) |
| [#212](https://github.com/bogomazov-us/observability-assessment/issues/212) · 4.4b.1 Report Markdown | [#185](https://github.com/bogomazov-us/observability-assessment/issues/185) · 4.4a | Merged · [#213](https://github.com/bogomazov-us/observability-assessment/pull/213) |
| [#156](https://github.com/bogomazov-us/observability-assessment/issues/156) · 4.4b.2 Report integration | [#155](https://github.com/bogomazov-us/observability-assessment/issues/155) · 4.3b, [#185](https://github.com/bogomazov-us/observability-assessment/issues/185) · 4.4a, [#212](https://github.com/bogomazov-us/observability-assessment/issues/212) · 4.4b.1 | Merged · [#218](https://github.com/bogomazov-us/observability-assessment/pull/218) |
| [#157](https://github.com/bogomazov-us/observability-assessment/issues/157) · 5.1 Measures | [#156](https://github.com/bogomazov-us/observability-assessment/issues/156) · 4.4b.2 | Merged · [#219](https://github.com/bogomazov-us/observability-assessment/pull/219) |
| [#158](https://github.com/bogomazov-us/observability-assessment/issues/158) · 5.6 Full offline cycle | 5.1, 3.5b | Merged · [#220](https://github.com/bogomazov-us/observability-assessment/pull/220) |
| [#186](https://github.com/bogomazov-us/observability-assessment/issues/186) · 5.3a Method and SOW | [#144](https://github.com/bogomazov-us/observability-assessment/issues/144) · 1.2a, [#146](https://github.com/bogomazov-us/observability-assessment/issues/146) · 5.2 | Merged · [#188](https://github.com/bogomazov-us/observability-assessment/pull/188) |
| [#159](https://github.com/bogomazov-us/observability-assessment/issues/159) · 5.3b Final documentation verification | [#158](https://github.com/bogomazov-us/observability-assessment/issues/158) · 5.6, [#146](https://github.com/bogomazov-us/observability-assessment/issues/146) · 5.2, [#186](https://github.com/bogomazov-us/observability-assessment/issues/186) · 5.3a | [Live status](https://github.com/orgs/bogomazov-us/projects/1/views/2) |
| [#160](https://github.com/bogomazov-us/observability-assessment/issues/160) · 0.24.0 | All stories in epics 1–5 merged, CI green | Explicit tag approval required |
| [#161](https://github.com/bogomazov-us/observability-assessment/issues/161) · 6.1 Pilot | 0.24.0, recorded leave and isolated runner | Engagement repository only |

Planning estimate for one developer including review: 5–7 weeks before the pilot.
