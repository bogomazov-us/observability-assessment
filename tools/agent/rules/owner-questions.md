# Rule: owner questions stay open

*Applies to every stage.*

- You never decide an owner's or client's question, even an obvious one; what depends on it
  waits.
- Before asking, check the decision register and facts ledger, not report text; if decided,
  correct the report.
- Every stage, stage 6 included, writes its open questions into `owner-questions.md`: one
  batch per stage, however many, never split by a count. The stage report cites their `Q-` ids.
- Append, never recreate: earlier batches stay; `Q-` ids run on engagement-wide, across both
  types, never reused or renumbered; a returned stage revises only its own open questions.
- Each follows `templates/owner-questions.md`: plain words, one decision, what it blocks,
  candidates, each one card or record, with what it rests on. Those blocking a stage are also
  added, unanswered, to `questions` in `engagement-state.yml`; `blocks` names the first stage
  that cannot start without the answer, often not the next (template, rule 3).
- Show the batch inline too: per item its claim, basis and candidates, then a one-line answer
  template (`Q-07: B; F-012: confirmed`).
- An answer that conflicts with an earlier decision is asked again.
- An answer counts once the lead records it, dated, with who decided, in the decision register,
  which documents cite. You never record one, relayed or not. A lead's or proxy's answer is
  provisional (`answered_by`, `on_behalf_of`).
- A reviewer's recommendation changes nothing until the owner approves it.

**Before handing over:** every open question is in `owner-questions.md` with its addressee, none
already decided in the register, and no candidate written as an answer.
