# SPDX-License-Identifier: Apache-2.0
"""Validate the optional diagnostic snapshot and account for every critical function."""

import re
from datetime import date, datetime, timezone
from pathlib import Path

OWNERS = ("business_owner", "technical_owner", "on_call_owner")
UNRESOLVED = {"unknown", "unverified", "tbd", "todo", "none", "n/a", "pending", "?", "-",
              "unassigned", "placeholder", "not known", "not verified", "tbc",
              "to decide with the client"}


def known(value):
    return (isinstance(value, str) and bool(value.strip())
            and value.strip().casefold() not in UNRESOLVED
            and not re.fullmatch(r"\[.*\]|<.*>", value.strip(), re.DOTALL))


def calendar_day(value):
    if type(value) is date:  # PyYAML reads unquoted dates as date objects.
        return value
    if isinstance(value, str) and re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", value):
        try:
            return date.fromisoformat(value)
        except ValueError:
            pass
    raise ValueError("expected a calendar date (YYYY-MM-DD)")


def positive(value):
    return type(value) is int and value > 0


def fields(item, path, rules):
    """Omitted fields are review gaps. Supplied fields must have the right shape."""
    if not isinstance(item, dict):
        raise ValueError(f"{path} must be a mapping")
    for key, value in item.items():
        if key not in rules:
            raise ValueError(f"unknown key {path}.{key}")
        try:
            valid = rules[key](value)
        except ValueError as exc:
            raise ValueError(f"{path}.{key}: {exc}") from exc
        if not valid:
            raise ValueError(f"invalid {path}.{key}")


def text(value):
    return isinstance(value, str)


def flag(value):
    return type(value) is bool


def mapping(value):
    return isinstance(value, dict)


def parse(snapshot, inventory):
    fields(snapshot, "diagnostics", {
        "version": lambda v: type(v) is int and v == 1,
        "as_of": calendar_day, "max_age_days": positive,
        "chains": lambda v: isinstance(v, list),
    })
    if "version" not in snapshot:
        raise ValueError("diagnostics.version is required")
    chains = {}
    for i, chain in enumerate(snapshot.get("chains", [])):
        path = f"diagnostics.chains[{i}]"
        fields(chain, path, {
            "function": known, "signal": text, "failure_code": text, "failure_context": text,
            "dependency": text, "status": lambda v: v in ("proposed", "confirmed"),
            **dict.fromkeys(OWNERS, text), "route": text, "runbook": text,
            "sli": mapping, "verification": mapping,
        })
        fid = chain.get("function")
        if fid not in inventory:
            raise ValueError(f"{path}.function must name a function in journeys")
        if fid in chains:
            raise ValueError(f"{path}.function duplicates the chain for {fid}")
        fields(chain.get("sli", {}), path + ".sli", {
            "good": text, "valid": text,
            "window": lambda v: text(v) and re.fullmatch(r"[1-9][0-9]*[smhd]", v),
            "min_volume": positive,
            "bad_percent_above": lambda v: type(v) in (int, float) and 0 <= v < 100,
        })
        fields(chain.get("verification", {}), path + ".verification", {
            "checked_on": calendar_day, "delivered": flag, "acknowledged": flag, "evidence": text,
        })
        chains[fid] = chain
    return chains


def local_file(base, name):
    path = Path(name)
    if path.is_absolute() or ".." in path.parts:
        return False
    try:
        target = (base / path).resolve(strict=True)
        return target.is_relative_to(base) and target.is_file()
    except (OSError, ValueError, RuntimeError):
        return False


def path_gaps(chain, snapshot, signals, taxonomy):
    fid = chain["function"]
    gaps = []
    if chain.get("status") != "confirmed":
        gaps.append("path proposed")
    for key in ("dependency", "signal", "failure_code", *OWNERS, "route", "runbook"):
        if not known(chain.get(key)):
            gaps.append(key)
    if known(chain.get("signal")):
        matches = [s for s in signals.get(fid, []) if s.get("name") == chain["signal"]]
        if len(matches) != 1:
            raise ValueError(f"{fid}: signal must match one signal for this function")
        signal = matches[0]
        if signal["state"] != "live":
            gaps.append(f"signal {signal['state']}")
        if not known(signal.get("evidence")):
            gaps.append("signal evidence")
    if known(chain.get("failure_code")):
        rows = [row for row in taxonomy if row["function"] == fid and row["code"] == chain["failure_code"]
                and ("failure_context" not in chain or row.get("context") == chain["failure_context"])]
        if ("failure_context" in chain and not known(chain["failure_context"])) or (
                len(rows) != 1 or rows[0]["class"] not in ("failure", "ambiguous", "unknown")):
            raise ValueError(f"{fid}: failure_code and failure_context must match one failure, "
                             "ambiguous or unknown taxonomy row for this function")

    sli = chain.get("sli", {})
    for key in ("good", "valid"):
        if not known(sli.get(key)):
            gaps.append(f"sli.{key}")
    if known(sli.get("good")) and sli["good"].strip() == sli.get("valid", "").strip():
        gaps.append("sli.good and sli.valid are identical")
    for key in ("window", "min_volume", "bad_percent_above"):
        if key not in sli:
            gaps.append(f"sli.{key}")

    test = chain.get("verification", {})
    for key in ("delivered", "acknowledged"):
        if test.get(key) is not True:
            gaps.append(f"verification.{key}")
    if not known(test.get("evidence")):
        gaps.append("verification.evidence")
    if "checked_on" not in test:
        gaps.append("verification.checked_on")
    elif "as_of" in snapshot:
        age = (calendar_day(snapshot["as_of"]) - calendar_day(test["checked_on"])).days
        if age < 0:
            gaps.append("verification after as_of")
        elif "max_age_days" in snapshot and age > snapshot["max_age_days"]:
            gaps.append(f"stale verification ({age} days)")
    return gaps


def assess(doc, inventory, signals, spec, check_files, report):
    """Return the coverage line and gaps. Invalid structure cannot yield a score."""
    if "diagnostics" not in doc:
        return "unknown", ["missing diagnostics"]
    snapshot = doc["diagnostics"]
    chains = parse(snapshot, inventory)
    gaps = []
    for key in ("as_of", "max_age_days"):
        if key not in snapshot:
            gaps.append(f"missing diagnostics.{key}")
    if "as_of" in snapshot and calendar_day(snapshot["as_of"]) > datetime.now(timezone.utc).date():
        gaps.append("as_of is in the future")
    dated = not gaps

    complete = total = 0
    classified = True
    for fid, (journey, function) in inventory.items():
        if "service" in function and not text(function["service"]):
            raise ValueError(f"{fid}: service must be text")
        if "critical" in function and not flag(function["critical"]):
            raise ValueError(f"{fid}: critical must be true or false")
        critical = function.get("critical")
        if critical is None:
            classified = False
            gaps.append(f"{fid}: critical unknown")
        reasons = []
        if not known(journey):
            reasons.append("journey id")
        if not known(function.get("service")):
            reasons.append("service")
        chain = chains.get(fid)
        if chain is None:
            reasons.append("missing chain")
        else:
            reasons.extend(path_gaps(chain, snapshot, signals, doc.get("taxonomy") or []))
            book = chain.get("runbook")
            if known(book) and (check_files or (report and critical)):
                if not local_file(Path(spec).resolve().parent, book):
                    if check_files:
                        raise ValueError(f"{fid}: runbook must be a file inside the spec directory")
                    reasons.append("runbook file missing or outside the spec directory")
        if critical:
            total += 1
            if reasons:
                gaps.append(f"{fid}: " + ", ".join(reasons))
            elif dated:
                complete += 1
    if not classified:
        return "unknown", gaps
    if not total:
        return "n/a", gaps + ["no critical functions"]
    percent = f"{100 * complete / total:.2f}".rstrip("0").rstrip(".")
    return f"{complete}/{total} ({percent}%)", gaps
