# Stage gate check

`tools/stagegate.py` reads the engagement state file (skeleton:
`templates/engagement-state.yml`) and answers two questions: may a stage start, and is the file
itself sound. It only reads: a person confirms or returns a stage by editing the file, and
records the confirmation in the client's decision register first.

```
tools/stagegate.py check engagement-state.yml N [--decisions FILE]
tools/stagegate.py lint engagement-state.yml [--decisions FILE]
tools/stagegate.py lint engagement-state.yml --since REV [--decisions FILE]
tools/stagegate.py summary summary.md engagement-state.yml [sre/engagement-state.yml] [--decisions FILE]
tools/stagegate.py acceptance engagement-state.yml [sre/engagement-state.yml] [--decisions FILE]
```

`check` exits 0 and says the stage may start, or exits 1 with one line per reason it may not:
the stage before it is not confirmed, or its confirmation lacks who, when or the decision
reference, or an owner question that blocks it is still open. Stage 1 needs the agreed scope
(`scope.decision_ref`) and the date read-only access was granted. On the agent route the person
does not set `access_granted_on` until the data-handling decision is recorded
([agent-data-handling.md](../method/agent-data-handling.md)). The check reads the date. It does
not read that decision. A state file with errors blocks every stage.

`lint` exits 0 when clean (warnings may be printed), 1 on rule violations, one line each as
`file: where: RULE message`. Exit 2: the file or the revision cannot be read. Needs Python 3.10+
and PyYAML; `--since` needs git and the file under version control.

## Schema

`schemas/engagement-state.schema.yml` is a JSON Schema (draft-07) written in YAML, for an editor
to flag structural errors while typing. Three contracts, from the narrowest:

- **The schema: the canonical document an editor checks.** Field names, types, the six stages
  numbered with the integers 1–6 and their statuses, dates as `YYYY-MM-DD` with nothing around
  them, hours, `harness` as a bare version, review and question fields with text that is not
  blank, the acceptance states. Empty (`null`) is allowed where this tool reads it as absent:
  the confirmation fields and `recheck` of a stage not confirmed, `answered_by` on an answer
  recorded before the field existed (resumed with `--decisions`), the dates of `scope` and
  `acceptance`. Unknown field names are refused.
- **This tool: what is accepted, older records included.** It ignores unknown fields, strips the
  spaces around a date or `harness`, reads `answered_by` from the register with `--decisions`,
  and checks the gate rules that tie fields together (G05–G07, G10–G12, G16–G18, G21), which no
  schema does. It is the authority.
- **What draft-07 validation establishes.** Only the structure. Draft-07 takes `2.0` as the
  integer 2, where this tool requires an integer stage number (G02, G09); a date's format is
  checked only by a validator that checks formats.

The acceptance date's key is written quoted, `'on':`. YAML 1.1, which this tool reads, takes a
bare `on` as `true`, so the date is not seen and a client state fails G18. An editor reads YAML
1.2, sees `on`, and does not flag the bare key. The template writes it quoted.
`tools/tests/test_schemas.sh` runs a quoted and a bare key through this tool and the schema,
and checks the template and the state files of this repository for a bare key written in block
style or in a one-line acceptance mapping.

The template names the schema on its first line,
`# yaml-language-server: $schema=../schemas/engagement-state.schema.yml`, with the path relative
to the file. `tools/agent/init-engagement.sh` rewrites the path so that it resolves from the
engagement's copy. When the path from the copy to the kit has a space, the line only names the
schema, because the language server reads the path up to the first space. A state file copied by
hand keeps the template's path, which no longer resolves: correct it relative to the copy, or
delete the line. An unquoted template placeholder such as `[YYYY-MM-DD]` is a one-item list and
shows as an error until it is filled; a quoted one is text and is not flagged here (this tool
refuses it where a value is required). `tools/tests/test_schemas.sh` keeps the schema's value
sets equal to this tool's constants and validates the examples, the template and an explicit
list of the files this tool accepts in its tests.

## Rules

| ID | Check | Gate rule (tools/agent/README.md, "Gates") |
|---|---|---|
| G01 | A scope block records the agreement and the access | stage 1: scope agreed, read-only access granted |
| G02 | All six stages listed, numbered with the integers 1–6 (`true` and `1.0` are not stage 1) | one state per stage |
| G03 | No stage listed twice | one state per stage |
| G04 | Status is not_started, draft, handed_over, returned or confirmed | — |
| G05 | A confirmed stage names who confirmed it, the date and the decision-register id; no other status carries them | an answer is recorded before any document cites it |
| G06 | A stage is confirmed only when the stage before it is | a stage starts only on confirmed output of the stage before it |
| G07 | No stage confirmed on a date before the stage before it | same |
| G08 | A review has a date, who reviewed and the review file | a review appends a record |
| G09 | A question has an id and the question, and the id is not listed twice; it blocks stages 1–6, as integers; its answer is a decision-register id | owner questions |
| G10 | No stage is confirmed while a question that blocks it is open | open questions that block a stage need answers |
| G11 | With `--since`: reviews only grow; none edited or removed | a review never rewrites history |
| G12 | With `--since`: a confirmation is not rewritten; re-opening a stage is a new decision. `answered_by` is not rewritten while `answer_ref` stays the same; supersede it with a new decision ref. The legacy exception is the first `answered_by` on an `answer_ref` that had none: with `--decisions` it must be that row's Decided by | a decision nobody can find is read as a proposal |
| G13 | `assessment`, when present, is observability or sre; absent means observability | a stage is checked against its own type's file |
| G14 | `recheck`, when present, is done or not_done; not_done carries `recheck_reason` | a stage confirmed without the sample re-check says so |
| G15 | `review_hours` on a review and `rework_hours` on a confirmation are a number of hours, 0 or more; `rework_hours` only on a confirmed stage (else G05), and not added or changed after the confirmation (G12) | the harness is measured on person hours recorded as the work happens |
| G16 | With `--since`: every review file the state file named at REV is unchanged since REV, byte for byte; one deleted, edited, or that git cannot show at REV (not committed with the state) is an error. New rounds and their new files pass. Paths are read beside the state file, or one folder up (`sre/` inside a report). `check` and `lint` without `--since` read no history | a recorded review is part of the record: G11 keeps the list, G16 its content |
| G17 | An answered question (`answer_ref` set) names who answered (`answered_by`); a value still in square brackets does not count. An open question does not carry `answered_by`. When `answered_by` is absent, `--decisions` reads Decided by from a table whose header has ID and Decided by, and does not guess. A missing or placeholder cell, or the same id with two different actors, is reconciled by hand and is not an actor. A later table with another header is not more rows. `acting_as_owner`, when present on a confirmed stage, is `true` | the state records who answered each owner question |
| G18 | `acceptance.state`, when present, is technically_complete, validated, ready_for_delivery or accepted, and only once all six stages are confirmed. validated, ready_for_delivery and accepted also name who set the state, the date and the decision-register id; a square-bracket placeholder does not count. The date is not before stage 6's confirmation. Under `--since` the state moves one step; a new decision ref reopens or corrects it, and the date is not before the previous one. Entering accepted needs a new decision ref; an unchanged accepted record passes. A client state is refused while an owner answer is still provisional: the lead's, or given on an owner's behalf. A combined engagement records acceptance on the observability file, after the person has linted the other file; those recorded dates are not after `acceptance.on` | six confirmed stages are not acceptance of the report |
| G19 | `prepared` on a review, when present, is person or person_with_assistant. With an assistant, `assistant` names the tool and model, with its version; a square-bracket placeholder does not count. `assistant` is not set on a review a person prepared alone, nor without `prepared`. Reviews only grow (G11), so neither is changed afterwards | the harness target is read from the weakest class of review, and reported with it |
| G20 | `harness` on a stage, when present, is the kit version the prompts came from (`0.18.0`, `v0.18.0`, `0.18.0+1a2b3c4`); `agent` names the agent's tool and model. They are set together, neither is a placeholder, and neither is set on a stage not started. `mixed_harness`, when present, is `true`. Under `--since`, a stage keeps the `harness` and `agent` that first drafted it, at any status: a later round on another version leaves them and adds `mixed_harness: true`, which is not removed. After the confirmation all three are part of it (G12) | a measure names the harness version that produced it |
| G21 | `summary`: the summary says what the engagement state says; in a combined engagement it is read against both state files at once. The state is checked first for what G21 reads: a mapping, a known assessment type, the six stages once each with a known status, acceptance absent or a mapping whose state is a word or empty, questions with ids, `answer_ref` and `answered_by` text when present; an observability and an SRE file together both declare `scope.combined`. Other lint findings do not count here. The header is the text before the first `## ` heading; its lines start with at most three spaces (a tab is not one), or follow ` · ` on a line, and are read outside comments and fenced or inline code (a fence closes on a line of the same character, at least as long), each exactly once. Indented code blocks are read as text. `Stages accepted` reads `none`, `1` or `1–N`, N the last stage confirmed in order (combined: `observability 1–N, SRE 1–M`). `Document status` reads `draft` until `acceptance.state` is accepted, then `accepted by NAME, ROLE on YYYY-MM-DD (REF)` with acceptance's `on` and `decision_ref`, and its `by` as the whole value or as one whole comma-separated part of it (a role recorded alone confirms the role, not the name). `Targets and verdicts` reads "not yet the client's" while an owner answer in either file is still provisional, the lead's or given on an owner's behalf (W03), else "the client's"; an answer with no recorded actor (no `answered_by`, nothing in `--decisions`) does not confirm "the client's". `Acceptance` names `acceptance.state` of the observability file (SRE alone: the SRE file), or "not yet technically complete" when unset; a value that is not a state is an error. In the body, a section not yet written carries `<!-- pending: stage N -->` or `stages N–M` (1–6, upwards; combined: `observability` or `SRE` first), an error once that stage is confirmed; any other pending wording is an error. From `ready_for_delivery` on, a comment or a placeholder outside code is an error; a link, a reference, a checkbox, a footnote, a number or record ids (`[E-101]`, `[D-12, D-14]`) are not placeholders. Prose is not read. Exit 0 prints `G21 ok:`; exit 1 is a G21; exit 2 is a summary, state or register that cannot be read. `tools/assessment-pdf.sh` builds only on exit 0 with that line | the summary is current, not history ([report.md](../templates/report.md)) |
| W01 | Warning: a stage in draft, handed over or returned while the stage before it is not confirmed | work started before its gate opened |
| W02 | Warning: the file records hours, but a review lacks `review_hours` or a confirmed stage `rework_hours`; reads "not measured" in [harness-metrics.md](harness-metrics.md) | same |
| W03 | Warning, and the gate stays open. An owner question still answered by the lead (the role, or the name in `scope.lead`, from `answered_by` or from Decided by) means the summary says the targets and verdicts are not yet the client's. A stage marked `acting_as_owner` is history: it is named, and it does not by itself keep that line. The lead confirming a stage as lead is not this warning. A personal name is the lead only when `scope.lead` holds it. The value is the lead when it equals `scope.lead` as a whole (a compound `scope.lead` such as "Ada Smith, architect" included), or when one of its comma-separated parts, compared whole, is a lead role or `scope.lead` ("Name, engagement lead" is the lead; "Adam" is not "Ada"). An answer on someone else's behalf is provisional too, whoever gave it: a part with `answering`, `answered`, `acting` or `acted`, then `for` or `as` ("answering for the sponsor", "acting as owner"), not immediately preceded by "not". This is wording, not meaning: "never acting for" still reads as on an owner's behalf. Record actors in the plain form "Name, role" or "Name, acting for ROLE", and settle an ambiguous authority by hand. That wording does not make its actor the lead: review classes ([harness-metrics.md](harness-metrics.md)) and G18's `by` read identity only | an outstanding provisional answer is not the client's; a past acting_as_owner mark is not |
| W04 | Warning: all six stages are confirmed and `acceptance` is unset. The gate stays open | confirming the stages does not accept the report, and access granted does not either |
| W05 | Warning: the file records hours, but a review lacks `prepared`; [harness-metrics.md](harness-metrics.md) then counts its findings as unrecorded, and the target is not read on the engagement | same |
| W06 | Warning: the file records hours, but a stage in draft, handed over, returned or confirmed lacks `harness` | same |
| W07 | Warning: a review prepared by a person, by someone other than the lead's role, while `scope.lead` names no lead. [harness-metrics.md](harness-metrics.md) cannot tell it from the lead's and counts it as unrecorded, so the target is not read | same |

## In a stage run

The agent runs `check` for its stage before anything else and stops when it is blocked, naming
what it reports ([`rules/boundaries.md`](agent/rules/boundaries.md)). It may set its own stage
to `draft` and then `handed_over`; it never sets `returned` or `confirmed`. Before confirming,
the person runs `lint --since` against the commit of the last confirmation, and `summary`
once the summary is rewritten for the stage (G21), so that an edited
review, an edited review file or a rewritten confirmation is seen. Review files are committed
with the state file that names them; a later change to a round goes in a new round's file. On the first confirmation there is none: pass the
commit that added the file (`git log --diff-filter=A --format=%h -- engagement-state.yml`), so
the command is the same at every stage; there is no earlier confirmation to protect. A
revision at which the file did not exist exits 2 and names that command.

## Resuming an engagement that predates `answered_by`

A question that already has `answer_ref` and no `answered_by` is not given an actor. Resume it
with `lint` or `check` and `--decisions` pointing at the decision register. The row's Decided by
is the actor for that run, including a W03 when it is the lead, and the state file may stay as
it is until the next edit. Copy that cell into `answered_by` then. The first such copy, with
the same `answer_ref`, is the migration: with `--decisions` it has to match Decided by, and
without `--decisions` it is the person's own reconciliation. A missing row, an empty Decided by,
or a cell still in square brackets is not an actor. Reconcile it by hand and set `answered_by`.
After `answered_by` is recorded, changing it while `answer_ref` stays the same is a rewrite
(G12). A new decision ref is how a later answer supersedes it.

When people are named rather than recorded as the role `lead`, `scope.lead` holds the lead's
name. Until it does, a personal name does not warn. An unfilled `scope.lead`, still in square
brackets, matches nobody and may stay that way. The role `lead` warns without it.

## Acceptance

`acceptance.state` is technically complete, then validated by the client's owners, then ready
for delivery, then accepted. With `--since` that is one step at a time. Skipping a step,
deleting the block, or changing who approved it on the same decision ref fails (G18), on a
forward step as well as on the same state. Entering `accepted` needs a new decision ref, the
sponsor's. An accepted record that is unchanged passes `--since`. Editing it on the same ref,
such as a different approver, still fails. Setting an earlier state, or correcting the record,
is allowed when `decision_ref` is a new id. The first technically complete state may be undated.
Reopening or correcting a dated acceptance carries a date that is not before the previous one,
and not before stage 6.

`technically_complete` may stand while an answer is still provisional (W03): the lead's, or
given on an owner's behalf. A client state may not, until that answer is superseded by a new
decision ref whose actor is the owner. A stage marked `acting_as_owner` stays marked. That history does not block a
later client state, and it does not by itself keep the summary's targets provisional.

A combined engagement has two state files. The observability file is the acceptance record.
Set `scope.combined: true` there. Before any acceptance state, lint the SRE file. When all six
of its stages are confirmed, set `acceptance.other_type_checked` to that date. Before
`validated`, `ready_for_delivery` or `accepted`, also reconcile outstanding provisional answers
on both types and set `acceptance.other_type_provisional_checked` to that date. When
`acceptance.on` is set, neither date is later than it. The two dates are different checks.
The tool reads them and does not open the SRE file. `by` on `validated`
and `accepted` is who authorized them, and it is not the lead. `by` on `ready_for_delivery` is
who recorded that the package is ready, and it may be the lead. An SRE file with
`scope.combined: true` does not carry `acceptance`; when its six stages are confirmed the
warning names the observability file. An SRE-only engagement leaves `combined` unset and
records acceptance on its own file. When the state is unset, the summary and the deck say "not yet technically
complete". That phrase is not a state in the file.

`acceptance` is the check `tools/package.sh` runs before a final package. It prints
`acceptance ok: STATE` (`unset` when there is none) and exits 0 when the record holds, or exits 1
with one line per finding (G18). The record is read as lint reads it, from the observability
file, or from the SRE file when the SRE assessment is alone. In a combined engagement both files
are given, each with `scope.combined: true`. Each has its six stages confirmed once a state is
set, and from `validated` on neither has an answer that is still provisional; the SRE file
carries no acceptance record. The two dates that record those checks on the observability file
are not taken in place of the SRE file here, because the SRE file is read. From `validated` on,
every recorded answer, in either file, has a known actor (`answered_by`, or Decided by in
`--decisions`): an answer whose actor is unknown cannot be told from a provisional one.

Tests: `tools/tests/test_stagegate.sh` (a sound file passes; one fixture per rule fails; the
gate opens and stays shut as the state says; `--since` catches edits, to review files too, in both layouts).
