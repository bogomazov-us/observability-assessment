# Record check

`tools/recordcheck.py` checks that the records of an engagement hang together: the evidence
catalog of a report, each finding against the records it cites, and the owner of each
recommendation card. It reads Markdown in the
kit's own formats; no record carries extra metadata for it. A clean run says the form is right
and every cited id leads to a record. It never says a claim is true: that is the re-check and the
owner's verdict.

```
tools/recordcheck.py catalog report.md [more sources] [--external other-stage.md]
tools/recordcheck.py findings findings/F-*.md \
    --catalog stage-4-evidence.md --gaps stage-3-gap.md \
    --owner-questions owner-questions.md --decisions decisions.md
tools/recordcheck.py cards recommendations.md --owner-questions owner-questions.md
```

`catalog` is the check [`report-pdf.sh`](../templates/stage-report.md) runs on its sources: every
cited `E-` id has an entry (in the sources or an `--external` catalog), no id is defined twice,
and every entry states its window, result and limits. Entries are headings `### E-NNN — name` with
"Checked at" or "window", "Result" and "Limits" lines, or table rows whose first cell is the id
under Window (or Checked at), Result and Limits columns. Sources without a catalog and no
`--external` are not checked.

`findings` checks each finding file and what it cites. Every option is optional; a record not
given is not guessed: the run prints a note that those references are "not verifiable" and
passes nothing in its place. `--findings` defaults to the folder of the first file.

An id is defined by a heading such as `### G-01 — …` or by a table row whose first cell is the
id; RC09 counts definitions, not mentions in prose. The stage 3 report names each `G-` id twice:
a row of the main results table, then the id's own record under a heading. So when a file gives
a `G-` id a heading, the heading defines it and a table row of that id in the same file refers
to it. A gap list kept as a table alone is still defined by its rows. Two headings of one id, or
two rows of an id with no heading, fail RC09. `E-` and `D-` ids are read as before: the report
form puts an `E-` id in the first cell of no table, and the decision register is a table with no
headings. `F-` ids are defined by their file names, not by this rule.

`cards` checks the `REC-` cards of stage 6 ([report.md](../templates/report.md), "Recommendation
card"). Every card in a first engagement had a role as owner, so no one was asked to accept the
work. A card opens at a table headed by its id (`| REC-NN | Linked findings | …`) or at a
heading `### REC-NN …`; the first table under that heading with the same id is the same card,
and any other is a card of its own, so an id used twice is an error. A card has exactly one
`**Owner.**` line. A line indented deeper than that bullet continues it, unless it is itself a
heading, a table row, a bullet or a bold field. Text in a fence (```` ``` ```` or `~~~`, closed
by the same character, at least as long) is not read. A stage 6 with no card says so on a line
of its own, `**No recommendation cards.**` and the reason; a file with neither a card nor that
line fails, and so does that line beside cards, or with no reason or a placeholder in it.

- **A person, not a role.** The check reads the form, not the meaning: the owner is written
  "Name, role" (or "Name (role)"), the form `tools/stagegate.py` reads for who answered a
  question. Full-width brackets and commas read as their ASCII forms, as in `tools/parties.py`.
  Square brackets are a template placeholder anywhere in it ("[Name], platform lead", "Ada
  Smith, [role]"), read before the owner is split at commas and brackets. It names a person
  when it has two parts or more, the first holding a letter and none of the role words in
  `parties.ROLE_WORDS` (team, lead, owner, manager, engineer, head, platform, DevOps, SRE, …),
  whole words split at hyphens and apostrophes too, case ignored, and a later part holding a
  letter. "Bo Chen, payments technical owner" passes; "platform team", "DevOps lead", "platform
  team, DevOps", "Platform-Engineering, checkout" and "Bo Chen" alone (no role to say who he is
  to the client) do not.
- **An open owner question.** A role alone passes when the owner line also cites a `Q-` id
  ("Head of e-commerce (Q-05)"). A `Q-` with no role beside it does not, nor one beside
  "unknown", "TBD", "TBC", "TBA", "n/a", "none", "nobody" or "to be named". The question is a
  row of a batch given with `--owner-questions`: a table whose first column is Q and which has
  the columns Question, Answer and Decision, once each and by those exact names ("Answer
  options" is not Answer), as in [owner-questions.md](../templates/owner-questions.md); a table
  headed Q otherwise is an error, and so is a row whose cell count differs from its header's (an
  escaped pipe, `\|`, stays inside its cell). A batch inside a fence is an example and is not
  read. The question asks who owns the card: its Question cell names the card's `REC-` id and a
  word of "own" (owns, owner, ownership): "Who owns REC-05?". It is open while its Decision cell
  holds no `D-` id and its Answer cell holds nothing, a dash, a placeholder in square brackets,
  "n/a", "open", or text starting "pending", "awaiting" or "waiting". With a `D-` id it is
  answered: write the owner it named. With the Answer "withdrawn" the question was withdrawn:
  name an owner or cite a new open question. With other Answer text and no `D-` id the answer is
  not yet recorded, and the card fails too: the lead reconciles the answer before the owner
  changes. A `Q-` id defined twice, in one batch or across batches, is an error naming both
  places.
- **Not verifiable.** Without `--owner-questions` a cited question cannot be checked: the run
  prints a note, counts such cards apart in its summary line, and passes; with `--strict` it
  fails them.

Exit 0: clean (notes allowed). Exit 1: violations, one line each on standard error as
`file:line: RULE message`. Exit 2: a file cannot be read. Needs Python 3.10+.

## Rules

| ID | Check | Where the rule is written |
|---|---|---|
| RC01 | The file is `F-NNN.md` and its title starts with the same id | [records.md](../method/records.md) |
| RC02 | The status table (the first table with a Status column; none is an error) gives a status (assumption or one of the five verdicts) and a date, YYYY-MM-DD | [finding.md](../templates/finding.md) |
| RC03 | A `**Severity:**` line: P1, P2 or P3, and a reason on the same line: any text with a letter, in any language. Whether the reason is good stays the reviewer's call | finding.md, "Severity" |
| RC04 | *What we see* cites at least one `E-` id; *Confidence and limits* has text after its level (high, medium, low): what the evidence does not establish, in any language | finding.md |
| RC05 | Every F-, G-, E- and D- id cited resolves to a record given; the D- ids of the verdict batch resolve in the register | [evidence rule](agent/rules/evidence.md) |
| RC06 | Every catalog entry given states its window, result and limits | [stage-report.md](../templates/stage-report.md) |
| RC07 | A confirmed finding has a row in the verdict batch confirming it with a D- id; one D- id may cover several findings | finding.md, "Verdicts" |
| RC08 | The finding's status agrees with its verdict in the batch | finding.md, "Verdicts" |
| RC09 | No E-, G- or D- id is defined twice in the records given. A G- id with a record of its own is defined by that record; its row in the results table is a reference | records.md, [stage-report.md](../templates/stage-report.md) |
| RC10 | Every `REC-` card, each id defined once, has one `**Owner.**` line naming a person ("Name, role", no placeholder), or a role and an open `Q-` whose Question cell asks who owns the card; each `Q-` defined once, in batches with Question, Answer and Decision columns and full rows; a file given has a card or the `**No recommendation cards.**` line with its reason | report.md, "Recommendation card"; [stage 6](agent/stage-6-recommendations.md) |

## What it does not do

- It does not judge a claim, a severity or a window: a well-formed wrong finding passes.
- The D- id shows that a decision was recorded, not who wrote the file or that the evidence
  holds.
- RC10 does not know people. A name holding a role word ("Ada Head") is refused, and a role
  the list lacks, written as "Name, role" ("Payments, checkout"), passes; the lead reads the
  owners at confirmation. Role words are English. Whether the person accepted the card stays the
  lead's call, and so does a question that names the card and a word of "own" but asks
  something else.
- RC10 reads the question's state from the batch file only. An answer recorded in
  `engagement-state.yml` or the register and not yet in the batch reads as open.
- It reads records by their ids. A record kept in another format (a ticket system, a
  spreadsheet) is not seen: export it, or leave the option out and read the note.

Tests: `tools/tests/test_recordcheck.sh` (fictional records of both types in
`tools/tests/fixtures/records/` pass; a broken copy trips each rule; the catalog check and the
finding check agree on the same catalog; cards with a named owner or an open owner question
pass, a role alone, an answered question or one about another card does not) and
`tools/tests/test_report_pdf.sh`.
