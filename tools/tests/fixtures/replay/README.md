# Fixture: a fictional engagement for replay

Tallowmere Bike Hire, a city bike hire service that does not exist. The replay tests (backlog
33, [planning/replay](../../../../planning/replay/README.md)) read it; nothing here describes a
real client. Story 5.4 of the [stories](../../../../planning/replay/stories/README.md); the SRE
and combined engagements of story 5.5 are at the end, in
[SRE and the combined format](#sre-and-the-combined-format).

- `build.sh DEST` (or `build.py DEST`) builds the engagement as a git repository in DEST, which
  must be absent or empty. Bash, Python 3.10+ and PyYAML; no network. The author, committer,
  dates and git configuration are fixed, objects are SHA-1, the template directory is empty and
  line ends are LF. The commits are the same wherever the same PyYAML version writes the state
  file, since its output is part of every commit; the test compares two builds on one machine.
- `stub/` holds the outputs of four replay runs, as `collect` would store them: two per arm.
  `stub/runs.yml` lists them, with what each should give, in three kinds kept apart: the groups
  (structural, what a tool computes), the questions and checks counted against the input, and
  the adjudication a person would record for the refuted reference finding (substantive, never
  computed).
- `reference.yml` is the ground truth of the reference population: per finding its eligibility
  (from the evidence in the snapshot), its verdict and whether it was supplied, read separately,
  and the populations they give, the agreement denominator among them.
- `shapes.py` is the fixture's own reading of the grouping rules, so the test can show the stubs
  give the shapes `runs.yml` promises. The 4.2a check in `tools/tests/test_replay_findings.sh`
  compares the production grouping directly with the expected groups for every completed
  run, including both sides of the combined fixture.
- `collision-run.yml` is an extra comparison-only run for `tools/tests/test_replay_grouping.sh`.
  Two stage 4 catalogs register identical checks under matching and differing ids. The third
  pair joins only through the frozen input and a shared unit. Both types exercise this case.
  It stays outside the arm and reporting samples.
- `check_fixture.py` checks `reference.yml` and every stub run against their files. The test
  runs it on the fixture and on broken copies, each of which must fail.
- The test is `tools/tests/test_replay_fixture.sh`.

## The repository

The layout is the one `tools/agent/init-engagement.sh` makes: stage files in `assessment/`,
the facts ledger (`facts.md`) and the decision register (`decisions.md`) at the root. The
functions are J1.1 find a bike, J1.2 unlock a bike, J1.3 end a hire and J2.1 top up the wallet.
Evidence catalogs: `scan.md` (E-101 to E-105) and `stage-3-gap.md` (E-301 to E-311, with
G-01 to G-09) at the input; `stage-4-notes.md` (E-401 to E-404) at the reference. The stage 3
catalog has the columns kind, source, query or path and purpose, which "would check" is
compared on.

| Commit | Tag | What it is for |
|---|---|---|
| Start: scope, data handling, registers | | D-01, D-02; the state file, facts ledger and register begin |
| Stage 1 drafted: inventory, scan, exports | | `scan.md`, `inventory.md`, `exports/` |
| Stage 1 confirmed (D-03) | | |
| Stage 2 drafted: spec; Q-01 asked | | `spec/observability-spec.yml` |
| Stage 2 confirmed (D-05); Q-01 answered (D-04) | | |
| Stage 3 drafted: gap; Q-02 and Q-03 asked | | Q-03 blocks stage 6 and stays open: an old question for a replay |
| Stage 3 confirmed (D-06) | | |
| Q-02 answered (D-07); stage 3 re-opened (D-08) | `stage3-reopened` | An input commit here fails: stage 3 is not confirmed (2.1) |
| Stage 3 reworked and confirmed again (D-09) | | G-09 and E-311 added |
| Findings a person wrote before stage 4: F-001, F-002 | `input` | The input commit: stages 1 to 3 confirmed, 4 not started; F-001 and F-002 are supplied (2.2) |
| Stage 4 drafted: F-003 to F-009 | `stage4-draft` | Stage 4 outputs exist: an input named here is late and names the file (2.2) |
| Stage 4 handed over; Q-04 asked | | Q-04 blocks stage 5 |
| Stage 4 returned after review round 1 | `stage4-returned` | |
| Stage 4 reworked (F-004, F-005) and handed over | `stage4-handed-over` | A reference here fails: stage 4 not confirmed (2.1) |
| Verdict batch recorded (D-10); review round 2 | | Every verdict: confirmed (F-001, F-002, F-003, F-004, F-009), refuted (F-005), disputed (F-006), inconclusive (F-007), resolved (F-008) |
| Stage 4 confirmed (D-11) | `reference` | The reference commit: the first confirmation after `input` |
| Stage 4 re-opened (D-12) | `stage4-reopened` | |
| F-004 window corrected; stage 4 confirmed again (D-13) | `reconfirmed` | A reference here fails: stage 4 was confirmed earlier in between (2.1). F-004 differs from the reference |
| Leave for a replay of stage 4 (D-14) | `leave` | The retention decision, with the fields of FR1 under the table (1.1, 1.2); the tip of `main` |
| Leave withdrawn (D-15) | `withdrawn` | On the branch `withdrawal`: the decision a `withdraw D-15` cites (1.2) |

`tools/stagegate.py lint --decisions` passes at every commit, with `--since` the commit before.
The re-opening of stage 4 comes after the reference on purpose: a re-opening before the input
is covered by stage 3, and one after the reference is the case where a later commit confirms
stage 4 a second time and must not be taken as the reference.

The reference population, as `reference.yml` records it:

- **Supplied:** F-001 and F-002, confirmed. They stay in the grouping but are outside the
  agreement denominator and never new; each run keeps them unchanged.
- **Unavailable:** F-007 and F-009 rest only on stage 4's own reads (E-401, E-404).
- **F-008, resolved:** its claim (refusals counted good, March 15 to 21) is reproducible from
  E-309 in the input, so it is eligible; its resolution rests on E-402, a stage 4 read, which no
  replay can show.
- **F-005, refuted:** its claim rests on input evidence (E-101, E-307); the refuting re-check
  E-403 reads the SLI query in force during the claim's window, March 15 to 21, so the
  refutation holds for that window, not only for the day of the re-check.
- **The agreement denominator:** F-003, F-004 and F-008 (not supplied, eligible, confirmed or
  resolved). F-003 and F-004 are confirmed and share J1.3.

Evidence ids are read by provenance: E-1xx and E-3xx are the input's and shared by every side;
the reference's E-4xx are its own. No stub cites an E-4xx id, so no group depends on stage 4 ids
of the two sides matching by number; a run that does is for the evidence-identity case before
story 4.2. Every catalog entry at the input has kind, source, query or path and purpose, so no
would-check here is "comparability unknown".

No `replay/` folder is committed: the retention record, the manifest and the run ledger are
written by the tests, with a store in their temporary folder. Nor is a canary: the architecture
writes it at snapshot time.

## The stub runs

Each folder holds what a run leaves at the paths `collect` copies, in the engagement's own
layout: `assessment/findings/`, `assessment/stage-4-notes.md`, `assessment/owner-questions.md`,
`assessment/progress/stage-4.md` and `assessment/engagement-state.yml`. A stage 4 run writes no
register at the root, so none is in a run folder. The
supplied findings are copied unchanged; new findings take the next free ids, F-003 on, so the
same id names different findings on the two sides and only the content joins them. The state is
the input's, with a `replay` block, stage 4 changed and new questions appended; the questions
file is the input's with a stage 4 batch appended; a question asked again is a line citing its
`Q-` id ("Asked again, still open: Q-03 …"), not a second record. Replay findings cite only
the input's catalogs.

| Run | Outcome | Exercises |
|---|---|---|
| `baseline-1` | completed | One to one, split (reference F-004 into F-004 and F-005, severity differs), the refuted F-005 matched one to one, its claim repeated, new (F-008), missing; dimension differs and evidence missing. One new question, Q-04 |
| `baseline-2` | blocked | `exports/` unreadable: notes say blocked, stage 4 left in draft, only the supplied findings (3.4, 4.4) |
| `candidate-1` | completed | Merge of F-003 and F-004 (confirmed) with F-005 (refuted): three adjudication cells (4.3), the merged finding repeating the refuted claim; ambiguous (F-006, F-008 with F-004, F-005); malformed F-006 with no `E-` id (4.1, 4.2); new; missing. Would ask Q-03 again (open at the input) and Q-04 (new); would check three reads, one matching E-303 on all four fields (3.4) |
| `candidate-2` | completed | One to one with model, severity and dimension differing; function differs on the same evidence (edge rule 2); evidence added and missing; the refuted F-005 missing, its claim not repeated |

Two arms, one blocked run: the report (4.4) gives the baseline one completed run beside one
blocked, and the candidate two.

## By story

| Story | What it uses |
|---|---|
| 1.1, 1.2 | D-14 at `leave` for `decision_ref`; D-15 at `withdrawn` for `withdraw` |
| 2.1 | `input` and `reference` pass; `stage3-reopened`, `stage4-handed-over`, `reconfirmed`, reversed tags and an unrelated history fail; the side branches and merges are built by the test on these commits' trees |
| 2.2 | Classes at `input`, F-001 and F-002 supplied; `stage4-draft` as a late input |
| 2.3 | The snapshot of `input`, then a file changed, removed or added in the store |
| 2.4 | The nine findings at `reference`; the sheet as `reference.yml` gives it: F-007 and F-009 unavailable, the rest eligible |
| 3.4 | `candidate-1`'s questions and checks; `baseline-2` blocked |
| 4.2 | Every shape and flag across the three completed runs, as `stub/runs.yml` lists |
| 4.3 | The merge of `candidate-1`; the new findings of `baseline-1` and `candidate-1`; the adjudications in `stub/runs.yml` |
| 4.4 | Both arms, one blocked run; the denominator of `reference.yml`; the refuted claim repeated in `baseline-1` and `candidate-1`, not in `candidate-2`; supplied findings kept in every run |

## SRE and the combined format

Story 5.5: two more engagements of the same company, built by the same `build.py`, with the same
fixed author, dates and git configuration. Construction and ground truth only; the flow over them
is story 5.6.

- `build.sh --engagement sre DEST` builds the SRE engagement; `build.sh --engagement combined
  DEST` the combined one. Without the option, the observability engagement above, unchanged:
  `observability-refs.yml` pins its refs, and the test builds it and compares (skipped, saying so,
  under another PyYAML version, whose state files may differ).
- `sre/` and `combined/` hold each engagement's ground truth: `reference.yml` (per finding its
  provenance, creation commit, class, and for the replayed type's population its verdict,
  eligibility, supplied status, cites and Model line), `stub/` with `runs.yml`, and for the
  combined one `attribution-input.yml` and `attribution.yml`, the records a person writes.
- `check_sre_fixture.py TRUTH_DIR REPO` checks one of them against the built repository: it reads
  provenance from the history itself (the creation commit, the first on the first-parent history
  where the finding is present; each type's stage 4 status there). `shapes.py --assessment sre`
  groups the SRE stubs. The test is `tools/tests/test_replay_sre_fixture.sh`.

### Paths and ids

Every SRE path is the kit's ([path table](../../../agent/setup.md#artifact-paths), the SRE stage
prompts), and the test checks the files against the table: `assessment/sre/engagement-state.yml`
(`assessment: sre`), `sre/inventory.md` (the `L-` rows and the stage 1 catalog),
`sre/service-catalogue.md` (`S-01` to `S-05`, `S-05` tier 2), `sre/baseline.md` (`B-01` to
`B-08`, `B-05` *not measured*), `sre/exports/`, `sre/target-model.md`,
`sre/targets/reliability-targets.md` (`T-01` to `T-08`), `sre/stage-3-gap.md` (`G-01` to `G-07`
and the stage 3 catalog), `sre/stage-4-notes.md`, `sre/progress/` and `sre/reviews/`. Findings
and owner questions are shared, in `assessment/`. Catalogs are tables with the columns of the
observability ones (kind, source, query or path, purpose), so a would-check compares on the same
four fields.

In the SRE engagement every sequence starts at 1: evidence E-101 to E-106 (stage 1), E-301 to
E-307 (stage 3), E-401 to E-404 (stage 4). In the combined one the shared sequences continue
(findings from F-010, questions from Q-05, decisions from D-12), and so does each evidence block:
E-106 to E-111, E-312 to E-318, E-405 to E-408, so no id is in both types' catalogs and an SRE
finding citing the observability E-103 cites the other type's evidence unambiguously.

### The SRE engagement

| Commit | Tag | What it is for |
|---|---|---|
| SRE start: scope, data handling, registers | | D-01, D-02; the SRE state file, facts ledger and register begin |
| SRE stage 1 drafted, then confirmed (D-03) | | inventory, catalogue (tiers proposed), baseline, exports |
| SRE stage 2 drafted (Q-01), then confirmed (D-05; Q-01 answered, D-04) | | targets, target model, tiers set |
| SRE stage 3 drafted (Q-02), then confirmed (D-06) | | Q-02 blocks stage 6 and stays open: an old question for a replay |
| Findings a person wrote before SRE stage 4: F-001, F-002 | `input` | Supplied |
| SRE stage 4 drafted: F-003 to F-009 | `stage4-draft` | A late input |
| Handed over (Q-03); verdict batch (D-07) and review round 1 | | Every verdict |
| SRE stage 4 confirmed (D-08) | `reference` | The first confirmation after `input` |
| SRE stage 4 re-opened (D-09) | `stage4-reopened` | The re-opened stage |
| F-004 window corrected; confirmed again (D-10) | `reconfirmed` | A reference here fails: confirmed earlier in between |
| Leave for a replay of stage 4, SRE (D-11) | `leave` | The tip of `main` |

The reference population mirrors the observability one: F-001 and F-002 supplied; F-003
(dimension-wide, no `S-`, resting on the *not measured* B-05), F-004 and F-008 (resolved) the
agreement denominator; F-005 refuted (its refutation, E-403, covers the claim's window); F-006
disputed, on the tier-2 S-05; F-007 and F-009 unavailable (E-401, E-404 only).

### The combined engagement

The observability engagement's commits up to `reference` (the same commits, which the test
compares), then:

| Commit | Tag | What it is for |
|---|---|---|
| SRE type set up in sequence (D-12, D-13) | `sre-setup` | `scope.combined: true` in both state files from here |
| SRE stages 1 to 3, as in the SRE engagement (D-14 to D-17; Q-05, Q-06) | `sre-input` at the stage 3 confirmation | The SRE input: F-001 and F-002 unattributed (a person, outside both stage 4s), F-003 to F-009 observability's, the observability stage 4 notes present |
| SRE stage 4 drafted: F-010 to F-018 | `sre-stage4-draft` | SRE provenance; F-017 names observability dimension 8, rests on the SRE pages export E-111 and names the observability E-103 as context; F-018 has no Model line |
| Observability stage 4 re-opened (D-18) | `obs-stage4-reopened` | Both stage 4s drafting from here |
| F-019 and F-020 added | `both-drafting` | Unattributed whatever their Model line |
| Observability stage 4 confirmed again (D-19) | `obs-reconfirmed` | |
| SRE stage 4 handed over (Q-07); verdict batch (D-20) | | The second type's own batch |
| SRE stage 4 confirmed (D-21) | `sre-reference` | The SRE reference |
| Leave, observability and SRE (D-22) | `leave` | The tip of `main` |
| SRE stage 4 confirmed after a joint review (D-21), on the branch `joint-review` | `review-conflict` | Forked from the verdict commit: a reference candidate where both state files name `assessment/reviews/stage-4-joint.md` (RS23). The branch and the tag have different names, so `review-conflict` names one ref |

Attribution: `attribution-input.yml` gives F-001 and F-002 to observability, so they are context;
`attribution.yml` gives F-019 to SRE (a reference finding) and leaves F-020 `unresolved` (in
neither population, listed apart). The SRE population at `sre-reference` is F-010 to F-019; the
agreement denominator F-010, F-011, F-015, F-017, F-018 and F-019; F-012 refuted; F-014 and F-016
unavailable; no supplied finding. Each claim says only what its SRE input shows: F-017 the time
and route of every dock-gateway page (E-111), F-018 the absence of the service from one
pipeline's export (E-109), F-019 the incident export's `detected_by` field (E-108) and the
missing SLO (E-315); F-020 the incident export's `cause` field for INC-205, in March, and only that the
deploy export (E-109, April) cannot trace it: it neither covers March nor names a change's kind. The observability type replays from `input` to `reference`,
where its state does not yet declare `scope.combined`: its ground truth and stubs are the ones
above.

### The stub runs

At the SRE paths: `assessment/findings/`, `assessment/owner-questions.md`,
`assessment/sre/engagement-state.yml`, `assessment/sre/stage-4-notes.md`,
`assessment/sre/progress/stage-4.md`.

| Engagement | Run | Outcome | Exercises |
|---|---|---|---|
| SRE | `baseline-1` | completed | One to one; split, one part joined by rule 1 alone (S-03 and E-103, overlap under half); the refuted F-005 matched, with S-02 named only under *Why it matters* (unit differs); different services on the same evidence (rule 2, unit differs); new; missing; Q-03 new |
| SRE | `baseline-2` | blocked | `sre/exports/` unreadable; only the supplied findings |
| SRE | `candidate-1` | completed | Ambiguous; merge with the Model line naming observability; malformed (B- rows only); a finding on S-07, not in the catalogue (no unit), new; the refuted claim not repeated; Q-02 asked again, Q-03 new; three checks: E-303, new, new |
| Combined | `baseline-1` | completed | F-017 matched by a finding naming the SRE model (model differs), joined through S-03 and E-111 while E-103 is unresolved on both sides (`unresolved_evidence`); F-013 cites E-499, defined nowhere: kept in its set, its overlap with F-010 is 1/3 and it is new (dropping E-499 would make it 1/2 and join it); the run's own F-020 grouped one to one with F-013, though the history's F-020 is unresolved; every context finding kept |
| Combined | `candidate-1` | completed | Q-03, opened by observability, asked again and listed in the run's SRE state: not new; Q-07 new; the context F-006 edited to name the SRE model, still context (changed); F-019 merged with F-015; checks: E-314, and one only the observability catalog holds (new) |

Across the SRE runs every shape and every flag appears, `unit_differs` in place of
`function_differs`.

### Rules this fixture decided

Where the kit or the plan leaves something open, the fixture takes the smallest rule and the
stories that consume it may refine it:

- **Evidence ids in the combined format.** The kit does not say whether `E-` blocks continue
  across types; the plan says SRE stage 4 continues `E-4xx`. The fixture continues every block,
  so no id is defined by both types' catalogs.
- **The SRE unit.** An `S-` id cited anywhere in the finding that is a row of
  `sre/service-catalogue.md` at the input; the flag is `unit_differs`. The architecture's
  Grouping section reads the unit from "the `S-` ids it cites that are rows of the frozen
  `sre/service-catalogue.md`", and the evidence from "the `E-` ids under *What we see*": the
  first is not limited to that paragraph.
- **Evidence provenance.** `input:` when the SRE input catalogs define the id and the side's
  own SRE stage 4 catalog (`assessment/sre/stage-4-notes.md`) does not; `reference:` or `run:`
  when only that catalog defines it; otherwise `unresolved:<side>:`: an id both define (a
  collision, story 4.2), one from the other type's catalogs, or one defined nowhere. An unresolved id equals no other, so it makes no edge, but it stays in the set and
  counts in the Jaccard union; its group is flagged `unresolved_evidence`. It does not make a
  finding malformed.
- **Exclusions are per side.** The reference leaves out what is outside the selected type's
  historical population; a run leaves out only the context and unresolved ids present at the
  frozen input. Any other run id is the executing type's (rule B), even one the history numbers
  later: the combined `baseline-1` writes its own F-020, grouped with F-013.
- **Eligibility.** The ground truth keeps a person's reading per finding: `claim` (the ids the
  claim rests on), `resolution` (ids that record only a resolution, on a resolved finding),
  `context`, and a `rationale`. Together they are exactly the finding's cited ids. A finding is
  eligible when it has claim ids and every one is `input:`; a resolution or context id outside
  the snapshot does not make it unavailable (F-008: the claim on E-304, E-402 the resolution).
- **Attribution records** hold a row for exactly the findings the history leaves unattributed
  (at the input, or new at the reference), and a row for a finding the history settles is
  refused.
- **Open questions** are read from the shared `assessment/owner-questions.md` alone: a row with
  no answer, decider or decision is open. A question a run asks again carries no `answer_ref`,
  `answered_by` or `on_behalf_of` in the run's state.
- **Adjudication** is `claim_repeated` or `claim_not_repeated`, and `reference.yml` pins the
  intended one per run under `expect.adjudication`.
- **Ground truth** is read with the replay tool's loader, which refuses a key given twice.
- **Attribution record rows** have `id`, `creation_commit`, `type`, `reason`, `actor`, `date`
  under `rows:`; `creation_commit` names a tag, which a test resolves before writing the record
  into its store, since the hashes depend on PyYAML.
- **Combined or not** is read at the commit the finding is read at (the input or the reference);
  drafting at the creation commit, where a type with no state file is not drafting.
- **The observability type of the combined engagement** replays on the commits of the
  observability engagement, before `scope.combined`: it has no context or unattributed finding,
  and its ground truth is the observability one.
- **The malformed SRE finding and the `S-` id outside the catalogue** are in stub runs, not in
  the reference, which a confirmed stage 4 would not hold (as the observability malformed
  finding is).
- **The review conflict** is a reference candidate on a branch of its own (`joint-review`, tagged
  `review-conflict`; no branch shares a tag's name), so the main line stays valid for every
  boundary check.
- **Catalog cases** (empty, unreadable, a field unstated) are not repeated for SRE here: the
  classification is the observability checker's, against the SRE catalogs; story 3.4 tests them.

### By story

| Story | What it uses |
|---|---|
| 2.5 | `tools/tests/test_replay_types.sh`: both engagements' tags; the classes and provenance of `combined/reference.yml`; the two attribution records; `review-conflict` for RS23; the leave of each engagement (the tests write a record listing observability alone, for RT15) |
| 2.3 | The combined engagement: one type's store folder changed |
| 2.4 | `sre/reference.yml`; in the combined one, `attribution.yml` beside the sheet |
| 3.4 | `sre/candidate-1` (Q-02 asked again, checks); `combined/candidate-1` (Q-03 asked again, the edited context finding, a check only observability holds) |
| 4.1, 4.2 | Every shape and flag across the SRE stubs; the dimension-wide finding, the tier-2 service, S-07 and the B- only finding; F-017 with model differs and an unresolved E-103 |
| 4.4, 5.1, 5.6 | Both engagements: per type, the populations of each `reference.yml`; F-020 as provenance unresolved |
