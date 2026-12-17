# Tools

Small, read-only helpers for the steps of the method that are mechanical. They speed up
collection and checking; they never replace the evidence rule. Python 3.10+ with PyYAML, bash.
The kit is tool-agnostic: it names classes of capability, never a product.

| Tool | Use it | Doc |
|---|---|---|
| `tools/collect/code-scan.sh` | Week one: leads in the client's code (RUM, correlation, agents, errors inside HTTP 200) | [collect.md](collect.md) |
| Estate export by object class | Week one: what to export from whatever monitoring tool the client runs | [collect.md](collect.md) |
| `tools/speclint.py` | Blueprint: check the chain function → signal → SLO → alert → runbook before each review round | [speclint.md](speclint.md) |
| `tools/assessment-pdf.sh` | Each accepted stage: rebuild the assessment report and the evidence bundle from a manifest of stage sources, sections chosen per file; ids in the report must resolve in the bundle | [report.md](../method/report.md) |
| `tools/package.sh` | Delivery: build the hand-over from one commit, the two PDFs and the manifest's `deliver` files with SHA256SUMS, in a folder and a zip; refuses working files, embedded resources, and a final package whose state or summary does not pass | [report.md](../method/report.md), "Final build" |
| `tools/render-pdf.py` | Called by `report-pdf.sh`: render HTML to PDF loading no resource the document asks for, except a base64 `data:` PNG or JPEG written into the source and decoded in full; a refused or failed render, once its temporary file exists, leaves no PDF at the output, an earlier one included, as far as the file system lets it be removed | its header |
| `tools/report-pdf.sh` | Every stage: build a stage report or its evidence bundle into a PDF with one style (`tools/report.css`) and check that every cited id reaches its text; the renderer (`tools/render-pdf.py`) loads no resource a source points at (a `data:` PNG or JPEG in the source excepted) | [stage-report.md](../templates/stage-report.md) |
| `tools/agent/init-engagement.sh` | Once per engagement: set up the engagement repository for the agent stages (instructions for the agent with the paths filled in, state file, facts ledger, decision register; skills optional) | [agent/setup.md](agent/setup.md) |
| `tools/agent/prompt.sh` | Each agent stage: assemble the stage's task prompt with the rule files it names | [agent/README.md](agent/README.md) |
| `tools/agent/skills/install.sh` | Optional, per engagement: install the stage and rule skills, pointed at this kit checkout | [agent/skills/README.md](agent/skills/README.md) |
| `tools/stagegate.py` | Each agent stage: may it start (the stage before confirmed, its blocking questions answered); is the state file sound and unrewritten | [stagegate.md](stagegate.md) |
| `tools/recordcheck.py` | Stage 4 and every review: each finding in its template's form, with a reason for its severity, and every F-, G-, E- and D- id it cites resolving to a record; the evidence catalog check `report-pdf.sh` runs | [recordcheck.md](recordcheck.md) |
| `tools/harness-metrics.py` | Pilot engagements: the harness measures from the records (strict and lenient acceptance on findings with a verdict, person hours per stage, agent elapsed, active and person waiting time, harness notes, re-checks as a sample) | [harness-metrics.md](harness-metrics.md) |
| `tools/replay.py` | Replay of a confirmed stage 4 (in progress): the retention check every replay command runs first, on the leave recorded in `replay/retention.yml`; the snapshot of either assessment type, and `verify`, which checks it in the store against its manifest; the eligibility sheet; `withdraw`, `reauthorize`, the deletion inventory and `purge-check` | [replay.md](replay.md) |
| `tools/maturity.py` | Assessment: check the maturity scores against the scoring rules and print the profile | [maturity.md](maturity.md) |
| `tools/baseline.py` | SRE assessment, week one: baseline numbers (incidents, DORA keys, pages) from CSV exports, each with its method and window | [baseline.md](baseline.md) |

Output goes into the engagement repository, sanitized, never into this kit. Tests:
`scripts/test-tools.sh`.
