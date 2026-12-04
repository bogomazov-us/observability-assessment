# AI and LLM systems

**What is here:** the guide to dimension 15, *AI and LLM system observability*, and how the
other dimensions read for a business function served by a language model: a model call, a
retrieval-augmented pipeline, or an agent that calls tools. What to look for, what each level
of 15 needs, and what level-4 evidence looks like. **Read it when:** a function in scope
answers users with generated text, or takes actions through a model.

Dimension 15 is optional, like 14. It is N/A where no function in scope is served by a model,
and a version 2 file without it is valid: absent means not assessed
([maturity model](maturity-model.md#model-versions)). The scoring rules of the
[maturity model](maturity-model.md#scoring-rules) apply unchanged: evidence per score,
interviews cap a score at 2, not scored is not level 1.

## When it applies

The page applies to a function in scope whose outcome depends on a model's output. Examples: a
support assistant that answers questions from help articles, a step that summarises a claim
for a case handler, a search that takes a question in plain language, an agent that books or
cancels on the user's behalf.

Write the function into dimension 1 like any other: journey, function, owner, signal, SLI. The
model, the retrieval index and the tools are components of the function, as a database or a
payment provider is. Score 15 on the functions served by a model; its denominator is those
functions, not the whole scope.

Out of scope: training and fine-tuning pipelines, offline model development, fairness and bias
evaluation, security testing of prompts, and legal compliance of the AI system. A finding may
point to them; the kit does not score them.

## What 15 owns, and what stays where it was

One claim is scored once ([what each dimension owns](maturity-model.md#dimensions)):

| Claim | Scored in |
|---|---|
| What each AI operation records: inference, retrieval, tool, orchestration, evaluation ([below](#what-each-ai-operation-records)) | 15 |
| How answer quality is measured: the eligible population, the sampling method, the evaluator and its acceptance against human review | 15 |
| Feedback and evaluation results that arrive later attributed to the outcome they judge | 15 |
| Prompt, model, index and tool changes tracked and evaluated | 15 |
| Whether the AI operations emit telemetry at all, against a stated denominator | 2 |
| Whether that telemetry arrives whole and conforms to its schema; cardinality | 3 |
| Refusals, filter blocks, rate limits, truncation and tool failures classified | 4 |
| The request linked from the entry point through the operations to the downstream service a tool touched | 5 |
| Outcome per attempt, with its quality result as one field, used in SLIs | 6 |
| Availability, latency and quality SLOs and their budgets | 7 |
| Alerts on them; incidents of degraded answers; synthetic conversations | 8, 9, 10 |
| The release check of a deploy | 11 |
| Captured prompts, responses, retrieved documents and tool arguments | 12 |
| Spend on stored content, evaluation runs and synthetic conversations | 13 |

## What is different about these functions

- **The common failure returns success.** A wrong, ungrounded or refused answer comes back as
  HTTP 200. Status codes say little about whether the function worked.
- **One request fans out.** A single user message can trigger a retrieval, several model calls,
  tool calls and checks on input and output. An agent decides the steps at run time, so the
  path differs between requests.
- **The output is not deterministic.** The same input can give different answers. A check
  asserts properties of the answer (it cites a source, it contains a fact, it is not a
  refusal), not the exact text.
- **Behaviour changes without a deploy.** A prompt template, a model version, a provider-side
  model update, a rebuilt retrieval index or a changed tool definition all change answers.
- **Cost varies per request.** It follows input and output tokens, and the provider bills it.
- **Content is sensitive.** Prompts carry what users typed; retrieved documents and tool
  results carry what the system knows. Capturing them for debugging is capturing personal data
  and, at times, secrets.
- **Latency has two numbers.** For a streamed answer, the time to the first token is what the
  user waits for; the total time is what the system holds.

## One request, traced

A trace of one request should show these steps, linked by one id:

| Step | What the span or event records |
|---|---|
| Entry point | The function, the user channel, the conversation or session id (opaque) |
| Orchestration | The prompt template version, the agent or chain version, the number of steps taken |
| Retrieval | The index and its version, the number of documents returned, their scores; the query text only where the content rules allow it |
| Model call | The model requested and the model that answered, input, output and cached tokens, the finish reason, duration, time to first token |
| Tool call | The tool name and version, outcome, duration; arguments only where the content rules allow it |
| Checks on input and output | Which check ran, its verdict (pass, block, rewrite) |
| Response | The outcome class (see dimension 4) and whether a fallback was used |
| Later | Feedback, an evaluation score or an escalation, linked back by the same id |

### The OpenTelemetry conventions

The OpenTelemetry semantic conventions for generative AI define spans for inference,
embeddings, retrieval, tool execution and agent invocation; metrics for operation duration and
token usage, and, on the model server, time to first token and time per output token. Capture
of instructions, prompts, responses, tool definitions and retrieval queries is opt-in; the
conventions mark these attributes as likely to hold sensitive data.

Checked on 2026-12-04: the pages cited here (spans, metrics, token metrics, retrieval, tool
execution, agent spans) have document status *Development*, and so do the `gen_ai` attributes
they define; general attributes they reuse, such as the error type, are stable. The conventions
moved out of the main semantic conventions to a repository of their own, whose first release,
[v0.1.0](https://github.com/open-telemetry/semantic-conventions-genai/releases/tag/v0.1.0), is
dated 2026-11-21. Names have changed between versions and may change again
([traceability](traceability.md#ai-and-llm-systems-dimension-15)).

How this enters a score:

- Score the capability, not conformance to the conventions. A client's own attribute names
  count if they are defined and checked (dimension 3).
- Record which convention version the instrumentation follows. An upgrade of an
  instrumentation library can rename attributes and break queries, dashboards and SLIs that
  read them; that is a release risk (dimension 11) and a schema check (dimension 3).

## What each AI operation records

Level 3 asks each operation type for its own semantics. The names are the client's or the
conventions'; the content is what counts.

| Operation | Records |
|---|---|
| Inference | The model requested and the model that responded; input and output token counts where the provider returns them; the finish reason; duration, and time to first token when the answer streams |
| Retrieval | The index and its version; the number of results; duration; the outcome (results, empty, error) |
| Tool call | The tool and its version; the result class (success, tool error, invalid arguments, refused); duration |
| Orchestration | The prompt template or agent configuration version; the id of the run. The operations under it inherit these from this parent span |
| Evaluation | The evaluator and its version; the result (good, bad, not evaluated); the id of the outcome it judges |

## Dimension 15, level by level

The levels are in the [model table](maturity-model.md#dimensions), and the rules on the
evaluator, the quality measurement, changes and level 5 are below it
([maturity model](maturity-model.md#dimensions), "Dimension 15"). The evidence examples are
fictional; they show the shape of the evidence, not targets.

1. **Opportunistic.** AI operations are seen only as generic outgoing calls, if at all. Answer
   quality is known from complaints.
2. **Developing.** The functions served by a model are listed with their models, prompt
   templates, retrieval indexes and tools. Quality is reviewed by hand, now and then. An
   interview and an inventory reach this level.
3. **Engaging.** Each AI operation of the tier-1 functions records the semantics of its type
   ([above](#what-each-ai-operation-records)). A quality signal is collected (user feedback or
   an evaluation of sampled answers) and attributed to the outcome it judges, even when it
   arrives hours later. Whether every operation emits telemetry is 2; whether the request is
   linked through them is 5. *Evidence:* a span query over a day showing, per operation type,
   the fields of the table; the feedback or evaluation store with the outcome id on each result.
4. **Sustainable.** Answer quality is measured:
   - the eligible population (which answers could be evaluated) and the sampling method are
     stated; a rate and a window alone are not a representative sample, and user feedback
     leans to the answers people react to;
   - evaluated-good, evaluated-bad and unevaluated are counted apart; unevaluated never counts
     as good; evaluation coverage is reported beside the result; a period with too small a
     sample, or with the evaluator down, reads "insufficient data", not a pass;
   - the evaluator's identity, version and rubric are recorded; a model-graded evaluator was
     measured against human review on a representative sample that includes failure cases,
     meets an acceptance criterion agreed for its use, and reports how many bad answers it
     detects, not only overall agreement; disagreements and limits are written down; it is
     revalidated when it changes materially;
   - results are split by prompt, model, index and tool version;
   - client-controlled changes are evaluated on an evaluation set before and compared live
     after; provider changes that can be seen are detected, evaluated promptly and compared
     live; where the provider exposes no revision, the score says so and behaviour is
     monitored.

   *Selected evidence* (not every criterion): the evaluator record of a model-graded
   groundedness check, version and rubric, compared with two reviewers on 150 answers drawn
   across question types, 40 of them bad, of which it flagged 34 against an acceptance
   criterion of 32 agreed with the product owner; the week's report, one window for every
   figure: 4,000 eligible answers; 280 sampled at random, a sampling rate of 7.0 %; 268
   evaluated, 95.7 % of the sample (12 unevaluated on an evaluator timeout); 6.7 % of the
   eligible answers covered; among the evaluated, 251 good and 17 bad, 93.7 % good; each shown
   apart and split by template, model and index version; the change records of a template change and an index
   rebuild, each with the evaluation set before and the live comparison after; the alert that
   saw the responding model change behind a fixed name, and the comparison run after it.
5. **Transformative.** Client-controlled prompt, model, index and tool changes are gated on the
   evaluation set; provider changes and drift in answer quality (a stale index, a new model
   behind a fixed name) are detected automatically, and the response is controlled (pin,
   fallback, rollback) and verified by the quality measurement after it. Detection alone does
   not hold the level. *Evidence:* the gate's configuration and a change it stopped; the drift
   rule, the record of its last firing, the action taken and the quality result after it; where
   no real drift occurred, a controlled regression on a test path that shows the same chain.

A hosted model is scored by the same levels. The change criteria are not N/A because the
provider controls the model: they read by kind of change, as above.

## How the other dimensions read

**1 Business-function model.** The function has an owner, and its success is defined in terms
of the user's task: question answered from the sources, task completed, handed to a person
when it should be. "The model returned text" is not a definition of success.
*Level 4:* the function's row in the spec set names its signal (outcome per attempt), its SLI
for availability (attempts without a failure class, over attempts) and for quality
(evaluated-good over evaluated, in the eligible sample, with evaluation coverage reported
apart), and their thresholds.

**2 Telemetry coverage.** The function's services and entry point are covered like any
other, and its model, retrieval and tool calls appear as spans, including calls a framework
library makes and calls made while an answer streams; what those spans carry is 15. The
hot-spot criterion reads as: where the time of a slow answer goes, retrieval, model or tool.
*Level 4:* a controlled run of 200 conversations through the assistant; 194 traces hold every
step the orchestration log says ran, so 97 % against the 200 stated as the denominator; a
latency breakdown of the slowest 5 % shows the time in a tool call to the order service.

**3 Telemetry pipeline and signal quality.** Captured content is large: check size limits,
truncation and dropped attributes on the path. The required attributes are those of each
operation type in [the table above](#what-each-ai-operation-records), checked on sampled spans
of that type; an attribute may sit on the parent span (the template version on the
orchestration span, not on every inference span). Conversation ids, prompt text and document
ids are never metric labels: they are cardinality without limit.
*Level 4:* a query over a day of sampled spans, per operation type, shows 99 % carry the
attributes their type requires against a 98 % objective; the collector's limit on attribute
size, and the count of truncated spans with its alert.

**4 Error semantics.** The taxonomy names the outcomes particular to models and classifies
each as expected, failure, caller defect, ambiguous or unknown:

- provider rate limit or quota exhausted;
- timeout, including a stream that stalls after the first tokens;
- model refusal returned as a normal answer (a refusal inside HTTP 200);
- content filter block, on the input or on the output;
- answer cut at the token limit (finish reason "length" or its equivalent);
- structured output that fails its schema;
- tool-call failure: tool error, unknown tool, invalid arguments, step limit of an agent
  reached;
- retrieval that returned nothing relevant;
- fallback to another model or to a fixed answer.

Which of these is a failure is the owner's decision: a content filter block on abusive input
may be expected; the same block on an ordinary question is a failure.
*Level 4:* the code path that maps provider error codes and finish reasons to these classes;
a 7-day span query with counts per class; refusals and filter blocks counted apart from
successful answers.

**5 Correlation.** One id runs from the user's message through retrieval, model calls and tool
calls to the downstream service a tool touched. Linking feedback and evaluation results that
arrive later to the request is 15.
*Level 4:* one agent run, traced from the chat entry point through two model calls and a tool
call into the order service's own span.

**6 Business outcome data.** The outcome per attempt: answered, refused, blocked, handed to a
person, abandoned, task completed. Quality signals enter here as outcome data:

- user feedback: an explicit rating, a correction, the same question asked again;
- evaluation scores on sampled production answers: groundedness against the retrieved
  sources, relevance to the question, format;
- hand-over to a person, and its reason.

How the results are produced, and whether they can be trusted, is 15; here they are fields of
the outcome record, and each attempt reads evaluated-good, evaluated-bad or unevaluated.
*Level 4:* a per-attempt record with outcome, error class, ids, template, model and index
version and the quality result; the SLIs of dimension 7 are computed from it.

**7 SLOs.** Three kinds of SLI fit these functions: availability (attempts without a failure
class), latency (time to first token and total time, as percentiles), and quality. For the
quality SLI, valid is the evaluated answers of the eligible sample and good the evaluated-good;
unevaluated answers are in neither and are reported as evaluation coverage. A window whose
sample is too small, or whose evaluator was down, has no quality reading; it is not counted as
meeting the target. The sampling method, the evaluator and the minimum sample come from 15.
*Level 4:* SLOs on the assistant over 28 days: 99 % of attempts without a failure class, 95 %
with a first token within 2 s, 90 % of evaluated answers evaluated-good with at least 200
evaluated a week, coverage reported beside it; valid and good defined for each, the budgets
tracked.

**8 Alert quality.** Read as for any function: burn-rate alerts on the SLOs above, with owner
and runbook. Two cases are particular: a quota or rate-limit approach (the provider refuses
before the SLO burns), and runaway consumption, an agent looping or a request using far more
tokens than usual. A single low evaluation score is not an alert.
*Level 4:* the burn-rate rule on the quality SLO, its runbook, and the alert on tokens per
request above a stated multiple of the 7-day median, with its owner.

**9 Incident response.** Degraded answer quality is an incident even when nothing is down.
Severity levels say how wrong answers are rated, not only outages. The runbook names the
levers: roll back the prompt or model version, switch to a fallback, disable a tool, take the
feature offline, and how to check that the lever worked. Detection time counts from the change
that degraded the answers.
*Level 4:* a post-incident review of a week of ungrounded answers after an index rebuild, with
detection and recovery times, the traces it cites, and actions with deadlines.

**10 Outside-in checks.** Synthetic conversations: fixed questions with known answers, run on a
schedule from outside, checked by assertions on the answer and by time to first token and
total time. Their token spend is counted (dimension 13). Real-user data shows time to first
token and interrupted streams as the user's client saw them.
*Level 4:* a synthetic run of ten questions per tier-1 journey every 15 minutes from two
regions, each asserting a cited source and no refusal; real-user time to first token split by
channel and app version.

**11 Release observability.** Reads as for any function: every deploy proves its signals,
the failure classes of 4 and the refusal share included. Prompt template, model version
(including a provider alias that moves to a new model), retrieval index and tool definition
changes are tracked and evaluated in 15, whether or not they ship with a deploy. An upgrade of
the instrumentation library is a deploy, and can rename the attributes queries read.
*Level 4:* the release check of a deploy of the assistant, with the 24-hour comparison of
failure classes and refusal share by release version.

**12 Telemetry data governance and protection.** Decide per destination whether prompts,
responses, retrieved documents and tool arguments are not captured, captured redacted, or
captured to a restricted store with short retention and logged access. A hosted tracing or
evaluation service is a destination like any other. System prompts may be confidential;
retrieved documents may hold data the asking user may not see; tool arguments may hold tokens.
Use the [privacy checklist](../templates/privacy-checklist.md), its LLM rows included.
*Level 4:* the content capture setting per environment; a planted-data test that sends a
synthetic card number in a user message and a synthetic token in a retrieved document and
shows neither in any unauthorised destination, the evaluation store included; the access-audit
export of the restricted content store.

**13 Telemetry cost.** Token spend for answering users is the cost of the function, not of
telemetry. Token usage per function is a signal: its coverage is scored in 2 and it enters the
outcome record in 6. What the dimension adds for these functions is telemetry spend that grows
with them: stored prompt and response content, model-graded evaluation (itself token spend),
and synthetic conversations. State them in the cost boundary.
*Level 4:* the telemetry budget with lines for content storage and evaluation runs; the
decision that lowered the evaluation sample from 10 % to 3 % of answers, with the quality SLI's
confidence interval checked after it.

**14 Operational analytics.** Candidate input series: tokens per request, refusal share,
filter-block share, groundedness score. The rules of
[dimension 14 in sequence](maturity-model.md#dimensions) apply: check the inputs first, and a
model-graded score is only as stable as its evaluator. Where the client's own operations tools
use a model, the [AI-ops boundary checklist](../templates/ai-ops-boundary.md) applies.

## Interviews and exports

The [interview guide](../templates/interview-guide.md) has a row for the owner of an AI or LLM
feature, the interview for dimension 15, with the exports that take an answer past level 2: a trace of one request with every
step, error counts by class, the evaluation set and its last results by version, the feedback
export, the content capture configuration, token usage per function, and the change log of
prompt and model versions.
