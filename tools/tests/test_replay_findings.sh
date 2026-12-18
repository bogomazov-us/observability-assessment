#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Freeze real manifests, then compare the reader against the independent fixture
# interpretation for every reference and stub. No network or actual agent.
set -euo pipefail
cd "$(dirname "$0")/../.."
T="$(mktemp -d)"
trap 'chmod -R u+w "$T"; rm -rf "$T"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
python3 - "$T" <<'PY'
import datetime
import hashlib
import random
import subprocess
import sys
from pathlib import Path

import yaml

fx = Path("tools/tests/fixtures/replay")
sys.path[:0] = ["tools", str(fx)]
import recordcheck
import shapes
import replay
from replay_grouping import group_findings
from replay_findings import FindingReader, parse_finding, service_ids


def load(path):
    return yaml.safe_load(path.read_text())


def save(path, data):
    path.write_text(yaml.safe_dump(data, sort_keys=False))


def compare(found, folder, excluded):
    expected = shapes.read(folder, "side", set(), excluded)
    assert found.keys() == expected.keys(), (folder, found.keys(), expected.keys())
    for fid, f in found.items():
        e = expected[fid]
        assert f.units == e["functions"], (folder, fid, f.units, e["functions"])
        assert f.evidence == {v.split(":")[-1] for v in e["evidence"]}, (folder, fid)
        assert f.malformed == (not e["cites"]), (folder, fid)
        dimension = e["dimension"].replace("`", "") if e["dimension"] else None
        assert f.dimension == dimension, (folder, fid, f.dimension, dimension)
        for field in ("model", "severity"):
            assert getattr(f, field) == e[field], (folder, fid, field, f, e)


def exercise(kind, decision):
    repo = Path(sys.argv[1]).resolve() / kind
    store = repo.with_name(kind + "-store")
    subprocess.run(["bash", fx / "build.sh", "--engagement", kind, repo], check=True)
    (repo / "replay").mkdir(exist_ok=True)
    store.mkdir()
    save(repo / "replay/retention.yml", dict(
        decision_ref=decision, store=str(store), environment="isolated", model_provider="approved",
        responsible="lead", data_categories=["findings"], delete_by="2027-10-31", withdrawn_ref=None,
        assessments=["observability", "sre"] if kind == "combined" else [kind]))

    if kind == "combined":
        # The earlier observability boundary of the same repository predates
        # scope.combined and has the standalone observability ground truth.
        check_side(repo, store, "observability")
        check_side(repo, store, "combined")
        # A collision across passes changes neither the observability index nor its verification.
        obs = load(repo / replay.MANIFESTS["observability"])
        sre = load(repo / replay.MANIFESTS["sre"])
        index = sre["reference_evidence"]
        path = store / index["path"]
        doc = load(path)
        doc["evidence_ids"].insert(0, "E-401")
        path.chmod(0o600)
        save(path, doc)
        index["sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
        left, error = replay.reference_evidence_ids(str(store), "observability", obs, {})
        assert not error
        right, error = replay.reference_evidence_ids(str(store), "sre", sre, {})
        assert not error and left & right == {"E-401"} and len(left) == 4 and len(right) == 5
        path.unlink()
        assert replay.reference_evidence_ids(str(store), "sre", sre, {})[1].rule == "RM10"
        assert replay.reference_evidence_ids(str(store), "observability", obs, {}) == (left, None)
    else:
        check_side(repo, store, kind)


# Headings, citations, code examples and table rows in other sections.
assert replay.catalogue_ids(b"""## Review
| E-111 | cited |
## Appendix A. Evidence catalog
### E-401 - check E-888
Checked at: today
Result: private E-777
Limits: one day
~~~
### E-666
~~~
## Review
### E-555
""") == ["E-401"]
table = b"""## Evidence catalogue
| Id | Checked at | Result | Limits |
|---|---|---|---|
"""
row = b"| E-402 | today | private E-111 | one day |\n"
assert replay.catalogue_ids(table + row * 2 + row.replace(b"402", b"401")) == ["E-401", "E-402"]
heading = b"## Evidence catalog\n### E-401\nWindow: today\nResult: ok\nLimits: none\n\n"
example = b"### E-999\nWindow: test\nResult: test\nLimits: test\n"
for indent in (b"    ", b"\t", b"  \t"):
    assert replay.catalogue_ids(heading + b"".join(indent + line for line in example.splitlines(True))) == ["E-401"]
    assert replay.catalogue_ids(table + row + b"\n" + indent + row.replace(b"402", b"999")) == ["E-402"]
assert replay.catalogue_ids(heading + b"<!--\n" + example + b"-->\n") == ["E-401"]
assert replay.catalogue_ids(b"""## Appendix A. Evidence catalog
### E-401
- Checked at: today
- Data window: yesterday
- Result: ok
- Limits: one day

    sample query
### E-402
- **Window:** today
- **Result:** ok
- **Limits:** one day
""") == ["E-401", "E-402"]
for invalid in (heading.replace(b"today", b" "), heading.replace(b"ok", b""), heading.replace(b"none", b""),
                heading.replace(b"Result: ok", b"See result elsewhere"), table + row.replace(b"today", b" "),
                heading.replace(b"Result: ok", b"    Result: example"),
                heading.replace(b"Result: ok", b"- **Result:**"),
                table + b"| E-4xx | today | result | limits |", table + b"| E-401 |", b"## Evidence catalog"):
    try:
        replay.catalogue_ids(invalid)
    except ValueError:
        continue
    raise AssertionError("accepted malformed catalogue")


def check_side(repo, store, kind):
    sre, combined = kind != "observability", kind == "combined"
    source = fx / kind if sre else fx
    truth = load(source / "reference.yml")["findings"]
    selected = {k for k, f in truth.items()
                if f.get("class", "reference_finding") in ("reference_finding", "supplied_finding")}
    t = "sre" if sre else "observability"

    def command(name, *args):
        rc = replay.main([name, "--repo", str(repo), "--assessment", t, *args],
                         today=datetime.date(2027, 7, 15))
        assert rc == 0, (kind, name)

    def attribute(name, destination):
        record = load(source / name)
        for row in record["rows"]:
            row["creation_commit"] = subprocess.check_output(
                ["git", "-C", repo, "rev-parse", row["creation_commit"] + "^{commit}"], text=True).strip()
        save(destination / name, record)

    if combined:
        (store / "sre").mkdir()
        attribute("attribution-input.yml", store / "sre")
    prefix = "sre-" if combined else ""
    command("snapshot", "--input-commit", prefix + "input", "--reference-commit", prefix + "reference",
            "--reason-input", "before drafting", "--reason-reference", "first confirmation",
            *([] if combined else ["--supplied", "F-001,F-002"]))
    command("eligibility")
    stage = store / replay.store_folder(t)
    if combined:
        attribute("attribution.yml", stage)
    sheet = load(stage / "eligibility.yml")
    sheet["findings"] = [r for r in sheet["findings"] if r["id"] in selected]
    for row in sheet["findings"]:
        row["eligibility"] = truth[row["id"]]["eligibility"]
        if row["eligibility"] != "eligible":
            row["reason"] = "reads from stage 4"
    save(stage / "eligibility.yml", sheet)
    command("prepare")
    command("group")
    manifest = load(repo / replay.MANIFESTS[t])
    catalogue = (stage / "snapshot/assessment/sre/service-catalogue.md").read_text() if sre else None
    reader = FindingReader(manifest, catalogue)
    shapes.SRE = sre
    shapes.UNITS = {"S-01", "S-02", "S-03", "S-04", "S-05"}
    if sre:
        assert reader.services == shapes.UNITS

    def read(entry):
        assert entry["id"] in selected, entry
        return (stage / "reference" / entry["path"]).read_text()

    reference = reader.reference(read)
    assert reference.keys() == selected
    compare(reference, stage / "reference/assessment/findings", truth.keys() - selected)
    if combined:
        assert reference["F-017"].model == reference["F-019"].model == "observability"
        assert reference["F-018"].model is None
        assert "F-020" not in reference
        assert reader.run({"F-001": "**Model:** sre"}) == {}
    notes = "assessment/" + ("sre/" if sre else "") + "stage-4-notes.md"
    inputs = shapes.shared(stage / "snapshot/assessment")
    reference_ids, refusal = replay.reference_evidence_ids(str(store), t, manifest, {})
    start = 405 if combined else 401
    assert not refusal and reference_ids == {f"E-{n}" for n in range(start, start + 4)}
    index = manifest["reference_evidence"]
    assert load(store / index["path"]) == dict(version=1, assessment=t, stage=4,
                                               source_commit=manifest["reference"]["commit"],
                                               evidence_ids=sorted(reference_ids))
    assert reference_ids and inputs
    for key, value in (("path", "../reference-evidence.yml"), ("source_commit", manifest["input"]["commit"]),
                       ("sha256", "bad")):
        altered = dict(manifest, reference_evidence=dict(index, **{key: value}))
        assert any(rule == "RM06" for rule, msg in replay.manifest_refusals(altered, t))
    randomizer = random.Random(42)

    def shuffled(mapping):
        items = list(mapping.items())
        randomizer.shuffle(items)
        return dict(items)

    for run in load(source / "stub/runs.yml")["runs"]:
        folder = source / "stub" / run["run"] / "assessment/findings"
        outputs = {path.stem: path.read_text() for path in folder.glob("F-*.md")}
        found = reader.run(outputs)
        compare(found, folder, {fid for fid, f in truth.items() if f.get("class") == "context_finding"})
        if run["outcome"] != "completed":
            assert not run["groups"]
            continue
        run_ids = set(recordcheck.defined("E", [folder.parents[1] / notes]))
        catalogs = dict(input_ids=inputs, reference_ids=reference_ids, run_ids=run_ids)
        result = group_findings(t, reference, found, **catalogs)
        actual = [dict(shape=g.shape, reference=list(g.reference), replay=list(g.replay), flags=list(g.flags))
                  for g in result]
        assert actual == run["groups"], (kind, run["run"], actual)
        for _ in range(10):
            assert group_findings(t, shuffled(reference), shuffled(found), **catalogs) == result
    print("✓", repo.name, t, "reference and runs")


services = service_ids("""| ID | Service | Tier | Upstream |
|---|---|---|---|
| S-01 | api | 1 | S-99 |
| S-02 | worker | 2 | |
""")
assert services == {"S-01", "S-02"}
for catalogue in (None, services):
    for claim in ("B-01", "T-01", "G-01", "E-1 E-12345", ""):
        bad = parse_finding(f"**What we see.** {claim}\n\n**Links.** E-123", catalogue)
        assert bad.malformed and not bad.units
facts = "**What we see.** E-101 E-101 J1.1 J2.3 S-01\nE-102 S-99\n**Links.** S-02 E-103"
service = parse_finding(facts, services)
assert service.units == {"S-01", "S-02"} and service.unknown_services == {"S-99"}
assert service.evidence == {"E-101", "E-102"} and not service.malformed
assert parse_finding(facts).units == {"J1.1", "J2.3"}
assert not parse_finding(facts, frozenset()).units
assert not parse_finding("**What we see.** S-99 E-101", services).units
assert not parse_finding("**What we see.** B-01 T-01 G-01 E-102", services).units
wrapped = parse_finding("**Model:** SRE,\ndimension 6 · **Decision:** proposed")
assert wrapped.model == "sre" and wrapped.dimension == "dimension 6"
for ref in ("dimension 6", "dimension 6.", "**dimension 6**", "**dimension 6.**",
            "Dimension 6 · **Decision:** proposed", "dimension 6\n**Links.** S-04"):
    assert parse_finding("**Model:** sre, " + ref).dimension == "dimension 6", ref
for ref in ("`error_semantics`", "dimension error_semantics.", "error_semantics\n**Decision:** proposed", "dimension `error_semantics`",
            "**dimension error_semantics** · **Decision:** proposed"):
    assert parse_finding("**Model:** observability, " + ref).dimension == "dimension error_semantics", ref
for version in (1, 2):
    ref = parse_finding(f"**Model:** observability, **dimension 4**, model\nversion {version}.")
    assert ref.dimension == f"dimension 4, model version {version}"
assert parse_finding("**Model:** sre\n\n**Links.** none").dimension is None
assert parse_finding("**Model:** sre · **Decision:** proposed").dimension is None
assert not parse_finding("**What we see.** E-301").malformed
for kind, decision in [("observability", "D-14"), ("sre", "D-11"), ("combined", "D-22")]:
    exercise(kind, decision)
PY
