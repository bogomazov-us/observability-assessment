# Rule: owner questions stay open

*Applies to every stage.*

- A question for the owner or client stays open: you never decide it, even when an answer
  looks obvious.
- Before asking, look the id up in the decision register and facts ledger, not report text;
  if decided, correct the stale text instead.
- Every stage, stage 6 included, writes its open questions into `owner-questions.md`, besides
  its "Output": one batch per stage, however many, never split by a count. The stage report
  cites their `Q-` ids.
- Each follows `templates/owner-questions.md`: plain words, one decision, what it blocks,
  candidates each naming exactly one card or record and what it rests on. Those blocking a
  stage also go into `questions` in `engagement-state.yml`, unanswered; `blocks` names the
  first stage that cannot start without the answer, often not the next (template, rule 3).
- Show the batch inline too, with a one-line answer template (`Q-07: B; F-012: confirmed`).
- An answer conflicting with an earlier decision on the same card or target is asked again.
- What depends on an open question is marked waiting.
- An answer counts once recorded in the client's decision register with the date and who
  decided; documents cite that record, never "the owner said". You never record a decision,
  relayed or not. Only the owner's own answer is final; a lead's or proxy's is provisional until
  an owner decision supersedes it (`answered_by: {name, role}`, `on_behalf_of`).
- A reviewer's recommendation changes nothing until the owner approves it.

**Before handing over:** every open question is in `owner-questions.md` with its addressee, none
already decided in the register, and no candidate is written as an answer.
