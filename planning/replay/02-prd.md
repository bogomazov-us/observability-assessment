# Replay: requirements (phase 2)

**Status:** draft, revision 2 after the first architecture review. Decisions D1 to D12 were
confirmed by the owner on 2026-12-07, D13 on 2026-12-14 and D14 on 2026-12-17. **Inputs:** [01-brief.md](01-brief.md),
[open-questions.md](open-questions.md).

## What changed in revision 2

The first review found that the draft compared a new harness with a result produced under
other conditions (another model, live evidence, the owner at hand), so a difference could not be
put down to the harness. Revision 2 makes a replay a **controlled experiment first and a
comparison second**:

- two arms, the engagement's own harness version and the candidate, under identical conditions
  (D9); the confirmed result is the reference both are read against, not the control;
- stage 4 only in the first version (D1), with the reference findings sorted by whether the
  snapshot can support them at all (D10);
- agreement is what a person adjudicates; the tool only groups findings that may correspond
  (D11);
- client data in a retention-controlled store outside ordinary git history, and an execution
  boundary that is enforced, not instructed (D8, D12).

## What the stage inputs allow

| Stage | Reads | Replay from a snapshot |
|---|---|---|
| 1 Inventory | code checkout, live monitoring estate | No: needs the code and the estate |
| 2 Target model | captures, code checkout, stage 1 scan and exports | Not without a code snapshot |
| 3 Gap | stage 2 spec, code checkout, live estate and logs | Not without live results |
| 4 Findings | confirmed spec and gap, scan report, exports, facts ledger; and its own read queries and code reads | In part: drafting from the evidence stages 1 to 3 recorded; its own new reads cannot be repeated |
| 5 Maturity | findings with verdicts, gap, spec, inventory | From committed files, but a comparison contract is not defined yet |
| 6 Recommendations | findings, decision register, maturity, kickoff note | As stage 5 |

Stage 4 is where the harness target is measured ([agent-harness.md](../../method/agent-harness.md#measuring-the-harness)).
The first version replays stage 4 alone.

The table reads the observability stages. The SRE assessment ([sre/README.md](../../sre/README.md))
has six stages of its own, with its own prompts under `sre/agent/` and its files under `sre/`;
its stage 4 is in the same position: it drafts from the confirmed outputs of SRE stages 1 to 3
(the service catalogue, targets, baseline numbers, gap and exports), and its own new reads cannot
be repeated. The first version replays stage 4 of either type (D13).

## Decisions

| # | Question | Decision | State |
|---|---|---|---|
| D1 | Scope of the first version | Stage 4, isolated. Stages 5 and 6, chained runs and stages 1 to 3 are later versions | confirmed 2026-12-07 |
| D2 | What the snapshot holds | Stage 4's inputs as they stood at the input boundary (D4), sorted into artifact classes; no code checkout, no live access. The original stage's own drafts, reviews and verdicts are never inputs | confirmed 2026-12-07 |
| D3 | Chain or isolated | Isolated: the replay reads the confirmed outputs of stages 1 to 3 | confirmed 2026-12-07 |
| D4 | Input and reference boundaries | Two commits named by the person for the first version, each with a reason: the **input commit** (the last commit before the original stage 4 began drafting) and the **reference commit** (the confirmation that closed that same run of the stage). Recorded in the manifest. Automatic discovery is a later version; new engagements record the input commit when a stage starts | confirmed 2026-12-07 |
| D5 | Runs | Three runs per arm as an exploratory budget, more allowed when a difference could change a release decision. Reported as each value, the median and the range; no rule infers significance from overlap | confirmed 2026-12-07 |
| D6 | Questions and checks the replay would make | Recorded, never sent: "would ask" (owner question) and "would check" (a code or estate read). Counted against the input: a question already open at the input commit, or a check matching an entry of the input's evidence catalogs (same kind, source, query or path, and purpose), is not new; when the catalog does not state a field needed to compare, the check is "comparability unknown" (amended 2026-12-07) | confirmed 2026-12-07 |
| D7 | Granularity | Per finding group and per finding, by severity and dimension; never pooled across engagements | confirmed 2026-12-07 |
| D8 | Client leave | Written leave recorded as a decision before a snapshot is kept, naming: purpose, store, processing environment and model provider, who may run a replay, the data categories, the period, and deletion. The kit gives a SOW clause; an edition words it for its own contracts | confirmed 2026-12-07 |
| D9 | Control | Each replay runs two arms on the same snapshot, model configuration, workspace and comparison: the **baseline** (the harness version the engagement used) and the **candidate**. A version effect is read only between the arms. If the baseline cannot be run, the result is labelled "historical agreement under restricted evidence" and attributes nothing to the version | confirmed 2026-12-07 |
| D10 | Reference population | A person sorts the confirmed stage 4 findings before any run: **eligible** (supported by evidence in the snapshot), **unavailable** (rests on reads made during stage 4), **uncertain**. Agreement is computed on eligible findings with verdict confirmed or resolved, findings supplied to the run excluded (amended 2026-12-07). Refuted findings feed a separate measure, "refuted claim repeated". Disputed and inconclusive findings, and the uncertain ones, are reported and left out of both | confirmed 2026-12-07 |
| D11 | What the tool decides | The tool groups findings that may correspond and flags structural differences (severity, dimension, model, evidence). Whether two findings say the same thing is adjudicated by a person: equivalent, partial or different. No language model judges agreement in the first version | confirmed 2026-12-07 |
| D12 | Execution boundary | The replay agent runs where client credentials, client tool servers, git remotes and every network endpoint other than the approved model endpoint are absent; the frozen inputs and the kit are read-only; the confirmed reference is not present. A preflight check verifies this before each run. The technology (container, virtual machine, separate account) is the person's choice | confirmed 2026-12-07 |
| D13 | Assessment types | The first version covers stage 4 of either assessment type, observability or SRE. A combined engagement is replayed once per type: each type has its own state file, boundaries, snapshot, reference, eligibility sheet, runs and report, under the one retention record of the engagement. A replay reads one type's stage 4 only; results are never pooled across types, as they are never pooled across engagements (D7). A finding belongs to the population of the stage that produced it, read from the history or attributed by a person; its Model line describes it and never decides membership. The leave lists the types it covers | confirmed 2026-12-14 |
| D14 | Frozen reference evidence provenance | At snapshot time extract only the defined stage 4 evidence IDs from the pinned reference catalogue into a separate per-type index in the store. Bind it to manifest v3 and verify it offline. The runner never sees the index. Grouping uses it to distinguish reference-local evidence from unresolved citations | confirmed 2026-12-17 |

## Functional requirements

**Retention and storage**

- FR1. A retention record, kept with the snapshot, names the decision ref, the approved store,
  the approved processing environment and model provider, the responsible person, the data
  categories, the assessment types the leave covers (D13; processing of a type not listed is
  refused), whether it covers the other type's shared context in a combined engagement (findings
  copied as context, state metadata read for attribution), and `delete_by` (a date, inclusive, read in UTC). The decision ref must resolve
  to exactly one decision of the register, with the uniqueness rules the gate checks already
  use.
- FR2. Snapshots, run outputs, comparisons, reviews, agent transcripts and temporary workspaces
  are client data under that record. They are kept in the approved store, outside ordinary git
  history unless the leave names git history and how it is purged. The engagement repository
  may keep control metadata only: the manifest of paths and hashes, the retention record, the
  run ledger. The first version supports only an external store, an absolute path that does not
  overlap the engagement repository; the git-history exception is deferred to a later version,
  and the retention check refuses it until then (story 1.1).
- FR3. Every operation that processes client data (snapshot, verify, eligibility, prepare,
  collect, group, report, the measures) refuses after `delete_by` or once the leave is withdrawn
  (a later decision). Stopping a run and deleting are exempt and stay available. On expiry or
  withdrawal an active run is stopped and its outputs are not collected; the person deletes the
  store, every registered workspace, backups and any copy the model provider retains (as the
  leave names it), and the tool lists what to delete and checks afterwards what it can see.

**Snapshot**

- FR4. A replay names its assessment type (D13); the type's state file is the one read. A tool
  checks the two boundaries before writing anything: the input commit is on the
  first-parent history of the reference commit; at the input commit stages 1 to 3 are confirmed and stage 4 is not;
  at the reference commit stage 4 is confirmed, and it is the first confirmation of stage 4 after
  the input commit (so both belong to one run of the stage). The person's reasons are recorded
  beside these checks, not instead of them. It then writes the snapshot of stage 4 from the
  input commit: each file with its artifact
  class (confirmed earlier-stage output, owner answer before the boundary, pre-existing finding
  written by a person, register, questions), its SHA-256, and the source commit. Pre-existing
  findings are marked as supplied: reproducing one is not a discovery. In a combined engagement the
  shared `findings/` folder is split by provenance, the stage that produced each finding, read
  from the history or, where it cannot settle it, from a person's attribution record: for the
  input before the manifest is written (the snapshot refuses until then), for the reference with
  the eligibility sheet before either arm's first run. A finding the other type's stage produced
  is context, never supplied and never in the reference; one attributed unresolved is in neither
  type's population, outside agreement and the discovery measures, and listed apart.
  Supplied and context identities are frozen by original id (architecture, "Assessment types").
- FR5. The reference is written from the reference commit, kept apart from the snapshot and
  never placed where the replay agent can read it. The same isolation applies to the separate
  [reference evidence index](03-architecture.md#frozen-reference-evidence-d14) (D14).
- FR6. Before every run the manifest is verified against the stored files: a missing, changed
  or unexpected file stops the run. Verification does not depend on the original repository
  still holding the files. Verification covers the index and its binding to the reference
  commit and assessment type, including when the catalogue was explicitly empty.
- FR7. A person records the eligibility of each reference finding (D10) before the first run:
  every reference finding exactly once, no other id. `prepare` refuses until it is complete; its
  hash, and in a combined engagement the reference attribution record's, is then frozen in the manifest, both arms run under the same hash, and grouping refuses if
  it changed.

**Run**

- FR8. A run uses the stage 4 prompt and rule files of its arm's kit commit unchanged, in a
  workspace laid out as an engagement repository, with an adapter for the workflow controls
  (architecture, "The workflow adapter"). Each run starts in a fresh context with no earlier
  run's output and no persistent agent memory.
- FR9. A run records: its assessment type, arm, kit version and commit with a content hash, agent tool and version,
  model identifier and settings, the execution environment, start and end time, and its state
  two separate fields: the execution outcome (completed, blocked, failed, stopped) and the
  collection status (prepared, running, collected, discarded). A run id is never reused; a
  collected run is never replaced.
- FR10. A blocked or partly completed run is a valid outcome and is reported as such; nothing
  instructs the agent to get around a block. Agreement per arm is computed over completed runs;
  blocked, failed and stopped runs are counted and shown beside it.
- FR11. Would ask and would check items are written in the run (D6), never sent or executed. A
  check is classified not new, comparability unknown or new by the precedence in the
  architecture; a field the input catalog does not state is unknown, never inferred, and
  historical catalogs are not enriched.

**Comparison**

- FR12. A tool builds the candidate graph between each run's findings and the reference of the
  same type, groups
  connected findings, and assigns every finding on both sides to exactly one group: one to one,
  split, merge, ambiguous, new (replay side only) or missing (reference side only). Ties are
  kept as ambiguous, never broken by id order.
- FR13. Each group carries difference flags: severity, dimension, model, unit (the function for
  observability, the service for SRE), evidence. Flags never
  decide agreement. Evidence ids written during stage 4 (by the reference or by a run) are not
  shared by number; only ids from the frozen input are (architecture, "Evidence identity").
- FR14. A person adjudicates **each reference finding** within its group: equivalent, partial,
  different or not reviewed; for a refuted one, claim repeated or not. Each replay finding of a
  new group is adjudicated supported, unsupported or not reviewed. If only a sample is reviewed,
  the sample and its size are recorded.
- FR15. The report is per assessment type and gives, per arm and per run: the reference counts (eligible, unavailable,
  uncertain, refuted, left out, supplied), replay findings, groups; agreement as adjudicated-equivalent
  eligible reference findings over eligible reference findings, supplied findings excluded and
  reported apart ("not measured" when there are
  none; with a sample, the share within the sample and the lower bound over all eligible
  findings, both labelled); new findings; refuted claims
  repeated (person-checked); would ask; would check in its three classes (not new,
  comparability unknown, new); and the baseline-to-candidate
  difference with each arm's values, median and range.

**Measures, packaging, method**

- FR16. `tools/harness-metrics.py` prints replay results in their own section and JSON key, not
  as a review class, never pooled with the engagement's measures and never read against the 70 %
  target; in a combined engagement it reports each type apart, never a figure over both. Adding a
  replay never changes the engagement's own figures.
- FR17. Client packaging (`package.sh`) refuses any path under `replay/` or in the store, by path
  and provenance (never by content hash: the engagement's own files are identical to their frozen
  copies), and no kit release, export or init script copies one.
- FR18. A method page describes when to replay, what it measures and what it does not, the
  execution boundary and the data-handling conditions; `method/agent-data-handling.md` points at
  it. `templates/sow.md` gets an optional retention clause (D8).

## Non-functional requirements

- NFR1. The replay tools make no network calls; standard library and the kit's existing
  dependencies.
- NFR2. The comparison is deterministic for the same inputs. Agent runs are not, which is why
  D5 and D9 exist.
- NFR3. Nothing from a snapshot or a run enters the kit; tests use fictional fixtures and canary
  content to prove it.
- NFR4. Pilot hypothesis, not a requirement: the person's review of one replay (two arms, three
  runs each) takes under two hours on an engagement of the first pilot's size. The pilot records
  finding counts, the reviewed share and the actual hours.

## Out of scope for the first version

Stages 1 to 3, 5 and 6 of either type; the SRE recovery proof; a figure pooled over both types,
and grouping across types (an observability finding against an SRE one); chained runs; automatic discovery of the boundaries; automatic split and
merge resolution; a language model as judge; comparisons across models; statistical release
thresholds.

## Acceptance

- Three fictional engagements, one of each type and a combined one, are snapshotted (the combined
  one once per type), both arms run (stub agent outputs in tests), grouped and adjudicated; every
  grouping outcome appears in the tests, and both sides account for every finding exactly once.
- A run without the retention record, past `delete_by`, after a withdrawal, with a changed file,
  or with a reachable reference is refused.
- `harness-metrics.py` prints the replay section and leaves the engagement's own figures and the
  target unchanged.
- One real run of the stub-free workflow in the pilot's isolated environment completes or blocks
  as the adapter says (phase 6).
