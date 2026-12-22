# Replay 4.12 · Private review audit

This audit operates on two independent reviews of the same blinded tasks.
The operator keeps the audit, answers and mapping in engagement storage.
It is independent of queue serialization and does not modify the original packet.

## Before review

1. Register the time budget, the `sha256-v1` rule, a nonempty string seed
   and a positive integer `per_stratum` before either reviewer starts.
   Preserve that declaration and use it unchanged for selection and sign-off.
2. The CLI derives stable task labels from the queue's random case codes and
   uses the SHA-256 digest of the plan file as the seed. Register that digest
   with the rule and thresholds. For a standalone in-memory audit you can
   use `replay_audit.blind_ids(count)` to generate fresh labels. Persist
   the mapping privately, shuffle the presentation independently of run order
   and give both reviewers the same labels. This helper takes only a count.
   The operator separately checks permitted text for identifiers and leakage.
   Never include versions, ordering, controls, old decisions, private keys,
   audit output or another reviewer's answers in a blind handoff.
3. Freeze the complete set of opaque task IDs and its control subset. Each
   independent reviewer returns a dictionary keyed by exactly these task IDs.
   The CLI requires inspection of every unsupplied reference task with uncertain
   eligibility. The coverage calculation counts only confirmed or resolved
   members of that set as controls, so those two totals can differ.

Each answer contains exactly five fields. Use `decision` for a review choice
(or `format` for a format check), `novelty` for duplicate, overlap, new,
unclear or None, `peers` for a list of IDs, `rationale` for nonempty text
and `uncertain` for a boolean. Before accepting answers, the caller verifies
task-specific choices, side, same-run peers and control membership against
the private mapping. The audit has no access to that mapping.

## Human inspection

Call `selection(task_ids, controls, a, b, *, seed, per_stratum)`. A difference
in decision, novelty or peer set requires inspection. All controls require
inspection too. For remaining agreements, either reviewer flagging uncertainty
places the task in the uncertain stratum. Others form the confident stratum.
In each stratum take the first `per_stratum` tasks or all if smaller. Rank by
ascending SHA-256 digest of compact ASCII-escaped JSON `[seed,task_id]`, then
by ID. Empty strata contribute no tasks. Preserve the required list.

Inspect every required task. Record a human resolution with its own rationale
using the same answer fields even if accepting one reviewer unchanged.
Include any extra inspections. Record active human minutes, excluding machine
time and waits. Use None when unmeasured. Obtain explicit approval for the
resolutions and remaining consensus before unblinding.

Call `audit(task_ids, controls, a, b, resolutions, *, seed, per_stratum,
signed_off, minutes, budget_minutes)` with the same population, frozen reviews
and registered policy. It recomputes selection and rejects incomplete sign-off.
Keep these results private.

- `sample` records policy, population, strata, selections, disagreements,
  controls and required IDs. `reviewed_share` counts individually inspected
  tasks over the full population, or None for no tasks.
- `records` keeps both answers, the optional human resolution and source.
  `decisions` uses the resolution when inspected. Accepted consensus retains
  A's wording and the union of uncertainty flags.
- `within_budget` requires measured minutes strictly below the positive budget.
  None indicates missing measurement and cannot pass the time gate.
