# Traceability to Google SRE, DORA and other frameworks

**What is here:** each dimension of both maturity models traced to the closest chapter of Google's
two SRE books and to the DORA metric it touches, with a label for how the kit relates to it; then
the observability model traced to OpenTelemetry, the CNCF whitepaper, Web Vitals, FinOps and
Well-Architected; dimension 15 and its page traced to the OpenTelemetry generative AI
conventions, the NIST AI RMF and the OWASP Top 10 for LLM Applications; what the kit adds of its own, and what the books cover that the kit does not. **Read it when:**
a client asks how the kit relates to Google SRE or DORA, or you want the source practice behind a
dimension.

The trace orients a reader; it does not change a score. Scores follow the scoring rules of each
model ([observability](maturity-model.md#scoring-rules), [SRE](../sre/maturity-model.md#scoring-rules)).
The SRE model's own mapping to DORA and the AWS Well-Architected Framework is in
[sre/maturity-model.md](../sre/maturity-model.md#mapping-to-external-frameworks).

## Sources and labels

- **Book**: *Site Reliability Engineering* (Google, 2016),
  [table of contents](https://sre.google/sre-book/table-of-contents/).
  **Workbook**: *The Site Reliability Workbook* (Google, 2018),
  [table of contents](https://sre.google/workbook/table-of-contents/).
  Chapter numbers and titles were checked against those tables on 2026-11-25. Chapters are
  cited by title; nothing is quoted.
- **DORA**: the five delivery metrics in the
  [DORA metrics guide](https://dora.dev/guides/dora-metrics/): deployment frequency, change
  lead time, change fail rate, failed deployment recovery time, deployment rework rate. That
  guide is the definition this page uses. "None" where no DORA metric applies. A metric named
  in a row is only the part of the dimension that metric measures; the row says what it does
  not measure. Failed deployment recovery time is the recovery from a deployment that failed,
  not from every incident. Change fail rate is a ratio of deployments, not a comparison of
  signals before and after a release.
- **Label**, one per row. The "How the kit relates" cell agrees with the label: a cell that
  names a criterion the books do not set is not *matches*.
  - *matches*: the dimension asks for the same practice the books describe. The
    cell may say where the books go further. It does not add a criterion.
  - *extends*: the same practice, with a stricter criterion or an evidence rule the
    books do not set.
  - *adds*: the kit asks for something the books do not treat as a practice of
    its own.

## SRE model, 10 dimensions

| # | Dimension | Closest in Google SRE | DORA | Label | How the kit relates |
|---|---|---|---|---|---|
| 1 | Service catalogue and criticality | Book ch. 32 *The Evolving SRE Engagement Model* (production readiness review); Book ch. 27 *Reliable Product Launches at Scale*; Workbook ch. 18 *SRE Engagement Model* | None | *extends* | Same idea: criticality decides paging and review depth. The kit makes the catalogue a scored object, checked against deploys or infrastructure, and asks for a recorded decision when a tier-1 service rests on an untiered dependency |
| 2 | SLOs and error budgets | Book ch. 3 *Embracing Risk*; Book ch. 4 *Service Level Objectives*; Workbook ch. 2 *Implementing SLOs*; Workbook appendix B *Example Error Budget Policy* | None (DORA reads reliability as operational performance, outside its five delivery metrics) | *matches* | The same practice: SLOs, budgets, and a policy agreed by product and engineering that changes decisions. The books go deeper on choosing SLIs and revising targets. In the combined format this dimension still scores the policy and the decisions; the measured SLO is observability dimension 7, SLOs (model version 2; 6 in version 1) ([overlaps](../sre/maturity-model.md#overlaps-in-the-combined-format)) |
| 3 | Monitoring and alerting (light) | Book ch. 6 *Monitoring Distributed Systems* (symptoms over causes, the golden signals); Book ch. 10 *Practical Alerting*; Workbook ch. 4 *Monitoring*; Workbook ch. 5 *Alerting on SLOs* (multiwindow, multi-burn-rate alerts) | None | *extends* | Symptom alerts and burn-rate alerts follow the books. The kit extends them with a measured actionable share, held to a target the client sets. In the combined format the depth is observability dimension 8, alert quality (model version 2; 7 in version 1), and this dimension is not scored |
| 4 | Incidents and learning | Book ch. 14 *Managing Incidents*; Book ch. 15 *Postmortem Culture: Learning from Failure*; Book ch. 16 *Tracking Outages*; Workbook ch. 9 *Incident Response*; Workbook ch. 10 *Postmortem Culture: Learning from Failure* | Failed deployment recovery time (a deployment that failed and needs immediate intervention; incidents of any other cause are outside this metric) | *extends* | Roles, severity levels and blameless reviews match. The kit measures detection and recovery per severity for incidents of every cause; only the deployment-caused ones are the DORA metric. It also measures closure and recurrence of action items, and treats data-correctness defects apart from outages, with their own detection time. The books carry more of the culture: shared postmortems, practice drills |
| 5 | On-call health | Book ch. 11 *Being On-Call*; Book ch. 29 *Dealing with Interrupts*; Workbook ch. 8 *On-Call* | None (DORA capability: well-being) | *matches* | The kit's default of at most two incidents per 12-hour shift comes from the books, as do backup and handover. Level 5 scores that rotation size follows the measured load. The books also bound the share of time on call and compensation; the kit does not score those |
| 6 | Change safety | Book ch. 8 *Release Engineering*; Workbook ch. 16 *Canarying Releases* | Deployment frequency, change lead time, change fail rate, failed deployment recovery time (the four keys, level 4); deployment rework rate recorded when the data allows, and it does not gate the level | *extends* | Progressive delivery with an automatic halt matches canarying. The kit gates level 4 on the four DORA keys, which the books do not use; rework rate is recorded and is not part of that gate. It does not check hermetic, reproducible builds, which the release engineering chapter stresses |
| 7 | Resilience architecture and testing | Book ch. 17 *Testing for Reliability*; Book ch. 21 *Handling Overload*; Book ch. 22 *Addressing Cascading Failures*; Workbook ch. 11 *Managing Load*; Workbook ch. 17 *Identifying and Recovering from Overload* | None | *matches* | Timeouts, retries with backoff, degradation, load shedding and game days match. The books go further on retry budgets, deadline propagation and request criticality; the kit checks that a mechanism exists, not its settings |
| 8 | Capacity and performance | Book ch. 1 *Introduction* (demand forecasting and capacity planning as an SRE duty); Book ch. 18 *Software Engineering in SRE* (intent-based capacity planning); Workbook ch. 11 *Managing Load* | None | *matches* | Forecasts and load tests match. The kit does not ask for redundancy headroom such as N+2, or for efficiency and resource cost |
| 9 | Backup and disaster recovery | Book ch. 26 *Data Integrity: What You Read Is What You Wrote* | None | *extends* | Both say a restore, not a backup, is the proof. The kit is more specific: a restore counts only from the backups the RPO relies on, and RTO and RPO are set per tier-1 service |
| 10 | Operations model: readiness, ownership, toil | Book ch. 5 *Eliminating Toil*; Book ch. 30 *Embedding an SRE to Recover from Operational Overload*; Book ch. 32 *The Evolving SRE Engagement Model*; Workbook ch. 6 *Eliminating Toil*; Workbook ch. 18 *SRE Engagement Model* | None | *matches* | Readiness review, the 50% toil cap and support tied to meeting SLOs with handback come from the books. The kit holds them in one dimension; the books build a whole organisational model around them (see below) |

## Observability model, 15 dimensions (model version 2)

| # | Dimension | Closest in Google SRE | DORA | Label | How the kit relates |
|---|---|---|---|---|---|
| 1 | Business-function model | Workbook ch. 2 *Implementing SLOs* (user journeys as the basis of SLIs); Workbook ch. 3 *SLO Engineering Case Studies* | None | *extends* | The books start SLIs from user journeys. The kit decomposes each journey into business functions with owners, and at level 5 keeps the model with the code |
| 2 | Telemetry coverage | Book ch. 6 *Monitoring Distributed Systems*; Workbook ch. 4 *Monitoring* | None | *extends* | The books describe what to monitor. The kit measures coverage, the share of tier-1 calls linked end to end with the denominator stated, and makes it a release gate at level 5. Profiling at level 4 is the kit's: the capability to trace hot spots to code, where it applies |
| 3 | Telemetry pipeline and signal quality | Book ch. 6 *Monitoring Distributed Systems* (keeping monitoring simple and reliable) | None | *adds* | The books do not treat the telemetry pipeline as a practice of its own. Loss, delivery lag, schema conformance and cardinality limits are kit criteria; see the frameworks below for the OpenTelemetry Collector's own measures |
| 4 | Error semantics | Workbook ch. 2 *Implementing SLOs* (which events are valid and which are good) | None | *adds* | The books touch it only through what an SLI counts. The kit asks for a full taxonomy: expected, failure, caller defect, ambiguous, unknown, with refusals inside HTTP 200 recognised |
| 5 | Correlation | Book ch. 12 *Effective Troubleshooting* (tracing in diagnosis) | None | *extends* | The books use tracing as a troubleshooting aid. The kit scores the linkage from the entry point to service to downstream, real-user events included where they apply, and at level 5 its routine use, sampled in post-incident reviews |
| 6 | Business outcome data | Workbook ch. 2 *Implementing SLOs* (SLIs from logs and processing data) | None | *adds* | Outcome, error class and ids per attempt, used in SLIs, is a kit criterion with no chapter of its own in the books |
| 7 | SLOs | Book ch. 4 *Service Level Objectives*; Workbook ch. 2 *Implementing SLOs*; Workbook appendix A *Example SLO Document* | None | *matches* | SLOs on tier-1 functions, valid and good defined per SLI, budgets tracked: as the books describe. In the combined format the measured SLO is scored here, and SRE dimension 2 still scores the error-budget policy and the record that it changed a decision ([overlaps](../sre/maturity-model.md#overlaps-in-the-combined-format)) |
| 8 | Alert quality | Book ch. 6 *Monitoring Distributed Systems* (every page actionable); Book ch. 10 *Practical Alerting*; Workbook ch. 5 *Alerting on SLOs* | None | *extends* | The books ask that every page be actionable. The kit measures the actionable share against an agreed target and requires an owner, a sample rule and a runbook per alert. Workbook ch. 5 recommends multiwindow, multi-burn-rate alerts; the kit accepts them or an evidenced equivalent at level 4 |
| 9 | Incident response | Book ch. 14 *Managing Incidents*; Workbook ch. 9 *Incident Response* | Failed deployment recovery time, and only for a deployment that failed. Other incidents this dimension measures are outside the metric. In the combined format the measures sit in SRE dimension 4 | *matches* | Roles, severity levels and post-incident reviews match the books. Recovery time here is for incidents generally, not the DORA metric, except where the incident was caused by a deployment. In the combined format the dimension is not scored; SRE dimension 4 holds it |
| 10 | Outside-in checks | Book ch. 6 *Monitoring Distributed Systems* (black-box monitoring); Workbook ch. 4 *Monitoring* (probers) | None | *extends* | Black-box probing is the books' practice. The kit extends it: a check per tier-1 entry point and journey from locations representative of users, real-user experience per channel (Core Web Vitals on the web; crashes, hangs and start-up on mobile), and results tied to SLOs at level 5 |
| 11 | Release observability | Book ch. 8 *Release Engineering*; Workbook ch. 16 *Canarying Releases* (canary evaluation) | None as a measurement. A before-and-after signal comparison can inform a change-fail reading; the rate itself (deployments that need immediate intervention, over deployments) is SRE dimension 6 | *extends* | Canary evaluation compares signals before and after. The kit asks that every release prove its own signals against the spec, and gates the release at level 5. That comparison does not measure change fail rate |
| 12 | Telemetry data governance and protection | None | None | *adds* | Retention, sensitive data in telemetry and access to it have no chapter in the books. See the security pillars below |
| 13 | Telemetry cost | Book ch. 6 *Monitoring Distributed Systems* (keeping monitoring simple and affordable) | None | *adds* | A stated cost boundary, allocation per signal, a budget and cost-to-value decisions have no chapter in the books. See FinOps below |
| 14 | Operational analytics | Book ch. 6 *Monitoring Distributed Systems* (prefers simple, predictable rules); Book ch. 7 *The Evolution of Automation at Google* | None | *adds* | The books are wary of learned thresholds. The kit keeps the dimension optional and allows assisted remediation only on proven alert quality |
| 15 | AI and LLM system observability | None | None | *adds* | The books predate functions served by language models. Recording model, retrieval and tool calls, measuring answer quality with a checked evaluator, and evaluating prompt and model changes are the kit's; optional. See the frameworks below |

## Observability model and other frameworks

Names and pages checked on 2026-12-04. A framework that supports a capability does not set the
level the kit gives it: placing a criterion at a level is the kit's own decision. The labels are
those above, read against the framework instead of the books.

- **OpenTelemetry**: [signals](https://opentelemetry.io/docs/concepts/signals/) (traces, metrics,
  logs, baggage; profiles still in development),
  [context propagation](https://opentelemetry.io/docs/concepts/context-propagation/),
  [semantic conventions](https://opentelemetry.io/docs/specs/semconv/) and their
  [recording errors](https://opentelemetry.io/docs/specs/semconv/general/recording-errors/) page
  (status: development), and the Collector's
  [internal telemetry](https://opentelemetry.io/docs/collector/internal-telemetry/) (accepted,
  refused, send-failed and enqueue-failed items; exporter queue size and capacity).
- **CNCF**: the TAG Observability [Observability Whitepaper](https://github.com/cncf/tag-observability/blob/main/whitepaper.md)
  (v1.0, October 2023; the repository is archived). Cited for its sections on signals and on
  correlating them; no level of the kit rests on it.
- **Web Vitals**: [web.dev](https://web.dev/articles/vitals): LCP, INP and CLS, read at the 75th
  percentile.
- **FinOps Framework** ([framework](https://www.finops.org/framework/)): the domains Understand
  Usage & Cost (allocation) and Quantify Business Value (forecasting, budgeting, unit economics).
- **Well-Architected**: the pillars of the
  [Azure framework](https://learn.microsoft.com/en-us/azure/well-architected/pillars) (reliability,
  security, cost optimization, operational excellence, performance efficiency) and the AWS
  Well-Architected Framework, whose pillars carry the same concerns. Pillar level only; best
  practice ids are mapped for the SRE model, not here.

| # | Dimension | Framework | Label |
|---|---|---|---|
| 1 | Business-function model | Well-Architected, operational excellence | *extends* |
| 2 | Telemetry coverage | OpenTelemetry signals; CNCF whitepaper, signals | *extends*: coverage is measured against a stated denominator |
| 3 | Telemetry pipeline and signal quality | OpenTelemetry Collector internal telemetry; semantic conventions | *extends*: the Collector exposes the measures; objectives for loss, lag and schema conformance are the kit's |
| 4 | Error semantics | OpenTelemetry, recording errors | *extends*: the kit's taxonomy goes past error status (ambiguous outcomes, refusals inside HTTP 200) |
| 5 | Correlation | OpenTelemetry context propagation; CNCF whitepaper, correlating signals | *matches* |
| 6 | Business outcome data | Well-Architected, operational excellence | *adds* |
| 7 | SLOs | Well-Architected, reliability | *matches* |
| 8 | Alert quality | Google SRE Workbook ch. 5 (above) | *extends* |
| 9 | Incident response | Well-Architected, operational excellence | *matches* |
| 10 | Outside-in checks | Web Vitals | *extends*: the vitals are one channel's measure; the kit scores every in-scope channel |
| 11 | Release observability | DORA (above); Well-Architected, operational excellence | *extends* |
| 12 | Telemetry data governance and protection | Well-Architected, security | *extends*: the pillars protect data in general; the kit scores telemetry as a path for it |
| 13 | Telemetry cost | FinOps Framework; Well-Architected, cost optimization | *extends*: applied to telemetry spend, with coverage and quality objectives kept |
| 14 | Operational analytics | Well-Architected, operational excellence | *adds* |
| 15 | AI and LLM system observability | OpenTelemetry generative AI conventions; NIST AI RMF (below) | *extends* (below) |

## AI and LLM systems (dimension 15)

Dimension 15 and [llm-observability.md](llm-observability.md), its guide and the reading of the
other dimensions for functions served by a language model, a retrieval pipeline or an agent.
Pages checked on 2026-12-04:

- **OpenTelemetry semantic conventions for generative AI.** The
  [pages on opentelemetry.io](https://opentelemetry.io/docs/specs/semconv/gen-ai/) now say the
  conventions have moved to the
  [semantic-conventions-genai repository](https://github.com/open-telemetry/semantic-conventions-genai),
  whose first release,
  [v0.1.0](https://github.com/open-telemetry/semantic-conventions-genai/releases/tag/v0.1.0), is
  dated 2026-11-21; read at that tag and on the main branch. The pages cited have document status
  *Development*, as do the `gen_ai` attributes they define (general attributes they reuse, such
  as the error type, are stable): spans for inference, embeddings, retrieval, tool execution and
  agent invocation; metrics for operation duration, token usage, and on the model server time to
  first token and time per output token; capture of messages and instructions opt-in. Attribute and metric names have
  changed between versions; the kit names capabilities, not attributes.
- **NIST AI Risk Management Framework** (AI RMF 1.0, NIST AI 100-1, January 2023;
  [framework page](https://www.nist.gov/itl/ai-risk-management-framework), which says a
  revision is under way). Subcategories read in the AI RMF Core, Table 3 of the
  [publication](https://nvlpubs.nist.gov/nistpubs/ai/NIST.AI.100-1.pdf). The measure function:
  MEASURE 2.1 (test sets, metrics and tools used in evaluation documented), 2.4 (functionality
  and behaviour monitored in production), 2.10 (privacy risk examined), 2.13 (effectiveness of
  the evaluation metrics and processes evaluated), 3.1 (risks tracked over time from
  performance in deployed contexts), 3.3 (feedback processes for end users) and 4.2
  (measurement results in deployment informed by domain experts, to validate that the system
  performs as intended). They support the kit's evaluator rule; none of them sets its
  acceptance criterion, which is agreed with the client. Its Generative
  AI Profile (NIST AI 600-1, July 2024) is named on the same page and not mapped here.
- **OWASP Top 10 for LLM Applications**, 2026 edition, dated 3 August 2026 on its
  [publication page](https://genai.owasp.org/resource/owasp-genai-llm-top-10-2026/) (the
  project's repository README, where the list itself was read, gives 4 August). The item ids changed between the 2025 and
  2026 editions, so items are cited by name; their pages were read in the canonical source of
  that repository. No item is about logging or monitoring as such. Misinformation recommends
  recording claims, evidence and outcomes; Unbounded Consumption recommends monitoring resource
  use and agent-tool interactions; Sensitive Information Disclosure is the risk that captured
  content must not add to.

| # | Dimension | Framework | Label |
|---|---|---|---|
| 15 | AI and LLM system observability | OpenTelemetry generative AI spans, metrics and agent spans; NIST AI RMF MEASURE 2.1, 2.4, 2.13, 3.1, 3.3, 4.2; OWASP Misinformation | *extends*: the conventions name the calls and NIST asks for monitoring in production and feedback; the levels, the evaluator checked against human review and the evaluation of every prompt, model and index change are the kit's |
| 2 | Telemetry coverage | OpenTelemetry generative AI spans and metrics; NIST AI RMF MEASURE 2.4 | *extends*: coverage measured against a stated denominator of steps per request |
| 3 | Telemetry pipeline and signal quality | OpenTelemetry generative AI conventions (status *Development*) | *adds*: the conventions define names; checking required attributes and a pinned convention version is the kit's |
| 4 | Error semantics | OpenTelemetry generative AI spans (error type, finish reasons) | *extends*: refusals, filter blocks and truncation classified as outcomes, not only recorded |
| 5 | Correlation | OpenTelemetry generative AI agent and tool spans | *matches* |
| 6 | Business outcome data | NIST AI RMF MEASURE 3.3 | *extends*: feedback and evaluation scores as fields of the outcome per attempt |
| 7 | SLOs | NIST AI RMF MEASURE 3.1 | *adds*: a quality SLI with a stated sample, evaluator and window |
| 8 | Alert quality | OWASP Unbounded Consumption | *extends*: runaway token use alerted per function, with an owner |
| 12 | Telemetry data governance and protection | OpenTelemetry generative AI content capture (opt-in); NIST AI RMF MEASURE 2.10; OWASP Sensitive Information Disclosure | *extends*: captured prompts, responses and retrieved documents treated as a telemetry path for sensitive data, shown by a planted-data test |
| 13 | Telemetry cost | OWASP Unbounded Consumption | *adds*: evaluation runs and stored content inside the telemetry cost boundary; token spend of the function itself kept outside it |

## What the kit adds of its own

| Item | Where | Relation to Google SRE | DORA | Label |
|---|---|---|---|---|
| Evidence per score and a confidence per score; interviews and documents alone cap a score at level 2 | [maturity-model.md](maturity-model.md#scoring-rules), rules 3 and 6; [claims rules](../tools/agent/rules/claims.md) | The books are evidence-minded in postmortems but set no rule for what proves a capability | None | *adds* |
| Not scored is not level 1 | [maturity-model.md](maturity-model.md#scoring-rules), rule 4 | No counterpart | None | *adds* |
| DORA keys as a level criterion | [sre/maturity-model.md](../sre/maturity-model.md), dimension 6, level 4 | The books predate the DORA metrics; Workbook ch. 1 *How SRE Relates to DevOps* is the nearest bridge | The four keys gate SRE dimension 6 level 4 only. Deployment rework rate is recorded when the data allows and does not gate the level. Observability dimension 11 does not measure the keys | *adds* |
| Data-correctness defects as their own incident class, with a detection time | [sre/maturity-model.md](../sre/maturity-model.md), dimension 4 | Book ch. 26 *Data Integrity* covers the defects, not their measurement as incidents | None | *extends* |
| A profile with no overall average | [maturity-model.md](maturity-model.md#scoring-rules), rule 7 | The books do not score maturity | None | *adds* |
| Linkage to the AWS Well-Architected Framework | [sre/maturity-model.md](../sre/maturity-model.md#mapping-to-external-frameworks) | Outside the books | None | *adds* |
| Default thresholds the client confirms or replaces, recorded as decisions | [sre/maturity-model.md](../sre/maturity-model.md), default thresholds | The books give the defaults as Google's own practice | None | *extends* |

## What Google SRE covers that the kit does not

Areas the books treat as practice and the kit does not score, or scores only in passing. They are
recorded here so a reader does not assume them covered; adding any of them is a backlog decision.

1. **SRE team topology and lifecycle**: how an SRE team forms, engages and hands back. Workbook
   ch. 18 *SRE Engagement Model*, ch. 20 *SRE Team Lifecycles*, ch. 21 *Organizational Change
   Management in SRE*; Book ch. 30 and ch. 32. The kit holds only readiness, ownership and toil
   (SRE dimension 10).
2. **Simplicity** as a reliability principle: removing code and features, small interfaces.
   Book ch. 9 *Simplicity*; Workbook ch. 7 *Simplicity*.
3. **Culture, training and psychological safety**: onboarding to on-call, practice drills,
   shared postmortems, stress on call. Book ch. 11 *Being On-Call*, ch. 15 *Postmortem
   Culture*, ch. 28 *Accelerating SREs to On-Call and Beyond*; Workbook ch. 8 and ch. 10.
4. **Load balancing** at the front end and in the data centre. Book ch. 19 *Load Balancing at
   the Frontend*, ch. 20 *Load Balancing in the Datacenter*. Touched only through SRE
   dimension 7.
5. **The cost of reliability**: every further nine has a price, and 100% is the wrong target.
   Book ch. 3 *Embracing Risk*. The kit asks for SLOs and budgets, not for the cost of a target.
6. **Narrower practices** the kit leaves out: emergency response (Book ch. 13), interrupts
   (Book ch. 29), automation (Book ch. 7), data processing pipelines (Book ch. 25, Workbook
   ch. 13), configuration design (Workbook ch. 14 and ch. 15), large system design (Workbook
   ch. 12), and on-call limits beyond incidents per shift: the share of time on call, and
   compensation (Book ch. 11 *Being On-Call*). Rotation size is not in this list. SRE
   dimension 5 level 5 scores that it follows the measured load.
