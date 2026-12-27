# Maturity model

Five levels: **1 Opportunistic · 2 Developing · 3 Engaging · 4 Sustainable · 5 Transformative**.
The model scores **what the organisation can do**, not which technology it uses: any source
that produces the capability counts (business events, structured logs, spans, database records).
Report it as a profile, never as one number.

## Diagnostic coverage alongside the profile

Report [verified critical functions](../tools/speclint.md#diagnostic-coverage) as a
fraction with scope, date, evidence and gaps. Use the records when judging function
coverage, error semantics, service objectives and alert quality against their own
criteria. A delivered notification alone says nothing about diagnosis. A missing
drill leaves the response path unverified. Neither the percentage nor a clean lint
run awards a maturity level. Keep the profile and scoring rules unchanged.

## Scoring rules

1. **Scope first.** Write down the journeys and services in scope before scoring. "Tier-1" in
   the table below means the functions in that scope.
2. **The score is the highest level whose criteria are fully evidenced** for the functions in
   scope. Levels are cumulative: level N needs every applicable criterion of levels 2 to N, and
   evidence of a higher level does not make up for a gap below it. Cells that describe an
   absence ("none", "unknown", "no owners") are starting points, not requirements. Criteria
   that hold for only some functions give **partial**: score the level below and write the
   coverage ("level 3 on 2 of 5 functions").
3. **Evidence per score.** Each score names its evidence: an export, a query, a trace, a code
   path, a configuration. Level 1 too: the export or query that came back empty — a level
   nobody looked for is *not scored* (rule 4), not level 1. Interviews and documents alone are not enough to go above level 2; that is a ceiling,
   not an entitlement. A machine-made export (a billing export, a configuration dump) is tool
   evidence wherever it is stored.
4. **Not scored** when the evidence could not be obtained (no access, no answer in time). It is
   not level 1; it is a gap, and it goes into the findings with the reason.
5. **N/A** when the dimension does not apply and the client agrees, with one sentence why
   (for example dimension 14 when the client does not intend to use operational analytics, or
   dimension 15 when no function in scope is served by a language model).
   N/A dimensions are left out of the profile. **A single criterion** can be N/A the same way
   when it does not apply to the scope (profiling on a managed service, mobile criteria with no
   mobile app): one sentence why, agreed by the client, recorded in `na_criteria`. The
   dimension is still scored on its other criteria.
6. **Confidence** per score:
   - **high** — tool evidence (export, query, trace) covering all functions in scope;
   - **medium** — tool evidence for a sample, or one source not cross-checked;
   - **low** — interviews or documents only (caps the score at 2, rule 3).
7. **No overall average.** Show the profile. If a summary is asked for, give the distribution
   ("4 dimensions at 2, 6 at 3, 1 not scored") and the three dimensions that block the next
   step; if a single number is unavoidable, state the weights and have the client agree them.

One piece of evidence may support several dimensions, but each dimension makes its own claim
from it: a sampling configuration shows coverage in 2, intended delivery in 3 and cost control
in 13.

Report per dimension: level, coverage, evidence, confidence, and Highlights / Keep an eye on /
Lowlights.

Record the scores in `templates/maturity.yml`; the [maturity calculator](../tools/maturity.md)
checks them against these rules and prints the profile.

## Dimensions

Model version 2. Each dimension has a number for reading and an id that does not change between
versions; see [Model versions](#model-versions).

| # | Dimension | 1 | 2 | 3 | 4 | 5 |
|---|---|---|---|---|---|---|
| 1 | Business-function model | No journeys defined; faults reported by customers | Journeys listed, no functions or owners | Tier-1 journeys decomposed into functions with owners | Every function has a signal, SLI and threshold | Model maintained with the code (story template, release check) |
| 2 | Telemetry coverage | Infrastructure metrics only | Some services and the front end partly covered | All tier-1 components emit telemetry | Coverage measured: share of tier-1 calls linked end to end in a controlled run, with the denominator stated; where applicable, time and resource hot spots on tier-1 traced to code or a dependency (profile or equivalent) | Coverage is a release gate |
| 3 | Telemetry pipeline and signal quality | Pipeline reliability and signal quality not shown | Sources, collection paths, processing and destinations listed for the scope | Loss, refused data, backlog and delivery lag monitored and alerted on tier-1 paths; required fields defined and checked on sampled tier-1 telemetry | Unexpected loss, delivery lag and schema conformance measured end to end against stated objectives; applicable cardinality limits set and monitored per service | Telemetry-quality regressions caught automatically in changes and at runtime; violations tracked through verified remediation |
| 4 | Error semantics | HTTP status only | Some codes logged | Codes classified expected / failure on critical paths | Full taxonomy, ambiguous outcomes identified; refusals inside HTTP 200 recognised | Taxonomy enforced in code review |
| 5 | Correlation | None | Request IDs in some logs | Correlation ID end to end on tier-1 | Entry point → service → downstream linked for tier-1 functions, including web and mobile real-user events where applicable | Investigations that cross services use the linkage routinely (sampled in post-incident reviews) |
| 6 | Business outcome data | No outcome data outside the database | Outcomes reconstructable by hand (analytics, ad-hoc queries) | Outcome per critical step available to monitoring from some source | Outcome, error class and IDs per attempt, used in SLIs | Outcome data drives product and operations decisions |
| 7 | SLOs | None | Availability targets in contracts only | SLOs on some journeys | SLOs on all tier-1 functions, valid and good defined per SLI, error budgets tracked | Error-budget policy changes release decisions |
| 8 | Alert quality | Host and threshold alerts, noisy | Some per-service alerts; no owners | Per-function alerts with owners | Every alert has owner, sample rule, runbook; actionable share measured; SLO alerts notify by error-budget burn rate, urgency by rate (multi-window burn rate or an evidenced equivalent) | Actionable share at the agreed target; reviewed weekly |
| 9 | Incident response | Ad hoc | On-call exists, no roles | Roles, severity levels, post-incident reviews | Blameless reviews with deadlines; detection and recovery times measured | Exercises run; recurrence tracked |
| 10 | Outside-in checks | None | Uptime checks | Synthetic check on each tier-1 entry point; real-user experience measured on in-scope channels (web: Core Web Vitals; mobile: crashes, hangs, start-up time) | Synthetic check per tier-1 journey from locations representative of users; real-user data split by journey, channel and version | Synthetic and real-user results tied to SLOs |
| 11 | Release observability | None | Deploy markers | Release compared before / after | Release check: every release proves its signals | Automated gate |
| 12 | Telemetry data governance and protection | Retention, sensitive data and access in telemetry unknown | Destinations, retention settings and sensitive-data classes (personal data, secrets, tokens) identified | Retention, collection and access rules set per signal and destination; effective configuration matches them | Rules enforced by controls (prevention, redaction, tokenisation, access); a planted-data test shows nothing prohibited reaches an unauthorised destination; access to sensitive telemetry logged | Violations detected automatically across telemetry paths; exceptions tracked through verified remediation |
| 13 | Telemetry cost | Spend not identified | Total spend per billing period known, with the cost boundary stated | Spend allocated to signals and to services or teams by a documented method; the unallocated remainder visible | Spend forecast and tracked against an agreed budget; volume, sampling, retention and tiers adjusted on measured cost and stated requirements | Cost decisions use cost-to-value measures, keep coverage, quality and governance objectives, and their effect is measured |
| 14 | Operational analytics (optional, N/A allowed) | None | Vendor anomaly detection on defaults | Anomaly detection tuned; correlation used | Assisted investigation with read-only tool access | Assisted remediation on proven alert quality |
| 15 | AI and LLM system observability (optional, N/A allowed) | AI operations seen only as generic calls; answer quality known from complaints | Functions served by a model listed with their models, prompt templates, retrieval indexes and tools; quality reviewed by hand | Each AI operation of the tier-1 functions records its own semantics (inference, retrieval, tool, orchestration); a quality signal (user feedback or sampled evaluation) collected and attributed to the outcome it judges | Answer quality measured on a defined eligible population and sampling method, evaluated-good, evaluated-bad and unevaluated counted apart; the evaluator identified, versioned and accepted against human review for its use; results split by prompt, model, index and tool version; client-controlled changes evaluated before and compared after; provider changes detected and compared | Client-controlled prompt, model, index and tool changes gated on evaluation; provider changes and drift detected automatically, with a controlled response verified by the quality measurement |

**What each dimension owns.** A topic that touches several dimensions is scored in each for a
different claim, never twice for the same one:

- **2 coverage** owns whether the needed signals exist; **3** whether they arrive whole, on time
  and in shape; **5** whether they are linked; **10** whether the user's side is observed.
- **7** owns the SLI, the target and the error budget; **8** the detection and notification on
  them; **9** what happens after the notification.
- **12** owns what may be collected, kept and seen; **13** what it costs. Retention is policy in
  12 and storage cost in 13; cardinality is stability in 3 and cost in 13.
- **15** owns what is particular to functions served by a language model: the semantics each AI
  operation records (inference, retrieval, tool, orchestration, evaluation), how answer quality
  is measured (feedback, evaluation, the evaluator, the eligible population), the attribution of
  feedback and evaluation results that arrive later to the outcome they judge, and the tracking
  and evaluation of prompt, model, index and tool changes. The other dimensions keep their
  general criteria for these functions: 2 whether the AI operations emit telemetry, against its
  denominator; 3 whether that telemetry arrives whole and conforms to its schema; 5 the request
  linkage from the entry point through the operations; 4 the classes of refusals, filter blocks
  and tool failures; 6 the outcome per attempt; 7 the SLOs, a quality SLI among them; 11 the
  release check of deploys; 12 captured prompts and responses; 13 the spend on stored content
  and evaluation.

How to score dimension 15, and how the other dimensions read for functions served by a language
model, a retrieval pipeline or an agent: [llm-observability.md](llm-observability.md).

**Dimension 2, profiling.** The criterion is the capability to trace where time and resources
go, not a continuous profiler. On-demand profiles or runtime diagnostics count. N/A for the
criterion where code-level profiling does not apply (a managed service, a vendor product).

**Dimension 3, loss.** Intentional sampling, filtering and aggregation are not loss. An
objective states its boundary, denominator, window and how retries and duplicates are counted.
Exact producer-to-storage count equality is not required: controlled probes or another stated
reconciliation method count. Level 5 is not lost while a violation is open within its agreed
remediation window; an overdue or unowned one loses it. Where no violation occurred, a
controlled test shows the detection and remediation.

**Dimension 5, asynchronous work.** Message, job or business-transaction identifiers count as
linkage where a request does not run as one synchronous trace. Correlation is shown on
representative transactions through the path.

**Dimension 8, actionable share.** Deduplicated alert episodes in a stated window that led to a
warranted investigation, an operational action or an accepted work item, over all episodes. A
ticket opened automatically is not by itself an action; episodes nobody reviewed are reported
apart. Not every SLO alert pages: urgency follows the burn rate.

**Dimension 10, scope.** The denominator is the entry points of the tier-1 functions in scope,
not the main application. Several locations where geography or the network matters; an
internal application may need representative network segments instead. The link from a
real-user event to the backend is scored in 5.

**Dimension 12, controls.** The dimension scores implemented controls, not legal compliance.
Not collecting the data at all meets level 4 without a redaction step. The planted-data test
uses synthetic values, never real personal data or credentials; it shows representative
coverage of the signals and destinations, not that nothing could ever escape. Level 5 is not
lost while an exception is open within its agreed remediation window; an overdue or unowned one
loses it. Where no exception occurred, a controlled test shows the detection and remediation.

**Dimension 13, boundary.** State what the spend includes: licences, collectors, transport and
egress, storage, queries. Bundled pricing may be allocated by a stated model; exact cost per
signal is not required. At level 5, decisions may lower, keep or raise spend; a change that
breaches a coverage, quality or governance objective is corrected or reversed, and the result
verified.

**Dimension 15, evaluator.** An evaluator is a rule, a model-graded check or a person; its
identity, version and rubric are recorded. A model-graded evaluator counts at level 4 only when
its agreement with human review was measured on a representative sample that includes failure
cases and meets an acceptance criterion agreed for its intended use; disagreements and
limitations are recorded. For a pass/fail evaluator, report how many of the bad answers it
detected, not only the overall agreement: an evaluator that passes everything agrees well on a
sample of mostly good answers. The kit sets no universal percentage. The evaluator is
revalidated when it changes materially (its model, rubric or prompt). Until then its scores are
a level-3 signal.

**Dimension 15, quality measurement.** State the eligible population (the answers that could
be evaluated) and the sampling method. A rate and a window do not by themselves make a sample
representative, and user feedback leans to the answers people react to. Count evaluated-good,
evaluated-bad and unevaluated apart: unevaluated never counts as good, and evaluation coverage
is reported beside the quality result, not inside it. When the sample falls short of its stated
minimum, or the evaluator is unavailable, the result for that period is "insufficient data",
not a pass.

**Dimension 15, changes.** Three kinds, each with its own criteria:

- *Client-controlled* (prompt template, model choice or pinned version, index, tool, checks):
  level 4, evaluated on an evaluation set before and compared on live signals after; level 5,
  gated on the evaluation.
- *Provider change that can be seen* (the responding model or revision recorded on each call,
  or announced): level 4, detected, evaluated promptly and compared live; level 5, detected
  automatically, with a controlled response (pin, fallback, rollback of the prompt).
- *Provider change with no revision exposed*: the score states the limitation; behaviour is
  monitored (quality, refusal share, answer length, latency); level 5, drift detected
  automatically and the response verified.

A hosted model is scored by these rules; the change criteria are not N/A because the provider
controls the model. Capturing prompt or response text is not required at any level; where it is
captured, dimension 12 rules on it.

**Dimension 15, level 5.** As in 3 and 12, detection alone does not hold it: the record shows
the action taken and a quality measurement after it that verifies the effect. Where no real
drift occurred, a controlled regression (a degraded prompt or index on a test path) shows the
detection, the response and the verification.

Dimension 14 is not required for reliable operations; score it only when the client wants it.
Dimension 15 applies only where a function in scope is served by a language model; otherwise it
is N/A, or left out of the file.

**Dimension 9 is read against the agreed support mode.** Ask the hours of use and who is
responsible in them (intake, question 17). A service used in working hours only, with
off-hours notifications reviewed the next working day, has no off-hours on-call by agreement,
and that is not a defect; the mode is reviewed if the hours widen. Until the owner answers,
the absence of on-call is "not confirmed by the evidence", not a fact.

**Levels before the verdicts.** Stage 5 may set levels provisionally before the findings they
rest on have their verdicts. A verdict can change a level's scope, confidence or the level
itself; the level is re-read and the change recorded as a dated entry, not overwritten.

**Wording that stays within the evidence.**

- Telemetry that covers part of a success criterion is not coverage of it: write "with at
  least partial telemetry".
- No rules and no dashboards for an SLO do not exclude another implementation: write
  "continuous computation and tracking not shown", not "nothing computes an SLO".

**Dimension 14 in sequence.** Analytics is only as good as its inputs, so:

1. Fix and check the chosen input series first, with only that series' own dependencies.
   Start with one or two series whose density and meaning are stable; a longer list is
   candidates, not a commitment.
2. A heartbeat shows that telemetry arrives; it does not replace anomaly detection. For
   functions with little traffic, add deterministic synthetics.
3. A defect in an input reaches a model only if the model uses that computation; say which.
   Deploy windows may be treated apart when a model is trained, but are never removed from a
   user SLI.
4. Level 2 is done when the inputs, their missing-data behaviour, firing and delivery in shadow
   are checked, the history is reviewed and the limits are written.
5. Four weeks of history is a starting window, not proof of level 3; level 3 needs breaches
   that were classified and a shown use of correlation.
6. Do not call the cost small before the spend is attributed to the series and the models.

## Example row

| Dimension | Level | Coverage | Evidence | Confidence |
|---|---|---|---|---|
| 4 Error semantics | 2 (partial 3) | expected / failure classified on 1 of 3 functions | payment service error handler; 7-day span query | high |

**What moves the score fastest** — list, for the client, the three or four actions that lift the
most dimensions for the least effort (typically: error classification, correlation ID, per-function
alerts with owners, a release check).

**Evidence examples** (fictional; the shape of the evidence, not targets):

- **3 at level 4.** A 30-day reconciliation query on checkout traces: 1,000,000 spans generated,
  100,000 intended after 10 % head sampling, 99,000 received, so 1 % unexpected loss against a
  2 % objective; p99 delivery lag 24 s against 60 s; 98 % of sampled spans carry the required
  attributes; an active-series query per service against its limit, with the alert rule.
- **12 at level 4.** The collector's redaction and drop configuration; a test that sends a
  synthetic card number and a synthetic token through each tier-1 signal and shows neither in
  any destination; the platform's access-audit export for the log index of a tier-1 service.
- **13 at level 5.** A billing export allocated to signals and teams by a written rule; the
  decision record that cut debug-log retention from 30 to 7 days; before and after: spend down,
  tier-1 trace coverage, unexpected loss and the governance retention rule unchanged.
- **15, selected level-4 evidence** (not a fully evidenced score: a score names evidence for
  every criterion of levels 2 to 4). A 7-day span query on the support assistant showing, per
  operation type, the semantics the [guide](llm-observability.md#what-each-ai-operation-records)
  lists, the responding model and index version included; the evaluator record: a model-graded
  groundedness check, its version and rubric, compared with two reviewers on 150 answers drawn
  across question types, 40 of them bad, of which it flagged 34 against an acceptance criterion
  of 32 agreed with the product owner; the week's quality report, one
  window for every figure: 4,000 eligible answers, 280 sampled at random (a sampling rate of
  7.0 %), 268 evaluated (95.7 % of the sample; 12 unevaluated on an evaluator timeout), so 6.7 %
  of the eligible answers covered; among the evaluated, 251 good and 17 bad, 93.7 % good; each
  figure shown apart and split by template, model and index version; the change records of a
  template change and an index rebuild, each with the evaluation set before and the live
  comparison after.

## Model versions

`templates/maturity.yml` records `model_version: 2` and, per dimension, its number and id.
Dimension 15 was added to version 2 in release 0.21.0. It is optional, and a version 2 file
without it stays valid: absent means not assessed, and the profile does not show it. No version
change and no migration: no score of an existing dimension changes. A
file without `model_version`, or with `model_version: 1`, is a version 1 file: 12 dimensions,
checked against the version 1 table with a warning. Any other version is refused.

| Id | Version 2 | Version 1 | Version 1 score on migration |
|---|---|---|---|
| `business_functions` | 1 | 1 | carried |
| `telemetry_coverage` | 2 | 2 | carried below level 4; from 4, re-scored (profiling added) |
| `pipeline_signal_quality` | 3 | — | new: not scored |
| `error_semantics` | 4 | 3 | carried |
| `correlation` | 5 | 4 | carried below level 4; from 4, re-scored (entry points, real-user events) |
| `business_outcomes` | 6 | 5 | carried |
| `slos` | 7 | 6 | carried |
| `alert_quality` | 8 | 7 | carried below level 4; from 4, re-scored (burn rate) |
| `incident_response` | 9 | 8 | carried |
| `outside_in` | 10 | 9 | carried below level 3; from 3, re-scored (channels, Core Web Vitals, mobile) |
| `release_observability` | 11 | 10 | carried |
| `data_governance` | 12 | 11, split | not scored; the version 1 score kept as a note only |
| `telemetry_cost` | 13 | 11, split | not scored; the version 1 score kept as a note only |
| `operational_analytics` | 14 | 12 | carried, N/A included |
| `ai_llm_systems` | 15 | — | added in 0.21.0, optional: absent means not assessed; not written by the migration |

`tools/maturity.py --migrate old.yml > new.yml` writes a version 2 file by this table. It
checks the version 1 file first and the result after, and prints nothing if either fails; it
refuses a version 2 file. A re-scored or new dimension becomes `not_scored`, with the reason
naming the version 1 score; the version 1 entry (level, coverage, evidence, confidence) is kept
under `v1_record` for the re-scoring, never as a version 2 score. A partial score counts by its
higher level. A version 1 file is checked by the rules it was written under: the evidence and
confidence caps read the scored level, not the partial one. A partial dimension that would be
carried but whose partial level is above what its evidence and confidence allow in version 2
(rules 3 and 6) is re-scored the same way, so the original file never has to be edited to
migrate. Version 1 dimension 11 becomes two `not_scored` dimensions whatever it was, N/A
included: applicability is decided for 12 and 13 apart. `blocks_next_step` stays on a
dimension mapped one to one and is dropped from 12 and 13, with the version 1 flag in the
reason. `na_criteria` belong to version 2; a version 1 file carries none.

What the migration does not rewrite: free text (`moves_fastest`, findings, roadmap, report) and
references from other files. A reference to version 1 dimension 11 is not given to 12 or 13
mechanically: keep it, mark it for review, and decide which of the two it concerns. An SRE file
that refers to observability by number is read against the observability file it is paired
with; write the id (`refers_to: observability/slos`) so the reference does not depend on the
version.

Profiles of different versions are not compared directly. Migrate the older one and re-score
the dimensions the table marks; until then, show them side by side, each with its version and
the dimensions whose criteria changed.
