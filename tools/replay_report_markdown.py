# SPDX-License-Identifier: Apache-2.0
"""Render one replay_report.report result as report.md text for #156.

Call render_report(result, threshold=0.5) separately for each assessment.
Pass the Jaccard threshold used for this type if calibrated. The caller owns
verification, file access and publication. The result ends in one LF.
"""
import json
import re


def _literal(value):
    """Quote free text on one line inside a Markdown code span of sufficient width."""
    quoted = json.dumps(value, ensure_ascii=False)
    quoted = "".join(c if c.isprintable() else json.dumps(c)[1:-1] for c in quoted)
    fence = "`" * (1 + max(map(len, re.findall(r"`+", quoted)), default=0))
    return fence + quoted + fence


def _ids(values):
    return ", ".join(map(_literal, sorted(values))) or "none"


def _counts(values):
    return ", ".join(f"{key.replace('_', ' ')} {values[key]}" for key in sorted(values))


def _percent(value):
    return "not measured" if value is None else f"{value:.2%}"


def _inputs(title, inputs):
    yield f"#### {title}"
    yield ""
    yield f"- Kept {_ids(inputs['kept'])}"
    yield f"- Dropped {_ids(inputs['dropped'])}"
    if not inputs["changed"]:
        yield "- Changed none"
    for fid, description in sorted(inputs["changed"].items()):
        yield f"- Changed {_literal(fid)} — {_literal(description)}"
    yield ""


def _run(score):
    yield (f"- Reference (N_C) {score['N_C']}, replay (N_R) {score['N_R']}, "
           f"groups (N_G) {score['N_G']}")
    yield f"- Reference counts (may overlap) — {_counts(score['reference'])}"
    yield f"- Eligible decisions — {_counts(score['decisions'])}"
    sample = score["sample"]
    if sample is None:
        yield f"- Agreement {_percent(score['agreement'])}"
    else:
        yield f"- Agreement lower bound over all eligible {_percent(sample['lower_bound'])}"
        yield f"- Sample share {_percent(sample['share'])} among {sample['eligible']} eligible"
        yield f"- Sample size {sample['count']}"
        for key in sorted(sample["keys"]):
            yield f"  - {key.side} {_literal(key.finding)}"
    yield f"- New findings {score['new_count']} — {_counts(score['new_decisions'])}"
    for fid, answer in sorted(score["new"].items()):
        yield f"  - {_literal(fid)} — {answer.replace('_', ' ')}"
    yield (f"- Refuted claims repeated (person-checked) {score['refuted_repeated_count']} "
           f"— {_ids(score['refuted_repeated'])}")
    yield f"- Would ask {score['would_ask']}, asked again {score['asked_again']}"
    yield f"- Would check — {_counts(score['would_check'])}"
    yield ""
    yield from _inputs("Supplied findings", score["supplied"])
    yield from _inputs("Context findings", score["context"])
    yield "#### Attribution"
    yield ""
    yield (f"- Findings with provenance unresolved {score['provenance_unresolved_count']} "
           f"— {_ids(score['provenance_unresolved'])}")
    for side in ("reference", "replay"):
        models = sorted(score["models"][side].items())
        counts = ", ".join(f"{_literal(name)} {count}" for name, count in models)
        yield f"- Model line counts ({side}, descriptive only) — {counts or 'none'}"
    yield ""


def render_report(result: dict, *, threshold: float = 0.5) -> str:
    """Format engine values without pooling runs or recomputing scores."""
    lines = [
        f"# {result['title']}", "",
        f"Assessment type — {result['assessment']}", "",
        f"Evidence grouping Jaccard threshold {threshold}", "",
        "Agreement counts equivalent findings among all eligible reference findings. "
        "Supplied and context findings are excluded from agreement and discovery. "
        "Arm summaries use measured completed runs and use lower bounds for samples.", "",
    ]
    if "baseline" in result["arms"]:
        delta = result["difference_of_medians"]
        difference = "not measured" if delta is None else f"{delta * 100:+.2f} percentage points"
        lines.extend([f"Difference of medians (candidate minus baseline) — {difference}", ""])
    else:
        lines.extend(["No baseline was run. No version effect can be inferred.", ""])

    for arm, summary in sorted(result["arms"].items()):
        bounds = summary["range"]
        span = "not measured" if bounds is None else " to ".join(map(_percent, bounds))
        lines.extend([
            f"## {arm.capitalize()}", "",
            f"- Outcomes — {_counts(summary['outcomes'])}",
            f"- Median agreement {_percent(summary['median'])}",
            f"- Agreement range {span}", "",
        ])
        for name, score in sorted(summary["runs"].items()):
            lines.extend([f"### Run {_literal(name)}", ""])
            lines.extend(_run(score))
    return "\n".join(lines)
