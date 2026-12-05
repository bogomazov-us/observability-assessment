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
card"). A card opens at a table headed by its id (`| REC-NN | Linked findings | …`) or at a
heading `### REC-NN …`, and its owner is its `**Owner.**` line. The owner passes when it names
a person; a role alone passes only while an open owner question asks who owns that card. Every
card in a first engagement had a role as owner, so no one was asked to accept the work.

- **A person, not a role.** The check reads the form, not the meaning: the owner is written
  "Name, role" (or "Name (role)"), the form `tools/stagegate.py` reads for who answered a
  question. It is split at commas and brackets by `tools/parties.py`, as that value is; it names
  a person when it has two parts or more and the first holds a letter and none of the role words
  in `parties.ROLE_WORDS` (team, lead, owner, manager, engineer, head, platform, DevOps, SRE,
  …), whole words, case ignored. "Bo Chen, payments technical owner" passes; "platform team",
  "DevOps lead", "platform team, DevOps", "Bo Chen" alone (no role to say who he is to the
  client) and a placeholder in square brackets do not.
- **An open owner question.** A role alone passes when the owner line cites a `Q-` id that is
  a row of a batch given with `--owner-questions` (a table whose first column is Q), that row
  names the card's `REC-` id, and it is open: no `D-` id in its Decision cell and no text in its
  Answer cell. An answered question no longer excuses the role: write the owner it named.
  Without `--owner-questions` the question is not verifiable: the run prints a note and passes.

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
| RC10 | Every `REC-` card has an `**Owner.**` line naming a person ("Name, role"), or a role and an open `Q-` that names the card; a file given has at least one card | report.md, "Recommendation card"; [stage 6](agent/stage-6-recommendations.md) |

## What it does not do

- It does not judge a claim, a severity or a window: a well-formed wrong finding passes.
- The D- id shows that a decision was recorded, not who wrote the file or that the evidence
  holds.
- RC10 does not know people. A name holding a role word ("Ada Head") is refused, and a role
  the list lacks, written as "Name, role" ("Payments, checkout"), passes; the lead reads the
  owners at confirmation. Role words are English. Whether the person accepted the card, and
  whether the open question asks who owns it rather than something else, stay the lead's call.
- RC10 reads the question's state from the batch file only. An answer recorded in
  `engagement-state.yml` or the register and not yet in the batch reads as open.
- It reads records by their ids. A record kept in another format (a ticket system, a
  spreadsheet) is not seen: export it, or leave the option out and read the note.

Tests: `tools/tests/test_recordcheck.sh` (fictional records of both types in
`tools/tests/fixtures/records/` pass; a broken copy trips each rule; the catalog check and the
finding check agree on the same catalog; cards with a named owner or an open owner question
pass, a role alone, an answered question or one about another card does not) and
`tools/tests/test_report_pdf.sh`.
