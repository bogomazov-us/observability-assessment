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
