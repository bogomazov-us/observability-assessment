#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check a maturity scoring file against the kit's scoring rules and print the profile.

    tools/maturity.py maturity.yml              check, then print the profile (Markdown)
    tools/maturity.py --check maturity.yml      check only
    tools/maturity.py --pair obs.yml sre.yml    check both files and the overlaps between them
    tools/maturity.py --migrate old.yml         print a version 2 file made from a version 1 one

Exit: 0 clean (warnings allowed), 1 rule violations, 2 usage or parse error.
Rules: method/maturity-model.md, "Scoring rules" and "Model versions"; rule IDs: tools/maturity.md.
"""
import argparse
import sys

try:
    import yaml
except ImportError:
    print("maturity.py: PyYAML is required (pip install pyyaml)", file=sys.stderr)
    sys.exit(2)

# Observability model, version 2 (method/maturity-model.md): number -> (name, id).
DIMENSIONS_V2 = {
    1: ("Business-function model", "business_functions"),
    2: ("Telemetry coverage", "telemetry_coverage"),
    3: ("Telemetry pipeline and signal quality", "pipeline_signal_quality"),
    4: ("Error semantics", "error_semantics"),
    5: ("Correlation", "correlation"),
    6: ("Business outcome data", "business_outcomes"),
    7: ("SLOs", "slos"),
    8: ("Alert quality", "alert_quality"),
    9: ("Incident response", "incident_response"),
    10: ("Outside-in checks", "outside_in"),
    11: ("Release observability", "release_observability"),
    12: ("Telemetry data governance and protection", "data_governance"),
    13: ("Telemetry cost", "telemetry_cost"),
    14: ("Operational analytics", "operational_analytics"),
    15: ("AI and LLM system observability", "ai_llm_systems"),
}
DIMENSIONS = {n: name for n, (name, _) in DIMENSIONS_V2.items()}
IDS = {n: i for n, (_, i) in DIMENSIONS_V2.items()}
# Version 1, kept to check old files and to migrate them.
DIMENSIONS_V1 = {
    1: "Business-function model",
    2: "Telemetry coverage",
    3: "Error semantics",
    4: "Correlation",
    5: "Business outcome data",
    6: "SLOs",
    7: "Alert quality",
    8: "Incident response",
    9: "Outside-in checks",
    10: "Release observability",
    11: "Data governance and cost",
    12: "Operational analytics",
}
# Migration, version 1 -> 2 ("Model versions"): v1 number -> v2 numbers; a v2 dimension whose
# criteria changed -> the first changed level (a v1 score at or above it is re-scored).
V1_TO_V2 = {1: (1,), 2: (2,), 3: (4,), 4: (5,), 5: (6,), 6: (7,), 7: (8,), 8: (9,), 9: (10,),
            10: (11,), 11: (12, 13), 12: (14,)}
CHANGED_FROM = {2: 4, 5: 4, 8: 4, 10: 3}
SPLIT = {12, 13}
NEW = {3}
# Added to version 2 later (0.21.0), optional: a file without it is valid, absent means not
# assessed. --migrate does not write it: version 1 had no such dimension and nobody assessed it.
ADDED_IN_V2 = {15}
CURRENT_VERSION = 2
SRE_DIMENSIONS = {
    1: "Service catalogue and criticality",
    2: "SLOs and error budgets",
    3: "Monitoring and alerting (light)",
    4: "Incidents and learning",
    5: "On-call health",
    6: "Change safety",
    7: "Resilience architecture and testing",
    8: "Capacity and performance",
    9: "Backup and disaster recovery",
    10: "Operations model: readiness, ownership, toil",
}
# model -> (dimension table, optional dimensions: N/A without agreed_by is no warning)
MODELS = {"observability": (DIMENSIONS, {14, 15}), "sre": (SRE_DIMENSIONS, set())}
VERSIONED = {1: (DIMENSIONS_V1, {12}), 2: (DIMENSIONS, {14, 15})}
# The combined format (sre/maturity-model.md, "Overlaps"): topic, observability dimension,
# SRE dimension, where it is scored (observability, sre, or both); per observability version.
OVERLAPS = (
    ("SLOs", 7, 2, "observability"),
    ("Alerts", 8, 3, "observability"),
    ("Incidents", 9, 4, "sre"),
    ("Releases", 11, 6, "both"),
)
OVERLAPS_V1 = (
    ("SLOs", 6, 2, "observability"),
    ("Alerts", 7, 3, "observability"),
    ("Incidents", 8, 4, "sre"),
    ("Releases", 10, 6, "both"),
)
STATUSES = ("scored", "partial", "not_scored", "na")
EVIDENCE_TYPES = ("export", "query", "trace", "code", "config", "interview", "document")
TOOL_EVIDENCE = ("export", "query", "trace", "code", "config")
CONFIDENCE = ("high", "medium", "low")


class Report:
    def __init__(self, path):
        self.path = path
        self.errors = []
        self.warnings = []

    def error(self, where, rule, msg):
        self.errors.append(f"{self.path}: {where}: {rule} {msg}")

    def warn(self, where, rule, msg):
        self.warnings.append(f"{self.path}: {where}: {rule} {msg}")


def is_text(v):
    return isinstance(v, str) and v.strip() != ""


def is_int(v):
    return isinstance(v, int) and not isinstance(v, bool)


def model_of(doc):
    return doc.get("model", "observability") if isinstance(doc, dict) else "observability"


def version_of(doc):
    """The observability model version: absent or 1 -> 1, 2 -> 2; anything else -> None."""
    v = doc.get("model_version", 1) if isinstance(doc, dict) else 1
    return v if is_int(v) and v in VERSIONED else None


def tables(doc):
    """(dimension table, optional dimensions, ids or None) for the file's model and version."""
    if model_of(doc) == "sre":
        return SRE_DIMENSIONS, set(), None
    v = version_of(doc)
    table, optional = VERSIONED[v]
    return table, optional, (IDS if v == 2 else None)


def check(doc, rep):
    model = model_of(doc)
    if model not in MODELS:
        rep.error("model", "M14", f"model must be one of {', '.join(MODELS)} (absent: observability)")
        return []
    if model == "observability" and version_of(doc) is None:
        rep.error("model_version", "M16", f"model_version must be 1 or 2 (absent: 1), not {doc.get('model_version')!r}")
        return []
    if model == "sre" and isinstance(doc, dict) and "model_version" in doc:
        rep.error("model_version", "M16", "the SRE model has one version: leave model_version out")
        return []
    table, optional, ids = tables(doc)
    ids_or_sre = ids is not None or model == "sre"
    if model == "observability" and ids is None:
        rep.warn("model_version", "W02", "model version 1 (12 dimensions): write a version 2 file with "
                 "tools/maturity.py --migrate (method/maturity-model.md, \"Model versions\")")
    scope = doc.get("scope") if isinstance(doc, dict) else None
    if not isinstance(scope, dict) or not scope.get("journeys") or not scope.get("services"):
        rep.error("scope", "M01", "scope must list journeys and services before any score")

    dims = doc.get("dimensions") if isinstance(doc, dict) else None
    if not isinstance(dims, list) or not dims:
        rep.error("dimensions", "M02", "no dimensions listed")
        return []

    seen = set()
    valid = []
    for i, d in enumerate(dims):
        if not isinstance(d, dict):
            rep.error(f"dimensions[{i}]", "M02", "entry is not a mapping")
            continue
        n = d.get("number")
        where = f"dimension {n}"
        if not is_int(n) or n not in table:
            rep.error(where, "M02", f"number must be 1-{len(table)}")
            continue
        if "name" in d and d["name"] != table[n]:
            rep.error(where, "M02", f"name must be '{table[n]}'")
        if n in seen:
            rep.error(where, "M03", "dimension listed twice")
            continue
        seen.add(n)
        if ids is None and "id" in d:
            rep.error(where, "M17", "ids come with model_version: 2 (this file is version 1 or the SRE model)")
        elif ids is not None and d.get("id") != ids[n]:
            rep.error(where, "M17", f"every dimension of model version 2 carries its id: '{ids[n]}' for dimension {n}")

        ref = d.get("refers_to")
        if ref is not None and parse_ref(ref, model) is None:
            rep.error(where, "M15", "refers_to must be '<other model>/<dimension number or id>', "
                      "e.g. observability/alert_quality or sre/4")

        status = d.get("status")
        if status not in STATUSES:
            rep.error(where, "M04", f"status must be one of {', '.join(STATUSES)}")
            continue

        if status in ("not_scored", "na"):
            if not is_text(d.get("reason")):
                rep.error(where, "M11", f"{status} needs a reason")
            if d.get("level") is not None:
                rep.error(where, "M11", f"{status} carries no level (not scored is not level 1)")
            if status == "na" and n not in optional and not is_text(d.get("agreed_by")):
                if optional:
                    opt = ", ".join(map(str, sorted(optional)))
                    rep.warn(where, "W01", f"N/A outside optional dimension{'s' if len(optional) > 1 else ''} {opt}: "
                             "record who on the client side agreed (agreed_by)")
                else:
                    rep.warn(where, "W01", f"N/A in the {model} model, which has no optional dimension: "
                             "record who on the client side agreed (agreed_by)")
            valid.append(d)
            continue

        level = d.get("level")
        if not isinstance(level, int) or isinstance(level, bool) or not 1 <= level <= 5:
            rep.error(where, "M05", "level must be an integer 1-5")
            continue
        if status == "partial":
            pl = d.get("partial_level")
            if not is_text(d.get("coverage")):
                rep.error(where, "M06", "partial needs the coverage written out (e.g. 'level 3 on 2 of 5 functions')")
            if not isinstance(pl, int) or isinstance(pl, bool) or pl <= level or pl > 5:
                rep.error(where, "M06", "partial needs partial_level above level: the level held on some functions")

        ev = d.get("evidence") or []
        if not isinstance(ev, list):
            rep.error(where, "M13", "evidence must be a list")
            ev = []
        types = []
        for j, e in enumerate(ev):
            if not isinstance(e, dict) or e.get("type") not in EVIDENCE_TYPES or not is_text(e.get("ref")):
                rep.error(where, "M13", f"evidence[{j}] needs type ({'/'.join(EVIDENCE_TYPES)}) and ref")
                continue
            types.append(e["type"])
        if not ev:
            rep.error(where, "M07", "every score names its evidence; level 1 names the search that came back empty")
        # The partial level is capped too (0.20.0), in the current models; a version 1 file keeps the
        # rule it was written under, so --migrate takes it as it was (method/maturity-model.md, "Model versions")
        top = (d.get("partial_level") if status == "partial" and is_int(d.get("partial_level"))
               and ids_or_sre else level)
        if top > 2 and not any(t in TOOL_EVIDENCE for t in types):
            rep.error(where, "M08", "above level 2 needs tool evidence (export, query, trace, code, config); interviews and documents cap at 2")

        conf = d.get("confidence")
        if conf not in CONFIDENCE:
            rep.error(where, "M10", "confidence must be high, medium or low")
        elif conf == "low" and top > 2:
            rep.error(where, "M09", "low confidence caps the score at 2")
        valid.append(d)

    na_c = doc.get("na_criteria") if isinstance(doc, dict) else None
    if na_c is not None and ids is None:
        rep.error("na_criteria", "M18", "na_criteria come with model_version: 2 (scoring rule 5); "
                  "the SRE model and version 1 record N/A per dimension")
    elif na_c is not None:
        if not isinstance(na_c, list):
            rep.error("na_criteria", "M18", "na_criteria must be a list")
            na_c = []
        for j, c in enumerate(na_c):
            ok = (isinstance(c, dict) and is_int(c.get("dimension")) and c.get("dimension") in table
                  and all(is_text(c.get(k)) for k in ("criterion", "reason", "agreed_by")))
            if not ok:
                rep.error(f"na_criteria[{j}]", "M18", "a criterion N/A names the dimension number, the criterion, "
                          "the reason and who on the client side agreed (agreed_by)")
            elif c["dimension"] not in seen:
                # An error since 0.23.0 (warning W04 from 0.21.0, announced in 0.22.0; backlog item 35)
                rep.error(f"na_criteria[{j}]", "M19", f"a criterion N/A refers to dimension {c['dimension']}, "
                          "which the file does not list: list the dimension (scored, partial, not_scored or na) and "
                          "keep the exclusion; do not drop an agreed exclusion silently, it records a client "
                          "decision")

    for k in ("average", "overall", "score"):
        if isinstance(doc, dict) and k in doc:
            rep.error(k, "M12", "no overall number: show the profile (agreed weights go in the report, not here)")
    return valid


def parse_ref(ref, model, obs_version=CURRENT_VERSION):
    """'observability/alert_quality' or 'observability/8' from an SRE file -> ('observability', 8);
    'sre/4' -> ('sre', 4). A number is read in the observability version given. None if malformed."""
    if not isinstance(ref, str) or ref.count("/") != 1:
        return None
    other, key = ref.split("/")
    if other == model or other not in MODELS:
        return None
    if other == "observability":
        table = VERSIONED[obs_version][0]
        if key.isdigit():
            return (other, int(key)) if int(key) in table else None
        by_id = {i: n for n, i in IDS.items()}
        return (other, by_id[key]) if obs_version == 2 and key in by_id else None
    return (other, int(key)) if key.isdigit() and int(key) in MODELS[other][0] else None


def scored(dims):
    return {d["number"] for d in dims if d.get("status") in ("scored", "partial")}


def overlap_target(model, number, ref, v):
    """When a dimension of an overlap topic refers to the other model, the reference must be the
    topic's counterpart in that version: returns the expected '<model>/<n>' if it is not."""
    if not ref:
        return None
    for _, o, s, _ in (OVERLAPS if v == 2 else OVERLAPS_V1):
        mine, other = (s, ("observability", o)) if model == "sre" else (o, ("sre", s))
        if number == mine and ref[0] == other[0] and ref[1] != other[1]:
            return f"{other[0]}/{IDS[other[1]] if other[0] == 'observability' and v == 2 else other[1]}"
    return None


def check_pair(files, rep):
    """files: {model: (path, valid dimensions, report)} for observability and sre."""
    obs, sre = scored(files["observability"][1]), scored(files["sre"][1])
    v = files["observability"][3]
    for topic, o, s, where in (OVERLAPS if v == 2 else OVERLAPS_V1):
        if where != "both" and o in obs and s in sre:
            keep, drop = (("observability", o), ("sre", s))[::1 if where == "observability" else -1]
            rep.error(f"topic {topic}", "P01",
                      f"scored in both files (observability {o}, sre {s}): score it once, in {keep[0]} {keep[1]}; "
                      f"{drop[0]} {drop[1]} is not_scored with refers_to: {keep[0]}/{keep[1]}")
    for model, (_, dims, own, _) in files.items():
        for d in dims:
            raw = d.get("refers_to")
            ref = parse_ref(raw, model, v)
            if raw is not None and ref is None and parse_ref(raw, model) is not None:
                own.error(f"dimension {d['number']}", "P02", f"refers_to {raw} is not a dimension of observability "
                          f"version {v}, the version of {files['observability'][0]}")
                continue
            if model == "sre" and ref and ref[0] == "observability" and raw.split("/")[1].isdigit():
                own.warn(f"dimension {d['number']}", "W03", f"refers_to {raw} by number, read in observability "
                         f"version {v}: write the id (observability/{IDS[ref[1]] if v == 2 else '<id>'})")
            want = overlap_target(model, d["number"], ref, v)
            if want is not None:
                own.error(f"dimension {d['number']}", "P03",
                          f"refers_to {raw}: for this topic the counterpart is {want} (observability version {v}, "
                          "overlap table in sre/maturity-model.md)")
                continue
            if ref and ref[1] not in (obs if ref[0] == "observability" else sre):
                own.error(f"dimension {d['number']}", "P02",
                          f"refers_to {ref[0]}/{ref[1]}, which is not scored in {files[ref[0]][0]}")


def level_cell(d):
    if d["status"] == "not_scored":
        return "not scored"
    if d["status"] == "partial":
        return f"{d['level']} (partial {d['partial_level']})"
    return str(d["level"])


def cell(v):
    return str(v).replace("|", "\\|").replace("\n", " ") if v else "—"


def render(doc, dims):
    table = tables(doc)[0]
    out = []
    scope = doc["scope"]
    if model_of(doc) == "observability":
        out.append(f"**Model:** observability, version {version_of(doc)}")
        out.append("")
    out.append(f"**Scope:** {', '.join(map(str, scope['journeys']))} · services: {', '.join(map(str, scope['services']))}")
    out.append("")
    out.append("| Dimension | Level | Coverage | Evidence | Confidence |")
    out.append("|---|---|---|---|---|")
    shown = sorted((d for d in dims if d["status"] != "na"), key=lambda d: d["number"])
    for d in shown:
        n = d["number"]
        if d["status"] == "not_scored":
            out.append(f"| {n} {table[n]} | not scored | {cell(d.get('reason'))} | — | — |")
            continue
        ev = "; ".join(e["ref"] for e in d.get("evidence") or [])
        out.append(f"| {n} {table[n]} | {level_cell(d)} | {cell(d.get('coverage'))} | {cell(ev)} | {d['confidence']} |")

    na = [d for d in dims if d["status"] == "na"]
    if na:
        out.append("")
        out.append("**Left out as N/A:** " + "; ".join(
            f"{d['number']} {table[d['number']]} — {d['reason']}" for d in sorted(na, key=lambda d: d["number"])))

    na_c = doc.get("na_criteria") or []
    if na_c:
        out.append("")
        out.append("**Criteria N/A:** " + "; ".join(
            f"{c['dimension']} {table[c['dimension']]}: {c['criterion']} — {c['reason']} ({c['agreed_by']})"
            for c in na_c))

    counts = {}
    for d in shown:
        if d["status"] in ("scored", "partial"):
            counts[d["level"]] = counts.get(d["level"], 0) + 1
    parts = []
    for lvl in sorted(counts):
        c = counts[lvl]
        parts.append(f"{c} {'dimension' if c == 1 else 'dimensions'} at {lvl}" if not parts else f"{c} at {lvl}")
    ns = sum(1 for d in shown if d["status"] == "not_scored")
    if ns:
        parts.append(f"{ns} not scored")
    out.append("")
    out.append("**Distribution:** " + (", ".join(parts) if parts else "nothing scored"))

    blocks = [d for d in shown if d.get("blocks_next_step")]
    out.append("")
    if blocks:
        out.append("**Block the next step:** " + "; ".join(f"{d['number']} {table[d['number']]}" for d in blocks))
    else:
        out.append("**Block the next step:** none marked (set `blocks_next_step: true` on up to three dimensions)")

    moves = doc.get("moves_fastest")
    if moves:
        out.append("")
        out.append("**What moves the score fastest**")
        out.append("")
        for m in moves:
            out.append(f"- {m}")
    return "\n".join(out)


def v1_note(d):
    """The version 1 score of a dimension, as text for a note."""
    st = d.get("status")
    if st in ("scored", "partial"):
        return level_cell(d)
    return {"not_scored": "not scored", "na": "N/A"}.get(st, str(st))


def migrate(doc):
    """A version 2 observability file from a version 1 one ("Model versions"). Raises ValueError.
    The caller checks the input and the output."""
    if model_of(doc) != "observability":
        raise ValueError("--migrate takes an observability file; the SRE model has one version")
    if version_of(doc) != 1:
        raise ValueError(f"--migrate takes a version 1 file; this one is model_version {doc.get('model_version')!r}")
    out = {"model": doc["model"]} if "model" in doc else {}
    out["model_version"] = CURRENT_VERSION
    out.update({k: v for k, v in doc.items() if k not in ("model", "model_version", "dimensions")})
    old = {d["number"]: d for d in doc.get("dimensions") or []}
    dims = []
    for n in sorted(DIMENSIONS):
        base = {"number": n, "id": IDS[n]}
        if n in ADDED_IN_V2:
            continue
        if n in NEW:
            dims.append({**base, "status": "not_scored", "reason": "new in model version 2: not scored yet"})
            continue
        v1 = next(o for o, news in V1_TO_V2.items() if n in news)
        d = old.get(v1)
        if d is None:
            continue
        record = {k: v for k, v in d.items() if k not in ("number", "name", "id", "blocks_next_step")}
        if n in SPLIT:
            flag = "; it blocked the next step in version 1" if d.get("blocks_next_step") else ""
            dims.append({**base, "status": "not_scored",
                         "reason": f"re-score: version 1 dimension 11 (data governance and cost) was split into "
                                   f"12 and 13; version 1: {v1_note(d)}, a note only{flag}",
                         "v1_record": {"number": 11, **record}})
            continue
        top = d.get("partial_level") if d.get("status") == "partial" else d.get("level")
        if n in CHANGED_FROM and d.get("status") in ("scored", "partial") and top >= CHANGED_FROM[n]:
            entry = {**base, "status": "not_scored",
                     "reason": f"re-score: criteria changed from level {CHANGED_FROM[n]} in model version 2; "
                               f"version 1 dimension {v1} was {v1_note(d)}, a note only",
                     "v1_record": {"number": v1, **record}}
            if d.get("blocks_next_step"):
                entry["blocks_next_step"] = True
            dims.append(entry)
            continue
        if d.get("status") == "partial" and is_int(top) and top > 2 and (
                d.get("confidence") == "low"
                or not any(isinstance(e, dict) and e.get("type") in TOOL_EVIDENCE for e in d.get("evidence") or [])):
            dims.append({**base, "status": "not_scored",
                         "reason": f"re-score: the partial level {top} is above what its evidence and confidence carry "
                                   f"in version 2 (rules M08, M09); version 1 dimension {v1} was {v1_note(d)}, a note only",
                         "v1_record": {"number": v1, **record},
                         **({"blocks_next_step": True} if d.get("blocks_next_step") else {})})
            continue
        dims.append({**base, **{k: v for k, v in d.items() if k not in ("number", "name", "id")}})
    out["dimensions"] = dims
    return out


def main():
    ap = argparse.ArgumentParser(description="Check a maturity scoring file and print the profile.")
    ap.add_argument("file", nargs="+", help="scoring file, e.g. maturity.yml (two with --pair)")
    ap.add_argument("--check", action="store_true", help="validate only, print no profile")
    ap.add_argument("--pair", action="store_true",
                    help="check an observability and an SRE file together (combined format); prints no profile")
    ap.add_argument("--migrate", action="store_true",
                    help="print a model version 2 file made from a version 1 observability file")
    ap.add_argument("--format", choices=("md",), default="md", help="output format (Markdown)")
    a = ap.parse_args()
    if len(a.file) != (2 if a.pair else 1):
        ap.error("--pair takes two files; otherwise give one")
    if a.migrate and (a.pair or a.check):
        ap.error("--migrate takes one file and no other option")

    loaded = []
    for path in a.file:
        try:
            with open(path, encoding="utf-8") as f:
                doc = yaml.safe_load(f)
        except (OSError, yaml.YAMLError) as e:
            print(f"{path}: cannot read: {e}", file=sys.stderr)
            return 2
        if not isinstance(doc, dict):
            print(f"{path}: not a mapping", file=sys.stderr)
            return 2
        loaded.append((path, doc))
    if a.migrate:
        path, doc = loaded[0]
        if model_of(doc) != "observability" or version_of(doc) != 1:
            try:
                migrate(doc)
            except ValueError as e:
                print(f"{path}: {e}", file=sys.stderr)
                return 2
        src = Report(path)
        check(doc, src)
        if src.errors:
            for e in src.errors:
                print(e, file=sys.stderr)
            print(f"{path}: not migrated: fix the version 1 file first", file=sys.stderr)
            return 1
        new = migrate(doc)
        res = Report(f"{path} (migrated)")
        check(new, res)
        for w in res.warnings:
            print(w, file=sys.stderr)
        if res.errors:
            for e in res.errors:
                print(e, file=sys.stderr)
            print(f"{path}: the migrated file does not pass the check; nothing printed", file=sys.stderr)
            return 1
        print("# Migrated from model version 1 by tools/maturity.py --migrate; comments were not kept.\n"
              "# Re-score the dimensions marked 're-score'; free text (moves_fastest) and references in other\n"
              "# files are not rewritten (method/maturity-model.md, \"Model versions\").")
        print(yaml.safe_dump(new, sort_keys=False, allow_unicode=True, width=1000), end="")
        if new.get("moves_fastest"):
            print(f"{path}: moves_fastest is free text: check the dimension numbers in it", file=sys.stderr)
        return 0
    if a.pair and sorted(model_of(doc) for _, doc in loaded) != ["observability", "sre"]:
        print("--pair needs one observability file (no model: or model: observability) and one model: sre file",
              file=sys.stderr)
        return 2

    reports, files = [], {}
    for path, doc in loaded:
        rep = Report(path)
        files[model_of(doc)] = (path, check(doc, rep), rep, version_of(doc))
        reports.append(rep)
    if a.pair and not any(r.errors for r in reports):
        rep = Report(" + ".join(a.file))
        check_pair(files, rep)
        reports.append(rep)

    errors = [e for r in reports for e in r.errors]
    for w in (w for r in reports for w in r.warnings):
        print(w, file=sys.stderr)
    if errors:
        for e in errors:
            print(e, file=sys.stderr)
        return 1
    if not a.check and not a.pair:
        path, doc = loaded[0]
        print(render(doc, files[model_of(doc)][1]))
    return 0

if __name__ == "__main__":
    sys.exit(main())
