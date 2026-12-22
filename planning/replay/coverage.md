# Replay 4.10 · Reference coverage rubric

Use one reference finding in one completed run as the unit of review. Compare
the material risk, failure condition, affected scope and evidence needed to
close it. Look across the whole run, including findings outside the proposed
group. Multiple peers may supply different pieces of the answer. A repeated
peer adds no credit. A shared ID, label, gap or similarity score alone earns
no credit. Record the peer IDs and rationale separately before unblinding.

| Decision | Test |
| --- | --- |
| equivalent | The combined account identifies the risk and preserves material scope and closure conditions. Extra detail is compatible with full coverage. |
| partial | The risk is identified but a material condition is missing. For example, a backup alarm is exercised without verifying delivery to the required responder. |
| different | After inspection the risk is absent or the proposed peers address another failure. |
| not_reviewed | Review is incomplete or the reviewer cannot tell. A missing automatic match does not settle the decision. |

A useful test for materiality is whether a team could pass the proposed
closure check while leaving a required failure mode untested. For example,
a working monitor over a short interval cannot establish a longer SLO window.

## Calculation contract

Call `replay_coverage.coverage(frozen, runs)` separately for each assessment
and arm, sharing the same verified `replay_report.Frozen` across repeats.
Pass a mapping from completed run IDs to mappings from original reference ID
to one final decision above. Resolve conflicting reviews before constructing
the mapping. Pass no peer rows, replay-side decisions or refutation checks.
Keep failed, blocked and stopped runs in the separate outcome inventory.

The result has these fields.

- `runs[run_id].eligible` counts confirmed or resolved, eligible, unsupplied
  references. `controls` gives the same counts for uncertain eligibility alone.
  Both contain total, equivalent, partial, different, not_reviewed and detected
  (equivalent plus partial). Other eligibility and verdict categories do not
  contribute. A missing key, None or explicit not_reviewed counts as unreviewed.
- `runs[run_id].agreement` is equivalent divided by all eligible references.
  `detection` is detected divided by that same total. Rates are fractions.
  A completed run with no answers retains its denominator. Show both rates
  as lower bounds for runs listed in `incomplete_runs`, even if zero. Never
  treat unreviewed references as different or extrapolate a sample.
- Top-level `agreement` and `detection` each give the unweighted median and
  range (minimum, maximum) of run rates. Flag summaries containing lower
  bounds. Use maximum minus minimum for spread. With no eligible references
  the rates and summary values are None. With no completed runs both
  summaries also have None values. Render None as unmeasured.

This module does no I/O. Existing CLI, queues and published reports are unchanged.
