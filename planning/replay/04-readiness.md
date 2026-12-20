# Replay: readiness check (phase 4)

**Status:** requirements and architecture traced; the owner confirmed the decisions on
2026-12-07, so stories can start; D13 (both assessment types) confirmed 2026-12-14 and traced. An outside review of the planning took three rounds: no-go on
revision 1 (3 P1, 14 P2, 7 P3), no-go on revision 2 (1 P1, 5 P2, 3 P3), go on the round-2
fixes, with three P3 items, since closed.

## Requirements against architecture

| Requirement | Architecture section | Story |
|---|---|---|
| FR1 retention record | Retention and storage; Assessment types, "The leave names its types" | 1.1, 1.1 follow-up |
| FR2 store outside git history | Retention and storage, "What goes where" | 1.1, 5.2 |
| FR3 expiry, withdrawal, stop, deletion | Retention and storage, "Deletion" | 1.2a, 1.2b |
| FR4 boundaries and artifact classes | Snapshot and reference; Assessment types | 2.1, 2.2, 2.5 |
| FR5 reference kept apart | Snapshot and reference; preflight "Reference unreachable" | 2.2, 2.6, 3.2a, 3.2c |
| FR6 verify from the store | Snapshot and reference | 2.3, 2.6 |
| FR7 eligibility complete and frozen | Snapshot and reference; Assessment types, "Attribution records" | 2.4, 2.5 |
| FR8 unchanged prompts, adapter, fresh context | The runner and the workspace | 3.1, 3.2a, 3.2b, 3.2c, 3.3a, 3.3b |
| FR9 run identity, outcome and collection status | The runner and the workspace; Assessment types | 3.1, 3.4a, 3.4b.2b, 3.5a, 3.5b |
| FR10 blocked runs are results | Workflow adapter; Adjudication and the report | 3.3, 4.4a, 4.4b.1, 4.4b.2 |
| FR11 would ask, would check | The runner and the workspace (D6) | 3.4b.1, 3.4b.2a, 3.4b.2b, 3.5b |
| FR12 groups | Frozen reference evidence and grouping | 2.6, 4.1, 4.2a, 4.2b.1, 4.2b.2 |
| FR13 flags | Grouping | 4.2 |
| FR14 per-finding adjudication | Adjudication and the report | 4.3a, 4.3b |
| FR15 report | Adjudication and the report | 4.4a, 4.4b.1, 4.4b.2 |
| FR16 measures | Measures | 5.1 |
| FR17 packaging | Packaging and the kit | 5.2 |
| FR18 method page, SOW clause | Components | 5.3a, 5.3b |
| NFR1 no network | Components | all |
| NFR2 deterministic comparison | Grouping; Tests | 4.2, 5.4, 5.5 |
| NFR3 nothing enters the kit | Packaging and the kit | 5.2, 5.4, 5.5 |
| NFR4 review time | (pilot hypothesis) | 6.1 |
| D12 enforced boundary | Preflight | 3.2a, 3.2b, 3.2c, 3.5a |
| D13 both assessment types | Assessment types; the type rows of the runner, Grouping, the report and Measures | 1.1 follow-up, 5.5, 2.5, 2.3, 2.4, 3.1 to 3.4, 4.1, 4.2, 4.4a, 4.4b.1, 4.4b.2, 5.1, 5.6 |
| D14 frozen reference evidence (confirmed 2026-12-17) | Frozen reference evidence, manifest v3, preflight and grouping | 2.6, 3.2a, 3.2c, 4.2a, 4.2b.2 |

Every requirement has a section and a story; no section is without a requirement.

## Before stories start

| Condition | State |
|---|---|
| The owner confirms D1 to D12, or changes them (architecture, "If a decision changes") | confirmed 2026-12-07 |
| Release to carry it: after 0.23.0 (released 2026-12-07) | 0.24.0 |
| Plan amended after the fixture story's review: evidence identity by provenance, supplied findings outside the agreement denominator, catalog fields and "comparability unknown", re-asked questions, blocked outcome in the run ledger, commit walk for the boundary | amended 2026-12-07, before stories 2.1 to 4.4 |
| Plan amended for D13, the SRE assessment in the first version: `--assessment` checked against the state file and against the types the leave lists, a manifest (version 2), ledger and store folder per type under one retention record, the SRE class table, `findings/` split by stage provenance with a person's attribution where the history cannot settle it (the Model line only describes), identities frozen by original id, the service (`S-`, any tier) as SRE's grouping unit, reports and measures per type; the 1.1 follow-up and stories 5.5 and 2.5 added after 2.2, 5.6 after 5.1. Revised after review round 1 (5 P2, 7 P3) | amended 2026-12-14, before stories 2.3 to 5.3; 2.2 (in review) stays observability only |

## Before the first real run (phase 6)

| Condition | State |
|---|---|
| A confirmed engagement whose repository can be read, with stage 4 confirmed | the first pilot's repository is to be obtained |
| The client's written leave, recorded as a decision with every field of the retention record | to be obtained |
| An isolated runner that passes preflight | to be set up |
| The baseline harness version runnable (its kit commit available) | to check on the pilot's state file |
| For an SRE or combined pilot: the leave covers the SRE type and its data categories (incident, paging, deploy and backup exports), and `assessments` in the record lists it | to check against the leave |
| The person who sorts eligibility and adjudicates, with time booked | to name |
