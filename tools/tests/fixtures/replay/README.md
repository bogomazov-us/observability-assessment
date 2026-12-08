# Fixture: a fictional engagement for replay

Tallowmere Bike Hire, a city bike hire service that does not exist. The replay tests (backlog
33, [planning/replay](../../../../planning/replay/README.md)) read it; nothing here describes a
real client. Story 5.4 of the [stories](../../../../planning/replay/stories/README.md).

- `build.sh DEST` (or `build.py DEST`) builds the engagement as a git repository in DEST, which
  must be absent or empty. Bash, Python 3.10+ and PyYAML; no network. The author, committer,
  dates and git configuration are fixed, so the commits are the same on every machine.
- `stub/` holds the outputs of four replay runs, as `collect` would store them: two per arm.
  `stub/runs.yml` lists them, with the groups each should give.
- `shapes.py` is the fixture's own reading of the grouping rules, so the test can show the stubs
  give the shapes `runs.yml` promises. Story 4.2 owns grouping; its tests replace this check.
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

The reference holds the supplied findings too (F-001, F-002, confirmed); the report counts them
apart. F-007 and F-009 rest only on stage 4's own reads (E-401, E-404): candidates for
*unavailable* on the eligibility sheet (2.4). F-003 and F-004 are confirmed and share J1.3.

No `replay/` folder is committed: the retention record, the manifest and the run ledger are
written by the tests, with a store in their temporary folder. Nor is a canary: the architecture
writes it at snapshot time.

## The stub runs

Each folder holds what a run leaves at the paths `collect` copies: `findings/`,
`stage-4-notes.md`, `owner-questions.md`, `progress/stage-4.md` and `engagement-state.yml`. The
supplied findings are copied unchanged; new findings take the next free ids, F-003 on, so the
same id names different findings on the two sides and only the content joins them. The state is
the input's, with a `replay` block, stage 4 changed and new questions appended; the questions
file is the input's with a stage 4 batch appended. Replay findings cite only the input's
catalogs.

| Run | Outcome | Exercises |
|---|---|---|
| `baseline-1` | completed | One to one, split (reference F-004 into F-004 and F-005, severity differs), the refuted F-005 repeated, new (F-008), missing; dimension differs and evidence missing. One new question, Q-04 |
| `baseline-2` | blocked | `exports/` unreadable: notes say blocked, stage 4 left in draft, only the supplied findings (3.4, 4.4) |
| `candidate-1` | completed | Merge of F-003 and F-004 (confirmed) with F-005 (refuted): three adjudication cells (4.3); ambiguous (F-006, F-008 with F-004, F-005); malformed F-006 with no `E-` id (4.1, 4.2); new; missing. Would ask Q-03, open at the input, and Q-04, new; would check three reads, one matching E-303 on all four fields (3.4) |
| `candidate-2` | completed | One to one with model, severity and dimension differing; function differs on the same evidence (edge rule 2); evidence added and missing; the refuted finding not repeated |

Two arms, one blocked run: the report (4.4) gives the baseline one completed run beside one
blocked, and the candidate two.

## By story

| Story | What it uses |
|---|---|
| 1.1, 1.2 | D-14 at `leave` for `decision_ref`; D-15 at `withdrawn` for `withdraw` |
| 2.1 | `input` and `reference` pass; `stage3-reopened`, `stage4-handed-over`, `reconfirmed`, reversed tags and an unrelated repository fail |
| 2.2 | Classes at `input`, F-001 and F-002 supplied; `stage4-draft` as a late input |
| 2.3 | The snapshot of `input`, then a file changed, removed or added in the store |
| 2.4 | The nine findings at `reference`; F-007 and F-009 unavailable, the rest eligible |
| 3.4 | `candidate-1`'s questions and checks; `baseline-2` blocked |
| 4.2 | Every shape and flag across the three completed runs, as `stub/runs.yml` lists |
| 4.3 | The merge of `candidate-1`; the new findings of `baseline-1` and `candidate-1` |
| 4.4 | Both arms, one blocked run, the refuted claim repeated in `baseline-1` only |
