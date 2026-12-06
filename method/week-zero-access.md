# Access before the assessment

**What is here:** how read-only access is arranged so the assessment's obligations can be met,
the options a client chooses between, the fallback when neither fits, and which of the client's
hours belong to that arrangement rather than to the assessment itself. **Read it when:** you
scope a proposal or fill in the statement of work. The dates in
[sow.md](../templates/sow.md) stay the dates in that template unless both parties write
different ones.

## What the kit already requires

Section 4 of the statement of work already sets the assessment's access obligations, and what
a miss does:

| Obligation | By, in the template |
|---|---|
| Read-only access to the monitoring tool, code and ticketing | day 3 |
| Incident history for the agreed period | day 3 |

A missed obligation moves the date, and it does not reduce the fee. The lead records the miss
the day it happens, with the new date, and tells the sponsor. The same rule is step 5 of
[estimation.md](estimation.md). This page does not replace day 3 with a gate before the start.
A proposal may fill section 4 with an earlier date, including verified before the assessment
starts, when both parties agree. That filled-in date is then the obligation. The template's
day 3 stands when they do not.

The [data request](../templates/data-request.md) goes out on day one of the assessment at the
latest ([getting-started.md](getting-started.md)). It may go out earlier. Its other rows keep
the weeks stated in that request. Where section 4 and a "Needed by" week differ, the date written
into section 4 is the obligation. Time before the start, when the proposal includes it, is for
the access obligations above. It does not pull every data-request row forward.

Incident history is one of those day-3 obligations, and it lives in the tracker, not in the
repository ([backlog](../backlog.md), item 29). A search of the repository does not meet
that obligation.

The focused format has little room once the calendar has started. In two to three weeks every
data-request item is needed in the first week
([getting-started.md](getting-started.md#3-calendar)). A security review that slips past the
section 4 date moves the date. The estimation model does not compress the evidence work to
absorb it ([estimation.md](estimation.md), capacity check). The stage prompt does not yet
refuse to start when a required input is empty (backlog item 26). The person does not start
the evidence work on an empty input, and the statement of work is what moves the date.

**Fee and scope, kept distinct.** The kit does not set a price
([estimation.md](estimation.md)). Three different things happen to the fee:

- A client obligation missed against the date in section 4 moves the date and does not reduce
  the fee. It does not, by itself, raise the fee.
- Our time answering a security or legal review is not in the base phases of the estimation
  model. If the proposal includes that time, it is its own line, written with the assumptions
  (estimation, step 6). It is not hidden inside the assessment's base days, and it is not a
  reason to shorten the evidence work.
- A change of scope is a change request under section 8. Anything that changes an environment
  in section 2, including production read-only replaced by a staging environment, states its
  effect on the date and on the fee, and starts only when both parties sign it.

Agreeing the access, or moving the date because it was late, is not acceptance of the report.
Acceptance is `acceptance.state` on the engagement state, after the stages: technically complete,
validated by the client's owners, ready for delivery, or accepted. `tools/stagegate.py` checks
it. Access granted is not one of those states, and confirming the six stages does not set it.

## Options the client chooses during scoping

Options 1 and 2 are equal choices. The client takes whichever fits its organisation. The
choice is a row in the decision register and a line in the proposal. Option 3 is the fallback
when neither can be ready for the date in section 4.

The client owner of each access path is named. If the lead writes that name because the client
has not, the row says the lead wrote it, and it is not the client's answer. When that answer
is recorded on the engagement state with `answered_by` the lead, `tools/stagegate.py` warns
(W03) and the summary states that targets and verdicts are not yet the client's. The warning
reads the state file, not this row.

### 1. A phase before the start

**How it works.** A short phase before the assessment's start date, with its own dates in the
proposal and the statement of work. The client runs its usual approvals. The data request goes
out when the phase starts. We answer the security and legal questions, and we verify each
access path as it arrives. The assessment's calendar is unchanged unless section 4 was filled
with an earlier date. The [playbook](playbook.md) starts on that calendar, not on the signature
date and not because this phase exists.

| Pros | Cons |
|---|---|
| Works with any client process, however slow. Nothing is bypassed | Adds calendar time before the assessment starts |
| The client's hours for access are visible in the proposal, apart from the assessment | Needs a named client owner for each access path, or it stalls |
| The assessment's own calendar stays intact | Long approvals still delay the start. The assessment's weeks stay whole because the start date is not set until the phase ends |

**When to use.** A formal security review, a vendor-onboarding process, or a first engagement,
where day 3 is not realistic without time before the start.

### 2. Pre-approved standing access

**How it works.** The client grants access once, through a mechanism it already governs: a
workload or managed identity, or a pre-approved read-only role in the monitoring tool, the
code host and the ticketing system. The grant is scoped to the services in this assessment and
time-boxed to this assessment's end date. Each tool and export then uses that identity.

The grant ends with the assessment. It is revoked at hand-over, and the revocation is
recorded. A Blueprint or an Implementation that follows is a new grant: new scope, new end
date, new decision. The golden-journey proof and Implementation need write rights (section 4
of the statement of work). Those rights are not added by widening this read-only role. A role
left in place after the end date, or reused for a later phase, is a risk the decision names.
It is not a benefit of the pattern.

| Pros | Cons |
|---|---|
| One approval instead of many, when the client already has the pattern | The role has to be scoped to this assessment. A broad read-only role reads more than the scope needs |
| One identity to revoke at hand-over | Not every tool supports it. Exports may still need a person |
| | The first time the pattern is set up can take as long as option 1. A role that can later be given write rights is the wrong role for this phase |

**When to use.** The client already grants contractors access through managed identities or
standard read-only roles, and the grant can be end-dated with this assessment.

### The agent route, and what this page does not decide

Either option, the agent route still needs its own decision on where the client's data is
processed, recorded before access is granted. When the kit contains
`method/agent-data-handling.md`, that page is where the decision is written. Until that page
is in the kit, the decision is still a row in the decision register and a clause in section 12
of the statement of work. This page does not depend on the file.

Choosing an access option does not turn auto mode on for a stage: each stage prompt states its
mode ([agent mode](../tools/agent/README.md#agent-mode)), and no tool checks it. Verifying a
token is not the environment check at setup.
`tools/agent/init-engagement.sh` runs a preflight on the machine where the engagement is set
up: the requirements lines it knows how to import (PyYAML), a git user name and email, and an
HTTP response from `gh` on that machine. Any HTTP status counts. A local credentials message
with no status does not. The `Allow` line is the list of GitHub domains to copy into the agent
tool; init checks the line is present and does not apply it. Before stage 1, `gh` is run again
inside the runtime that runs the stages. The preflight does not establish that. A certificate
error is fixed by the sandbox CA bundle (`SSL_CERT_FILE` or `GIT_SSL_CAINFO`) or by those
domains in the tool, not by running `gh` outside the sandbox.

### 3. Fallback, only with a signed change

**How it works.** When neither option can be ready by the date in section 4, the sponsor may
accept a narrower read. If that changes an environment in section 2, it is a change request
under section 8: it states the effect on the date and the fee, and it starts only when both
parties sign. Production access can be added later by a further change request. It is not an
extra that leaves the fee and the scope as they were.

Three sources are not the same evidence. The proposal names which one is in use.

**Staging.** Not production traffic. Rates, volumes, error mixes and denominators say little
about production, and an SLI read there is not a production fact. Paging history and the
actionable share exist where production alerts fire. Sampling, retention, alert rules and
dashboards often differ. A finding read on staging is bounded to staging. For production it
stays an assumption, or the check is not scored.

**A read replica.** Production data, with limits. It can support a claim about the records it
holds, for example incident rows when those are what is replicated. It cannot support a claim
about live metrics, traces or alert state it does not hold. It may lag. The record says what
was replicated, the lag, and the window. A replica is not the monitoring tool opened read-only.

**An export the client sends.** Often the strongest of the three for the classes it covers:
incident history, an alert-rule export, a billing export. An export with a source, a window
and a date is evidence of what it contains. It is a snapshot the client produced. It does not
show that we can run the query again, and it does not show that we opened the tool. The claim
cites the export.

How a score is marked, for all three. Each finding and each maturity score names the source.
A check that needs production and did not get it is not scored, with the reason, and it is not
level 1 ([maturity-model.md](maturity-model.md#scoring-rules), rule 4). Interviews or documents
alone do not carry a score above level 2 (rules 3 and 6). An export or a query against staging
or a replica is tool evidence of what that source contains, and the score cannot outrun that
content.

**When to use.** Options 1 and 2 cannot be ready by the section 4 date, and the sponsor has
signed the change, including what the assessment will not be able to say.

## Client hours

Estimated with the client at scoping and written into the proposal. The ranges below are
starting values, not measured actuals, in the sense of [estimation.md](estimation.md): record
the actual hours next to them and recalibrate. They are the client's hours. Our days are the
estimation model, plus any line the proposal added for time before the start.

### Arranging access

This is the phase before the start, or the run-up to the section 4 date. It is not the
assessment's own effort.

| Item | Typically done by (client side) | Hours, starting values |
|---|---|---|
| Security review of the engagement and its access paths: scope, what the identity can do, where data goes | Security or information-security team | 4–16 |
| Legal and data-protection review: confidentiality, and the agent route's processing arrangement when that route is offered | Legal, data protection officer | 2–12 |
| Access provisioning: tokens, roles or a managed identity per system (monitoring tool, code host, ticketing, delivery pipeline, backup console) | Platform team, tool administrators | 2–8 per system |
| Verification with us: each path tried, the permission shown, gaps fixed | Tool administrators | 1–2 per system |
| Exports that access cannot pull, when they are part of meeting the day-3 rows (incident history, billing, paging) | Tool owners, finance for billing | 2–6 |

Credentials stay with the client, in an approved credential store or in the authorized
runtime environment of the person using them, and never in a repository
([sow.md](../templates/sow.md), section 12). Raw exports follow the engagement's data-handling
policy: the [privacy checklist](../templates/privacy-checklist.md) and that same section.
Neither credentials nor raw exports are part of what is later handed to the client. That
hand-over is built from the list of files that may leave (backlog item 31). The packaging
step is not a tool yet, so the person checks the hand-over against the list.

### During the assessment

These are obligations the statement of work and the [offerings](../offerings.md) already
state. They are not added to the access hours above, and this page does not replace them.

| Item | Where it is already stated | What this page adds |
|---|---|---|
| Interviews | Section 4, and the offerings: 5 to 8 interviews | Nothing. They are not access hours |
| Owner-question batches | Section 4: each batch answered within 2 working days. One batch per stage, whatever its size ([owner questions](../templates/owner-questions.md), rule 6); this page does not set a count | Nothing. The hours are the client's, during the assessment |
| Stage access and a developer, when the golden-journey proof is in scope | Section 4, in the week of the proof, with write rights | A separate grant. It does not widen the read-only role of option 2 |

**Checklist for the proposal**

- [ ] The option (1, 2 or fallback 3) is in the proposal and in the decision register.
- [ ] Section 4 dates are filled in. They stay day 3 unless both parties agreed an earlier
      date. A phase before the start does not rewrite them on its own.
- [ ] Each row under "Arranging access" has a client owner, and a range agreed with the
      client. The assessment's own obligations are listed apart, as the statement of work
      already has them.
- [ ] The access paths match the [data request](../templates/data-request.md) and the access
      dates in the [kick-off note](../templates/kickoff-note.md).
- [ ] If fallback 3 changes an environment in section 2, the change request is attached, with
      its effect on the date and the fee, signed by both parties.
- [ ] The offerings' inputs are restated with the option and the access hours. Those hours do
      not replace the assessment's inputs.
- [ ] The playbook's first step is on the assessment's start date, which is the date in the
      statement of work.

## What "verified" means

A path is verified when both of these are true, and both are written down. A token that was
issued and never tried is not access. A read that succeeds does not show that the identity
cannot write. A write that was denied does not show that the identity is read-only.

1. A person on our side has used the path, and it returned what the data-request row needs.
2. The identity's effective permissions are shown against the agreed read-only scope: which
   actions it can take on the services in this assessment, and the grant's end date. A
   permission simulator, a non-mutating permission check, or a controlled negative test may
   be recorded beside that evidence. None of them replaces it. Verification never attempts a
   production change the engagement is not authorized to make.

The legal and data-protection review named in the proposal is signed before production access
is used. On the agent route that review includes the processing decision in section 12.

## The access-readiness record

One row per path, in the facts ledger. Status is confirmed once both checks above hold. Under
fallback 3 the row cites the change request, and direct production access is unavailable or
unverified. A finding backed by approved production-derived evidence, a read replica or a
client export, is assessed from that evidence's provenance and coverage, as the fallback
section describes. It is not, for that reason alone, an assumption about production. Evidence
read on staging stays bounded to staging.

| Field | What it holds |
|---|---|
| Data-request row | The row this path is meant to satisfy |
| System | Monitoring tool, code host, ticketing, pipeline, backup console, or the export |
| Source | Production access, staging, read replica, or a client export |
| Identity | The role or token name. Not the secret |
| Client owner | Who granted it. If the lead wrote the name, the row says so |
| Permissions shown | The identity's effective permissions against the agreed read-only scope, and the date they were shown. A simulator, a non-mutating check, or a controlled negative test may be named beside that evidence. A denied write alone does not fill the field |
| Scope and end date | The services, and the date the grant ends |
| What was read | The query or export, the window, and that it matched the row |
| Tried by | Who on our side used it, and the date |
| Fallback | The change-request id, when this path is not the production access named in section 2 |

If a path in section 4 is not verified by its date, the date of the remaining work moves as
section 4 says. The fee is not reduced because of that miss.
