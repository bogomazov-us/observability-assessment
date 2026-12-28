# Changelog

What changed in each release, for someone who used the previous one. The release notes on
GitHub are taken from the section of the tagged version.

## Unreleased

## 0.28.1 — 2026-12-27

- For Replay-enabled assessments, `prompt.sh --replay DIR 4` verifies a clean,
  committed stage 3 and records its commit and tree before issuing the first
  findings prompt. Combined assessments check both types together. Prepare both
  prompts before starting either type. See the [operator checklist](./method/agent-replay.md#before-the-original-stage-4).

## 0.28.0 — 2026-12-27

- **Diagnostic Traceability.** Follow a customer journey from a failing business function
  to its signal, indicator, threshold, response owner and runbook. The
  [interactive grocery store](./example/journey-health.html) works offline and shows nine
  scenarios, including an open payment alert with too few order samples.
- [Spec lint](./tools/speclint.md#diagnostic-coverage) measures verified critical paths
  with `--diagnostics`. Use `--diagnostic-ready` to require a complete snapshot.
  Existing specs can still be assessed without the optional diagnostic section.
- The [worked example](./example/worked-example.md#diagnose-a-payment-timeout) distinguishes
  a refusal from a timeout. The templates and Observability prompts separate ownership,
  delivery and acknowledgement evidence from maturity scoring.

## 0.27.0 — 2026-12-27

- Trace a service status through a customer journey and a business function to the
  metric or alert that explains it. The [worked example](./example/worked-example.md#from-a-service-to-a-metric)
  covers purchases, delivery changes and cancellations at a fictional grocery store.
- The [dashboard template](./templates/spec-set/dashboards.md) defines how to handle
  threshold boundaries, low traffic, stale readings and open alerts. The
  [stage checks](./templates/golden-journey-proof.md#journey-status-checks) cover
  missing data during an incident and recovery afterwards.
- Observability stage 2 maps customer goals to functions and measures. Stage 3 checks
  dashboard claims against evidence when journey health is in scope.

- The [README](./README.md) walks through the fictional checkout assessment and shows
  the report, maturity profile and five-week roadmap.

## 0.26.0 — 2026-12-22

- The [SRE findings prompt](sre/agent/stage-4-findings.md) preserves
  the agreed scope and pass conditions for availability, recovery and
  backup alerts. It checks for repeated claims before assigning new IDs
  and keeps separate actions when owners or failure modes differ.
- [Replay](tools/replay.md) adds an optional offline `review-report`
  workflow. Two reviewers assess the same blinded tasks. A person resolves
  disagreements, checks controls and samples agreements before sign-off.
  The audit distinguishes inspected rows from accepted consensus and records
  human time or an explicit missing measurement.
- The separate v2 report compares two reviews of the same retained runs.
  It shows detection alongside strict agreement and separates support from
  novelty. The original report, decisions and schema-1 queue stay unchanged.
  Existing users can continue with the original reporting workflow.

## 0.25.0 — 2026-12-22

- [Replay](tools/replay.md) adds an offline `review-queue` command for a
  second human review of completed runs. It checks the frozen inputs, stored
  outputs and original group sheets, then writes a separate packet and a
  private key. Check free text for identifiers before sharing a blind copy.
  Earlier answers, receipts and scores stay unchanged.
- Reviewers can inspect alternative matches outside the original group,
  compare several fragments together and check whether a new finding
  overlaps an existing one. Each link explains the strict evidence, service
  or function, and gap checks. Additional SRE gap citations include their
  section and line. Suggestions never award agreement.
- For a collection made entirely with controller 0.24.3, use
  `review-queue --receipt-format 0.24.3` to verify its original receipts.
  The default remains the current format. No model call is required.

## 0.24.4 — 2026-12-21

- [Replay](tools/replay.md) counts check tables introduced by the bold label
  `**Would check.**`, including when a sentence follows the label. Use one
  controller version throughout a comparison since the recorded counts can change.

## 0.24.3 — 2026-12-21

- [Replay](tools/replay.md) recognizes questions explicitly left open with a
  partial answer and accepts two dated labels for asking again. A recorded
  decision still closes the question. Keep the original controller for any
  comparison already in progress.

## 0.24.2 — 2026-12-20

- **[Replay](tools/replay.md)** counts checks under numbered Would check headings
  and accepts a re-ask label on an open question. SRE comparisons keep dimension
  numbers followed by a parenthetical note. Shared input evidence and a single
  matching stage 3 gap can bring additional SRE candidates into the same review group.
  Replay instructions clarify how to cite frozen evidence without redefining it.
- Finish existing collections and reviews with their original controller version.
  Recomputed receipts and review sheets can differ under these rules. Replay
  refuses mismatches and leaves published records intact.

## 0.24.1 — 2026-12-20

- **[Replay](tools/replay.md)** accepts a custom facts ledger with `snapshot --facts PATH`,
  empty `findings/.gitkeep` files and numbered evidence catalogues with a short introduction.
  Historical SRE runs use the references available in v0.16.0 and recognize the dimension
  stated immediately before the model in older findings.

## 0.24.0 — 2026-12-20

- **[Stage 4 replay](method/agent-replay.md)** now compares collected runs with
  confirmed findings. Use `group` for human review, then `report` for agreement
  and changes by harness version. Reports and harness metrics keep observability
  and SRE separate, including in combined engagements. Draft and final packages
  exclude replay paths, recorded stores and registered workspaces.

- **Before your first run**, record permission to retain the evidence and set a
  deletion date. Use a fresh snapshot with a version 3 manifest. Earlier development
  snapshots lack the required reference evidence index and cannot be upgraded in place.
  See the [replay instructions](tools/replay.md) for setup, withdrawal and deletion.

- **Review and measures.** Wait for the watchdog to finish. Run `collect` for
  completed, blocked and failed runs. Stopped runs are discarded. In the sheets
  produced by `group`, record decisions and sample membership. Run `report` to publish
  the results. `harness-metrics.py` shows them under `replay` separately from the
  engagement's own measures. Agreement describes how closely a run reproduces the
  reviewed findings under restricted evidence.

- **Replay launch preflight (3.2)** checks the runner environment and prepared
  workspace before starting a worker. Launch now requires the site adapter and
  per-run network attestation. The run ledger records the result. See
  [Runner lifecycle](tools/replay.md#runner-lifecycle).

- **Tests: a fictional engagement for replay** (backlog 33, story 5.4):
  `tools/tests/fixtures/replay/build.sh` builds a git repository whose tags mark the input and
  the reference of stage 4, a re-opened stage on each side, the leave and its withdrawal; stub
  outputs of two runs per arm give every grouping shape; `reference.yml` records each reference
  finding's eligibility, verdict and supplied status, and the agreement denominator.
  `tools/tests/test_replay_fixture.sh` checks it. No tool changes.
- **Tests: SRE and combined engagements for replay** (backlog 33, story 5.5): the same builder,
  with `--engagement sre` or `--engagement combined`, builds two more fictional engagements. The
  SRE one has SRE stages 1 to 4 at the kit's SRE paths (`assessment/sre/`), a tier-2 service, a
  baseline number not measured, supplied findings and reference findings of every verdict, and
  SRE stage 4 re-opened after its reference. The combined one is the observability engagement up
  to its stage 4 confirmation, then the SRE type set up in sequence, with the observability
  findings as context, findings written while both stage 4s were drafting (one attributed to SRE,
  one left unresolved), an SRE finding naming observability dimension 8, and a review file both
  state files name on a tag of its own. Each has its ground truth (`reference.yml`, and for the
  combined one the input and reference attribution records) and stub runs for both arms, checked
  by `check_sre_fixture.py`, which keeps a person's claim, resolution and context evidence apart
  per finding, qualifies each `E-` id as input, side-local (the side's own stage 4 catalog) or
  unresolved (an id both the input and the side's stage 4 catalog define is unresolved), excludes
  per side (a run's own new id is never excluded for a later historical number), reads open questions from the shared questions file, and refuses an attribution row
  for a finding the history settles and a key given twice. The observability build is unchanged: its commits are pinned in
  `observability-refs.yml`. Tests: `tools/tests/test_replay_sre_fixture.sh`. No tool changes.
- **Replay retention record and check** (backlog 33, story 1.1; new `tools/replay.py`,
  `tools/replay.md`, `schemas/replay-retention.schema.yml`): `replay.py retention` checks
  `replay/retention.yml` and refuses, each reason with its id (RT01 to RT14), a missing record,
  a key given twice, a field missing, empty or malformed, an unknown field, a `decision_ref`
  absent from the register or listed twice, a day after `delete_by` (inclusive, UTC, the
  clock's date, which no option or variable changes), a filled `withdrawn_ref`, a store that is
  relative, overlaps the engagement repository (git's top level) or, resolved, is not the
  recorded one, and a folder outside any git repository. `require_retention()` is the check
  every processing command runs first, with no override, and returns the canonical store;
  stopping a run and checking a purge are exempt from expiry and withdrawal (story 1.2).
  `tools/stagegate.py` is unchanged in
  behaviour: its register reading (`parse_decisions`) and lookup (`register_lookup`) are split
  out so the replay resolves `decision_ref` by the gate's own rules.
  Tests: `tools/tests/test_replay_retention.sh`, on the fixture engagement.
- **Replay retention: the types the leave covers** (backlog 33, the follow-up to story 1.1 for
  D13): `replay/retention.yml` may name `assessments`, a non-empty list of `observability`
  and/or `sre`, each once, and `cross_type_context`, true or false. A record without them reads
  as observability only, without shared context. A list that is empty, null, not a list, or holds
  an unknown or repeated type, and a `cross_type_context` that is not a boolean, refuse (RT04).
  `check_retention()` and `require_retention()` take the command's type and refuse a type the
  leave does not cover (RT15, new); `snapshot` requires permission for the selected type, and
  `processing=False` (stop, purge-check) never checks the type. `retention` names the types
  covered and whether shared context is. The schema has both fields.
  Tests: `tools/tests/test_replay_retention.sh`.
- **Replay boundary checks** (backlog 33, story 2.1): `replay.py snapshot --input-commit A
  --reference-commit B --reason-input … --reason-reference …` runs the retention check, then
  checks the two boundaries of a replay of stage 4 and refuses, each reason with its id (RB01 to
  RB14), a missing reason, a commit that does not resolve, unrelated or reversed commits, an input
  off the reference's first-parent history, a state file that cannot be read (at a commit the
  walk needs or a side commit's parent), an input where stages 1 to 3 are not confirmed or stage 4
  is, a reference where stage 4 is not confirmed, a confirmation of stage 4 earlier on the path, a
  merge on the path whose side branch changes any field of stage 4's record, a history that
  cannot be read whole (shallow, grafted, a missing commit, a failed git read), a merged
  unrelated history that holds a state file, and a merge that brings a side commit where stage 4
  is already confirmed (a confirmation inherited, not made on the first-parent line). The checks run before publication. `tools/stagegate.py` is unchanged in behaviour: its state file reading
  (`read_state`) and the gate's test of a whole confirmation (`confirmation_gaps`) are split out
  so the replay reads stages at a commit by the gate's own rules.
  Tests: `tools/tests/test_replay_boundary.sh`, on the fixture engagement, with side branches
  and merges built on its trees.
- **Replay snapshot, reference and manifest** (backlog 33, story 2.2; new
  `schemas/replay-manifest.schema.yml`): when the retention check and the boundaries hold,
  `replay.py snapshot` now writes. It reads both commits with `git ls-tree` and `cat-file`,
  never a checkout, sorts each file at the input into an artifact class (outputs of stages 1 to
  3, the registers, the state file, the findings the person declares with the new required
  `--supplied F-001,F-002` or `--supplied none`), and writes them to `STORE/stage-4/snapshot/` at
  the engagement's own paths; the findings at the reference go to `STORE/stage-4/reference/`,
  beside the snapshot, never in it; and `replay/manifest.yml` records each file's path, class,
  SHA-256 and source commit, both commits and reasons, the declaration and the checks that held,
  with no file content. The class tables, one per assessment type, are read from the stage
  prompts, the progress-log rule, the state template and `init-engagement.sh`, and a test checks
  them both ways. It refuses, each reason with its id (RS01 to RS20), a stage 4 output at the
  input, named (the late boundary), whatever `--decisions` names; a state file showing stage 4
  had begun; a state file, register, facts ledger or owner questions missing at the input; a
  finding at the input not declared, a declared one absent, or one changed while stage 4 had
  begun (an earlier run's finding left behind); an unsafe path, a symbolic link or a submodule
  in either tree; a file under `findings/` not named `F-NNN.md`; paths that differ only in case;
  a register outside the repository; a store that does not exist; `replay/` reached through a
  symbolic link; a second snapshot; an earlier one left incomplete; a tree that cannot be read;
  and a failed write. Publication takes two steps (the store's folder, then the manifest) with
  a marker between them: a failure removes what the run made and names anything it could not
  remove, and an interrupted run is refused next time as incomplete. Stage 4 drafts, notes,
  reviews and progress logs go nowhere. Tests:
  `tools/tests/test_replay_snapshot.sh`; `test_replay_boundary.sh` now starts each run from an
  empty store and declares F-001 and F-002.
- **Replay snapshot: both assessment types** (backlog 33, story 2.5): `replay.py snapshot` takes
  `--assessment observability|sre` (default observability); the default state file follows it,
  and the state file's `assessment` must name the type at both commits (RS21) and sit in the
  type's folder (RS22). The SRE type has its own class table, from the SRE stage prompts and the
  kit's path table, checked against them both ways, and writes to `STORE/sre/stage-4/` and
  `replay/sre/manifest.yml`, apart from the observability type. In a combined engagement each
  finding's provenance comes from its creation commit (the stage 4 drafting there alone, or
  unattributed), never its Model line: the other type's findings are context, in the snapshot and
  never supplied; the other type's files are `other_type`, left out; every reference candidate,
  unattributed ones included, is stored and hashed. An unattributed finding at the input needs a
  row in `STORE[/sre]/attribution-input.yml` (RS24, which also refuses a malformed row); a review
  file both state files name, or a review entry naming a finding, a state file, a register or a
  confirmed output, refuses (RS23); a leave that does not cover shared context refuses (RS25); `--supplied` stays
  for an engagement of one type and refuses in a combined one (RS26). `scope.combined` is checked
  against the other type's state file in each boundary's tree, before any of its content is
  read: a missing, false or text marker beside it, or true without it, refuses (RS27); a
  `--decisions` that names the other type's file refuses (RS28); a review file the other state
  names is the other type's before the patterns, never before a protected file; an unreadable
  state, a history that fails during provenance, an unusable or incomplete frozen attribution of
  the other type (or one whose presence cannot be checked) and a linked `STORE/sre/` each refuse
  before anything after them is read.
  The manifest is version 3 (`schemas/replay-manifest.schema.yml`): the type, each finding's
  original id, creation commit and provenance, the input's populations and attribution record,
  and the binding to the frozen reference evidence index.
  `read_manifest()`, for every later command, refuses a version 1 or 2 manifest and one read with the
  other type (RM01 to RM04), one reached through a link (RM01) and one naming another type's
  store folders (RM05). The plan's proposed RS13 to RS17 were ids story 2.2 had already
  given: the new refusals take RS21 to RS28, and the plan says so. Fixture: F-020's narrative now
  claims only what its evidence shows, and the combined build's branch is `joint-review`, so the
  tag `review-conflict` names one ref; the observability build is unchanged.
  Tests: `tools/tests/test_replay_types.sh`, on the SRE and combined engagements; the snapshot
  test covers the manifest and the SRE table.
- **Replay verify** (backlog 33, story 2.3): `replay.py verify [--assessment observability|sre]`
  checks one type's snapshot in the store against that type's manifest, from the store alone (no
  git history, no source path), and writes nothing. It recomputes every hash: a file missing
  (RM10), changed (RM11) or extra (RM12), under `snapshot/` or `reference/`, or the input
  attribution record the manifest names, refuses, named. Before any stored file is opened it runs
  the retention check for the type, refuses an incomplete publication (RM07: the marker, a
  temporary file, one half without the other), reads the manifest through `read_manifest()`,
  refuses a combined manifest when the leave does not cover shared context (RM08), and takes the
  store's inventory without following a link: a link, a special file, a folder at a file's path, or
  anything that cannot be checked, listed or opened refuses (RM09), never taken for missing; both
  `snapshot/` and `reference/` must be there, empty or not (RM10). A step that refuses stops
  `verify`: no manifest read after RM07, no file hashed after RM09, RM10 or RM12. Every folder is
  opened from the one above it (`dir_fd`, `O_NOFOLLOW`, `O_DIRECTORY`), each file from its folder,
  and a folder that is no longer the one checked refuses (RM09); without that support nothing is
  read. The publication check opens the folders as handles too and records every folder's and the
  manifest's identity, which the manifest reader and the inventory take over and check again at
  each open or read (the stage-4 folder is opened against its one look); the walk uses a
  worklist of folder handles and refuses nesting deeper than 100 folders (RM09); a folder whose
  metadata cannot be read refuses, named. `verify` checks the store's integrity while it runs, not
  its immutability after it returns. In a combined engagement a change in one type's store folder refuses that type only. `read_manifest()` now
  checks the whole record (RM06): exact fields, formats (full commits, lowercase 64-hex hashes,
  safe paths), no value coerced (`"true"`, `2.0`, an unquoted date), each path and finding once,
  files at their boundary's commit, populations that match the classes, each boundary as its
  `combined` flag says (an input of one type has no input attribution record), each finding's
  identity kept across the boundaries (no context or unresolved finding of the input stored at the
  reference), and the input attribution's rows one to one with the findings the history leaves
  unattributed, their type agreeing with the class; the input attribution's file is a typed path
  (RM05), checked before the whole record. The manifest itself is read through folder handles
  too. `snapshot` reads the other type's frozen attribution through it. A
  `snapshot` whose store or `replay/` folder cannot be listed for leftovers now refuses (RS18)
  instead of taking it for empty. Tests: `tools/tests/test_replay_verify.sh`, on the
  observability and combined engagements, with a driver that logs apart the control metadata
  opened in the engagement repository and, in the store, the metadata checked, the folders listed
  and the files opened for their content; its RM06 battery (103 cases: 45 the schema refuses too,
  58 invariants beyond it, each from a valid manifest) requires jsonschema in CI.
- **Replay eligibility sheet** (backlog 33, story 2.4; new `schemas/replay-eligibility.schema.yml`):
  `replay.py eligibility [--assessment observability|sre]` writes the type's eligibility sheet
  (`stage-4/eligibility.yml` in the store, `sre/stage-4/` for SRE) from its reference in the store:
  a row per reference finding, the supplied ones listed apart, for a person to mark eligible,
  unavailable or uncertain (D10) with a reason for each not eligible; in a combined engagement it
  also writes the reference attribution record (`attribution.yml` beside the sheet), a row for
  each finding new at the reference that the history leaves unattributed. `replay.py prepare`
  refuses until the sheet
  covers the type's reference population exactly once and names no other id (RM13 to RM15), the
  record holds row by row with the input record's checks, the same code (RM16), and agrees with
  the other type's frozen records (RM17); its first run then freezes both hashes, and the record's
  rows, in the manifest (`frozen`), and every later run refuses a change (RM18). `replay.py group`
  refuses before the freeze (RM19)
  and when either file changed since (RM18), or when the frozen rows, the record and the sheet
  disagree (RM23). `eligibility` writes once (RM20); a write that fails is undone, and what could
  not be removed is named (RM21); the freeze keeps the manifest's mode. `snapshot`,
  `eligibility`, `prepare`, `group` and `report` hold one engagement lock (an exclusive `flock` on the repository's
  top folder, a bounded wait, refusing where it cannot be held: RM22, RS29) from before they read
  a manifest until they publish, so a freeze is written once and both types' attributions are
  checked and published one at a time; under the lock the retention check runs again, and the
  repository must still be the folder locked; a refusal releases it at once; frozen rows are
  matched to the record's by id, not by order; a temporary file a failed freeze left refuses the next
  `prepare` (RM07). Each command runs the retention check for its type and `verify_store()`
  first, works from the store with the source repository absent, and reads the sheet and the
  record from folders held to the identities verify checked (RM09). `read_manifest()` takes the
  `frozen` field, checked whole (RM05, RM06), and `snapshot` now compares an input record with the
  other type's frozen reference attribution record too (RS24). Tests:
  `tools/tests/test_replay_eligibility.sh`, on the observability, SRE and combined engagements; the
  descriptor-count case of `test_replay_verify.sh` now asserts each of its four fstat failure paths
  refuses with its own family (RM09, RM09, RM09, RM01).
- **Replay withdrawal and deletion inventory** (backlog 33, story 1.2a; new
  `schemas/replay-inventory.schema.yml`): `replay.py withdraw D-NN` checks the decision against
  the register (RW02 to RW05) and the record's leave (RW06, RW07) under the engagement's lock
  (RW08), then records the withdrawal in a new deletion inventory, `replay/inventory.yml`, and only
  then sets `withdrawn_ref` in the record, rewriting that line alone; a retry keeps the first
  entry and its date. The retention check reads the inventory: a withdrawal or a purge recorded
  there refuses processing under that leave whatever the record says (RT16), so a restored copy
  of the record never resumes it, and an inventory that cannot be read refuses (RT17). `snapshot`
  records its store there before it copies anything (RS30). `register_workspace()`, for story
  3.1's `prepare`, records a workspace under the lock before anything is made at its path (RI04
  to RI10). `replay.py purge-check` works with the record expired, withdrawn, missing or damaged:
  it lists both types' store folders in every store of the inventory and the record, every
  registered workspace and the items a person attests (`--attest`), refuses while anything it can
  see is left or cannot be checked (RP02 to RP04), and with `--confirm --attested-by NAME`
  records one dated confirmation (RP05 to RP08), kept as it is on a retry and never changed (RP09);
  each path is checked against the folder and device recorded, and one unavailable or changed is
  never taken for deleted (RP04). `replay.py reauthorize D-NN` passes the retained data to a later
  decision, inventory first, never from a withdrawn or purged leave (RA01 to RA13); processing
  refuses data not bound to the record's leave through the recorded transitions (RT18), and an
  inventory missing while a manifest is there, or not continuing the copy committed at HEAD
  (RT17): fresh engagements only. Every write is durable before anything depends on it (a failed
  flush of `replay/` refuses), and every control file is read under one descriptor-relative
  policy. The inventory is read whole, never through a link (RI01 to RI03), its containment
  and its transitions' relation to retained data checked on every read. A retry relies on an
  entry it finds only once it is flushed to disk again; `withdraw`, `reauthorize` and
  `purge-check --confirm` append nothing to an inventory that does not continue the copy at HEAD
  (RI11); completing a pending transition checks the leave, the new decision and the data again;
  every consumer of a snapshot binds the manifest it reads to its inventory entry, date and
  device (RT18); a workspace there is named for deletion only at the location registered; the
  publication stays in the repository folder the lock is held on; an attestation belongs to the
  confirmation it was recorded with, and a retry gives exactly the items of the confirmation
  retried (RP09). A store is one device per incarnation (its entries not purged); `reauthorize`
  establishes the leave that authorizes reading the retained data first (the whole retention
  check, RA13), refuses a publication of either type left incomplete, and verifies each complete
  snapshot itself (RA09); the snapshot is published by handle in the store and `replay/` as
  registered, and undone there when either is no longer at its path (RS31), removing only the
  objects it recorded as made, each folder only with what it made in it. Publication checks the
  temporary manifest and marker before removal. A partial rollback keeps or restores the marker
  and reports any failure to restore it. Every writer checks
  continuity on the inventory it appends to. Stopping running runs is story 1.2b. Tests:
  `tools/tests/test_replay_withdrawal.sh`; `test_replay_snapshot.sh` and
  `test_replay_boundary.sh` expect the inventory beside the manifest; the 2.3 and 2.4 suites
  expect the record read under the control files' policy and the one `git cat-file` of the
  continuity check.
- **Replay prepare and the run ledger** (backlog 33, story 3.1; new
  `schemas/replay-ledger.schema.yml`): `replay.py prepare --arm baseline|candidate --kit-commit C
  --runner DIR [--kit DIR]` makes one run of the type. Under the engagement's lock it reads the
  type's run ledger (`replay/runs.yml`, `replay/sre/runs.yml`) whole (RL01, RL02), one to one with
  the deletion inventory and itself (RL03), continuing the copy at HEAD (RL04) and under the
  manifest's eligibility freeze (RL05: a manifest with no freeze and runs in the ledger refuses,
  so eligibility is never frozen after a run); reads the kit at `C` with git, every entry a
  regular file and a version in its README (RL06); runs story 2.4's gate; assigns the run id
  `ARM-N`, never reused, an id spent by a failed preparation included; registers the workspace
  `DIR/TYPE-RUN` with `register_workspace()` before anything is made; makes it by handle: the
  snapshot's files at the engagement's paths, each checked against the manifest before it is
  written and read back after (RL08), read-only but the working copies (the state, the owner
  questions, the findings, at the SRE paths for SRE), the state with stage 4 in `draft` and a
  `replay:` block and every other byte kept (RL09), `CLAUDE.md` from the 3.3a renderer, the kit
  read-only in `kit/`, and a local git repository with no remote (RL10); then appends the run
  (type, arm, kit version, commit and tree, workspace, leave, day, freeze, `outcome` null,
  `collection` prepared) to the ledger, checked again on the read it appends to (RL07, RL11). A
  final check verifies workspace file identities and the bytes of copied files. Rollback
  removes only what the command made while the ledger entry is known to be unpublished.
  Once it may have been published, the workspace stays registered and intact for inspection
  and deletion. Each preparation is recorded as pending in the deletion inventory (a new, optional
  `pending` part) before anything is made, and settled (`settled`: prepared, retained or
  rolled_back) only once the ledger is committed, the workspace retained (prepared or retained
  only while the workspace is established at its registered path by identity), or what was made
  verified removed; the lifecycle (pending, then settled or reconciled, never both, dates in
  order) is checked whenever the inventory is read (RI03); what rollback cannot remove is recorded in an optional `cleanups` part. A
  preparation pending and never settled, or a cleanup, makes `purge-check` refuse (RP10), never
  taking that workspace for deleted, until a person reconciles it and gives `--resolved PATH`;
  the confirmation records the path in its `resolved`, the attested text only describing it. The
  workspace's folders and the runner folder are flushed to disk before the ledger is written. No
  snapshot or reference payload is opened before the eligibility gate holds (the eligibility sheet
  is read): `verify_store()` is split into
  `verify_store_metadata()` and `verify_payload()`, which `prepare` runs after the gate. An arm
  runs one kit commit and tree (RL12). `write_at()` sets each file's mode on its descriptor and
  reads it back, whatever the umask. `prepare` without `--arm` is unchanged. The snapshot's
  publication-and-undo code is now one class, `Publication`, which `prepare` reuses. Tests:
  `tools/tests/test_replay_prepare.sh`.
- **Replay prepare and eligibility: review follow-ups** (backlog 33, stories 2.4 and 3.1): a
  failed inventory write during `prepare` names the temporary file it left, whether the write is
  then taken as not written, in the inventory or uncertain; a pending record, a settlement and a
  cleanup found in the inventory after their write failed are reported in the same words (whether
  it survives a crash is not established). `tools/replay.md` names RM01 as well as RM09 for a
  manifest replaced while an unlocked command reads it. Tests: a handshake that fails is reported
  under its own id (`-setup`), never as the result of the rule it sets up; a leave changed while a
  command waits for the lock, and still holding, is the one the command goes on with.

## 0.23.0 — 2026-12-07

The two warnings announced in 0.22.0 are errors without `--strict`: a criterion N/A on a
dimension the scoring file does not list, and an actor recorded as free text.

- **Criterion N/A on an unlisted dimension** (backlog 35; `tools/maturity.py`, new M19, W04
  retired): a `na_criteria` item whose dimension the file does not list fails M19 and exits 1;
  no profile is printed. It warned W04 from 0.21.0. W04 is retired and not reused.
- **Actor as free text** (`tools/stagegate.py`, G17, G18, W09 retired): one form rule, read
  wherever an actor is read. Free text in a current `answered_by` fails G17 and free text in
  `acceptance.by` fails G18 (the codes `--strict` used) in `lint`, `check` (which then blocks
  every stage, as on any error), `acceptance` and `summary` (G21). So `tools/package.sh` and
  `tools/assessment-pdf.sh`, which run the acceptance and summary checks, refuse it too, and a
  free-text answer at the end of a supersession chain settles nothing (G09). Three records keep
  the form they were recorded in: Decided by recovered from the register with `--decisions`;
  the answer of a settled superseded question (history); and the answer of a superseded question
  that has not settled yet (its replacement still open, or no register given). G12 freezes that
  last one, so restating it is not possible: it is not refused, and reads as provisional
  instead (W03), never final, so G18 refuses validated, ready_for_delivery and accepted and G21
  needs "not yet the client's" until the chain settles. Free text is still read from its
  wording, so W03, W08 and the other checks report on it beside the error. `--strict` is
  accepted on `lint` and `acceptance` and changes nothing. W09 is retired and not reused.
- The template, the schema descriptions, `tools/maturity.md`, `tools/stagegate.md` and the test
  fixtures follow: every answer and acceptance actor in the kit is `{name, role}`.
- Tests: M19 on dimension 2 and 15 with no profile, M19 not raised where the dimension is
  listed, the two ways to restate it (listed `na` or `not_scored`); free-text `answered_by` and
  `acceptance.by` refused without `--strict`, `--strict` giving the same output, `check`
  blocking on it, the register's Decided by and a settled superseded answer not refused, the
  wording still read beside the error; a consumer matrix (lint, check, acceptance, summary) over a
  current free-text answer, settled history, a frozen answer with its replacement open, a
  free-text last answer of a chain, a register actor and free-text `acceptance.by`, and a
  combined engagement; `package.sh` refusing a free-text answer (also in a combined SRE file and
  at the end of a chain), holding back accepted on a frozen one, building on settled history, and
  refusing a free-text acceptance actor; the schema cases for both.

**Upgrading**

As announced in 0.22.0 ("Announced for 0.23.0"), what warned now fails:

- `tools/maturity.py`: a file with W04 now fails M19 (exit 1, no profile). List the dimension
  the criterion belongs to, with any status, and keep the exclusion; for example, beside
  `na_criteria: [{dimension: 2, criterion: "level 4: profiling", …}]` add
  `- {number: 2, id: telemetry_coverage, status: not_scored, reason: not assessed yet}` (or
  `status: na` with its reason and `agreed_by`). Do not drop the exclusion: it records a
  client decision.
- `tools/stagegate.py lint`, `check`, `acceptance` and `summary`, and so `tools/package.sh` and
  the report build: a current `answered_by` in free text fails G17. Restate
  it on the same `answer_ref`, for example `answered_by: product owner` as
  `answered_by: {name: product owner, role: owner}`, `"Bo, acting for the sponsor"` as
  `{name: Bo, role: delegate}` with `on_behalf_of: sponsor`, and the lead's name as
  `{name: Ada Smith, role: lead}`; check it with `lint --since PREV` (tools/stagegate.md, "Who
  answered, and on whose behalf"). A superseded question is left as it is: it is frozen (G12)
  and not refused. Until its replacement is answered and the chain settles, its free-text answer
  is provisional: a client acceptance state waits for it. A replacement answered in free text
  settles nothing: restate it too.
- `tools/stagegate.py lint`, `acceptance` and `summary`, and so `tools/package.sh` and the
  report build (`tools/assessment-pdf.sh` runs the summary check): `acceptance.by` in free text
  fails G18, at any state; the summary check refuses it as G21 too. Restate it on the same decision ref, for example `by: "Dana Lee, sponsor"` as
  `by: {name: Dana Lee, role: owner}` (tools/stagegate.md, "Who set the state").
- A script that matched ` W04 ` from `maturity.py` or ` W09 ` from `stagegate.py` matches
  ` M19 `, ` G17 ` or ` G18 ` now. `stagegate.py`'s own W04 (six stages confirmed, acceptance
  unset) is unchanged.
- `--strict` stays accepted, so existing commands keep working; it may be dropped.

## 0.22.0 — 2026-12-07

The agent's time is measured in three parts, corrections to recorded history are narrow and
audited, and the stage prompts say where evidence usually lives: agent elapsed, active and
waiting time from progress-log rounds; a superseded question and a corrected lead name, each
resting on one decision of the register; and a shared reference of evidence sources that grants
no access.

- **Evidence source per dimension** (backlog 29): `tools/agent/reference/evidence-sources.md`
  names, for each dimension of the observability model (1 to 15) and of the SRE model (1 to
  10), where its evidence usually lives, by class of place (repository, telemetry backend,
  alerting and on-call tool, tracker, wiki and documents, CI/CD system, provider consoles), and
  when the owner is asked instead. It grants no access: only the locations the stage's inputs
  and the data-handling decision allow are searched, and the owner and the person are asked
  before any other. Evidence not found where it usually lives is not shown absent: the search
  is recorded, no claim goes wider than the places searched, sufficient evidence from another
  allowed place still scores the dimension, a level is `not_scored` only where the evidence
  available does not establish it, and the owner is asked where the rest is through the
  owner-questions rule; incident and defect history is looked for in the tracker, not the
  repository. Stages 1, 3, 4 and 5 of both types name the file in one
  boundary line; `prompt.sh` does not append it. The largest assembled prompts grow to 2596
  words (observability stage 5, SRE stage 4), within the 2600-word budget, which is unchanged.
- **Mode of the second reading.** `tools/agent/review-findings.md` states its mode on a
  **Mode** line like the stage prompts: approvals throughout, auto mode not allowed. It reads
  only the files the person names, and approving each read is where that list is seen to hold.
  The person checks the mode before starting it, as before a stage; with no progress log, the
  second reader reports a mode mismatch or a classifier refusal to the reviewer in its
  hand-over. `tools/agent/README.md`, "Agent mode", has a row for it.
- Tests: the evidence-collecting stages name the file in their boundaries and their assembled
  prompts do not contain it; its tables list the dimensions of both models in order, number,
  name and id equal to `tools/maturity.py`; it states that it grants no access and the
  absence and owner-question rules; the second reading declares the canonical
  approvals-throughout line and the hand-over report.
- **Agent time in three measures** (backlog 23; `tools/harness-metrics.py`, the progress log
  rule): the progress log opens each round of work with `HH:MM round N — started` (round 1) or
  `HH:MM round N — resumed` (every later round), which also holds the stage-gate check's
  result; a wait for a person inside a round is `HH:MM waiting — <for what>`, ended by
  `HH:MM resumed`. A log keeps the time zone it states at its top: a new log is UTC
  (`date -u`), a log begun in local time stays local, and the agent reads the zone before
  appending; a date line marks each new day. The agent instructions template and the progress
  rule say the same. Harness notes are written as the event happens; a reviewer's later
  observation goes into the review record, not the log. The tool reads the log with an
  explicit state machine (`tools/harness-metrics.md`, "Agent time") and reports per stage:
  agent elapsed time (the sum of the rounds, each to its last line other than an active line;
  JSON `agent_minutes`, the "Agent span" column), agent active time where each round has one
  `HH:MM active — <minutes> min` line from the agent tool's own count, no greater than the
  round's elapsed time (otherwise "not measured": the log alone cannot tell running from
  waiting on an approval), agent waiting for a person inside rounds, the between-round interval
  (calendar time, uncapped, read beside the review and rework hours), calendar time, and the
  number of harness notes recorded, in a new "Agent time" table and new JSON fields. Round
  lines are authoritative: no line moves across a round line or a date line; plan and gate
  lines that open the log on the day of a following `round 1 — started` line belong to round 1,
  so a round line written after the plan line does not move the start (HW01); a plan or gate
  line just before a later round line stays where it is written, warned, and the stage is
  marked `attribution_uncertain` (HW01); a round number or verb out of sequence is warned and
  still opens a round (HW02); an unreadable date or time (HW03) or a time going back (HW04)
  leaves the stage's agent time "not measured", never negative; other lines before the first
  round line are an unmarked span of their own (HW05); two active lines in a round, or active
  time plus the round's waits above its elapsed time, leave its active time unmeasured (HW06).
  A line starting with `round` that breaks the grammar still opens a round, warned (HW02) and
  marked `attribution_uncertain`; a line that looks like a clock line but is not `HH:MM` is
  HW03. Warnings go to standard error
  and leave the exit code as it was. A log without round lines is read as one round, the
  single span as before; existing results do not change. A log with one line or none gives no
  time. The rule files are shortened to keep every prompt within the 2600-word budget: the
  largest prompt goes from 2585 to 2573 words; the goldens are refreshed. Tests: rounds, waits
  ended by `resumed` and not by a note, an open wait, active time complete, partial, repeated
  and above elapsed, an active line written later, repeated and misnumbered round lines, a
  round line after the plan and gate lines, a plan and gate line before a later round across a
  date line, an unmarked prefix, an impossible date and time, a time going back, a one-line
  and an empty log, active plus waiting at elapsed and one minute over, round lines with a
  wrong verb, no number or no separator, a one-digit hour, the harness note count, a log without round lines read as before, and the
  same engagement with logs in rounds changing no other measure.
Two records that `lint --since` kept append-only can now be corrected, each through an explicit,
audited record: an answered question replaced by a new one, and a name recorded as the lead by
mistake. Free-text `answered_by` warns, as `acceptance.by` does.

- **Superseding a question** (backlog 37; `tools/stagegate.py`, G09, G12): a question asked
  wrongly is replaced by a new question with its own id, and the old one carries
  `superseded_by` (the new id) and `superseded_ref` (the decision-register id of the
  replacement). The supersession is a narrow, audited exception: the old question becomes
  history (settled) only when the register is given (`--decisions`) and `superseded_ref` is
  exactly one decision there, the whole chain is sound (both fields on every mark, every target
  a question of the file, no cycle, no chain entering one), and the last question of the chain
  is answered with an `answer_ref` that is one decision of the register and an actor that
  passes G17. When that last answer is itself provisional, the superseded answer keeps counting
  for G18 and G21. A settled question blocks no stage (`check`, G10), its answer is not current (no
  W03) and, unless the last answer of its chain is provisional, not provisional either (G18,
  G21); its recorded actor is history. Until then it stays
  current: an open one keeps blocking what it lists, so replacing a blocker with a later one
  opens nothing. G09 reports a broken chain on every question leading into it, in lint, `check`,
  `acceptance` and `summary` alike. Ids compare exactly after stripping surrounding whitespace, and two ids equal after stripping
  are one id listed twice.
  Under `--since` a mark is added once, with `--decisions`, and is not removed or changed; the
  superseded question's `question`, `blocks`, `answer_ref`, `answered_by` and `on_behalf_of` are
  frozen from REV on, in the change that adds the mark too, and the question, open or answered,
  is not removed (G12). That the replacement decision
  names both questions is the reviewer's check. `tools/stagegate.md` ("Replacing a question"),
  `templates/owner-questions.md` ("Superseded", with the Answer and Decision cell forms), the
  template and the schema follow.
- **Correcting the lead's names** (backlog 38; `tools/stagegate.py`, `tools/parties.py`, G12,
  G17, new W10; `tools/harness-metrics.py`, H10): `scope.lead_corrections` lists
  `{name, decision_ref, date}`, each a name removed from `scope.lead` or `scope.former_leads`
  because it was recorded by mistake. Under `lint --since` a name may leave the lead's names
  only through a correction added since REV, which names a name that was the lead at REV and
  needs `--decisions`: its `decision_ref` must be exactly one decision of the register, not
  absent and not listed more than once (G17, in lint, `check`, `acceptance` and `summary`;
  without `--decisions` the correction cannot be checked and is refused). A correction that
  cannot be verified changes no authorization: its name reads as a lead name. That the decision is about this name is the
  reviewer's check. Corrections are
  appended, never edited or removed; a corrected name is not a lead name in the same file nor
  corrected twice, and its date is a date, not a timestamp (G17, and H10 in harness-metrics).
  W10 lists, sorted, the records in the file now that read differently than they would with
  the corrected names restored: reviews by that name (self to independent), answers that read
  as the lead's (to final), and `acceptance.by`. In a combined engagement the `acceptance`
  command (G18) and `summary` (G21) refuse files that disagree on the corrections (whole
  records, in any order), or on the lead's names when both name a lead or either records a
  correction: apply a correction to both files in one change. Those answers are not a rewrite on the same `answer_ref`;
  an answer recorded as `{name, role: lead}` on the corrected name fails G17 while it is current,
  and is history once its question is settled; an acceptance record is not reclassified.
  `tools/harness-metrics.py` reads the same scope, so the corrected person's rounds count as
  independent. `tools/stagegate.md` ("Correcting the lead's names"), `harness-metrics.md`,
  `method/records.md`, the template and the schema follow.
- **`--strict` for `answered_by`** (`tools/stagegate.py`, W09, G17): free text in
  `answered_by` warns W09, the code `acceptance.by` uses, now defined as "an actor is free
  text"; `lint --strict` refuses it as G17. Decided by recovered with `--decisions` and a
  settled superseded question's answer do not warn: `--strict` is about current records, not a
  whole-document guarantee. `acceptance --strict` still refuses only `acceptance.by`. The
  schema keeps accepting text in `answered_by`, on purpose: an older answer may stand as
  recorded, and a superseded one is frozen.

**Upgrading**

- A state file with free text in `answered_by` lints as before, plus one W09 per answer; `check`
  prints it too. Restate each on the same `answer_ref`, for example `answered_by: product owner`
  as `answered_by: {name: product owner, role: owner}`, and check it with `lint --since PREV`
  (tools/stagegate.md, "Who answered, and on whose behalf"). A file that ran `lint --strict`
  clean with free-text answers now fails it.
- In a combined engagement, `stagegate.py acceptance` and `summary` now refuse an observability
  and an SRE file that both name a lead and list different lead's names (`scope.lead`,
  `scope.former_leads`). Copy the lead's names to both files.
- `tools/package.sh` refuses a final package whose state records a supersession mark or
  `scope.lead_corrections` without the decision register (`--decisions`, or `decisions.md`
  committed beside the manifest or at the repository root), and passes it to G18 and G21.
- A decision id listed more than once in the register no longer resolves for
  `superseded_ref` or a correction's `decision_ref`, even with the same Decided by on each row.
- Nothing else changes for an existing state file: `superseded_by`, `superseded_ref` and
  `scope.lead_corrections` are new and optional. A state file that used one of these names for
  something else fails G09 or G17.
- Progress logs written before this release are read as before: a log with no round lines is
  one span, labelled single span, with the same agent time as in 0.21.2. A log keeps the time
  zone stated on its first line; only a new log is written in UTC.
- **Announced for 0.23.0:** two warnings become errors without `--strict`. `tools/maturity.py`
  W04 (a criterion N/A on a dimension the file does not list, backlog 35) and
  `tools/stagegate.py` W09 (free text in `acceptance.by` or a current `answered_by`). Restate
  them now; `--strict` already refuses W09.

## 0.21.2 — 2026-12-06

The agent's mode and the acceptance actor are explicit: every stage prompt states whether auto
mode is allowed, and `acceptance.by` names a person and a role, so a validated or accepted state
shows that the client's owner decided it.

- **Agent mode per stage** (backlog 24): every stage prompt, both tracks, states its mode on a
  **Mode** line under its title. Stages 1 to 5 run with the person approving calls; auto mode,
  where a classifier approves calls instead, is not allowed, because each reads the client's
  code or queries the client's systems, and the person's approval is where the minimisation
  check of the data-handling decision is seen to hold. Stage 6 needs approvals for every call
  to a client system and allows auto mode only for work in the engagement repository; it can
  go back and forth, and the agent asks the person to switch auto mode off before such a call.
  The person checks the active mode against the Mode line before submitting a stage prompt or
  resuming a stage; the agent checks too where it can see the mode. No tool enforces the mode
  at run time. The agent instructions template says the Mode line decides, never the tool's
  offer: the agent does not accept, ask for or turn on auto mode, and stops with a harness note
  when it finds it on where it is not allowed. A read-only call the stage lists that the tool's
  classifier refuses is not retried another way: it is a harness note in the progress log,
  handed to the person, who reviews it and changes permissions only deliberately. The policy,
  the reasons and the note's form are in `tools/agent/README.md`, "Agent mode";
  `method/agent-harness.md`, `method/agent-data-handling.md` and `method/week-zero-access.md`
  point at it. `tools/harness-metrics.py` is unchanged: a harness note is a clock line like any
  other. Tests: every stage file declares its mode once, in its header, equal to the canonical
  line for its stage, and an appended exception, a second instruction or another stage 6
  wording fails; the template carries the rule and the note's form; a harness note inside a
  progress log leaves the agent span as it was, one after the last line extends it. Prompts
  grow by 10 words (stages 1 to 5) and 14 words (stage 6), within the 2600-word budget; the
  goldens are refreshed.
- **Structured acceptance actor** (backlog 36; `tools/stagegate.py`, G18, G21, new W09):
  `acceptance.by` takes the form of `answered_by`, `{name, role}` with role owner, lead or
  delegate, and `on_behalf_of` beside it on the record when someone acted for the owner. The
  fields are read by the same routine as an answer's (G17's rules), so who authorized a client
  state is recorded, not parsed. validated and accepted need role owner, no `on_behalf_of`,
  and a name that is not the lead's (`scope.lead`, `scope.former_leads`): the lead is told by
  name, not by wording, and a delegate is refused by role. ready_for_delivery may be recorded by
  the lead (role lead) or a delegate. G21 reads Document status's NAME from `by.name`, in the
  name position (the first parts of "NAME, ROLE"), and refuses a state whose actor G18 would
  refuse. Under `lint --since`, free text restated once as `{name, role}` on the same decision
  ref is not a change of approver when it stays within G12's grammar for answers; any other
  change, an actor added to a decision ref that recorded none included, needs a new decision
  ref. The check validates the recorded actor's identity and capacity against the state file;
  the person reviewing verifies that the decision register supports the authorization. Free
  text keeps working with warning W09 for a migration period: the check cannot tell an old
  record from text written today. `lint --strict` and `acceptance --strict` refuse it (G18);
  use `--strict` on a new engagement. `tools/package.sh` prints W09 and builds. The
  template, the schema (which keeps the structured form only), `tools/stagegate.md` ("Who set
  the state"), `templates/report.md` and `method/report.md` follow.

**Upgrading**

- A state file with `acceptance.by` as text lints as before, plus W09. Restate it on the same
  decision ref, for example `by: "Dana Lee, sponsor"` as `by: {name: Dana Lee, role: owner}`,
  and check it with `lint --since PREV` (tools/stagegate.md, "Who set the state"). An editor
  using the schema flags the text form. A later release may refuse it without `--strict`.
- A validated or accepted record whose `by` is role delegate, or has `on_behalf_of`, fails
  G18: it needs the owner's own decision, with a new decision ref.
- Under `lint --since`, an acceptance actor added to a decision ref that recorded none (for
  example technically_complete with `decision_ref` and no `by`, then validated on the same ref)
  now fails G18. Record the client's decision with a new decision ref.

## 0.21.1 — 2026-12-06

Fixes from the first engagement: a stage starts on the information its inputs hold, not on every
listed source; owner questions live in one append-only file with one Q- sequence; recommendation
cards name an owner, checked by RC10; and RC09 no longer fails a stage 3 report in the
template's form.

- **`tools/recordcheck.py`, RC09**: a stage 3 report in the template's form no longer fails as
  `--gaps`. The form names each `G-` id in the main results table and again in its record; the
  check read both as definitions. Now, when a file gives a `G-` id a heading, the heading defines
  it and a table row of that id in the same file is a reference. A gap list kept as a table alone
  is read as before, and two records of one id still fail. `E-` and `D-` ids are unchanged: their
  forms do not put one id in both places. Tests: the report form passes, a record written twice
  fails, and the stage 3 example passes as `--gaps`.
- **A stage does not start on an empty required input** (backlog 26): the common boundaries
  rule (`tools/agent/rules/boundaries.md`) has the agent check its stage's "Inputs" table right
  after the gate. Every row is required unless marked *(optional)*, a *Combined format* row
  only in a combined engagement. A row asks for its information, not for every source it
  lists, and an absence of evidence recorded as a limitation counts. A required input that is
  missing, empty, an unfilled template or an unreplaced bracketed value stops the stage before
  its first step, and the agent logs which one. A register with no rows yet counts; what a
  stage reads from it (the stated needs at SRE stage 2) does not until recorded. Marked
  optional, both tracks: open questions carried from stage 2 and completed readiness reviews
  (stage 3), findings already written and the client's own work (stage 4), the support mode
  and a provisional baseline (stage 5; an unanswered support mode is still read as not
  confirmed). SRE stage 5 lists the format (focused or full) as its own row, required.
  `tools/agent/README.md` (Gates) has a table of cases and whether each starts.
  `tools/stagegate.py` is unchanged: it reads the state file, not the inputs.
  `tools/tests/test_prompt.sh` asserts the rule in all twelve prompts and which named inputs
  are required or optional; the word budget per prompt is 2600 (was 2500), since the rule is
  in every prompt.
- **Owner questions, one batch per stage** (backlog 27; `templates/owner-questions.md`, rule 6): a stage hands over all its
  open questions as one batch, however many, ordered by what they block and grouped by
  addressee. The fixed "about ten per batch" is gone from the template, the SRE stage 2 and
  stage 4 references, the statement of work and the SRE client-time row; a long batch is checked
  against rules 1 to 3, not cut.
- **Stage 6 writes to `owner-questions.md`**, in both types. The owner-questions rule says every
  stage, stage 6 included, writes its open questions there, and the stage report cites their
  `Q-` ids; the boundaries rule makes the file an output of every stage and lets the agent add
  new, unanswered questions to the state file, never edit an existing one; "Needs a decision"
  carries the `Q-` id, and the stage 6 prompts name the file as an output. The agent
  instructions name `owner-questions.md` in the working folder.
- **The file's lifecycle** (template, and the rule in brief): batches are appended, the file is
  never recreated, and earlier batches, answers and `Q-` ids stay; one `Q-` sequence per
  engagement, across both types, never reused or renumbered. On rework a stage only rewords its
  own open questions; a change of substance or of `blocks` is a new `Q-` id, and the hand-over
  lists the old one, and every state record the lead must update, since `tools/stagegate.py`
  reads the state file. A question rework makes unnecessary is withdrawn by the lead with a
  decision id, its row kept and its `blocks` emptied, never answered for it. A row with an
  answer and no `D-` id is *answered, not recorded*, for the lead to reconcile. The boundaries
  rule lets every stage read and append to `owner-questions.md`.
- **`blocks:` explained** (template, rule 3; the rule file; `tools/stagegate.md`; the schema
  description): it names the first stage that cannot start without the answer, often not the
  next, since the next stage drafts around an open question. The SRE worked example's stage 1
  questions block stage 3: stage 2 drafts the targets around them. `tools/stagegate.py` is
  unchanged.
- **Prompts:** the owner-questions rule is appended to every stage prompt, so all twelve pinned
  prompts in `tools/tests/fixtures/prompts/` change; it is rewritten to keep every prompt within
  the prompt word budget: the two rule files together are about the same length, so stages 1–5
  grow by a word and stage 6 by a few words. `tools/tests/test_prompt.sh` checks that
  stage 6 of both types sends its questions to `owner-questions.md` (from its Output and "Needs
  a decision" sections), that every prompt carries the boundary and the append rule, and that no
  fixed batch size remains in the files that describe owner-question batches;
  `tools/tests/test_paths.sh` reads "every stage" in either column of the path table as stages
  1–6, with one parser, and the pinned init output carries the new instructions line.
- **Recommendation cards need a named owner** (`tools/recordcheck.py cards`, rule RC10). The
  card form in `templates/report.md` gains an `**Owner.**` line: a named person on the client
  side, as "Name, role". Until one is named, the line gives the role and cites the open owner
  question whose Question cell asks who owns the card ("Who owns REC-05?"). The check fails a
  card with no owner line or with two, an owner that is a role alone ("platform team", "DevOps
  lead"), a placeholder left in the name or the role, a question id with no role or beside
  "unknown" or "TBD", or a role whose question is answered (a `D-` id), answered with no `D-` id
  recorded yet, withdrawn, missing, malformed, or asks something else; also a `REC-` or `Q-` id
  defined twice, a batch without the exact columns Question, Answer and Decision or whose
  separator row is narrower or wider than its header, and a report
  with no card that does not say `**No recommendation cards.**` and why. A person is told from a
  role by the form, not by reading meaning: two parts or more, split at commas and brackets as
  `tools/parties.py` splits an answered-by value, the first holding none of the role words in
  `parties.ROLE_WORDS` (hyphens split words). Answer text that leaves a question open is listed
  (none, a dash, a placeholder, "n/a", "open", "pending …", "awaiting …"). Owner lines and
  question batches in fences (``` or ~~~) are not read; wrapped owner lines are, and an escaped
  pipe stays in its cell. Without `--owner-questions` the question is not verifiable: a note, a
  separate count, and a pass, or a failure with `--strict`. The stage 6 prompt drafts the owner
  line and its question and runs the check in its self-check (the SRE one through its stage 6
  reference, the prompt being at its word budget); the assembled prompts in
  `tools/tests/fixtures/prompts/` are refreshed for that.

**Upgrading**

- An assembled prompt from an earlier version lacks the check; reassemble with
  `tools/agent/prompt.sh`. A stage that used to start with an empty required input now stops
  and names it.

## 0.21.0 — 2026-12-05

An optional dimension 15 for systems served by language models; who answered an owner question,
and on whose behalf, recorded in fields; JSON Schemas that check the YAML records in the editor;
and a check that dimension references match the model tables after version 2.

- **Dimension 15, AI and LLM system observability** (optional, id `ai_llm_systems`), added
  within model version 2 (`method/maturity-model.md`): functions served by a language model, a
  retrieval pipeline or an agent. It owns what each AI operation records (inference, retrieval,
  tool, orchestration, evaluation), how answer quality is measured, the attribution of feedback
  and evaluation results to the outcome they judge, and the tracking and evaluation of prompt,
  model, index and tool changes. Coverage stays in 2, delivery and schema in 3, request linkage
  in 5; "What each dimension owns" says which claim goes where. Rules under the table: a
  model-graded evaluator counts at level 4 only when measured against human review on a
  representative sample with failure cases and accepted for its use (no universal
  percentage); evaluated-good, evaluated-bad and unevaluated counted apart, unevaluated never
  good; changes read by kind (client-controlled, provider change that can be seen, provider
  change with no revision), a hosted model scored, not N/A; level 5 needs a verified response,
  not detection alone. N/A where no function in scope is served by a model.
- **`method/llm-observability.md`**: the guide to dimension 15, level by level with evidence,
  and how the other dimensions read for these functions: model outcomes in the error taxonomy
  (refusals, filter blocks, rate limits, truncation, tool-call failures), quality SLIs, time to
  first token, degraded answers as incidents, synthetic conversations, prompt and response
  capture, evaluation and stored content in telemetry cost.
- **`tools/maturity.py`**: dimension 15 in the version 2 table, optional with 14 (no W01 for its
  N/A; W01 names both); M02 runs to 15; `--migrate` does not write it. New warning W04: a
  `na_criteria` item names a dimension the file does not list (a warning, so older files stay
  valid; an error later only as an announced change, backlog item 35). `tools/maturity.md` states what a file
  says about each dimension (listed, absent, assessed, scored, not scored, N/A). `templates/maturity.yml`
  lists 15 as `not_scored` until its applicability is decided.
- **OpenTelemetry generative AI conventions** cited with their status, checked on 2026-12-04:
  *Development*, moved to a repository of their own. `method/traceability.md` traces dimension
  15 and its page to them, to the measure function of the NIST AI Risk Management Framework and
  to the OWASP Top 10 for LLM Applications 2026.
- **Interview guide:** a row for the owner of an AI or LLM feature, with the exports that take
  an answer past level 2. **Privacy checklist:** a week-one question and a Blueprint rule for
  prompts and responses. **Stage 5 prompt:** how dimension 15 is scored, and deciding it for a
  baseline written before it existed.
- **JSON Schemas for `maturity.yml` and `engagement-state.yml`** in `schemas/`, written in YAML,
  so that an editor with the YAML language server (VS Code's YAML extension) flags a misspelled
  field, an unknown status, a level outside 1–5, an unknown evidence type, a dimension name or a
  version 2 id that does not match its number, or a blank required text while typing. The
  templates and the examples name the schema on their first line
  (`# yaml-language-server: $schema=…`); `tools/agent/init-engagement.sh` points the line of the
  state file it writes at the kit. The schemas describe the canonical document and check
  structure and values; `tools/maturity.py` and `tools/stagegate.py` stay the authority, accept
  older and non-canonical records, and check the rules that tie fields together
  (`tools/maturity.md` and `tools/stagegate.md`, "Schema", set out the three contracts).
- **The maturity dimension tables of the schema are generated** from `tools/maturity.py` by
  `scripts/schema-fragments.py --write`: a new dimension is a change to the tool's constant and a
  regeneration.
- **`tools/tests/test_schemas.sh`** compares every value set with the tools' constants (typed: 2
  is not "2"), checks the generated tables, validates the examples, the templates (unquoted
  placeholders aside) and an explicit list of the files the tools accept, and refuses broken
  copies. Validation uses the `jsonschema` package (Draft7Validator, formats checked), a
  test-only dependency that CI installs; it is not in `requirements.txt`. Without it the
  validation part is skipped locally, unless `KIT_REQUIRE_SCHEMA_TOOLS` is set to anything but 0,
  as CI sets it.
- **`tools/stagegate.py` refuses a stage number that is not an integer:** `number: true` or
  `1.0` was taken as stage 1, and `blocks: [true]` as blocking stage 1, because they compare
  equal to 1. Now G02 and G09. A `blocks` entry that is a list or a mapping (`[[3]]`,
  `[{stage: 3}]`), or `blocks` written as text, stopped `lint` and `check` with a Python
  traceback; it is G09 now.
- **`tools/agent/init-engagement.sh` writes each file whole or not at all:** a command that
  failed used to leave an empty file, which the next run then kept as an existing state file.
  Each file is written to a new temporary file beside it and renamed into place, so an
  incomplete file is never published at the destination. The temporary file is removed on a
  handled failure and on an interruption the script traps (EXIT, INT, TERM), where the
  filesystem allows; SIGKILL or a crash can leave it behind as a hidden sibling. This holds for
  one run at a time: two runs on the same repository are not coordinated.
- **The acceptance date's key is written quoted, `'on':`,** in the template's comments and the
  docs: YAML 1.1, which the tools read, takes a bare `on` as `true`, and the date is not seen.
- **The schema reads a structured answer:** `answered_by` is free text or `{name, role}` (role
  `owner`, `lead` or `delegate`), with `on_behalf_of` beside it on the question and
  `scope.former_leads` a list of names (not null); the role list is compared with `stagegate.py`. The schema
  checks the shape; G17 and G12 stay with `tools/stagegate.py`.
- Three maturity test fixtures wrote an evidence reference with an unquoted comma
  (`ref: SLO list, empty`), which YAML reads as an extra field `empty`; the schema found it, and
  the reference is quoted now.
- **Dimension references after maturity model version 2:** the repository was swept for
  observability dimensions named by number or by their version 1 name. Three were stale and are
  fixed: `tools/collect.md` still used the version 1 name `Data governance and cost` for
  dimensions 12 and 13 (now the canonical names, with telemetry pipeline and signal quality as
  3), `templates/maturity.yml` gave the 12-dimension count without saying version 1, and a
  backlog lesson named a bare "dimension 4" from before the renumbering (now named by its topic).
  Backlog item 31 now says that a validated inline `data:` PNG or JPEG image is allowed since 0.20.1.
- **A check of dimension references in supported forms:** `tools/tests/dimrefs.py`, run by
  `tools/tests/test_records.sh` on every tracked Markdown and YAML file (`CHANGELOG.md`: the
  Unreleased section only, with examples in backticks skipped; not the maturity test fixtures, nor
  `schemas/maturity.schema.yml`, whose tables are generated from the tool and checked by
  `tools/tests/test_schemas.sh`).
  Where a number stands with a dimension's name on one line (`dimension 7, SLOs`,
  `dimension 7 (SLOs)`, `| 7 SLOs |`, `**7 SLOs**`, `| 7 | SLOs |`, `Alert quality (dimension 8)`),
  it must be that name's number in the model and version the text names: "SRE" reads the SRE
  table, "observability" the observability one, and "version 1" (right before "dimension", or right
  after the number or the name) the version 1 table, which checks the number rather than letting
  it through. The version 1 name and a statement of a model's total count (digits, or ten to
  fifteen in words) take the version and model named in their clause; when a clause names more
  than one, the one attached to them, else they are reported as ambiguous. The expected count is
  the size of the model's table; a count dated before an earlier release (`before 0.21.0`,
  `until 0.19.0`) is history and not checked unless its clause says "current"; other counts are
  left alone. Outside a git repository the check walks the tree and says so; any other git
  failure is an error. Other forms (`6. SLOs`, `dimensions 6 and 7`, a bare
  number) are not read: the check covers the supported forms, not every reference.
- **The cross-model check reads the version too:** `observability N` on the SRE side is checked
  against the version 1 overlaps when the number says version 1; the topic is read from the table
  row's first cell, else from the clause; the golden SRE stage prompts are read as well.
- **`tools/tests/test_dimrefs.sh`** keeps the checker honest: a table of right, stale, version 1,
  SRE, comparative and non-reference cases; each form is turned off in turn and its own cases
  must then go unreported. It also covers the CHANGELOG rule, the fixture exclusion, a tracked
  non-UTF-8 file of another kind, and the walk outside a git checkout.

Who answered an owner question, and on whose behalf, can be recorded in fields instead of being
read from free text. An external review found the free-text reading let a lead or a proxy pass
as the owner.

- **Structured answers:** `questions[].answered_by` may be `{name, role}`, role `owner`,
  `lead` or `delegate`, with `on_behalf_of` beside it naming whose answer it is. Only the
  owner's own answer (role owner, no `on_behalf_of`) is final. Role lead, role delegate or any
  `on_behalf_of` is provisional, exactly as the lead acting as owner is: W03 warns, the summary
  reads "not yet the client's" (G21), and validated, ready_for_delivery and accepted are refused
  (G18).
- **One actor routine:** `tools/stagegate.py` resolves an answer once, from the structured form,
  free text or Decided by, validates it (G17) and classifies it; `lint`, `check`, `acceptance`,
  `summary` and `--since` all read that result. A malformed answer, such as `on_behalf_of`
  nested inside `answered_by` or `on_behalf_of: null`, now fails the `acceptance` and `summary`
  commands too, not only lint. `on_behalf_of` may not name who answered, whatever the actor's
  source.
- **G17:** a structured answer that contradicts itself is refused: an unknown role or key, no
  name, a delegate with no `on_behalf_of`, the lead's name with role owner or delegate, or role
  lead on any name but the lead's exactly (a bare "engagement lead" only while `scope.lead`
  names nobody).
- **Free-text leaks closed:** "Ada Smith (lead)", "Ada Smith [lead]" and full-width brackets
  are the lead. "On behalf of", "on the sponsor's behalf", "representing", "in place of",
  "delegated by/to/from", "delegate of/for", "authorized by", "proxy for/of", and a part that
  is `delegate`, `proxy` or "sponsor's proxy", read as an answer on someone's behalf. "deputy"
  stays a W08 warning only. Only "not" right before the wording cancels it.
- **Unicode:** names are compared after NFC, with full-width brackets and commas read as
  separators, in `stagegate.py` and `harness-metrics.py` alike (shared `tools/parties.py`).
- **`scope.former_leads`:** the names of leads replaced during the engagement, who stay the lead
  for every rule that reads one, for the whole engagement. Under `lint --since` the lead's names
  only grow (G12). Correcting a name recorded by mistake is not supported yet (backlog 38).
  `harness-metrics.py` refuses a malformed `scope.lead` or `former_leads` (H10) and then reads no
  review as independent.
- **G12:** `answered_by` and `on_behalf_of` are kept with their `answer_ref`, and each answer is
  read with its own file's scope. Free text may be restated once as `{name, role}` within a
  narrow grammar: the exact actor, a role from a small list, the exact principal. A partial
  name, two names ("Smith, Alice"), a swapped actor and principal, or a principal in the text
  that disagrees with `on_behalf_of` is refused. An answer that read as provisional and now
  reads as the owner's is refused, and so is an answered question that is removed, renumbered
  or loses its `answer_ref`.
- **G18:** validated and accepted are not authorized by an `acceptance.by` that reads as a proxy;
  ready_for_delivery may still be recorded by the lead. Under `--since`, a validated or
  accepted `by` that read as the lead or a proxy and reads as the client's after a change to the
  lead's names fails on the same decision ref. The `acceptance` and `summary` commands check
  every question and the scope's lead fields, and name a register conflict as lint does.
- **W08, new warning:** ambiguous authority. Free-text `answered_by`, or Decided by from the
  register, whose wording the check parses but cannot settle, points to the structured form.
- Templates, `method/records.md`, `tools/stagegate.md` (new section "Who answered, and on whose
  behalf"), the owner-questions rule the stage prompts carry, and the worked example use the
  structured form. Backlog: a structured `acceptance.by` (36), superseding an answered
  question (37), correcting a lead name recorded by mistake (38).

**Upgrading**

- Version 2 files without dimension 15 stay valid: absent means not assessed. Add it, with id
  `ai_llm_systems`, where a function in scope is served by a language model; otherwise record
  it N/A or leave it out.
- A W01 message now reads "outside optional dimensions 14, 15"; a script matching the old text
  needs the new one.
- Version 2 files valid in 0.20.1 stay valid as they are. A `na_criteria` item for a dimension
  the file does not list now prints warning W04: add the dimension, or keep the exclusion where
  it is meaningful; it records a client decision, so do not drop it silently.
- A state file whose stage `number` or `blocks` entry is `true`, `1.0` or another value that is
  not an integer now fails G02 or G09. Check the original record (the decision register, the
  commit that wrote it) for the stage that was meant, and write that integer; neither the tool
  nor the schema guesses it.
- The template and the examples have a new first line, `# yaml-language-server: $schema=…`. A
  state file copied by hand keeps the template's path: correct it relative to the copy, or
  delete the line (`tools/stagegate.md`, "Schema").
- Existing state files keep linting; free-text `answered_by` is still read. Lint may now warn
  W03 on an answer it used to read as the owner's ("Name (lead)", "on behalf of …",
  "delegated by …", "authorized by …", "Name, delegate"): such an answer is provisional. W08
  marks free text worth restating.
- A report already at validated, ready_for_delivery or accepted on top of such an answer now
  fails G18. Record the owner's own answer with a new decision ref on that question. If the
  owner cannot answer, reopen the report through the G18 transition: set an earlier
  `acceptance.state` with a new decision ref.
- To restate an answer, keep its `answer_ref` and write `answered_by: {name, role}`, with
  `on_behalf_of` for a proxy, then run `lint --since PREV --decisions decisions.md`. A restated
  answer is recorded better, not authorized better: a proxy's answer stays provisional until
  the owner answers. A different actor, principal or reading needs a new decision ref (G12).
- If the lead changed during the engagement, add the former lead's name to
  `scope.former_leads` before the next `lint --since`.
- `stagegate.py` and `harness-metrics.py` import `tools/parties.py`: run them from the kit
  checkout, or ship it with them.
- `harness-metrics.py` may now read a review as self that it read as independent ("Name
  (lead)", a former lead, a name in another Unicode form). That corrects the measure; the record
  is unchanged.

## 0.20.1 — 2026-12-04

Small fixes from the external review of 0.19.0: figures can be written into a report, delivery
is a playbook step, and the tool tests run on the oldest supported Python and on macOS.

- **Images in a report:** a figure written into the source as a base64 `data:` PNG or JPEG
  renders, from Markdown or from HTML. `tools/render-pdf.py` decodes it in full with Pillow and
  refuses it when it is not that format, is truncated, over 5 MiB or over 40 megapixels; an
  image WeasyPrint fails to load stops the build too. SVG and every other `data:` type stay
  refused. `tools/package.sh` takes such an image as text (a Markdown image, or an `img` with
  only `alt` and `src`). No automated confidentiality check inspects the visible content of an
  embedded image: a screenshot is reviewed by eye before it is committed (`method/report.md`, "Final build").
- **A Markdown image of a file now stops the build:** `report-pdf.sh` used to strip it to its
  alt text along with links; it now reaches the renderer, which refuses it.
- **Deliver is a playbook step** (13, week 6): the final build and `tools/package.sh` after the
  sponsor's acceptance. `tools/README.md` lists `package.sh` and `render-pdf.py`.
- **`KIT_REQUIRE_PDF_TOOLS=0` means not required:** unset, empty or 0 lets the PDF tests skip
  when a PDF tool is missing; any other value (CI sets 1) fails. Before, any value, 0 included,
  required the tools. One helper, `tools/tests/pdf-tools.sh`, decides for the three PDF tests;
  `tools/tests/test_pdf_tools_env.sh` runs each of them with no PDF tool on the PATH.
- **`tools/agent/init-engagement.sh` on a Mac without `timeout`:** the GitHub preflight stopped
  with "runner[@]: unbound variable" under the system bash 3.2; an empty runner now expands to
  nothing. Found by the macOS run below.
- **CI runs the tool tests on Python 3.10 (Ubuntu) and on macOS** as well, with
  `KIT_REQUIRE_PDF_TOOLS=0` and the PDF tools' presence logged.
  The tool pages say Python 3.10+, as CONTRIBUTING and the README already did (PyYAML 6.0.4
  needs it).

**Upgrading**

- A report or evidence source with a Markdown image of a file used to build with only the alt
  text; it now stops the build. Hand the figure over on a `deliver` line, or write it in as a
  base64 `data:` PNG or JPEG.
- `KIT_REQUIRE_PDF_TOOLS=0` no longer requires the PDF tools; set 1 where a missing tool must fail.

## 0.20.0 — 2026-12-04

The observability maturity model, version 2: the telemetry pipeline gets its own dimension, data
governance and cost are scored apart, and every dimension has a stable id. Version 1 files still
check; `tools/maturity.py --migrate` moves them to version 2 without passing any old score off as
a new one.

- **Maturity model version 2: 14 dimensions, renumbered by meaning** (`method/maturity-model.md`).
  New: **3 Telemetry pipeline and signal quality** (loss, refused data, delivery lag, schema
  conformance, cardinality limits). Version 1 dimension 11 is split into **12 Telemetry data
  governance and protection** (personal data, secrets and tokens; implemented and tested
  controls) and **13 Telemetry cost** (cost boundary, allocation, budget, cost-to-value
  decisions). Criteria changed in 2 (profiling at level 4, where it applies), 5 (entry point
  to downstream, real-user events included), 8 (burn-rate notification at level 4, or an
  evidenced equivalent) and 10 (every tier-1 entry point; Core Web Vitals on the web; crashes,
  hangs and start-up on mobile; representative locations instead of two). Notes under the table
  set what each dimension owns and how each new criterion is evidenced.
- **Scoring rules:** levels are cumulative in so many words; the interview cap is a ceiling, not
  an entitlement; a single criterion may be N/A with the client's agreement (`na_criteria`).
- **Stable ids and model versions in `maturity.yml`:** `model_version: 2` and an `id` per
  dimension. `tools/maturity.py` checks version 1 files against the version 1 table (warning
  W02), requires the id on every version 2 dimension (M17), accepts `model_version` and
  dimension numbers as integers only (M16, M02), allows `na_criteria` in version 2 only (M18),
  applies the evidence and confidence caps to the partial level too in version 2 and SRE files
  (M08, M09; version 1 files keep the rule they were written under), refuses any
  `model_version` in an SRE file, and reads
  `refers_to` by id (`observability/slos`). `--migrate` checks the version 1 file and its result
  and writes a version 2 file: new and re-scored dimensions come out not scored, the version 1
  score in the reason and the version 1 entry under `v1_record`, never as a version 2 score;
  version 1 dimension 11 becomes two not-scored dimensions, N/A included.
- **Combined format:** the overlaps are now observability 7, 8, 9 and 11; SRE files refer to
  observability by id (warning W03 for a number), and a reference that lands on another topic's
  dimension is an error (P03).
- **Stage 5 prompts:** the observability prompt migrates a version 1 baseline before scoring and
  ends on `model_version: 2`; the SRE prompt leaves the observability fields out of its file.
- **Evidence examples** for dimensions 3, 12 and 13, and a finding names an observability
  dimension by id or with the model version.
- **Traceability** to OpenTelemetry, the CNCF Observability Whitepaper, Web Vitals, the FinOps
  Framework and the Well-Architected pillars (`method/traceability.md`).
- **Interview guide:** front end and mobile, security or data protection, the telemetry budget
  owner and the sponsor, each with the exports that take an answer past level 2.
- **`tools/render-pdf.py` states the limit of its cleanup:** a failure after the temporary file is
  created leaves no PDF at the output path; one before it, such as a temporary file that cannot
  be created, leaves the output as it was.

**Upgrading**

- A `maturity.yml` without `model_version` still checks, as version 1, with a warning. Run
  `tools/maturity.py --migrate maturity.yml > maturity-v2.yml`, then re-score the dimensions it
  marks: 3, 12 and 13 always; 2, 5 and 8 when they stood at 4 or 5; 10 at 3 or above.
- Dimension numbers in findings, roadmaps, reports and targets are not rewritten: from 3 on they
  move up by one (11 becomes 12 or 13, 12 becomes 14). A reference to version 1 dimension 11 is
  decided by hand, governance or cost.
- An SRE file's `refers_to: observability/6` and `/7` become `observability/slos` and
  `observability/alert_quality`.
- Profiles of different versions are not compared directly; migrate and re-score first.
- An SRE file, or a version 2 file, with a partial level above 2 now needs tool evidence and
  more than low confidence for that partial level (M08, M09). Add the tool evidence, or lower
  the partial level to what the evidence carries. Version 1 files are not affected; `--migrate`
  marks such a dimension for re-scoring.
- An SRE file with `model_version` (any value) is refused (M16): remove the field.
- From 0.19.0: G21 now blocks a summary that disagrees with the state; any resource a report
  asks for fails its PDF; acceptance from `validated` on needs a known actor.

## 0.19.0 — 2026-12-03

What goes to the client is now checked before it leaves: the summary against the engagement
state, the package against an allowlist, and the acceptance record against who actually answered.

- **The summary is checked against the engagement state** (backlog item 28): `tools/stagegate.py
  summary summary.md engagement-state.yml [sre/engagement-state.yml]` (G21) reads the summary's
  four header lines, stages accepted, document status, targets and verdicts, and acceptance,
  against the state (both files at once in a combined engagement, with the decision register
  when given). A section not yet written carries `<!-- pending: stage N -->`, an error once that
  stage is confirmed; from `ready_for_delivery` on, no comment or placeholder is left. Prose is
  not read. `tools/assessment-pdf.sh` checks the summary however the manifest names it and
  builds only when the check ran and passed.
- **`tools/package.sh` builds the hand-over from an allowlist** (backlog item 31): the two PDFs
  and the files on the manifest's new `deliver` lines, with SHA256SUMS, in a folder and a zip
  named by the commit. Only the files it reads are taken from the commit, blob by blob: the
  manifest, its sources, the state files and the decision register. It refuses an uncommitted
  change, a source, state file or register that is not a regular committed file, a working file
  or raw export on any manifest line, a report or evidence source that embeds a resource (and
  the renderer, `tools/render-pdf.py`, loads no resource a source points at, so such a source
  stops any report build), a deliver path under SHA256SUMS or a built PDF's name, a final
  package without the summary or whose summary fails G21 or does not open the report, and an
  acceptance record before `ready_for_delivery` or failing G18 (in a combined engagement, both
  files, and no acceptance on the SRE file; every recorded answer with a known actor). `--draft`
  builds at any state and always marks the version. The zip is checked against SHA256SUMS; an
  existing package is replaced only with `--replace`, and put back if the new one cannot be put
  in place. `tools/stagegate.py acceptance` is the check it runs. `tools/assessment-pdf.sh`
  accepts `deliver` lines and leaves them to the package.
- **The lead is found in a compound Decided by**: `stagegate.py` (W03, G18, W07) and
  `harness-metrics.py` read `answered_by`, Decided by, `acceptance.by` and a reviewer in
  comma-separated parts, each compared whole, so "Name, engagement lead" is the lead; a value
  equal to a compound `scope.lead` as a whole is the lead too. An answer given on someone else's
  behalf ("answering for the sponsor", "acting as owner"; not "not acting for") is provisional
  for W03 and G18 whoever gave it, without making its actor the lead; review classes read
  identity only. An exact match only had missed the case item 21 was written for.
- **Reports render without loading anything a source points at:** `tools/report-pdf.sh` renders
  through `tools/render-pdf.py`, which refuses every resource a document asks for (an image, an
  SVG image, a style sheet, any URL); a source that asks for one stops the build. A render that
  fails leaves no PDF at the output path, an earlier one included, and no partial file; the PDF
  gets a new file's mode. `KIT_WEASYPRINT_PYTHON` names the Python that imports weasyprint when
  neither `python3` nor the `weasyprint` command's own one does.

## 0.18.2 — 2026-12-02

The README, which opens the PDF, is rewritten for a first-time reader.

- **The agent route's status is stated:** on the one engagement measured so far, the share of
  drafted findings accepted without a change of substance was below the 70 % target, so people
  write the findings until the targets hold on two engagements. The method itself needs no AI.
- **Try it in a minute:** a quickstart that runs two of the scripts on the fictional example,
  with what it needs (git, Python 3.10 or newer, a POSIX shell) and what it prints.
- **The stage gate is described as what it is,** a script that checks the recorded
  confirmations before a stage starts, not an access control. `maturity.py` is described as
  checking and printing the record, not computing the blockers or the moves.
- **Agents and client data:** the prompts name no vendor or model, how well an agent does is
  measured, and the client decides what data may reach a model before any access.

No change to the method, the tools or the templates.

## 0.18.1 — 2026-12-02

An independent review of the drafts becomes a recommendation, not a requirement: most
assessments are run by one person, and under 0.18.0 their target could never be read.

**Method**

- **The harness target is read with the class of review behind it** (`method/agent-harness.md`).
  It is read over every finding with a verdict, from the weakest class among them: independent
  (a person alone who is not the lead), then self-review by the lead, then a review with an
  assistant. The share is always reported with that class ("74 %, self-review"). A review whose
  preparer is not recorded still leaves the target unread, as does a record with outcomes
  missing.
- **An independent stage 4 reviewer is recommended** (`practice/pilot.md`): it gives the
  strongest reading. With one person, the lead reviews without an assistant where the time
  allows.

**Tools**

- `tools/harness-metrics.py`: `target_class` is now the class the target was read from on the
  engagement, or null when it cannot be read (in 0.18.0 it was always `independent`), and
  `target_readable` follows it. Independent coverage is still shown, for information.
- Comparing harness versions pools readable engagements per review class and version, a class
  never with another, so a difference between versions is not a difference between reviewers.
  Rows carry `read_as`, pools `class`; the JSON key `target_class` of the comparison is replaced
  by `read_order`.
- `tools/stagegate.py`: W05 and W07 say that an unrecorded review leaves the target unread.

**Upgrading**

Nothing to change in a state file. An engagement reviewed by its lead alone, which 0.18.0 showed
as not readable, now reads as self-review.

## 0.18.0 — 2026-12-02

The harness measure is made honest about who checked the drafts: the 70 % target is read from
independent reviews only, and every stage names the harness version and agent that drafted it,
so each release can be compared with the ones before it.

**Method**

- **The harness target is read from independent reviews only** (`method/agent-harness.md`). A
  review records who prepared it: a person alone, or a person with an assistant named with its
  model and version (`templates/review.md`). A finding counts as independent when every round
  that recorded it was prepared by a person alone who is not the lead, named in `scope.lead`;
  anything in doubt is unrecorded. A self-review by the lead and a review with an assistant are
  shown beside it and never meet the target, which is read only when independent reviews cover
  every finding with a verdict. Backlog 22, layer 1.
- **Each stage names the harness that drafted it.** The agent records `harness` (the kit
  version its prompt came from) and `agent` (its tool and model) with `draft`; the prompt names
  the version (`tools/agent/rules/boundaries.md`, `tools/agent/prompt.sh`). The pilot report
  takes both from the tool and compares the version with earlier ones.
- **Backlog 33: replay on a new harness version.** A confirmed engagement drafted again with a
  new release from its frozen inputs, compared finding by finding with the confirmed result, so
  a regression shows the day a version ships. Never counted towards the target.

**Tools**

- `tools/stagegate.py`: G19 checks `prepared` and `assistant` on a review; G20 checks `harness`
  and `agent` on a stage, set together and kept from the first draft (a redraft on another
  version adds `mixed_harness: true`), and with the confirmation (G12). W05 and W06 warn, when
  the file records hours, about a review without `prepared` and a drafted stage without
  `harness`; W07 about a review a person prepared while `scope.lead` names no lead.
- `tools/harness-metrics.py`: the strict and lenient shares by class (independent, self,
  assisted, unrecorded) with review minutes per finding and the independent coverage; H08 and
  H09 check the new fields itself. Given several state files, it lists each one and pools the
  independent class per harness version over the engagements that measured the target: one
  engagement counts once, the same file twice is refused, and a record with errors, a mixed or
  `.dirty` harness, or partial coverage is listed with the reason and left out.

**Upgrading:** existing state files lint as before; W05 and W06 appear only where hours are
recorded. A review already recorded is not edited to add `prepared` (G11 under `--since`): it
stays unrecorded, never independent. Record `prepared` on new reviews, and set `scope.lead`.

## 0.17.0 — 2026-12-02

What an engagement run on the agent route taught: the lead acting for the client is marked,
client acceptance is recorded apart from the six stages, the machine is checked at setup, and
three method pages say where the kit stands and how access and client data are arranged. The
rest of what that run found is in the backlog.

**Method**

- **Traceability to Google SRE and DORA** (`method/traceability.md`): each dimension of both
  maturity models traced to Google SRE practices and, where one applies, to the DORA metric it
  actually measures (most dimensions have none), labelled
  *matches*, *extends* or *adds*, with what the books cover that the kit does not. The README
  says what a score up to level 2 may rest on.
- **Access before day one** (`method/week-zero-access.md`): how read-only access is arranged so
  the statement of work's day-3 obligation can be met, including an optional phase before the
  start.
- **Client data on the agent route** (`method/agent-data-handling.md`): four ways to arrange
  it, the checks every option shares, and where that decision sits before access is granted.
- **Backlog 20 to 32**: thirteen items from an engagement run with the agent harness. Done in
  this release: 20, 21 and 32 below. Open: review independence recorded, agent time in three
  measures, agent mode per stage, RC09 and the gap form, inputs checked before a stage, owner
  question batches, a stale summary caught, evidence source per dimension, named card owners,
  a delivery package from an allowlist.

**Tools**

- **Lead acting as owner** (`tools/stagegate.py`, G17, W03): an answered owner question records
  `answered_by`, and a stage the lead confirmed in the client's place is marked
  `acting_as_owner`. While an answer given by the lead stands, lint warns and the summary states that targets and
  verdicts are not yet the client's; the gate stays open. A past `acting_as_owner` mark stays in
  the record and does not by itself keep the warning once those answers are superseded. The lead confirming a stage as lead
  is the lead's role and does not warn. An answered question without `answered_by` now fails lint (G17): a state file
  from 0.16.0 resumes with `--decisions`, which reads Decided by and does not guess, or with
  `answered_by` added by hand; a placeholder is not an actor, and a new decision ref is
  how an answer is superseded. `scope.lead` holds the lead's name when actors are personal names.
- **Client acceptance separate from stage completion** (`tools/stagegate.py`, G18, W04):
  `acceptance.state` is technically complete, validated by the client's owners, ready for
  delivery, or accepted. Neither access agreed nor six confirmed stages set it; with six
  confirmed and the state unset, lint warns and the gate stays open. With `--since` the state
  moves one step, and a new decision ref reopens or corrects it; the date is not before stage 6
  nor before the previous acceptance. A client state waits until the lead's answers are
  superseded (technically complete may stand while they are provisional). The lead may record
  ready for delivery, not validated or accepted. A combined engagement records acceptance on the
  observability file, after the SRE file's six stages are confirmed and, for a client state,
  after provisional answers on both types are reconciled; neither date is after
  `acceptance.on`. The tool checks those recorded dates and does not open the SRE file.
  Entering accepted needs a new decision ref; an unchanged accepted record passes later
  `--since` checks. The summary and the deck name the state, or "not yet technically complete".
- **Environment check at setup** (`tools/agent/init-engagement.sh`): on the machine running
  init, the requirements it knows how to import (PyYAML; no guessed names, extras or markers), a
  git user name and email, and an HTTP response from `gh` (any status; a local credentials message
  is not one). A requirements line is a package name, optionally one version constraint, and a comment;
  the check imports the package and does not compare its version. The `Allow`
  line is the domain list to copy into the agent tool; init does not apply it, does not show that
  `gh` works where the stages run, and does not set a git identity. A failed check exits 1,
  after init has written its files.

**Build, CI and contributor tooling**

- **Requirements in one place**: `requirements.txt` and a "Requirements" section in
  `CONTRIBUTING.md`. CI and release install it into a virtual environment and print the PyYAML
  version; `scripts/test-tools.sh` stops at once with that hint when PyYAML is missing.
- **Missing PDF tools are named up front**: `scripts/build.sh` and `tools/report-pdf.sh` check for
  pandoc, weasyprint and poppler before they start. The tests that build a PDF say "skipped"
  without them, and fail in CI (`KIT_REQUIRE_PDF_TOOLS=1`).
- **`scripts/lint.sh`**: shellcheck on every shell script and ruff on the Python tools (syntax
  errors and pyflakes, `ruff.toml`), in CI and in the release workflow before the tests; the
  release runs the tests in the same mode as CI.
- **CI supply chain**: the GitHub Actions are pinned to commit SHAs and the pandoc and gitleaks
  downloads are checked against a SHA-256. Dependabot proposes updates to the actions and to
  `requirements.txt`.
- **Templates for pull requests and issues**; Markdown under `.github/` needs no entry in
  `scripts/files.sh`.

## 0.16.0 — 2026-11-23

The agent harness can now be measured on the next engagement: what to record, a tool that
computes the measures, checks on drafted findings, and a report for the owner's decision.
No gate opens or shuts differently.

The harness measures are recorded as the work happens and computed by a tool, before the second
engagement runs on the agent route.

- **Person hours in the state file**: `review_hours` on each review block, written when the round
  is appended; `rework_hours` with the stage's confirmation. Absent reads "not measured", never
  zero. `tools/stagegate.py` checks them (G15) and warns when the file records hours and one is
  missing (W02); `rework_hours` is part of the confirmation, so adding it later is a rewrite (G12).
  No gate depends on them.
- **Finding outcomes and re-checks in the review record** (`templates/review.md`): one row per
  drafted finding at stage 4 (unchanged, bounded, new_input, corrected, severity_changed,
  split_merge), one row per selected re-check (reproduced or not).
- **`tools/harness-metrics.py`** reads those records and prints, per stage: strict and lenient
  shares of findings unchanged, over every finding with a verdict, pending apart; a verdict
  without an outcome row keeps the share a range and the record marked incomplete; changes of
  granularity, of severity and on new input apart; person hours; the agent's span from the
  progress log; the re-checks as "n of n selected". The same for `sre/engagement-state.yml`.
  Rules H01 to H06; [harness-metrics.md](tools/harness-metrics.md).
- **The worked examples** carry their re-checks as tables, and the tests read their measures.
- `method/agent-harness.md` and `practice/pilot.md` say where each measure is written and when;
  the weekly actuals log stays as it was.

Findings are checked one by one against the records they cite, by one checker that the report
export shares.

- **`tools/recordcheck.py findings`** checks each `findings/F-NNN.md` in the format of
  `templates/finding.md`, with no new metadata: file name and title agree; the status is one of
  six, dated; the severity is P1 to P3 with a reason on its line; *What we see* cites evidence and
  *Confidence and limits* says what it does not establish; every F-, G-, E- and D- id it cites
  resolves to a record given (`--findings`, `--gaps`, `--catalog`, `--decisions`); a confirmed
  finding has a row in the verdict batch (`--owner-questions`) with a D- id, and its status agrees
  with that row. One D- id may cover a batch. A record not given reads "not verifiable". Rules
  RC01 to RC09; a clean run says it confirms no claim.
- **One evidence catalog check.** The check `tools/report-pdf.sh` ran in Perl (ids resolve, no id
  twice, window, result and limits filled) is now `tools/recordcheck.py catalog`, which the
  export calls and the finding check reuses; its messages are unchanged. Tables inside code
  fences are no longer read as catalog entries.
- **A confirmed verdict names its decision** (`templates/finding.md`, "Verdicts"); the stage 4
  self-check of both types and the review checklist run the finding check.
- **Fictional records for both types** (`tools/tests/fixtures/records/`): findings, gaps,
  catalog, verdict batch and decision register; the tests break a copy once per rule.
- **SRE prompts tested like the observability ones**: rules, log path, gate command, stage
  file first, the reference linked and not appended, no rule repeated, and golden files for all
  six stages.

A second reading of the drafts is available, and recorded reviews are protected.

- **An optional second reading of drafted findings** (`tools/agent/review-findings.md`): a
  prompt a person starts after stage 4. It reads the findings, the gap rows and evidence entries
  they cite, and the claim rules, and writes recommendations (pass, needs_revision,
  needs_human_review, each tied to a rule and quoting the finding) into a "Second reading" table
  of the review file of a round still open, and nothing else. It sets no status or verdict and
  opens no gate. Before the round is recorded the reviewer marks each row acted,
  agreed_no_change or disagreed; `tools/harness-metrics.py` counts them (H07), not as a
  precision, and the time it costs is in the review hours.
- **Recorded review files cannot be rewritten unseen** (`tools/stagegate.py lint --since REV`,
  G16): every review file the state file named at REV must be unchanged since then; one edited,
  deleted, or never committed is an error. New rounds and their files pass. G11 kept the list of
  reviews; G16 keeps what they say. `check` reads no history.

The second engagement is set up to be measured.

- **The second engagement on the agent route is set up to be measured**
  (`practice/pilot.md`, "On the agent route: before stage 1"): hours, outcome and re-check
  tables, kit version, tool and model, the reviewer's independence and whether the second
  reading runs are settled before stage 1. Its result is a **harness pilot report**
  (`templates/harness-pilot-report.md`): measures copied from the tool, how to read them on a
  small sample, where the drafts went wrong by rule, and the owner's decision against the
  targets of `method/agent-harness.md`.
- **The acceptance shares carry their 95 % Wilson interval** in `tools/harness-metrics.py`, an
  estimate of their uncertainty under a sampling model: 7 of 12 reads 58.3 %, 32 to 81 %. None
  while outcomes are missing.

## 0.15.5 — 2026-11-23

A fix to the PDF.

- **"What is new in this version"** shows the section of the version being built. It showed the
  empty "Unreleased" section at the top of the changelog since that heading was added. The build
  now stops when the changelog has no section for the version.
- **README**: a link to the author's LinkedIn.

## 0.15.4 — 2026-11-23

A README for someone who has never heard of the kit.

- **One screen** says what the kit is: two assessment types, observability and SRE, on one
  method; focused or full; agents on read-only access with a person at every stage; the PDF.
- **Who it is for**: four readers, where each starts and what each gets.
- **A sample finding** from the fictional grocer, in five lines, and what every finding carries.
- **Three ways to use it** (read, run, run with an agent) and the map grouped by the PDF's parts.

## 0.15.3 — 2026-11-23

The kit reads as a book: parts, a two-level contents, chapters in reading order.

- **Eight parts**, each opening on its own page with what it is for: Getting started, Method,
  Observability assessment, SRE assessment, Agent route, Tools, Templates, Practice. The PDF's
  contents list parts and their chapters.
- **Reading order**: each assessment type keeps its model, worked example and templates
  together; in the agent route the rules come first, then each type's stages 1 to 6, every stage
  followed by its reference; the shared templates follow an engagement, from intake to
  acceptance; the kit backlog is last.
- **Uniform titles**: "Observability stage N — …", "SRE stage N reference — …", "Worked example:
  SRE — …", "SRE example: …".
- **Build** (`scripts/files.sh`, `scripts/build.sh`): a `PART: Title | sentence` entry starts a
  part; a chapter list without one builds flat as before, so an edition adopts parts when it
  wants. `tools/tests/test_files.sh` pins the order rules.

## 0.15.2 — 2026-11-23

Readable chapters after the SRE releases, setup fixes, and the client's time in the estimate.

- **Chapters split for reading**:
  - `method/report.md`, new: the report from stage to acceptance (one report per assessment,
    the manifest, closing, acceptance, hand-over), moved from `templates/stage-report.md`,
    which now holds only the stage-chapter template;
  - `tools/agent/setup.md`, new: setting up the engagement repository and the artifact paths,
    moved from `tools/agent/README.md`, which keeps running a stage;
  - each long chapter opens with "What is here" and "Read it when";
  - `sre/README.md`: a table for a lead who knows the observability assessment, what differs in SRE.
- **Setup** (`init-engagement.sh`): a register named by flag and missing makes init exit 1 after
  writing the rest; with the kit in the home folder and the repository outside it, init warns
  that the relative paths name the home folder.
- **SRE estimation**: the client's time (the owner about 1 hour per question batch, 6–8 hours
  focused, 10–12 full) and a 2-working-day answer turnaround, also a client obligation in
  `templates/sow.md`. The team's days stay starting values.
- **SRE mapping** to DORA and Well-Architected, rows 2, 4 and 10 re-checked with best-practice
  ids.
- `scripts/test-tools.sh` prints every failed check of a failing test.

## 0.15.1 — 2026-11-23

Lessons from closing the first SRE engagement: how a report is closed and accepted, owner
questions asked from the registers, and gaps in the SRE pack. Both assessment types.

- **Closing the report** (`templates/stage-report.md`, "Closing the report"): a closing check
  of every decision the report calls open against the decision register and facts ledger; answers
  read against earlier decisions; the hand-over; acceptance as a `D-` row with the summary's
  status; the final PDFs rebuilt from the merged commit. Both stage 6 prompts point to it.
- **Summary** (`templates/report.md`): states the current position, while stage chapters stay
  history with a dated "Later" note; decisions cited with their record ("ADR-007 item 3", never a
  bare "item 3"); a new section 9, Hand-over: open decisions, decided work not yet scheduled with
  its owner, what only the client can do.
- **Owner questions** (`tools/agent/rules/owner-questions.md`, `templates/owner-questions.md`):
  asked from the registers, not the report; each option names one card or record; an answer is
  checked against earlier decisions before it is recorded; every batch is shown in the
  conversation with an answer template, now for observability too. The rule files were
  tightened to pay for it: every prompt stays under 2,500 words, and the observability prompts
  change only in these rule lines and two trims in stage 2.
- **SRE pack**:
  - stage 2: a change-safety target lists every tier-1 workload kind it covers;
  - stage 4: a gap with no target by the owner's choice; splitting a verdict batch over ten;
    severity examples for "process absent, recovery met anyway" and "on-call agreed on paper";
    in the combined format the batch carries the other type's open findings it relies on;
  - the model: a criterion met only on paper reads partial;
  - the catalogue and targets templates give a narrow report table, the full one in the
    evidence bundle;
  - `templates/recovery-proof.md`: a hand-over for a test the client's people run.
- **Records** (`method/records.md`): a kit id is cited with its file where a host's ledgers use
  the same prefix ("roadmap M-3").
- **Report build**: the manifest format is documented as a contract (`tools/assessment-pdf.sh`,
  `tools/agent/README.md`, "The manifest"); an unmatched selector is reported; the evidence
  bundle takes wide record tables without the warning; `tools/report-pdf.sh` no longer fails on
  sources that cite no id.

## 0.15.0 — 2026-11-23

Adds the **SRE assessment** as a second assessment type on the same core. Observability stays
the root type and is unchanged: its six assembled prompts are byte-identical apart from two
rule lines, and an engagement set up without `--assessment` gets exactly the 0.14 layout.

- **SRE type** (`sre/`):
  - `sre/README.md`: the focused, full and combined formats, scope limits, the calendar,
    starting values for estimation (an SRE engineer column), the combined format with overlaps
    scored once, the report, setup and prompts, and how SRE is added to an observability
    assessment already under way ("In sequence");
  - `sre/maturity-model.md`: 10 dimensions with level criteria, mapped to DORA's four keys and
    the reliability pillar of the Well-Architected Framework, and the overlap table with the
    observability model;
  - six agent stages in `sre/agent/`, each with a reference file and a skill
    (`oa-sre-stage-N-*`);
  - templates: service catalogue (`S-`), reliability targets (`T-`, with a target level per
    dimension and a premise column), readiness review, recovery proof, and SRE rows for the
    data request and interview guide;
  - a synthetic worked example with CSV exports, checked in CI.
- **Setup by type**:
  - `init-engagement.sh --assessment observability|sre`, repeatable; SRE files go to
    `<work>/sre/`, owner questions and findings stay shared;
  - registers named by `--facts`, `--decisions` (a file or a folder of ADRs) or `--risks` are
    the host's and are never created or written;
  - paths written into the engagement are relative to the repository;
  - `install.sh --rules` installs only the rule skills.
- **Tools**:
  - `prompt.sh --assessment sre N`;
  - `tools/baseline.py`: baseline numbers (`B-`) from CSV exports of deploys, incidents and
    pages, a window per input, an optional incident `class`, and `--no-rotation`;
  - `maturity.py`: a model per type (`model: sre`) and `--pair` for the combined format;
  - `stagegate.py`: the assessment type (G13) and the recorded sample re-check (G14);
  - `assessment-pdf.sh`: title and file prefix follow the types in the manifest.
- **Core**: one row or link per document for the second type (offerings, estimation, getting
  started, report, finding, SOW, executive deck, records); the consistency check covers `sre/`
  and checks that the shared method sentences match in both types' stage prompts.
- Calibrated on a test run on a real engagement before release; only generic lessons
  entered the kit.
- CI writes the word delta of each pull request to the job summary.

## 0.14.0 — 2026-11-21

Closes the gaps found in the 0.13.2 retrospective: the method says each thing once, the agent
route has a path for every file, and the stage prompts are shorter.

- **Engagement calendar** (`method/getting-started.md`, "3. Calendar"): weeks 1–6 of the
  full assessment with phases, playbook steps, agent stages, meetings and client deliveries,
  and a three-week focused variant. Other documents link it instead of restating weeks.
- **Roles, records and ids defined once** (`method/records.md`):
  - who sets which status;
  - the decision register and when a decision also gets an ADR (new `templates/adr.md`);
  - one registry of id prefixes (`D-` now means only the decision register);
  - every status set.
- **One report model** (`templates/stage-report.md`): a summary chapter (`summary.md`, from
  `templates/report.md`) rewritten at each accepted stage, plus a chapter per accepted stage,
  assembled by `tools/assessment-pdf.sh`. The executive deck names the chapters it is built
  from.
- **Consistency check** (`scripts/consistency.py`, run by the guardrails):
  - week numbers outside the calendar;
  - id prefixes missing from the registry;
  - incomplete status lists;
  - stage gate phrases that differ between the README and the prompts.
  Exceptions go in `scripts/consistency-allow.yml`.
- **Agent route**:
  - one table of artifact paths, with who makes and who reads each file (`tools/agent/README.md`), checked by a test;
  - stage 1 keeps raw exports in `exports/` and the code scan in `scan.md`;
  - a risk register (`templates/risk-register.md`, `R-`; `init-engagement.sh --risks`);
  - findings that people write before stage 4 are an input to it, and stage 4 reconciles rather than redrafts;
  - getting started §6 gives the first-confirmation lint as numbered steps.
- **Intake**:
  - `templates/kickoff-note.md` and `templates/interview-guide.md`;
  - new data request rows (HAR captures, billing, golden journey access, monitoring access per object class), each with "Needed by (week)".
- **Phases of the full assessment**:
  - golden journey proof has a template (`templates/golden-journey-proof.md`) and a week;
  - Operationalize is an optional priced phase (estimation, offerings, SOW);
  - "30/60/90" is gone from the report, SOW and deck;
  - client review rounds and stage reviews are told apart.
- **Worked example in the current method**:
  - records with ids;
  - an agent thread for stage 3 in `example/agent/`;
  - a maturity profile in `example/maturity.yml`, checked in CI (`tools/tests/test_example.sh`).
- **Shorter stage prompts**:
  - stages 2 and 3 keep their steps in the prompt and move rules and tables to `tools/agent/reference/`;
  - claims are one numbered checklist;
  - every assembled prompt is at most 2,500 words (tested);
  - `scripts/word-delta.sh` reports the word delta against a base.

## 0.13.2 — 2026-11-14

- **A "live" signal is confirmed through another path** than the agent's query: lesson 21 in
  `method/lessons.md`; what the person confirms in stages 1 and 3; the harness table in
  `method/agent-harness.md`. Re-running the agent's query shows it repeats, not that the
  signal is live.

## 0.13.1 — 2026-11-14

- `tools/agent/init-engagement.sh --force` no longer replaces `engagement-state.yml`: it holds
  the stage confirmations, and `--force` is for refreshing the instructions and skills after a
  kit upgrade.

## 0.13.0 — 2026-11-14

- **Engagement setup in one command** (`tools/agent/init-engagement.sh`): writes the agent's
  standing instructions (`AGENTS.md` or the file your agent tool reads, from the new
  `templates/agent-instructions.md`) with the paths filled in, the stage-gate state file, the
  owner-questions file, the progress folder, a facts ledger and a decision register, and
  optionally installs the skills.
- **Getting started with the agent stages** (`method/getting-started.md`, section 6): the
  whole route with an agent, from setup to the last confirmed stage, and what the person does
  at each step.
- `tools/agent/skills/install.sh` no longer reports "kept 0" when it kept nothing.

## 0.12.0 — 2026-11-14

- **Stage and rule skills** (`tools/agent/skills/`, optional): a skill per stage that only the
  person starts, and a skill per shared rule that the agent reaches for unasked. Each points
  at the stage prompt or rule file and copies nothing; `install.sh SKILLS_DIR` installs them
  into an engagement with this kit checkout's path.
- **Owner questions as a written batch** (`templates/owner-questions.md`): one decision per
  question in plain words, what it blocks, candidates marked with what each rests on, the
  answer recorded in the decision register before use; with a verdict batch for the findings
  after stage 4. The shared owner-questions rule hands questions over in this format.
- **Engagement glossary in the spec** (`glossary` in `observability-spec.yml`): the names of
  journeys, functions and attempts, fixed in stage 2 and used after it. `tools/speclint.py`
  reports an item without an entry (SL021), a renamed item (SL022), a term defined twice
  (SL023) and an entry naming an unknown id (SL013). The worked example has its glossary.
  An existing spec without a glossary now gets one SL021 warning, which fails `--strict`.
- **The build fails on a missing chapter.** `scripts/build.sh` stops and names every file
  listed in the build (or in an edition's config) that does not exist. Before, it printed a
  warning and produced a PDF without the chapter.

## 0.11.0 — 2026-11-14

- **Rules every agent stage shares, in one place** (`tools/agent/rules/`): common boundaries,
  citing evidence, claims within what was checked, owner questions, the progress log. The six
  stage prompts name them instead of copying them; stages 2, 4, 5 and 6 now carry the claim
  wording rules and the rule on secrets, which only stages 1 and 3 had. `tools/agent/prompt.sh N`
  assembles a stage with its rules into one prompt to paste.
- **Stage gate in a file** (`templates/engagement-state.yml`, `tools/stagegate.py`): each
  stage's status, who confirmed it, when, and the decision-register reference; the owner
  questions that block a stage. `check N` says whether stage N may start; `lint` checks the
  file, and with `--since REV` that no review was edited and no confirmation rewritten. Every
  stage runs the check first and stops on a shut gate (`rules/boundaries.md`); the agent never
  sets a stage confirmed.

## 0.10.0 — 2026-10-23

- **Two licences.** Text stays under CC BY 4.0; the code in `tools/` and `scripts/` (`.py`, `.sh`,
  `.pl`, `.css` and the test fixtures) is under Apache 2.0 (`LICENSE-CODE`), which carries the
  patent grant code users expect. Each code file has an SPDX line; the PDF footer names both.
  Releases up to 0.9.0 stay available under CC BY 4.0.

## 0.9.0 — 2026-10-23

- **Roadmap from the stage-6 plan** (`templates/roadmap.md`, shape A), from the first
  engagement's roadmap: milestones grouped along the per-alert paging gates; every work item in
  exactly one milestone, checked by a script; dependencies only backwards; an exit result that
  is a recorded test or a configuration read; a recommendation delivered only when its work
  items' exits are recorded; no dates until the executor is known, effort as engineer-day ranges
  from a stated size mapping; per milestone what it moves on the profile and what it changes in
  the architecture. The launch-to-BAU milestones stay as shape B. The stage-6 prompt and the
  playbook point to it.
- **Two lessons told as cases** (`method/lessons.md`): read the bill before sizing telemetry
  work, with no formula, because reading and attributing it depends on the platform; and a living
  book behind the client's sign-in as the working view beside the report of record.
- **First pilot measurement of the harness** (`method/agent-harness.md`): count acceptance on
  findings with a verdict, strict and lenient; record person hours while each stage runs, because
  rebuilt from message timestamps they are only a wide range.

## 0.8.1 — 2026-10-22

- **Report PDF:** a two-column table with an empty header — a list of labels and values such as
  "Checked", "Main limits", "Next step" — keeps its label column whole; a long value had squeezed
  the labels until they broke letter by letter.
- A table row in a stage report is kept on one page, so a row's id no longer stands alone at the
  foot of a page with its text on the next.

## 0.8.0 — 2026-10-22

- **One report for the whole assessment**, from the first engagement, where the client was
  handed a dozen PDFs (stage reports, notes, question lists, batches, re-checks, plan, drafts):
  the client now reads two documents — the assessment report, which grows by a chapter per
  accepted stage and opens with the current state, and the evidence bundle with every record and
  catalog. Sources stay per stage; `tools/assessment-pdf.sh` builds both from a manifest that picks
  each file's sections, and fails when an id the report cites is not in the bundle. Working files
  stay in the repository as history (`templates/stage-report.md`).
- `tools/report-pdf.sh`: `--part` sets the footer's middle field; with `--external` the cited
  evidence ids are checked even when the sources hold no catalog of their own.
- **Five verdicts for a finding**, from the first engagement's stages 4–6 and their reviews:
  confirmed, disputed (with the reason), refuted, inconclusive, resolved. Did not reproduce is
  not refuted; a claim is bounded to its window and scope before its verdict; a decision record
  is not technical evidence; confirmed does not mean fixed. Verdicts are the owner's; re-checks
  are read-only evidence with their own ids (`finding.md`, stage-4 prompt, review checklist).
- **Paging is admitted per alert**, not by a maturity level: a gate of alert quality, response,
  outside-in and a tested independent delivery path; one responsible person is not a rota; a
  recorded test is not a passed gate; where failure and delivery tests run; synthetic identities,
  blocked checks and missing data per input (`spec-set/slo-alerts.md`, stage-3 prompt).
- **Support mode** asked at intake: hours of use and who is responsible in them. Working-hours
  support without off-hours on-call is an agreed mode, not a defect; dimension 8 is read against
  it; a silent answer is "not confirmed by the evidence".
- **Stage 5:** levels may be provisional before the verdicts and are re-read by a dated entry;
  wording within the evidence; dimension 12 in sequence, inputs first (`maturity-model.md`).
- **Stage 6:** three kinds of record — `REC-` on confirmed findings only, `V-` verification
  tasks, `W-` work towards an accepted decision; a confirmation batch before the first `REC-`;
  no dependency cycles; done when is a reproducible test, not a production event; sizes are
  not durations.
- **Harness:** a reviewer's recommendation stays one until the owner approves; owner decisions
  are recorded by the session the owner spoke to; progress-log times read from the clock;
  parallel agents commit only their own files.

## 0.7.3 — 2026-10-22

- **Report PDF:** a short code token such as a commit hash stays on one line (a change-history cell
  broke `8a71785` character by character); table headers break only between words, so a narrow
  `Confidence` column keeps its header whole; `--stage "Stage 5"` no longer prints "stage Stage 5"
  in the title and footer.

## 0.7.2 — 2026-10-22

- **Ids stay whole in the PDF:** a narrow table column broke `F-06` at its hyphen, so the text
  no longer held the id; the HTML post-processing (`tools/wide-tables.pl`) keeps every stable id
  on one line. Long paths and code in cells now wrap anywhere, so a wide catalog table no longer
  runs off the page and cuts its right-hand columns; a report row may break across pages.
- The evidence-catalog check accepts a catalog kept as a table (first cell the id; window,
  result and limits columns filled), as stage 4's is, so later stages can cite it with
  `--external`.

## 0.7.1 — 2026-10-22

- **The kit's own PDF follows its layout rules**, from the review of 0.7.0: a chapter with a
  table wider than six columns is set landscape as a whole (`tools/wide-tables.pl` marks such
  tables in stage reports too); chapters no longer force a page break, so no page is left with
  a line or two; orphans and widows held.
- **Stages 5 and 6 in the stage-report template:** their chains and required fields (the
  profile without an overall number, the empty search behind a level 1; every confirmed finding
  answered or left out with a reason, every decision with its decider).
- **A severity scale** in `finding.md`: P1, P2, P3 by what happens when the defect meets a
  failure, not by whether it was seen in production; apart from confidence, implementation
  priority and the paging severity of an alert; provisional where cause or impact is not
  established; linked findings assessed together. From the first engagement, where the review
  moved five severities.
- `tools/report-pdf.sh` checks the evidence catalog: every cited `E-` id resolves (here or in an
  `--external` report), no entry id repeats, each entry states its window, result and limits.
- A short filled example next to the report skeleton; the kit's PDF opens with what is new in
  the version; the backlog is in step with the text.

## 0.7.0 — 2026-10-22

- **Stage reports in two levels, from the review of the first engagement's stages 1–3** (content
  rated ahead of form): a common skeleton, `templates/stage-report.md` — the result first, scope
  and method, main results by stable id, records (observed, expected, difference, consequence,
  evidence, confidence, limits, next action, done when), decisions and open questions, an
  evidence catalog of `E-` ids, the changes of the version. History, the decision register, the
  full spec and the progress log travel with the report as files at a commit, not reprinted.
- Decision, implementation and verification are separate statuses everywhere; a finding also
  carries severity with its reason, confidence and limits, and a closing criterion
  (`templates/finding.md`).
- One export for every stage report: `tools/report-pdf.sh` with `tools/report.css` (A4
  portrait, 10.5 pt text, 9 pt tables, contents and bookmarks, repeated table headers, footer
  with project, stage, version and page). It fails when an id cited in the sources is not in
  the PDF's text or a font is not embedded. Tested in CI.
- Stage prompts 1–4 ask for this form: one page of result first; commands in the evidence
  catalog, not in the tables; the stage-2 notes written around the resulting contract with
  superseded decisions marked; at stage 3, what a signal count counts, separate fields for
  absent, differs, not verified and observed failure, and separate candidates for different
  fixes.
- `tools/report-pdf.sh` also fails on HTML in the Markdown and names tables wider than five
  columns; the review template gains a checklist for the report's form and the finding's new
  fields, and the signal states read as speclint accepts them.

## 0.6.2 — 2026-10-21

- **From the first stage 3 and its review:** speclint accepts the four signal states the stage-3
  prompt names — `live`, `differs`, `to_build`, `not_verifiable` — and SL002 asks for evidence
  on every state but `to_build`; the first run had to store "differs" as `to_build`.
- New claim rules, from the review of the first gap: absence in every layer read is not a
  location, and a missing header alone does not establish a source; a remedy is stated with
  the case it leaves and the test that shows it; a health signal vouches for its own stream
  only; "not implemented" is not "cannot be computed".
- Stage 3: a window read for an event starts before it, with margin — the first run's windows
  began one minute after the origin errors they were looking for; a layer the agent cannot
  read is `not_verifiable` with an owner question, and a read the owner then allows in the
  system's own console is a dated addition by the person, recorded as status, path template,
  host class and time only.
- How an agent gets single-sign-on credentials its SDK cannot refresh is settled before the
  run (in-process from the CLI, never printed or written).
- **From closing the first stage 2:** a decision that changed a definition is followed into
  every source that stated it, and a source outside the agent's write paths is listed as a
  follow-up for the person; a later decision that changes the basis of an earlier one (a
  window, a unit, a cadence) sends the derived values back to `proposed` with a question.
- Every stage prompt names one scratch directory for temporary files; a temporary file
  elsewhere is a write outside the boundary, logged, and the person checks for stray files
  before confirming. The first run wrote lint output outside its paths twice.

## 0.6.1 — 2026-10-21

- **Stage 3 packaged as a prompt** (`tools/agent/stage-3-gap.md`): signal states with evidence
  from the estate, SLIs computable today as readings, alerts and their inputs, the detection
  matrix for each P1 (proven, scenario written, residual risk), paging readiness shown or not
  shown, telemetry health, questions carried from stage 2, blind spots. Read-only: no fault is
  injected and no test traffic sent to production by the assessment. 0.6.0 named the matrix
  and the gate but had no prompt that asked for them.
- **Stage 5 packaged as a prompt** (`tools/agent/stage-5-maturity.md`): the highest level fully
  shown per dimension, its evidence and confidence, `not_scored` where nobody looked, no overall
  number, clean under `tools/maturity.py`. All six stages now have a prompt, in order.

## 0.6.0 — 2026-10-21

- `scripts/sync-denylist.sh`: the denylist lives in a private file outside the repository; the
  script puts it into the CI secret and the local git-ignored copy, and refuses an empty list.
- **From the review of the first real stage 1:**
  - Stage 1 packaged as a prompt (`tools/agent/stage-1-inventory.md`): one status per object
    (confirmed, differs, not found, not verifiable) whose counts sum to the rows; claims stay
    within what was checked (window and place; evaluation is not detection; absence is not a
    defect; an OK by the missing-data setting says so; totals are not attributions; a difference
    is not a cause); confirmed blind spots go to the risk register at once.
  - Harness measurement: first engagements are pilot measurements; agent time is not compared
    with the estimate's person-days; a re-run sample is "n of n selected checks reproduced",
    not an accuracy estimate.
  - Spec: each function names its `requirement` (SL017, warning) and keeps its `current` state
    with inventory evidence apart from the target; SLOs and alerts carry `status` proposed or
    confirmed, and paging needs both confirmed (SL018). The linter says a clean run is
    structural only. Stage 2 prompt and review checklists follow.
- **From the first run of stages 1 and 2:** inventory rows carry stable ids (`L-01`) that later
  stages cite instead of line numbers; an agent never decides a question addressed to the owner
  and reads only the paths its prompt lists; stage 2 starts by reconciling the sources of
  requirements with the owner; assessment work runs on its own branch from the first stage;
  person hours are recorded per stage, and a change of granularity is counted apart from
  errors. Spec linter: unknown keys are reported (SL019), an engagement's own field is
  prefixed `x_`.
- **From the review of the consolidated journey model:** stage 2 makes success checkable
  (states, empty case, time bound, or an open question for the owner); reconciles ambiguous
  outcomes per operation type with acceptance scenarios, a schedule alone is not a path; maps
  business, monitoring and synthetic layers by exact ids in both directions instead of merging
  them; drafts a legacy → current table for names. Claims: defined in code is not emitted; a
  document's statement carries its date. Review checklist and spec skeleton follow.
- An owner's answer given in a working session is recorded in the client's decision register
  before a document cites it; alert and check lists separate live, historical and planned.
- **From the review of the first stage 2 and of the changes it led to:**
  - Proof that an operation took effect links the change to that operation (its key or its
    own stamp); a state any other writer could have produced leaves it undetermined.
    Composite operations are settled per mutation and get their own acceptance scenario.
  - Count SLIs separate no traffic from telemetry unknown; with no valid window an SLO reads
    "no estimate". A value an agent fills in where a decision left it open is marked as its
    reading; a decision does not stand in for evidence.
  - Claims: a mechanism is described per way it runs; a measurement names its method; a
    passing check shows only what it ran.
  - The review bundle is generated from the committed versions it cites, with their commits
    and the confirmed baseline. Agent permissions enforce network calls as well as paths.
  - Spec linter: a key repeated in one mapping is an error (SL020); YAML would keep the last
    value without a word.
- **From an SRE review of the first run:**
  - Stage 2 adds four steps: each taxonomy row gets a `user_impact` (blocked, degraded,
    unaffected, unknown; checked by SL015); each SLO states its error budget in the SLI's own
    units, with burn-rate alerts in shadow and a budget policy left to the owner; a table of
    how the telemetry itself fails and what that reads as today; the volume per evaluation
    window, with insufficient windows marked.
  - The SLO and alerts skeleton gains the volume and budget columns, burn-rate alerts,
    telemetry health, a paging readiness gate (owner, rota, acknowledgement, escalation,
    runbook, delivery test, fallback — shown, not stated) and a budget policy table.
  - The gap stage records how each P1 alert's detection is shown: proven, scenario written, or
    residual risk with an owner; faults are reproduced on a stage or during implementation,
    never injected in production by the assessment.
  - Acceptance tells spec validated from runtime validated.
- Spec linter: an SLO's subject may be a journey, for one SLO over a journey's functions;
  paging on it needs every function's signals live (SL011).
- **Progress logs:** each agent stage keeps `progress/stage-N.md` in the engagement repository —
  the plan with its step count, each step started and done, each commit with its hash, each
  stop with the reason. The person reads it while the agent runs; the first and last times are
  the agent's elapsed time for the pilot measurement.

## 0.5.0 — 2026-10-21

- Each release also carries the PDF under a fixed name, so
  `releases/latest/download/observability-assessment-kit.pdf` always serves the newest one.
- Release notes come from this file.
- **Staffing: the lead is full time; the engineer and the architect join by scope.** The
  capacity check adds roles in order (lead alone → with an engineer → with an architect) only
  when the days do not fit; offerings and getting started say the same.
- **Statement of work and acceptance record** (`templates/sow.md`, `templates/acceptance.md`):
  one SOW skeleton for the four formats — scope in units, client obligations, change control by
  the increments table, staffing — and a per-deliverable acceptance record with evidence, known
  limitations, go / no-go and hypercare BAU readiness.
- **Privacy checklist** (`templates/privacy-checklist.md`): personal data in telemetry — what to
  ask and check in week one, rules for the instrumentation contract, HAR sanitisation, the
  team's own data, red flags; scores maturity dimension 11.
- **AI-ops boundary checklist** (`templates/ai-ops-boundary.md`): what the client's anomaly
  detection and assisted investigation already decide, where the assessment builds on it, one
  condition pages once; scores dimension 12.
- **Agent stages packaged** (`tools/agent/`): task prompts for harness stages 2, 4 and 6, each
  with boundaries, inputs, an output contract, a self-check and what the person confirms.
  Tool- and model-agnostic.
- **Executive deck skeleton** (`templates/executive-deck.md`): thirteen slides for the read-out,
  each title a claim, maturity as a profile, the decision request last.
- **Intake by tool class:** section G of the intake questionnaire (questions 32–54) for APM
  suites, metrics-and-logs stacks, OpenTelemetry pipelines, cloud provider monitoring and
  estates with several tools.
- **Code scan, after its first use on a real codebase:** hits counted apart in code, tests and
  docs; generated files and files above 512 KB skipped (a scan that took minutes on data
  directories now takes seconds); the retry class matches calls and settings, not the word in
  labels and prose (about 60 % fewer leads, none lost that mattered).

## 0.4.0 — 2026-10-21

- **Tool-agnostic collection.** The kit names classes of capability and of configuration
  object, never a product. The code scan's built-in patterns are vendor-neutral; a tool's own
  signatures come from a file in the engagement repository (`--signatures`). The vendor
  exporters of 0.3.0 are replaced by an estate export by object class that works for any
  monitoring tool (`tools/collect.md`).
- **Maturity: level 1 needs evidence too** — the export or query that came back empty. A level
  nobody looked for is *not scored*. The maturity calculator enforces it (M07).
- **Alert ownership is decided with the client**, by maturity and organisation (service team,
  platform SRE or operations centre); until then the alert stays in shadow. The worked example
  leaves it open.
- **Lead at most half time** in every format. The capacity check now shows the lead over the
  calendar in the full assessment; how that is covered is open.

## 0.3.0 — 2026-10-21

- **Estimation model** (`method/estimation.md`): person-days by role and phase per format,
  increments per journey, service, tool and review round, a capacity check, contingency for our
  own risks. Starting values, to be calibrated after the pilot.
- **Review rounds and checklists** (`templates/review.md`): a round record with verdicts and a
  checklist per deliverable.
- **Pilot protocol** (`practice/pilot.md`): the first assessment led by someone new, with a help
  log, an actuals log and four exit answers.
- **Tools:** spec linter (`tools/speclint.py`, with `observability-spec.yml`), maturity
  calculator (`tools/maturity.py`, with `templates/maturity.yml`), a week-one code scan and two
  vendor exporters (replaced in 0.4.0).
- **Agent harness** (`method/agent-harness.md`): agents draft, people confirm; inputs → model →
  gap → recommendations, the release check, and when the harness may be relied on.
- Worked example: the C1 event the attempt model needs (four events in M2). Error taxonomy:
  class `none` for a condition that looked like an error but the operation took effect.
- Python allowed in the kit; tool tests run in CI and on release.

## 0.2.2 — 2026-10-21

- Offerings: starting scope limits per format; 4 weeks of hypercare, closed at 80 % actionable
  P1 firings; 5 client developer days for the golden-journey proof.
- Worked example: an unclassified code gives an unclassified attempt — bad, but kept apart from
  ambiguous; reconciliation reads the slot hold too and releases orphan holds.
- SLO skeleton: a caller defect pages when it blocks customers at P1 scale; routing by impact,
  not by class.
- Build: other editions can hold the kit as a submodule and build with `--config`.

## 0.2.1 — 2026-10-21

0.2.0 was reviewed as two different local builds and never released; 0.2.1 carries it.

- **Getting started**, a **fictional worked example** from request to acceptance, and
  **skeletons for the nine spec-set documents**. The engagement knowledge base is optional.
  "Scrappy" assessment renamed *focused*.
- Error taxonomy: *ambiguous* means the business outcome is unknown and needs reconciliation;
  an overloaded code is a gap, classified by context.
- SLO rules: valid and good decided per SLI; one bad predicate per SLI.
- Maturity model: capability, not technology; the score is the highest fully evidenced level;
  partial, not scored, N/A and confidence defined; no overall average; dimension 12 optional.
- Offerings: the golden-journey proof needs stage access and a client developer; the end of
  paid hypercare is not BAU acceptance.
- CI: pull requests from forks run the public checks; the PDF is checked on every build.

## 0.1.0 — 2026-10-21

First public release: method, maturity model, lessons, templates and the practice guide; PDF
build, guardrails and release pipeline.
