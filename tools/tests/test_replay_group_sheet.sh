#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
PYTHONPATH=tools python3 - <<'PY'
from dataclasses import replace

from replay_group_sheet import render_group_sheet
from replay_findings import parse_finding
from replay_grouping import Group, group_findings


def group(shape, left="", right=""):
    return Group(shape, tuple(left.split()), tuple(right.split()), (), ())


groups = [
    group("merge", "A B C", "A"),
    group("one_to_one", "D", "D"),
    group("split", "E", "E F"),
    group("ambiguous", "G H", "G H"),
    group("missing", "I"),
    group("new", "", "J"),
    group("new", "", "I"),
    group("malformed", "K"),
    group("malformed", "", "L"),
]
reference = {fid: "original " + fid for fid in "ABCDEGHIK"}
replay = {fid: "output " + fid for fid in "ADEFGHIJL"}
eligibility = dict.fromkeys(reference, "eligible")
eligibility.update(I="unavailable", K="uncertain")
verdicts = dict.fromkeys(reference, "confirmed")
verdicts.update(C="refuted", D="resolved", E="disputed", K="inconclusive")
args = dict(assessment="observability", run="candidate-1", arm="candidate", groups=groups,
            reference=reference, replay=replay, eligibility=eligibility, verdicts=verdicts,
            supplied_ids={"D", "I"})
payload = "Δ | <br> & **claim**\n```\n## Group 1\n````\n| forged |  |\n"
replay["A"] = payload
for assessment, arm, run in (("observability", "candidate", "candidate-1"),
                             ("sre", "candidate", "candidate-1"),
                             ("sre", "baseline", "baseline-2")):
    merge = replace(groups[0], flags=("severity_differs", "evidence_added"),
                    unknown_services=("S-99", "S-01") if assessment == "sre" else ())
    current = [merge, *groups[1:]]
    settings = dict(args, assessment=assessment, arm=arm, run=run, groups=current,
                    replay=dict(replay, D=assessment + " " + run))
    sheet = render_group_sheet(**settings)
    assert f"Assessment: `{assessment}` · Run: `{run}` · Arm: `{arm}`" in sheet
    assert ("Unknown services: `S-01`, `S-99`" in sheet) == (assessment == "sre")
    assert "Flags: `evidence_added`, `severity_differs`" in sheet
    assert "`````\n" + payload + "`````\n" in sheet
    for g in current:
        assert f"· `{g.shape}`" in sheet
    for side in ("reference", "replay"):
        for fid, text in settings[side].items():
            assert sheet.count(f"### {side} `{fid}`\n") == 1
            assert sheet.count(text) == 1
    assert sheet.count("Supplied: yes") == 4
    assert "Eligibility: `unavailable` · Verdict: `confirmed`" in sheet
    assert "Eligibility: `uncertain` · Verdict: `inconclusive`" in sheet
    rows = [line for line in sheet.splitlines() if line.startswith(("| reference |", "| replay |"))]
    normal = "`equivalent`, `partial`, `different`, `not_reviewed`"
    refuted = "`claim_repeated`, `claim_not_repeated`"
    assert rows == [f"| reference | `{fid}` | {refuted if fid == 'C' else normal} |  |"
                    for fid in reference] + ["| replay | `J` | `supported`, `unsupported`, `not_reviewed` |  |"]
    assert all(row in sheet.split("## Group 2")[0] for row in rows[:3])
    shuffled = [replace(g, reference=g.reference[::-1], replay=g.replay[::-1],
                        flags=g.flags[::-1], unknown_services=g.unknown_services[::-1])
                for g in reversed(current)]
    mappings = {k: dict(reversed(v.items())) for k, v in settings.items() if isinstance(v, dict)}
    assert sheet == render_group_sheet(**dict(settings, groups=iter(shuffled), **mappings))


# Use the same decimal digits as the finding reader, even for unknown services.
text = "**What we see.** E-101 S-01 S-１２"
finding = parse_finding(text, frozenset({"S-01"}))
actual = group_findings("sre", {}, {"F-01": finding}, input_ids={"E-101"}, reference_ids=set(), run_ids=set())
sheet = render_group_sheet("sre", "candidate-1", "candidate", actual, {}, {"F-01": text}, {}, {}, set())
assert "Unknown services: `S-１２`" in sheet
assert "| replay | `F-01` | `supported`, `unsupported`, `not_reviewed` |  |" in sheet


def reject(**changes):
    try:
        render_group_sheet(**dict(args, **changes))
    except ValueError:
        return
    raise AssertionError(changes)


for side in ("reference", "replay"):
    for ids in ((), ("A", "A"), ("outside",)):
        reject(groups=[replace(groups[0], **{side: ids}), *groups[1:]])
    reject(**{side: dict(args[side], extra="ungrouped")})
reject(groups=[*groups, group("new")])
reject(eligibility={})
reject(eligibility=dict(eligibility, A="invalid"))
reject(verdicts={})
reject(assessment="combined")
reject(arm="baseline")
print("Replay group sheet tests passed")
PY
