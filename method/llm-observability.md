# LLM and agent functions

**What is here:** how the observability model reads for a business function served by a
language model: a model call, a retrieval-augmented pipeline, or an agent that calls tools.
What to look for, how each of the 14 dimensions reads for such a function, and what level-4
evidence looks like. **Read it when:** a function in scope answers users with generated text,
or takes actions through a model.

These functions are scored within the existing dimensions. There is no dimension of their own
and the model version does not change ([backlog](../backlog.md), item 34). The scoring rules of
the [maturity model](maturity-model.md#scoring-rules) apply unchanged: evidence per score,
interviews cap a score at 2, not scored is not level 1.

## When it applies

The page applies to a function in scope whose outcome depends on a model's output. Examples: a
support assistant that answers questions from help articles, a step that summarises a claim
for a case handler, a search that takes a question in plain language, an agent that books or
cancels on the user's behalf.

Write the function into dimension 1 like any other: journey, function, owner, signal, SLI. The
model, the retrieval index and the tools are components of the function, as a database or a
payment provider is.

Out of scope: training and fine-tuning pipelines, offline model development, fairness and bias
evaluation, security testing of prompts, and legal compliance of the AI system. A finding may
point to them; the kit does not score them.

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

Checked on 2026-12-04: every page of the conventions has status *Development*. The conventions
moved out of the main semantic conventions to a repository of their own, whose first release,
v0.1.0, is dated 2026-11-21. Names have changed between versions and may change again
([traceability](traceability.md#llm-and-agent-functions)).

How this enters a score:

- Score the capability, not conformance to the conventions. A client's own attribute names
  count if they are defined and checked (dimension 3).
- Record which convention version the instrumentation follows. An upgrade of an
  instrumentation library can rename attributes and break queries, dashboards and SLIs that
  read them; that is a release risk (dimension 11) and a schema check (dimension 3).

## Dimension by dimension

The evidence examples are fictional; they show the shape of the evidence, not targets.

**1 Business-function model.** The function has an owner, and its success is defined in terms
of the user's task: question answered from the sources, task completed, handed to a person
when it should be. "The model returned text" is not a definition of success.
*Level 4:* the function's row in the spec set names its signal (outcome per attempt), its SLI
(share of attempts answered without a failure class and not flagged by the groundedness
check) and its threshold.

**2 Telemetry coverage.** Every model call, retrieval and tool call emits a span or event,
including calls a framework library makes on the function's behalf and calls made while an
answer streams. Token counts and the finish reason are on every model call. The hot-spot
criterion reads as: where the time of a slow answer goes, retrieval, model or tool.
*Level 4:* a controlled run of 200 conversations through the assistant; 194 traces hold every
step the orchestration log says ran, so 97 % against the 200 stated as the denominator; a
latency breakdown of the slowest 5 % shows the time in a tool call to the order service.

**3 Telemetry pipeline and signal quality.** Captured content is large: check size limits,
truncation and dropped attributes on the path. Required attributes (model, token counts,
finish reason, template version) are checked on sampled spans. Conversation ids, prompt text
and document ids are never metric labels: they are cardinality without limit.
*Level 4:* a query over a day of sampled model-call spans shows 99 % carry the required
attributes against a 98 % objective; the collector's limit on attribute size, and the count
of truncated spans with its alert.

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
calls to the downstream service a tool touched, and on to feedback and evaluation results that
arrive later. An evaluation job that runs after the answer carries the request id.
*Level 4:* one agent run, traced from the chat entry point through two model calls and a tool
call into the order service's own span; the feedback event and the evaluation score for that
answer found by the same id.

**6 Business outcome data.** The outcome per attempt: answered, refused, blocked, handed to a
person, abandoned, task completed. Quality signals enter here as outcome data:

- user feedback: an explicit rating, a correction, the same question asked again;
- evaluation scores on sampled production answers: groundedness against the retrieved
  sources, relevance to the question, format;
- hand-over to a person, and its reason.

An evaluation score is a measurement with its own error. Record the evaluator (a rule, a
model-graded check, a person), its sample rate, and how it was checked against human review.
A model-graded score not compared with human judgement is a signal at medium confidence at
most.
*Level 4:* a per-attempt record with outcome, error class, ids, template and model version and,
for the sampled share, the groundedness score; the SLI of dimension 7 is computed from it.

**7 SLOs.** Three kinds of SLI fit these functions: availability (attempts without a failure
class), latency (time to first token and total time, as percentiles), and quality (share of
sampled answers that pass the groundedness check). For a quality SLI, state the sample size,
the evaluator and the window; drift in answer quality then shows as budget burn.
*Level 4:* SLOs on the assistant: 99 % of attempts without a failure class, 95 % with a first
token within 2 s, 90 % of sampled answers grounded, over 28 days, with valid and good defined
for each and the budgets tracked.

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

**11 Release observability.** A release is any change that changes answers: prompt template,
model version (including a provider alias that moves to a new model), retrieval index, tool
definitions, checks on input and output, an upgrade of the instrumentation library. Each
carries a version recorded on the spans. The release check runs an offline evaluation set
before and compares live signals after.
*Level 4:* the change record of a prompt template change with the evaluation set result before
it and the 24-hour comparison of failure classes, refusal share and groundedness after it,
by template version.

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
feature, with the exports that take an answer past level 2: a trace of one request with every
step, error counts by class, the evaluation set and its last results by version, the feedback
export, the content capture configuration, token usage per function, and the change log of
prompt and model versions.
