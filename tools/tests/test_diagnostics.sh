#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Exercise the CLI parser, lint rules and coverage denominator on a fictional inventory.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 - <<'PY'
import io
import os
import sys
from contextlib import redirect_stdout, redirect_stderr
from pathlib import Path
from tempfile import TemporaryDirectory

import yaml
from tools import speclint

fixture = Path("tools/tests/fixtures/diagnostics/complete.yml").read_text()
schema = yaml.safe_load(Path("schemas/diagnostics.schema.yml").read_text())
assert schema["properties"]["diagnostics"]["properties"]["version"]["const"] == 1
try:
    from jsonschema import Draft7Validator, FormatChecker
except ImportError:
    if os.environ.get("KIT_REQUIRE_SCHEMA_TOOLS", "0") not in ("", "0"):
        raise
else:
    Draft7Validator.check_schema(schema)
    validator = Draft7Validator(schema, format_checker=FormatChecker())
    validator.validate(yaml.safe_load(fixture))
    validator.validate(yaml.safe_load(Path("example/worked-example.spec.yml").read_text()))
    assert not validator.is_valid(yaml.safe_load(fixture.replace("version: 1", "version: true")))


def check(flags, expected, *messages):
    spec.write_text(yaml.safe_dump(doc))
    out = io.StringIO()
    sys.argv = ["speclint", *flags.split(), str(spec)]
    with redirect_stdout(out), redirect_stderr(out):
        code = speclint.main()
    result = out.getvalue()
    assert code == expected and all(m in result for m in messages), (flags, expected, messages, result)


def reset():
    global doc, functions, snapshot, chain, sli, test
    doc = yaml.safe_load(fixture)
    functions = doc["journeys"][0]["functions"]
    snapshot = doc["diagnostics"]
    chain = snapshot["chains"][0]
    sli = chain["sli"]
    test = chain["verification"]


def gap(reason, score="0/1 (0%)"):
    check("--diagnostics", 0, "diagnostic coverage: " + score, reason)
    check("--diagnostic-ready", 1, "SL025", reason)


ready = "--diagnostic-ready"
with TemporaryDirectory() as tmp:
    spec = Path(tmp) / "spec" / "observability-spec.yml"
    book = spec.parent / "runbooks/hold.md"
    book.parent.mkdir(parents=True)
    reset()
    gap("runbook file")
    check("--check-files", 1, "runbook")
    outside = Path(tmp) / "outside.md"
    outside.write_text("outside")
    book.symlink_to(outside)
    check(ready, 1, "runbook file")
    book.unlink()
    book.write_text("Check the slot store and escalate to Reservations duty.")
    check("--strict " + ready, 0, "diagnostic coverage: 1/1 (100%)")
    check("--diagnostics --check-files", 0, "1/1 (100%)")
    for path in ("../outside.md", str(book), "runbooks"):
        chain["runbook"] = path
        check(ready, 1, "runbook file")
    print("ok   complete path, relative file, missing file, traversal and symlink")

    reset()
    functions[1]["critical"] = True
    gap("F2: missing chain", "1/2 (50%)")
    check("--strict", 0)
    del functions[1]["critical"]
    gap("F2: critical unknown", "unknown")
    functions[1]["critical"] = functions[0]["critical"] = False
    gap("no critical functions", "n/a")
    del doc["diagnostics"]
    check("--strict", 0)
    gap("missing diagnostics", "unknown")
    print("ok   incomplete, unknown and empty scope, legacy spec")

    for section, keys in (
        ("snapshot", ("max_age_days", "as_of")),
        ("chain", ("signal", "dependency", "failure_code", "business_owner", "technical_owner",
                   "on_call_owner", "route", "runbook")),
        ("sli", ("good", "valid", "min_volume", "window", "bad_percent_above")),
        ("test", ("checked_on", "evidence", "acknowledged", "delivered")),
    ):
        for key in keys:
            reset()
            del globals()[section][key]
            gap(key)
    reset()
    sli["valid"] = sli["good"]
    gap("identical")
    reset()
    doc["journeys"][0]["id"] = "[journey]"
    del doc["glossary"][0]
    gap("journey id")
    reset()
    del chain["status"]
    gap("proposed")
    reset()
    del functions[0]["service"]
    gap("service")
    reset()
    doc["signals"][0]["state"] = "differs"
    gap("signal differs")
    reset()
    for value in ("unknown", "[role]", " ", "TBD"):
        chain["business_owner"] = value
        gap("business_owner")
    reset()
    for key in ("delivered", "acknowledged"):
        test[key] = False
        gap(key)
        test[key] = True
    test["checked_on"] = "2025-04-12"
    check(ready, 0, "1/1")
    test["checked_on"] = "2025-04-11"
    gap("stale verification")
    test["checked_on"] = "2025-05-13"
    gap("after as_of")
    snapshot["as_of"] = "9999-12-31"
    gap("future")
    print("ok   omitted fields, placeholders, evidence, acknowledgement and freshness boundaries")

    for section, key, value in (
        ("snapshot", "version", True), ("snapshot", "version", 2),
        ("snapshot", "max_age_days", 0), ("snapshot", "chains", {}),
        ("test", "checked_on", "2025-02-30"), ("test", "acknowledged", "yes"),
        ("chain", "signal", "search.suggest.result"), ("chain", "function", "missing"),
        ("chain", "failure_code", "SEARCH_FAILED"), ("chain", "failure_code", "SLOT_TAKEN"),
        ("chain", "sli", []), ("chain", "owner", "typo"),
        ("sli", "window", "0m"), ("sli", "min_volume", True), ("sli", "min_volume", 0),
        ("sli", "bad_percent_above", 100), ("sli", "bad_percent_above", float("nan")),
    ):
        reset()
        globals()[section][key] = value
        check("", 1, "SL024", key)
        check(ready, 1, "SL024", "coverage: unknown")
    reset()
    functions[0]["critical"] = "false"
    check("", 1, "SL024", "critical")
    reset()
    snapshot["chains"].append(chain.copy())
    check("", 1, "SL024", "duplicates")
    reset()
    doc["taxonomy"].append(dict(doc["taxonomy"][0], context="after retry"))
    check("", 1, "SL024", "failure_context")
    chain["failure_context"] = "after retry"
    check(ready, 0, "1/1")
    for value in ("unknown", "[context]"):
        doc["taxonomy"][-1]["context"] = chain["failure_context"] = value
        check(ready, 1, "SL024", "failure_context")
    reset()
    chain["on_call_owner"] = "to decide with the client"
    gap("on_call_owner")
    print("ok   malformed block, references, duplicate paths and overloaded failure codes")
PY
