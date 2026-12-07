# Records, roles and statuses

**What is here:** the roles, where a decision is recorded, the id prefixes and the status sets.
**Read it when:** you set a status, record a decision or pick an id.

Who decides what, where a decision is written, what each id prefix means and which values each
status takes — defined once here. Templates and prompts link to this page instead of restating
it; a list repeated elsewhere is identical to the one here.

## Roles

| Role | Who | Sets |
|---|---|---|
| Sponsor | The client's buyer of the assessment; chairs kick-off and read-out | Scope, the next-step decision, acceptance of a deliverable |
| Technical owner | The client's owner of a monitoring tool, platform, on-call rota or product function | Gives access and exports; signs an SLO target and an alert's owner and threshold |
| Owner of a finding's verdict | The technical owner of what the finding is about, named in the verdict batch | The verdict, in writing |
| Owner of a decision | Whoever has authority for that decision: the sponsor for scope and next step, a technical owner for a target, a threshold or a verdict | The decision; named under "Decided by" in the register |
| Lead | The engagement lead, accountable, writes the report; does the work of any role not staffed | Records decisions, facts and severities; returns or confirms a stage |
| Reviewer | Whoever runs a review round ([review.md](../templates/review.md)) | Item and round verdicts of the review only; a reading of evidence is a recommendation |
| Agent | An agent running a stage prompt | Its own stage `draft` or `handed_over`; everything it writes enters as an assumption or proposed |

"The owner", unqualified, is the owner of the decision at hand. A question for the owner is
never decided by the lead, a reviewer or an agent. If the lead answers one anyway, the state
file records `answered_by` as the lead and `tools/stagegate.py` warns (W03). The summary then
states that targets and verdicts are not yet the client's. The warning does not shut a gate.
The same holds for an answer someone gave on the owner's behalf. The state file records who
answered and in what capacity as `answered_by: {name, role}`, role owner, lead or delegate,
and whose answer it is as `on_behalf_of` beside it. Only role owner without `on_behalf_of` is
the client's own answer; anything else is provisional, and the report cannot reach validated
until a new decision ref records the owner's own answer. Free text such as "Name (lead)" or
"Name, on behalf of the sponsor" is still read, from its wording, and warns (W08) so that it is
restated in the structured form ([stagegate.md](../tools/stagegate.md#who-answered-and-on-whose-behalf)).
Restating changes how an answer is recorded, not who authorized it. The report's acceptance
records who set its state the same way, as `acceptance.by: {name, role}`
([stagegate.md](../tools/stagegate.md#who-set-the-state)). When the lead changes during
the engagement, the former lead's name goes into `scope.former_leads`, so that their answers
stay the lead's. A name recorded as the lead by mistake is removed only by a correction backed by
a decision in the register ([stagegate.md](../tools/stagegate.md#correcting-the-leads-names)), and
a question asked wrongly is replaced by a new one, never deleted
([stagegate.md](../tools/stagegate.md#replacing-a-question)).
The lead confirming a stage is the lead's own role and is not that warning; `acting_as_owner:
true` on the confirmation is the mark that the lead confirmed in the client's place. When the
actor is a person's name rather than the role `lead`, `scope.lead` in the state file holds
that name, or the warning cannot see it. An unfilled `scope.lead` matches nobody.

An engagement whose questions already cite a `D-` id and do not yet record `answered_by`
resumes with `tools/stagegate.py lint --decisions` on the decision register. Decided by on
that row is the actor. The check does not guess one. A missing or placeholder cell is
reconciled by hand. The first time `answered_by` is written for that same id, copied or
restated as `{name, role}`, is the migration, run as `lint --since PREV --decisions
decisions.md` so that it is checked against Decided by (without the register it is the
person's reconciliation, not a verified identity);
afterwards the actor changes only by a new decision ref
([stagegate.md](../tools/stagegate.md)).

## Where a decision is recorded

- **Every decision is a row in the decision register** (`decisions.md`, created by
  `init-engagement.sh`): scope, an owner's answer, a verdict, a stage confirmation, an agreed
  target, the sponsor's acceptance of the report
  ([closing the report](report.md#closing-the-report)). The row has a `D-` id, the decision,
  who decided, the date and the evidence (the written answer). It is recorded before any
  document cites it; documents cite the id, never "the owner said".
- **An architecture decision also gets an ADR file** — one that fixes how the client's system
  or its telemetry is built, with alternatives worth keeping. It uses
  [adr.md](../templates/adr.md) (`ADR-` id); its register row cites
  the ADR id under Evidence. The ADR does not replace the row.
- **A row is never edited.** A changed decision is a new row whose status line names the row it
  supersedes; the old row is marked superseded with a link to the new one.

## Id prefixes

Ids are stable: never renumbered or reused; a superseded record keeps its id with a link to what
replaced it. One prefix, one kind of record.

| Prefix | Record | File | Written by |
|---|---|---|---|
| `O-` | Fact | Facts ledger (`facts.md`) | Lead |
| `D-` | Decision | Decision register (`decisions.md`) | Lead, for the owner of the decision |
| `ADR-` | Architecture decision | [adr.md](../templates/adr.md), cited from its `D-` row | Lead |
| `R-` | Risk | Risk register (`risks.md`, [risk-register.md](../templates/risk-register.md)) | Lead; the agent proposes |
| `Q-` | Owner question | [owner-questions.md](../templates/owner-questions.md), `engagement-state.yml` | Lead; the agent proposes |
| `L-` | Inventory row | Stage 1 `inventory.md` | Agent or lead |
| `E-` | Evidence check | Evidence catalog of each stage (stage 1 E-1xx, stage 2 E-2xx …) | Whoever ran the check |
| `G-` | Gap result | Stage 3 report | Agent or lead |
| `F-` | Finding | `findings/F-NNN.md` ([finding.md](../templates/finding.md)) | Agent or lead; verdict by its owner |
| `REC-` | Recommendation, on confirmed findings only | Stage 6, [report.md](../templates/report.md) | Agent or lead |
| `V-` | Verification task for an assumption | Stage 6 | Agent or lead |
| `W-` | Work towards an accepted decision | Stage 6, [roadmap.md](../templates/roadmap.md) | Agent or lead |
| `S-` | Service in the SRE catalogue: tier, owner, dependencies | SRE stage 1 `sre/service-catalogue.md` (template `sre/templates/service-catalogue.md`) | Agent or lead; the tier confirmed by its owner |
| `T-` | Reliability target per tier or service: SLO, RTO, RPO, rollout, on-call and toil limits | SRE stage 2 `sre/targets/` (template `sre/templates/reliability-targets.md`) | Agent proposes; a technical owner agrees, recorded as a `D-` row |
| `B-` | Baseline number with its method, window and source, or *not measured* | SRE stage 1 `sre/baseline.md` (`tools/baseline.py`); the summary's baseline section | Agent or lead |
| `M-` | Milestone | [roadmap.md](../templates/roadmap.md) | Lead |
| `CR-` | Change request | [sow.md](../templates/sow.md) | Lead |
| `R` (no hyphen) | Review item | [review.md](../templates/review.md) | Reviewer |

**Ids in a host's records.** When the engagement lives in a knowledge base whose own ledgers
already use a kit prefix (its own `D-` decisions, `M-` items), a kit id is cited with its file
or record wherever the two could meet: "roadmap M-3", "decisions.md D-12". The kit's prefixes
are not renamed.

One sequence for every type: `Q-`, `F-`, `REC-`, `V-`, `W-`. `E-` too: one sequence per engagement across types, so a second type's checks continue each stage's block (E-1xx …). Spec ids (journeys, functions, SLOs, alerts) are the spec's own and checked by speclint. Tool
rule ids (`G01`, `SL001`, `M04`, `W01`) have no hyphen and are not records.

## Status sets

Each set is a separate field; one word never stands for two. An accepted decision is not an
implemented function, and an implemented function is not a proven detection.

| Set | Values | Where | Set by |
|---|---|---|---|
| Stage status | `not_started` · `draft` · `handed_over` · `returned` · `confirmed` | `engagement-state.yml`; stagegate | Agent: `draft`, `handed_over`; lead: `returned`, `confirmed` |
| Inventory object | confirmed · differs · not found · not verifiable | Stage 1; SRE catalogue (`S-`) | Agent; lead confirms with the stage |
| Signal state | `live` · `differs` · `to_build` · `not_verifiable` | Spec `signals`; stage 3; speclint | Agent; lead confirms with the stage |
| Spec row status | `proposed` · `confirmed` | Spec `slos`, `alerts`; speclint; SRE targets (`T-`) | `confirmed` once a technical owner agreed target, owner and threshold |
| Alert state | `shadow` · `paging` | Spec `alerts`; [slo-alerts](../templates/spec-set/slo-alerts.md) | `paging` only when its paging gate is shown |
| Error class | `expected` · `failure` · `caller_defect` · `ambiguous` · `unknown` · `none` | Spec `taxonomy`; speclint | Agent; lead checks against the code path |
| User impact | `blocked` · `degraded` · `unaffected` · `unknown` | Spec `taxonomy`; speclint | As error class |
| Severity | `P1` · `P2` · `P3` | A finding (scale in [finding.md](../templates/finding.md)); separately, an alert's paging severity; speclint | Agent proposes; lead sets, with the reason |
| Finding verdict | assumption (drafted) · confirmed · disputed · refuted · inconclusive · resolved | [finding.md](../templates/finding.md) | Owner of the finding's verdict |
| Decision | proposed · accepted · superseded | Register, finding, stage report | Owner of the decision; lead records |
| Implementation | absent · partial · implemented | Finding, stage report, SRE gap rows | Lead, from evidence |
| Verification | untested · observed · reproduced | Finding, stage report | Lead, from evidence |
| Fact | assumption · confirmed · disputed · refuted | Facts ledger | Agent output enters as assumption; lead confirms; never deleted |
| Risk | open · accepted · mitigated · closed · superseded | Risk register | Lead records; owner *proposed* until the client's owner accepts |
| Evidence level | browser · agent · tenant · document only | Finding; playbook principle 3 | Whoever cites it |
| Confidence | `high` · `medium` · `low` | Finding, stage report, maturity; maturity.py | Author, with the reason |
| Maturity score | `scored` · `partial` · `not_scored` · `na`; a level 1–5, marked provisional until its findings' verdicts | `maturity.yml`; maturity.py | Agent; lead confirms with stage 5; `na` with the client's agreement |
| Proof record | demonstrated · design only | [golden-journey-proof.md](../templates/golden-journey-proof.md); SRE [recovery-proof.md](../sre/templates/recovery-proof.md) | Lead, from what was run |
| Document status | draft · accepted | Stage report header | Lead |
| Review | item: open · closed · accepted as a known limitation; round: approved · approved with changes · rework | [review.md](../templates/review.md) | Reviewer |
| Acceptance | accepted · accepted with limitations · rejected; for implementation go · go with exceptions · no-go | [acceptance.md](../templates/acceptance.md); readiness outcome: [readiness-review.md](../sre/templates/readiness-review.md) | Sponsor; readiness: the service owner |
| Report acceptance | `technically_complete` · `validated` · `ready_for_delivery` · `accepted` | `engagement-state.yml` `acceptance.state`; stagegate. Not access agreed, and not a stage's `confirmed` | Lead records the state. `accepted` is the sponsor's decision, a `D-` row |

Two readings, not values: *not in scope (format)* for a row the format excludes; *absent by
design* for a thing the client chose not to have; each states its reason.

Values in `code` are what a tool accepts; `tools/tests/test_records.sh` checks them against
stagegate, speclint and maturity.
