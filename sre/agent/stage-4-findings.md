# SRE stage 4 — findings

*Assemble `tools/agent/prompt.sh --assessment sre 4`. Replace bracketed values.
For original Replay-enabled starts, insert `--replay DIR` before 4. No checkpoint, no work or logging.*

**Mode:** approvals throughout; auto mode is not allowed
([agent mode](../../tools/agent/README.md#agent-mode)).

---

Draft SRE findings from confirmed targets and gaps. Reconcile human drafts
([measuring the harness](../../method/agent-harness.md)). A person rechecks evidence and sets status.

## Rules

The rule files in [`rules/`](../../tools/agent/rules/) apply to this stage:
[boundaries](../../tools/agent/rules/boundaries.md), [evidence](../../tools/agent/rules/evidence.md),
[claims](../../tools/agent/rules/claims.md),
[owner questions](../../tools/agent/rules/owner-questions.md) and the
[progress log](../../tools/agent/rules/progress-log.md), with N = 4. The boundaries below are
this stage's own and add to the common ones. The [stage 4 reference](reference/stage-4-reference.md)
binds as if it were in this prompt.

## Boundaries

- Read-only on every client system: you never run a restore, failover, rollback, load test or
  fault injection to see what happens.
- One claim per finding. Every statement under *What we see* cites its evidence: the export
  file and row, the incident or pipeline run id, file:line in infrastructure as code or code,
  or the `S-`, `T-` or `B-` row.
- Every finding is drafted with status **assumption**. You never write *confirmed*.
- Look for evidence where [evidence sources](../../tools/agent/reference/evidence-sources.md)
  says it usually lives; not there, ask the owner before concluding it is absent.

## Inputs

| Input | Where |
|---|---|
| Gap per service and dimension, confirmed | `sre/stage-3-gap.md` |
| Targets and tiers, confirmed | `sre/targets/`, `sre/service-catalogue.md` |
| Stage 1 records: inventory rows, exports, baseline numbers | `sre/inventory.md`, `sre/exports/`, `sre/baseline.md` |
| Findings already written, status assumption *(optional)* | `findings/` |
| Facts ledger | instructions file |
| Finding template | `templates/finding.md` |
| The client's own reliability work, if any *(optional)* | [folder] |

## Method

0. Before assigning ids, reconcile candidates against `findings/` and one another
   (reference, Reconciliation). Preserve existing files. Record overlaps and uncertainties
   in `sre/stage-4-notes.md` for human review. A new finding takes the next free id; no id is reused.
1. Walk the chain per tier-1 service: tier and owner → target → measurement → the mechanism
   that keeps the target (page, rollback, restore, headroom) → a record that it worked. Each
   broken or unproven link is a candidate finding.
2. Treat each stage 3 gap against a confirmed target as a candidate. Run every reference
   dimension check.
3. Each *not measured* baseline number is a candidate: why unavailable and what it hides.
4. Collect evidence per candidate. No evidence, no finding.
5. *Why it matters* gives customer or business impact. *What follows* names action, owner
   role and model dimension (e.g. SRE dimension 9).
6. Credit and build on client work.
7. Bound claims and causes by scope and window. Say what remains unchecked.
   Distinguish missing evidence from proven absence.
   A decision record that adopted a reading is not evidence for it: cite the code and its
   version, or a query.
8. **Combined format.** The observability findings share `findings/` and the `F-` sequence:
   read them as in step 0, and check the folder again before each new file. An overlap topic
   names the dimension where it is scored (reference).

## Closing criterion

Carry confirmed scope, owner and observable pass conditions into each criterion.
Leave missing requirements as open owner questions. Examples of records to require from client tests:

- Availability: a smoke test alone cannot establish the SLO. Require journey results
  from every required location over the full SLO window.
- Recovery: distinguish restore from empty-store startup. Neither proves service recovery.
  Require successful user journeys, elapsed time against RTO and data loss against RPO
  where applicable. Use the time to a passing journey and the age of recovered data.
- Backups: for each store, require evidence that both missed and failed backups alert
  the accountable responder. A firing alarm alone cannot prove delivery.

## Output

The stage report, `sre/stage-4-notes.md`, follows
[`stage-report.md`](../../templates/stage-report.md) and its chain for this stage; the progress
log, the decision register and the target model travel with it as files at a stated commit,
cited, not reprinted.

1. One file per finding, `findings/F-NNN.md`, in the `templates/finding.md` format: status
   *assumption*, today's date, source, evidence level (browser / agent / tenant / document
   only), severity with its reason (read with the reference), the three statuses, confidence
   and limits, the closing criterion, and under each claim its `E-` ids. Candidates whose
   fixes differ are separate findings.
2. `sre/stage-4-notes.md`: one page of result first, then the sections of the
   [reference, Output](reference/stage-4-reference.md#output), ending with the verdict batch,
   no verdict filled in.

## Self-check before handing over

- [ ] Every claim has an Evidence line a reviewer can re-run without asking.
- [ ] Every finding is status *assumption*; none says *confirmed*.
- [ ] Every *What follows* names an action, an owning role and a dimension with its model.
- [ ] Every *not measured* baseline number is a finding or is listed under "Could not evidence".
- [ ] No finding rests on an interview or a slide alone (evidence level *document only* is
      stated when that is all there is).
- [ ] No id was reused or taken twice in `findings/`.
- [ ] No other client's name, figure or system appears.
- [ ] `tools/recordcheck.py findings` passes on `findings/` with the stage's evidence catalog and
      gap records given: form, severity reasons and every cited id resolve.
- [ ] The check at the end of each rule file holds.

## What the person confirms

By the week the [calendar](../README.md#calendar) gives, re-runs each cited query or opens each
cited record, then sets the verdict, one of the five in
[`finding.md`](../../templates/finding.md): confirmed, disputed (with the reason), refuted,
inconclusive or resolved. The re-checks are read-only and recorded as evidence with their own
`E-` ids; a reviewer's reading is a recommendation, and the owner sets the verdict
([records.md](../../method/records.md)), in writing, through the verdict batch. In the combined format one batch carries both types'
findings, sent once at the findings preview. Refuted drafts are kept with the reason; they
count against the harness in the measures. The stage is confirmed once every draft is
re-checked and its verdict recorded or sent in the batch: a finding still waiting stays
*assumption*, and stage 5 marks a level resting on it provisional. On confirmation the lead rewrites the
summary and adds this stage's lines to the manifest ([report](../README.md#report)).
