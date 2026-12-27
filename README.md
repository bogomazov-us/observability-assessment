# Observability Assessment Kit

| Author | Version | Licence |
|---|---|---|
| Ivan Bogomazov · [bogomazov.us](https://bogomazov.us) | 0.28.0 | [CC BY 4.0](./LICENSE) · code [Apache 2.0](./LICENSE-CODE) |

An open kit for finding out what your monitoring and your reliability practice actually do, and
what to fix first.

![Six stages at fictional Larkfield Grocer, from a dashboard counting page views to a plan to test the order success rate](./.github/readme/walkthrough.gif)

In the [worked example](./example/worked-example.md), checkout shows 99.6% success.
A cached confirmation page counts as a sale. How many orders actually went through?

Two assessment types, observability and SRE, on one method:

- **Observability assessment.** Does each business function (sign-in, search, checkout) tell you
  when it fails for a customer, and who is told? 15 dimensions, two of them optional
  (operational analytics, and AI and LLM systems).
- **SRE assessment.** Do your services stay reliable, and how do they recover when they do not?
  SLOs and error budgets, incidents, on-call, change safety, resilience, capacity, backup and
  recovery. 10 dimensions.

Each runs in 2 to 3 weeks (focused) or 6 weeks (full), alone or combined. AI agents can do the
reading on read-only access; a person confirms every stage. The agent route is experimental: on
the one engagement measured so far, the share of drafted findings accepted without a change of
substance was below the kit's 70 % target. Until the targets hold on two engagements, people
write the findings and the agent's drafts are compared against them
([method and results](./method/agent-harness.md#measuring-the-harness)). The method itself needs
no AI.

**[Download the kit as one PDF](https://github.com/bogomazov-us/observability-assessment/releases/latest/download/observability-assessment-kit.pdf)**
· [what changed](./CHANGELOG.md)

## Who it is for

| You are | Start with | You get |
|---|---|---|
| An engineering leader who wants to know where the next outage hides | [Worked example](./example/worked-example.md), then [offerings](./offerings.md) | What an assessment finds, what it costs your people, what you hold at the end |
| A lead or consultant who runs assessments | [Getting started](./method/getting-started.md), then the [playbook](./method/playbook.md) | The method week by week, templates from intake to acceptance, review checklists |
| An SRE or platform team checking itself | [SRE assessment](./sre/README.md) and its [maturity model](./sre/maturity-model.md) | A profile per dimension with the evidence each level needs |
| Someone running it with an AI agent | [Agent setup](./tools/agent/setup.md) | Prompts for six stages, and scripts that check the recorded human confirmations |

## From service to metric

**Every red light must come with an address.**

Service → User journey → Business function → Signal → SLI → Threshold → Owner → Runbook

A shopper wants to buy groceries, reschedule delivery or cancel an order. Each goal
defines a journey. Search, basket and payment are steps in the purchase journey.
Each step has its own measurements and thresholds.

![Online grocery store and Buy groceries are amber because Place order succeeds on 196 of 200 calls. Reschedule delivery and Cancel order are green.](./.github/readme/journey.png)

In this [fictional store](./example/worked-example.md#from-a-service-to-a-metric), the order
confirmation rate is 98% against a 99% goal. The other journeys stay green. The store
is amber because placing the order is critical to completing a purchase.

**[Download the interactive store diagram](./example/journey-health.html)**. On GitHub,
choose **Download raw file** and open the saved HTML in a browser. It works offline.
Select **P1 and missing data**, then inspect the payment signal, the response owner and
the first runbook check. The payment alert stays visible when you inspect the order step.

[Diagnostic coverage](./tools/speclint.md#diagnostic-coverage) counts the critical functions
with a verified response path. Try it on the [checkout assessment](./example/worked-example.md#diagnose-a-payment-timeout).

```sh
python3 tools/speclint.py --diagnostics example/worked-example.spec.yml
```

The example reports **0/3**. It documents the gaps. None of the three signals has the
evidence needed to rely on it during an incident.

Use the [dashboard template](./templates/spec-set/dashboards.md) to define thresholds
and see how missing data and open alerts affect each status. Check the result with the
[journey acceptance scenarios](./templates/golden-journey-proof.md#journey-status-checks).

## What a finding looks like

From the kit's fictional example, an online grocer:

> **Payment timeouts are reported to the customer and to monitoring as card declines.**
> When the payment provider is slow, checkout retries twice and then returns "declined". In the
> week read, 4 % of declines were really timeouts, 9 % on the Monday. Customers are told their
> card was declined while money may be held, and the dashboard stays green.
> *Evidence:* the code path and a span query, re-run a week later. *Next:* ask the provider for
> the status after a timeout and alert on failed and unknown attempts. *Owner:* checkout tech lead.

Every finding has a source, a date, a severity, an owner and a test that closes it.

## From finding to fix

**Report.** The [three checkout findings](./example/worked-example.md#findings) lead to a
[request for the sponsor](./example/worked-example.md#the-report) to approve the checkout
target and allocate two developers at half time for two weeks.

![Report requesting a checkout SLO target and two half-time developers to address timeouts and payments without orders](./.github/readme/report.png)

**Maturity profile.** The [evidence for each level](./example/worked-example.md#maturity-profile-extract)
shows what blocks progress. The team can reconstruct order outcomes only by hand.

![SLOs score 1. The other four scored dimensions reach 2. Error semantics partially reaches 3 and blocks progress along with business outcome data and SLOs.](./.github/readme/maturity.png)

**Roadmap.** The [five-week plan](./example/worked-example.md#roadmap-with-effort) assigns each
change to an owner. One [acceptance test](./example/worked-example.md#acceptance-evidence)
simulates 20 payment timeouts with no authorisation and expects 20 failures and zero refusals.

![Set the target, spend two weeks on timeouts and reconciliation, then validate the dashboard and test escalation.](./.github/readme/roadmap.png)

## Try it in a minute

```
git clone https://github.com/bogomazov-us/observability-assessment
cd observability-assessment
python3 -m venv .venv && . .venv/bin/activate
python -m pip install -r requirements.txt
python tools/maturity.py example/maturity.yml
python tools/stagegate.py check example/agent/engagement-state.yml 4
```

It needs git, Python 3.10 or newer (check `python3 --version`: an older one cannot install the
PyYAML version required) and a POSIX shell. The data is the kit's fictional example: no AI
account or API key. The first command checks the example's maturity record and prints its
profile: a level per dimension with its evidence and confidence, the dimensions the assessor
marked as blocking the next step, and the moves proposed. The second checks whether the recorded
confirmations and owner answers allow stage 4 to start, and prints `stage 4 (Findings) may
start`. On the agent route the agent runs it before each stage and stops when it fails: a check
on the record, not an access control.

## What is different

1. **Diagnosis per business function, not outcome counting.** Journey, function, signal, SLI,
   threshold, owner. A red light comes with an address.
2. **Evidence before opinion.** Every "present" is proven in the tool (an export, a query, a
   trace), not taken from a slide. Facts carry a status and a date.
3. **Code and tooling are read, not only interviewed.** Week one reads the code, the delivery
   pipeline and the monitoring estate.
4. **The output can be built.** A profile, not one score; a roadmap with milestones, effort and
   acceptance evidence; a hand-over of what is still open.
5. **Agents draft, people confirm.** AI agents on read-only access do the inventory and the
   checks; each claim cites its source, and a stage-gate script checks the recorded
   confirmations before the next stage starts. The prompts name no vendor or model; they are
   written for agents that read files and run shell commands within the access they are given,
   and how well a given agent does is measured, not assumed. Read-only access does not keep
   data away from a model: before any access, the client decides what data may reach it, where
   it is processed and how it is kept ([data handling](./method/agent-data-handling.md)).

## Three ways to use it

1. **Read it.** [The PDF](https://github.com/bogomazov-us/observability-assessment/releases/latest/download/observability-assessment-kit.pdf)
   holds the whole kit in eight parts, with both worked examples.
2. **Run an assessment yourself.** Copy the templates, follow [getting started](./method/getting-started.md),
   check your records with the [tools](./tools/).
3. **Run it with an agent.** Set up an engagement repository with [the agent route](./tools/agent/setup.md)
   and run the six stages, inventory to recommendations.

To have it run for you: [bogomazov.us/observability](https://bogomazov.us/observability).

## Map

The PDF follows the same parts; there every method page sits under Method.

| Part | Start here | What is in it |
|---|---|---|
| Getting started | [getting-started.md](./method/getting-started.md) | The first assessment: what to copy, fill and hold; [offerings](./offerings.md), [estimation](./method/estimation.md) and [access before day one](./method/week-zero-access.md) |
| Method | [playbook.md](./method/playbook.md) | The steps with their weeks; [records](./method/records.md), [report](./method/report.md), [lessons](./method/lessons.md), [agents and people](./method/agent-harness.md), [traceability to Google SRE and DORA](./method/traceability.md) |
| Observability assessment | [maturity-model.md](./method/maturity-model.md) | 15 dimensions × 5 levels, 14 and 15 optional; the [worked example](./example/worked-example.md); the [specification set](./templates/spec-set/README.md) an assessment leaves behind; [AI and LLM systems](./method/llm-observability.md), dimension 15 |
| SRE assessment | [sre/README.md](./sre/README.md) | Formats, calendar, estimation; the [10-dimension model](./sre/maturity-model.md); its worked example and templates |
| Agent route | [tools/agent/](./tools/agent/) | The stage prompts, the rules every stage shares, [setup and paths](./tools/agent/setup.md), [client data on the agent route](./method/agent-data-handling.md) |
| Tools | [tools/](./tools/) | Code scan and estate export, spec linter, maturity calculator, baseline numbers, the stage gate, report PDF |
| Templates | [templates/](./templates/) | Intake questionnaire to acceptance record: data request, interview guide, finding, report, roadmap, statement of work, review checklists |
| Practice | [practice/](./practice/) | Building a practice around the kit, the pilot for a new lead; [backlog](./backlog.md) |

## Foundations and continuity

The kit does not invent reliability practice. Its SRE model and the SLO, alerting and incident
parts of its observability model build on Google's site reliability engineering, as the two
books on sre.google describe it, and the SRE model's change-safety level that asks for DORA's
delivery metrics uses those metrics. What the kit adds is how a capability is shown. Above
level 2, a score rests on evidence read in the tool: an export, a query, a trace, code or
configuration. Up to level 2, an interview or a document can be the evidence, and that
confidence is low. A capability nobody looked for is not scored, and it is not level 1. The
result is a profile, never an average.

The kit names its sources and does not copy their frameworks: dimensions, levels and wording are
its own. [method/traceability.md](./method/traceability.md) traces each of the 25 dimensions to
the closest chapter of the books and to the DORA metric it touches, labelled *matches*, *extends*
or *adds*, and lists what the books cover that the kit does not.

## Releases

Each tagged release (`vX.Y.Z`) publishes the whole kit as one PDF on the
[releases page](../../releases); the newest is always at
[releases/latest/download/observability-assessment-kit.pdf](https://github.com/bogomazov-us/observability-assessment/releases/latest/download/observability-assessment-kit.pdf).
What changed in each release: [CHANGELOG.md](./CHANGELOG.md). Contributions: see
[CONTRIBUTING.md](./CONTRIBUTING.md).

## Licence

Two licences, by kind of file:

- **Text**: every Markdown file, the templates (including their YAML) and the worked examples:
  [CC BY 4.0](./LICENSE).
- **Code**: the `.py`, `.sh`, `.pl` and `.css` files and the test fixtures under `tools/` and
  `scripts/`: [Apache 2.0](./LICENSE-CODE). Each code file carries an
  `SPDX-License-Identifier: Apache-2.0` line.

Releases up to 0.9.0 were published under CC BY 4.0 alone and stay available under it.

## Author

Ivan Bogomazov runs observability and SRE assessments: [bogomazov.us](https://bogomazov.us)
· [LinkedIn](https://www.linkedin.com/in/ivan-bogomazov/).
