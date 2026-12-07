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

## Answers so far

Questions 1, 2, 3, 5, 7, 9 and 10 have proposed answers in [02-prd.md](02-prd.md), "Decisions"
(D2, D3, D4, D5, D8, D6, D7). Questions 4, 6 and 8 have proposed answers in
[03-architecture.md](03-architecture.md): pairing and labels, the store and its manifest, and the
replay workspace with unchanged prompts.
