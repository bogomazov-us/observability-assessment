#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Offline acceptance drill. No tickets, notifications or live traffic.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 - <<'PY'
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory
import sys

import yaml

store = Path("example/worked-example.spec.yml")
demo = Path("example/journey-health.html").read_text()
doc = yaml.safe_load(store.read_text())
snapshot = doc["diagnostics"]
chains = {c["function"]: c for c in snapshot["chains"]}
signals = {s["function"]: s for s in doc["signals"]}
assert all(c["signal"] in demo for c in chains.values())
assert "default-src 'none'" in demo and "https://" not in demo and "http://" not in demo
assert 'data-field="' in demo and "response_runbook" in demo and "response_owner" in demo


def lint(spec, mode, code, *expected):
    result = run([sys.executable, "tools/speclint.py", "--strict", mode, str(spec)],
                 text=True, capture_output=True)
    assert result.returncode == code, result
    for part in expected:
        assert part in result.stdout, (part, result)


lint(store, "--diagnostics", 0, "0/3 (0%)", "C2:", "signal differs")
lint(store, "--diagnostic-ready", 1, "SL025", "on_call_owner")
c = chains["C2"]
rule = c["sli"]
rows = {(t["code"], t.get("context")): t["class"] for t in doc["taxonomy"] if t["function"] == "C2"}
timeout = rows[c["failure_code"], c["failure_context"]]
decline = rows["DECLINED", "reason CARD"]
assert (timeout, decline) == ("failure", "expected")


def payment_window(good, timed_out, refused):
    # The caller excludes definite refusals. A timeout with no authorisation counts as bad.
    outcomes = ["good"] * good + [timeout] * timed_out + [decline] * refused
    valid = len(outcomes) - outcomes.count("expected")
    if valid < rule["min_volume"]:
        return "grey"
    return "breach" if 100 * (valid - good) > rule["bad_percent_above"] * valid else "clear"


assert payment_window(49, 0, 20) == "grey"
assert payment_window(48, 2, 20) == "clear"
assert payment_window(175, 35, 20) == "breach"
assert payment_window(210, 0, 20) == "clear"  # recovery on the same denominator
assert c["signal"] == "checkout.payment.result" and c["dependency"] == "Payment provider"

# Only the private temporary copy advances. A healthy window never proves receipt.
with TemporaryDirectory() as folder:
    spec = Path(folder) / "drill.yml"
    snapshot["as_of"] = "2025-05-15"

    def coverage(mode, code, *expected):
        spec.write_text(yaml.safe_dump(doc))
        lint(spec, mode, code, *expected)

    for fid in ("C2", "C1", "C3"):
        path = chains[fid]
        signals[fid].update(state="live", evidence="synthetic trace " + fid)
        path.update(status="confirmed", on_call_owner=fid + " duty", route="drill-" + fid,
                    runbook=fid + ".md", verification=dict(checked_on="2025-05-14",
                    delivered=True, acknowledged=fid != "C2", evidence="drill receipt " + fid))
        (spec.parent / path["runbook"]).write_text("Read back the operation before retrying.")
        if fid == "C2":
            coverage("--diagnostic-ready", 1, "0/3", "verification.acknowledged")
            path["verification"]["acknowledged"] = True
            coverage("--diagnostics", 0, "1/3 (33.33%)", "C1:", "C3:")
    coverage("--diagnostic-ready", 0, "3/3 (100%)")
    c["route"] = ""
    coverage("--diagnostic-ready", 1, "2/3 (66.67%)", "C2: route")
    c["route"] = "drill-C2"
    c["signal"] = chains["C1"]["signal"]
    coverage("--diagnostic-ready", 1, "SL024", "coverage: unknown")
print("✓ Fictional checkout: typed failure, threshold, recovery, acknowledgement and broken routing")
PY
