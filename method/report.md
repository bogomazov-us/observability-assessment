# The report: from stage to acceptance

**What is here:** how the stage chapters become one assessment report and one evidence bundle,
the manifest that assembles them, and how the report is closed, accepted and handed over. **Read it when:** a stage is accepted and its chapter joins the report, or the assessment
closes. Writing a chapter: the [stage-report skeleton](../templates/stage-report.md).

## One report for the whole assessment

The client reads two documents, not one per stage and per round: the **assessment report** and
the **evidence bundle**.

| Chapter | File ([path table](../tools/agent/setup.md#artifact-paths)) | Written by | Accepted when |
|---|---|---|---|
| Summary, first | `summary.md`, from [report.md](../templates/report.md) | The lead, rewritten at each accepted stage | The sponsor accepts the report |
| One per stage, in order | The stage's notes file ([per stage](../templates/stage-report.md#per-stage)) | The agent drafts it at stage N, or the lead writes it from the [skeleton](../templates/stage-report.md) | The lead sets the stage `confirmed` and its document status `accepted` |

When the lead answered an owner question, or confirmed a stage in the client's place,
`tools/stagegate.py` warns (W03) and the summary states that targets and verdicts are not yet
the client's. A stage the lead confirms as lead, which is the lead's role, is not that warning.
The warning does not accept or reject the report.

Sources stay per stage, each fixed at its commit. At each accepted stage the lead adds its lines
to `manifest.txt` in the working folder, rewrites `summary.md`, and builds both documents with
`tools/assessment-pdf.sh`, which first checks the summary against the engagement state and
builds only when that check ran and passed ([stagegate G21](../tools/stagegate.md)); the decision
register is `--decisions`, else `decisions.md` beside the manifest or at the repository root; after stage 6 that build is the final report. The manifest then:

```text
report    summary.md
report    inventory.md            1 2 3 5
report    stage-2-notes.md        1 2 3 5
report    stage-3-gap.md          1 2 3 5
report    stage-4-notes.md        1 2 3 5
report    stage-5-notes.md        1 2 3 5
report    recommendations.md      1 2 3 5
evidence  inventory.md            4 A
evidence  stage-2-notes.md        4 A
evidence  stage-3-gap.md          4 A
evidence  stage-4-notes.md        4 A
evidence  findings/F-001.md
evidence  stage-5-notes.md        4 A
evidence  recommendations.md      4 A
```

- **The report** takes sections 1, 2, 3 and 5 of each chapter; only the summary is rewritten.
- **The bundle** holds the records (section 4; at stage 4, a line per finding file) and every
  evidence catalog (Appendix A). Stages keep their own `E-` ranges (stage 1 E-1xx, stage 2
  E-2xx …), so the catalogs join without renumbering; an id cited in the report must resolve in
  the bundle, or the build fails.
- **Neither** carries section 6 or Appendix B: the conditions serve the review, and the change
  history is one table in `summary.md`, a row per stage and per accepted change. Working files —
  question lists, confirmation batches, drafts, review rounds — stay in the engagement's
  repository as history; they reach the client through the result they produced.
- The version of both is the commit in the footer. The roadmap is a document of its own
  ([roadmap.md](../templates/roadmap.md)).

## The manifest

`manifest.txt` picks the chapters of the assessment report and the evidence bundle;
`tools/assessment-pdf.sh` builds both from it, and other renderers may read it too. Its format
is a contract, the same as in the tool's header; a change to it is a change to both.

| Rule | Format |
|---|---|
| Line | Words separated by spaces: `report` or `evidence`, the source path relative to the manifest (no spaces; written plainly, no leading `/` and no `.` or `..` part), then the selectors, if any. Blank lines and lines starting with `#` are ignored |
| Hand-over | `deliver` and a path: a file handed to the client as it is (the roadmap, the spec set), packaged with the two PDFs by `tools/package.sh`. Not a chapter: one path per line, no selectors. On any line, report and evidence included, a path that is hidden, under `__MACOSX`, `scratch`, `progress`, `reviews` or `exports`, outside the manifest's folder, or not a regular committed file is refused by `tools/package.sh` even when listed |
| Type | `assessment observability` or `assessment sre`, anywhere, once per type. Without one: a path under `sre/` makes it SRE, any other observability, except the shared `summary.md`, `owner-questions.md` and `findings/` |
| Order | Each line is one chapter of its document, in the order listed; a file may be listed on several lines |
| Selection | No selector: the whole file. A selector takes each `## ` section whose heading starts with it, after an optional `Appendix `, as a whole word (`1` takes `## 1. Result`, not `## 10.`; `A` takes `## Appendix A.`), up to the next `## `, its `### ` subsections included. With selectors, text before the first `## ` is dropped |
| No `## ` sections | A file without them (`summary.md`, a finding, `sre/service-catalogue.md`) is listed without selectors; with one, its chapter is its title only, and the build reports a selector that matches nothing |
| Title | The file's first `# ` heading, with a leading "Observability assessment", "SRE assessment" or "Observability and SRE assessment" and its separator (em dash, comma or hyphen) removed and the first letter raised: `# SRE assessment — stage 1: inventory` gives "Stage 1: inventory" |
| Errors | An unknown first word or type, a missing source, or no `report` line: exit 2 |

The report notes a table wider than five columns; the bundle holds records, set landscape,
without that note.

## Closing the report

The sponsor accepts the report once, after stage 6 ([roles](records.md#roles)). The
lead closes it in this order; an agent may draft steps 1 to 3 but sets no status and records no
decision.

1. **Closing check.** List every decision, question and card id the summary or a chapter calls
   open, pending or waiting, and look each up in the decision register and the facts ledger.
   For one the register has closed, correct the summary to the current position; the chapter
   is history and keeps its text, with a dated note at its top ("Later (YYYY-MM-DD): D-14
   closed this; see the summary."). Every decision reference names its record ("D-12",
   "ADR-007 item 3"); a bare "item 3" is fixed.
2. **Answers against earlier decisions.** Every answer recorded since the last accepted stage is
   read against the earlier decisions on the same cards and targets and against the confirmed
   targets. A conflict goes back to the owner as a new question, one card or record per option;
   it is never settled in the text.
3. **Hand-over.** Section 9 of the summary ([report.md](../templates/report.md)), from the register and the
   roadmap: the open decisions and their deciders; the decided `W-` items not yet scheduled,
   each with a named owner; what only the client can do, the assessment being read-only. Filing
   the `W-` items as tickets in the client's tracker is offered; the client files them.
4. **Acceptance.** The sponsor accepts in writing. The lead records it as a `D-` row, sets
   `acceptance.state` to `accepted` with who, the date and that row's id, sets the summary's
   document status to accepted with the same who, when and id, and adds a row to the summary's
   changes table. The state is set explicitly. With `--since` it moves one step at a time,
   through technically complete, then validated by the client's owners, then ready for delivery,
   then accepted. Skipping a step, deleting the state, or changing who approved it on the same
   decision ref fails, including on a forward step. Entering accepted needs a new decision ref,
   the sponsor's. An accepted record that is unchanged passes the check. An earlier state, or a
   correction, is a new decision ref. The first
   technically complete state may be undated. Reopening or correcting a dated acceptance
   carries a date that is not before the previous one, and not before stage 6. `validated` and
   `accepted` are the client's authorization: `by` is who authorized them, recorded as
   `{name, role: owner}`, not the lead and not on someone's behalf. `ready_for_delivery` is the
   record that the package is ready: `by` is who recorded it, and it may be the lead (role
   lead). Six confirmed
   stages do not set it, and access agreed does not either. `tools/stagegate.py` checks the
   value (G18) and warns when the stages are confirmed and the state is still unset (W04).
   The summary and the executive deck name the state the file holds, or "not yet technically
   complete" when it is unset. That phrase is not a state in the file. A client state is
   refused while an owner answer is still provisional (the lead's, or given on an owner's
   behalf); `technically_complete` may
   stand then. A past `acting_as_owner` mark does not block the later states. Document status
   becomes accepted only when the state is `accepted`.
5. **Final build.** Both PDFs are rebuilt with `tools/assessment-pdf.sh` from the merged commit
   that carries the acceptance, the version in their footer. Earlier drafts are removed from
   wherever the client reads the report, so only the accepted pair remains. What is handed over
   is built by `tools/package.sh`: the two PDFs, the files on the manifest's `deliver` lines and
   their SHA256SUMS. Only the files the package reads are taken from one commit: the manifest,
   its sources, the state files and the decision register. The package excludes paths under
   `replay/` and the store named in `replay/retention.yml`. Earlier stores and workspaces in
   `replay/inventory.yml` remain protected even without the retention record. The check covers
   committed and working records, including the trees replaced by `--replace`. This applies to drafts too. Original deliverables still package even if a replay
   snapshot holds identical copies. A final package opens with the
   summary (`report summary.md` is its first report line), so G21 runs on it, and is built only
   from a `ready_for_delivery` or `accepted` record that passes G18, every recorded answer with
   a known actor; in a combined engagement both state files have six confirmed stages and no
   provisional answer from `validated` on, and only the observability file records acceptance.
   A state that records a supersession or a lead correction needs the decision register, which
   the package passes to G18 and G21; without it the final package is refused.
   `--draft` builds at any state and always marks the version draft; a draft of an accepted
   engagement keeps its summary as it is. No source on any manifest line may be a working file
   (hidden, scratch, progress, reviews, exports, `__MACOSX`), outside the folder, or a link,
   and a report or evidence source does not embed an image file, an HTML resource or a CSS
   `url()`: a figure is handed over on a `deliver` line, or written into the source as a base64
   `data:` PNG or JPEG (at most 5 MiB and 40 megapixels; the renderer decodes it in full and
   refuses one that does not decode as its type), which is part of the listed text. Its pixels
   are not read by any check: a screenshot is reviewed by eye for names, hosts, credentials and
   personal data before it is committed, like any text, and its metadata stripped. The renderer loads no resource a source points
   at (that image excepted), so such a source stops the build even when the scan misses it. Nothing else leaves: not the folder, not a copy
   of the repository.

A decision taken after acceptance changes the summary by a new version and a row in its changes
table; the chapters get only a dated "Later" note.
