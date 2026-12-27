# Assessment playbook

How an assessment is actually run. Each step names its output and the template behind it.

## Principles

1. **Diagnosis over outcome count.** A start/outcome pair per journey tells you *that* something
   broke, not *where*. Signals are defined per business function (sign-in authenticate, search
   request, booking hold, booking complete…), each with typed failures.
2. **Expected is not failure.** Many "errors" are the product working: wrong password, no
   availability, a business refusal. Classify every code: expected / failure / caller defect /
   ambiguous / unknown / none. Unknown counts as bad until classified.
3. **Evidence levels.** A signal is *present* only with evidence: seen in the browser, seen in the
   beacon / agent, or queried in the tenant. An inventory or a slide is not evidence.
4. **No threshold on a gap.** A metric that is not collected cannot be green.
5. **Facts carry a status and a date**, never deleted; every decision is a row in the decision
   register, and an architecture decision also gets an ADR cited from it (statuses and records:
   [records.md](records.md)). Changes of understanding go into a changelog ("what we thought,
   what turned out, what we had to redo").
6. **Build on the client's work.** Most clients already ran an investigation or have an internal
   tool. Position the assessment as building on it, or it is seen as a repeat. Boundary checklist: `templates/ai-ops-boundary.md`.

## Can the team explain a journey status?

Name the customer-facing service, then ask what a user can accomplish. For each
goal, record the start, observable outcome, ordered functions and measures for each
function. [Trace a grocery order](../example/worked-example.md#from-a-service-to-a-metric)
from the service down to one failing metric and back up to the service status.

During inventory, ask the dashboard owner to open a journey that changed status. Follow
the status down to a function, a metric and the query for the same time window. Check the
threshold decision, sample count and last update. Try a quiet window and a known failure.
Record what the dashboard actually showed, including any gaps in telemetry.

For the target model, agree which function decides each journey's outcome and which alerts
can change its status. Use the [dashboard rules](../templates/spec-set/dashboards.md) and
[prove the path on stage](../templates/golden-journey-proof.md) when in scope. A proposed
rule stays a design until demonstrated. A status by itself cannot confirm a finding.

## A red light must come with an address

For each critical business function, follow one failure from the customer-visible
symptom to the responding team. Use the [payment example](../example/worked-example.md#diagnose-a-payment-timeout)
to test whether a team can distinguish a business refusal, a dependency failure,
an ambiguous write and missing telemetry. Trace the same operation and time range.
Treat the dependency as a hypothesis until a trace or a status check supports it.

Record the signal, the SLI numerator and denominator, the evaluation window,
minimum volume and threshold. Identify who owns the business target, who can fix
the implementation and who acknowledges an incident. Test the route and the first
runbook step on stage. Keep unresolved decisions and untested handoffs in the report.

Review the full critical inventory with its owner before measuring
[diagnostic coverage](../tools/speclint.md#diagnostic-coverage). Keep unverified
functions in the denominator. A finished assessment may show zero coverage.
Use a separate readiness check before relying on any response path.

## Step by step

Weeks are the [calendar](getting-started.md#3-calendar)'s, full format. A finding seen in any
step is written then, in `findings/` in the `finding.md` format, status assumption; stage 4
takes it as an input.

| # | Week | Step | How | Output | Template |
|---|---|---|---|---|---|
| 1 | 1 | Read the client's documents and challenge them | Review their strategy against code and tenant before accepting it: keep / major challenges / smaller notes / recommendation | Review note | `templates/finding.md` |
| 2 | 1 | Intake | Questionnaire by owner (monitoring tool team, platform, SRE/NOC, product); ask for exports and screenshots, not opinions | Answers + exports | `templates/intake-questionnaire.md`, `templates/data-request.md` |
| 3 | 1 | Read the code | Code scan (`scan.md`, stage 1), then RUM coverage, error handling path, source maps, correlation headers, logging pattern, how business refusals are returned (HTTP 200 with errors?) | Code findings | `templates/finding.md`, [collect.md](../tools/collect.md) |
| 4 | 1–2 | Inventory the tenant and tools | Export apps, hosts, services, RUM apps, alerts, dashboards, alerting profiles, integrations; reconcile exports with each other | Inventory + findings | `templates/finding.md` |
| 5 | 1, 5 | Score maturity | 15 dimensions (14 and 15 optional), 5 levels, each score justified with evidence; name the actions that move the score fastest; provisional first, final on the findings' verdicts | Maturity table | `method/maturity-model.md` |
| 6 | 2 | Capture journeys | Real journeys as HAR captures (sanitized — a raw HAR is a credential dump), decomposed into business functions | Journey catalog | `templates/spec-set/observability-spec.yml` |
| 7 | 3 | Map signals | Function → signal → SLI → threshold → alert → owner → playbook; three evidence levels; verification backlog grouped by type of work | Signal matrix | `templates/spec-set/observability-spec.yml` |
| 8 | 3–4 | Diagnose | Per function: what is seen, what is missing, how errors travel, what is pooled | Findings with evidence | `templates/finding.md` |
| 9 | 4–5 | Prove one golden journey (full format, in scope) | Instrument one journey end to end on stage | Demo + evidence | `templates/golden-journey-proof.md` |
| 10 | — | Operating model | Blueprint and Implementation, not the assessment ([offerings.md](../offerings.md)) | — | `templates/spec-set/slo-alerts.md` |
| 11 | 6 | Report and roadmap | In the format the buyer asked for; decision request on the last page; roadmap from the stage-6 plan, in sequence with effort ranges, no dates until the executor is known | Report, roadmap; optionally a living book behind the client's sign-in (lessons, cases) | `templates/report.md`, `templates/roadmap.md` |
| 12 | 6 | Commitment baseline (if continuing) | Quantified deliverables and an explicit "not promised" list | Baseline | `templates/commitment-baseline.md` |
| 13 | 6 | Deliver | After the sponsor's written acceptance: rebuild both PDFs from the merged commit that carries it (`tools/assessment-pdf.sh`), build the hand-over with `tools/package.sh` (the two PDFs, the `deliver` files, SHA256SUMS; refused unless the state is ready for delivery or accepted and the summary passes G21), and remove earlier drafts from wherever the client reads the report | Delivery package | [report.md](report.md), "Final build" |

## Working rules for the team

- **One knowledge base per engagement** (00–09 structure: engagement, state, findings,
  decisions, risks, actions, deliverables, client input, technical, comms) with a status-carrying
  facts ledger. A Markdown table in the engagement repository is enough to start; see
  [getting-started.md](getting-started.md).
- **Every finding has a source and a "why it matters / what follows".**
- **Reviews in rounds.** Significant deliverables go through written review rounds with verdicts;
  the final round states what is approved and what is still evidence to collect. Round record
  and checklists: `templates/review.md`. The rounds a format sells ([offerings.md](../offerings.md)) are
  client-facing: in the full format round 1 on the draft report (findings, maturity), round 2
  on the final report and roadmap, in the [calendar](getting-started.md#3-calendar)'s weeks. A
  stage review — a reviewer's check of a handed-over stage, appended under its `reviews` in
  `engagement-state.yml` — is internal, optional, and inside the phase's days.
- **Client confidentiality.** Nothing from one client goes into another client's deliverable;
  reuse goes through this kit, sanitized.
