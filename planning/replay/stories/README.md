# Replay: epics and stories (phase 5)

**Status:** ready, on the decisions confirmed 2026-12-07; amended for D13 (both assessment types,
confirmed 2026-12-14) with stories 5.5 and 2.5. Each story is one pull request with its tests;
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

**1.2 Stop, withdraw, purge-check (M).** `withdraw D-NN` writes `withdrawn_ref` and calls `stop`;
`stop` ends running runs (outcome `stopped`) and lists their workspaces; the runner's watchdog
ends a run at the end of `delete_by`; `purge-check` lists the store, registered workspaces and
the attested items, checks what it can see after deletion, records the attestation and the date.
`withdraw` is the mandatory transition for a withdrawal: it validates the `D-` ref against the
register, writes the record atomically, and a stale copy of the record must never authorise
processing again. `stop` and `purge-check` work when the retention record is missing or
malformed as well (story 1.1's check refuses such a record even with `processing=False`).
The record is the engagement's, so `stop` and `purge-check` cover both types' ledgers and store
folders.
*Done when:* both commands work after expiry and after withdrawal, when processing refuses; a
run past `delete_by` is stopped without another command; purge-check fails while a listed file
remains.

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

**2.4 Eligibility sheet (S).** Generate the sheet from the type's reference; refuse `prepare` until it
covers every reference finding once and no other id; freeze its hash at the first `prepare`;
`group` refuses if it changed.
*Done when:* a missing row, a duplicate, an unknown id and an edit after the first run each
refuse.

**2.5 Both assessment types in the snapshot (M).** Runs right after 2.2, on the fixtures of
5.5; 2.2 ships for observability alone. `--assessment observability|sre` on `snapshot` (and on
every later subcommand), default observability; the default `--state` follows it; the state
file's `assessment` field must name the chosen type at both commits; `assessment:` in the
manifest. The type folder and working folder rule; the SRE manifest, ledger and store folder at
`replay/sre/` and `sre/stage-4/`, the observability ones where 2.2 put them. The boundary checks
of 2.1 read the type's state file unchanged. The SRE class table, derived from the SRE stage
prompts and the path table, with 2.2's sync test extended to them. In a combined engagement:
`findings/` split by the `**Model:**` line into supplied, context, reference and other type, a
finding with none counted for both and listed; the other type's files `other_type`, never a late
boundary; review files attributed by the state file that names them first.
*Done when:* the SRE fixture snapshots with every file in its class; a type that disagrees with
the state file's `assessment` refuses; an SRE state outside a folder named `sre` refuses; on the
combined fixture both types snapshot from their own commits into their own manifests and store
folders, the second without touching the first; the other type's stage 4 notes at the input do
not refuse; an observability finding at the SRE input is a context finding, in the snapshot and
not in `supplied`; an SRE finding naming observability dimension 8 is left out of the SRE
reference and listed; a finding with no Model line is in both references and listed; a side
branch forked before the SRE type was set up, merged between its input and reference, refuses
(RB06).

## Epic 3. Runner

**3.1 Prepare and the run ledger (M).** Build the workspace (read-only snapshot files, writable
working copies verified on creation, kit at the arm's commit read-only, instructions file, local
repository without remote); assign the run id; append to the type's ledger with the type, arm,
kit version, commit, tree hash, and the two status fields. For SRE the workspace keeps the SRE
paths (state file in `assessment/sre/`, findings and questions in `assessment/`), with the
context findings in the writable `findings/`.
*Done when:* run ids never repeat within a ledger; a reused id refuses; working copies match the
manifest when created; a run of one type cannot be prepared from the other type's manifest.

**3.2 Preflight (M).** The checks of the architecture's table, with an adapter per agent tool for
its server configuration; the state file differs from the snapshot only in permitted changes;
network attestation recorded. Reference unreachable covers both types' references in the store,
whichever type runs.
*Done when:* each check fails on a planted violation (a credential variable, a configured
server, a git remote, a readable reference, a writable input, an earlier run's output) and the
run stays `prepared`.

**3.3 Replay instructions and the workflow adapter (S).** `templates/replay-instructions.md`
with the adapter table, its paths and gate command filled per type by `prepare`; no change to any
stage prompt, reference or rule file.
*Done when:* the assembled stage 4 prompt is byte-identical with and without a replay for both
types, `prompt.sh 4` and `prompt.sh --assessment sre 4` (golden test); the files the SRE prompt
binds without appending (`sre/agent/reference/stage-4-reference.md`,
`tools/agent/reference/evidence-sources.md`) are byte-identical in the workspace's kit and at the
arm's commit; the template states every row of the adapter table, for each type.

**3.4 Collect (S).** Known output paths only; symlinks and paths outside the workspace refused;
collection status `collected`, outcome kept; workspace deleted; would ask and would check
counted against the input (questions by `Q-` id, checks by kind, source, query or path, and
purpose; a missing catalog field gives "comparability unknown"); a re-asked open question is an
event citing its `Q-` id. For SRE the known paths are the SRE ones; context findings are checked
unchanged against the manifest, and a changed or dropped one is recorded. The execution outcome (blocked included) is recorded in `runs.yml`;
the notes explain it but are not its record.
*Done when:* a symlink, a traversal path and an unknown file are refused; a blocked run collects
with outcome `blocked`; an old question is not counted as new, and asking it again adds an event,
not a second question record; a check gets each of the three classes from an exact match, an
incomplete compatible entry, and entries that differ on a known field; precedence holds when an
exact match sits beside an incomplete entry (not new), when the only incomplete entry has a known
field that differs (new), and when the catalog cannot be read (comparability unknown).

## Epic 4. Comparison

**4.1 Finding reader (S).** Read the unit ids (function ids for observability; for SRE the `S-`
ids that are rows of the frozen catalogue), `E-` ids under *What we see*, severity, dimension
and model from finding files, reusing `recordcheck.py`'s parsing and `harness-metrics.py`'s
reading of the Model line.
*Done when:* the findings of all three fixtures read as expected; a finding without `E-` ids is
reported malformed in both types; an SRE finding that cites only `B-` or `T-` rows has no `E-`
set and is malformed; an `S-` id not in the catalogue is listed and gives no unit; a
dimension-wide SRE finding has no unit.

**4.2 Grouping (M).** Evidence ids qualified by provenance; edges by the two rules; connected
components; the shape table; flags; the accounting invariant; no scores, no tie-breaking. Before
this story, the fixture gains a run whose own `E-4xx` ids collide with the reference's.
*Done when:* every shape and flag appears in the tests, for each type; random orderings of the
inputs give the same groups; the invariant holds on every fixture; matching stage 4 ids, or stage
4 entries that describe the same check, never create an edge by themselves; findings that also
share evidence from the frozen input still join through it; SRE findings sharing an `S-` id and
one input `E-` id join by rule 1, and different services on the same evidence join by rule 2
with "unit differs"; in the combined fixture no group holds findings of both types, and an `E-`
id from the other type's catalogs joins nothing.

**4.3 Adjudication sheet (S).** One cell per reference finding within its group, the refuted
variant, and one cell per new replay finding; sample recording.
*Done when:* a merge of two confirmed and one refuted finding produces three cells of the right
kinds.

**4.4 Report (M).** Counts, agreement with "not measured" (supplied findings outside the
denominator and listed apart), sample share and lower bound, per arm
over completed runs, blocked and failed runs beside, median and range, the historical label
without a baseline arm.
*Done when:* each case has a fixture and an expected report; supplied findings kept, changed
and dropped are each tested, including a changed supplied finding left alone in its group, which
is not counted as new; stopped runs are counted beside blocked and failed ones; the report never
states significance; the report names its type, and the combined fixture gives two reports with
no figure over both, each listing its context findings changed or dropped and its findings of
the other model apart.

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

**5.3 Method page and SOW clause (S).** `method/agent-replay.md`; a pointer from
`method/agent-data-handling.md`; an optional clause in `templates/sow.md` naming every field of
the retention record.
*Done when:* guardrails and the PDF build pass; the page states what a replay does not measure,
and that each assessment type is replayed and reported apart.

**5.4 Fixture engagement (M).** A test script that builds a fictional engagement repository with
stages 1 to 4 confirmed, a re-opened stage, a retention decision, supplied findings and
reference findings of every verdict; stub agent outputs for both arms.
*Done when:* the full flow from snapshot to report runs in `test-tools.sh` without network.
Built first: every other story's tests use it.

**5.5 Fixture engagements for SRE and the combined format (M).** The same builder, with its
fixed author, dates and git configuration, builds two more engagements; the observability build
stays byte-identical, which its test checks. Each new engagement has its own ground truth
(`reference.yml`, stub runs for both arms), as 5.4 has.
- **SRE alone,** the same fictional company: SRE stages 1 to 4 confirmed in
  `assessment/sre/`, a re-opened stage, `S-`, `T-` and `B-` rows (one `B-` *not measured*),
  supplied findings, reference findings of every verdict with `**Model:** sre`; findings that
  share an `S-` id and one input `E-` id, different services on the same evidence, a
  dimension-wide finding with no `S-`, an `S-` id that is not in the catalogue, and a finding
  that cites only `B-` rows (malformed).
- **Combined, in sequence:** the observability engagement of 5.4, then the SRE type set up after
  its stage 4 is confirmed (`scope.combined: true` in both state files), SRE stages 1 to 4, and
  a leave covering both. At the SRE input: observability findings with verdicts (context) and
  the observability stage 4 notes. Between the SRE input and reference: an SRE finding on alerts
  naming observability dimension 8, and a finding with no Model line. The side branch forked
  before the SRE set-up is built by the test on these commits' trees, as 2.1's tests build
  theirs, so the main line stays valid. SRE stage 4 ids continue the engagement's `E-4xx` block, and one SRE
  finding cites an observability `E-1xx` id.
*Done when:* the full flow runs for the SRE engagement and for each type of the combined one in
`test-tools.sh` without network; the observability build's commits are unchanged. Built before
2.5.

## Epic 6. Pilot (phase 6, in the engagement's repository)

**6.1 First real run (L).** On the pilot engagement, with the leave recorded and an isolated
runner: snapshot, eligibility, both arms three runs each, grouping, adjudication, report. Record
finding counts, the reviewed share, the person's hours (NFR4) and every harness note.
*Done when:* the report exists in the store, the kit's lessons are written without client names,
and the store is purged on its date.

## Order

5.4 → 1.1 → 2.1 → 2.2 → 5.5 → 2.5 → 2.3 → 2.4 → 1.2 → 3.1 → 3.3 → 3.2 → 3.4 → 4.1 → 4.2 → 4.3 →
4.4 → 5.1 → 5.2 → 5.3 → 6.1. Epics 1 to 5 fit one minor release (0.24.0); 6.1 follows it. 5.4,
1.1, 2.1 are merged; 2.2 is in review for observability alone, and 2.5 brings SRE into what 2.1
and 2.2 built.
