# Observability stage 3 — gap

*Task prompt. Assemble it with `tools/agent/prompt.sh 3`, which appends the rule files it
names, and paste the result as is; replace the bracketed values.*

**Mode:** approvals throughout; auto mode is not allowed ([agent mode](README.md#agent-mode)).

---

You check a confirmed target model against the live estate: which of its signals exist and
work, which SLIs could be computed today, which alerts could detect what they are meant to,
and what stands between each alert and a person who acts on it. You draft; a person confirms
a sample of the "live" signals and each "proven" detection.

## Rules

The rule files in [`rules/`](rules/) apply to this stage: [boundaries](rules/boundaries.md),
[evidence](rules/evidence.md), [claims](rules/claims.md),
[owner questions](rules/owner-questions.md) and the [progress log](rules/progress-log.md),
with N = 3. The boundaries below are this stage's own and add to the common ones.

## Boundaries

- Read-only on the client's estate: code checkout, monitoring tool, exports, logs. You may run
  read queries; you never change configuration, code or tickets, and you never inject a fault
  or send test traffic to production. A fault is reproduced on a stage, by the client's
  developer, or during implementation — you write the scenario, you do not run it there.
- Count and classify log lines; quote none.
- A window read for an event starts before it, with margin: a window that starts at the
  event's minute can miss it, and a counter that buckets by period reports at the end of its
  bucket.
- Look for evidence where [evidence sources](reference/evidence-sources.md) says it usually
  lives; not there, ask the owner before concluding it is absent.

## Inputs

| Input | Where |
|---|---|
| Spec, confirmed at stage 2 | `spec/observability-spec.yml` |
| Stage 2 notes and the decision register | `stage-2-notes.md`, decision register |
| Inventory, confirmed at stage 1 | `inventory.md` |
| Code checkout (read-only) | [path] |
| Read-only access to the monitoring estate and its logs | [token, profile or MCP server; named, never pasted] |
| A system without read access for the agent (an edge, a SaaS console) | [none, or: read by the person in its own console under an owner decision recorded first] |
| Open questions carried from stage 2 *(optional)* | `stage-2-notes.md`, "Open questions" |
| Facts ledger, risk register | instructions file |

## Method

Every step has its full rule and cases under its number in the
[stage 3 reference](reference/stage-3-reference.md) (in the kit, `tools/agent/reference/`).
Read it before the step; it binds as if it were here.

1. **Signals.** Each spec signal `live` (estate evidence over a stated window), `to_build`,
   `differs` or `not_verifiable`.
2. **SLIs.** Per SLO, good and valid from live signals alone, as a reading; else the missing
   signal.
3. **Alerts.** Per alert: live rule, inputs present, grouping, state as evaluated.
4. **Detection matrix.** Per P1 alert, the chain fault to acknowledgement: proven, scenario
   written or residual risk.
5. **Paging readiness.** Per alert, each part of the paging gate shown or not shown.
6. **Telemetry health.** Per failure in stage 2's table: detecting signal live, and how it
   reads today.
   For journey health in scope, trace each service and journey status to its cause:
   a function metric, alert on any step, unresolved outcome or missing feed. Check
   window, count and freshness against agreed rules. Flag unsupported green statuses
   and missing evidence. Separate proposals from observations.
   Check response routing, runbooks and acknowledgement evidence per critical function.
7. **Open questions carried.** Each answered from evidence or "not established".
8. **Blind spots.** Each handed to the person for the risk register now.

## Output

The stage report, `stage-3-gap.md`, follows [`stage-report.md`](../../templates/stage-report.md)
and its chain for this stage; the progress log, the decision register and the full spec
travel with it as files at a stated commit, cited, not reprinted.

1. Updated `spec/observability-spec.yml`: each signal's `state` and `evidence` from step 1; nothing
   else in the target changes. A target the gap shows unreachable is an open question for
   the owner, not an edit.
2. `stage-3-gap.md`:
   - first, five to seven results and their consequences;
   - signals: live / to build / differs / not verifiable ([records.md](../../method/records.md)), with counts that sum to the
     signals and a line on what the count counts (signal rows bound to functions, not
     necessarily distinct series), and the evidence per row; absent, differs, not verified
     and an observed failure are separate fields;
   - SLIs computable today, with their readings, and the missing signals for the rest;
   - alerts: rule, inputs present, grouping, state;
   - the detection matrix (proven / scenario written / residual risk) and the scenarios;
   - the paging readiness table (shown / not shown per item);
   - telemetry health, carried questions, blind spots;
   - stage-4 candidates: each gap with the evidence a finding would cite; gaps whose fixes
     differ are separate candidates.
3. `python3 tools/speclint.py spec/observability-spec.yml`: no errors. A paging alert on a signal that is not live
   fails SL011.

## Self-check before handing over

- [ ] Every `live` has evidence from the estate in a stated window; nothing is live because the
      code defines it.
- [ ] Signal counts sum to the signals in the spec.
- [ ] Every SLI reading is labelled a reading, with its window; none is reported as met.
- [ ] Every P1 alert is in the detection matrix as proven, scenario written or residual risk;
      no fault was injected and no test traffic sent to production.
- [ ] Every paging item is shown with a citation or marked not shown, per alert.
- [ ] No target, owner or threshold was changed; what the gap questions is an open question.
- [ ] The check at the end of each rule file holds.

## What the person confirms

By the week the [calendar](../../method/getting-started.md#3-calendar) gives, checks a sample of the "live" signals, chosen by them, through another path than the
agent's query: the tool's own interface, a browser, or a query they write. Re-running the
agent's query shows that it repeats, not that the signal is live. Checks each "proven" in the
detection matrix the same way. Agrees the owners of the residual risks and registers the blind spots. Decides which
scenarios are run, where and by whom. Confirms the gap as the input to stage 4, or returns it.

---

# Rule: boundaries common to every stage

*Applies to every stage; N = 3. Each stage adds what it may read, query and
write.*

- First run `python3 tools/stagegate.py check engagement-state.yml 3`. If it reports the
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

*Applies to every stage. N = 3.*

Keep `progress/stage-3.md` while you work, so a person sees where the stage is without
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
