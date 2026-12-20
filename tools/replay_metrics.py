# SPDX-License-Identifier: Apache-2.0
"""Public numerical projection of verified Replay data for harness-metrics."""
import contextlib
import io
import os
import re
from types import SimpleNamespace

import yaml

import replay
from replay_lifecycle import LifecycleError
from replay_reporting import read_results


def _score(score):
    # Never expose finding IDs, arbitrary model names, sample keys or textual changes.
    result = {key: score[key] for key in (
        "N_C", "N_R", "N_G", "reference", "decisions", "agreement", "provenance_unresolved_count",
        "new_count", "new_decisions", "refuted_repeated_count", "would_ask", "asked_again", "would_check")}
    for source in ("supplied", "context"):
        result[source] = {key: len(score[source][key]) for key in ("kept", "changed", "dropped")}
    sample = score["sample"]
    result["sample"] = ({key: sample[key] for key in ("count", "eligible", "share", "lower_bound")}
                        if sample else None)
    return result


def _summary(entries, report):
    arms = {}
    for entry in entries:
        arm = arms.setdefault(entry["arm"], {"outcomes": dict(completed=0, blocked=0, failed=0,
                                                              stopped=0, pending=0)})
        arm["outcomes"][entry["outcome"] or "pending"] += 1
    result = {"arms": arms, "reported": report is not None}
    if report:
        result["difference_of_medians"] = report["difference_of_medians"]
        for name, data in report["arms"].items():
            # Keep report order and omit the private ledger identifiers.
            # A baseline-only ledger has an empty candidate arm in the report.
            arm = arms.setdefault(name, {"outcomes": {**data["outcomes"], "pending": 0}})
            arm.update(median=data["median"], range=data["range"],
                       runs=[_score(score) for score in data["runs"].values()])
    return result


def measures(states, decisions):
    """Read both types once per engagement. Keep comparisons across engagements separate."""
    roots = {}
    for path, kind in states:
        real = os.path.realpath(path)
        root = replay.repo_root(os.path.dirname(real))
        if root:
            roots.setdefault(root, {})[os.path.relpath(real, root)] = kind
    # Comparisons across independent report roots have no single replay.<type>.
    if len(roots) != 1:
        return {}, []
    results, errors = {}, []
    root, paths = roots.popitem()
    for kind in replay.manifests_there(root):
        args = SimpleNamespace(repo=root, assessment=kind, decisions=decisions, states=paths)
        # consumer prints file paths and rejected values before exiting.
        diagnostic = io.StringIO()
        try:
            with contextlib.redirect_stderr(diagnostic):
                runs, report = read_results(args)
            if runs:
                results[kind] = _summary(runs, report)
        except (SystemExit, LifecycleError, OSError, ValueError, yaml.YAMLError):
            rules = sorted(set(re.findall(r": (R[A-Z][0-9]{2}) ", diagnostic.getvalue())))
            hint = f" ({', '.join(rules)})" if rules else ""
            errors.append(f"harness-metrics.py: replay.{kind} verification failed{hint}. "
                          "Check retention, snapshot, ledger and report with replay.py.")
    return results, errors


def _percent(value):
    return "not measured" if value is None else f"{100 * value:.2f}%"


def text(results):
    lines = ["Replay"]
    for kind, result in results.items():
        lines.append(f"  replay.{kind}")
        for name, arm in result["arms"].items():
            counts = ", ".join(f"{key} {value}" for key, value in arm["outcomes"].items())
            lines.append(f"    {name}: {counts}")
            if not result["reported"]:
                continue
            span = arm["range"]
            bounds = " to ".join(map(_percent, span)) if span else "not measured"
            lines.append(f"      Median agreement {_percent(arm['median'])}, range {bounds}")
            for i, run in enumerate(arm["runs"], 1):
                sample = run["sample"]
                label = "agreement lower bound" if sample else "agreement"
                lines.append(f"      Completed run {i}: {label} {_percent(run['agreement'])}, "
                             f"eligible {run['reference']['eligible']}, new {run['new_count']}, "
                             f"would ask {run['would_ask']}, asked again {run['asked_again']}")
                if sample:
                    lines.append(f"        Sample share {_percent(sample['share'])} among {sample['eligible']} eligible")
        if not result["reported"]:
            lines.append("    Report not published")
        elif "baseline" in result["arms"]:
            delta = result["difference_of_medians"]
            value = "not measured" if delta is None else f"{delta * 100:+.2f} percentage points"
            lines.append(f"    Median difference (candidate minus baseline): {value}")
        else:
            lines.append("    Historical agreement under restricted evidence")
    return "\n".join(lines)
