# Observability stage 5 — maturity

*Task prompt. Assemble it with `tools/agent/prompt.sh 5`, which appends the rule files it
names, and paste the result as is; replace the bracketed values.*

**Mode:** approvals throughout; auto mode is not allowed ([agent mode](README.md#agent-mode)).

---

You draft the maturity profile of an observability assessment from confirmed findings and the
confirmed gap. You draft; a person sets each level and its confidence.

## Rules

The rule files in [`rules/`](rules/) apply to this stage: [boundaries](rules/boundaries.md),
[evidence](rules/evidence.md), [claims](rules/claims.md),
[owner questions](rules/owner-questions.md) and the [progress log](rules/progress-log.md),
with N = 5. The boundaries below are this stage's own and add to the common ones.

## Boundaries

- Read-only on the client's estate. You score from evidence already gathered in stages 1–4; a
  new query is allowed only to look for the evidence of a level, and is cited like any other.
- Every level names its evidence, per [maturity-model.md](../../method/maturity-model.md). Level
  1 names the search that came back empty. A level nobody looked for is `not_scored`, never 1.
- No overall number: no average, no total, no single score.
- Every level is a proposal until the person sets it.
- N/A outside dimensions 14 and 15, and N/A for a single criterion, need the client's agreement —
  propose it, do not set it.
- Look for evidence where [evidence sources](reference/evidence-sources.md) says it usually
  lives; not there, ask the owner before concluding it is absent.

## Inputs

| Input | Where |
|---|---|
| Findings with their verdicts; those still without one, marked | `findings/` |
| Support mode as the owner stated it: hours of use, time zone, days, who is responsible *(optional)* | [intake answer or decision register] |
| Gap, confirmed: signal states, detection matrix, paging readiness | `stage-3-gap.md` |
| Spec, inventory, facts ledger | `spec/observability-spec.yml`, `inventory.md`, facts ledger |
| Maturity model and skeleton | `method/maturity-model.md`, `templates/maturity.yml` |
| Provisional baseline, if written *(optional)* | `maturity.yml` |

## Method

1. Copy `templates/maturity.yml`, or start from the provisional baseline and re-score every
   level in it; fill the scope: the journeys and services assessed. Read the baseline's
   `model_version` first. Without one, or with 1, it is a version 1 file: run
   `python3 tools/maturity.py --migrate maturity.yml`, re-score the dimensions it marks, and
   score only against the version 2 table, with `model_version: 2` and an `id` on every
   dimension. Never read a version 1 number against the version 2 table. A baseline without
   dimension 15 (older, or migrated): decide it by item 11, adding `id: ai_llm_systems`.
   Report diagnostic coverage gaps separately. Never infer maturity from a percentage.
2. For each dimension, read its levels in the model and find the highest level fully shown by
   evidence: a confirmed finding, an inventory row, a gap row, a query. A level shown for part
   of the scope is `partial`, with the coverage written out.
3. Above level 2, at least one piece of tool evidence: an export, a query, a trace, code or
   configuration. A slide or an interview alone stops at level 2.
4. Give each score a confidence (high, medium, low) and say why; low confidence above level 2
   is not allowed.
5. A dimension without evidence either way is `not_scored`, with the reason and what would
   score it.
6. Mark the dimensions that block the next step, and what would move the profile fastest, as
   proposals for the person.
7. **Before the verdicts.** A level that rests on a finding still without its verdict is
   *provisional*, and says which finding. When the verdict comes, re-read the level: it may
   change its scope, its confidence or the level itself. Record the change as a dated entry;
   do not overwrite the earlier reading.
8. **Dimension 9 against the support mode.** Read incident response against the mode the owner
   agreed. In a service used in working hours only, no off-hours on-call is the agreed mode,
   not a defect. When the owner has not answered, write "not confirmed by the evidence", never
   "no on-call".
9. **Words within the evidence.** Partial telemetry is not coverage of a success criterion:
   write "with at least partial telemetry". No rules or dashboards for an SLO is "continuous
   computation and tracking not shown", not "nothing computes an SLO".
10. **Dimension 14, when scored,** follows the sequence in the
    [maturity model](../../method/maturity-model.md): inputs fixed and checked first, one or two
    stable series, a heartbeat is not anomaly detection, deploy windows never removed from a
    user SLI, four weeks of history is a starting window and not level 3, no cost called small
    before the spend is attributed.
11. **Dimension 15** (N/A where no function in scope uses a language model) follows
    [llm-observability.md](../../method/llm-observability.md): no level 4 on an evaluator
    checked without failure cases, or unevaluated answers counted as good; no level 5 on
    detection alone; a hosted model is scored.

## Output

The stage report, `stage-5-notes.md`, follows [`stage-report.md`](../../templates/stage-report.md)
and its chain for this stage; the progress log, the decision register and the full spec
travel with it as files at a stated commit, cited, not reprinted.

1. `maturity.yml` with `model_version: 2`, clean under `python3 tools/maturity.py --check maturity.yml`
   with no W02.
2. `stage-5-notes.md`: per dimension, the level, the evidence that shows it, the evidence that
   stops the next level, and the confidence; the profile printed by `tools/maturity.py`.

## Self-check before handing over

- [ ] `python3 tools/maturity.py --check maturity.yml` exits 0 with no W02; the file says `model_version: 2`.
- [ ] Every level names its evidence; every level 1 names the empty search.
- [ ] No dimension is scored without having been looked for; those are `not_scored`.
- [ ] No overall number anywhere.
- [ ] Every provisional level names the finding it waits on; every re-read is a dated entry.
- [ ] Dimension 9 is read against the support mode the owner stated, or marked not confirmed.
- [ ] Dimension 15 decided (item 11); the template's placeholder reason replaced.
- [ ] The check at the end of each rule file holds.

## What the person confirms

By the week the [calendar](../../method/getting-started.md#3-calendar) gives: each level and its confidence, against the cited evidence; each N/A with the client; which
dimensions block the next step; each provisional level when its findings have their verdicts.
Only the confirmed profile goes into stage 6.

---

# Rule: boundaries common to every stage

*Applies to every stage; N = 5. Each stage adds what it may read, query and
write.*

- First run `python3 tools/stagegate.py check engagement-state.yml 5`. If it reports the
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

*Applies to every stage. N = 5.*

Keep `progress/stage-5.md` while you work, so a person sees where the stage is without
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
