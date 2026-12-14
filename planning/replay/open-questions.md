# Replay: open questions

Each question is closed in the phase named, with the answer written here and the phase
document updated.

| # | Question | Why it matters | Closed in |
|---|---|---|---|
| 1 | What exactly is in the snapshot: evidence records and the files they cite only, or also the code checkout and the full exports the agent searched? | A narrow snapshot keeps less client data but may miss what a new version would look for; a wide one is closer to a real rerun | Requirements |
| 2 | Which stages replay: all six in order, each on the replay's own previous stages, or each stage on the confirmed previous stages? | In order measures the whole chain; on confirmed inputs isolates one stage's change | Requirements |
| 3 | How are owner answers fed in: the decision register as it stood when each stage ran, or as it stands at the end? | Answers given after a stage ran would let the replay know more than the original did | Requirements |
| 4 | Pairing rule: what counts as the same finding (same function and overlapping evidence ids, or more)? What is a change in substance? | Decides every label and so the share | Architecture |
| 5 | How many runs per version, to separate version effects from run-to-run variation? | One run may show noise as a regression | Requirements |
| 6 | Where is the snapshot stored, and how is its integrity shown (hash manifest, signed commit)? | Retention leave names a store; a replay must prove it read the frozen inputs | Architecture |
| 7 | What does the client's leave have to say (purpose, period, store, who may run a replay, deletion)? | Without it no real engagement can be replayed | Requirements, with a SOW clause in the kit and the edition's own wording |
| 8 | Does a replay reuse the stage prompts unchanged, with a replay mode in the rules, or a separate wrapper? | Changing the prompts for replay would measure a different harness | Architecture |
| 9 | How are "would ask" questions counted and shown? | A version that asks more is not worse by itself | Requirements |
| 10 | Is the replay share shown per stage, per dimension, per severity? | Decides what a maintainer can act on | Requirements |
| 11 | Does the first version cover the SRE assessment as well, and how is a combined engagement replayed? | The SRE type has its own stages, records and folders; a combined engagement shares `findings/` | Requirements, after confirmation |

## Answers so far

All eleven are closed: the owner confirmed D1 to D12 on 2026-12-07, and D13 on 2026-12-14.

| # | Answer |
|---|---|
| 1 | Stage 4's inputs at the input commit, by artifact class; no code, no live access (D2) |
| 2 | Stage 4 only, isolated (D1, D3) |
| 3 | The register at the input commit, named by the person (D4) |
| 4 | Connected components of a candidate graph; a person adjudicates agreement ([architecture](03-architecture.md#grouping-fr12-fr13-open-question-4), D11) |
| 5 | Three runs per arm, baseline and candidate, exploratory (D5, D9) |
| 6 | A store the leave names, outside git history; a manifest of hashes in the repository ([architecture](03-architecture.md#retention-and-storage-fr1-to-fr3-open-question-6)) |
| 7 | Purpose, store, environment and model provider, who, data categories, period, deletion (D8) |
| 8 | Prompts unchanged; a workspace with its own instructions file and a workflow adapter, in an isolated runner ([architecture](03-architecture.md#the-runner-and-the-workspace-fr8-to-fr11-d12-open-question-8)) |
| 9 | Only questions and checks new against the input count (D6) |
| 10 | Per finding group, by severity and dimension; agreement per run and arm (D7) |
| 11 | Stage 4 of either type; a combined engagement once per type, never pooled ([architecture](03-architecture.md#assessment-types-d13), D13) |
