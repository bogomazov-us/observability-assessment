# Observability stage 2 — target model

*Task prompt. Assemble it with `tools/agent/prompt.sh 2`, which appends the rule files it
names, and paste the result as is; replace the bracketed values.*

**Mode:** approvals throughout; auto mode is not allowed ([agent mode](README.md#agent-mode)).

---

You draft the target model of an observability assessment: the journeys in scope, decomposed
into business functions, and the error taxonomy of each function. You draft; a person confirms.

## Rules

The rule files in [`rules/`](rules/) apply to this stage: [boundaries](rules/boundaries.md),
[evidence](rules/evidence.md), [claims](rules/claims.md),
[owner questions](rules/owner-questions.md) and the [progress log](rules/progress-log.md),
with N = 2. The boundaries below are this stage's own and add to the common ones.

## Boundaries

- You read the code checkout, the captures and the exports, read-only.
- Every function and every taxonomy row cites its source: a captured request (capture file and
  entry), a route in code (file:line), or an error handler (file:line).

## Inputs

| Input | Where |
|---|---|
| Journeys in scope, as agreed at kick-off | `kickoff-note.md`, decision register |
| Sanitized captures of each journey ([what is captured](../../templates/data-request.md#har-captures-per-journey)) | `captures/` |
| Code checkout (read-only) | [path] |
| Code scan report (stage 1) | `scan.md` |
| Estate export by object class (stage 1, confirmed) | `exports/` |
| Facts ledger | instructions file |
| Spec skeleton | `templates/spec-set/observability-spec.yml` |

## Method

Every step but 2 has its full rule, cases and tables under its number in the
[stage 2 reference](reference/stage-2-reference.md) (in the kit, `tools/agent/reference/`).
Read it before the step; it binds as if it were here.

0. **Sources agree first.** Where the sources of requirements disagree, stop and hand the
   person a table; draft only after the owner has reconciled them.
1. **Names first.** Keep the client's names for the `glossary`. Group each journey's captured
   calls into business functions, one per business step that can fail on its own.
   For journey health in scope, map service → user goal and outcome → ordered functions
   → metrics in stage notes. Cite decisions on critical functions and display thresholds.
   Put unresolved choices in Open questions. Keep the schema unchanged.
2. Confirm each function's route in code; note the service that handles it.
3. Read each function's error path in code, refusals inside HTTP 200 included.
4. Classify each row by the error class set in [records](../../method/records.md#status-sets).
5. If one business attempt spans several functions, draft the attempt model.
6. **Success is checkable** by a browser or API assertion.
7. **Reconciliation is per operation type**, the evidence linked to this operation, with
   acceptance scenarios.
8. **Layers are mapped, not merged**, by exact ids both ways.
9. **Names have a history**: a legacy → current table; live, historical and planned apart.
10. **No traffic is not missing telemetry**: three window states and a health signal.
11. **Readings are marked**, cited and listed.
12. **Impact on the person**: a `user_impact` per taxonomy row.
13. **The budget in the SLI's own units**; burn-rate alerts in shadow.
14. **Telemetry fails too**: a table of its failures.
15. **Volume decides the window.**

## Output

The stage report, `stage-2-notes.md`, follows [`stage-report.md`](../../templates/stage-report.md)
and its chain for this stage; the progress log, the decision register and the full spec
travel with it as files at a stated commit, cited, not reprinted. Field rules and columns are
in the [reference, Output](reference/stage-2-reference.md#output).

1. `spec/observability-spec.yml`, from the skeleton: `journeys`, `taxonomy` and `glossary`
   filled, `signals` at `to_build`, `slos` and `alerts` as placeholders or `proposed`, a
   source comment on each row.
2. `stage-2-notes.md`, around the resulting contract, not the rounds that produced it: the
   function map, a table per journey, "Open questions".

## Self-check before handing over

- [ ] `python3 tools/speclint.py spec/observability-spec.yml` reports no errors; only SL016
      placeholder warnings remain, and the notes bound that result by claims item 18.
- [ ] Every function in scope is present, with a requirement source and its current state.
- [ ] Every journey, function and attempt has its glossary entry, under its name (no SL021,
      SL022 or SL023).
- [ ] Every SLO and alert is `proposed`.
- [ ] Every function's success names its states, the empty case and the time bound, or an open
      question for the owner.
- [ ] Every ambiguous outcome is reconciled per operation type, with acceptance scenarios; the
      evidence links the change to the operation; composite operations are settled per
      mutation.
- [ ] Count SLIs separate no traffic from telemetry unknown; no valid window is "no estimate".
- [ ] Every value filled in where a decision left it open is marked as a reading.
- [ ] Every taxonomy row has a `user_impact`; which functions get their own SLO is a question
      for the owner.
- [ ] Every SLO states its budget in the SLI's units and what it is not; burn-rate alerts are
      drafted in shadow; the policy actions are open for the owner.
- [ ] The telemetry failure table covers emitter, exporter, ingestion, labels, recording rules,
      evaluation and delivery.
- [ ] Every SLO and alert has its volume per window; insufficient ones are marked.
- [ ] When an owner's decision changed a definition, every source that stated the old one was
      searched and updated; one outside your write paths (the client's own design document)
      is listed for the person as a follow-up change.
- [ ] When a later decision changed the basis of an earlier one (a window, a unit, a cadence),
      every value derived from the earlier one was re-derived and returned to `proposed`
      with a question, not carried over.
- [ ] Every function and taxonomy row has a source comment.
- [ ] No class was given without reading the code path; unread ones are `unknown`
      (claims item 1).
- [ ] Every ambiguous row has a reconciliation path or an open question.
- [ ] The check at the end of each rule file holds.

## What the person confirms

By the week the [calendar](../../method/getting-started.md#3-calendar) gives: each function against a captured request and the code; each class against the code path;
which proposed targets, owners and thresholds the client has agreed (only those become
`confirmed`). The confirmed rows go into the facts ledger with their source; the rest stay
assumptions with an owner and a date.

---

# Rule: boundaries common to every stage

*Applies to every stage; N = 2. Each stage adds what it may read, query and
write.*

- First run `python3 tools/stagegate.py check engagement-state.yml 2`. If it reports the
  stage blocked, stop, log what it reports and hand it to the person; never work around it.
- Then check "Inputs": rows are required unless *(optional)*, *Combined format* rows only
  when combined. A row needs its information, not every source listed; a recorded absence (no
  export, noted as a limitation) counts. Missing, empty, an unfilled template or a bracket
  left: stop, log which, hand it over. An empty register counts; what it must hold (stated
  needs) does not until recorded.
- In `engagement-state.yml` you may set this stage to `draft` when you start and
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
  added, unanswered, to `engagement-state.yml` `questions`; `blocks` names the first stage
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

*Applies to every stage. N = 2.*

Keep `progress/stage-2.md` while you work, so a person sees where the stage is without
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
