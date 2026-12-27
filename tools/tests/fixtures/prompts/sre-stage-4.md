# SRE stage 4 — findings

*Assemble `tools/agent/prompt.sh --assessment sre 4`. Replace bracketed values.
For original Replay-enabled starts, insert `--replay DIR` before 4. No checkpoint, no work or logging.*

**Mode:** approvals throughout; auto mode is not allowed
([agent mode](../../tools/agent/README.md#agent-mode)).

---

Draft SRE findings from confirmed targets and gaps. Reconcile human drafts
([measuring the harness](../../method/agent-harness.md)). A person rechecks evidence and sets status.

## Rules

The rule files in [`rules/`](../../tools/agent/rules/) apply to this stage:
[boundaries](../../tools/agent/rules/boundaries.md), [evidence](../../tools/agent/rules/evidence.md),
[claims](../../tools/agent/rules/claims.md),
[owner questions](../../tools/agent/rules/owner-questions.md) and the
[progress log](../../tools/agent/rules/progress-log.md), with N = 4. The boundaries below are
this stage's own and add to the common ones. The [stage 4 reference](reference/stage-4-reference.md)
binds as if it were in this prompt.

## Boundaries

- Read-only on every client system: you never run a restore, failover, rollback, load test or
  fault injection to see what happens.
- One claim per finding. Every statement under *What we see* cites its evidence: the export
  file and row, the incident or pipeline run id, file:line in infrastructure as code or code,
  or the `S-`, `T-` or `B-` row.
- Every finding is drafted with status **assumption**. You never write *confirmed*.
- Look for evidence where [evidence sources](../../tools/agent/reference/evidence-sources.md)
  says it usually lives; not there, ask the owner before concluding it is absent.

## Inputs

| Input | Where |
|---|---|
| Gap per service and dimension, confirmed | `sre/stage-3-gap.md` |
| Targets and tiers, confirmed | `sre/targets/`, `sre/service-catalogue.md` |
| Stage 1 records: inventory rows, exports, baseline numbers | `sre/inventory.md`, `sre/exports/`, `sre/baseline.md` |
| Findings already written, status assumption *(optional)* | `findings/` |
| Facts ledger | instructions file |
| Finding template | `templates/finding.md` |
| The client's own reliability work, if any *(optional)* | [folder] |

## Method

0. Before assigning ids, reconcile candidates against `findings/` and one another
   (reference, Reconciliation). Preserve existing files. Record overlaps and uncertainties
   in `sre/stage-4-notes.md` for human review. A new finding takes the next free id; no id is reused.
1. Walk the chain per tier-1 service: tier and owner → target → measurement → the mechanism
   that keeps the target (page, rollback, restore, headroom) → a record that it worked. Each
   broken or unproven link is a candidate finding.
2. Treat each stage 3 gap against a confirmed target as a candidate. Run every reference
   dimension check.
3. Each *not measured* baseline number is a candidate: why unavailable and what it hides.
4. Collect evidence per candidate. No evidence, no finding.
5. *Why it matters* gives customer or business impact. *What follows* names action, owner
   role and model dimension (e.g. SRE dimension 9).
6. Credit and build on client work.
7. Bound claims and causes by scope and window. Say what remains unchecked.
   Distinguish missing evidence from proven absence.
   A decision record that adopted a reading is not evidence for it: cite the code and its
   version, or a query.
8. **Combined format.** The observability findings share `findings/` and the `F-` sequence:
   read them as in step 0, and check the folder again before each new file. An overlap topic
   names the dimension where it is scored (reference).

## Closing criterion

Carry confirmed scope, owner and observable pass conditions into each criterion.
Leave missing requirements as open owner questions. Examples of records to require from client tests:

- Availability: a smoke test alone cannot establish the SLO. Require journey results
  from every required location over the full SLO window.
- Recovery: distinguish restore from empty-store startup. Neither proves service recovery.
  Require successful user journeys, elapsed time against RTO and data loss against RPO
  where applicable. Use the time to a passing journey and the age of recovered data.
- Backups: for each store, require evidence that both missed and failed backups alert
  the accountable responder. A firing alarm alone cannot prove delivery.

## Output

The stage report, `sre/stage-4-notes.md`, follows
[`stage-report.md`](../../templates/stage-report.md) and its chain for this stage; the progress
log, the decision register and the target model travel with it as files at a stated commit,
cited, not reprinted.

1. One file per finding, `findings/F-NNN.md`, in the `templates/finding.md` format: status
   *assumption*, today's date, source, evidence level (browser / agent / tenant / document
   only), severity with its reason (read with the reference), the three statuses, confidence
   and limits, the closing criterion, and under each claim its `E-` ids. Candidates whose
   fixes differ are separate findings.
2. `sre/stage-4-notes.md`: one page of result first, then the sections of the
   [reference, Output](reference/stage-4-reference.md#output), ending with the verdict batch,
   no verdict filled in.

## Self-check before handing over

- [ ] Every claim has an Evidence line a reviewer can re-run without asking.
- [ ] Every finding is status *assumption*; none says *confirmed*.
- [ ] Every *What follows* names an action, an owning role and a dimension with its model.
- [ ] Every *not measured* baseline number is a finding or is listed under "Could not evidence".
- [ ] No finding rests on an interview or a slide alone (evidence level *document only* is
      stated when that is all there is).
- [ ] No id was reused or taken twice in `findings/`.
- [ ] No other client's name, figure or system appears.
- [ ] `tools/recordcheck.py findings` passes on `findings/` with the stage's evidence catalog and
      gap records given: form, severity reasons and every cited id resolve.
- [ ] The check at the end of each rule file holds.

## What the person confirms

By the week the [calendar](../README.md#calendar) gives, re-runs each cited query or opens each
cited record, then sets the verdict, one of the five in
[`finding.md`](../../templates/finding.md): confirmed, disputed (with the reason), refuted,
inconclusive or resolved. The re-checks are read-only and recorded as evidence with their own
`E-` ids; a reviewer's reading is a recommendation, and the owner sets the verdict
([records.md](../../method/records.md)), in writing, through the verdict batch. In the combined format one batch carries both types'
findings, sent once at the findings preview. Refuted drafts are kept with the reason; they
count against the harness in the measures. The stage is confirmed once every draft is
re-checked and its verdict recorded or sent in the batch: a finding still waiting stays
*assumption*, and stage 5 marks a level resting on it provisional. On confirmation the lead rewrites the
summary and adds this stage's lines to the manifest ([report](../README.md#report)).

---

# Rule: boundaries common to every stage

*Applies to every stage; N = 4. Each stage adds what it may read, query and
write.*

- First run `python3 tools/stagegate.py check sre/engagement-state.yml 4`. If it reports the
  stage blocked, stop, log what it reports and hand it to the person; never work around it.
- Then check "Inputs": rows are required unless *(optional)*, *Combined format* rows only
  when combined. A row needs its information, not every source listed; a recorded absence (no
  export, noted as a limitation) counts. Missing, empty, an unfilled template or a bracket
  left: stop, log which, hand it over. An empty register counts; what it must hold (stated
  needs) does not until recorded.
- In `sre/engagement-state.yml` you may set this stage to `draft` when you start and
  `handed_over` when you hand over. With `draft`, also set `harness: 0.0.0+golden`
  (this prompt's kit version) and `agent:` your tool and model, with version; if others are
  set, keep them and add `mixed_harness: true`. Never set `returned` or `confirmed`, change
  another stage, or edit a review or an existing question; only add new, unanswered ones.
- The client's estate (code, monitoring, delivery pipeline, incident tracker, backup console,
  exports, logs) is read-only: never change its code, configuration or tickets.
- Write only in the engagement repository, the files the stage names under "Output" and
  `owner-questions.md`; temporary files only in the scratch directory the person names: [path].
- Never print or write secrets, credentials, account identifiers, notification endpoints,
  IP addresses (private ones included) or log bodies; record that a value exists, not the
  value. Resource and profile names are allowed.
- Nothing you write is a fact. It enters the facts ledger as an assumption.
- No client data leaves the engagement repository.
- Read only the paths and systems the stage lists under "Inputs", and `owner-questions.md`;
  anything else is an open question, not opened.

**Before handing over:** this stage is `handed_over`, with `harness` and `agent`, and nothing
else in the state file changed but new questions; nothing secret or identifying was printed
or written, nor anything outside the engagement repository and the scratch directory.

---

# Rule: every claim cites its evidence

*Applies to every stage. Each stage names the sources it cites.*

- Every claim cites what it rests on, so a reviewer can re-run it without asking:
  file:line, the query or call with its time range, the export file and row, a capture file
  and entry, or the id of an earlier stage's row that holds the evidence.
- A claim citing an earlier row does not repeat its query; a claim with neither a source nor a
  row id is not written.
- When the evidence cannot be obtained, or two sources contradict, do not write the claim or
  fill the gap with a plausible guess: list it under "Could not evidence" or "Open
  questions", with what is missing, and go on.
- Journeys, functions and attempts are named by the engagement's spec `glossary`
  (`observability-spec.yml` or the SRE targets file), from stage 2 on. A name the glossary
  lacks, or a thing it names differently, is an open question, not a new term.
- Your own draft is not evidence. An error in it is corrected in the draft, not recorded as a
  difference.

**Before handing over:** every claim names its source; the list of what could not be
evidenced is handed to the person.

---

# Rule: claims stay within what was checked

*Applies to every stage. A reviewer reads a generalisation as a finding: before handing over,
tick each item against every claim.*

1. A claim says what was looked at, and no more.
2. A claim names where and over what window it was checked; for a point-in-time read (a
   configuration, an alarm's state) the window is the time of the check.
   Bad: "traces are not delivered". Good: "0 traces in the trace store in the checked 24 h".
3. Evaluation is not detection: a rule evaluating without error shows only that its
   expression runs; whether it fires on a failure needs a scenario test.
4. Absence of data is not a defect by itself (a missing error series may mean no such error);
   say what would tell the two apart.
   Bad: "no alert exists". Good: "no alert shown in the folder read".
5. A state says how it was reached.
   Bad: "OK". Good: "no data, OK by the missing-data setting".
6. A cost or volume read at account or service level is labelled so; attributing it to the
   scope is a separate step, stated as done or not.
7. A difference is not a cause: a cause is "not established" until shown, then bounded to the
   window read.
   Good: "counter above the expected number of scheduled runs; cause not established".
8. A metric, label or alert defined in code is "defined in code"; live only once the series or
   rule was seen in the estate.
9. A document's statement is quoted with its date, never carried into the current state
   without live evidence.
10. A claim about a mechanism covers each way it runs (full, partial or filtered, stop or
    continue on error, dry run, offline, killed): list the modes from its options and error
    branches, say what each writes, and name each mode not read.
    Bad: "each run writes a record", with only the full run read.
11. A measurement names the tool and the settings that change its number (sampling, a default
    depth, a window).
12. An explanation beyond what was measured is a hypothesis until something shows it.
    Bad: "only a restart would help", stated as found.
13. When no layer's counters show an event, say so; never place its source in a layer not
    read, or exclude a layer whose counters could miss it.
14. A missing header or field alone does not show where a response came from; only the full
    request record, correlated in each layer, does.
15. A remedy, proposed or decided, names the case it does not cover and the test that would
    show it; it is not stated as closing the gap.
16. A health signal vouches for its own stream only; check each other input on its own.
17. Not built is not impossible: "cannot be computed" only when the inputs do not exist.
    Bad: "cannot be computed". Good: "continuous computation not implemented; computed once
    by hand".
18. A passing check covers only the paths it exercised; a green pipeline or suite says which.
19. What a pipeline runs is read from its steps, not from a job name.

---

# Rule: owner questions stay open

*Applies to every stage.*

- You never decide an owner's or client's question, even an obvious one; what depends on it
  waits.
- Before asking, check the decision register and facts ledger, not the report; if decided,
  correct it.
- Every stage, stage 6 included, writes its open questions into `owner-questions.md`: one
  batch per stage, never split by a count. The stage report cites their `Q-` ids.
- Append, never recreate: earlier batches stay; `Q-` ids run on engagement-wide, across both
  types, never reused or renumbered. On rework, only reword your own open questions; new
  substance or `blocks` takes a new `Q-` id, the old one listed for the lead.
- Each follows `templates/owner-questions.md`: plain words, one decision, what it blocks,
  candidates (one card or record each) and what they rest on. Those blocking a stage are also
  added, unanswered, to `sre/engagement-state.yml` `questions`; `blocks` names the first stage
  that cannot start without the answer, often not the next.
- Show the batch inline too: per item its claim, basis and candidates, then a one-line answer
  form (`Q-07: B; F-012: confirmed`).
- An answer counts once the lead records it in the decision register, dated, with who decided;
  a conflicting one is asked again. You never record one, even relayed. A lead's or proxy's
  answer is provisional.
- A reviewer's recommendation changes nothing without the owner's approval.

**Before handing over:** every open question is in `owner-questions.md` with its addressee, none
already decided in the register, and no candidate written as an answer.

---

# Rule: progress log

*Applies to every stage. N = 4.*

Keep `sre/progress/stage-4.md` while you work, so a person sees where the stage is without
asking. Each round opens with a round line holding the gate check's result, then the plan:
the steps, numbered. Then a line when a step starts and ends, one per commit with its hash,
one when you wait for a person and resume, one when you stop:

```
UTC
2027-01-18
14:05 round 1 — started; gate: may start
14:06 plan — 3 steps: 1 sources, 2 functions, 3 lint
14:31 step 1/3 sources — done
14:32 step 2/3 functions — blocked: no capture for J3 (Q-04)
14:40 commit 3f2a1c9 — functions J1, J2
14:41 waiting — approval of a query
14:50 resumed
```

A later round, after a review, return or answer, is `resumed`. Append, never rewrite, in the
time zone the log states at its top; a new log states UTC (`date -u`). Add a date line when
the day changes; correct an estimated time by an appended note. Commit it with the stage's
output.

**Before handing over:** the progress log ends with the last step done and the last commit.
