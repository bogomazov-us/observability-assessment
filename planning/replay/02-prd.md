# Replay: requirements (phase 2)

**Status:** draft. Decisions marked *proposed* wait for the owner's confirmation.
**Inputs:** [01-brief.md](01-brief.md), [open-questions.md](open-questions.md).

## What the stage inputs allow

The stages differ in what they read, and that decides what a replay can do without the client:

| Stage | Reads | Replay from a snapshot |
|---|---|---|
| 1 Inventory | code checkout, live monitoring estate | Only with a code snapshot; live estate reads cannot be repeated, only their recorded results |
| 2 Target model | captures, code checkout, stage 1 scan and exports | With captures and a code snapshot |
| 3 Gap | stage 2 spec, code checkout, live estate and logs | Partly: live queries cannot be repeated; their recorded results can be given as evidence |
| 4 Findings | confirmed spec and gap, scan report, exports, facts ledger; and read queries and code lines of its own | In part: drafting from the evidence stages 1 to 3 recorded; its own new queries and code reads cannot be repeated ([architecture](03-architecture.md#one-correction-to-the-requirements-first)) |
| 5 Maturity | findings with verdicts, gap, spec, inventory | Yes |
| 6 Recommendations | findings, decision register, maturity, kickoff note | Yes |

Stage 4 is where the harness target is measured ([agent-harness.md](../../method/agent-harness.md#measuring-the-harness)),
and stages 5 and 6 read only committed files; stage 4 reads committed files and may add
queries and code reads of its own. The first version replays those three, stage 4 from recorded
evidence only.

## Decisions

| # | Question | Decision | State |
|---|---|---|---|
| D1 | Scope of the first version | Stages 4, 5 and 6. Stages 1 to 3 are a later version, needing a code snapshot and recorded live results | proposed |
| D2 | What the snapshot holds | The committed inputs those stages name: confirmed spec and gap notes, scan report, exports, inventory, facts ledger, decision register, findings with verdicts (for 5 and 6), kickoff note. No code checkout and no live access in the first version | proposed |
| D3 | Chain or isolated | Isolated by default: each stage reads the confirmed outputs of the stages before it, so a difference belongs to that stage. A chained mode (stage 5 reads the replay's stage 4) is an option, reported separately | proposed |
| D4 | Owner answers | The decision register as it stood when the original stage started, read from git at that stage's gate commit. Later answers are not given | proposed |
| D5 | Runs per version | Three runs of each replayed stage per version; a difference between versions is read against the spread of the runs of one version | proposed |
| D6 | Questions the replay would ask | Recorded as "would ask" in the replay's progress log and owner-questions file, never sent; counted per stage and shown in the comparison | proposed |
| D7 | Granularity of results | Per stage and per finding; for stage 4 also per severity and per dimension; for stage 5 per dimension level; never pooled across engagements | proposed |
| D8 | Client leave | Written leave recorded in the decision register before the snapshot is kept: purpose (measuring later kit versions), the store, who may run a replay, the period, deletion. The kit gives a SOW clause; the edition words it for its own contracts | proposed |

## Functional requirements

**Snapshot**

- FR1. A tool writes the snapshot of a confirmed engagement for the stages in scope: the files
  named in D2, copied as they were at each stage's gate commit, with a manifest of paths and
  SHA-256 hashes, the engagement's kit version and the source commit.
- FR2. The snapshot refuses a stage that is not confirmed in the state file, and an engagement
  whose decision register has no retention decision (D8).
- FR3. The manifest records the retention decision ref and the deletion date. A check reports a
  snapshot past its deletion date as an error.
- FR4. Before a replay starts, the manifest is verified: a missing or changed file stops it.

**Replay run**

- FR5. A replay runs a stage prompt of the new kit version unchanged, against the snapshot, into
  `replay/VERSION/run-N/` of the engagement repository. The confirmed outputs are not written.
- FR6. The replay has its own state file and progress logs under `replay/`, with the harness,
  the agent and the model recorded as on a real stage, and `replay: true`.
- FR7. A replay has no client access: its instructions file names the snapshot as the only
  input, and the agent mode is approvals throughout, as stages 1 to 5.
- FR8. A question the stage would put to the owner is recorded and not asked (D6). A check the
  stage would run on the code or the estate is recorded as "would check" and nothing is drafted
  from it; both are counted.

**Comparison**

- FR9. A tool pairs each replayed finding with confirmed ones by the function it is about and
  the evidence ids it cites, and labels every finding on both sides once: matched, changed
  (scope, severity or conclusion), new, missing. One-to-many pairs are allowed; a pair the
  rules do not decide is labelled undecided and left to the person.
- FR10. For stage 5 the tool compares levels per dimension; for stage 6 the recommendation
  cards by the findings they rest on.
- FR11. The comparison prints per stage: counts per label, the share matched, the "would ask"
  count, and the spread across runs (D5).
- FR12. A person reviews the changed, new, missing and undecided items and records the round as
  a review block of the replay's state file, with hours.

**Measures**

- FR13. `tools/harness-metrics.py` reads replay state files as class `replay`: printed beside
  the other classes, never pooled with them and never read against the 70 % target.

**Method and templates**

- FR14. A method page describes when to replay, what it measures and what it does not, and the
  data-handling conditions; `method/agent-data-handling.md` points at it.
- FR15. `templates/sow.md` gets an optional retention clause for replay (D8).

## Non-functional requirements

- NFR1. No network access by the tools; standard library and the kit's existing dependencies.
- NFR2. Deterministic outputs for the same inputs (sorting, no timestamps beyond those recorded).
- NFR3. Nothing from a snapshot or a replay enters the kit; tests use fictional fixtures.
- NFR4. A replay of three stages, three runs each, is reviewable in under two person-hours on an
  engagement of the first engagement's size.

## Out of scope for the first version

- Replaying stages 1 to 3.
- Comparing two replays of different versions directly; each is compared with the confirmed
  result.
- Any automatic change to prompts from replay results.

## Acceptance

- A fictional engagement in the kit's fixtures is snapshotted, replayed (with a stub agent
  output in tests) and compared; every label appears at least once in the tests.
- `harness-metrics.py` prints class `replay` and leaves the other classes and the target
  unchanged on the same engagement.
- A snapshot without a retention decision, past its deletion date or with a changed file is
  refused.
