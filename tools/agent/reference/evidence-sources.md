# Evidence sources per dimension

*Reference for the stages that gather evidence: 1, 3, 4 and 5 of both assessment types.
`prompt.sh` does not append it; each of those prompts names it in one line, and the agent reads
it before looking for a dimension's evidence.*

**This reference names likely evidence locations; it grants no access.** Search only the
locations the stage's "Inputs" list and the data-handling decision allow. A location the table
names that the stage does not list is not searched: ask the owner whether the evidence is there,
and the person for the access, before anything in it is read. Where this file and the stage
prompt or its rules seem to differ, the prompt and the rules decide.

Where the evidence of each maturity dimension usually lives, by class of place. Tool names are
examples of a class, not requirements. *What* counts as evidence for a level is in the maturity
model: [observability](../../../method/maturity-model.md#scoring-rules),
[SRE](../../../sre/maturity-model.md#evidence-per-dimension); this file says only where to look
first.

## Places

| Place | Holds |
|---|---|
| Repository | Application code, infrastructure as code, pipeline definitions, alert and dashboard definitions kept as code, instrumentation configuration |
| Telemetry backend | Metrics, logs, traces, real-user and synthetic results, SLO objects, ingest and usage statistics (a metrics store, a log platform, an APM product) |
| Alerting and on-call tool | Alert rules as deployed, notification routes, escalation policies, rotations, paging history |
| Tracker | Incidents, defects, postmortem action items, change and problem tickets, with their dates and states (an issue tracker, an ITSM tool, an incident-management tool) |
| Wiki and documents | Runbooks, postmortems, policies, readiness checklists, architecture notes, contracts |
| CI/CD system | Pipeline runs, deploys, failures, rollbacks, release gates |
| Cloud and provider consoles | Resource configuration, quotas, backup jobs, billing and cost exports |
| People | What only someone can say: owners, decisions, intent, where a record is kept |

## When the evidence is not where it usually lives

1. **Look first where the table says, among the locations the stage allows.** Record each
   search (place, query or path, window) whether it found anything or not.
2. **Not found there is not shown absent.** Write no claim wider than the places searched
   ([claims](../rules/claims.md)). Defect and incident history in particular lives in the
   tracker, not in the repository: an empty `git log` search says nothing about incidents.
3. **Missing in one place does not undo sufficient evidence from another.** Instrumentation a
   platform injects leaves nothing in the repository, yet the telemetry backend may show it in
   full: score from what the allowed evidence establishes. A criterion or dimension is left
   `not_scored` only where the evidence available is not enough to establish its level; that
   is *not established*, not level 1 and not *shown absent*. N/A follows the maturity model's
   N/A rules, not this file.
4. **Ask the owner where it is** when the usual place is empty, not among the locations the
   stage allows, or the client keeps the evidence elsewhere, and what the allowed locations
   show does not settle the question: an owner question
   ([owner questions](../rules/owner-questions.md)) that names the dimension, the places already
   searched and what record would show it. Only what depends on the answer waits.
5. **The answer decides the next search.** A place it names is searched only once the stage's
   inputs or the person grant access to it, like any new access. An owner's answer, recorded in
   the decision register, that no such record exists is what a claim of absence then cites,
   with the searches: *shown absent*, as far as the owner can say.

## Observability dimensions

| # | Dimension (`id`) | Usually lives in | Ask the owner when |
|---|---|---|---|
| 1 | Business-function model (`business_functions`) | Wiki and documents (journey and function lists, owners); repository (routes, story or release templates) | No list exists in writing, or owners are named only in people's heads |
| 2 | Telemetry coverage (`telemetry_coverage`) | Repository (instrumentation, agents, sampling); telemetry backend (services and spans seen) | A component is instrumented outside the repository, by a platform team or a vendor agent |
| 3 | Telemetry pipeline and signal quality (`pipeline_signal_quality`) | Repository (collector and shipper configuration); telemetry backend (ingest, drop and lag metrics) | The pipeline is run by another team or a provider whose metrics are not in the access granted |
| 4 | Error semantics (`error_semantics`) | Repository (error handlers, status mapping); telemetry backend (error attributes as emitted) | A taxonomy is kept in documents, or defined by a team outside the scope |
| 5 | Correlation (`correlation`) | Repository (context propagation, ID headers); telemetry backend (linked traces and logs) | Front-end, mobile or third-party hops are owned elsewhere |
| 6 | Business outcome data (`business_outcomes`) | Telemetry backend (outcome events); analytics or product databases through an export | Outcomes are reconstructed by an analytics or finance team the access does not reach |
| 7 | SLOs (`slos`) | Telemetry backend (SLO objects, burn alerts); wiki and documents (targets, error-budget policy, contracts) | Targets exist only in contracts or meetings; a policy is not written down |
| 8 | Alert quality (`alert_quality`) | Alerting and on-call tool (rules as deployed, routes, paging history); repository (rules as code); wiki (runbooks) | Alerts route through a tool outside the access granted; the actionable share is tracked elsewhere |
| 9 | Incident response (`incident_response`) | Tracker (incidents with their timestamps, severities, action items); wiki and documents (postmortems); alerting and on-call tool (rotations) | Incidents are handled in chat or by a provider and not recorded in a tracker; the tracker is not in the access granted |
| 10 | Outside-in checks (`outside_in`) | Telemetry backend (synthetic and real-user results); repository (check definitions) | Checks run from a separate vendor account, or a mobile crash tool another team holds |
| 11 | Release observability (`release_observability`) | CI/CD system (deploys, gates); telemetry backend (deploy markers, comparisons); tracker (defects found after a release) | Releases are done by hand or by another team; defects are tracked in another project |
| 12 | Telemetry data governance and protection (`data_governance`) | Telemetry backend (retention, access, redaction settings); repository (scrubbing configuration); wiki and documents (policies) | Policies sit with a security or privacy function; access logs need an administrator |
| 13 | Telemetry cost (`telemetry_cost`) | Cloud and provider consoles (billing and usage exports); telemetry backend (volume statistics) | Billing belongs to finance or procurement; the contract price is not visible in the tool |
| 14 | Operational analytics (`operational_analytics`) | Telemetry backend (anomaly and correlation features in use); tracker (investigations that used them) | Assisted tools are run by a separate team; intent to use them is a decision, not a record |
| 15 | AI and LLM system observability (`ai_llm_systems`) | Repository (model calls, prompt templates, retrieval and tool code); telemetry backend (AI operation spans, evaluation results) | Prompts, evaluation sets or the provider account are kept by another team or the provider |

## SRE dimensions

| # | Dimension | Usually lives in | Ask the owner when |
|---|---|---|---|
| 1 | Service catalogue and criticality | Repository (infrastructure as code, deploy targets); a service registry or CMDB export | Tiers and owners are agreed in meetings and not recorded |
| 2 | SLOs and error budgets | Telemetry backend (SLO objects, reports); wiki and documents (error-budget policy) | Targets exist only in contracts; the policy is not written down |
| 3 | Monitoring and alerting (light) | Alerting and on-call tool (rules, routes, paging history); repository (rules as code); wiki (runbooks) | Alerts route through a tool outside the access granted |
| 4 | Incidents and learning | Tracker (incidents with severity and timestamps, action items with dates and states); wiki and documents (postmortems) | Incidents are handled in chat or by a provider; data-correctness defects are tracked in another project than outages |
| 5 | On-call health | Alerting and on-call tool (pages per shift, rotation schedule) | Pages go to personal phones or a second tool; load is known only from people |
| 6 | Change safety | CI/CD system (deploys, failures, rollbacks); repository (rollout configuration); tracker (incidents linked to changes) | Releases are manual or run by another team; change records are kept in a change-management tool |
| 7 | Resilience architecture and testing | Repository (infrastructure as code, timeouts, retries, circuit breakers); wiki and documents (game-day and fault-injection records) | Exercises were run but recorded nowhere the access reaches |
| 8 | Capacity and performance | Telemetry backend (utilisation, scaling); cloud and provider consoles (autoscaling, quotas); wiki and documents (load-test reports) | Load tests are run by a separate team or vendor |
| 9 | Backup and disaster recovery | Cloud and provider consoles (backup jobs and history); tracker or wiki (restore tests, DR plan) | Backups are run by a provider or a platform team; restore tests are recorded elsewhere |
| 10 | Operations model: readiness, ownership, toil | Wiki and documents (readiness checklist, completed reviews); tracker (repeated manual tasks, launch tickets) | Toil is not recorded anywhere; responsibilities are agreed orally |
