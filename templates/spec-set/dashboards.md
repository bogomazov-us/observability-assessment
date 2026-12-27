# Dashboards

*Spec-set skeleton for `dashboards.md`. Show a status word alongside each colour.
Open a tile to see the evidence behind it.*

## Service → User Journey → Function → Metric

Start with the customer-facing service. Give each journey a user goal, a start and
an observable end. List the functions in order, mark the critical one and link each
function to its measures below. Record the backend components separately for diagnosis.
See the [online grocery store](../../example/worked-example.md#from-a-service-to-a-metric).

| Service | User journey | Start | Success observed by customer | Ordered functions |
|---|---|---|---|---|
| [service] | [J1, verb and goal] | [action] | [verifiable outcome] | [J1.1 → J1.2] |

### Status rules

| Scope | Journey | Critical function | Required metrics | Alert and outcome sources | Owner and decision |
|---|---|---|---|---|---|
| [service, environment] | [J1] | [J1.1] | [success, latency] | [open alerts, unresolved outcomes] | [role, D-NN] |

Use one evaluation time and environment. Keep real and test traffic separate. Mark draft
thresholds as illustrative. Confirm them with the owner against representative traffic.
Keep the live status separate from the [SLO window and paging rules](slo-alerts.md).

1. **Metric.** Record the query, unit, traffic filter, window, minimum sample count, maximum
   data age and both limits. A missing input, stale reading, zero denominator or count below
   the floor gives **grey**. Show why. At the floor, evaluate the unrounded value.

   | Direction | Green | Amber | Red |
   |---|---|---|---|
   | Higher is better | at or above goal | from lower limit up to goal, excluding goal | below lower limit |
   | Lower is better | at or below goal | above goal through upper limit inclusive | above upper limit |

2. **Function.** Take the worst required metric. Keep all contributing reasons.
3. **Journey.** Start with the critical function. Include any open P1 (red), open P2
   (amber) or observed unresolved outcome (amber) anywhere on that journey. A missing
   alert feed is unknown, as distinct from a checked feed with no alerts. Show supporting
   functions in detail even when they do not change the journey status.
4. **Service.** Take the worst journey in the agreed scope. Label the scope explicitly.

At every step use **red, then amber, then grey, then green** in order of precedence.
Missing required inputs count as grey, including missing mappings or feeds. An empty
scope is grey. Keep a visible incomplete-data flag whenever a required input is grey,
even alongside red or amber. Green requires all required inputs to be known and healthy.
Preserve ties and link each reason to the source query or alert, observation time, owner
and decision. Show the value, limits and distance to the goal for each measured breach.
Never average colours or use a colour alone to page someone.

| Function and metric | Query and filter | Window and freshness | Count and floor | Value and unit | Direction and limits | Status and reason |
|---|---|---|---|---|---|---|
| [J1.1, metric] | [query, cohort] | [window, max age] | [seen, minimum] | [reading] | [direction, goal, red boundary] | [word, distance or missing input] |

## Journeys (everyone)

| Tile | Shows | Source |
|---|---|---|
| [J1 health] | Status, critical function, contributing alerts, data gaps, SLI per function, budget left | [SLI queries] |

## Function detail (engineers, on-call)

| Tile | Shows | Source |
|---|---|---|
| [J1.1 outcomes] | attempts by class (expected / failure / caller_defect / ambiguous / unknown / none) | [event query] |
| [J1.1 telemetry health] | volume vs floor, missing attributes | [query] |

### Trace one symptom to a responder

For each function show its signal, SLI (good / valid), window, thresholds and evidence
state. Link one example `failure_code` and its context to the suspected `dependency` and
a check that could confirm or rule it out. A rate alone cannot identify the cause.

| Function | Business owner | Technical owner | On-call owner | Route | Runbook |
|---|---|---|---|---|---|
| [J1.1] | [`business_owner`] | [`technical_owner`] | [`on_call_owner`] | [`route`] | [`runbook`, first check] |

Keep the [response record](slo-alerts.md#response-by-function-and-alert) for the driving
alert visible when someone opens another function. Show the affected step, responder,
route, runbook, acknowledgement deadline and escalation if overdue. Flag incomplete inputs
separately and identify who checks the feed.

## Daily health (operations)

[Baselines with control limits; last day's firings; open noise items.]
