# Rule: progress log

*Applies to every stage. N is the stage's number.*

Keep `progress/stage-N.md` in the engagement repository while you work, so a person sees
where the stage is without asking. Each round opens with a round line holding the gate check's
result, then the plan: the steps, numbered. Then a line when a step starts and ends,
one per commit with its hash, one when you wait for a person and resume, and one when you stop:

```
2027-01-18
14:05 round 1 — started; gate: may start
14:06 plan — 3 steps: 1 sources, 2 functions, 3 lint
14:31 step 1/3 sources — done
14:32 step 2/3 functions — blocked: no capture for J3 (Q-04)
14:40 commit 3f2a1c9 — functions J1, J2
14:41 waiting — approval of a query
14:50 resumed
```

A later round, after a review, return or answer, is `resumed`. Append, never rewrite. Times
are UTC from the clock (`date -u`), with a date line when the day changes; an estimated
time is corrected by an appended note. The log is committed with the stage's output.

**Before handing over:** the progress log ends with the last step done and the last commit.
