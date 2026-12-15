#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Replay a confirmed stage 4 under a retention record (planning/replay).

    tools/replay.py retention [--repo DIR] [--decisions FILE] [--store PATH]
        check replay/retention.yml in the engagement repository that holds DIR (default: the
        current folder; its root is git's top level): every field filled, each once,
        decision_ref exactly one decision of the register (ROOT/decisions.md unless
        --decisions), delete_by not past, withdrawn_ref null, the store an absolute path that
        does not overlap the repository and, with --store, the path a command uses

    tools/replay.py snapshot --input-commit A --reference-commit B --reason-input TEXT
                             --reason-reference TEXT [--repo DIR] [--decisions FILE] [--state PATH]
        after the retention check, check the two boundaries of a replay of stage 4 (FR4): A on
        B's first-parent history; at A stages 1 to 3 confirmed and 4 not; at B stage 4
        confirmed, and at no commit of the first-parent path between them; no merge on that path
        whose side branch changes stage 4's record. This version checks only: it writes nothing

Every subcommand that processes client data calls require_retention() first; a refusal stops it
and there is no override. "Today" is always the UTC date of the clock: only a caller in Python
(the tests) can pass another one, never the command line or the environment.

Exit: 0 the record or the boundaries hold, 1 refused (one line per reason, `file: RULE message`, on standard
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
from stagegate import STAGES, Report, confirmation_gaps, is_placeholder, is_text, parse_decisions  # noqa: E402
from stagegate import read_state, register_lookup, stages_by_number  # noqa: E402

RECORD = os.path.join("replay", "retention.yml")
REGISTER = "decisions.md"
# The fields of the retention record (FR1), each required. withdrawn_ref is filled with null
# until a later decision withdraws the leave.
TEXT_FIELDS = ("decision_ref", "store", "environment", "model_provider", "responsible")
FIELDS = TEXT_FIELDS + ("data_categories", "delete_by", "withdrawn_ref")
# The fields a record written before D13 (story 1.1's form) does not have; each is optional.
# assessments, absent, reads as observability only; cross_type_context, absent, as false.
TYPE_FIELDS = ("assessments", "cross_type_context")
TYPES = ("observability", "sre")
DEFAULT_TYPE = "observability"  # the type of a record without assessments, and of a command without --assessment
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
    "RT15": "the leave does not cover the command's assessment type",
}
PROCESSING_ONLY = ("RT09", "RT10")

# The state file of the engagement, from the repository root, as tools/agent/init-engagement.sh
# lays it out by default; --state names another. Git paths, so always with /.
STATE = "assessment/engagement-state.yml"
REPLAYED = 4  # the stage a replay drafts again (D1)
# The reasons the boundary check refuses (tools/replay.md, "Boundaries").
BOUNDARY_RULES = {
    "RB01": "a reason is missing or empty",
    "RB02": "a commit cannot be resolved",
    "RB03": "the commits are unrelated",
    "RB04": "the reference is not after the input",
    "RB05": "the input is not on the reference's first-parent history",
    "RB06": "the state file cannot be read at a commit",
    "RB07": "at the input, a stage 1 to 3 is not confirmed",
    "RB08": "at the input, stage 4 is confirmed",
    "RB09": "at the reference, stage 4 is not confirmed",
    "RB10": "stage 4 is confirmed earlier on the path between the commits",
    "RB11": "a merge on the path brings a side branch that changes stage 4's record",
    "RB12": "the history cannot be read whole",
    "RB13": "a merge on the path brings an unrelated history that holds a state file",
    "RB14": "a merge on the path brings a side commit where stage 4 is already confirmed",
}


class DuplicateKey(yaml.YAMLError):
    pass


class Loader(yaml.SafeLoader):
    """SafeLoader that refuses a key given twice in one mapping, and a merge key (<<), which
    could supply a field from elsewhere: a later value would otherwise replace an earlier one
    without a word (withdrawn_ref: D-15, then withdrawn_ref: null). A scalar tagged or shaped
    as a timestamp that is not a real one, tagged !!bool and not a boolean word, or tagged !!null
    and not a null, becomes a Malformed value: never text, a boolean or null, so it never
    passes a check. A field holding one refuses (RT04), a key that is one is not a field (RT05).
    Booleans are YAML 1.1's: yes, no, on and off read as true and false, as PyYAML reads them."""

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


class Malformed:
    """A scalar its tag cannot hold (!!bool maybe, !!timestamp D-14, !!null D-15, 2027-13-01).
    It is no str, bool, None or date, and equals only itself, so no check reads it as a valid
    value: repairing a YAML construction failure never turns it into a permission. Hashable, so
    it may stand as a key, which is then no field of the record (RT05)."""

    def __init__(self, tag, text):
        self.tag, self.text = tag, text

    def __repr__(self):
        return f"!!{self.tag} {self.text!r} (not a {self.tag})"


def _timestamp(loader, node):
    try:
        return yaml.SafeLoader.construct_yaml_timestamp(loader, node)
    except (ValueError, TypeError, AttributeError, OverflowError):
        return Malformed("timestamp", loader.construct_scalar(node))


def _bool(loader, node):
    try:
        return yaml.SafeLoader.construct_yaml_bool(loader, node)
    except (KeyError, ValueError, TypeError, AttributeError):
        return Malformed("bool", loader.construct_scalar(node))


def _null(loader, node):
    """PyYAML reads any scalar tagged !!null as null (!!null D-15 would clear withdrawn_ref)."""
    text = loader.construct_scalar(node)
    return None if text in ("", "~", "null", "Null", "NULL") else Malformed("null", text)


def holds_malformed(v):
    """True when v is, or a list or mapping in it holds, a Malformed value. Iterative, and each
    container is visited once: a YAML alias may make a structure contain itself (&a [*a]), and
    such a field is then refused by its own check (RT04), never by a RecursionError."""
    seen, todo = set(), [v]
    while todo:
        x = todo.pop()
        if isinstance(x, Malformed):
            return True
        if isinstance(x, (list, dict)):
            if id(x) in seen:
                continue
            seen.add(id(x))
            todo.extend(x if isinstance(x, list) else [y for kv in x.items() for y in kv])
    return False


Loader.add_constructor("tag:yaml.org,2002:timestamp", _timestamp)
Loader.add_constructor("tag:yaml.org,2002:bool", _bool)
Loader.add_constructor("tag:yaml.org,2002:null", _null)


class Refusal:
    def __init__(self, where, rule, message, field=None):
        self.where, self.rule, self.message, self.field = where, rule, message, field

    def __str__(self):
        return f"{self.where}: {self.rule} {self.message}"


class Retention:
    """A record that holds: the fields as written, the engagement repository's root and the
    store as one canonical path (symbolic links and .. resolved once). Every later use of the
    store takes this path, never the text of the record. assessments is the list of types the
    leave covers ([observability] for a record without the field); shared_context is True when
    the leave covers the other type's shared findings and state metadata in a combined
    engagement: both types listed, or cross_type_context true (the snapshot's RS17 reads it)."""

    def __init__(self, record, root, store):
        self.record, self.root, self.store = record, root, store
        self.assessments = covered_types(record)
        self.shared_context = set(TYPES) <= set(self.assessments) or record.get("cross_type_context") is True


def covered_types(doc):
    """The assessment types a well-formed record covers: its assessments, or observability alone
    when the field is absent (a record written before D13)."""
    return list(doc["assessments"]) if "assessments" in doc else [DEFAULT_TYPE]


def type_refusal(doc, assessment, where):
    """RT15 for a type-specific processing command: the Refusal when the leave does not cover
    assessment (observability or sre), else None. doc is a record whose assessments is
    well-formed. check_retention() calls it with the command's type; stop and purge-check never
    do, so they stay available for both types whatever the list says."""
    covered = covered_types(doc)
    if assessment in covered:
        return None
    how = ("the record has no assessments, which reads as observability only" if "assessments" not in doc
           else f"assessments lists {', '.join(covered)}")
    return Refusal(where, "RT15", f"the leave does not cover {assessment}: {how}; {assessment} processing "
                                  "refuses until the leave covers it and the record lists it", "assessments")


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
    """RT03 to RT05: every field present and filled, each of its kind, no other field. A field
    that holds a Malformed value refuses with RT04 and no other check reads it."""
    out = []
    for k in FIELDS:
        if k not in doc:
            out.append(Refusal(where, "RT03", f"{k} is missing", k))
    malformed = {k for k in FIELDS + TYPE_FIELDS if k in doc and holds_malformed(doc[k])}
    for k in FIELDS + TYPE_FIELDS:
        if k in malformed:
            out.append(Refusal(where, "RT04", f"{k} holds a value its YAML tag cannot hold: {doc[k]!r}", k))
    doc = {k: v for k, v in doc.items() if k not in malformed}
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
    if "assessments" in doc:
        v = doc["assessments"]
        if not isinstance(v, list) or not v:
            out.append(Refusal(where, "RT04", f"assessments is a non-empty list of the types the leave covers "
                                              f"({' and/or '.join(TYPES)}), each once; not {v!r}", "assessments"))
        else:
            unknown = [t for t in v if not (isinstance(t, str) and t in TYPES)]
            twice = sorted({t for t in v if isinstance(t, str) and t in TYPES and v.count(t) > 1})
            if unknown:
                out.append(Refusal(where, "RT04", f"assessments names an unknown type {unknown[0]!r}: the types "
                                                  f"are {', '.join(TYPES)}", "assessments"))
            if twice:
                out.append(Refusal(where, "RT04", f"assessments lists {', '.join(twice)} twice: each type once",
                                   "assessments"))
    if "cross_type_context" in doc and not isinstance(doc["cross_type_context"], bool):
        out.append(Refusal(where, "RT04", f"cross_type_context is true or false (absent: false); not "
                                          f"{doc['cross_type_context']!r}", "cross_type_context"))
    for k in doc:
        if k not in FIELDS + TYPE_FIELDS:
            out.append(Refusal(where, "RT05", f"{k}: not a field of the retention record "
                                              f"({', '.join(FIELDS + TYPE_FIELDS)})"))
    return out


def check_retention(repo, decisions=None, store=None, today=None, processing=True, assessment=None):
    """The retention check (architecture, "Retention and storage"): (Retention or None, refusals).

    repo is a folder of the engagement repository; its git top level is the root the record
    (ROOT/replay/retention.yml) and the register (ROOT/decisions.md unless decisions) are read
    from. store is the path the calling command will use, compared with the recorded one after
    both are resolved. today is the UTC date of the clock unless a Python caller (a test) gives
    one; the command line cannot. processing=False leaves out RT09 and RT10, for the commands
    that must stay possible after expiry or withdrawal (stop, purge-check). assessment is the
    type a type-specific processing command works on (observability or sre): a leave that does
    not cover it refuses (RT15); None, the default here, checks no type (the retention command),
    and processing=False never does, so stop and purge-check stay available for both types. A
    processing command calls require_retention(), which checks observability unless told
    otherwise; one that calls this function instead must pass its type explicitly. The Retention is
    returned only when there is no refusal."""
    if assessment is not None and assessment not in TYPES:
        raise ValueError(f"assessment is one of {', '.join(TYPES)}, not {assessment!r}")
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
        if assessment is not None and "assessments" not in bad:
            r = type_refusal(doc, assessment, where)
            if r is not None:
                out.append(r)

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


def require_retention(repo, decisions=None, store=None, today=None, assessment=DEFAULT_TYPE):
    """Run first by every subcommand that processes client data: the Retention (record, root,
    canonical store) when the record holds; otherwise each refusal on standard error and exit 1.
    assessment is the command's type, observability unless the command names another (its
    --assessment, story 2.5), and the leave must cover it (RT15); None checks no type. Every
    processing command, present or future, uses this function, passing its type when it takes
    --assessment, or calls check_retention() with its type explicitly: that one checks no type
    by default. There is no override; today is for a Python caller (a test) only."""
    held, refusals = check_retention(repo, decisions, store, today, assessment=assessment)
    if refusals:
        for r in refusals:
            print(r, file=sys.stderr)
        sys.exit(1)
    return held


def cmd_retention(a, today=None):
    held = require_retention(a.repo, a.decisions, a.store, today, assessment=None)
    print(f"retention ok: {held.record['decision_ref'].strip()}, store {held.store}, delete by "
          f"{as_day(held.record['delete_by'])} (inclusive, UTC), covers {', '.join(held.assessments)}"
          f"{', shared context' if held.shared_context else ''}")
    return 0


class Boundaries:
    """Boundaries that hold (FR4): what the snapshot (story 2.2) is written from. root is the
    engagement repository's root, state the state file's path from it; input and reference are
    full commit ids; path is the reference's first-parent history after the input, oldest
    first, ending with the reference; merges are the merge commits on it whose side branches
    were read; checks lists (rule, what held) in the order checked; reasons are the person's,
    recorded beside the checks, never instead of them."""

    def __init__(self, root, state, input, reference, reason_input, reason_reference, path, merges, checks):
        self.root, self.state = root, state
        self.input, self.reference = input, reference
        self.reason_input, self.reason_reference = reason_input, reason_reference
        self.path, self.merges, self.checks = path, merges, checks


class HistoryError(Exception):
    """git could not read the history the checks need: never taken for an empty history."""


# Reading a historical state file can fail in construction as well as in parsing (a date such as
# 2027-13-01 raises ValueError in PyYAML): each is a state that cannot be read (RB06).
STATE_ERRORS = (yaml.YAMLError, ValueError, TypeError, AttributeError, OverflowError, RecursionError)


class Git:
    """Read-only git in the engagement repository, with the state file at each commit read once.
    Replace refs are ignored (GIT_NO_REPLACE_OBJECTS): the commits are read as they are stored.
    A git command that fails raises HistoryError."""

    def __init__(self, root, state):
        self.root, self.state, self._stages, self._subjects = root, state, {}, {}

    def run(self, *args):
        env = dict(os.environ, GIT_NO_REPLACE_OBJECTS="1")
        r = subprocess.run(["git", "-C", self.root, *args], capture_output=True, env=env)
        return r.returncode, r.stdout.decode("utf-8", "replace"), r.stderr.decode("utf-8", "replace")

    def read(self, *args):
        code, out, err = self.run(*args)
        if code != 0:
            first = (err.strip().splitlines() or [f"exit {code}"])[0]
            raise HistoryError(f"git {args[0]} failed: {first}")
        return out

    def incomplete(self):
        """Why the history cannot be read whole (a shallow clone, grafts), or None."""
        if self.read("rev-parse", "--is-shallow-repository").strip() == "true":
            return "the repository is a shallow clone: commits before its boundary, and their states, are not there"
        grafts = self.read("rev-parse", "--git-path", "info/grafts").strip()
        if os.path.exists(grafts if os.path.isabs(grafts) else os.path.join(self.root, grafts)):
            return "the repository has info/grafts, which replace commits' parents"
        return None

    def resolve(self, rev):
        """The full id of the commit rev names, or None. A rev starting with - is never passed
        to git, which would read it as an option."""
        if not is_text(rev) or rev.startswith("-"):
            return None
        code, out, _ = self.run("rev-parse", "--verify", "--quiet", f"{rev}^{{commit}}")
        return out.strip() if code == 0 and out.strip() else None

    def first_parents(self, sha):
        return self.read("rev-list", "--first-parent", sha).split()

    def is_ancestor(self, a, b):
        code, _, err = self.run("merge-base", "--is-ancestor", a, b)
        if code not in (0, 1):
            raise HistoryError(f"git merge-base failed: {(err.strip().splitlines() or [f'exit {code}'])[0]}")
        return code == 0

    def parents(self, sha):
        return self.read("rev-list", "--parents", "-n", "1", sha).split()[1:]

    def side_commits(self, first, side):
        """The commits a merge brings from its parent side that its first parent does not have."""
        return self.read("rev-list", side, f"^{first}").split()

    def name(self, sha):
        """A commit as a person finds it: the short id and the subject."""
        if sha not in self._subjects:
            self._subjects[sha] = self.run("show", "-s", "--format=%h (%s)", sha)[1].strip() or sha[:12]
        return self._subjects[sha]

    def stages(self, sha):
        """(the stages of the state file at sha by number, or None; why not). The file is read
        with stagegate.py's reader (read_state, stages_by_number), never parsed apart. A commit
        whose object is missing raises HistoryError."""
        if sha not in self._stages:
            code, text, _ = self.run("show", f"{sha}:{self.state}")
            if code != 0:
                if self.run("cat-file", "-e", f"{sha}^{{commit}}")[0] != 0:
                    raise HistoryError(f"the commit {sha[:12]} is missing from the repository")
                self._stages[sha] = None, f"{self.state} is not in the commit"
            else:
                try:
                    doc = read_state(text)
                except STATE_ERRORS as e:
                    self._stages[sha] = None, f"{self.state} is not YAML: {(str(e).splitlines() or [type(e).__name__])[0]}"
                else:
                    rep = Report(self.state)
                    if not isinstance(doc, dict):
                        self._stages[sha] = None, f"{self.state} is not a mapping"
                    else:
                        by_n = stages_by_number(doc, rep)
                        if rep.errors:
                            self._stages[sha] = None, rep.errors[0].split(": ", 1)[1]
                        else:
                            self._stages[sha] = by_n, None
        return self._stages[sha]


def status(stage):
    return stage.get("status") if isinstance(stage, dict) else None


def record_changes(before, after):
    """The fields of a stage's record that differ between two states: the whole mapping, not
    only the status, so a confirmation of another run (another decision_ref, confirmed_on) is
    seen while the status stays confirmed."""
    return sorted(k for k in set(before) | set(after)
                  if k not in before or k not in after or before[k] != after[k])


def check_boundaries(repo, input_rev, reference_rev, reason_input, reason_reference, state=STATE):
    """The boundary checks of FR4: (Boundaries or None, refusals). repo is a folder of the
    engagement repository; the state file is read at each commit with git show, never from the
    working tree. Every reason found is reported; the path is walked only when the input is on
    the reference's first-parent history. A history git cannot read whole refuses (RB12): a
    failed read is never taken for an empty one. It writes nothing."""
    root = repo_root(repo)
    if root is None:
        return None, [Refusal(repo, "RT14", "not inside a git repository: the commits are read from the "
                                            "engagement repository")]
    out = []
    for flag, reason in (("--reason-input", reason_input), ("--reason-reference", reason_reference)):
        if not is_text(reason):
            out.append(Refusal("snapshot", "RB01", f"{flag} is missing or empty: say why this commit is the "
                                                    "boundary; the reason is recorded beside the checks"))
        elif is_placeholder(reason):
            out.append(Refusal("snapshot", "RB01", f"{flag} is still a template placeholder: {reason}"))
    g = Git(root, state)
    try:
        why = g.incomplete()
    except HistoryError as e:
        why = str(e)
    if why:
        out.append(Refusal("snapshot", "RB12", f"{why}: the path between the commits cannot be read whole"))
        return None, out
    a, b = g.resolve(input_rev), g.resolve(reference_rev)
    for flag, rev, sha in (("--input-commit", input_rev, a), ("--reference-commit", reference_rev, b)):
        if sha is None:
            out.append(Refusal("snapshot", "RB02", f"{flag} {rev!r} is not a commit of the engagement repository "
                                                    f"{root}"))
    if a is None or b is None:
        return None, out
    try:
        checks, path, merges = walk(g, a, b, out)
    except HistoryError as e:
        out.append(Refusal("snapshot", "RB12", f"the history cannot be read: {e}"))
    if out:
        return None, out
    return Boundaries(root, state, a, b, reason_input.strip(), reason_reference.strip(), path, merges, checks), []


def walk(g, a, b, out):
    """The checks between input a and reference b, refusals appended to out: (checks that held,
    the first-parent path, the merges on it). Raises HistoryError."""
    state = g.state
    checks = []
    at = lambda sha: f"{state}@{g.name(sha)}"

    # The input on the reference's first-parent history: ancestry alone is not enough.
    chain = g.first_parents(b)
    on_path = a != b and a in chain
    if a == b:
        out.append(Refusal("snapshot", "RB04", f"the input and the reference are the same commit, {g.name(a)}: "
                                                "the reference closes the run of stage 4 the input opens"))
    elif on_path:
        checks.append(("RB05", f"the input {g.name(a)} is on the first-parent history of the "
                               f"reference {g.name(b)}"))
    elif g.is_ancestor(a, b):
        out.append(Refusal("snapshot", "RB05", f"the input {g.name(a)} is an ancestor of the reference "
                                                f"{g.name(b)}, but not on its first-parent history: it is on a "
                                                "side branch merged in; name a commit of the main line"))
    elif g.is_ancestor(b, a):
        out.append(Refusal("snapshot", "RB04", f"the commits are reversed: the reference {g.name(b)} comes "
                                                f"before the input {g.name(a)}"))
    else:
        out.append(Refusal("snapshot", "RB03", f"the commits are unrelated: neither {g.name(a)} nor {g.name(b)} "
                                                "is an ancestor of the other"))

    # At the input: stages 1 to 3 confirmed, stage 4 not. Status only: whether stage 4's
    # drafting had begun is the snapshot's file-by-file check (story 2.2).
    stages, why = g.stages(a)
    if stages is None:
        out.append(Refusal(at(a), "RB06", f"the input's state cannot be read: {why}"))
    else:
        bad = False
        for n in range(1, REPLAYED):
            s = stages[n]
            if status(s) != "confirmed":
                out.append(Refusal(at(a), "RB07", f"at the input, stage {n} ({STAGES[n]}) is {status(s)}, not "
                                                   "confirmed: the input comes after stages 1 to 3 are confirmed"))
                bad = True
            elif confirmation_gaps(s):
                out.append(Refusal(at(a), "RB07", f"at the input, stage {n} ({STAGES[n]}) is marked confirmed, but "
                                                   f"its confirmation lacks {', '.join(confirmation_gaps(s))}"))
                bad = True
        if not bad:
            checks.append(("RB07", "at the input, stages 1 to 3 are confirmed"))
        if status(stages[REPLAYED]) == "confirmed":
            out.append(Refusal(at(a), "RB08", f"at the input, stage {REPLAYED} is already confirmed: the input "
                                               f"comes before stage {REPLAYED} began"))
        else:
            checks.append(("RB08", f"at the input, stage {REPLAYED} is {status(stages[REPLAYED])}, not confirmed"))

    # At the reference: stage 4 confirmed.
    stages, why = g.stages(b)
    if stages is None:
        out.append(Refusal(at(b), "RB06", f"the reference's state cannot be read: {why}"))
    else:
        s = stages[REPLAYED]
        if status(s) != "confirmed":
            out.append(Refusal(at(b), "RB09", f"at the reference, stage {REPLAYED} is {status(s)}, not confirmed: "
                                               "the reference is the commit that confirms it"))
        elif confirmation_gaps(s):
            out.append(Refusal(at(b), "RB09", f"at the reference, stage {REPLAYED} is marked confirmed, but its "
                                               f"confirmation lacks {', '.join(confirmation_gaps(s))}"))
        else:
            checks.append(("RB09", f"at the reference, stage {REPLAYED} is confirmed ({s.get('decision_ref')})"))

    # The path between them: no earlier confirmation, no merge that brings a change of stage 4.
    path, merges = [], []
    if not on_path:
        return checks, path, merges
    path = list(reversed(chain[:chain.index(a)]))
    earlier = ambiguous = unread = inherited = False
    held = set()  # side commits already read for an inherited confirmation
    for c in path:
        if c != b:
            stages, why = g.stages(c)
            if stages is None:
                out.append(Refusal(at(c), "RB06", f"on the path between the commits, the state cannot be read: "
                                                   f"{why}; an earlier confirmation could not be seen"))
                unread = True
            elif status(stages[REPLAYED]) == "confirmed":
                out.append(Refusal(at(c), "RB10", f"stage {REPLAYED} is confirmed at {g.name(c)}, before the "
                                                   f"reference {g.name(b)}: the reference is the first "
                                                   f"confirmation after the input, so both belong to one run"))
                earlier = True
        parents = g.parents(c)
        if len(parents) < 2:
            continue
        merges.append(c)
        for side in parents[1:]:
            sides = g.side_commits(parents[0], side)
            # No side commit, and no side parent even when the first parent has it, holds stage 4
            # confirmed: the reference's confirmation is its own, made on the first-parent line,
            # not one carried in from another run by a branch on which nothing changes.
            for sc in [side] + [x for x in sides if x != side]:
                if sc in held:
                    continue
                held.add(sc)
                now, why = g.stages(sc)
                if now is None:
                    if sc not in sides:  # a side commit is reported below
                        out.append(Refusal(at(sc), "RB06", f"the side parent {g.name(sc)} of the merge {g.name(c)} "
                                                            f"cannot be read: {why}"))
                        unread = True
                elif status(now[REPLAYED]) == "confirmed":
                    out.append(Refusal(at(sc), "RB14", f"the merge {g.name(c)} brings {g.name(sc)}, where stage "
                                                        f"{REPLAYED} is already confirmed "
                                                        f"({now[REPLAYED].get('decision_ref')}): the reference "
                                                        "confirms stage 4 itself, on the first-parent line, never "
                                                        "through a confirmation inherited from a side branch"))
                    inherited = True
            for sc in sides:
                now, why = g.stages(sc)
                if now is None:
                    out.append(Refusal(at(sc), "RB06", f"on a side branch merged at {g.name(c)}, the state "
                                                        f"cannot be read: {why}"))
                    unread = True
                    continue
                ps = g.parents(sc)
                if not ps:
                    out.append(Refusal(at(sc), "RB13", f"the merge {g.name(c)} brings an unrelated history: its root "
                                                        f"commit {g.name(sc)} already holds a state file, so where "
                                                        f"stage {REPLAYED}'s record on it came from cannot be "
                                                        "established"))
                    ambiguous = True
                for p in ps:
                    before, why = g.stages(p)
                    if before is None:
                        out.append(Refusal(at(p), "RB06", f"the state at {g.name(p)}, a parent of {g.name(sc)} on a "
                                                           f"side branch merged at {g.name(c)}, cannot be read: "
                                                           f"{why}; whether stage {REPLAYED} changes there cannot "
                                                           "be established"))
                        unread = True
                        continue
                    old, new = before[REPLAYED], now[REPLAYED]
                    diff = record_changes(old, new)
                    if not diff:
                        continue
                    if status(old) != status(new):
                        what = f"stage {REPLAYED} goes from {status(old)} to {status(new)} at {g.name(sc)}"
                    else:
                        what = (f"stage {REPLAYED}'s record changes at {g.name(sc)} ({', '.join(diff)}), its status "
                                f"staying {status(new)}")
                    out.append(Refusal("snapshot", "RB11", f"the merge {g.name(c)} brings a side branch on which "
                                                            f"{what}: which run the reference closes is ambiguous"))
                    ambiguous = True
    if not earlier and not unread:
        checks.append(("RB10", f"stage {REPLAYED} is not confirmed at any of the {len(path) - 1} commits between "
                               "them on the first-parent path"))
    if not ambiguous and not unread:
        checks.append(("RB11", f"no merge on the path brings a side branch that changes stage {REPLAYED}'s record "
                               f"({len(merges)} merge{'' if len(merges) == 1 else 's'} read)"))
    if not inherited and not unread:
        checks.append(("RB14", f"no merge on the path brings a side commit where stage {REPLAYED} is confirmed"))
    return checks, path, merges


def cmd_snapshot(a, today=None):
    require_retention(a.repo, a.decisions, None, today)
    held, refusals = check_boundaries(a.repo, a.input_commit, a.reference_commit, a.reason_input,
                                      a.reason_reference, a.state)
    if refusals:
        for r in refusals:
            print(r, file=sys.stderr)
        return 1
    g = Git(held.root, held.state)
    print(f"boundaries hold: input {g.name(held.input)}, reference {g.name(held.reference)}")
    print(f"  input {held.input}")
    print(f"    reason: {held.reason_input}")
    print(f"  reference {held.reference}")
    print(f"    reason: {held.reason_reference}")
    print(f"  state file: {held.state}")
    for rule, what in held.checks:
        print(f"  ok {rule}: {what}")
    print("  nothing written: the snapshot itself is not in this version")
    return 0


def main(argv=None, today=None):
    """The command line. today is not an option: only a Python caller (the tests) passes it."""
    ap = argparse.ArgumentParser(prog="replay.py", description="Replay a confirmed stage 4 under a retention record.")
    sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("retention", help="does replay/retention.yml hold?")
    r.add_argument("--repo", default=".", metavar="DIR", help="a folder of the engagement repository (default: .)")
    r.add_argument("--decisions", metavar="FILE", help="the decision register (default: ROOT/decisions.md)")
    r.add_argument("--store", metavar="PATH", help="the store a command will use: must be the recorded one")
    sn = sub.add_parser("snapshot", help="do the input and reference boundaries hold?")
    sn.add_argument("--repo", default=".", metavar="DIR", help="a folder of the engagement repository (default: .)")
    sn.add_argument("--decisions", metavar="FILE", help="the decision register (default: ROOT/decisions.md)")
    sn.add_argument("--input-commit", required=True, metavar="A",
                    help="the last commit before stage 4 began drafting")
    sn.add_argument("--reference-commit", required=True, metavar="B",
                    help="the commit that first confirms stage 4 after A")
    sn.add_argument("--reason-input", metavar="TEXT", help="why A is the input boundary (required)")
    sn.add_argument("--reason-reference", metavar="TEXT", help="why B is the reference boundary (required)")
    sn.add_argument("--state", default=STATE, metavar="PATH",
                    help=f"the state file, from the repository root (default: {STATE})")
    a = ap.parse_args(argv)
    if not os.path.isdir(a.repo):
        print(f"replay.py: {a.repo} is not a folder", file=sys.stderr)
        return 2
    if a.cmd == "snapshot":
        return cmd_snapshot(a, today)
    return cmd_retention(a, today)


if __name__ == "__main__":
    sys.exit(main())
