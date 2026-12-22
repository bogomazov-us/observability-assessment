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
import contextlib
import datetime
import io
import hashlib
import json
import random
import runpy
import shutil
from unittest.mock import patch
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace

import yaml

fx = Path("tools/tests/fixtures/replay")
sys.path[:0] = ["tools", str(fx)]
import recordcheck
import shapes
import build
import replay
import replay_group
import replay_reporting
from replay_group_sheet import render_group_sheet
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


kit = Path(sys.argv[1]).resolve() / "kit"
kit.mkdir()
for name in ("tools/agent", "sre/agent"):
    shutil.copytree(name, kit / name)
shutil.copy("README.md", kit)
subprocess.run(["git", "init", "-q", "-b", "main", kit], check=True)
subprocess.run(["git", "-C", kit, "add", "."], check=True)
subprocess.run(["git", "-C", kit, "-c", "user.name=Fixture", "-c", "user.email=fixture@replay",
                "commit", "-qm", "kit"], check=True)
commit = subprocess.check_output(["git", "-C", kit, "rev-parse", "HEAD"], text=True).strip()


def split_catalogue(repo):
    # Same engagement, but stage 1 defines E-101 only in the inventory.
    write = build.write

    def split(path, text):
        if path == "assessment/scan.md":
            catalog = text.split("## Evidence catalog", 1)[1].strip().splitlines()
            header, separator, row = catalog[:3]
            assert row.startswith("| E-101 |")
            inventory = "assessment/inventory.md"
            write(inventory, (repo / inventory).read_text() +
                  f"\n## Evidence catalog\n\n{header}\n{separator}\n{row}\n")
            text = text.replace(row + "\n", "")
        write(path, text)

    with patch.object(build, "write", split), patch.object(sys, "argv", ["build.py", str(repo)]):
        assert build.main() == 0


metrics = runpy.run_path("tools/harness-metrics.py")["main"]


def measure(paths, as_json=True, refused=False):
    out, err = io.StringIO(), io.StringIO()
    argv = ["harness-metrics.py", *map(str, paths)] + (["--json"] if as_json else [])
    with patch.object(sys, "argv", argv), patch.object(replay, "today_utc", return_value=datetime.date(2027, 7, 15)):
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            rc = metrics()
    assert ("verification failed" in err.getvalue()) == refused, err.getvalue()
    assert not refused or rc == 1
    for secret in ("-runner", "-store", "S-01 E-999", "private-canary", "candidate-1"):
        assert secret not in out.getvalue() + err.getvalue(), secret
    return out.getvalue()


def check_measures(states, before, types):
    text = measure(states, False)
    body, sep, section = text.partition("\nReplay\n")
    assert body == before[0] and sep, (body, before[0])
    data = json.loads(measure(states))
    results = data.pop("replay")
    assert json.dumps(data, indent=2, sort_keys=True) + "\n" == before[1]
    assert set(results) == set(types)
    for kind in types:
        assert section.count("replay." + kind) == 1
        assert results[kind]["reported"]
        assert results[kind]["arms"]["candidate"]["outcomes"]["completed"] >= 1
    return results


def exercise(kind, decision, historical=False):
    repo = Path(sys.argv[1]).resolve() / ("historical" if historical else kind)
    store = repo.with_name(repo.name + "-store")
    if kind == "observability":
        split_catalogue(repo)
    else:
        subprocess.run(["bash", fx / "build.sh", "--engagement", kind, repo], check=True)
    types = replay.TYPES if kind == "combined" else (kind,)
    states = [repo / "assessment" / replay.TYPE_DIRS[t] / replay.STATE_NAME for t in types]
    before = measure(states, False), measure(states)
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
        for assessment, other in (("observability", "sre"), ("sre", "observability")):
            text = (store / replay.store_folder(assessment) / "report.md").read_text()
            assert f"Assessment type — {assessment}" in text and f"Assessment type — {other}" not in text
        sections = check_measures(states, before, types)
        assert json.loads(measure(states[:1]))["replay"] == sections
        assert json.loads(measure(states[1:]))["replay"] == sections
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
        check_side(repo, store, kind, historical)
        if kind == "sre":
            result = check_measures(states, before, types)[kind]
            if historical:
                assert result["arms"]["candidate"]["median"] is None
                assert result["arms"]["candidate"]["outcomes"]["stopped"] == 1
            manifest = repo / replay.MANIFESTS[kind]
            save(manifest, dict(load(manifest), manifest=2, decision_ref="private-canary"))
            assert "replay" not in json.loads(measure(states, refused=True))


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


def check_side(repo, store, kind, historical=False):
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
    args = SimpleNamespace(repo=str(repo), assessment=t, decisions=None)
    def results():
        return replay_reporting.read_results(args, datetime.date(2027, 7, 15))

    assert results() == ([], None)
    command("eligibility")
    stage = store / replay.store_folder(t)
    if combined:
        attribute("attribution.yml", stage)
    sheet = load(stage / "eligibility.yml")
    sheet["findings"] = [r for r in sheet["findings"] if r["id"] in selected]
    for row in sheet["findings"]:
        row["eligibility"] = "uncertain" if historical else truth[row["id"]]["eligibility"]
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
    if repo.name == "observability":
        assert "E-101" not in inputs
        inventory_ids = shapes.ids_in(stage / "snapshot/assessment", ("inventory.md",))
        assert inventory_ids == {"E-101"}
        inputs.update(inventory_ids)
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

    runner = repo.with_name(repo.name + "-runner")
    runner.mkdir(exist_ok=True)
    ledger = repo / replay.LEDGERS[t]

    def prepare_stub(run, source_name=None):
        name = run["run"]
        command("prepare", "--arm", run["arm"], "--kit", str(kit), "--kit-commit", commit, "--runner", str(runner))
        doc = load(ledger)
        entry = doc["runs"][-1]
        assert entry["run"] == name
        workspace = Path(entry["workspace"])
        (workspace / ".git/replay-started").touch()
        entry.update(outcome=run["outcome"], collection="running", preflight=dict(result="passed", network_attested=True))
        save(ledger, doc)
        for path in (workspace / "assessment/findings").glob("F-*.md"):
            path.unlink()
        shutil.copytree(source / "stub" / (source_name or name), workspace, dirs_exist_ok=True)
        return workspace

    if historical:
        # No baseline, no eligible findings, a supplied finding alone in a new group.
        for number, outcome in enumerate(("completed", "failed", "stopped"), 1):
            name = f"candidate-{number}"
            workspace = prepare_stub(dict(run=name, arm="candidate", outcome=outcome), "candidate-1")
            if outcome == "stopped":
                doc = load(ledger)
                doc["runs"][-1]["collection"] = "discarded"
                save(ledger, doc)
                continue
            if outcome == "completed":
                findings = workspace / "assessment/findings"
                for path in findings.glob("F-*.md"):
                    path.unlink()
                (findings / "F-001.md").write_text("**What we see.** S-01 E-999\n")
            command("collect", name, "--kit", str(kit))
        command("group")
        command("report")
        text = (stage / "report.md").read_text()
        assert text.startswith("# historical agreement under restricted evidence")
        assert "Agreement not measured" in text and "Median agreement not measured" in text
        assert "blocked 0, completed 1, failed 1, stopped 1" in text
        assert 'Changed `"F-001"`' in text and "S-01 E-999" in text and 'Dropped `"F-002"`' in text
        assert "New findings 0" in text
        assert results()[1]["arms"]["candidate"]["median"] is None
        return

    expected = {}
    for run in load(source / "stub/runs.yml")["runs"]:
        name = run["run"]
        workspace = prepare_stub(run)
        command("collect", name, "--kit", str(kit))
        assert not workspace.exists()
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
        expected[name] = render_group_sheet(t, name, run["arm"], result,
            {fid: read(reader.entries[fid]) for fid in selected}, {fid: outputs[fid] for fid in found},
            {fid: truth[fid]["eligibility"] for fid in selected}, {fid: truth[fid]["verdict"] for fid in selected},
            set(manifest["input"]["supplied"]))
    verified = {}
    verify = replay_group.verified_runs

    def capture(*args):
        items = verify(*args)
        verified.update({item["run"]: item for item in items})
        return items

    with patch.object(replay_group, "verified_runs", capture):
        command("group")
    groups = stage / "groups"
    assert {path.stem: path.read_text() for path in groups.iterdir()} == expected
    original = replay_group.collect._published
    with patch.object(replay_group.collect, "_published", lambda *args: shuffled(original(*args))):
        command("group")
    assert {path.stem: path.read_text() for path in groups.iterdir()} == expected

    def refuse(reason, action="group"):
        output = io.StringIO()
        with contextlib.redirect_stderr(output):
            try:
                status = replay.main([action, "--repo", str(repo), "--assessment", t],
                                     today=datetime.date(2027, 7, 15))
            except SystemExit as exc:
                status = exc.code
        assert status == 1 and reason in output.getvalue(), output.getvalue()

    target = groups / "candidate-1.md"
    target.write_text(expected["candidate-1"] + "reviewer's decision")
    refuse("leaving existing decisions untouched")
    assert target.read_text().endswith("reviewer's decision")
    target.unlink()
    target.symlink_to(ledger)
    refuse("unsafe group sheet")
    target.unlink()
    for path, reason in ((stage / "runs/candidate-1" / notes, "publication or workspace changed"),
                         (stage / "runs/candidate-1/collection.json", "publication or workspace changed"),
                         (stage / "reference-evidence.yml", "RM11")):
        saved = path.read_bytes()
        path.chmod(0o600)
        path.write_bytes(saved + b" ")
        refuse(reason)
        path.write_bytes(saved)
        assert not target.exists()
    index_path = stage / "reference-evidence.yml"
    index_path.rename(index_path.with_suffix(".aside"))
    refuse("RM10")
    index_path.with_suffix(".aside").rename(index_path)
    ledger.rename(ledger.with_suffix(".aside"))
    refuse("missing ledger entry")
    ledger.with_suffix(".aside").rename(ledger)
    command("group")
    assert target.read_text() == expected["candidate-1"]
    for name, item in verified.items():
        path = groups / (name + ".md")
        blank = replay_group.read_review(str(store), {}, item)
        assert all(c.selected and c.value is None for c in blank.cells)
        assert {c.key.finding for c in blank.cells if c.supplied} == set(manifest["input"]["supplied"])
        if not sre and name == "candidate-1":
            merge = [c for c in blank.cells if c.group.shape == "merge"]
            assert [(c.key.finding, c.kind) for c in merge] == [
                ("F-003", "reference"), ("F-004", "reference"), ("F-005", "refuted")]
        if combined and name == "baseline-1":
            assert {c.key.side for c in blank.cells if c.key.finding == "F-013"} == {"reference", "replay"}
        edited = expected[name]
        for cell in blank.cells:
            key = cell.key
            assert (key.assessment, key.run) == (t, name)
            prefix = f"| {key.side} | `{key.finding}` | "
            choices = ", ".join(f"`{choice}`" for choice in cell.choices)
            row = prefix + choices + " | "
            answer = " | no |" if cell.supplied else cell.choices[0] + " | yes |"
            edited = edited.replace(row + " | yes |", row + answer, 1)
        path.write_text(edited)
        review = replay_group.read_review(str(store), {}, item)
        assert review.sample == tuple(c.key for c in blank.cells if not c.supplied)
        assert review.sample_count == len(review.sample)
        assert all(c.value == (None if c.supplied else c.choices[0]) for c in review.cells)
        if name == "candidate-1":
            refuse("leaving existing decisions untouched")
            assert path.read_text() == edited
        path.write_text(expected[name])
    report = stage / "report.md"
    assert results() == (load(ledger)["runs"], None)
    state = repo / "assessment" / replay.TYPE_DIRS[t] / replay.STATE_NAME
    pending = json.loads(measure([state]))["replay"][t]
    assert not pending["reported"] and pending["arms"]["candidate"]["outcomes"]["completed"]
    command("report")
    blank_report = report.read_bytes()
    queue, key = stage / "review-queue.json", stage / "review-key.json"
    before = {name: (groups / (name + ".md")).read_bytes() for name in verified}
    command("review-queue")
    packet, mapping = json.loads(queue.read_bytes()), json.loads(key.read_bytes())
    assert queue.stat().st_mode & 0o777 == key.stat().st_mode & 0o777 == 0o600
    assert sorted(mapping["runs"].values()) == sorted(verified)
    assert mapping["packet_sha256"] == hashlib.sha256(queue.read_bytes()).hexdigest()
    assert set(packet["cases"]) == set(mapping["runs"])
    for code, case in packet["cases"].items():
        item = verified[mapping["runs"][code]]
        assert set(case["findings"]["reference"]) == set(item["reference"])
        assert set(case["findings"]["replay"]) == set(item["replay"])
        assert all(row["decision"] is None for row in case["tasks"])
        assert all(row["reference"] in item["reference"] and row["replay"] in item["replay"]
                   for row in case["links"])
        assert all("accepted" in row["strict_link"] for row in case["links"])
        assert "run" not in case and "arm" not in case
    assert all(name not in queue.read_text() for name in verified)
    assert mapping["seed"] not in queue.read_text()
    assert before == {name: (groups / (name + ".md")).read_bytes() for name in verified}
    assert report.read_bytes() == blank_report
    if sre and not historical:
        def submit(name, data):
            path = stage / name
            path.write_text(json.dumps(data))
            path.chmod(0o600)

        def refused(phase, reason):
            with contextlib.redirect_stderr(io.StringIO()) as errors:
                assert replay.main(["review-report", "--repo", str(repo), "--assessment", t,
                                    "--phase", phase], today=datetime.date(2027, 7, 15)) == 1
            assert reason in errors.getvalue(), errors.getvalue()

        def digest(name):
            return hashlib.sha256((stage / name).read_bytes()).hexdigest()

        command("review-report", "--phase", "prepare", "--sample-per-stratum", "1", "--budget-minutes", "60")
        plan = "review-plan-v2.json"
        audit = stage / "review-report-v2.json"
        assert all(name not in (stage / plan).read_text() for name in verified)
        answers = {}
        for task_id, task in load(stage / plan)["tasks"].items():
            ref = task["side"] == "reference"
            choice = ("different" if "different" in task["choices"] else "claim_not_repeated") if ref else task["choices"][0]
            answers[task_id] = dict(decision=choice, novelty=None if ref else "unclear",
                                    peers=[], rationale="No match in fixture", uncertain=False)
        task_id = next(k for k, row in answers.items() if row["decision"] == "different")
        invalid = {**answers, task_id: dict(answers[task_id], decision="partial", peers=["wrong/F-001"])}
        submit("review-a.json", dict(binding=digest(plan), answers=invalid))
        submit("review-b.json", dict(binding=digest(plan), answers=answers))
        refused("select", "invalid reference peers")
        for letter in ("a", "b"):
            submit(f"review-{letter}.json", dict(binding=digest(plan), answers=answers))
        command("review-report", "--phase", "select")
        sample = "review-selection-v2.json"
        required = load(stage / sample)["sample"]["required"]
        sign = dict(binding=digest(sample), resolutions={i: answers[i] for i in required},
                    minutes=None, signed_off=False)
        submit("review-signoff.json", sign)
        refused("finalize", "human sign-off required")
        assert not audit.exists()
        submit("review-signoff.json", dict(sign, signed_off=True))
        command("review-report", "--phase", "finalize")
        command("review-report", "--phase", "finalize")
        revised = json.loads(audit.read_bytes())
        assert revised["audit"]["within_budget"] is None and revised["runs"] == mapping["runs"]
        assert revised["arms"]["candidate"]["after"]["detection"]["median"] == 0
        assert revised["arms"]["candidate"]["before"]["incomplete_runs"]
        candidate = revised["arms"]["candidate"]
        assert candidate["groups"] == sum(row["groups"] for row in candidate["runs"].values())
        assert candidate["ambiguous_share"] == candidate["automatic"].get("ambiguous", 0) / candidate["groups"]
        assert audit.stat().st_mode & 0o777 == 0o600
        assert before == {name: (groups / (name + ".md")).read_bytes() for name in verified}
        assert report.read_bytes() == blank_report
        original = audit.read_bytes()
        submit("review-signoff.json", dict(sign, signed_off=True, minutes=20))
        refused("finalize", "earlier review preserved")
        assert audit.read_bytes() == original
        submit("review-signoff.json", dict(sign, signed_off=True))
        submit("review-a.json", dict(binding="stale", answers=answers))
        refused("finalize", "wrong review binding")
    original_queue = queue.read_bytes()
    original_key = key.read_bytes()
    queue.unlink()
    queue.symlink_to(report)
    refuse("unsafe review file", "review-queue")
    queue.unlink()
    command("review-queue")
    assert queue.read_bytes() == original_queue
    queue.write_bytes(b"human copy")
    refuse("review queue differs", "review-queue")
    assert queue.read_bytes() == b"human copy"
    queue.write_bytes(original_queue)
    key.write_bytes(b"invalid")
    refuse("invalid review key", "review-queue")
    key.write_bytes(original_key)
    command("review-queue")
    assert report.stat().st_mode & 0o777 == 0o600
    assert results()[1]["arms"]["candidate"]["median"] == 0
    target.write_text(expected["candidate-1"] + "edited outside the decision cells")
    refuse("invalid group sheet", "report")
    refuse("invalid group sheet", "review-queue")
    assert report.read_bytes() == blank_report
    target.write_text(expected["candidate-1"])
    ledger.rename(ledger.with_suffix(".aside"))
    refuse("missing ledger entry", "report")
    ledger.with_suffix(".aside").rename(ledger)
    report.unlink()
    report.symlink_to(target)
    refuse("unsafe or unreadable report", "report")
    assert target.read_text() == expected["candidate-1"]
    report.unlink()

    # One eligible decision, with a second eligible row selected and unanswered.
    ids = ("F-010", "F-011") if combined else ("F-003", "F-004")
    lines = target.read_text().splitlines(True)
    for i, line in enumerate(lines):
        if line.endswith(" |  | yes |\n"):
            if line.startswith(f"| reference | `{ids[0]}` |"):
                lines[i] = line.replace(" |  | yes |", " | equivalent | yes |")
            elif not line.startswith(f"| reference | `{ids[1]}` |"):
                lines[i] = line.replace(" |  | yes |", " |  | no |")
    target.write_text("".join(lines))
    command("report")
    md = report.read_text()
    command("review-queue")
    assert queue.read_bytes() == original_queue and key.read_bytes() == original_key
    assert "Sample share 50.00% among 2 eligible" in md, md
    assert "significan" not in md and "descriptive only" in md
    assert "Sample size 2" in md and "Agreement lower bound over all eligible " + (
        "16.67%" if combined else "33.33%") in md
    if combined:
        assert 'Changed `"F-006"`' in md and "Model:" in md
        assert 'provenance unresolved 1 — `"F-020"`' in md
        assert "Would ask 2, asked again 1" in md
        assert "Would check — comparability unknown 0, new 1, not new 1" in md
    else:
        assert 'Kept `"F-001"`, `"F-002"`' in md
        assert "blocked 1, completed 1, failed 0, stopped 0" in md
        receipt = stage / "runs/baseline-2/collection.json"
        receipt.chmod(0o600)
        saved = receipt.read_bytes()
        receipt.write_bytes(saved + b" ")
        refuse("publication or workspace changed", "report")
        refuse("publication or workspace changed", "review-queue")
        receipt.write_bytes(saved)
    if not sre:
        assert "Median agreement 16.67%" in md and "Agreement range 0.00% to 33.33%" in md
        assert "candidate minus baseline) — +16.67 percentage points" in md
    assert results()[1]["arms"]["candidate"]["runs"]["candidate-1"]["sample"]["share"] == .5
    score = json.loads(measure([state]))["replay"][t]["arms"]["candidate"]["runs"][0]
    assert score["sample"]["share"] == .5 and score["agreement"] == (1 / 6 if combined else 1 / 3)
    target.write_text(expected["candidate-1"])
    assert t not in json.loads(measure([state], refused=True)).get("replay", {})
    try:
        results()
    except replay_group.LifecycleError as exc:
        assert "differs" in str(exc)
    else:
        raise AssertionError("accepted stale report")
    command("report")
    assert report.read_bytes() == blank_report
    if combined:
        workspace = prepare_stub(dict(run="candidate-2", arm="candidate", outcome="completed"), "candidate-1")
        (workspace / "assessment/findings/F-006.md").unlink()
        command("collect", "candidate-2", "--kit", str(kit))
        command("group")
        command("report")
        assert 'Dropped `"F-006"`' in report.read_text()
        score = results()[1]["arms"]["candidate"]["runs"]["candidate-2"]
        assert score["context"]["dropped"] == ["F-006"] and score["new_count"] == 0
    print("✓", repo.name, t, "reference and collected runs")

    if repo.name == "observability":
        # A real run and the reference both define E-401. No edge, no unresolved flag.
        # E-101 is both input and local on the run side, so it is unresolved there.
        extra = dict(run="candidate-3", arm="candidate", outcome="completed")
        workspace = prepare_stub(extra, "candidate-1")
        refuse("unfinished or inconsistent run", "report")
        refuse("unfinished or inconsistent run", "review-queue")
        findings = workspace / "assessment/findings"
        for path in findings.glob("F-*.md"):
            path.unlink()
        (findings / "F-007.md").write_text(read(reader.entries["F-007"]))
        (findings / "F-008.md").write_text("**What we see.** J1.1 E-101")
        (workspace / notes).write_text("## Evidence catalog\n### E-401\nResult: cites E-999\n### E-101\n")
        command("collect", extra["run"], "--kit", str(kit))
        command("group")
        text = (groups / "candidate-3.md").read_text()
        assert text.count("unresolved_evidence") == 1
        assert "missing`" in text.split("### reference `F-007`")[0].split("## Group ")[-1]
        assert "new`" in text.split("### replay `F-007`")[0].split("## Group ")[-1]

        # Retained runs keep the original leave in their ledger and receipt.
        register = repo / "decisions.md"
        contents = register.read_text()
        original = next(line for line in contents.splitlines() if line.startswith("| D-14 |"))
        register.write_text(contents.replace(original, original + "\n| D-16 | Extend leave | sponsor | 2027-07-15 |"))
        before = ledger.read_bytes()
        assert replay.main(["reauthorize", "D-16", "--repo", str(repo)], today=datetime.date(2027, 7, 15)) == 0
        command("verify")
        target.unlink()
        command("group")
        command("report")
        assert 'Dropped `"F-001"`, `"F-002"`' in report.read_text()
        assert ledger.read_bytes() == before
        assert target.read_text() == expected["candidate-1"]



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
for version in (2, 3):
    key = parse_finding(f"**Model:** sre, dimension 4 (model version {version})").dimension
    assert key == f"dimension 4, model version {version}"
for suffix in (" (scope note)", " (primary). A related dimension 7 is outside scope.", " (another dimension 7 is out of scope)."):
    assert parse_finding("**Model:** sre, dimension 4" + suffix).dimension == "dimension 4"
assert parse_finding("**Model:** sre, dimension 6, model version 3 (note)").dimension == "dimension 6, model version 3"
for bad in ("dimension 6 (note", "dimension 6 (note) extra", "dimension 6 or 3 (note)"):
    assert parse_finding("**Model:** sre, " + bad).dimension is None
legacy = "**What follows.** Test recovery. Moves SRE dimension 6. **Model:** sre"
assert parse_finding(legacy).dimension == "dimension 6"
assert parse_finding(legacy.replace(". **Model:", ".\n**Model:")).dimension == "dimension 6"
assert parse_finding(legacy + ", dimension 4").dimension == "dimension 4"
for invalid in (legacy.replace("What follows", "What we see"), legacy.replace("sre", "observability"), legacy + "-other",
                legacy.replace("SRE dimension", "observability dimension"), legacy.replace("6.", "6. Other text."),
                legacy.replace("6.", "6.\n\n"), legacy.replace("Moves", "Does not move")):
    assert parse_finding(invalid).dimension is None, invalid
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
exercise("sre", "D-11", historical=True)
PY
