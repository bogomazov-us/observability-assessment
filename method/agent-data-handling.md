# Agent data handling

**What is here:** what happens to the client's data when an assessment runs on the
[agent route](agent-harness.md), four ways to arrange it, and the checks that apply
whichever way is chosen. **Read it when:** a proposal offers the agent route, before the
statement of work is signed, and again before any access is granted.

## Why it matters

An agent on read-only access changes nothing in the client's estate, but it reads. Every file,
export, query result and log line it opens can enter a model's context: traces, logs,
configuration, alert rules, incident timelines, and in them, often, personal data and secrets
the estate was never meant to hold.

- **Read-only access limits what the agent can change, not what it can see.** A read that
  returns personal data has processed it, whoever reads it and however briefly. Whether that
  processing has a legal name, such as a controller, a processor or a sub-processor, is for
  the client's counsel and data-protection officer to decide. This page records the facts they
  need and the controls that follow. It is not that decision, and it is not legal advice, in
  the same sense as the [privacy checklist](../templates/privacy-checklist.md).
- **The model call is not the only path out.** A prompt, a self-hosted model or a contract
  does not bind the agent tool's own telemetry, its plugins, an MCP server, or a library the
  tool calls. Those are checked below, for every option.
- **The agent's output can carry the same data.** Drafts, scratch files, progress logs,
  session logs and copies of evidence can quote what was read. They fall under the same rules
  as the inputs.
- **The prompt is not the control.** The boundary rules say what the agent must not print
  ([boundaries.md](../tools/agent/rules/boundaries.md)). Where data goes is set by the
  arrangement below and by the agent tool's own permissions
  ([setup.md](../tools/agent/setup.md)).

The privacy checklist covers the data the engagement collects from the estate. This page covers
where an agent route sends it, and what is kept afterwards.

Keeping evidence to [replay stage 4](agent-replay.md) requires separate written permission
before a snapshot is taken. One retention record and deletion inventory cover
the engagement. Replay and report each authorised assessment type separately.

## Where the decision sits

The choice is a row in the decision register before access is granted. The client's data owner
agrees it. If the lead writes the row because the client has not answered, the row says the
lead answered, and it is not the client's agreement. Record that on the state file as
`answered_by`. When it is the lead, `tools/stagegate.py` warns (W03) and the summary states
that targets and verdicts are not yet the client's. The warning does not shut the gate.

That row is part of what "read-only access granted" means on the agent route. The stage 1 gate
stays the one in [tools/agent/README.md](../tools/agent/README.md): scope agreed, and read-only
access granted. `tools/stagegate.py` checks that `scope.access_granted_on` is a date. It does
not read this decision. The person does not set that date, and does not start stage 1, while
the row is open. The stage prompt does not yet refuse to start when a required input is empty
(backlog item 26).

The decision is written into the statement of work's confidentiality and data handling
([sow.md](../templates/sow.md), section 12), or into a separate agreement the statement of
work points at, and it is named again at kick-off
([kickoff-note.md](../templates/kickoff-note.md)). Signing it is not acceptance of the
assessment. Acceptance is `acceptance.state` on the engagement state, after the six stages:
technically complete, validated by the client's owners, ready for delivery, or accepted.
`tools/stagegate.py` checks it. The decision does not set it, and access granted does not
either. It is not the environment check at setup. That check is a preflight:
`tools/agent/init-engagement.sh` runs on the machine where the engagement is set up: the
requirements lines it knows how to import (PyYAML), a git user name and email, and an HTTP
response from `gh` on that machine. The `Allow` line is the list of GitHub domains to copy
into the agent tool; the preflight does not apply it, and it does not show that `gh` works
inside the runtime that runs the stages. The decision does not turn auto mode on for a stage
either: each stage prompt states its mode, and every call to the client's code or systems is
approved by the person, because that approval is where the minimisation check below is seen
to hold ([agent mode](../tools/agent/README.md#agent-mode)).

## Checks on every option

Answered in writing, in the decision register, before access is granted. An open item means
access is not granted. Options 1, 3 and 4 use this list. Option 2 uses it and adds the
provider items in its own section.

1. **Which data can enter a model context.**
   - [ ] An inventory per input class: code, monitoring exports, alert rules, logs, traces,
         incident and ticket exports, captures, billing.
   - [ ] For each class, whether it can hold personal data or secrets, and what is done about
         it. Metric names, labels, alert and dashboard titles and query text are classes too.
         They are not treated as safe because they are structure rather than raw records.
   - [ ] Where each class actually lives. Incident and defect history is in the tracker, not
         the repository (backlog item 29). A class whose source is elsewhere is an owner
         question, not a search of the repository.
   - [ ] Minimisation: the agent reads only the paths and systems the stage lists. The stage
         inputs are cut to what the checks need: a window, a sample, the services in scope.
   - [ ] Classes that never enter a model context, named. Examples: request bodies, free-text
         fields, session tokens.
2. **Every path that can send data out, not only the model call.**
   - [ ] The model endpoint: where it runs, who operates it, and which region.
   - [ ] The agent tool: where it runs, what it logs, and what it sends besides model calls,
         including its own telemetry, usage reports and crash reports.
   - [ ] Plugins, MCP servers and any other component the tool is configured to call, and
         what each is allowed to send.
3. **Who decides the legal arrangement.**
   - [ ] The facts counsel needs, written down: who determines the purpose, who operates the
         model, which classes of data, which region, how long prompts and outputs are kept,
         and who is told of a breach, within what time. The legal role those facts amount to
         is the client's to name.
   - [ ] The agreement that records them: the statement of work's data handling section, a
         separate agreement, or both, and the date it was signed.
4. **How outputs are stored, and what may leave.**
   - [ ] Working files stay in the engagement repository and the scratch directory the setup
         names, in a store the client approved. Access is the same as for the inputs, no wider.
   - [ ] Outputs record that a value exists, not the value. Query text and windows are kept.
         Results that hold personal data are not.
   - [ ] Only material approved for version control is committed. As the
         [privacy checklist](../templates/privacy-checklist.md) splits them, a raw export stays
         out of version control and a sanitized extract is what may be committed. Restricted
         raw exports, captures, secrets and unsanitized session logs stay in approved storage
         outside git.
   - [ ] Retention and deletion cover every copy, not only the working directory: clones,
         backups, CI artifacts, caches, and the agent tool's session logs. A file that was
         committed is still in git history after it is deleted at the tip. Each copy is
         deleted or returned as the contract states, and the deletion is recorded. Deleting
         the file at the tip does not clear a history that should not have held it.
   - [ ] What is handed to the client is built from a list of the files that may leave:
         `tools/package.sh`, from the manifest's `deliver` lines and the two PDFs
         ([report.md](report.md#closing-the-report)). Scratch, raw exports, progress logs,
         review rounds and OS metadata (hidden files, `__MACOSX`) are not on that list, and the
         tool refuses them on any manifest line, report and evidence included, so they reach
         neither a file nor a PDF. It reads only what is committed, file by file: an ignored
         file does not exist for it, nothing it was not given is beside the PDF build, and the
         renderer loads no resource a source points at (an image, an SVG image, a style sheet,
         a URL): a source that asks for one stops the build.

## Four options

They are not exclusive. Option 2 combines with 3 or 4, and those combinations are often the
best fit. None of the four is the default. The choosing table at the end is the choice.

### 1. Self-hosted model inside the client's perimeter

**How it works.** The model runs on infrastructure the client controls, its own data centre or
its own cloud account, and the agent tool is pointed at that endpoint for model calls. A model
call then stays on the client's network. That does not, by itself, stop the agent tool, a
plugin, an MCP server or the tool's own telemetry from sending data elsewhere. Those paths are
the checks above, and they are still answered for this option.

| Pros | Cons |
|---|---|
| No model provider receives the prompts, when the endpoint really is the client's and the other paths are closed | The client builds and runs the hosting. That costs time and money before the assessment starts |
| Fits a client that allows no external model | A model the client can host may draft differently. The effect on the harness measures is recorded, not assumed away |
| The data's location is one the client already operates | The engagement depends on the client's platform team for capacity, for uptime, and for showing that the other paths are closed |

**When to use.** The client allows no external model, or it already runs a model it has
approved for this use. Masking (option 3) can sit in front as a second line.

### 2. Commercial model API, under a contract the client has accepted

**How it works.** The agent calls a commercial model API. The contract states the region, who
else processes the data, whether inputs and outputs are used to train models, and how long they
are kept, including zero where the provider offers it. What that contract is called, and which
party holds which role, is the legal arrangement in the checks above. It is not assumed here.

| Pros | Cons |
|---|---|
| No model to host, and often ready once the client has already accepted the provider | A party outside the client processes the prompts. It has to be named and contracted |
| The obligations are written down and can be re-read | Commitments differ by provider, plan and region. They are read in the contract, not taken from a web page |
| | The client's legal and security review can take longer than the assessment's first stage |

**When to use.** The client has already accepted this provider, the contract covers this use,
and the client would rather not host a model. It is not the choice for a client that wants the
data to stay inside its own network: that is option 1. It is not a claim that this API drafts
better than a model the client hosts, or that the harness measures then hold. Those measures
are defined in [agent-harness.md](agent-harness.md). On the one engagement measured, the share
of findings with a verdict that were accepted without change of substance was far below the
70% target.

**Provider checks, as well as the common list.**

- [ ] The provider, the plan and the region actually used, and the date the contract was read.
- [ ] Who else the provider uses for this plan and region, listed and accepted by the client.
- [ ] A written commitment that inputs and outputs are not used to train or improve models, on
      this plan and region, with any exception named, such as abuse monitoring or a legal hold.
- [ ] How long prompts and outputs are kept, and whether that can be zero.

### 3. Masking and redaction before anything is sent

**How it works.** A step between the client's sources and the agent masks or removes personal
data and secrets: names, e-mail addresses, identifiers, tokens, IP addresses, free text. The
agent sees the redacted copy. This is a control used with option 1 or 2. It is not a complete
arrangement on its own when data must not leave the client, because redaction misses things.

| Pros | Cons |
|---|---|
| Lowers what reaches the model, whichever model is used | Redaction misses things. Structured fields are caught more often than values inside free text and payloads |
| The redacted copy is the evidence of what was sent | Masked values can break the analysis. Correlation across services needs a stable pseudonym, not a blank |
| Reuses rules the privacy checklist already asks for | Building and testing the rules takes engineer days. An untested rule is a false comfort |

**When to use.** With option 2 when telemetry holds personal data, or with option 1 as a second
line. Not as the only control for data that must not leave the client.

### 4. Hybrid: structure to the model, raw records stay in the client's tools

**How it works.** The model is given structure rather than raw records: object inventories,
alert and dashboard definitions, metric names and labels, counts and rates over a window,
error-class distributions. Raw logs, traces and records stay in the client's tools. Structure
is not assumed to be safe. Names, labels, titles and query text go through the inventory in
check 1, and a class that holds personal data or a secret is masked or held back.

When a check needs a raw fragment, the agent asks for it by name and by window. A person, or a
tool that runs on the client's side, runs the query. Before the fragment enters a model context,
a person checks that it is the fragment asked for: the same window, no wider result, and nothing
from a class that must not be sent. The decision register records what was passed, the query and
the window, not the personal data. An unchecked fragment is not sent.

| Pros | Cons |
|---|---|
| Much of the inventory, gap and maturity work can be done from structure and aggregates, once those have been checked | Slower. Each fragment is a request and a wait. That wait is person waiting time, recorded apart from agent elapsed time ([agent time](../tools/harness-metrics.md#agent-time)) |
| What reaches the model is listed | Needs a person or a client-side tool to run the query, and a person to check the fragment |
| Each fragment that is sent has a query and a window | Findings that rest on code paths or payloads need more fragments, or a person |

**When to use.** Raw telemetry is sensitive, and its structure, once checked, is not. Often
with option 2 for the model and option 3 on the fragments.

## Choosing

| The client... | Start with |
|---|---|
| Allows no external model | 1, and 3 as a second line when the estate holds personal data in what the model will see |
| Has accepted a named provider and its contract for this use | 2, and 3 where a class holds personal data |
| Has accepted a provider, but raw telemetry is not to leave its tools | 2 with 4. Fragments still go through the check in option 4 |
| Has no answer before access would be granted | No agent route yet. People run the stages until an option is agreed |

Whichever is chosen, the harness measures are read as
[agent-harness.md](agent-harness.md) defines them. A different model, or heavy redaction, can
change the share of drafts accepted. That share is recorded together with the model identifier
and version, the agent configuration, and the data-handling option in force, so a later
comparison can be reproduced. It is not assumed to hold because a commercial API was used, and
on the engagement measured so far it did not meet the target. A review prepared with an
assistant is not an independent check of that share: the measure splits it out and reports
the target with the class of review it was read from. Agent elapsed time and person waiting time are recorded apart
([agent time](../tools/harness-metrics.md#agent-time)). Until the quality targets hold on two engagements, every
stage runs as a draft to compare against, and people write the findings.
