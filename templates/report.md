# Assessment report — summary chapter

The first chapter of the assessment report (`summary.md`); the stage chapters follow it
([one report](../method/report.md#one-report-for-the-whole-assessment)). It carries only what no
chapter does, in five pages at most: the first page answers the buyer's question, the last asks
for a decision; once accepted, the hand-over follows it.

- **Current, not history.** The summary always states the current position of every decision,
  finding and card it names. The stage chapters are history: a status a later decision
  superseded is not rewritten there; the chapter gets a dated note at its top, "Later
  (YYYY-MM-DD): D-14 closed this; see the summary."
- **A decision is cited with its record:** "D-12", "ADR-007 item 3", never a bare "item 3" or
  "the decision", in the summary and in every chapter. A bare reference is misread by anyone
  checking the text against the register.
- **Closing and acceptance** follow [Closing the report](../method/report.md#closing-the-report).
- **Targets and verdicts.** When an owner answer is still provisional (given by the lead, or
  by someone on an owner's behalf), the line below reads "not yet the client's". A stage marked `acting_as_owner` is history: name it,
  and it does not by itself keep that line. The lead confirming a stage as lead is not that
  warning.
- **Checked.** The four header lines below are read against the engagement state by
  `tools/stagegate.py summary` (G21), and `tools/assessment-pdf.sh` does not build unless the
  check ran and passed. Each line holds one value, once. Stages accepted reads `none`, `1` or
  `1–N`; in a combined engagement `observability 1–N, SRE 1–M`. Document status reads `draft`
  until the acceptance state is accepted, then `accepted by NAME[, TITLE] on YYYY-MM-DD (REF)`
  as the acceptance record has it: NAME is its `by.name`. The title is optional and is not
  checked against `by.role`.
- **A section not yet written** carries one mark, `<!-- pending: stage N -->` (or
  `stages N–M`; in a combined engagement `pending: SRE stage N` or `observability stage N`),
  and no other wording. Once that stage is confirmed the mark is a G21 error: the section is
  written from the stage. From ready for delivery on, the summary has no comment and no
  bracketed placeholder left. The check reads marks and brackets, not prose: whether section 1
  still says what section 8 asks is the lead's read.
- **Acceptance state.** The acceptance line names the engagement state's `acceptance.state`:
  technically complete, validated by the client's owners, ready for delivery, or accepted.
  When the state is unset, the line reads "not yet technically complete". That phrase is not
  a state in the file. The line is not the stage status, and it is not access agreed. The
  summary does not say accepted while the state is an earlier one.

```markdown
# [Observability | SRE | Observability and SRE] assessment — summary

Project: [name] · Version: [commit] · Date: [date] · Stages accepted: [1–N] ·
Document status: draft | accepted by [name][, title] on [YYYY-MM-DD] ([D- id])
Targets and verdicts: the client's | not yet the client's
Acceptance: not yet technically complete | technically complete | validated by the client's owners | ready for delivery | accepted

## 1. Answer
[The buyer's question in their words, and the answer, in the format they asked for; the three
findings that matter; maturity at a glance ("you are here"); the decision we ask for.]

## 2. Context
[What the client asked, in their words; interviews by stream and count; dependencies; what this
data cannot tell us. Scope and method are in each chapter.]

## 3. Answers to the client's key questions
[A section per question, citing the chapter and the ids that carry it.]

## 4. Maturity by dimension
[The stage 5 profile; per dimension: Highlights / Keep an eye on / Lowlights. Combined
format: a profile per type.]

### Diagnostic traceability (Observability, when in scope)

[As of date, agreed critical functions, verified count / total, unknown scope or
no critical functions where applicable. Name the missing links, their owners and
next checks. Separate observed service health from readiness to respond.]

| Journey and function | Signal and SLI | Threshold and window | Failure and suspected dependency | Business / technical / on-call owners | Route, runbook and drill evidence | Gap and next check |
|---|---|---|---|---|---|---|
| [IDs] | [source, good / valid] | [limit, window, floor] | [code, context, dependency] | [roles] | [delivery, acknowledgement, date] | [action and owner] |

### Baseline numbers (SRE: required)
[From `sre/baseline.md`, one row per `B-` id; a number the data cannot support reads
*not measured* with the reason. Incidents per severity; time to detect and to recover;
recurrence share; deployment frequency, change lead time, change failure rate, failed
deployment recovery time; deployment rework rate when the export allows; pages per shift and
off-hours share; actionable alert share against the client's target (it has no default).]

| ID | Number | Value | n | Method | Window | Source |
|---|---|---|---|---|---|---|

## 5. Recommendations and roadmap
[The `REC-` cards of stage 6 in their order, impact over effort. Golden journey proof (full
format): what was instrumented, what it showed. The roadmap in brief: quick-fix hardening →
adoption → evolution, in sequence with effort ranges (dates once the executor is known), milestones per `roadmap.md`.]

## 6. Business impact
[What becomes detectable, how fast, and what it is worth where data allows.]

## 7. Changes
| Version | Stage or change | Date |
|---|---|---|

## 8. Decision requested
[On a page of its own: the decision in one sentence; the options if there are several; who
decides; by when.]

## 9. Hand-over (at acceptance)
[What happens next, so the owner does not have to ask. Built from the decision register and the
roadmap, not from the text above.]

### Open decisions
| D- or Q- id | Decision needed | Decider | By when |
|---|---|---|---|

### Decided, not yet scheduled
| W- id | Work, and the D- id it delivers | Owner (named person) | Next step |
|---|---|---|---|

### Only the client can do
[The assessment is read-only: every change to the client's code, configuration, tickets and
rota is the client's. List each, with its owner. Optionally the `W-` items are filed as tickets
in the client's tracker by the client, and their keys added to the table above.]
```

## Recommendation card

Stage 6 writes one per `REC-`.

| REC-NNN | Linked findings | Effort S/M/L | Impact H/M/L |
|---|---|---|---|

- **Owner.** A named person on the client side, as "Name, role". Until one is named: the role
  and the open owner question that asks who owns this card ("Who owns REC-05?"), citing its id
  ("Head of e-commerce (Q-05)"). `tools/recordcheck.py cards` fails a role alone (RC10).
- **Description.** What and why.
- **Implementation steps.** 3–6 steps with owners.
- **Metric.**

| Metric | Current | Target |
|---|---|---|
| e.g. share of tier-1 calls linked end to end in a controlled run | none | 95 % |

A stage 6 with no card writes, in place of the cards, `**No recommendation cards.**` and why on
the same line.
