# Owner questions

A written questionnaire for decisions only the owner or the client can make (roles and the
decision register: [records.md](../method/records.md)). The agent, or the
lead, gathers the open questions of a stage into one batch; the owner answers in writing; each
answer is recorded in the decision register before any document cites it. A written answer is
the evidence of the decision, so the batch replaces the "we agreed in the call" that nobody can
find later.

The file is the engagement's one questionnaire, shared by both assessment types. Each batch is
appended below the earlier ones; the file is never recreated, and earlier batches, their answers
and their `Q-` ids stay. The `Q-` ids run in one sequence for the engagement, across both
types, and are never reused or renumbered. The agent adds each new question that blocks a
stage to `questions` in `engagement-state.yml`, unanswered; it does not change a recorded
answer, a decision or an existing `blocks`, which only the lead does.

**Rework.** When a stage is returned and reworked, its own open questions may be reworded in
place: a clearer wording of the same decision, with the same candidates and the same `blocks`,
keeps the `Q-` id. A change of substance (another decision, other candidates) or of what it
blocks is a new question with a new `Q-` id; the old one stays, and the agent lists it at
hand-over for the lead to withdraw or keep. An answered question, and any question of another
stage or type, is not touched. The hand-over lists every question whose record in
`engagement-state.yml` the lead must add or update, since `tools/stagegate.py` reads `blocks`
and `answer_ref` from there, not from this file.

**Withdrawn.** A question that rework makes unnecessary is withdrawn by the lead, never
answered for it: its row and id stay, the Answer reads *withdrawn*, and the Decision column
names the decision-register id that withdrew it. The lead empties its `blocks` in
`engagement-state.yml`, so it blocks nothing; no answer is invented to close it.

**Superseded.** A question asked wrongly, once answered, is not reworded or deleted: the lead
asks a new question with a new `Q-` id, records the decision to replace it in the decision
register, and marks the old one. Its row stays: the Answer cell reads `[original answer];
superseded by Q-..` (an open question: `superseded by Q-..`), and the Decision cell reads
`[D- id of the answer]; replacement [D- id]` (an open question: `replacement [D- id]`). The
replacement decision names both questions. In `engagement-state.yml` the old question gets
`superseded_by` and `superseded_ref`, and is frozen; it blocks nothing, and its answer is no
longer current, once the question that replaces it is answered
([stagegate.md](../tools/stagegate.md#replacing-a-question)).

**Answered, not recorded.** A row with a substantive answer (not a placeholder or a pending
mark) and no `D-` id in Decision is answered but not recorded (rule 7). Nothing cites it; the lead reconciles it, recording the
decision or asking again, before the report is closed.

Use it for:

- **the intake**, alongside the [intake questionnaire](intake-questionnaire.md): the questions
  that decide scope and owners, not the data requests;
- **a stage's open questions**, at every hand-over, stage 6 included (the names of journeys and
  functions, what success means, an SLO target, who owns an alert, who decides a card): a
  question asked only inside a stage report is not asked;
- **the verdict batch** after stage 4: the findings re-checked so far, each waiting on one of
  the five verdicts in [finding.md](finding.md).

## Rules for the batch

1. **Plain words.** The owner is not expected to know the kit's terms or read the evidence
   bundle. One decision per question; a question that hides two is split.
2. **Asked from the registers, not the report.** Before a question goes in, its id is looked up
   in the decision register and the facts ledger. One already decided is not asked again: the
   report text that still calls it open is corrected instead.
3. **Say what it blocks.** Each question names the stage, finding or document that waits on
   it. A question that blocks nothing is not sent. The stage it blocks is the first one that
   cannot start without the answer, which is often not the next: the next stage drafts around
   an open question, with its candidates. `blocks:` in `engagement-state.yml` lists that stage;
   while the question is open, `tools/stagegate.py check` refuses to start it and the lint
   refuses its confirmation (G10). In the SRE worked example
   ([owner questions](../sre/example/agent/owner-questions.md)), the stage 1 questions on a
   tier, the restore targets and the rollout block stage 3, not stage 2: stage 2 drafts the
   targets around them and the owners answer at its targets review; stage 3 measures the
   current state against the answers. Listing stage 2 would have held up the stage that
   prepares the targets the owner chooses from.
4. **Candidates are marked as candidates.** List the answers the evidence allows, each with
   what it rests on, and always leave room for another answer. Each candidate names exactly one
   recommendation card or one record; a candidate that merges two is split. The agent never
   marks one as chosen; a recommendation is labelled as the lead's.
5. **Shown in the conversation too.** The agent hands a batch over inline as well as in this
   file: per item its claim, its basis and the options, then a one-line answer template
   (`Q-07: B; Q-08: 4 hours; F-012: confirmed`).
6. **One batch per stage.** A stage hands over all its open questions as one batch, however
   many: the stage sets the size, not a count. A batch is not split to stay short, and a
   question is not held back for a later one. Order it by what it blocks, nearest first, and
   group it by addressee, so each owner answers their own part. A long batch is checked
   against rules 1 to 3 (one decision each, not already decided, blocks something), not cut.
   Besides the stage batches there are the intake batch and the verdict batch.
7. **The answer is checked, then recorded before it is used.** The lead reads each answer
   against the earlier decisions on the same cards and targets and against the confirmed
   targets; an answer that conflicts is asked again, not recorded. The lead copies it into the
   decision register with the date and who decided, then writes the register id into the batch
   and into `engagement-state.yml` (`questions[].answer_ref`, and `answered_by: {name, role}`,
   who answered and as owner, lead or delegate; `on_behalf_of` when it was for someone else).
   When the lead or a delegate answered, `tools/stagegate.py` warns (W03) and the answer is not
   the client's: the summary states that targets and verdicts are not yet the client's. An
   answer relayed by someone else is confirmed with the owner in writing first.
8. **No answer is not an answer.** A question left open stays open; what depends on it stays
   marked as waiting. A reminder is shorter than the question: "a word per line is enough".

## Questions

Batch: [stage or occasion] · sent [YYYY-MM-DD] to [owner role] · answers by [YYYY-MM-DD]

| Q | Question | Blocks | Candidates (none chosen) | Rests on | Answer | Decided by, date | Decision |
|---|---|---|---|---|---|---|---|
| [Q-01] | [one decision, in plain words] | [stage N, F-012, a document] | (a) [one card or record, e.g. REC-004] · (b) [another single card or record] · (c) another answer | [E- ids, file:line, or "not checked"] | [the owner's words] | [role, YYYY-MM-DD] | [D- id] |

## Verdict batch (after stage 4)

The owner sets one verdict per finding: confirmed, disputed, refuted, inconclusive or resolved
([finding.md](finding.md), "Verdicts"). The re-check result is evidence; it sets no verdict by
itself.

| Finding | The claim, in one line, with its window | Re-check | Reading (a recommendation) | Verdict | Decided by, date | Decision |
|---|---|---|---|---|---|---|
| [F-012] | [claim, window, scope] | [E- id: reproduced / did not reproduce / not re-run] | [the lead's reading, marked as such] | [one of five] | [role, YYYY-MM-DD] | [D- id] |
