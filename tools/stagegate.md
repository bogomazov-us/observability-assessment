# Stage gate check

`tools/stagegate.py` reads the engagement state file (skeleton:
`templates/engagement-state.yml`) and answers two questions: may a stage start, and is the file
itself sound. It only reads: a person confirms or returns a stage by editing the file, and
records the confirmation in the client's decision register first.

```
tools/stagegate.py check engagement-state.yml N [--decisions FILE]
tools/stagegate.py lint engagement-state.yml [--decisions FILE] [--strict]
tools/stagegate.py lint engagement-state.yml --since REV [--decisions FILE] [--strict]
tools/stagegate.py summary summary.md engagement-state.yml [sre/engagement-state.yml] [--decisions FILE]
tools/stagegate.py acceptance engagement-state.yml [sre/engagement-state.yml] [--decisions FILE] [--strict]
```

`check` exits 0 and says the stage may start, or exits 1 with one line per reason it may not:
the stage before it is not confirmed, or its confirmation lacks who, when or the decision
reference, or an owner question that blocks it is still open (`blocks:` names the first stage
that needs the answer, often not the next:
[owner-questions.md](../templates/owner-questions.md), rule 3). Stage 1 needs the agreed scope
(`scope.decision_ref`) and the date read-only access was granted. On the agent route the person
does not set `access_granted_on` until the data-handling decision is recorded
([agent-data-handling.md](../method/agent-data-handling.md)). The check reads the date. It does
not read that decision. A state file with errors blocks every stage.

`lint` exits 0 when clean (warnings may be printed), 1 on rule violations, one line each as
`file: where: RULE message`. Free text in `acceptance.by` (G18) and in a current `answered_by`
(G17) is an error in `lint`, `check`, `acceptance` and `summary` alike (see G17 for the three records
that keep their form).
`--strict` is still accepted and changes nothing: until 0.22.0 it turned warning W09 into these
errors, and since 0.23.0 they are the default. Exit 2: the file or the revision cannot be read. Needs Python 3.10+
and PyYAML; `--since` needs git and the file under version control. The script imports `tools/parties.py` from its own folder: run it from the kit checkout, or ship
the two together.

## Schema

`schemas/engagement-state.schema.yml` is a JSON Schema (draft-07) written in YAML, for an editor
to flag structural errors while typing. Three contracts, from the narrowest:

- **The schema: the canonical document an editor checks.** Field names, types, the six stages
  numbered with the integers 1–6 and their statuses, dates as `YYYY-MM-DD` with nothing around
  them, hours, `harness` as a bare version, review and question fields with text that is not
  blank, the acceptance states. Empty (`null`) is allowed where this tool reads it as absent:
  the confirmation fields and `recheck` of a stage not confirmed, `answered_by` on an answer
  recorded before the field existed (resumed with `--decisions`), the dates of `scope` and
  `acceptance`. Unknown field names are refused. Free text in `answered_by` is accepted, unlike
  in `acceptance.by`, on purpose: a superseded answer is frozen and keeps the form it was recorded
  in, so the schema does not flag a record that may not change. This tool refuses free text on a
  current answer (G17): a current answer recorded as text is restated, within G12's grammar.
- **This tool: what is accepted, older records included.** It ignores unknown fields, strips the
  spaces around a date or `harness`, reads `answered_by` from the register with `--decisions`,
  and checks the gate rules that tie fields together (G05–G07, G09–G12, G16–G18, G21), which no
  schema does: a supersession's target and cycles, a lead correction against the register. It is the authority.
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
| G09 | A question has an id and the question, and the id is not listed twice; it blocks stages 1–6, as integers; its answer is a decision-register id. `superseded_by`, when present, names another question of the file by its id, with `superseded_ref`, the decision-register id of the replacement (both, neither a placeholder). Ids compare exactly after the surrounding whitespace is stripped: `q-03` is not `Q-03`, and `Q-03` and ` Q-03 ` are the same id, listed twice. With `--decisions`, `superseded_ref` is exactly one decision of the register: absent, or listed more than once (whatever the Decided by values), is an error. The graph is resolved once for every consumer (lint, check, acceptance, summary): a mark is sound only when its whole chain is (no missing target, no broken mark, no cycle, nor a chain entering one). A superseded question is history (settled) only when its chain is sound, ends at a question that is answered, and the register was given, and that last answer's `answer_ref` is not a placeholder, is exactly one decision of the register, and its actor passes G17 (free text does not); then it blocks no stage (`check`, G10), its answer is not current (W03, W08, nor G17's free-text rule) nor provisional (G18, G21) unless the last answer of its chain is itself provisional (the lead's, or given on an owner's behalf), when it keeps counting for G18 and G21, and its recorded actor is kept as history (G17 checks its form, not its current authority). Otherwise it stays current: its free-text answer, frozen by G12, is not refused and reads as provisional (G17), and an open one keeps blocking what it lists, so a chain blocks the earliest stage any open question in it names until its last question is answered ("Replacing a question") | owner questions |
| G10 | No stage is confirmed while a question that blocks it is open | open questions that block a stage need answers |
| G11 | With `--since`: reviews only grow; none edited or removed | a review never rewrites history |
| G12 | With `--since`: a confirmation is not rewritten; re-opening a stage is a new decision. An answered question is not removed or renumbered, and its `answer_ref` is not deleted, set to null or emptied: a later answer is a new, non-empty decision ref. A question replaced by another keeps its place: `superseded_by` and `superseded_ref` are added once, with `--decisions` (a mark added without the register cannot be checked and fails), and not changed or removed afterwards; what it replaced is frozen (`question`, `blocks`, `answer_ref`, `answered_by`, `on_behalf_of`, compared exactly) from REV on, in the change that adds the mark too (a question that is new since REV is checked as it is created), and a superseded question, open or answered, is not removed. The lead's names only grow: every name that was `scope.lead` or in `scope.former_leads` at REV still is one, so replacing the lead means moving the old name into `scope.former_leads`. The one exception is a lead correction added since REV in `scope.lead_corrections`: it names a name that was the lead at REV, and needs `--decisions`, where its `decision_ref` is a recorded decision (G17); W10 lists what it reclassifies. Corrections are appended, never edited or removed ("Correcting the lead's names"). `answered_by` and `on_behalf_of` are not rewritten while `answer_ref` stays the same; supersede them with a new decision ref (a corrective decision). Each answer is read with its own file's scope: the old with the scope at REV, the new with the current one. An answer that read as the lead's or a proxy's and now reads as the owner's, with the same `answer_ref`, is a rewrite: a replaced lead is listed in `scope.former_leads`. A lead correction added since REV is the exception for the answers it reclassifies. Free text may be restated once in the structured form within a narrow grammar, and nothing else is restated automatically: one part ("Bo Chen", "product owner"); "Name, ROLE" with ROLE from a small list (an owner: owner, or product, service, system, business, data, technical, platform, process or risk owner; sponsor or executive sponsor; lead or engagement lead; a three- or four-letter C-level title such as CTO; head, director or VP of something), restated with the name exactly as the first part or as the whole text ("Alice Smith, product owner", "Ada Smith (lead)"); any other two parts only as the whole text ("Smith, Alice" is `{name: "Smith, Alice"}`, never `Smith`); "Name, PROXY Principal" ("Bo, acting for DevOps", "Bo (on behalf of the sponsor)", "Bo, on the sponsor's behalf") and "Principal, delegated to Name", restated with the name exactly as the actor and `on_behalf_of` exactly as the principal (a leading "the" ignored). The role is what the text read: owner, lead, or delegate for a proxy. When the text names a principal and `on_behalf_of` names another, nothing is restated (and lint reports G17). A partial name, actor and principal swapped, or text outside the grammar is refused. A structured answer is kept as it is; case, spacing and Unicode form are ignored. The legacy exception is the first `answered_by` on an `answer_ref` that had none: with `--decisions` it must be that row's Decided by, or restate it under the same grammar; without `--decisions` it is the person's reconciliation, not a verified identity | a decision nobody can find is read as a proposal |
| G13 | `assessment`, when present, is observability or sre; absent means observability | a stage is checked against its own type's file |
| G14 | `recheck`, when present, is done or not_done; not_done carries `recheck_reason` | a stage confirmed without the sample re-check says so |
| G15 | `review_hours` on a review and `rework_hours` on a confirmation are a number of hours, 0 or more; `rework_hours` only on a confirmed stage (else G05), and not added or changed after the confirmation (G12) | the harness is measured on person hours recorded as the work happens |
| G16 | With `--since`: every review file the state file named at REV is unchanged since REV, byte for byte; one deleted, edited, or that git cannot show at REV (not committed with the state) is an error. New rounds and their new files pass. Paths are read beside the state file, or one folder up (`sre/` inside a report). `check` and `lint` without `--since` read no history | a recorded review is part of the record: G11 keeps the list, G16 its content |
| G17 | An answered question (`answer_ref` set) names who answered (`answered_by`); a value still in square brackets does not count. An open question carries neither `answered_by` nor `on_behalf_of`. `answered_by` is text or the structured form `{name, role}`: `name` is who answered (a name or a role, not a placeholder), `role` is owner, lead or delegate, and no other key (`on_behalf_of` nested inside it is an error). `on_behalf_of`, beside it on the question, names whose answer it is: text, not a placeholder, not null, and not the one who answered, whatever the actor's source (structured, free text, or Decided by). A delegate names it. The structured form does not contradict itself: role owner or delegate on the lead's name (a lead name, or a lead role), role owner with proxy wording in the name and no `on_behalf_of`, is an error. Role lead names the lead exactly as `scope.lead` (or `scope.former_leads`) has it, once `scope.lead` names the lead; a bare lead role ("engagement lead") is accepted only while `scope.lead` names nobody. With free text, an `on_behalf_of` that disagrees with the principal the text names ("Bo, acting for DevOps" with `on_behalf_of: sponsor`) is an error, and the actor compared with `on_behalf_of` is the one the text names ("sponsor, delegated to Bo Chen": Bo Chen). A placeholder is a value wholly in square brackets, ASCII or full-width. `scope.lead`, when present, is text; `scope.former_leads`, when present, lists the names of leads replaced during the engagement, each the lead for every rule that reads one. `scope.lead_corrections`, when present, lists `{name, decision_ref, date}`, no other key: a name that is not a placeholder, corrected once, and not `scope.lead` nor in `scope.former_leads`; a decision ref that is not a placeholder; a date (YYYY-MM-DD; a timestamp is not one). With `--decisions`, each `decision_ref` is exactly one decision of the register: absent, or listed more than once (whatever the Decided by values), is an error, in lint, `check`, `acceptance` and `summary`; a correction that cannot be verified (no register, a placeholder, such a ref) changes no authorization: its name reads as a lead name. Role lead on a corrected name is an error on a current answer: the record says they acted as lead, and a new `answer_ref`, or replacing the question, settles it; on a settled superseded answer it is history and passes. Free text in a current `answered_by` is an error (warning W09 until 0.22.0). One form rule is read wherever an answer is read: `lint`, `check`, `acceptance` (G18), `summary` (G21) and the settlement of a supersession chain (G09: a free-text last answer settles nothing). Three records keep the form they were recorded in: Decided by recovered with `--decisions`, read as the register has it; the answer of a settled superseded question, which is history; and the answer of a question that carries a `superseded_by` mark and has not settled yet (its replacement open, or no register given), which G12 freezes. That last one is not refused, and it is provisional, never final: W03 names it, G18 refuses validated, ready_for_delivery and accepted while it stands, and G21 needs "not yet the client's", until the question that replaces it is answered and the chain settles. Every consumer (lint, check, acceptance, summary) checks these scope fields and every question, open or answered. The same reading is used by `lint`, `check`, `acceptance` (G18) and `summary` (G21): an answer that breaks this rule is not read as anyone's. When `answered_by` is absent, `--decisions` reads Decided by from a table whose header has ID and Decided by, and does not guess. A missing or placeholder cell, or the same id with two different actors, is reconciled by hand and is not an actor. A later table with another header is not more rows. `acting_as_owner`, when present on a confirmed stage, is `true` | the state records who answered each owner question |
| G18 | `acceptance.state`, when present, is technically_complete, validated, ready_for_delivery or accepted, and only once all six stages are confirmed. validated, ready_for_delivery and accepted also name who set the state, the date and the decision-register id; a square-bracket placeholder does not count. The date is not before stage 6's confirmation. Under `--since` the state moves one step; a new decision ref reopens or corrects it, and the date is not before the previous one. Entering accepted needs a new decision ref; an unchanged accepted record passes. A client state is refused while an owner answer is still provisional: the lead's, or given on an owner's behalf. `by` is `{name, role}` (role owner, lead or delegate), with `on_behalf_of` beside it on the record when someone acted for the owner, read with G17's rules for `answered_by`: no other key, a name that is not a placeholder, role lead naming `scope.lead` (or `scope.former_leads`) once it names the lead, role owner or delegate not on a lead name, role delegate with `on_behalf_of`, and `on_behalf_of` not the actor. validated and accepted are authorized by role owner with no `on_behalf_of`, on a name that is not the lead's: role lead, the lead's name in any role, role delegate or any `on_behalf_of` is refused, read from the fields, not from wording. Free text in `by` is an error (warning W09 until 0.22.0) in lint, `acceptance` and `summary` (G21), at any state; it is still read from its wording (the lead's name or role, or the proxy wording of W03: "Bo, on behalf of the sponsor", "Bo Chen, delegate"), so that the other checks report on it too. The lead, or anyone, may record ready_for_delivery. The `acceptance` command reads answers as lint does (G17): one that breaks G17, free text in a current answer included, fails the record, and a question with no actor is reported with the resolver's reason (a register conflict included). Under `--since`, `by` and `on_behalf_of` are not changed on the same decision ref, and an actor is not added to a decision ref that recorded none: the first actor comes with the first decision ref or a new one. Free text may be restated once as `{name, role}` (not as text with `on_behalf_of` added) within G12's grammar for answers ("Dana Lee, sponsor" as `{name: Dana Lee, role: owner}`; "Ada Smith" as `{name: Ada Smith, role: lead}` when she was the lead at REV). A validated or accepted `by` that read as the lead or a proxy under the scope at REV and reads as the client's now, with the same `by` and decision ref, fails: changing the lead's names does not authorize it. A combined engagement records acceptance on the observability file, after the person has linted the other file; those recorded dates are not after `acceptance.on`. Where both files are read together (the `acceptance` command, G21), they record the same lead corrections, and the same lead's names when both name a lead | six confirmed stages are not acceptance of the report |
| G19 | `prepared` on a review, when present, is person or person_with_assistant. With an assistant, `assistant` names the tool and model, with its version; a square-bracket placeholder does not count. `assistant` is not set on a review a person prepared alone, nor without `prepared`. Reviews only grow (G11), so neither is changed afterwards | the harness target is read from the weakest class of review, and reported with it |
| G20 | `harness` on a stage, when present, is the kit version the prompts came from (`0.18.0`, `v0.18.0`, `0.18.0+1a2b3c4`); `agent` names the agent's tool and model. They are set together, neither is a placeholder, and neither is set on a stage not started. `mixed_harness`, when present, is `true`. Under `--since`, a stage keeps the `harness` and `agent` that first drafted it, at any status: a later round on another version leaves them and adds `mixed_harness: true`, which is not removed. After the confirmation all three are part of it (G12) | a measure names the harness version that produced it |
| G21 | `summary`: the summary says what the engagement state says; in a combined engagement it is read against both state files at once. The state is checked first for what G21 reads: a mapping, a known assessment type, the six stages once each with a known status, acceptance absent or a mapping whose state is a word or empty, questions with ids, `answer_ref` and `on_behalf_of` text and `answered_by` text or `{name, role}` when present, and no answer that breaks G17; an observability and an SRE file together both declare `scope.combined`. Other lint findings do not count here. The header is the text before the first `## ` heading; its lines start with at most three spaces (a tab is not one), or follow ` · ` on a line, and are read outside comments and fenced or inline code (a fence closes on a line of the same character, at least as long), each exactly once. Indented code blocks are read as text. `Stages accepted` reads `none`, `1` or `1–N`, N the last stage confirmed in order (combined: `observability 1–N, SRE 1–M`). `Document status` reads `draft` until `acceptance.state` is accepted, then `accepted by NAME[, TITLE] on YYYY-MM-DD (REF)` with acceptance's `on` and `decision_ref`, and `by.name` in the name position: the first parts of the actor as commas and brackets split them ("Dana Lee" matches "Dana Lee" and "Dana Lee, sponsor", not "Sam Lee, Dana Lee"). The title is optional and is not checked against `by.role`. Free text in an older record is read loosely, as before: `by` as the whole value or as one whole comma-separated part of it (a role recorded alone confirms the role, not the name). `by.role` is the capacity the record checks, not the person's title. `acceptance.by`, when present, is text or `{name, role}` with no G18 error in its fields, and G18's check of who may set the state holds: validated and accepted record an actor (not absent, null or a placeholder), and a lead, a delegate or any `on_behalf_of` on them is not read. `Targets and verdicts` reads "not yet the client's" while an owner answer in either file is still provisional, the lead's or given on an owner's behalf (W03), else "the client's"; an answer with no recorded actor (no `answered_by`, nothing in `--decisions`) does not confirm "the client's". `Acceptance` names `acceptance.state` of the observability file (SRE alone: the SRE file), or "not yet technically complete" when unset; a value that is not a state is an error. In the body, a section not yet written carries `<!-- pending: stage N -->` or `stages N–M` (1–6, upwards; combined: `observability` or `SRE` first), an error once that stage is confirmed; any other pending wording is an error. From `ready_for_delivery` on, a comment or a placeholder outside code is an error; a link, a reference, a checkbox, a footnote, a number or record ids (`[E-101]`, `[D-12, D-14]`) are not placeholders. Prose is not read. Exit 0 prints `G21 ok:`; exit 1 is a G21; exit 2 is a summary, state or register that cannot be read. `tools/assessment-pdf.sh` builds only on exit 0 with that line | the summary is current, not history ([report.md](../templates/report.md)) |
| W01 | Warning: a stage in draft, handed over or returned while the stage before it is not confirmed | work started before its gate opened |
| W02 | Warning: the file records hours, but a review lacks `review_hours` or a confirmed stage `rework_hours`; reads "not measured" in [harness-metrics.md](harness-metrics.md) | same |
| W03 | Warning, and the gate stays open. An owner question still answered by the lead, or on someone else's behalf, means the summary says the targets and verdicts are not yet the client's, and a client acceptance state is refused (G18). Only the owner's own recorded answer is final. A stage marked `acting_as_owner` is history: it is named, and it does not by itself keep that line. The lead confirming a stage as lead is not this warning. **Structured form** (preferred): `answered_by: {name, role}` is read from its fields. Role lead is the lead; role delegate, or any `on_behalf_of`, is an answer on someone's behalf; role owner with no `on_behalf_of` is the client's own answer. **Free text** (`answered_by` as text, or Decided by from the register) is read from its wording with a small grammar, not an understanding of meaning. Values are compared after Unicode NFC, with case and spacing ignored; full-width brackets and commas count as separators; nothing is transliterated. A personal name is the lead only when `scope.lead` (or `scope.former_leads`) holds it. The value is the lead when it equals a lead name as a whole (a compound `scope.lead` such as "Ada Smith, architect" included), or when one of its parts, split at commas and round or square brackets and compared whole, is a lead role or a lead name ("Name, engagement lead", "Name (lead)", "Name [lead]" are the lead; "Adam" is not "Ada"; "DevOps lead engineer" is not a lead role). It is an answer on someone else's behalf, whoever gave it, when it has `answering`, `answered`, `acting` or `acted` then `for` or `as`; `on behalf of`; `on X's behalf`; `representing`; `in place of`; `delegated by`, `to` or `from`; `delegate of` or `for`; `authorized by` (or `authorised`); `proxy for` or `of`; or a part that is a proxy role (`delegate`, `proxy`) or someone's ("sponsor's proxy"). Only "not" immediately before the wording cancels it: "not acting for" is not a proxy; "never acting for" and "not only acting for" are. "deputy" is not a proxy role, since a deputy can own a decision in their own right: it warns W08 only. An `on_behalf_of` beside free text is a proxy too. Ambiguous authority is recorded in the structured form. That wording does not make its actor the lead. Review classes ([harness-metrics.md](harness-metrics.md)) read identity only; G18 reads identity for every client state and, for validated and accepted, proxy wording too | an outstanding provisional answer is not the client's; a past acting_as_owner mark is not |
| W04 | Warning: all six stages are confirmed and `acceptance` is unset. The gate stays open | confirming the stages does not accept the report, and access granted does not either |
| W05 | Warning: the file records hours, but a review lacks `prepared`; [harness-metrics.md](harness-metrics.md) then counts its findings as unrecorded, and the target is not read on the engagement | same |
| W06 | Warning: the file records hours, but a stage in draft, handed over, returned or confirmed lacks `harness` | same |
| W07 | Warning: a review prepared by a person, by someone other than the lead's role, while `scope.lead` names no lead. [harness-metrics.md](harness-metrics.md) cannot tell it from the lead's and counts it as unrecorded, so the target is not read | same |
| W08 | Warning: ambiguous authority. `answered_by` as free text, or Decided by recovered from the register (the message names which), has wording the check parses but cannot settle: the proxy wording of W03, brackets, or `for`, `behalf`, `delegat…`, `authori…`, `proxy`, `deputy` or `represent…` anywhere ("product owner for payments", "not acting for the sponsor", "Bo Chen, deputy"). Only W03's grammar makes an answer provisional; the rest is read as written. Record `answered_by: {name, role}` and, when someone answered for the owner, `on_behalf_of`; restating it with the same `answer_ref` is allowed within G12's grammar. Not raised on the structured form | the structured form says who answered and for whom; wording is only parsed |
| W09 | Retired in 0.23.0, as announced in 0.22.0: an actor recorded as free text, `acceptance.by` or a current `answered_by`, is now an error without `--strict`, G18 for `acceptance.by` and G17 for `answered_by` (the codes `--strict` used). The same rule is read by `lint`, `check`, `acceptance`, `summary` and the settlement of a supersession chain. Exempt: Decided by recovered with `--decisions`, the answer of a settled superseded question, and the frozen answer of a superseded question not yet settled, which is provisional instead (G17). The rule guarantees structured actors on current records, not on the whole document. The code is not reused | who answered and who authorized a client state are recorded, not parsed |
| W10 | Warning, under `--since`: a lead correction was added since REV. It names the names it removes, sorted, and lists the records in the file now that read differently than they would with those names restored (not a comparison with the file at REV; a record added since REV is listed too): each review by that name (self to independent, or unrecorded or assisted as harness-metrics.md reads it), each answer that was the lead's (now final, or provisional on an owner's behalf), and `acceptance.by`. The person checks each before committing; the correction stays in `scope.lead_corrections` as the record | a correction that changes classifications says which |

## In a stage run

The agent runs `check` for its stage before anything else and stops when it is blocked, naming
what it reports ([`rules/boundaries.md`](agent/rules/boundaries.md)); then it checks its stage's
required inputs, which the gate does not read, and stops on an empty one. It may set its own stage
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
it is until the next edit. Copy that cell into `answered_by` then, or restate it in the
structured form (`{name, role}`, with `on_behalf_of` for a proxy). The first such write, with
the same `answer_ref`, is the migration: with `--decisions` it has to match Decided by or restate
it within G12's grammar, and without `--decisions` it is the person's own reconciliation: the
check then verifies no identity. Run the migration as `lint --since PREV --decisions
decisions.md`. A missing row, an empty Decided by,
or a cell still in square brackets is not an actor. Reconcile it by hand and set `answered_by`.
After `answered_by` is recorded, changing it while `answer_ref` stays the same is a rewrite
(G12). A new decision ref is how a later answer supersedes it.

## Who answered, and on whose behalf

Record the structured form. Free text in a current `answered_by` is an error (G17; warning W09
until 0.22.0) in `lint`, `check`, `acceptance` and `summary`, as in `acceptance.by` (G18). A
superseded question's answer keeps the form it was recorded in: as history once its chain
settles, and as a provisional answer until then (G17). For example:

```yaml
questions:
  - id: Q-03
    answer_ref: D-07
    answered_by: {name: Dana Lee, role: owner}        # the client's own answer
  - id: Q-04
    answer_ref: D-08
    answered_by: {name: Bo Chen, role: delegate}      # provisional (W03)
    on_behalf_of: sponsor
  - id: Q-05
    answer_ref: D-09
    answered_by: {name: Ada Smith, role: lead}        # provisional (W03); Ada Smith is scope.lead
```

`role` says in what capacity the person answered: owner (the owner of the decision, in their
own name), lead (the engagement lead, in the client's place), delegate (someone else, for the
owner). `on_behalf_of` is beside `answered_by`, not inside it, because it says whose answer this
is rather than who gave it: it may stand beside free text or beside Decided by recovered from
the register, and a role owner answering for another owner sets it too. Any answer that is
not role owner without `on_behalf_of` is provisional, exactly as the lead acting as owner is:
the summary says "not yet the client's" (G21) and validated, ready_for_delivery and accepted
are refused (G18) until a new decision ref records the owner's own answer. Restating an answer
in the structured form changes how it is recorded, not who authorized it: a proxy answer
restated stays a proxy's.

If the lead changes during the engagement, add the former lead's name to
`scope.former_leads` when `scope.lead` changes (`lint --since` requires it: the lead's names only
grow). `former_leads` is a conservative, engagement-wide classification, not a history of who
was lead when: a former lead's answers, reviews and acceptance are the lead's for the whole
engagement, also those given before or after their time as lead. Without it, `lint --since`
refuses the change (G12), and a structured `role: lead` answer under the former name fails G17.

Three kinds of change are told apart:

- **Lead replacement** (supported): the new name goes into `scope.lead` and the old one into
  `scope.former_leads`. The former lead's classifications stay as they were: the former lead's answers stay
  provisional, their reviews stay self, their acceptance stays the lead's. The new lead's own earlier reviews and answers become the lead's too, since the classification is engagement-wide.
- **Identity correction** (supported, "Correcting the lead's names" below): a name recorded as
  the lead by mistake is removed by a correction in `scope.lead_corrections`, backed by a decision
  in the register. Without one, `lint --since` refuses any name leaving the lead's names (G12).
- **Authorization correction** (supported): an answer or an acceptance that was not the client's
  is superseded by a new decision ref that records the client's own decision (G12 for answers,
  G18 for acceptance). Editing who answered, or the lead's names, never does it.

### Correcting the lead's names

A name recorded as the lead by mistake (a typo of the lead's name, the wrong person) is removed
by a correction, not by editing the lead's names alone:

```yaml
scope:
  lead: Ada Smith
  former_leads: []                 # Bo Chen was listed here by mistake
  lead_corrections:
    - {name: Bo Chen, decision_ref: D-50, date: 2027-01-25}
```

Record the decision in the register first: who decided that the person was never the lead, and
why. Then remove the name from `scope.lead` or `scope.former_leads`, append the correction, and
run `lint --since PREV --decisions decisions.md`. The correction names a name that was the lead
at PREV, and its `decision_ref` is exactly one decision of the register: absent, or listed
more than once (whatever the Decided by values), is refused (G17), by lint, `check`,
`acceptance` and `summary` alike; without `--decisions` the check
refuses it, since it cannot be checked (G12). That the decision is about this name is the
reviewer's check: the tool resolves the id, not its text. A corrected name is not a
lead name in the same file, and is corrected once (G17). Corrections are appended, never edited
or removed: the list is the audit of what was removed and by which decision. A correction that
cannot be verified (no register given, a placeholder, a ref that is absent or listed more than
once) changes no authorization: every consumer reads its name as a lead name, as before the
correction, so a check fails closed.

The correction is engagement-wide, as `former_leads` is: the person was never the lead. W10
lists what it reclassifies: their reviews read as independent instead of self (when prepared by
a person alone and `scope.lead` names the lead), their free-text answers and answers recovered
from the register as the owner's instead of the lead's, so their answers stop being provisional
on the same `answer_ref` without a rewrite (G12). An answer recorded as `{name, role: lead}` on
the corrected name is not reclassified: it says they acted as lead. While it is current it fails
G17 until a new `answer_ref` records the answer again, or the question is replaced; once its
question is settled (superseded) it is history and keeps its recorded role. An acceptance state is not reclassified either: a validated or
accepted `by` that read as the lead's at PREV still fails G18 on the same decision ref.
`tools/harness-metrics.py` reads the same scope (`tools/parties.py`): the corrected name is not
the lead, and a malformed `lead_corrections` is H10. The correction is engagement-wide, so in a
combined engagement apply it to both state files in one change: where both are read together
(`acceptance`, G18; `summary`, G21) they must record the same corrections, compared as whole
records in any order (the name as the lead's names compare, `decision_ref` exactly, the date),
and the same lead's names: when both files name a lead, and always once either file records a
correction. `lint` reads one file and cannot see the other. Replacing a lead who was the lead is not a
correction: the old name goes into `scope.former_leads`.

A register conflict (the same decision id with two different Decided by values) is detected
when the check recovers an actor from the register for a question without `answered_by`. The
check does not reconcile the whole register against the actors the state file records.

When people are named rather than recorded as the role `lead`, `scope.lead` holds the lead's
name. Until it does, a personal name does not warn, and a structured `role: lead` may carry a
bare lead role; once it does, the structured name is exactly that name. An unfilled `scope.lead`, still in square
brackets, matches nobody and may stay that way. The role `lead` warns without it.

## Replacing a question

A question asked wrongly, or one a later decision makes moot, is not deleted once answered (G12),
and an open one may stay as the record of what was asked. A new question with its own id
replaces it, the decision to replace it is recorded in the register, and the old one carries the
mark:

```yaml
questions:
  - id: Q-03
    question: Which journeys page at night
    blocks: [3]
    answer_ref: D-07
    answered_by: {name: Ada Smith, role: lead}       # provisional (W03) while current
    superseded_by: Q-11
    superseded_ref: D-19                             # the decision to replace it, in the register
  - id: Q-11
    question: Which journeys page at night, per tier
    blocks: [3]
    answer_ref: D-20
    answered_by: {name: Dana Lee, role: owner}
```

A supersession is a narrow, audited exception; G10, G12 and G18 stay the baseline. It takes
effect (the old question is settled) only when all of these hold:

- the register is given (`--decisions`), and `superseded_ref` is exactly one decision there:
  absent, or listed more than once (whatever the Decided by values), fails G09 and settles
  nothing.
  That the decision names both questions and says what replaced what is the reviewer's check:
  the tool resolves the id, not its text;
- the whole chain is sound: every mark in it has both fields, names a question of the same
  file (ids compare exactly after stripping surrounding whitespace), and no chain makes or
  enters a cycle. A broken chain fails G09 for every question that leads into it, in lint,
  `check`, `acceptance` and `summary` alike;
- the last question of the chain is answered, and that answer holds: its `answer_ref` is not a
  placeholder and is exactly one decision of the register, and its actor passes G17 (free text
  does not). A replacement recorded against a decision nobody can find settles nothing (G09).

A settled question blocks no stage, its answer is not current (no W03 or W08, and free text is not refused) and not
provisional for a client acceptance state (G18) or the summary (G21), and its recorded actor is
history. The one exception: when the last answer of the chain is itself provisional (the
lead's, or a delegate's on an owner's behalf), the superseded answer keeps counting as
outstanding for G18 and G21 until an owner answers; gating (`check`, W03) treats the question
as settled. Its recorded actor is history: G17 checks its form, not its current authority. Until then the old question is
current. An answer it recorded in free text is frozen (G12 forbids restating it), so it is not
refused as free text: it reads as provisional (W03; G18 and G21 count it) until the chain
settles. That keeps the stages open while the replacement is worked on, and authorizes nothing.
An open one keeps blocking what it lists, so replacing a blocker with a question that
blocks a later stage does not open the earlier one, and a provisional answer it replaces still
counts. To stop a question blocking a stage, answer it, or answer the question that replaces it;
narrowing what an open question blocks without an answer is the withdrawal of
[owner-questions.md](../templates/owner-questions.md), with its own decision.

Under `--since` the mark is added once, with `--decisions`, and kept: removing it, or changing
either field (case and inner whitespace included), fails G12. What it replaced is frozen from
REV on, the change that adds the mark included (a question created with a mark since REV has
only the checks of a new question): the
superseded question's `question`, `blocks`, `answer_ref`, `answered_by` and `on_behalf_of` stay
exactly as they were, so a later answer goes on the question that replaces it. In
[owner-questions.md](../templates/owner-questions.md) the old row stays; its Answer cell reads
`[original answer]; superseded by Q-11` (or `superseded by Q-11` when it was open) and its
Decision cell `D-07; replacement D-19` (or `replacement D-19`).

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

`acceptance` is the check `tools/package.sh` runs before a final package. When a state file
records a supersession mark or `scope.lead_corrections`, the package needs the decision
register (`--decisions`, or `decisions.md` committed beside the manifest or at the repository
root) and passes it to this check and to G21; without it the package is refused. It prints
`acceptance ok: STATE` (`unset` when there is none) and exits 0 when the record holds, or exits 1
with one line per finding (G18). The record is read as lint reads it, from the observability
file, or from the SRE file when the SRE assessment is alone. In a combined engagement both files
are given, each with `scope.combined: true`. Each has its six stages confirmed once a state is
set, and from `validated` on neither has an answer that is still provisional; the SRE file
carries no acceptance record. The two dates that record those checks on the observability file
are not taken in place of the SRE file here, because the SRE file is read. From `validated` on,
every recorded answer, in either file, has a known actor (`answered_by`, or Decided by in
`--decisions`): an answer whose actor is unknown cannot be told from a provisional one.

### Who set the state

`by` has the form of `answered_by`, and `on_behalf_of` goes beside it on the record:

```yaml
acceptance:
  state: validated
  'on': 2027-01-20
  by: {name: Dana Lee, role: owner}                 # the client's owner, in their own name
  decision_ref: D-40
```

validated and accepted are the client's authorization. They need role owner, no
`on_behalf_of`, and a name that is not the lead's (`scope.lead` or `scope.former_leads`). The
check reads the fields, not the wording. A delegate, or an owner acting for another owner, is
refused for these two states; it is not held as provisional, because nothing later reconciles it
on the same record. Record the owner's own decision with a new decision ref.
ready_for_delivery is a record, not an authorization: role lead (`{name: Ada Smith, role:
lead}`) or a delegate may set it. technically_complete needs no `by`; when one is given, its
fields are checked the same way. The summary check (G21) applies the same rule before it
reads Document status.

The check validates the recorded actor's identity and capacity against the state file. Whether
the decision register supports that authorization is for the person reviewing it to verify.

Free text in `by` is refused (G18). From 0.21.2 to 0.22.0 it warned W09 for a migration
period, because the check cannot tell a record written before the structured form from text
written today; 0.22.0 announced the change and 0.23.0 made it. Old text is still read from its
wording, so the other checks report on it too. To move it, restate it once on
the same decision ref, within G12's grammar for answers, and run `lint --since PREV`: "Dana Lee,
sponsor" becomes `{name: Dana Lee, role: owner}` (or `{name: "Dana Lee, sponsor", role:
owner}`), the lead's name becomes role lead, and "Bo, acting for the sponsor" becomes `{name:
Bo, role: delegate}` with `on_behalf_of: sponsor`. The restatement is the mapping: adding
`on_behalf_of` beside text is not one. Another name, another role, or text outside that grammar
is a change of approver and needs a new decision ref. So is an actor added to a decision ref
that recorded none, on the same state or a forward step: the first actor of a decision comes
with its decision ref. `tools/package.sh` refuses a package whose `acceptance.by` is free text,
through the `acceptance` command, and the summary check (G21), which `tools/assessment-pdf.sh`
runs before a report with the summary is built, refuses it too.

Tests: `tools/tests/test_stagegate.sh` (a sound file passes; one fixture per rule fails; the
gate opens and stays shut as the state says; `--since` catches edits, to review files too, in both layouts).
