# Harness measures

`tools/harness-metrics.py` computes the [harness measures](../method/agent-harness.md#measuring-the-harness)
of one engagement from the records the engagement already keeps. It reads and never writes; it
does not set a verdict, a status or a gate.

```
tools/harness-metrics.py engagement-state.yml          # observability, or the combined report root
tools/harness-metrics.py sre/engagement-state.yml      # the SRE assessment's own state file
tools/harness-metrics.py engagement-state.yml --json   # the same, as JSON
tools/harness-metrics.py engagement-state.yml --findings path/to/findings
tools/harness-metrics.py a/engagement-state.yml b/sre/engagement-state.yml   # compare by harness version
```

Exit 0: measured (some values may read "not measured"). Exit 1: the records break a rule below;
the measures are still printed, the violations go to standard error as `where: RULE message`.
Exit 2: the state file cannot be read. Needs Python 3.10+ and PyYAML. The first line names the
git commit the inputs were read at, and says when an input has uncommitted changes, so a
reported number can be traced to the records it came from.

## Replay

For a single engagement in git, either state file or the pair together includes a
`Replay` section when verified runs exist. Read `replay.observability` and `replay.sre`
separately in JSON. Comparing different engagements leaves Replay out. No run contributes
to review classes, version pools or the 70% target. Without git the ordinary measures
remain available.

Each type uses its own [Replay](replay.md) manifest and ledger. Set `--decisions FILE`
if the register is outside its usual location at the repository root. Before a report is
published, `reported` is false and each arm shows outcome counts only. Pending means no
outcome has been recorded yet. After publication, the tool verifies the report and adds
median and range of agreement, the difference of medians when measurable, and figures for
each completed run in report order. JSON uses fractions and `null` for unmeasured values.
A sampled run contributes its lower bound over all eligible findings to the median.
The sample share describes only selected eligible findings.

The JSON run details include counts of decisions, supplied and context changes, new
findings, repeated refuted claims, questions and checks. Raw findings, changes, run names
and workspaces remain private. A failed verification (including withdrawn permission or
a stale report) omits the affected type, prints a diagnostic to standard error and
returns exit 1. The engagement measures still print.

## What it reads

| Measure | Record | Written by, when |
|---|---|---|
| Review hours per stage | `review_hours` on each review block of the state file; summed over the rounds | The reviewer, when the round is appended |
| Who reviewed | `prepared` (person, or person_with_assistant with `assistant`) and `by` on each review block; the lead is the role or `scope.lead` | The reviewer, when the round is appended |
| Harness version | `harness` and `agent` on each stage of the state file | The agent, with `draft` ([boundaries](agent/rules/boundaries.md)) |
| Rework hours per stage | `rework_hours` with the stage's confirmation | The lead, when confirming |
| Agent time and harness notes per stage | Round, waiting, resumed, active and harness note lines in `progress/stage-N.md` beside the state file, across its date lines ([agent time](#agent-time)) | The agent, as it works ([progress log](agent/rules/progress-log.md)); an active line also the person |
| Re-checks | "Re-checks" table of each review file: `E-` id, reproduced or not reproduced | The reviewer ([review.md](../templates/review.md#re-checks)) |
| Finding outcomes | "Finding outcomes" table of the stage 4 review files: `F-` id and labels | The reviewer ([review.md](../templates/review.md#finding-outcomes-stage-4)) |
| Second reading (optional) | "Second reading" table of the stage 4 review files: flag and the reviewer's disposition | The reading writes it ([review-findings.md](agent/review-findings.md)); the reviewer sets acted, agreed_no_change or disagreed before the round is recorded |
| Verdict | The Status cell of the finding's first table, `findings/F-NNN.md` | The owner of the verdict |

Review files are found from the paths the review blocks name, beside the state file or one
folder up. Findings are read from `findings/` beside the state file or one folder up (an SRE
assessment keeps its state in `sre/` and shares the report's `findings/`), or from `--findings`.
In a combined report a finding counts for the model its `**Model:**` line names; a finding
without one counts for both.

## How it counts

- **On every finding with a verdict** (confirmed, disputed, refuted, inconclusive, resolved).
  Findings still `assumption` are reported as pending and left out of the rates. A finding with
  a verdict but no outcome row stays in the denominator and is never counted unchanged: the share
  is then printed as a range, from the lower bound to the share if every missing one were
  unchanged, the missing ids are listed, and the output says the record is incomplete. No
  decision on quality is read from an incomplete record (JSON: `outcomes_complete: false`).
- **One finding, one count.** A finding reviewed in several rounds counts once, with the labels
  of all its rows.
- **Strict unchanged:** none of bounded, new_input, corrected, severity_changed.
  **Lenient unchanged:** neither corrected nor severity_changed. `split_merge` is a change of
  granularity: counted apart, it does not by itself take a finding out of either reading.
- **Uncertainty:** each share carries its 95 % Wilson interval, an estimate of the uncertainty
  of the share under a sampling model: the findings taken as independent draws from one drafting
  process. On a dozen findings it is wide (7 of 12: 32 to 81 %). It does not cover a change of
  process, reviewer or engagement, and it is not computed while outcomes are missing: the share
  is then a range, not a number.
- **Hours:** absent reads "not measured", never zero; an explicit 0 reads "0 h". When only some
  rounds of a stage carry hours, the sum says how many of how many.
- **Re-checks** read "n of n selected reproduced": a sample, not the accuracy of the output.
- **A second reading** is counted apart: its flags (a `pass` is not a flag) and the reviewer's
  disposition of each: acted (changed something), agreed without a change (right, but nothing
  to change), disagreed (the flag was wrong), or left open. Only "disagreed" says a flag was
  wrong, so the counts are not a precision. They move no rate. The reviewer's time on the
  reading is part of the review hours, so a reading that costs more than it saves shows there.
- **By who reviewed.** Each round is independent (`prepared: person`, `scope.lead` names the
  lead, and `by` is neither a lead role nor that name), self (`by` is the lead, as a whole or as one
  part split at commas and round or square brackets, so "Name (lead)" is the lead, compared after
  Unicode NFC with full-width brackets read as brackets, and a name in `scope.former_leads` is the
  lead too, as `stagegate.py` reads it (`tools/parties.py`): the lead steered
  the drafts), assisted (`person_with_assistant`, with the assistant named) or unrecorded
  (anything else: no `prepared`, a value that breaks H08, or no named lead to tell the reviewer
  from). Doubt is never independent. Write `by` as `scope.lead` writes the lead's name; case and
  spacing are ignored, other spellings are not recognised. Since the bracket and Unicode reading (and `former_leads`), recomputing an older engagement may move a review from independent to self: a correction of the measure, not a change in the record. `stagegate.py lint --since` keeps the lead's names append-only, so removing a former lead cannot quietly turn their reviews into independent ones. A name recorded as the lead by mistake leaves them only through a correction in `scope.lead_corrections`, backed by a decision in the register; this script reads the same scope, so that person's rounds read as independent, and the stagegate audit (W10) lists them ([stagegate.md](stagegate.md), "Correcting the lead's names"). The script imports `tools/parties.py` from its own folder: run it from the kit checkout, or ship the two together. A finding is independent only when every round that recorded an
  outcome for it was; otherwise it takes the first of assisted, self, unrecorded among its
  rounds. The strict and lenient shares are printed for each class, with the interval only when
  the record is complete. The target in [agent-harness.md](../method/agent-harness.md#measuring-the-harness)
  is read over every finding with a verdict from the weakest class among them (independent,
  then self, then assisted) and printed with that class; an unrecorded finding leaves it unread
  (JSON: `findings.by_class`, and `target_class`: the class read, or null).
- **Review minutes per finding,** for each class: the hours of that class's stage 4 rounds over
  the findings those rounds recorded. With mixed rounds, those findings are not the class's
  findings: a finding a self round and an independent round both recorded is self, but its
  minutes count in both. "Not measured" when one of the rounds has no hours.
- **Independent coverage:** independent findings over findings with a verdict, shown for
  information. The target can be read on an engagement only when the record is complete and no
  finding with a verdict is unrecorded (JSON: `independent_coverage`, `target_readable`). A subset the
  reviewer chose is not a measure of the whole draft; a blind sample is backlog 22, layer 2.
- **Harness version:** the first lines name stage 4's `harness` and `agent` (JSON: `drafted`);
  each stage carries its own.
- **Outcomes are recorded at stage 4 only.** Stages 1 to 3 and 5 to 6 report hours, agent time
  and re-checks.
- **Harness notes are counted per stage** (JSON: `harness_notes`). A `harness note` line in the
  progress log (a classifier refusal of a read-only call, a change of agent mode;
  [agent mode](agent/README.md#agent-mode)) is also a line of work: its time counts in its
  round. The count is of harness events recorded, not of every event that happened; what each
  note means is read by a person with the measures.

## Agent time

Measured per stage from the progress log. Each line starts `HH:MM`; a `YYYY-MM-DD` line sets the
date of the lines after it. **A log keeps the time zone it started with**, stated at its top: a
new log states UTC and is written with `date -u`; a log begun in local time (as before this
rule) stays in local time, and the agent reads the zone line before appending. The tool does not
convert zones: a log that changes zone midway reads as times going back (HW04) or as a wrong
interval. The tool reads these lines:

| Line | Meaning |
|---|---|
| `HH:MM round N — started` (round 1) or `HH:MM round N — resumed` (every later round), optionally followed by `; gate: …` with the stage-gate check's result | Opens a round of the agent's work: the stage's start, or its resumption after a review, a return, an answer or any other wait between sessions |
| `HH:MM waiting — <for what>` | The agent waits for a person inside a round (an approval, a query the person runs, an answer) |
| `HH:MM resumed` | Ends the wait. Any other line of work ends it too; a harness note does not |
| `HH:MM active — <minutes> min` | Optional, one per round: the time the agent was executing in the round, as the agent tool counts it, written by the agent or the person from the tool's own report |
| `HH:MM harness note — …` | Counted, see above; a line of work for the round's end. Notes are written as the event happens, by the agent; a reviewer's later observation goes into the review record, never into the log, where it would lengthen the round |

**The state machine.** The tool reads the clock lines in order:

1. **Unreadable or out of order.** A date that is not a date, a time that is not a time, or a
   line that looks like a clock line but is not `HH:MM` (such as `9:10`) (HW03),
   or a time earlier than the line before it (HW04: usually a missing date line after
   midnight), leaves the stage's agent time "not measured". Times are never clamped. Two lines
   in the same minute are in order.
2. **No round line:** the log is one round, the single span from its first to its last clock
   line, as before round lines existed (`agent_time_form: "single span"`). Its waits and active
   time are "not measured": an older log does not record them.
3. **Round lines are authoritative.** Each round line opens a new round, whatever its number;
   no line is ever moved across a round line or a date line. `round` at the start of a line is
   reserved: a line that starts with it but does not follow the grammar (a wrong verb, no
   number, no separator) is warned (HW02), still opens a round, and marks the stage
   `attribution_uncertain`. The first round line is expected
   to be `round 1 — started` and every later one `round K — resumed`, K counting up by one;
   any other number or verb is warned (HW02) and the line still opens the next round.
4. **Before the first round line.** Plan and gate lines alone, on the same day as a
   `round 1 — started` line that follows them, belong to round 1, which starts at the first of
   them (HW01): a round line written after the plan line does not move the start later. Any
   other lines there are an unmarked span (HW05), measured from its first to its last line as
   a round of its own, with its waits and active time "not measured"; the first round line
   after it is expected to be `round 2 — resumed` (`agent_time_form:
   "unmarked span and rounds"`).
5. **A plan or gate line just before a later round line** stays in the round it is written in.
   It is warned (HW01) and the stage is marked `attribution_uncertain`, since the line may
   belong to the next round.
6. **A round ends at its last line other than an `active` line,** so an active line a person
   appends later does not lengthen it.
7. **A wait** runs from its `waiting` line to the next `resumed` or other line of work; harness
   notes and active lines do not end it. A wait still open at a round's last line is counted to
   that line; what follows is the interval between rounds. A wait still open at the end of the
   log is flagged (`waiting_open`).
8. **Active time** is read for a round that has exactly one active line, whose minutes plus the
   round's waits for a person are no greater than the round's elapsed time (equal is accepted);
   two or more, or more than that, is warned (HW06) and the round's active time is "not
   measured".

**The measures:**

- **Agent elapsed time** (JSON `agent_minutes`; the "Agent span" column): the sum of the rounds,
  each from its first line to its last.
- **Agent active time** (`agent_active_minutes`): the sum over the rounds, only when every round
  has a readable active line; otherwise "not measured", with how many rounds have one
  (`agent_active_rounds`). The log alone cannot give it: between two clock lines the agent may
  run, wait for an approval or sit idle, and only the tool knows which.
- **Agent waiting for a person** (`waiting_for_person_minutes`): the waits inside rounds. It and
  the active time are part of the elapsed time.
- **Between-round interval** (`between_rounds_minutes`): from each round's last line to the
  next round's first. It is calendar time, uncapped: nights, weekends and the person's review
  are all in it. Read it beside the review and rework hours, which are the person's working
  time.
- **Calendar time** (`calendar_minutes`) = elapsed + between-round interval.
- A log with one clock line or none establishes no time: every measure is "not measured", and
  the form is empty.

Warnings go to standard error as `where: HWnn warning: message` and do not change the exit
code.

## Comparing harness versions

With several state files, the tool prints one row per state file (its harness and agent, its
shares, independent coverage, and the class it is read as) and pools the readable engagements per
review class and harness version, a class never with another, ordered by class and then by
version (builds of one version in no set order; a leading `v` is dropped). An engagement is the
folder its findings are read from, so a combined engagement's observability and SRE files are
one engagement. The same file given twice, or two files of one engagement and type, is refused
(exit 2). A row is pooled only when it measured the target; otherwise it is listed with why it
was left out: records that break a rule, harness not recorded, `mixed_harness`, a harness from a
checkout with local changes (`.dirty`), outcomes incomplete, no finding with a verdict, or a finding
whose review is unrecorded (JSON: `rows` with `read_as`, `by_harness` with `class`,
`engagements_measured`). A pool
is descriptive: whether the target holds on two engagements is read on each engagement, never
from a pooled share. Use it after each release to see what a version is likely to
deliver. A pooled interval assumes one drafting process across engagements; clients, reviewers
and scope differ, so a difference between versions is a signal to look at, not a measured
effect. `--findings` applies to one state file only.

## Rules

| ID | Check |
|---|---|
| H01 | An outcome row names one finding id, and that finding exists for this assessment |
| H02 | An outcome is one or more of unchanged, bounded, new_input, corrected, severity_changed, split_merge |
| H03 | `unchanged` stands alone in its row (a later round may still record a change) |
| H04 | A re-check row is an `E-` id and reproduced or not reproduced |
| H05 | Hours are a number, 0 or more |
| H06 | A review file the state file names exists |
| H08 | A review's `prepared` is person, or person_with_assistant with `assistant` naming the tool and model; `assistant` only then (as stagegate G19). A review that breaks it counts as unrecorded |
| H09 | A stage's `harness` is a kit version and `agent` names the tool and model, both set or neither; `mixed_harness` is `true` (as stagegate G20) |
| H07 | A second-reading row is a finding id, a flag (pass, needs_revision, needs_human_review) and the reviewer's disposition (open, acted, agreed_no_change, disagreed) |
| H10 | `scope`, when present, is a mapping; `scope.lead`, when present, is text; `scope.former_leads`, when present, is a list of names; and `scope.lead_corrections`, when present, is a list of `{name, decision_ref, date}`, no corrected name still `scope.lead` or in `scope.former_leads` (as stagegate G17, `tools/parties.py`; the register itself is stagegate's check). A malformed one would change who is the lead: every review a person prepared counts as unrecorded, and the target is not read on the engagement whatever the classes (all assisted included), until it is fixed. The descriptive measures are still printed |

[`tools/stagegate.py`](stagegate.md) checks the hours in the state file too (G15) and warns when
the file records hours and one is missing (W02), and checks `prepared` (G19, W05) and `harness`
(G20, W06).

## Limits

The measures are as good as the records: a review not written down, or hours added afterwards
from memory, are not detected. The rates on one engagement rest on few findings: report the
numerator and the denominator with them, and read 70 % on a dozen findings as a direction, not
a result.

Tests: `tools/tests/test_harness_metrics.sh` (a fictional engagement of 14 findings in both
layouts; every rule has a case; the class split in both layouts; a comparison of three
engagements on two harness versions; agent time in rounds, waits, a misplaced round line,
harness notes and a log without round lines).
