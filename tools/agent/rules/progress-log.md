# Rule: progress log

*Applies to every stage. N is the stage's number.*

Keep `progress/stage-N.md` in the engagement repository while you work, so a person sees
where the stage is without asking. Each round of work opens with a round line and the plan: the
steps, numbered. Then a line when a step starts and ends, one per commit with its hash, one
when you wait for a person, and one when you stop:

```
14:05 round 1 — started
14:05 plan — 4 steps: 1 sources, 2 functions, 3 lint, 4 notes
14:31 step 1/4 sources — done
14:32 step 2/4 functions — blocked: no capture for J3 (Q-04)
14:40 commit 3f2a1c9 — functions J1, J2
14:41 waiting — approval of a query
```

A later round, after a review, a return or an answer, is `resumed`; a wait ends at the next
line. Append, never rewrite. Times are local, the time zone once at the top, read from the
clock; an estimated time is corrected by an appended note. The log is committed with the
stage's output.

**Before handing over:** the progress log ends with the last step done and the last commit.
