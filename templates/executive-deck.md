# Executive deck — read-out skeleton

The talk version of the assessment report, built from its summary chapter (`summary.md`, from
[report.md](report.md)) and the chapters of stages 2, 4, 5 and 6; the Source column names which.
Most buyers read slides; the report stays the record, the deck is what is presented. Build it
in whatever slide tool the client uses; this file fixes the order and the content.

Deliver the format the buyer asked for (lessons, 9): if they asked for a one-page answer, the
deck is slides 1, 2, 5 and 13.

## Rules

- **One claim per slide, and the title states it.** "Checkout is not measured", not
  "Checkout monitoring".
- **Every number traces to a finding** (F-NNN on the slide, small). A number without a finding
  is cut.
- **Maturity is a profile**, never an average or a single score.
- **The appendix is not in the talk.** Inventories, query lists and question logs stay in the
  evidence bundle.
- **No tool screenshots without a caption** that says what the reader should see in them.
- **The last slide asks for a decision**, with who decides and by when.
- **The deck names the acceptance state** the engagement state holds: technically complete,
  validated by the client's owners, ready for delivery, or accepted. When the state is unset,
  slide 1 says "not yet technically complete". That phrase is not a state in the file. It does
  not say the client accepted the report because the six stages are confirmed, or because access
  was agreed.

## Slides

| # | Title (a claim) | On the slide | Source | Not on the slide |
|---|---|---|---|---|
| 1 | [The answer to the buyer's question, in one sentence] — e.g. "Your checkout is not measured: the dashboard counts confirmation pages" | The buyer's question in their words; the answer; the acceptance state; the decision we will ask for | Summary §1 | Method, team, agenda |
| 2 | [What it costs today] — e.g. "A slow payment provider is reported to customers as their card being declined" | Two or three consequences for customers or revenue, each with its finding | Summary §1, stage 4 | Technical cause in detail |
| 3 | [What we looked at] | Assessment type; scope (journeys, services, tools), evidence types used, period; what the data cannot tell us | Summary §2, chapters' §2 | Interview lists, tool inventory |
| 4 | [Where you are] | Maturity profile (combined: one per type): one row per dimension, level, coverage, confidence; not-scored dimensions shown as gaps | Summary §4, stage 5 | An average, a radar chart without the evidence column |
| 5 | [Finding 1 as a claim] | What we see, why it matters, what follows; the evidence in one line (query, code path, export) | Finding F-NNN | Full query text |
| 6 | [Finding 2 as a claim] | As slide 5 | Finding F-NNN | As slide 5 |
| 7 | [Finding 3 as a claim] | As slide 5 | Finding F-NNN | As slide 5 |
| 8 | [What you already have that we build on] | The client's own investigation or tool and what it gave us | Summary §2, playbook principle 6 | Criticism of the client's team |
| 9 | [Target: every failure has an address] | The target model in one picture: journey → function → signal → SLI → threshold → owner, for one tier-1 journey | Stage 2, spec set | All journeys at once |
| 10 | [What moves the most, first] | Three or four recommendations ordered by impact over effort, each with its findings and effort size | Summary §5, stage 6 | The full recommendation list |
| 11 | [Roadmap] — e.g. "Five weeks to a checkout that is measured, on four assumptions" | Milestones closed by demonstration, accountable owner per milestone, effort ranges (dates once the executor is known); the assumptions | Summary §5, `roadmap.md` | Gantt detail, task lists |
| 12 | [What it needs from you] | Client obligations and decisions per milestone: owners, people, access | Roadmap, commitment baseline | Our staffing |
| 13 | [Decision requested] | The decision in one sentence; the options if there are several; who decides; by when | Summary §8 | New information |

Optional, after slide 13 and only on request: the next step as a format (`offerings.md`), with
its scope limits and duration.
