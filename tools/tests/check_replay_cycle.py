# SPDX-License-Identifier: Apache-2.0
"""Check published reports and the public replay section against the offline fixtures."""
from collections import Counter
import json
from pathlib import Path
import re
from statistics import median
import subprocess
import sys

from check_replay_launch import HERE, command, commit, fixtures, group, read
import replay


def check_manifest(repo, kind, truth, fixture):
    manifest = read(repo / replay.MANIFESTS[kind])
    population = truth["populations"]
    inputs = manifest["input"]
    assert inputs["supplied"] == population["supplied"]
    assert inputs["context"] == population.get("context", [])
    snapshot = {f["id"]: f for f in manifest["snapshot"]["files"] if "id" in f}
    assert set(snapshot) == set(inputs["supplied"] + inputs["context"])
    reference = manifest["reference_findings"]
    assert sorted(f["id"] for f in reference["left_out"]) == inputs["context"]
    history = {f["id"]: f for f in reference["files"] + reference["left_out"]}
    assert history.keys() == truth["findings"].keys()
    tags = {tag: commit(repo, tag) for tag in truth.get("tags", [])}
    records = {}
    for side, source in (("input", inputs), ("reference", manifest["frozen"])):
        if truth.get("engagement") == "combined":
            filename = "attribution-input.yml" if side == "input" else "attribution.yml"
            expected_rows = read(fixture / filename)["rows"]
            for row in expected_rows:
                row["creation_commit"] = tags[row["creation_commit"]]
                row["date"] = str(row["date"])
            assert source["attribution"]["rows"] == expected_rows
        else:
            assert source["attribution"] is None
        for row in (source["attribution"] or {}).get("rows", []):
            assert row["creation_commit"] == history[row["id"]]["creation_commit"]
            records[row["id"]] = dict(record=side, type=row["type"])
    assert records == {fid: f["attribution"] for fid, f in truth["findings"].items() if "attribution" in f}
    for fid, expected in truth["findings"].items():
        item = history[fid]
        assert item["provenance"] == expected.get("provenance", "single")
        if "created" in expected:
            assert item["creation_commit"] == tags[expected["created"]]
        actual = snapshot.get(fid, item)
        classification = actual["class"]
        if fid in records:
            if records[fid]["record"] == "input":
                assert actual["attribution"] == records[fid]
            else:
                assert classification == "unattributed_finding"
                classification = {kind: "reference_finding", "unresolved": "unresolved"}[records[fid]["type"]]
        default = "supplied_finding" if fid in inputs["supplied"] else "reference_finding"
        assert classification == expected.get("class", default), fid


# Additional synthetic human answers for eligible findings, independent of the
# grouping algorithm. Leave other cells blank except for the stub's refuted claims.
EQUIVALENT = {
    "observability": {"baseline-1": ["F-003"], "candidate-1": [], "candidate-2": ["F-003", "F-004"]},
    "sre": {"baseline-1": ["F-003"], "candidate-1": ["F-004", "F-008"]},
    "combined": {"baseline-1": ["F-010", "F-017"], "candidate-1": ["F-015"]},
}


def review(path, truth, run, equivalent):
    text = path.read_text()
    for fid, f in truth["findings"].items():
        if "verdict" not in f:
            continue
        supplied = "yes" if f["supplied"] else "no"
        assert (f"### reference `{fid}`\n\nSupplied: {supplied} · Eligibility: `{f['eligibility']}`"
                f" · Verdict: `{f['verdict']}`\n") in text, fid
    assert set(equivalent) <= set(truth["populations"]["agreement_denominator"])
    assert sorted(run["adjudication"]) == truth["populations"]["refuted_measure"]
    for fid, decision in (dict.fromkeys(equivalent, "equivalent") | run["adjudication"]).items():
        pattern = rf"^(\| reference \| `{fid}` \| [^|]+\|)  \| yes \|$"
        text, count = re.subn(pattern, rf"\g<1> {decision} | yes |", text, flags=re.M)
        assert count == 1, fid
    path.write_text(text)


def counts(values, *labels):
    return {label: values.count(label) for label in labels}


def score(pop, run, equivalent):
    groups = run["groups"]
    eligible = len(pop["agreement_denominator"])
    new = sum(len(g["replay"]) for g in groups if g["shape"] == "new")
    checks = ["not new" if c.startswith("E-") else c for c in run["would_check"]]
    asks = run["would_ask"]
    return dict(
        N_C=sum(len(g["reference"]) for g in groups), N_R=sum(len(g["replay"]) for g in groups),
        N_G=len(groups), agreement=len(equivalent) / eligible, sample=None,
        reference=dict(eligible=eligible, unavailable=len(pop["unavailable"]), uncertain=0,
                       refuted=len(pop["refuted_measure"]), left_out=len(pop["left_out"]),
                       supplied=len(pop["supplied"])),
        decisions=dict(equivalent=len(equivalent), partial=0, different=0, not_reviewed=eligible - len(equivalent)),
        new_count=new, new_decisions=dict(supported=0, unsupported=0, not_reviewed=new),
        refuted_repeated_count=list(run["adjudication"].values()).count("claim_repeated"),
        provenance_unresolved_count=len(pop.get("provenance_unresolved", [])),
        supplied=counts(list(run["supplied"].values()), "kept", "changed", "dropped"),
        context=counts(list(run.get("context", {}).values()), "kept", "changed", "dropped"),
        would_ask=len(asks["old"] + asks["new"]), asked_again=len(asks["old"]),
        would_check=counts(checks, "not new", "new", "comparability unknown"))


def ids(values):
    return ", ".join(f'`"{fid}"`' for fid in sorted(values)) or "none"


def labels(data):
    return ", ".join(f"{key.replace('_', ' ')} {data[key]}" for key in sorted(data))


def check_run(text, truth, run, stub, expected):
    repeated = [fid for fid, value in run["adjudication"].items() if value == "claim_repeated"]
    unresolved = truth["populations"].get("provenance_unresolved", [])
    lines = text.splitlines()
    for line in (
        f"Reference (N_C) {expected['N_C']}, replay (N_R) {expected['N_R']}, groups (N_G) {expected['N_G']}",
        f"Reference counts (may overlap) — {labels(expected['reference'])}",
        f"Eligible decisions — {labels(expected['decisions'])}",
        f"Agreement {expected['agreement']:.2%}",
        f"New findings {expected['new_count']} — {labels(expected['new_decisions'])}",
        f"Refuted claims repeated (person-checked) {len(repeated)} — {ids(repeated)}",
        f"Would ask {expected['would_ask']}, asked again {expected['asked_again']}",
        f"Would check — {labels(expected['would_check'])}",
        f"Findings with provenance unresolved {len(unresolved)} — {ids(unresolved)}",
    ):
        assert "- " + line in lines, (run["run"], line)
    for g in run["groups"]:
        if g["shape"] == "new":
            for fid in g["replay"]:
                assert f'  - `"{fid}"` — not reviewed' in lines
    for key in ("supplied", "context"):
        section = text.split(f"#### {key.capitalize()} findings\n")[1].split("####")[0]
        for status in ("kept", "dropped", "changed"):
            wanted = [fid for fid, value in run.get(key, {}).items() if value == status]
            prefix = f"- {status.capitalize()} "
            values = [line[len(prefix):] for line in section.splitlines() if line.startswith(prefix)]
            if status == "changed" and wanted:
                assert all(" — " in value for value in values)
                assert [value.split(" — ", 1)[0] for value in values] == [ids([fid]) for fid in sorted(wanted)]
            else:
                assert values == [ids(wanted)], (key, status, values)
    models = Counter(f.get("model", "observability") for f in truth["findings"].values() if "verdict" in f)
    models.pop(None, None)
    replay_models = Counter()
    for g in run["groups"]:
        for fid in g["replay"]:
            finding = (stub / "assessment/findings" / (fid + ".md")).read_text()
            replay_models.update(re.findall(r"\*\*Model:\*\* (\w+)", finding))
    for side, values in (("reference", models), ("replay", replay_models)):
        names = ", ".join(f'`"{model}"` {n}' for model, n in sorted(values.items()))
        assert f"- Model line counts ({side}, descriptive only) — {names}" in lines, names


def publish(repo, store, kind, runs):
    stage = store / replay.store_folder(kind)
    fixture = runs[0][1].parent.parent
    truth = read(fixture / "reference.yml")
    check_manifest(repo, kind, truth, fixture)
    answers = EQUIVALENT[truth.get("engagement", "observability")]
    completed = [(run, stub) for run, stub in runs if run["outcome"] == "completed"]
    if "expect" in truth:
        assert {r["run"]: r["adjudication"] for r, _ in completed} == truth["expect"]["adjudication"]
    for run, _ in completed:
        name = run["run"]
        review(stage / "groups" / (name + ".md"), truth, run, answers[name])
    command(repo, kind, "report")
    report = (stage / "report.md").read_text()
    assert f"Assessment type — {kind}\n" in report
    assert report.count("### Run ") == len(completed)
    arms = {}
    for arm in ("baseline", "candidate"):
        section = report.split(f"\n## {arm.capitalize()}\n")[1].split("\n## ")[0]
        outcomes = counts([r["outcome"] for r, _ in runs if r["arm"] == arm],
                          "completed", "blocked", "failed", "stopped")
        assert f"- Outcomes — {labels(outcomes)}\n" in section
        scores = []
        for run, stub in completed:
            if run["arm"] != arm:
                continue
            name = run["run"]
            expected = score(truth["populations"], run, answers[name])
            scores.append(expected)
            text = section.split(f'### Run `"{name}"`\n')[1].split("### Run ")[0]
            check_run(text, truth, run, stub, expected)
        values = [s["agreement"] for s in scores]
        assert f"- Median agreement {median(values):.2%}\n" in section
        assert f"- Agreement range {min(values):.2%} to {max(values):.2%}\n" in section
        arms[arm] = dict(outcomes=dict(outcomes, pending=0), runs=scores,
                         median=median(values), range=[min(values), max(values)])
    delta = arms["candidate"]["median"] - arms["baseline"]["median"]
    assert f"Difference of medians (candidate minus baseline) — {delta * 100:+.2f} percentage points" in report
    return dict(arms=arms, reported=True, difference_of_medians=delta)


def cycle(repo, store, kit, runs):
    group(repo, store, kit, runs)
    expected = {}
    for kind in sorted({k for k, *_ in runs}):
        expected[kind] = publish(repo, store, kind, [(r, stub) for k, _, r, stub in runs if k == kind])
    states = [repo / replay.STATES[k] for k in expected]
    raw = subprocess.check_output([sys.executable, HERE.parent / "harness-metrics.py", "--json", *states])
    actual = json.loads(raw)["replay"]
    assert actual == expected, (actual, expected)


if __name__ == "__main__":
    fixtures(Path(sys.argv[1]).resolve(), cycle)
