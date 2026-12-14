#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Replay a confirmed stage 4 under a retention record (planning/replay).

    tools/replay.py retention [--repo DIR] [--decisions FILE] [--store PATH]
        check replay/retention.yml in the engagement repository that holds DIR (default: the
        current folder; its root is git's top level): every field filled, each once,
        decision_ref exactly one decision of the register (ROOT/decisions.md unless
        --decisions), delete_by not past, withdrawn_ref null, the store an absolute path that
        does not overlap the repository and, with --store, the path a command uses

Every subcommand that processes client data calls require_retention() first; a refusal stops it
and there is no override. "Today" is always the UTC date of the clock: only a caller in Python
(the tests) can pass another one, never the command line or the environment.

Exit: 0 the record holds, 1 refused (one line per reason, `file: RULE message`, on standard
error), 2 usage. Rules: tools/replay.md.
"""
import argparse
import datetime
import os
import re
import subprocess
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
DAY = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}")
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
    "RT11": "the store is not an absolute path apart from the engagement repository",
    "RT12": "the store differs from the one recorded",
    "RT13": "a key is given twice, or merged in",
    "RT14": "the engagement repository's root cannot be found",
}
PROCESSING_ONLY = ("RT09", "RT10")


class DuplicateKey(yaml.YAMLError):
    pass


class Loader(yaml.SafeLoader):
    """SafeLoader that refuses a key given twice in one mapping, and a merge key (<<), which
    could supply a field from elsewhere: a later value would otherwise replace an earlier one
    without a word (withdrawn_ref: D-15, then withdrawn_ref: null). A scalar tagged or shaped
    as a timestamp that is not a real one stays text, so it is a malformed field (RT04)."""

    def construct_mapping(self, node, deep=False):
        if isinstance(node, yaml.MappingNode):
            seen = set()
            for key_node, _ in node.value:
                if key_node.tag == "tag:yaml.org,2002:merge":
                    raise DuplicateKey(f"a merge key (<<) at line {key_node.start_mark.line + 1}: write each "
                                       "field once, in the record itself")
                key = self.construct_object(key_node, deep=True)
                try:
                    if key in seen:
                        raise DuplicateKey(f"{key} is given twice (line {key_node.start_mark.line + 1}): each "
                                           "field once")
                    seen.add(key)
                except TypeError:  # an unhashable key: the constructor refuses it
                    pass
        return super().construct_mapping(node, deep=deep)


def _timestamp(loader, node):
    try:
        return yaml.SafeLoader.construct_yaml_timestamp(loader, node)
    except (ValueError, TypeError, AttributeError, OverflowError):
        return loader.construct_scalar(node)


Loader.add_constructor("tag:yaml.org,2002:timestamp", _timestamp)


class Refusal:
    def __init__(self, where, rule, message, field=None):
        self.where, self.rule, self.message, self.field = where, rule, message, field

    def __str__(self):
        return f"{self.where}: {self.rule} {self.message}"


class Retention:
    """A record that holds: the fields as written, the engagement repository's root and the
    store as one canonical path (symbolic links and .. resolved once). Every later use of the
    store takes this path, never the text of the record."""

    def __init__(self, record, root, store):
        self.record, self.root, self.store = record, root, store


def today_utc():
    return datetime.datetime.now(datetime.timezone.utc).date()


def as_day(v):
    """delete_by as a date: a YAML date, or text that is exactly YYYY-MM-DD and a real date. A
    time is not a date; nor is any other ISO form (2027-W35-1, 20270831)."""
    if isinstance(v, datetime.datetime):
        return None
    if isinstance(v, datetime.date):
        return v
    if isinstance(v, str) and DAY.fullmatch(v):
        try:
            return datetime.date(int(v[:4]), int(v[5:7]), int(v[8:]))
        except ValueError:
            return None
    return None


def overlap(a, b):
    """True when one canonical path is the other or lies inside it."""
    def under(x, y):
        return x == y or x.startswith(y.rstrip(os.sep) + os.sep)
    return under(a, b) or under(b, a)


def repo_root(path):
    """The canonical top level of the git repository that holds path, or None."""
    try:
        r = subprocess.run(["git", "-C", path, "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    except OSError:
        return None
    top = r.stdout.strip()
    return os.path.realpath(top) if r.returncode == 0 and top else None


def load_record(where):
    """(the record as a mapping or None, refusals). The record is read, not checked."""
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
    except DuplicateKey as e:
        return None, [Refusal(where, "RT13", str(e))]
    except (yaml.YAMLError, ValueError, TypeError, AttributeError, OverflowError) as e:
        return None, [Refusal(where, "RT02", f"not YAML: {(str(e).splitlines() or [type(e).__name__])[0]}")]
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
            out.append(Refusal(where, "RT04", f"delete_by is a date, YYYY-MM-DD (inclusive, UTC), not {v!r}",
                               "delete_by"))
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
    """The retention check (architecture, "Retention and storage"): (Retention or None, refusals).

    repo is a folder of the engagement repository; its git top level is the root the record
    (ROOT/replay/retention.yml) and the register (ROOT/decisions.md unless decisions) are read
    from. store is the path the calling command will use, compared with the recorded one after
    both are resolved. today is the UTC date of the clock unless a Python caller (a test) gives
    one; the command line cannot. processing=False leaves out RT09 and RT10, for the commands
    that must stay possible after expiry or withdrawal (stop, purge-check). The Retention is
    returned only when there is no refusal."""
    root = repo_root(repo)
    if root is None:
        return None, [Refusal(repo, "RT14", "not inside a git repository: the engagement repository's root "
                                            "(git rev-parse --show-toplevel) is where the record is read and "
                                            "what the store must stay apart from")]
    where = os.path.join(root, RECORD)
    doc, out = load_record(where)
    if doc is None:
        return None, out
    out = field_refusals(doc, where)
    bad = {r.field for r in out}

    ref = doc.get("decision_ref")
    if "decision_ref" not in bad and is_text(ref):
        reg_path = decisions or os.path.join(root, REGISTER)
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

    canonical = None
    s = doc.get("store")
    if "store" not in bad and is_text(s) and not path_ok(s.strip()):
        out.append(Refusal(where, "RT04", "store is not a usable filesystem path (it holds a NUL character)", "store"))
        bad.add("store")
    if "store" not in bad and is_text(s):
        if not os.path.isabs(s.strip()):
            out.append(Refusal(where, "RT11", f"store is an absolute path, as the leave names it: {s}"))
        else:
            canonical = os.path.realpath(s.strip())
            if overlap(canonical, root):
                out.append(Refusal(where, "RT11", f"store {s} (resolved: {canonical}) and the engagement repository "
                                                  f"{root} overlap: client data stays out of its git history"))
            if store is not None:
                used = os.path.realpath(store) if path_ok(store) else None
                if used is None:
                    out.append(Refusal(where, "RT12", "the store used is not a usable filesystem path "
                                                      "(it holds a NUL character)"))
                elif used != canonical:
                    out.append(Refusal(where, "RT12", f"the store used ({store}, resolved: {used}) is not the one "
                                                      f"recorded ({s}, resolved: {canonical})"))
    if out:
        return None, out
    return Retention(doc, root, canonical), []


def path_ok(p):
    """A path the filesystem can take: realpath() raises on a NUL character."""
    return "\0" not in p


def require_retention(repo, decisions=None, store=None, today=None):
    """Run first by every subcommand that processes client data: the Retention (record, root,
    canonical store) when the record holds; otherwise each refusal on standard error and exit 1.
    There is no override; today is for a Python caller (a test) only."""
    held, refusals = check_retention(repo, decisions, store, today)
    if refusals:
        for r in refusals:
            print(r, file=sys.stderr)
        sys.exit(1)
    return held


def cmd_retention(a, today=None):
    held = require_retention(a.repo, a.decisions, a.store, today)
    print(f"retention ok: {held.record['decision_ref'].strip()}, store {held.store}, delete by "
          f"{as_day(held.record['delete_by'])} (inclusive, UTC)")
    return 0


def main(argv=None, today=None):
    """The command line. today is not an option: only a Python caller (the tests) passes it."""
    ap = argparse.ArgumentParser(prog="replay.py", description="Replay a confirmed stage 4 under a retention record.")
    sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("retention", help="does replay/retention.yml hold?")
    r.add_argument("--repo", default=".", metavar="DIR", help="a folder of the engagement repository (default: .)")
    r.add_argument("--decisions", metavar="FILE", help="the decision register (default: ROOT/decisions.md)")
    r.add_argument("--store", metavar="PATH", help="the store a command will use: must be the recorded one")
    a = ap.parse_args(argv)
    if not os.path.isdir(a.repo):
        print(f"replay.py: {a.repo} is not a folder", file=sys.stderr)
        return 2
    return cmd_retention(a, today)


if __name__ == "__main__":
    sys.exit(main())
