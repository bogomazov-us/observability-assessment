# Interview guide

For the interviews in the [calendar](../method/getting-started.md#3-calendar)'s weeks. The intake questionnaire is
sent before; an interview does not re-ask it. It checks the written answers against the
interviewee's own screen and asks for what a form cannot: a walk-through, the last real case,
the export behind a number. 45–60 minutes; ask to share the screen. SRE type: add the rows of
[sre/templates/interview-guide.md](../sre/templates/interview-guide.md).

| Interviewee | Questionnaire sections it covers | Ask | Exports to ask for |
|---|---|---|---|
| Monitoring tool owner | B, G; C 13–14 | Walk me through the last alert that paged, from the rule to the person, in the tool. Which part of the estate do you not trust, and why? What changed in the last three months: agents, rules, licence? | Estate by object class (`tools/collect.md`); consumption report |
| Platform | B 10–11, E, G (pipeline, cloud) | Show how telemetry leaves a host or a cluster and what is dropped on the way. Where would you see that the collector refused data or its queue filled, and who is told? Which metric has the most series, and is there a limit? Open the bill: which lines are monitoring, and which grew last quarter? | Pipeline and collector configuration; collector health metrics (accepted, refused, queue); active series per service; retention settings; billing export (data request row 12) |
| On-call (SRE / NOC) | C | Take the last three pages: was each one actionable, and what did you open first? Which alert do you ignore? When did a customer tell you before an alert did? | Ticket history; rota and escalation; incident timelines |
| Product | A, F | Describe one customer's attempt at each journey in your own words. Show a failed attempt and a refused one: how would a dashboard tell them apart? Which number do you look at first on a Monday? | Business dashboards and KPIs; journey model; contract SLAs |
| Front end and mobile, per in-scope channel | A, B | Which channels reach the tier-1 journeys: web, mobile apps, partner APIs? Show the real-user data for the last week: Core Web Vitals on the web; crashes, hangs and start-up time on mobile. Open one failed session and follow it to the backend. | Channel list; RUM export; crash report export; a session linked to a backend trace |
| Developer, per tier-1 service | D | Show in the code where a business refusal is returned. Follow one request id from the browser to the downstream call in the logs. What happens on a downstream timeout? How do you know a release broke something? | Error code list; API contracts; a log line with the correlation id; repository access |
| Owner of an AI or LLM feature (product or engineering), per in-scope function served by a model | A, D, E | Walk me through one user's request, from the message to the answer, in the traces: which retrieval, model and tool calls ran? Show a refused answer, a filtered one and one cut at the token limit: how does monitoring tell them apart from a good answer? How do you know an answer was wrong, and how many were last week? What changed in the last prompt or model version, and what did you check before and after? Are prompts and responses stored, where, and for how long? What does one answer cost in tokens? (Dimension 15: [AI and LLM systems](../method/llm-observability.md)) | A trace of one request with every step; error counts by class (finish reasons, provider codes, tool failures) over 7 days; the evaluation set and its last results by prompt and model version; the feedback export; the content capture configuration and retention; token usage per function; the change log of prompt, model and index versions |
| Security or data protection officer | E | Which classes of data must not reach telemetry: personal data, secrets, tokens? Show the rule that keeps them out and the last test that proved it. Who can read the logs of a tier-1 service, and where is that access recorded? | Data classification; collection and retention rules; masking or redaction configuration; access audit export |
| Budget owner for telemetry (FinOps, platform or finance) | E | What did telemetry cost last quarter, and what does that figure include: licences, collectors, egress, storage, queries? How is it split by team or signal? Show the last decision that changed volume, sampling or retention, and what was measured after it. | Billing export; allocation rules; budget and forecast; the record of a cost decision |
| Sponsor | A, F | Which journeys and functions matter most, and what would an hour of failure cost? Which objectives have you agreed, and who decides on telemetry spend? | Criticality and objectives in writing; investment decisions |

One person may hold several of these roles. An interview alone supports a score of 2 at most
(scoring rule 3); each row names the export that can take the answer further.

## How answers enter the ledger

- Every answer is a facts-ledger row with status *assumption*, source "interview, [role],
  [date]". It becomes *confirmed* only when an export, the code (file:line) or a check in the
  tool shows it, and *refuted* when the evidence shows otherwise.
- An export promised in the interview becomes a data request row with a provider and a week.
- A question nobody in the room could answer goes to `owner-questions.md`, with an owner.
- Who rules on what is in the [roles table](../method/records.md#roles); an interviewee's view is not a verdict.
