#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Replay a confirmed stage 4 under a retention record (planning/replay).

    tools/replay.py retention [--repo DIR] [--decisions FILE] [--store PATH]
        check replay/retention.yml in the engagement repository DIR (default: the current
        folder): every field filled, decision_ref exactly one decision of the register
        (DIR/decisions.md unless --decisions), delete_by not past, withdrawn_ref null, the
        store an absolute path outside DIR and, with --store, the path a command uses

Every subcommand that processes client data calls require_retention() first; a refusal stops it
and there is no override. "Today" is the UTC date; REPLAY_TODAY=YYYY-MM-DD replaces it, for
tests, and the run says so on standard error.

Exit: 0 the record holds, 1 refused (one line per reason, `file: RULE message`, on standard
error), 2 usage. Rules: tools/replay.md.
"""
import argparse
import datetime
import os
import sys

try:
    import yaml
except ImportError:
    print("replay.py: PyYAML is required (pip install pyyaml)", file=sys.stderr)
    sys.exit(2)

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from stagegate import is_placeholder, is_text, parse_decisions, register_lookup  # noqa: E402

RECORD = os.path.join("replay", "retention.yml")
REGISTER = "decisions.md"
# The fields of the retention record (FR1), each required. withdrawn_ref is filled with null
# until a later decision withdraws the leave.
TEXT_FIELDS = ("decision_ref", "store", "environment", "model_provider", "responsible")
FIELDS = TEXT_FIELDS + ("data_categories", "delete_by", "withdrawn_ref")
TODAY_ENV = "REPLAY_TODAY"
# The reasons a retention check refuses (tools/replay.md, "Rules"). RT09 and RT10 are the ones
# that end processing while stopping and deletion stay possible (FR3).
RULES = {
    "RT01": "no retention record",
    "RT02": "the record is not a YAML mapping",
    "RT03": "a field is missing or empty",
    "RT04": "a field is malformed",
    "RT05": "a field the record does not have",
    "RT06": "the decision register cannot be read",
    "RT07": "decision_ref is not in the register",
    "RT08": "decision_ref is in the register more than once",
    "RT09": "past delete_by",
    "RT10": "the leave is withdrawn",
    "RT11": "the store is not an absolute path outside the engagement repository",
    "RT12": "the store differs from the one recorded",
}
PROCESSING_ONLY = ("RT09", "RT10")


class Loader(yaml.SafeLoader):
    """SafeLoader, except that a scalar shaped like a timestamp but not a real one (2027-13-01)
    stays text, so it is reported as a malformed field rather than as an unreadable file."""


def _timestamp(loader, node):
    try:
        return yaml.SafeLoader.construct_yaml_timestamp(loader, node)
    except ValueError:
        return loader.construct_scalar(node)


Loader.add_constructor("tag:yaml.org,2002:timestamp", _timestamp)


class Refusal:
    def __init__(self, where, rule, message, field=None):
        self.where, self.rule, self.message, self.field = where, rule, message, field

    def __str__(self):
        return f"{self.where}: {self.rule} {self.message}"


def today_utc():
    """The UTC date, or REPLAY_TODAY when set (YYYY-MM-DD; anything else is a usage error)."""
    v = os.environ.get(TODAY_ENV)
    if v is None or v == "":
        return datetime.datetime.now(datetime.timezone.utc).date()
    try:
        d = datetime.date.fromisoformat(v)
    except ValueError:
        print(f"replay.py: {TODAY_ENV}={v!r} is not a date, YYYY-MM-DD", file=sys.stderr)
        sys.exit(2)
    print(f"replay.py: note: today is {d} from {TODAY_ENV}, not the clock", file=sys.stderr)
    return d


def as_day(v):
    """delete_by as a date: a YAML date, or text that is exactly YYYY-MM-DD. A time is not a date."""
    if isinstance(v, datetime.datetime):
        return None
    if isinstance(v, datetime.date):
        return v
    if isinstance(v, str) and len(v) == 10:
        try:
            return datetime.date.fromisoformat(v)
        except ValueError:
            return None
    return None


def inside(path, root):
    path, root = os.path.realpath(path), os.path.realpath(root)
    return path == root or path.startswith(root.rstrip(os.sep) + os.sep)


def load_record(repo):
    """(the record as a mapping or None, refusals). The record is read, not checked."""
    where = os.path.join(repo, RECORD)
    try:
        with open(where, encoding="utf-8") as f:
            text = f.read()
    except FileNotFoundError:
        return None, [Refusal(where, "RT01", "no retention record: write replay/retention.yml with the fields of "
                                             "the leave's decision before any replay (tools/replay.md)")]
    except (OSError, UnicodeError) as e:
        return None, [Refusal(where, "RT01", f"the retention record cannot be read: {e}")]
    try:
        doc = yaml.load(text, Loader=Loader)
    except yaml.YAMLError as e:
        return None, [Refusal(where, "RT02", f"not YAML: {str(e).splitlines()[0]}")]
    if not isinstance(doc, dict):
        return None, [Refusal(where, "RT02", "the record is a mapping of the fields " + ", ".join(FIELDS))]
    return doc, []


def field_refusals(doc, where):
    """RT03 to RT05: every field present and filled, each of its kind, no other field."""
    out = []
    for k in FIELDS:
        if k not in doc:
            out.append(Refusal(where, "RT03", f"{k} is missing", k))
    for k in TEXT_FIELDS:
        if k not in doc:
            continue
        v = doc[k]
        if v is None or (isinstance(v, str) and not v.strip()):
            out.append(Refusal(where, "RT03", f"{k} is empty", k))
        elif not is_text(v):
            out.append(Refusal(where, "RT04", f"{k} is text, not {type(v).__name__}", k))
        elif is_placeholder(v):
            out.append(Refusal(where, "RT04", f"{k} is still a template placeholder: {v}", k))
    if "data_categories" in doc:
        v = doc["data_categories"]
        if v is None or v == [] or v == "":
            out.append(Refusal(where, "RT03", "data_categories is empty", "data_categories"))
        elif not isinstance(v, list) or not all(is_text(c) and not is_placeholder(c) for c in v):
            out.append(Refusal(where, "RT04", "data_categories is a list of the categories the leave names, "
                                              "each text", "data_categories"))
    if "delete_by" in doc:
        v = doc["delete_by"]
        if v is None or v == "":
            out.append(Refusal(where, "RT03", "delete_by is empty", "delete_by"))
        elif as_day(v) is None:
            out.append(Refusal(where, "RT04", f"delete_by is a date, YYYY-MM-DD (inclusive, UTC), not {v!r}", "delete_by"))
    if "withdrawn_ref" in doc:
        v = doc["withdrawn_ref"]
        if v is not None and not (is_text(v) and not is_placeholder(v)):
            out.append(Refusal(where, "RT04", f"withdrawn_ref is null, or the id of the decision that withdraws "
                                              f"the leave; not {v!r}", "withdrawn_ref"))
    for k in doc:
        if k not in FIELDS:
            out.append(Refusal(where, "RT05", f"{k}: not a field of the retention record ({', '.join(FIELDS)})"))
    return out


def check_retention(repo, decisions=None, store=None, today=None, processing=True):
    """The retention check (architecture, "Retention and storage"): (record, refusals).

    repo is the engagement repository; decisions the register (repo/decisions.md when None);
    store the path the calling command will use, compared with the recorded one when given;
    today the UTC date (today_utc() when None). processing=False leaves out RT09 and RT10, for
    the commands that must stay possible after expiry or withdrawal (stop, purge-check). An
    empty list of refusals means the record holds."""
    doc, out = load_record(repo)
    if doc is None:
        return None, out
    where = os.path.join(repo, RECORD)
    out = field_refusals(doc, where)
    bad = {r.field for r in out}

    ref = doc.get("decision_ref")
    if "decision_ref" not in bad and is_text(ref):
        reg_path = decisions or os.path.join(repo, REGISTER)
        try:
            with open(reg_path, encoding="utf-8") as f:
                register = parse_decisions(f.read())
        except (OSError, UnicodeError) as e:
            register = None
            out.append(Refusal(where, "RT06", f"decision_ref {ref.strip()} cannot be resolved: cannot read the "
                                              f"register {reg_path}: {e}"))
        else:
            if register is None:
                out.append(Refusal(where, "RT06", f"decision_ref {ref.strip()} cannot be resolved: {reg_path} has "
                                                  "no table with ID and Decided by"))
        if register is not None:
            state = register_lookup(ref, register)
            if state == "absent":
                out.append(Refusal(where, "RT07", f"decision_ref {ref.strip()} is not in the decision register "
                                                  f"{reg_path}: the leave is recorded as a decision first"))
            elif state == "duplicate":
                out.append(Refusal(where, "RT08", f"decision_ref {ref.strip()} is in the decision register "
                                                  f"{reg_path} more than once: a reference names one decision"))

    if processing:
        day = as_day(doc.get("delete_by"))
        if day is not None:
            now = today or today_utc()
            if now > day:
                out.append(Refusal(where, "RT09", f"today ({now}, UTC) is after delete_by ({day}, the last day): "
                                                  "processing refuses; stop and deletion stay possible"))
        w = doc.get("withdrawn_ref")
        if "withdrawn_ref" not in bad and w is not None:
            out.append(Refusal(where, "RT10", f"the leave is withdrawn by {w.strip()}: processing refuses; stop and "
                                              "deletion stay possible"))

    s = doc.get("store")
    if "store" not in bad and is_text(s):
        if not os.path.isabs(s.strip()):
            out.append(Refusal(where, "RT11", f"store is an absolute path, as the leave names it: {s}"))
        elif inside(s.strip(), repo):
            out.append(Refusal(where, "RT11", f"store {s} is inside the engagement repository: client data stays "
                                              "out of its git history"))
        if store is not None and os.path.normpath(os.path.abspath(store)) != os.path.normpath(s.strip()):
            out.append(Refusal(where, "RT12", f"the store used ({store}) is not the one recorded ({s})"))
    return doc, out


def require_retention(repo, decisions=None, store=None):
    """Run first by every subcommand that processes client data: the record when it holds;
    otherwise each refusal on standard error and exit 1. There is no override."""
    doc, refusals = check_retention(repo, decisions, store)
    if refusals:
        for r in refusals:
            print(r, file=sys.stderr)
        sys.exit(1)
    return doc


def cmd_retention(a):
    doc = require_retention(a.repo, a.decisions, a.store)
    day = as_day(doc["delete_by"])
    print(f"retention ok: {doc['decision_ref'].strip()}, store {doc['store'].strip()}, delete by {day} "
          f"(inclusive, UTC)")
    return 0


def main():
    ap = argparse.ArgumentParser(description="Replay a confirmed stage 4 under a retention record.")
    sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("retention", help="does replay/retention.yml hold?")
    r.add_argument("--repo", default=".", metavar="DIR", help="the engagement repository (default: .)")
    r.add_argument("--decisions", metavar="FILE", help="the decision register (default: DIR/decisions.md)")
    r.add_argument("--store", metavar="PATH", help="the store a command will use: must be the recorded one")
    a = ap.parse_args()
    if not os.path.isdir(a.repo):
        print(f"replay.py: {a.repo} is not a folder", file=sys.stderr)
        return 2
    return cmd_retention(a)


if __name__ == "__main__":
    sys.exit(main())
