#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Replay a confirmed stage 4 under a retention record (planning/replay).

    tools/replay.py retention [--repo DIR] [--decisions FILE] [--store PATH]
        check replay/retention.yml in the engagement repository that holds DIR (default: the
        current folder; its root is git's top level): every field filled, each once,
        decision_ref exactly one decision of the register (ROOT/decisions.md unless
        --decisions), delete_by not past, withdrawn_ref null, the store an absolute path that
        does not overlap the repository and, with --store, the path a command uses

    tools/replay.py snapshot [--assessment observability|sre] --input-commit A --reference-commit B
                             --reason-input TEXT --reason-reference TEXT [--supplied IDS] [--repo DIR]
                             [--decisions FILE] [--state PATH] [--facts PATH]
        after the retention check, for the leave and the type, check the two boundaries of a
        replay of stage 4 of the type (FR4, D13) on its state file (the type's by default): A on
        B's first-parent history; at A stages 1 to 3 confirmed and 4 not; at B stage 4
        confirmed, and at no commit of the first-parent path between them; no merge on that path
        whose side branch changes stage 4's record. The state file must name the type at both
        commits and sit in the type's folder. Then read both trees with git (nothing is checked
        out), refuse a stage 4 output of the type at A (the late boundary), an unsafe path, a
        symbolic link or a submodule, and write once: the snapshot of A by artifact class to
        STORE/stage-4/snapshot (SRE: STORE/sre/stage-4/snapshot), the findings at B that are or
        may become the type's to .../reference, the stage 4 catalogue IDs at B to the adjacent
        reference-evidence.yml, and ROOT/replay/manifest.yml (SRE:
        ROOT/replay/sre/manifest.yml), version 3: paths, classes, SHA-256, commits, reasons, each
        finding's creation commit and provenance, the checks that held; no file content. In an
        engagement of one type --supplied F-001,F-002 (or none) names the findings a person wrote
        before stage 4, required when findings are at the input. In a combined one each finding's
        provenance comes from the history, an unattributed one at the input needs its row in
        STORE[/sre]/attribution-input.yml, and --supplied refuses. A store that already holds the
        type's snapshot, or a half-written one, refuses

    tools/replay.py verify [--assessment observability|sre] [--repo DIR] [--decisions FILE]
        after the retention check, for the leave and the type, check the type's snapshot in the
        store against its manifest (story 2.3, FR6), from the store alone: the publication
        complete (no marker, no temporary file, both halves), the manifest read whole with
        read_manifest(), shared context covered for a combined one, every stored path a real
        folder or regular file, never through a link; then every hash recomputed. A missing,
        changed or extra file refuses. No git history and no source path is read; nothing is
        written

    tools/replay.py eligibility|prepare|group|review-queue|review-report|report [--assessment observability|sre] [--repo DIR]
                                              [--decisions FILE]
        story 2.4, D10, FR7; each after the retention check for the type and verify_store().
        eligibility writes the type's eligibility sheet (STORE[/sre]/stage-4/eligibility.yml) from
        its reference in the store, and for a combined reference the reference attribution record
        (attribution.yml beside it), once. prepare, in this version its first check only, refuses
        until the record holds row by row (the input record's checks) and agrees with the other
        type's frozen records, and the sheet covers the type's reference population once, filled;
        its first run freezes both hashes in the manifest (frozen), and a later run refuses a
        change. group writes groups/RUN-ID.md for completed, collected runs. It refuses before the freeze or when
        either file changed since, or the frozen rows, the record and the sheet disagree.
        review-queue verifies completed collections and sheets for separate human review.
        report reads those decisions and writes the selected type’s stage-4/report.md.

    tools/replay.py prepare --arm baseline|candidate --kit-commit C --runner DIR [--kit DIR] ...
        story 3.1: under the engagement's lock, the type's run ledger (ROOT/replay/runs.yml, SRE:
        ROOT/replay/sre/runs.yml) read whole, one to one with the inventory, continuing HEAD and
        under the freeze; the kit read at C with git; the eligibility gate; then the run id
        ARM-N assigned, the workspace DIR/TYPE-RUN registered in the deletion inventory before it
        is made, made by handle (the snapshot's files verified, the working copies writable, the
        state with stage 4 in draft and a replay block, CLAUDE.md from the 3.3a renderer, the kit
        read-only, a local git repository with no remote), and the run appended to the ledger
        last. A failure removes what was made; the registration stays for purge-check

    tools/replay.py withdraw D-NN [--repo DIR] [--decisions FILE]
        story 1.2a: under the engagement's lock, D-NN exactly one decision of the register and
        not the leave's own, the record naming the leave, no other withdrawal of it; then the
        withdrawal recorded in the deletion inventory (ROOT/replay/inventory.yml), then
        withdrawn_ref in the record. A retry keeps the first entry and its date, once it is on
        disk; nothing is appended to an inventory that does not continue the copy at HEAD (RI11)

    tools/replay.py reauthorize D-NN [--repo DIR] [--decisions FILE]
        story 1.2a: under the engagement's lock, the data retained in the record's store passes
        from the record's leave to D-NN, one decision of the register, never from a withdrawn or
        purged leave; the transition recorded in the inventory first, then decision_ref in the
        record. A retry keeps the first entry and its date and checks again what may have
        changed since. Processing under D-NN still needs the retention check to hold

    tools/replay.py purge-check [--repo DIR] [--attest TEXT]... [--confirm --attested-by NAME]
        story 1.2a, with no retention check: list every store of the inventory and the record,
        both types' store folders in each, every registered workspace and the items a person
        attests; refuse while anything it can see is left; with --confirm, under the lock,
        record one dated confirmation, kept as it is on a retry; an attestation belongs to the
        confirmation it was recorded with

The retention check of every processing command also reads the deletion inventory: a withdrawal
or a purge of the leave recorded there refuses (RT16) whatever the record says; an inventory that
cannot be read, does not continue the copy committed at HEAD, or is missing while a manifest is
there refuses (RT17); retained data not bound to the record's leave through the recorded
transitions refuses (RT18). Every consumer of a snapshot (verify_store()) binds the manifest it
reads to the inventory too: its leave, its date and the store's device (RT18).
register_workspace() registers a workspace there before prepare --arm (story 3.1) makes it.

snapshot, eligibility and prepare, which publish, hold the engagement's lock (an exclusive flock
on the repository's top folder; engagement_lock()) from after the retention check until they
return, so that reading the manifests, checking and publishing are one step across both types.

Every subcommand that processes client data calls require_retention() first; a refusal stops it
and there is no override. "Today" is always the UTC date of the clock: only a caller in Python
(the tests) can pass another one, never the command line or the environment.

Exit: 0 the record holds, the snapshot is written or verified, the sheet written, frozen or
unchanged, 1 refused (one line per reason, `file: RULE message`, on standard
error), 2 usage. Rules: tools/replay.md.
"""
import argparse
import datetime
import errno
import hashlib
import os
import posixpath
import re
import stat
import subprocess
import sys
import time
import unicodedata

try:
    import yaml
except ImportError:
    print("replay.py: PyYAML is required (pip install pyyaml)", file=sys.stderr)
    sys.exit(2)
try:
    import fcntl
except ImportError:  # no flock on this system: every command that publishes refuses (fail closed)
    fcntl = None

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import recordcheck  # noqa: E402
from stagegate import STAGES, Report, canon, confirmation_gaps, is_placeholder, is_text, parse_decisions  # noqa: E402
from stagegate import gate, read_state, register_lookup, stages_by_number  # noqa: E402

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
    "RT16": "the deletion inventory records the leave withdrawn or its data purged",
    "RT17": "the deletion inventory cannot be read, is not whole, is missing while replay activity is known, or "
            "does not continue the copies git holds",
    "RT18": "retained data is not bound to the leave: no inventory entry for the store under it, or a manifest "
            "made under another",
}
PROCESSING_ONLY = ("RT09", "RT10", "RT16", "RT17", "RT18")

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


def load_record(root):
    """(the record ROOT/replay/retention.yml as a mapping or None, refusals). The record is read,
    not checked: through read_control(), the one policy for the replay/ control files (from the
    root down, descriptor by descriptor, never through a symbolic link, a regular file, the file
    opened the one checked)."""
    where = os.path.join(root, RECORD)
    data, _, why = read_control(root, RECORD)
    if why:
        return None, [Refusal(where, "RT01", f"the retention record cannot be read: {why}")]
    if data is None:
        return None, [Refusal(where, "RT01", "no retention record: write replay/retention.yml with the fields of "
                                             "the leave's decision before any replay (tools/replay.md)")]
    try:
        text = data.decode("utf-8")
    except UnicodeError as e:
        return None, [Refusal(where, "RT01", f"the retention record cannot be read: {e}")]
    try:
        doc = yaml.load(text, Loader=Loader)
    except DuplicateKey as e:
        return None, [Refusal(where, "RT13", str(e))]
    except (yaml.YAMLError, ValueError, TypeError, AttributeError, OverflowError, RecursionError) as e:
        # RecursionError: a record nested too deep for the parser is not YAML here either, so that
        # purge-check goes on from the inventory instead of ending.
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


def check_retention(repo, decisions=None, store=None, today=None, processing=True, assessment=None, leave=None):
    """The retention check (architecture, "Retention and storage"): (Retention or None, refusals).

    repo is a folder of the engagement repository; its git top level is the root the record
    (ROOT/replay/retention.yml) and the register (ROOT/decisions.md unless decisions) are read
    from. store is the path the calling command will use, compared with the recorded one after
    both are resolved. today is the UTC date of the clock unless a Python caller (a test) gives
    one; the command line cannot. processing=False leaves out RT09, RT10, RT16 and RT17, for the commands
    that must stay possible after expiry or withdrawal (stop, purge-check). assessment is the
    type a type-specific processing command works on (observability or sre): a leave that does
    not cover it refuses (RT15); None, the default here, checks no type (the retention command),
    and processing=False never does, so stop and purge-check stay available for both types. A
    processing command calls require_retention(), which checks observability unless told
    otherwise; one that calls this function instead must pass its type explicitly. leave, given
    by reauthorize only, is the decision checked in place of the record's decision_ref (in the
    register and against the inventory), every other field the record's: the leave a pending
    transition passed the data to, before the record names it. The Retention is returned only when
    there is no refusal, its record naming leave when given."""
    if assessment is not None and assessment not in TYPES:
        raise ValueError(f"assessment is one of {', '.join(TYPES)}, not {assessment!r}")
    root = repo_root(repo)
    if root is None:
        return None, [Refusal(repo, "RT14", "not inside a git repository: the engagement repository's root "
                                            "(git rev-parse --show-toplevel) is where the record is read and "
                                            "what the store must stay apart from")]
    where = os.path.join(root, RECORD)
    doc, out = load_record(root)
    if doc is None:
        return None, out
    out = field_refusals(doc, where)
    bad = {r.field for r in out}

    ref = doc.get("decision_ref") if leave is None else leave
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
    if processing:
        # The deletion inventory (story 1.2a), apart from the record: a withdrawal or a purge
        # recorded there refuses whatever the record says, so a restored copy of the record never
        # authorizes processing again; retained data is bound to the leave it was retained under;
        # an inventory that cannot be read, or is missing while replay activity is known, is never
        # taken for an empty one (inventory_processing()).
        for rule, msg in inventory_processing(root, ref_text(ref), canonical):
            out.append(Refusal(where if rule == "RT16" else os.path.join(root, *INVENTORY.split("/")), rule, msg))
    if out:
        return None, out
    return Retention(doc if leave is None else dict(doc, decision_ref=leave), root, canonical), []


def path_ok(p):
    """A path the filesystem can take: realpath() raises on a NUL character."""
    return "\0" not in p


def require_retention(repo, decisions=None, store=None, today=None, assessment=DEFAULT_TYPE):
    """Run first by every subcommand that processes client data: the Retention (record, root,
    canonical store) when the record holds; otherwise each refusal on standard error and exit 1.
    assessment is the command's type, observability unless the command names another (its
    --assessment), and the leave must cover it (RT15); None checks no type. Every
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
        self.root, self.state, self._stages, self._subjects, self._docs = root, state, {}, {}, {}

    def run_bytes(self, *args):
        env = dict(os.environ, GIT_NO_REPLACE_OBJECTS="1")
        r = subprocess.run(["git", "-C", self.root, *args], capture_output=True, env=env)
        return r.returncode, r.stdout, r.stderr.decode("utf-8", "replace")

    def run(self, *args):
        code, out, err = self.run_bytes(*args)
        return code, out.decode("utf-8", "replace"), err

    def tree(self, sha):
        """Every entry of the commit's tree, recursively, as git stores it: [(mode, type, object
        id, path as bytes)]. Folders are not entries; a symbolic link is a blob of mode 120000
        and a submodule a commit (gitlink). Nothing is checked out. Raises HistoryError."""
        code, out, err = self.run_bytes("ls-tree", "-r", "-z", "--full-tree", sha)
        if code != 0:
            raise HistoryError(f"git ls-tree failed: {(err.strip().splitlines() or [f'exit {code}'])[0]}")
        entries = []
        for rec in out.split(b"\0"):
            if not rec:
                continue
            meta, _, path = rec.partition(b"\t")
            mode, kind, oid = meta.decode("ascii").split()
            entries.append((mode, kind, oid, path))
        return entries

    def blob(self, oid):
        """A blob's bytes, as stored. Raises HistoryError."""
        code, out, err = self.run_bytes("cat-file", "blob", oid)
        if code != 0:
            raise HistoryError(f"git cat-file failed: {(err.strip().splitlines() or [f'exit {code}'])[0]}")
        return out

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

    def has(self, sha, path):
        """True when path is an entry of the commit's tree; its content is not read. Raises
        HistoryError."""
        code, entry, err = self.run("ls-tree", "--full-tree", sha, "--", path)
        if code != 0:
            raise HistoryError(f"the tree of {sha[:12]} cannot be read: "
                               f"{(err.strip().splitlines() or [f'exit {code}'])[0]}")
        return bool(entry.strip())

    def doc(self, sha):
        """The state file at sha as stagegate.py's reader reads it, or None when it is absent or
        cannot be read: metadata only (its assessment field, scope, the files its reviews name).
        The checks that need the stages read them with stages(), which tells the cases apart."""
        if sha not in self._docs:
            code, text, _ = self.run("show", f"{sha}:{self.state}")
            doc = None
            if code == 0:
                try:
                    doc = read_state(text)
                except STATE_ERRORS:
                    doc = None
            self._docs[sha] = doc
        return self._docs[sha]

    def stages(self, sha):
        """(the stages of the state file at sha by number, or None; why not). The file is read
        with stagegate.py's reader (read_state, stages_by_number), never parsed apart. A commit
        whose object is missing raises HistoryError."""
        if sha not in self._stages:
            code, text, _ = self.run("show", f"{sha}:{self.state}")
            if code != 0:
                # Absence is decided from the commit's tree, never from a failed read: an entry
                # that is there but cannot be read is not an absent state file.
                if self.run("cat-file", "-e", f"{sha}^{{commit}}")[0] != 0:
                    raise HistoryError(f"the commit {sha[:12]} is missing from the repository")
                code, entry, err = self.run("ls-tree", "--full-tree", sha, "--", self.state)
                if code != 0:
                    raise HistoryError(f"the tree of {sha[:12]} cannot be read: "
                                       f"{(err.strip().splitlines() or [f'exit {code}'])[0]}")
                if entry.strip():
                    raise HistoryError(f"{self.state} is in the commit {sha[:12]} but its object cannot be read")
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


def check_input_stages(g, a, checks, out):
    where = f"{g.state}@{g.name(a)}"
    # At the input: stages 1 to 3 confirmed, stage 4 not. Status only: whether stage 4's
    # drafting had begun is the snapshot's file-by-file check (story 2.2).
    stages, why = g.stages(a)
    if stages is None:
        out.append(Refusal(where, "RB06", f"the input's state cannot be read: {why}"))
    else:
        bad = False
        for n in range(1, REPLAYED):
            s = stages[n]
            if status(s) != "confirmed":
                out.append(Refusal(where, "RB07", f"at the input, stage {n} ({STAGES[n]}) is {status(s)}, not "
                                                   "confirmed: the input comes after stages 1 to 3 are confirmed"))
                bad = True
            elif confirmation_gaps(s):
                out.append(Refusal(where, "RB07", f"at the input, stage {n} ({STAGES[n]}) is marked confirmed, but "
                                                   f"its confirmation lacks {', '.join(confirmation_gaps(s))}"))
                bad = True
        if not bad:
            checks.append(("RB07", "at the input, stages 1 to 3 are confirmed"))
        if status(stages[REPLAYED]) == "confirmed":
            out.append(Refusal(where, "RB08", f"at the input, stage {REPLAYED} is already confirmed: the input "
                                               f"comes before stage {REPLAYED} began"))
        else:
            checks.append(("RB08", f"at the input, stage {REPLAYED} is {status(stages[REPLAYED])}, not confirmed"))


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

    check_input_stages(g, a, checks, out)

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


# ---- the snapshot (stories 2.2 and 2.5) ----

MANIFEST_VERSION = 3
REFERENCE_EVIDENCE = "reference-evidence.yml"
EVIDENCE_ID = re.compile(r"E-[0-9]{2,4}")
# Per assessment type (D13): the default state file, the manifest in the engagement repository and
# the type's folder under replay/ and in the store. Observability keeps story 2.2's places; SRE
# mirrors the kit's own layout, under sre/ (planning/replay/03-architecture.md, "Assessment types").
# Git paths, so always with /.
STATES = {"observability": STATE, "sre": "assessment/sre/engagement-state.yml"}
MANIFESTS = {"observability": "replay/manifest.yml", "sre": "replay/sre/manifest.yml"}
TYPE_DIRS = {"observability": "", "sre": "sre"}
OTHER = {"observability": "sre", "sre": "observability"}
MANIFEST = MANIFESTS["observability"]
STORE_STAGE = "stage-4"           # the replay's folder in the store, under the type's folder
SNAPSHOT_DIR, REFERENCE_DIR = "snapshot", "reference"
# The input attribution record a person writes beside the type's store folder (never in it, so
# the write-once rule of stage-4/ holds): STORE/attribution-input.yml, STORE/sre/attribution-input.yml.
ATTRIBUTION_INPUT = "attribution-input.yml"
ATTRIBUTION_FIELDS = ("id", "creation_commit", "type", "reason", "actor", "date")
ATTRIBUTION_TYPES = TYPES + ("unresolved",)
STATE_NAME = "engagement-state.yml"  # the other type's state file, in its own type folder
DRAFTING = ("draft", "handed_over", "returned")  # a stage 4 whose drafting is under way
# A marker in the type's stage-4 folder from the moment it is built until the manifest is in
# place: while it is there, or while only one of the folder and the manifest exists, the
# publication is incomplete (RS18).
INCOMPLETE = ".incomplete"
# Story 2.4: the eligibility sheet and the reference attribution record, written by eligibility in
# the type's stage-4 folder, beside snapshot/ and reference/ (verify walks only those two), and
# frozen into the manifest at the first prepare.
ELIGIBILITY = "eligibility.yml"
ATTRIBUTION_REFERENCE = "attribution.yml"
ELIGIBILITY_VALUES = ("eligible", "unavailable", "uncertain")  # D10
SHEET_FIELDS = ("assessment", "reference_commit", "findings")
SHEET_ROW_FIELDS = ("id", "supplied", "eligibility", "reason")
FROZEN_FIELDS = ("date", "sheet", "attribution")


def store_folder(assessment):
    """The type's stage-4 folder, from the store: stage-4 or sre/stage-4."""
    return posixpath.join(TYPE_DIRS[assessment], STORE_STAGE)


def attribution_input(assessment):
    """The type's input attribution record, from the store: beside its stage-4 folder."""
    return posixpath.join(TYPE_DIRS[assessment], ATTRIBUTION_INPUT)


def sheet_path(assessment):
    """The type's eligibility sheet, from the store: in its stage-4 folder (story 2.4)."""
    return posixpath.join(store_folder(assessment), ELIGIBILITY)


def attribution_reference(assessment):
    """The type's reference attribution record, from the store: beside the sheet (story 2.4)."""
    return posixpath.join(store_folder(assessment), ATTRIBUTION_REFERENCE)


# The artifact classes of a replay of stage 4 (planning/replay/03-architecture.md, "Snapshot and
# reference" and "Assessment types"), one table per assessment type, chosen in one place
# (check_layout()). The kit keeps no machine-readable list of stage outputs, so each table names
# them, read from the kit's own files. Paths are from the working folder (the one that holds
# findings/ and owner-questions.md: the state file's folder for observability, its parent for
# SRE), except facts, which is from the root; a trailing / is a folder, a trailing - a prefix of
# file names. type_folder is the state file's folder, from the working folder.
# test_replay_snapshot.sh checks each entry against the file it comes from, both ways.
#   confirmed_outputs  the numbered items under "Output" of the stage 1 to 3 prompts
#                      (tools/agent/stage-N-*.md; for SRE sre/agent/stage-N-*.md, whose stage 3
#                      names its one report in the text) and, for SRE, the path table of
#                      tools/agent/setup.md ("Artifact paths")
#   stage_4_work       stage 4's report (stage-4-findings.md, "Output"), its progress log
#                      (rules/progress-log.md: progress/stage-N.md) and its review files
#                      (templates/engagement-state.yml: reviews/stage-N-round-M.md), and any file
#                      stage 4's reviews name in the state file
#   findings           findings/F-NNN.md (stage-4-findings.md, "Inputs" and "Output"), shared
#   process_records    the progress logs and reviews of the other stages: not stage 4's inputs
#   facts, owner_questions  where tools/agent/init-engagement.sh puts them by default, shared; the
#                      decision register is decisions.md at the root, or --decisions
LAYOUTS = {
    "observability": {
        "type_folder": "",
        "confirmed_outputs": {
            1: ("inventory.md", "scan.md", "exports/"),
            2: ("spec/observability-spec.yml", "stage-2-notes.md"),
            3: ("spec/observability-spec.yml", "stage-3-gap.md"),
        },
        "stage_4_work": ("stage-4-notes.md", "progress/stage-4.md", "reviews/stage-4-"),
        "process_records": ("progress/", "reviews/"),
        "findings": "findings/",
        "facts": "facts.md",
        "owner_questions": "owner-questions.md",
    },
    "sre": {
        "type_folder": "sre",
        "confirmed_outputs": {
            1: ("sre/inventory.md", "sre/service-catalogue.md", "sre/baseline.md", "sre/exports/"),
            2: ("sre/targets/", "sre/service-catalogue.md", "sre/target-model.md"),
            3: ("sre/stage-3-gap.md",),
        },
        "stage_4_work": ("sre/stage-4-notes.md", "sre/progress/stage-4.md", "sre/reviews/stage-4-"),
        "process_records": ("sre/progress/", "sre/reviews/"),
        "findings": "findings/",
        "facts": "facts.md",
        "owner_questions": "owner-questions.md",
    },
}


def other_type_patterns(assessment):
    """The other type's own files, from the working folder, in a combined engagement: for an
    observability replay everything under sre/; for an SRE replay the observability state file,
    outputs, stage 4 work, progress logs and reviews. The files the other state names in its
    reviews are added by name (named_reviews())."""
    if assessment == "observability":
        return ("sre/",)
    o = LAYOUTS["observability"]
    outputs = tuple(x for n in sorted(o["confirmed_outputs"]) for x in o["confirmed_outputs"][n])
    return (STATE_NAME,) + outputs + o["stage_4_work"] + o["process_records"]


FINDING = re.compile(r"(F-[0-9]+)\.md")
FINDING_ID = re.compile(r"F-[0-9]+")
COMMIT_ID = re.compile(r"[0-9a-f]{40}([0-9a-f]{24})?")
# Where each class goes: the snapshot (the agent sees it), the reference (never), or nowhere.
# unattributed_finding in the snapshot is a finding at the input a person attributed `unresolved`:
# given to the run as context, in neither population (architecture, "Attribution records").
SNAPSHOT_CLASSES = ("confirmed_output", "register", "facts_ledger", "state", "supplied_finding", "context_finding",
                    "unattributed_finding")
LEFT_OUT_CLASSES = ("process_record", "not_an_input", "other_type")
REFERENCE_CLASS = "reference_finding"
REFERENCE_CLASSES = (REFERENCE_CLASS, "unattributed_finding")
REFERENCE_LEFT_OUT_CLASSES = ("context_finding", "unattributed_finding", "other_type")
PROVENANCES = ("single",) + TYPES + ("unattributed",)
# The reasons the snapshot refuses (tools/replay.md, "Snapshot"). RS21 to RS28 are story 2.5's;
# the plan proposed RS13 to RS17 for the first five, ids story 2.2 had already given.
SNAPSHOT_RULES = {
    "RS01": "a path in a tree is unsafe",
    "RS02": "a symbolic link in a tree",
    "RS03": "a submodule in a tree",
    "RS04": "a stage 4 output at the input: the boundary is late",
    "RS05": "at the input, stage 4's record shows its drafting had begun",
    "RS06": "two paths to be written differ only in case or Unicode form",
    "RS07": "the decision register is not a file of the engagement repository",
    "RS08": "the store is not an existing folder",
    "RS09": "the store already holds a snapshot",
    "RS10": "the engagement repository already has the type's manifest",
    "RS11": "a tree or a file cannot be read at a commit",
    "RS12": "the snapshot cannot be written",
    "RS13": "a required artifact is missing at the input",
    "RS14": "a finding at the input is not declared supplied",
    "RS15": "a finding declared supplied is not at the input",
    "RS16": "a finding declared supplied was written while stage 4 had begun",
    "RS17": "a folder written through is a symbolic link or not a folder",
    "RS18": "an earlier snapshot was left incomplete",
    "RS19": "a file under findings/ is not named F-NNN.md",
    "RS20": "the engagement's layout is not supported",
    "RS21": "the state file's assessment is not the type chosen",
    "RS22": "the state file is not in its type's folder",
    "RS23": "a review file's ownership conflicts",
    "RS24": "an unattributed finding at the input has no valid attribution",
    "RS25": "the leave does not cover the other type's shared context",
    "RS26": "--supplied is given in a combined engagement",
    "RS27": "the combined marker disagrees with the other type's state file, or is malformed",
    "RS28": "the decision register is one of the other type's files",
    "RS29": "the engagement's replay lock cannot be taken, or the repository is not the folder locked",
    "RS30": "the store cannot be recorded in the deletion inventory, its entry is not established on disk, or the "
            "store is not on the device recorded",
    "RS31": "the repository or the store is not the folder registered when the copy starts or ends",
    "RS32": "the reference evidence catalogue is missing, unreadable or malformed",
}
# The reasons a command that reads a manifest refuses it (tools/replay.md, "The manifest"): story
# 2.3's verify and every later consumer call read_manifest().
MANIFEST_RULES = {
    "RM01": "the manifest cannot be read",
    "RM02": "the manifest is not version 3",
    "RM03": "the manifest's assessment is not the command's",
    "RM04": "the manifest's assessment is not its folder's",
    "RM05": "the manifest's store folders are not its type's",
    "RM06": "the manifest is not a whole record of its form",
    # Story 2.3: the store the manifest describes, checked by verify_store() before a consumer
    # reads a stored file.
    "RM07": "the type's snapshot was left incomplete",
    "RM08": "the leave does not cover the other type's shared context the snapshot holds",
    "RM09": "a store folder or file is not a real folder or regular file, or cannot be checked",
    "RM10": "a file the manifest lists is missing from the store",
    "RM11": "a stored file changed",
    "RM12": "the store holds a file or folder the manifest does not list",
    # Story 2.4: the eligibility sheet and the reference attribution record (eligibility, prepare,
    # group), each command after the retention check and verify_store().
    "RM13": "the eligibility sheet is missing, cannot be read or is not its form",
    "RM14": "the eligibility sheet does not cover every reference finding once and no other id",
    "RM15": "a row of the eligibility sheet is not filled as D10 asks",
    "RM16": "the reference attribution record is missing, not usable, or a row of it does not hold",
    "RM17": "the reference attribution record contradicts the other type's frozen record",
    "RM18": "the eligibility sheet or the reference attribution record changed since the first prepare",
    "RM19": "nothing is frozen yet: the first prepare freezes the sheet",
    "RM20": "the eligibility sheet or the reference attribution record is already written, or frozen",
    "RM21": "a file cannot be written",
    "RM22": "the engagement's replay lock cannot be taken, or the repository is not the folder locked",
    "RM23": "the frozen rows, the frozen reference attribution record and the frozen sheet disagree",
    "RM24": "the reference evidence index does not match its schema or boundary",
}


class PublishError(Exception):
    """Writing failed: message, and the paths this invocation made that could not be removed."""

    def __init__(self, message, residual, moved=None):
        super().__init__(message)
        self.residual = residual
        self.moved = moved  # why a folder written in is not where it was opened, when that is so


def supplied_arg(text):
    """--supplied: none, or F-NNN ids separated by commas, each once."""
    if text.strip() == "none":
        return []
    ids = [x.strip() for x in text.split(",")]
    if not ids or not all(FINDING_ID.fullmatch(x) for x in ids) or len(set(ids)) != len(ids):
        raise argparse.ArgumentTypeError(f"{text!r}: none, or finding ids F-NNN separated by commas, each once")
    return ids


def matches(rel, pattern):
    """A path from the working folder against one of a layout's patterns."""
    if pattern.endswith("/") or pattern.endswith("-"):
        return rel.startswith(pattern)
    return rel == pattern


def under(path, top):
    """True when the git path is top or lies inside it (top a file or a folder)."""
    return path == top or path.startswith(top + "/")


def unsafe(raw):
    """(the path as text, why it is unsafe or None). A path is used as git stores it, component
    by component: never absolute, no empty, . or .. component, no .git in any case, no control
    character (DEL included) and no backslash, which some systems read as a separator; UTF-8."""
    try:
        p = raw.decode("utf-8")
    except UnicodeDecodeError:
        return None, "it is not UTF-8"
    if p.startswith("/"):
        return p, "it is absolute"
    for part in p.split("/"):
        if part in ("", ".", ".."):
            return p, f"it has a component {part!r}"
        if part.casefold() == ".git":
            return p, "it has a .git component"
        if any(ord(c) < 32 or ord(c) == 127 for c in part):
            return p, "it holds a control character"
        if "\\" in part:
            return p, "it holds a backslash"
    return p, None


def shown(raw):
    """A path from a tree as a person can read it, whatever bytes it holds."""
    return repr(raw.decode("utf-8", "backslashreplace"))[1:-1]


class Snapshot:
    """What a snapshot writes, read and checked, before anything is written: files (snapshot)
    and reference as [(path, class, bytes, extra)], left_out and ref_left_out as [(path, class,
    extra)], the input's populations (supplied, context and unresolved ids, and supplied_by:
    declaration or provenance), the input attribution record (None, or its store path, hash and
    rows), combined (at the input, at the reference), the assessment type, and the checks that
    held."""

    def __init__(self, files, reference, left_out, ref_left_out, populations, attribution, combined,
                 assessment, checks, evidence):
        self.evidence = evidence
        self.files, self.reference, self.left_out = files, reference, left_out
        self.ref_left_out, self.populations, self.attribution = ref_left_out, populations, attribution
        self.combined, self.assessment, self.checks = combined, assessment, checks

    @property
    def supplied(self):
        return self.populations["supplied"]


def decisions_path(root, decisions):
    """The decision register as a git path from the root: decisions.md, or --decisions when it
    names a file or folder inside the repository; None when it does not."""
    if decisions is None:
        return REGISTER
    real = os.path.realpath(decisions)
    if not real.startswith(root.rstrip(os.sep) + os.sep):
        return None
    return posixpath.join(*os.path.relpath(real, root).split(os.sep))


def state_type(doc):
    """The assessment type a state file declares: its assessment field, absent meaning
    observability, as stagegate.py reads it."""
    if isinstance(doc, dict) and "assessment" in doc:
        v = doc["assessment"]
        return v.strip() if is_text(v) else v
    return DEFAULT_TYPE


def boundary_points(held):
    yield held.input, "input"
    if held.reference is not None:
        yield held.reference, "reference"


def combined_markers(g, held, assessment, work):
    """Whether the engagement is combined at the input and at the reference: ((input,
    reference), refusals). The type's own state file declares it (scope.combined), and the
    declaration is checked against the other type's state file being in the commit's tree, read
    with ls-tree only: its content is never read here, before the leave's shared context is
    checked (RS25). combined: true with the other state file there is combined; absent or false
    without it is one type; any other pairing, and a marker that is not true or false (the text
    "true" included) or a scope that is not a mapping, refuses (RS27): dropping the marker never
    turns a combined engagement into one of a single type."""
    companion = posixpath.join(work, TYPE_DIRS[OTHER[assessment]], STATE_NAME)
    out, found = [], []
    for sha, label in boundary_points(held):
        doc = g.doc(sha)
        where = f"{held.state}@{g.name(sha)}"
        scope = doc.get("scope") if isinstance(doc, dict) else None
        if isinstance(doc, dict) and "scope" in doc and not isinstance(scope, dict):
            out.append(Refusal(where, "RS27", f"at the {label}, scope is not a mapping: whether the engagement is "
                                              "combined cannot be read"))
            found.append(None)
            continue
        marker = scope.get("combined", False) if isinstance(scope, dict) else False
        if not isinstance(marker, bool):
            out.append(Refusal(where, "RS27", f"at the {label}, scope.combined is {marker!r}: true or false (absent: "
                                              "false), never text"))
            found.append(None)
            continue
        try:
            present = g.has(sha, companion)
        except HistoryError as e:
            out.append(Refusal(where, "RS11", f"at the {label}, the tree cannot be read: {e}"))
            found.append(None)
            continue
        if marker != present:
            said = "declares the combined format" if marker else "does not declare the combined format"
            there = "is not in the commit" if marker else "is in the commit"
            out.append(Refusal(where, "RS27", f"at the {label}, the state file {said} and the other type's state file "
                                              f"{companion} {there}: the marker and the engagement disagree; set "
                                              "scope.combined as the engagement is"))
            found.append(None)
            continue
        found.append(marker)
    return (tuple(found) if not out else None), out


def check_layout(g, held, assessment):
    """The type and its folders (architecture, "Assessment types"): (table, working folder,
    refusals, checks). The option chooses and the state file verifies: its assessment field
    must name the type at the input and at the reference (RS21). An SRE state file is in a
    folder named sre, whose parent is the working folder; an observability one is not (RS22).
    A type with no table refuses (RS20)."""
    out, checks = [], []
    lay = LAYOUTS.get(assessment)
    if lay is None:
        out.append(Refusal(f"{held.state}@{g.name(held.input)}", "RS20",
                           f"the assessment type is {assessment}: this version has the artifact classes of "
                           f"{', '.join(sorted(LAYOUTS))} only, so it cannot tell that type's inputs apart"))
        return None, None, out, checks
    folder = posixpath.dirname(held.state)
    in_sre = posixpath.basename(folder) == "sre"
    if assessment == "sre" and not in_sre:
        out.append(Refusal("snapshot", "RS22", f"the SRE state file {held.state} is not in a folder named sre: the "
                                                "kit keeps the SRE type's files in sre/ under the working folder, "
                                                "which holds findings/ and owner-questions.md; another layout is "
                                                "not one the kit defines"))
    elif assessment != "sre" and in_sre:
        out.append(Refusal("snapshot", "RS22", f"the {assessment} state file {held.state} is in a folder named sre, "
                                                "the SRE type's folder: name the observability state file, or "
                                                "--assessment sre"))
    else:
        checks.append(("RS22", f"the state file {held.state} is in the {assessment} type's folder"))
    work = posixpath.dirname(folder) if assessment == "sre" else folder
    agreed = True
    for sha, label in boundary_points(held):
        kind = state_type(g.doc(sha))
        if kind != assessment:
            agreed = False
            out.append(Refusal(f"{held.state}@{g.name(sha)}", "RS21",
                               f"at the {label}, the state file's assessment is {kind!r} (absent means "
                               f"{DEFAULT_TYPE}), not {assessment}, the type chosen (--assessment): the option "
                               "chooses and the state file verifies; name the type's own state file"))
    if agreed:
        checks.append(("RS21", f"the state file's assessment is {assessment} at the input and at the reference"))
    return lay, work, out, checks


def read_tree(g, sha, label, out):
    """The regular files of the commit's tree as {path: object id}, every unsafe path, symbolic
    link and submodule appended to out. None when the tree cannot be read (RS11)."""
    try:
        entries = g.tree(sha)
    except HistoryError as e:
        out.append(Refusal("snapshot", "RS11", f"the tree of the {label} {g.name(sha)} cannot be read: {e}"))
        return None
    files = {}
    for mode, kind, oid, raw in entries:
        path, why = unsafe(raw)
        at = f"{shown(raw)}@{g.name(sha)}"
        if why:
            out.append(Refusal(at, "RS01", f"an unsafe path in the {label}'s tree: {why}; the tool never writes "
                                           "such a path into the store"))
        elif mode == "120000":
            out.append(Refusal(at, "RS02", f"a symbolic link in the {label}'s tree: the tool never follows one; "
                                           "commit the file itself, or remove the link"))
        elif kind == "commit" or mode == "160000":
            out.append(Refusal(at, "RS03", f"a submodule in the {label}'s tree: its files are not in this "
                                           "repository's history, so they cannot be read at the commit"))
        elif kind != "blob" or not mode.startswith("100"):
            out.append(Refusal(at, "RS11", f"an entry of mode {mode} ({kind}) in the {label}'s tree, not a file"))
        else:
            files[path] = oid
    return files


def collisions(paths, label, out):
    """Two paths, or their folders, that one case-insensitive or normalising filesystem would
    write to the same place (RS06)."""
    seen, found = {}, False
    for p in sorted(paths):
        parts = p.split("/")
        for i in range(1, len(parts) + 1):
            orig = "/".join(parts[:i])
            key = unicodedata.normalize("NFC", orig).casefold()
            other = seen.setdefault(key, orig)
            if other != orig:
                out.append(Refusal("snapshot", "RS06", f"in the {label}, {other!r} and {orig!r} differ only in case "
                                                        "or Unicode form: one would overwrite the other in the store"))
                found = True
                break
    return found


def authored_during_stage_4(g, a, path):
    """The commits on the input's first-parent history that changed path while stage 4 had
    begun: [(commit, why)]. Stage 4's state is read both before the change (the commit's first
    parent) and after it (the commit), so a commit that resets stage 4 and adds the finding at
    once is seen; either not not_started, or unreadable, counts. A commit whose tree has no state
    file at all comes before the engagement's stages, so no stage had begun there; a state file
    in the tree whose object cannot be read counts as unreadable."""
    found = []
    for c in g.read("rev-list", "--first-parent", a, "--", path).split():
        parents = g.parents(c)
        for side, sha in (("before it", parents[0] if parents else None), ("there", c)):
            if sha is None:
                continue
            try:
                stages, why = g.stages(sha)
            except HistoryError as e:  # a missing or unreadable object is never "not begun"
                found.append((c, f"the state {side} cannot be read: {e}"))
                continue
            if stages is None:
                if why and why.endswith("is not in the commit"):
                    continue
                found.append((c, f"the state {side} cannot be read ({why})"))
            elif status(stages[REPLAYED]) != "not_started":
                found.append((c, f"stage {REPLAYED} is {status(stages[REPLAYED])} {side}"))
    return found


def named_reviews(gx, sha, tree, stage=None):
    """The files gx's state file names in its reviews at sha (of one stage, or of every one),
    found as the kit finds them (harness-metrics.py): beside the state file, or one folder up,
    the first that is a file of the tree. A name that is unsafe, leaves the repository or is in
    neither place is skipped. A set of git paths; empty when the state file is absent from the
    commit's tree. A state file that is there and cannot be read raises HistoryError: it is never
    taken for an absent one."""
    found = set()
    stages, why = gx.stages(sha)  # raises when the object is missing
    if stages is None:
        if why and why.endswith("is not in the commit"):
            return found
        raise HistoryError(f"{gx.state} at {gx.name(sha)} cannot be read: {why}")
    doc = gx.doc(sha)
    base = posixpath.dirname(gx.state)
    for st in doc.get("stages") or []:
        if not isinstance(st, dict) or (stage is not None and st.get("number") != stage):
            continue
        for r in st.get("reviews") or []:
            f = r.get("file") if isinstance(r, dict) else None
            if not is_text(f) or f.strip().startswith("/"):
                continue
            for top in (base, posixpath.dirname(base)):
                p = posixpath.normpath(posixpath.join(top, f.strip()))
                if p != ".." and not p.startswith("../") and p in tree:
                    found.add(p)
                    break
    return found


def creation_commits(g, rev, folder):
    """{path: its creation commit} for every file under folder at any commit of rev's
    first-parent history: the first commit on that history, oldest first, where the path is
    present (architecture, "Provenance of a finding"). A file added on a side branch first
    appears at the merge that brings it. Raises HistoryError."""
    first = {}
    for c in reversed(g.first_parents(rev)):
        code, out, err = g.run_bytes("ls-tree", "-r", "-z", "--name-only", "--full-tree", c, "--", folder or ".")
        if code != 0:
            raise HistoryError(f"git ls-tree failed at {c[:12]}: {(err.strip().splitlines() or [f'exit {code}'])[0]}")
        for raw in out.split(b"\0"):
            if raw:
                first.setdefault(raw.decode("utf-8", "replace"), c)
    return first


def drafting(gx, sha):
    """True when gx's stage 4 is drafting at sha (draft, handed_over or returned). A type with no
    state file there is not drafting. Raises HistoryError when the state file is there and cannot
    be read: an unreadable state is never taken for "not drafting"."""
    stages, why = gx.stages(sha)
    if stages is None:
        if why and why.endswith("is not in the commit"):
            return False
        raise HistoryError(f"{gx.state} at {gx.name(sha)} cannot be read: {why}")
    return status(stages[REPLAYED]) in DRAFTING


def read_attribution(path):
    """The input attribution record at path: (rows, bytes, why not). rows is None when the file is
    absent; why is the reason it cannot be read or is not the record's form (a mapping with rows:,
    a list), read with the replay's loader, which refuses a key given twice."""
    try:
        st = os.lstat(path)
    except FileNotFoundError:
        return None, None, None
    except OSError as e:
        return None, None, f"it cannot be read: {e}"
    if stat.S_ISLNK(st.st_mode) or not stat.S_ISREG(st.st_mode):
        return None, None, "it is not a regular file (a symbolic link is never followed)"
    try:
        with open(path, "rb") as f:
            data = f.read()
    except OSError as e:
        return None, None, f"it cannot be read: {e}"
    rows, why = attribution_doc(data)
    return (None, None, why) if why else (rows, data, None)


def attribution_doc(data):
    """The rows of an attribution record's bytes (the input record, or the reference record of
    story 2.4): (rows, None) or (None, why it is not the record's form): UTF-8, YAML read with the
    replay's loader, which refuses a key given twice, a mapping with one key, rows:, a list."""
    try:
        doc = yaml.load(data.decode("utf-8"), Loader=Loader)
    except UnicodeError as e:
        return None, f"it cannot be read: {e}"
    except DuplicateKey as e:
        return None, str(e)
    except (yaml.YAMLError, ValueError, TypeError, AttributeError, OverflowError) as e:
        return None, f"it is not YAML: {(str(e).splitlines() or [type(e).__name__])[0]}"
    if not isinstance(doc, dict) or set(doc) != {"rows"} or not isinstance(doc["rows"], list):
        return None, "it is a mapping with one key, rows:, a list of rows"
    return doc["rows"], None


def attribution_row(row, label, where, rule="RS24"):
    """The structure of one attribution row, with no history: a mapping of exactly the fields id,
    creation_commit, type, reason, actor and date, filled; id a finding id, type observability,
    sre or unresolved, reason and actor text, date YYYY-MM-DD. (refusals, the row normalised or
    None). The creation commit is checked against the history by the caller. rule is the
    caller's: RS24 for the input record (snapshot), RM16 for the reference record (prepare);
    the checks are the same."""
    if not isinstance(row, dict):
        return [Refusal(where, rule, f"{label} is not a mapping of {', '.join(ATTRIBUTION_FIELDS)}")], None
    fid = row.get("id")
    if is_text(fid):
        label = f"{label} ({fid.strip()})"
    out = []
    for k in ATTRIBUTION_FIELDS:
        v = row.get(k)
        if k not in row or v is None or (isinstance(v, str) and not v.strip()) or holds_malformed(v):
            out.append(Refusal(where, rule, f"{label}: {k} is missing or empty: each row has "
                                              f"{', '.join(ATTRIBUTION_FIELDS)}"))
    for k in row:
        if k not in ATTRIBUTION_FIELDS:
            out.append(Refusal(where, rule, f"{label}: {k!r} is not a field of a row "
                                              f"({', '.join(ATTRIBUTION_FIELDS)})"))
    if out:
        return out, None
    fid = fid.strip() if is_text(fid) else fid
    if not (is_text(fid) and FINDING_ID.fullmatch(fid)):
        return [Refusal(where, rule, f"{label}: id is a finding id F-NNN, not {fid!r}")], None
    t = row["type"]
    if t not in ATTRIBUTION_TYPES:
        return [Refusal(where, rule, f"{label}: type {t!r} is not one of {', '.join(ATTRIBUTION_TYPES)}")], None
    if not is_text(row["reason"]) or not is_text(row["actor"]) or as_day(row["date"]) is None:
        return [Refusal(where, rule, f"{label}: reason and actor are text and date YYYY-MM-DD")], None
    cc = row["creation_commit"]
    return [], {"id": fid, "creation_commit": cc.strip() if is_text(cc) else cc, "type": t,
                "reason": row["reason"].strip(), "actor": row["actor"].strip(), "date": as_day(row["date"]).isoformat()}


def attribution_refusals(rows, unattributed, at_input, where, rule="RS24", at="at the input"):
    """RS24 for the rows of an input attribution record: each a mapping of exactly the fields id,
    creation_commit, type, reason, actor and date, filled; the id of a finding at the input whose
    provenance the history leaves unattributed (unattributed: {id: creation commit}), once; the
    creation commit the full id of the one the history gives; the type observability, sre or
    unresolved; the date YYYY-MM-DD. Then every unattributed finding has its row.
    (refusals, {id: row} of the rows that hold). The reference attribution record (story 2.4) is
    checked by the same rows with rule RM16, at "new at the reference": unattributed is then the
    manifest's unattributed reference candidates, at_input the findings new at the reference whose
    provenance the history settles, and the creation commit the manifest's."""
    out, good, seen = [], {}, set()
    for i, row in enumerate(rows, 1):
        bad, ok = attribution_row(row, f"row {i}", where, rule)
        out += bad
        if ok is None:
            continue
        fid, label = ok["id"], f"row {i} ({ok['id']})"
        if fid in seen:
            out.append(Refusal(where, rule, f"{label}: {fid} has a row already: one row per finding"))
            continue
        seen.add(fid)
        if fid not in unattributed:
            why = ("its provenance is settled by the history, so it takes no row" if fid in at_input
                   else f"it is not a finding {at}")
            out.append(Refusal(where, rule, f"{label}: {fid} is an unknown id here: {why}"))
            continue
        cc = ok["creation_commit"]
        if cc != unattributed[fid]:
            out.append(Refusal(where, rule, f"{label}: creation_commit {row['creation_commit']!r} is not {fid}'s "
                                              f"creation commit in the history, {unattributed[fid]} (its full id)"))
            continue
        good[fid] = ok
    return out, good


LOCK_WAIT = 60.0  # seconds a command waits for the engagement's replay lock before it refuses
LOCK_POLL = 0.05


def engagement_lock(root, seen=None):
    """The engagement's replay transaction (tools/replay.md, "One publication at a time"): an
    exclusive advisory lock (flock) on the engagement repository's top folder, one folder for both
    types, opened with O_DIRECTORY and O_NOFOLLOW (open_folder(); its identity goes into seen). The
    commands that publish attribution or a freeze (snapshot, eligibility, prepare) take it before
    they read a manifest and hold it until they return, so that reading the manifests, checking
    for a freeze, validating (the other type's records included) and publishing are one step;
    verify publishes nothing and does not take it. It waits at most LOCK_WAIT seconds.
    (descriptor, None): held until the descriptor is closed or the process ends, however it ends;
    or (None, why): another command holds it, or this system cannot lock (no flock, or flock not
    supported on that file system). A command never runs unlocked."""
    if fcntl is None or not hasattr(fcntl, "flock"):
        return None, "this system has no flock, so the engagement's replay lock cannot be held"
    if not DIR_FD:
        return None, ("this system cannot open a folder without following a symbolic link (O_NOFOLLOW, "
                      "O_DIRECTORY and dir_fd), so the engagement's replay lock is not taken")
    fd, why = open_folder(root, None, root, seen)
    if why:
        return None, f"{why}: the engagement's replay lock is held on that folder"
    wait = LOCK_WAIT
    limit = time.monotonic() + wait
    while True:
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return fd, None
        except OSError as e:
            if e.errno not in (errno.EAGAIN, errno.EWOULDBLOCK):
                os.close(fd)
                return None, (f"{root} cannot be locked ({e.strerror or e}): flock is not supported there, so the "
                              "engagement's replay lock cannot be held")
        if time.monotonic() >= limit:
            os.close(fd)
            return None, (f"another replay command of this engagement holds its lock ({root}) and did not release "
                          f"it within {wait:g} seconds: run this again when it has finished")
        time.sleep(LOCK_POLL)


def lock_holds(locked, root, seen, when):
    """After the lock is taken and the retention check run again under it: None when the
    engagement repository the command now resolves (root, canonical) is the folder the lock is
    held on (locked, its identity in seen); else why it is not: another path, or another folder
    at that path (moved, replaced or relinked while the command waited). The command refuses
    then (RM22, RS29), never processing a repository other than the one it locked; when says at
    which check it was found."""
    if root != locked:
        return (f"the engagement repository is now {root}, and the engagement's lock is held on {locked} (found "
                f"{when}): the command processes only the repository it locked")
    try:
        st = os.stat(root, follow_symlinks=False)
    except OSError as e:
        return f"{root} cannot be checked ({e.strerror or e}) {when}: the command processes only the repository it locked"
    if not stat.S_ISDIR(st.st_mode) or (st.st_dev, st.st_ino) != seen.get(locked):
        return (f"{root} is not the folder the engagement's lock is held on (another folder is there now; found "
                f"{when}): the command processes only the repository it locked; run it again")
    return None


def attribution_folder_refusals(store, assessment):
    """RS17 when the type's folder in the store, where its input attribution record sits, is
    there but is a symbolic link or not a folder: checked before the record is opened."""
    sub = TYPE_DIRS[assessment]
    if not sub or not os.path.lexists(os.path.join(store, sub)):
        return []
    return [Refusal("snapshot", "RS17", f"{why}: the {assessment} type's folder in the store is a real folder, "
                                        "never a link; nothing in it is read")
            for why in real_folders(store, sub)]


def other_attribution(root, assessment, rule="RS24"):
    """The other type's frozen attribution: ({(id, creation commit): (type, record)}, refusals),
    record "input" for its manifest's input attribution, written with its snapshot, or
    "reference" for its reference attribution record, frozen at its first prepare (story 2.4).
    Only a manifest confirmed absent (its folder or file not found) freezes nothing. One that is
    there, or whose presence cannot be checked, is read with read_manifest(), as strictly as any
    consumer reads it: the whole record (RM06), its attributions included
    (attribution_record_refusals(): present, null or exactly file, the type's record, sha256 and
    rows, each row as attribution_row() checks an input record's, one per finding). Anything else
    refuses (rule: RS24 for snapshot, RM17 for prepare), never read as nothing frozen."""
    other = OTHER[assessment]
    rel = MANIFESTS[other]
    where = os.path.join(root, *rel.split("/"))
    bad = real_folders(root, posixpath.dirname(rel))
    if bad and bad[0].endswith(" does not exist"):
        return {}, []
    if not bad:
        try:
            os.lstat(where)
        except FileNotFoundError:
            return {}, []
        except OSError as e:
            return {}, [Refusal(where, rule, f"whether the {other} manifest is there cannot be checked "
                                               f"({e.strerror}): its input attribution must agree with this record")]
    m, out = read_manifest(root, other)
    if out:
        return {}, [Refusal(where, rule, f"the {other} manifest, whose input attribution must agree with this "
                                           f"record, cannot be used ({r.rule}): {r.message}") for r in out]
    # read_manifest() has checked both attributions whole (attribution_record_refusals()).
    _, rows = attribution_record_refusals(m["input"]["attribution"], other, "input attribution")
    frozen = {(r["id"], r["creation_commit"]): (r["type"], "input") for r in rows.values()}
    fz = m.get("frozen")
    if fz is not None:
        _, rows = attribution_record_refusals(fz["attribution"], other, "frozen reference attribution")
        frozen.update({(r["id"], r["creation_commit"]): (r["type"], "reference") for r in rows.values()})
    return frozen, []


def catalogue_lines(data):
    """Stage report appendix or the compact table. Only definitions inside the catalogue count."""
    section = None
    lines = []
    fence = None
    comment = False
    for line in data.decode("utf-8").splitlines():
        # Markdown allows up to three leading spaces. Indented examples are data,
        # including any apparent headings, table rows and fence markers in them.
        if comment:
            comment = "-->" not in line
            continue
        if re.match(r"^ {4}|^ {0,3}\t", line):
            continue
        stripped = line.strip(" \t")
        if fence:
            if stripped.startswith(fence) and not stripped.strip(fence[0]):
                fence = None
            continue
        if stripped.startswith("<!--"):
            comment = "-->" not in stripped
            continue
        marker = re.match(r'^~{3,}|^`{3,}', stripped)
        if marker:
            fence = marker[0]
            continue
        if re.fullmatch(r"## (?:(?:Appendix [A-Z]|[0-9]+)\. )?Evidence catalog(?:ue)?", stripped, re.I):
            if section is not None:
                raise ValueError
            section = True
        elif re.match(r"^#{1,2} ", stripped):
            if section:
                section = False
        elif section and stripped:
            lines.append(stripped)
    if fence or comment:
        raise ValueError
    return None if section is None else lines


def catalogue_ids(data):
    """Require a complete catalogue when freezing the reference."""
    lines = catalogue_lines(data)
    if not lines:
        raise ValueError
    ids = set()
    # A short introduction may cite evidence, but never supplies definitions.
    # Skip it only before a table, never past a heading, pipe or broken row.
    for index in (1, 2):
        if len(lines) <= index or "|" in lines[index - 1] or lines[index - 1].startswith("#"):
            break
        if recordcheck.cells(lines[index]):
            lines = lines[index:]
            break
    head = recordcheck.cells(lines[0])
    if head:
        columns = [h.lower() for h in head]
        sep = recordcheck.cells(lines[1]) if len(lines) > 1 else None
        if (columns[0] != "id" or not recordcheck.is_sep(sep) or len(sep) != len(head)
                or not any("window" in h or "checked" in h for h in columns)
                or not any(h.startswith("result") for h in columns)
                or not any(h.startswith("limit") for h in columns)):
            raise ValueError
        for line in lines[2:]:
            row = recordcheck.cells(line.replace(r"\|", " "))
            if not row or len(row) != len(head) or not all(row) or not EVIDENCE_ID.fullmatch(row[0]):
                raise ValueError
            ids.add(row[0])
    else:
        # Heading entries follow templates/stage-report.md and recordcheck.catalog_fields.
        for entry in re.split(r"(?m)(?=^#{3,4} )", "\n".join(lines)):
            if not entry:
                continue
            match = re.match(r"^#{3,4} (E-[0-9]{2,4})\b", entry)
            if not match:
                raise ValueError
            fields = set()
            for line in entry.splitlines()[1:]:
                # A field must have a value on its own line. A reference to the
                # field in prose, or the next label on another line, cannot supply it.
                label, _, value = re.sub(r"^[-*+]\s+", "", line).partition(":")
                if label.startswith("**"):
                    label = label[2:]
                    if label.endswith("**"):
                        label = label[:-2]
                    elif value.startswith("**"):
                        value = value[2:]
                    else:
                        continue
                if value.strip():
                    fields.add(label.strip().lower())
            if (not fields.intersection({"checked at", "window", "data window"})
                    or "result" not in fields or not fields.intersection({"limit", "limits"})):
                raise ValueError
            ids.add(match[1])
    return sorted(ids)


def facts_allowed(path, state, assessment):
    """A custom ledger cannot claim a workspace control or an artifact of either type."""
    if not is_git_path(path):
        return False
    path, state = (unicodedata.normalize("NFC", p).casefold() for p in (path, state))
    work = posixpath.dirname(state)
    if assessment == "sre":
        work = posixpath.dirname(work)

    # Reserve both directions. A ledger cannot turn an output file into a
    # directory, or occupy a directory that must hold a future output.
    def overlaps(other):
        return under(path, other) or under(other, path)

    if any(overlaps(p) for p in (state, KIT_DIR, INSTRUCTIONS.casefold(), "replay")):
        return False
    if STATE_NAME in path.split("/"):
        return False
    protected = {"findings", "owner-questions.md", "risks.md", REGISTER}
    if assessment == "observability":
        protected.add("sre")
    for lay in LAYOUTS.values():
        # The stage 4 review prefix is already covered by its reviews folder.
        protected.update(p.rstrip("/") for p in lay["process_records"] + lay["stage_4_work"])
        for outputs in lay["confirmed_outputs"].values():
            protected.update(p.rstrip("/") for p in outputs)
    return not any(overlaps(p) or overlaps(posixpath.join(work, p)) for p in protected)


def plan_snapshot(g, held, register, declared, assessment, lay, work, combined=(False, False), store=None):
    """Read both trees and classify every file (architecture, "Snapshot and reference" and
    "Assessment types"): (Snapshot or None, refusals). declared is the --supplied list, or None
    when not given; work the working folder; combined whether the type's state file declares the
    combined format at the input and at the reference; store the canonical store, where the
    input attribution record is read. Nothing is checked out and nothing is written."""
    out, checks = [], []
    a, b = held.input, held.reference
    findings = lay["findings"]
    comb_in, comb_ref = combined
    go = Git(held.root, posixpath.join(work, TYPE_DIRS[OTHER[assessment]], STATE_NAME)) if any(combined) else None

    def rel(p):
        if not work:
            return p
        return p[len(work) + 1:] if p.startswith(work + "/") else None

    def own(r):  # a path from the working folder, back to the root
        return posixpath.join(work, r) if work else r

    stages, _ = g.stages(a)  # read by the boundary checks, so it can be read
    four = stages[REPLAYED] if isinstance(stages[REPLAYED], dict) else {}
    begun = []
    if status(four) != "not_started":
        begun.append(f"its status is {status(four)}")
    begun += [f"{k} is set" for k in ("harness", "agent") if k in four]
    if four.get("reviews"):
        begun.append("it records a review")
    if begun:
        out.append(Refusal(f"{held.state}@{g.name(a)}", "RS05",
                           f"at the input, stage {REPLAYED}'s record shows its drafting had begun ({'; '.join(begun)}): "
                           f"name the last commit where stage {REPLAYED} is not_started"))
    else:
        checks.append(("RS05", f"at the input, stage {REPLAYED} is not_started, with no harness, agent or review"))

    n_out = len(out)
    at_a = read_tree(g, a, "input", out)
    at_b = read_tree(g, b, "reference", out) if b is not None else None
    unsafe_found = {x.rule for x in out[n_out:]}
    facts = lay["facts"]
    if facts != LAYOUTS[assessment]["facts"] and at_a is not None:
        if (not facts_allowed(facts, held.state, assessment) or register.casefold() == LAYOUTS[assessment]["facts"]
                or under(facts.casefold(), register.casefold()) or under(register.casefold(), facts.casefold())
                or facts in named_reviews(g, a, at_a)):
            out.append(Refusal("snapshot", "RS13", f"--facts {facts!r} conflicts with a protected path"))

    placeholder = own(findings + ".gitkeep")

    def empty_marker(tree, path):
        if path != placeholder:
            return False
        try:
            return not g.blob(tree[path])
        except HistoryError as error:
            out.append(Refusal(path, "RS11", f"cannot read the findings placeholder: {error}"))
            return False

    # Review files belong to the state file that names them, before any pattern (RS23); in a
    # combined engagement both state files are read, as metadata only, at both commits.
    def protected(p):
        """What p is when no review entry can claim it (a finding, a state file, a register, a
        confirmed output of either type's layout), or None."""
        r = rel(p)
        if r is not None and r.startswith(findings):
            return "a file of the findings folder"
        if p == held.state or (go is not None and p == go.state):
            return "a state file"
        if p == lay["facts"] or under(p, register) or (r is not None and r == lay["owner_questions"]):
            return "a register"
        if r is not None and any(matches(r, x) for t in TYPES for n in sorted(LAYOUTS[t]["confirmed_outputs"])
                                 for x in LAYOUTS[t]["confirmed_outputs"][n]):
            return "a confirmed output"
        return None

    named4 = named_reviews(g, a, at_a, REPLAYED) if at_a is not None else set()
    theirs_at_a = set()
    if go is not None:
        clash = False
        for sha, tree, label, comb in ((a, at_a, "input", comb_in), (b, at_b, "reference", comb_ref)):
            if tree is None or not comb:
                continue
            try:
                mine, theirs = named_reviews(g, sha, tree), named_reviews(go, sha, tree)
            except HistoryError as e:
                out.append(Refusal("snapshot", "RS11", f"at the {label}, the review files the state files name cannot "
                                                        f"be read, so their ownership is not checked: {e}"))
                clash = True
                continue
            if sha == a:
                theirs_at_a = theirs
            obs = mine if assessment == "observability" else theirs
            sre_folder = own("sre")
            # A review entry names a review: never a finding, a state file or a register, whose
            # class no state file's review list can change.
            for who, named in ((held.state, mine), (go.state, theirs)):
                for p in sorted(named):
                    what = protected(p)
                    if what:
                        out.append(Refusal(f"{p}@{g.name(sha)}", "RS23", f"at the {label}, {who} names {what} as a "
                                                                          "review file: a review entry never claims a "
                                                                          "finding, a state file, a register or a "
                                                                          "confirmed output"))
                        clash = True
            for p in sorted(mine & theirs):
                out.append(Refusal(f"{p}@{g.name(sha)}", "RS23", f"at the {label}, both state files ({held.state} and "
                                                                  f"{go.state}) name this review file: a review "
                                                                  "file belongs to one type; give each its own"))
                clash = True
            for p in sorted(obs - (mine & theirs)):
                if under(p, sre_folder):
                    out.append(Refusal(f"{p}@{g.name(sha)}", "RS23", f"at the {label}, the observability state file "
                                                                      "names a review file inside the SRE type's "
                                                                      f"folder {sre_folder}/"))
                    clash = True
        if not clash:
            checks.append(("RS23", "no review file is named by both state files, or by the observability state "
                                   "inside the SRE folder"))
    other_named = theirs_at_a
    other_patterns = other_type_patterns(assessment) if comb_in else ()

    def classify(p):
        """This type's named stage 4 reviews, then the findings folder: no other type's review
        entry or configurable class takes a file out of it. Then explicit ownership, over the
        patterns only: a review file the other state names
        is the other type's (one both name, or a protected file named, refuses, RS23). Then this
        type's stage 4 work and the other type's own files: no configurable class (--decisions,
        --facts, --state) can take a file out of them."""
        r = rel(p)
        if p in named4:
            return "stage_4_work"
        if r is not None and r.startswith(findings):
            if empty_marker(at_a, p):
                return "not_an_input"
            return "finding" if FINDING.fullmatch(r[len(findings):]) else "bad_finding"
        if p in other_named and not protected(p):
            return "other_type"
        if r is not None:
            if any(matches(r, x) for x in lay["stage_4_work"]):
                return "stage_4_work"
            if any(matches(r, x) for x in other_patterns):
                return "other_type"
        if p == held.state:
            return "state"
        if p == facts and facts != LAYOUTS[assessment]["facts"]:
            return "facts_ledger"
        if p == facts or under(p, register):
            return "register"
        if r is None:
            return "not_an_input"
        if r == lay["owner_questions"]:
            return "register"
        if any(matches(r, x) for n in sorted(lay["confirmed_outputs"]) for x in lay["confirmed_outputs"][n]):
            return "confirmed_output"
        if any(matches(r, x) for x in lay["process_records"]):
            return "process_record"
        return "not_an_input"

    def bad_finding(p, sha, label):
        out.append(Refusal(f"{p}@{g.name(sha)}", "RS19", f"a file under {findings} in the {label} is not named "
                                                          "F-NNN.md: it would be neither a finding nor left out "
                                                          "without a word; rename it or move it out of the folder"))

    files, reference, left_out, ref_left_out, present = [], [], [], [], []
    populations = {"supplied_by": "provenance" if comb_in else "declaration", "supplied": [], "context": [],
                   "unresolved": []}
    attribution = None
    late = False
    input_class = {}  # path: the class of a finding at the input
    if at_a is not None:
        # Each required artifact exactly at its path, a regular file: a folder of that name, or a
        # file below it, is not the artifact. The decision register alone may be a folder of
        # records, and then at least one regular file in it must enter the snapshot as a register.
        required = [("the state file", held.state), ("the facts ledger", lay["facts"]),
                    ("the owner questions", own(lay["owner_questions"]))]
        missing = [(what, p, "") for what, p in required if p not in at_a]
        if register not in at_a:
            inside = [x for x in at_a if x.startswith(register + "/")]
            if not inside:
                missing.append(("the decision register", register, ""))
            elif not any(classify(x) == "register" for x in inside):
                missing.append(("the decision register", register, " (the folder holds no file that enters the "
                                                                    "snapshot as a register)"))
        for what, p, more in missing:
            hint = " (use --facts PATH for another ledger)" if p == lay["facts"] else more
            out.append(Refusal(f"{p}@{g.name(a)}", "RS13", f"{what} is not a file at the input commit{hint}: the "
                                                            "snapshot is read from the commit, never the working "
                                                            "tree, and stage 4 needs it"))
        if not missing:
            checks.append(("RS13", "the state file, the decision register, the facts ledger and the owner questions "
                                   "are files at the input"))
        for p in sorted(at_a):
            c = classify(p)
            if c == "stage_4_work":
                out.append(Refusal(f"{p}@{g.name(a)}", "RS04", f"a stage {REPLAYED} output is at the input: the "
                                                                "boundary is named too late; name the last commit "
                                                                f"before stage {REPLAYED} began drafting"))
                late = True
            elif c == "bad_finding":
                bad_finding(p, a, "input")
            elif c == "other_type" and under(p, register):
                out.append(Refusal(f"{p}@{g.name(a)}", "RS28", f"the decision register ({register}) is, or holds, "
                                                                f"this file of the {OTHER[assessment]} type: the other "
                                                                "type's files never enter the snapshot; name the "
                                                                "engagement's own register"))
            elif c in LEFT_OUT_CLASSES:
                left_out.append((p, c, {}))
            else:
                extra = {}
                if c == "finding":
                    extra["id"] = FINDING.fullmatch(rel(p)[len(findings):]).group(1)
                    present.append(extra["id"])
                files.append([p, c, at_a[p], extra])
        if not late:
            checks.append(("RS04", f"no stage {REPLAYED} output at the input ({len(at_a)} files classified)"))

    # Before the original run there is no reference or attribution decision yet.
    if b is None:
        collisions([f[0] for f in files], "snapshot", out)
        return None, out

    # Each finding's creation commit, from the reference's first-parent history, which holds the
    # input's (the input is on it): the first commit where the path is present.
    created, history = {}, False
    if at_a is not None and at_b is not None:
        try:
            created = creation_commits(g, b, own(findings).rstrip("/"))
            history = True
        except HistoryError as e:
            out.append(Refusal("snapshot", "RS11", f"the history of the findings cannot be read: {e}"))

    def provenance(p, comb):
        """this type, the other type, unattributed, or single (an engagement of one type at the
        commit read). Raises HistoryError."""
        if not comb:
            return "single"
        c = created[p]
        mine, theirs = drafting(g, c), drafting(go, c)
        if mine != theirs:
            return assessment if mine else OTHER[assessment]
        return "unattributed"

    in_findings = [f for f in files if f[1] == "finding"]
    if at_a is not None and not comb_in:
        # An engagement of one type at the input: supplied is the person's declaration, never
        # presence alone (RS14 to RS16).
        for f in in_findings:
            f[1] = "supplied_finding"
            f[3].update({"creation_commit": created.get(f[0]), "provenance": "single"})
            input_class[f[0]] = "supplied_finding"
        sup = len(out)
        if declared is None and present:
            out.append(Refusal("snapshot", "RS14", f"findings are at the input ({', '.join(present)}) and --supplied "
                                                    "is not given: name the findings a person wrote before stage "
                                                    f"{REPLAYED}, or --supplied none"))
        elif declared is not None:
            for f in in_findings:
                if f[3]["id"] not in declared:
                    out.append(Refusal(f"{f[0]}@{g.name(a)}", "RS14", f"{f[3]['id']} is at the input but not declared "
                                                                       "supplied: a finding enters the snapshot only "
                                                                       "when the person names it; delete it from the "
                                                                       "input or name it"))
            for fid in declared:
                if fid not in present:
                    out.append(Refusal("snapshot", "RS15", f"--supplied names {fid}, which is not "
                                                            f"{own(findings)}{fid}.md at the input"))
            try:
                for f in in_findings:
                    if f[3]["id"] in declared:
                        for c, why in authored_during_stage_4(g, a, f[0]):
                            out.append(Refusal(f"{f[0]}@{g.name(c)}", "RS16",
                                               f"{f[3]['id']} is declared supplied but was changed at {g.name(c)}, "
                                               f"where {why}: a finding of a stage {REPLAYED} run is not a person's "
                                               "input"))
            except HistoryError as e:
                out.append(Refusal("snapshot", "RS11", f"the history of the findings cannot be read: {e}"))
        if len(out) == sup and declared is not None:
            checks.append(("RS14", f"the findings at the input are exactly those declared supplied "
                                   f"({', '.join(declared) or 'none'})"))
            checks.append(("RS16", f"no finding declared supplied was changed while stage {REPLAYED} had begun"))
        populations["supplied"] = [f[3]["id"] for f in in_findings if declared and f[3]["id"] in declared]
    elif at_a is not None and history:
        # A combined engagement at the input: provenance from the history, and a person's row in
        # the input attribution record where the history cannot settle it (RS24).
        unattributed = {}
        try:
            for f in in_findings:
                prov = provenance(f[0], True)
                f[3].update({"creation_commit": created[f[0]], "provenance": prov})
                if prov == "unattributed":
                    unattributed[f[3]["id"]] = created[f[0]]
        except HistoryError as e:
            # Nothing is classified from a provenance that could not be read.
            out.append(Refusal("snapshot", "RS11", f"the provenance of the findings cannot be read: {e}"))
            return None, out
        rel_record = attribution_input(assessment)
        where = os.path.join(store, *rel_record.split("/")) if store else rel_record
        # The folder the record is in is checked before the record is opened (RS17): a link is
        # never followed into another place.
        contained = attribution_folder_refusals(store, assessment) if store else []
        if contained:
            return None, out + contained
        rows, data, why = read_attribution(where) if store else (None, None, None)
        n = len(out)
        good = {}
        if why:
            out.append(Refusal(where, "RS24", f"the input attribution record cannot be used: {why}"))
        elif rows is not None:
            bad, good = attribution_refusals(rows, unattributed, set(present), where)
            out += bad
            frozen, unusable = other_attribution(held.root, assessment)
            out += unusable
            for fid, row in sorted(good.items()):
                t, which = frozen.get((fid, row["creation_commit"]), (None, None))
                if t is not None and t != row["type"]:
                    out.append(Refusal(where, "RS24", f"{fid} is attributed {row['type']} here and {t} in the "
                                                      f"{OTHER[assessment]} manifest's {which} attribution record: "
                                                      "both types' records must agree"))
        for fid, c in sorted(unattributed.items()):
            if fid not in good and not why:
                out.append(Refusal(where, "RS24", f"{fid} is unattributed at the input (created at {g.name(c)}, "
                                                  f"{c}, where both stage 4s or neither were drafting): write its row "
                                                  f"in {rel_record} beside the type's store folder (id, "
                                                  "creation_commit, type, reason, actor, date) before the snapshot"))
        if len(out) == n:
            checks.append(("RS24", f"every finding the history leaves unattributed at the input has its row "
                                   f"({', '.join(sorted(unattributed)) or 'none'})"))
            if data is not None:
                attribution = {"file": rel_record, "sha256": sha256(data),
                               "rows": [good[k] for k in sorted(good)]}
            for f in in_findings:
                fid, prov = f[3]["id"], f[3]["provenance"]
                if prov == "unattributed":
                    t = good[fid]["type"]
                    f[3]["attribution"] = {"record": "input", "type": t}
                    prov = t
                if prov == assessment:
                    f[1] = "supplied_finding"
                    populations["supplied"].append(fid)
                elif prov == OTHER[assessment]:
                    f[1] = "context_finding"
                    populations["context"].append(fid)
                else:
                    f[1] = "unattributed_finding"
                    populations["unresolved"].append(fid)
                input_class[f[0]] = f[1]
    if at_b is not None:
        for p in sorted(at_b):
            r = rel(p)
            if r is None or not r.startswith(findings) or empty_marker(at_b, p):
                continue
            m = FINDING.fullmatch(r[len(findings):])
            if not m:
                bad_finding(p, b, "reference")
                continue
            fid = m.group(1)
            extra = {"id": fid}
            if p in input_class:
                # A finding present at the input keeps the identity the input gave it.
                src = next(f[3] for f in files if f[0] == p)
                extra.update({k: src[k] for k in ("creation_commit", "provenance", "attribution") if k in src})
                if input_class[p] == "supplied_finding":
                    extra["supplied"] = True
                    reference.append([p, REFERENCE_CLASS, at_b[p], extra])
                else:
                    ref_left_out.append((p, input_class[p], extra))
                continue
            if p not in created:
                continue  # the history could not be read: refused above (RS11)
            try:
                prov = provenance(p, comb_ref)
            except HistoryError as e:
                out.append(Refusal("snapshot", "RS11", f"the provenance of {fid} cannot be read: {e}"))
                continue
            extra.update({"creation_commit": created[p], "provenance": prov})
            if prov in ("single", assessment):
                extra["supplied"] = fid in (declared or []) if prov == "single" else False
                reference.append([p, REFERENCE_CLASS, at_b[p], extra])
            elif prov == "unattributed":
                extra["supplied"] = False
                reference.append([p, "unattributed_finding", at_b[p], extra])
            else:
                ref_left_out.append((p, "other_type", extra))
    if at_a is not None and at_b is not None:
        for rule, what in (("RS01", "no unsafe path"), ("RS02", "no symbolic link"), ("RS03", "no submodule")):
            if rule not in unsafe_found:
                checks.append((rule, f"{what} in either tree ({len(at_a)} and {len(at_b)} files read)"))
        if not any(x.rule == "RS19" for x in out):
            checks.append(("RS19", f"every file under {findings} is named F-NNN.md or is an empty .gitkeep"))
        clash = collisions([f[0] for f in files], "snapshot", out)
        clash = collisions([f[0] for f in reference], "reference", out) or clash
        if not clash:
            checks.append(("RS06", "no two paths to be written differ only in case or Unicode form"))
    if out:
        return None, out
    try:
        for f in files + reference:
            f[2] = g.blob(f[2])
    except HistoryError as e:
        return None, [Refusal("snapshot", "RS11", f"a file cannot be read at its commit: {e}")]
    notes = own(posixpath.join(lay["type_folder"], "stage-4-notes.md"))
    try:
        ids = catalogue_ids(g.blob(at_b[notes]))
    except (HistoryError, KeyError, ValueError):
        return None, [Refusal(f"{notes}@{g.name(b)}", "RS32", SNAPSHOT_RULES["RS32"])]
    evidence = yaml.safe_dump({"version": 1, "assessment": assessment, "stage": REPLAYED,
                               "source_commit": b, "evidence_ids": ids}, sort_keys=False).encode()
    return Snapshot(files, reference, left_out, ref_left_out, populations, attribution, (comb_in, comb_ref),
                    assessment, sorted(checks), evidence), []


def real_folders(base, rel):
    """The folders from base down to base/rel, each checked with lstat: a real folder, never a
    symbolic link. [the first that is not], or []. base itself is canonical already."""
    path = base
    for part in [x for x in rel.split("/") if x]:
        path = os.path.join(path, part)
        try:
            st = os.lstat(path)
        except FileNotFoundError:
            return [f"{path} does not exist"]
        except OSError as e:
            return [f"{path} cannot be checked ({e.strerror})"]
        if stat.S_ISLNK(st.st_mode):
            return [f"{path} is a symbolic link"]
        if not stat.S_ISDIR(st.st_mode):
            return [f"{path} is not a folder"]
    return []


# Opening relative to a folder already open, never following a link, on this system: without it a
# folder on the way could be swapped for a link between the check and the open, so nothing is read.
DIR_FD = (hasattr(os, "O_NOFOLLOW") and hasattr(os, "O_DIRECTORY") and hasattr(os, "O_NONBLOCK")
          and os.open in os.supports_dir_fd and os.stat in os.supports_dir_fd and os.scandir in os.supports_fd)
FOLDER_FLAGS = os.O_RDONLY | getattr(os, "O_DIRECTORY", 0) | getattr(os, "O_NOFOLLOW", 0)


def entry_why(name, dir_fd, e):
    """Why the entry name in the folder dir_fd could not be opened (e): it does not exist, is a
    symbolic link, is not a folder, or the error."""
    if isinstance(e, FileNotFoundError):
        return "does not exist"
    try:
        st = os.stat(name, dir_fd=dir_fd, follow_symlinks=False)
    except FileNotFoundError:
        return "does not exist"
    except OSError:
        return f"cannot be opened ({e.strerror or e})"
    if stat.S_ISLNK(st.st_mode):
        return "is a symbolic link"
    if not stat.S_ISDIR(st.st_mode):
        return "is not a folder"
    return f"cannot be opened ({e.strerror or e})"


CHANGED = "changed while it was checked (another folder is there now)"


class Refused(Exception):
    """A check that refuses and ends the step it is in."""
    def __init__(self, refusal):
        super().__init__(str(refusal))
        self.refusal = refusal


def open_folder(name, dir_fd, path, seen=None, ident=None):
    """The folder name, opened from the folder dir_fd (None: name is a path, the canonical base)
    with O_NOFOLLOW and O_DIRECTORY, never through a symbolic link: (descriptor, None) or (None,
    why). path is its full path, the key of seen ({path: (device, inode)}): a folder seen before
    must be that one (another refuses, CHANGED), one not seen is recorded; ident, when given, is
    what a check of the entry found. The descriptor is closed on every refusal."""
    try:
        fd = os.open(name, FOLDER_FLAGS, dir_fd=dir_fd)
    except OSError as e:
        return None, f"{path} {entry_why(name, dir_fd, e)}"
    try:
        st = os.fstat(fd)
    except OSError as e:
        os.close(fd)
        return None, f"{path} cannot be checked ({e.strerror or e})"
    now = (st.st_dev, st.st_ino)
    if (ident is not None and ident != now) or (seen is not None and seen.setdefault(path, now) != now):
        os.close(fd)
        return None, f"{path} {CHANGED}"
    return fd, None


def open_folders(base, rel, seen=None):
    """base, then each folder of rel below it, each opened from the one before it (open_folder()),
    never through a symbolic link: (a descriptor of the last, None) or (None, why). seen holds
    the folders checked before, from verify's publication check on: each must still be the one
    checked. Where the system cannot open this way nothing is opened (why)."""
    if not DIR_FD:
        return None, ("this system cannot open a folder without following a symbolic link (O_NOFOLLOW, "
                      "O_DIRECTORY and dir_fd), so nothing is read")
    fd, why = open_folder(base, None, base, seen)
    path = base
    for part in [x for x in rel.split("/") if x]:
        if why:
            break
        path = os.path.join(path, part)
        child, why = open_folder(part, fd, path, seen)
        os.close(fd)
        fd = child
    return (None, why) if why else (fd, None)


def entry_in(dir_fd, name):
    """The entry name in the folder dir_fd, checked without following a link: ((device, inode,
    mode) or None when confirmed absent, None) or (None, why it cannot be checked)."""
    try:
        st = os.stat(name, dir_fd=dir_fd, follow_symlinks=False)
    except FileNotFoundError:
        return None, None
    except OSError as e:
        return None, f"whether it is there cannot be checked ({e.strerror or e}): never taken for absent"
    return (st.st_dev, st.st_ino, st.st_mode), None


def sub_folder(dir_fd, name, path, seen):
    """The folder name in dir_fd, when there: (descriptor, None), (None, None) when confirmed
    absent, or (None, why): a link, not a folder, unchecked, or not the folder its check found."""
    got, why = entry_in(dir_fd, name)
    if why or got is None:
        return None, why and f"{path}: {why}"
    if stat.S_ISLNK(got[2]):
        return None, f"{path} is a symbolic link"
    if not stat.S_ISDIR(got[2]):
        return None, f"{path} is not a folder"
    return open_folder(name, dir_fd, path, seen, got[:2])


def type_dirs(store, root, assessment):
    """The type's folder in the store and under replay/ (the store and replay/ themselves for
    observability)."""
    sub = TYPE_DIRS[assessment]
    return (os.path.join(store, sub) if sub else store,
            os.path.join(root, "replay", sub) if sub else os.path.join(root, "replay"))


def leftovers(store, root, assessment):
    """Temporary files and folders an interrupted snapshot of the type left, in the type's folder
    in the store and under replay/: (found, problems). A folder confirmed not found holds none; one
    that cannot be listed (an access error, not a folder) is a problem, never taken for empty."""
    found, problems = [], []
    for top, prefix in zip(type_dirs(store, root, assessment), (f".{STORE_STAGE}.", ".manifest.")):
        try:
            names = os.listdir(top)
        except FileNotFoundError:
            continue
        except OSError as e:
            problems.append(f"{top} cannot be listed ({e.strerror or e})")
            continue
        found += [os.path.join(top, n) for n in sorted(names) if n.startswith(prefix) and n.endswith(".partial")]
    return found, problems


def store_refusals(store, root, assessment=DEFAULT_TYPE):
    """RS08 to RS10, RS17, RS18: where the type's snapshot is published. A second snapshot of the
    type refuses: what was written once is what verify, eligibility and every run read; the
    person deletes it, under the leave, before writing another. A publication left half-way
    refuses too, naming what to delete. The other type's folder is never looked at."""
    out = []
    if not os.path.isdir(store):
        out.append(Refusal("snapshot", "RS08", f"the store {store} is not an existing folder: the approved store is "
                                                "made as the leave names it, never by the tool"))
        return out
    manifest_rel = MANIFESTS[assessment]
    folder = os.path.join(store, *store_folder(assessment).split("/"))
    target = os.path.join(root, *manifest_rel.split("/"))
    for why in real_folders(root, "replay"):
        out.append(Refusal("snapshot", "RS17", f"{why}: the manifest is written in the engagement repository's own "
                                                "replay/ folder, never through a link"))
    sub = TYPE_DIRS[assessment]
    if sub:
        for base, what in ((os.path.join(root, "replay"), "the manifest"), (store, "the snapshot")):
            if os.path.lexists(os.path.join(base, sub)):
                for why in real_folders(base, sub):
                    out.append(Refusal("snapshot", "RS17", f"{why}: {what} of the {assessment} type is written in a "
                                                            "real folder, never through a link"))
    has_folder, has_manifest = os.path.lexists(folder), os.path.lexists(target)
    if has_folder:
        out.append(Refusal("snapshot", "RS09", f"the store already holds {folder}: a snapshot is written once; to "
                                                "write another, delete it and the manifest, under the leave"))
    if has_manifest:
        out.append(Refusal("snapshot", "RS10", f"{manifest_rel} already exists in the engagement repository: a "
                                                "snapshot is written once; to write another, delete it and the "
                                                f"store's {store_folder(assessment)} folder, under the leave"))
    marker = os.path.lexists(os.path.join(folder, INCOMPLETE))
    rest, unlisted = leftovers(store, root, assessment)
    for why in unlisted:
        out.append(Refusal("snapshot", "RS18", f"{why}: whether an earlier snapshot was left incomplete cannot be "
                                                "checked, so it is not taken for complete"))
    if marker or has_folder != has_manifest or rest:
        what = [p for p, there in ((folder, has_folder), (target, has_manifest)) if there] + rest
        out.append(Refusal("snapshot", "RS18", "an earlier snapshot was left incomplete "
                                                f"({'its marker is still in place' if marker else 'only part of it is there'}): "
                                                f"delete {', '.join(what)} under the leave, then write it again"))
    return out


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def manifest(held, retention, snap, today, facts=None):
    """The manifest as a mapping (version 3): paths, classes, SHA-256 and source commits, both
    commits and reasons, the input's populations and attribution, each finding's original id,
    creation commit and provenance, the checks that held. Never a file's content."""
    def entry(f, commit):
        path, cls, data, extra = f
        e = {"path": path, "class": cls}
        e.update(extra)
        e.update({"sha256": sha256(data), "commit": commit})
        return e

    def listed(x):
        path, cls, extra = x
        e = {"path": path, "class": cls}
        e.update(extra)
        return e
    folder = store_folder(snap.assessment)
    return {
        "manifest": MANIFEST_VERSION,
        "stage": REPLAYED,
        "assessment": snap.assessment,
        "written_on": (today or today_utc()).isoformat(),
        "decision_ref": retention.record["decision_ref"].strip(),
        "state": held.state,
        **({"facts": facts} if facts and facts != "facts.md" else {}),
        "combined": {"input": snap.combined[0], "reference": snap.combined[1]},
        "input": {"commit": held.input, "reason": held.reason_input,
                  "supplied_by": snap.populations["supplied_by"], "supplied": list(snap.supplied),
                  "context": list(snap.populations["context"]), "unresolved": list(snap.populations["unresolved"]),
                  "attribution": snap.attribution},
        "reference": {"commit": held.reference, "reason": held.reason_reference},
        "checks": [{"rule": r, "held": w} for r, w in held.checks + snap.checks],
        "snapshot": {"folder": f"{folder}/{SNAPSHOT_DIR}",
                     "files": [entry(f, held.input) for f in snap.files]},
        "reference_evidence": {"path": f"{folder}/{REFERENCE_EVIDENCE}", "sha256": sha256(snap.evidence),
                               "source_commit": held.reference},
        "reference_findings": {"folder": f"{folder}/{REFERENCE_DIR}",
                               "files": [entry(f, held.reference) for f in snap.reference],
                               "left_out": [listed(x) for x in snap.ref_left_out]},
        "left_out": [listed(x) for x in snap.left_out],
    }


MANIFEST_HEAD = ("# Replay manifest, written once by tools/replay.py snapshot (tools/replay.md, \"Snapshot\").\n"
                 "# Paths, classes, SHA-256 and source commits of the files in the store; no file content.\n")


def read_manifest(root, assessment, path=None, seen=None):
    """The type's manifest for a consuming command (verify, eligibility, prepare, preflight,
    collect, group, report): (the manifest or None, refusals). path is the manifest from the
    root, the type's own by default. It refuses a manifest it cannot read (RM01), one that is not
    version 3 (RM02: a legacy manifest is never migrated; snapshot again), one whose assessment
    is not the command's (RM03) or not the type whose folder it was read from (RM04), or whose
    store folders or input attribution record are not its type's (RM05), or that is not a whole
    record of its form (RM06, manifest_refusals(), checked once RM02 to RM05 hold), the frozen
    eligibility sheet and reference attribution record (story 2.4) included; its folder and
    file are never read through a link (RM01). seen ({path: (device, inode)}) holds what verify's
    publication check found: each folder on the way, and the manifest file, must still be that one
    (RM09), so the manifest read is the one checked."""
    if assessment not in TYPES:
        raise ValueError(f"assessment is one of {', '.join(TYPES)}, not {assessment!r}")
    rel = path or MANIFESTS[assessment]
    where = os.path.join(root, *rel.split("/"))
    # Each folder on the way is opened from the one before it (open_folders()), and the file from
    # the last, never through a link; the file read is the one checked (device and inode).
    fd, why = open_folders(root, posixpath.dirname(rel), seen)
    if why:
        return None, [Refusal(where, "RM09" if why.endswith(CHANGED) else "RM01",
                              f"the manifest cannot be read: {why}; it is read in the engagement repository's own "
                              "replay/ folder, never through a link")]
    name = posixpath.basename(rel)
    try:
        st = os.stat(name, dir_fd=fd, follow_symlinks=False)
        if stat.S_ISLNK(st.st_mode) or not stat.S_ISREG(st.st_mode):
            return None, [Refusal(where, "RM01", "the manifest is not a regular file (a symbolic link is never "
                                                 "followed)")]
        if seen is not None and seen.get(where, (st.st_dev, st.st_ino)) != (st.st_dev, st.st_ino):
            return None, [Refusal(where, "RM09", "the manifest is not the file the publication check found there "
                                                 "(another file is there now)")]
        ffd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
        with os.fdopen(ffd, encoding="utf-8") as f:
            now = os.fstat(f.fileno())
            if not stat.S_ISREG(now.st_mode) or (now.st_dev, now.st_ino) != (st.st_dev, st.st_ino):
                return None, [Refusal(where, "RM01", "the manifest changed while it was read (another file is "
                                                     "there now)")]
            m = yaml.load(f.read(), Loader=Loader)
    except (OSError, UnicodeError) as e:
        return None, [Refusal(where, "RM01", f"the manifest cannot be read: {e}")]
    except (yaml.YAMLError, ValueError, TypeError, AttributeError, OverflowError) as e:
        return None, [Refusal(where, "RM01", f"the manifest is not YAML: {(str(e).splitlines() or [type(e).__name__])[0]}")]
    finally:
        os.close(fd)
    if not isinstance(m, dict):
        return None, [Refusal(where, "RM01", "the manifest is not a mapping")]
    out = []
    if not (type(m.get("manifest")) is int and m.get("manifest") == MANIFEST_VERSION):
        out.append(Refusal(where, "RM02", f"the manifest is version {m.get('manifest')!r}, not {MANIFEST_VERSION}: a "
                                          "legacy manifest cannot prove reference evidence and is never migrated; "
                                          "delete it and its store folder under the leave, "
                                          "then snapshot again"))
    if m.get("assessment") != assessment:
        out.append(Refusal(where, "RM03", f"the manifest's assessment is {m.get('assessment')!r}, not {assessment}, "
                                          "the command's (--assessment)"))
    folder = next((t for t, p in MANIFESTS.items() if p == rel), None)
    if folder is None or m.get("assessment") != folder:
        out.append(Refusal(where, "RM04", f"the manifest's assessment is {m.get('assessment')!r}, but {rel} is "
                                          f"{'no type' if folder is None else folder}'s manifest "
                                          f"({', '.join(f'{p} for {t}' for t, p in MANIFESTS.items())})"))
    # The store folders it names are the requested type's, before a consumer opens them.
    for part, sub in (("snapshot", SNAPSHOT_DIR), ("reference_findings", REFERENCE_DIR)):
        want = f"{store_folder(assessment)}/{sub}"
        got = m.get(part, {}).get("folder") if isinstance(m.get(part), dict) else None
        if got != want:
            out.append(Refusal(where, "RM05", f"{part}.folder is {got!r}, not {want}, the {assessment} type's "
                                              "store folder"))
    inp = m.get("input")
    att = inp.get("attribution") if isinstance(inp, dict) else None
    if isinstance(att, dict) and "file" in att and att["file"] != attribution_input(assessment):
        out.append(Refusal(where, "RM05", f"input attribution file is {att['file']!r}, not "
                                          f"{attribution_input(assessment)}, the {assessment} type's record in the "
                                          "store"))
    fz = m.get("frozen")
    for part, want in (("sheet", sheet_path(assessment)), ("attribution", attribution_reference(assessment))):
        doc = fz.get(part) if isinstance(fz, dict) else None
        if isinstance(doc, dict) and "file" in doc and doc["file"] != want:
            out.append(Refusal(where, "RM05", f"frozen {part} file is {doc['file']!r}, not {want}, the {assessment} "
                                              "type's in the store"))
    if not out:
        # The whole record, once its version, type and folders are the requested ones: a
        # consumer never reads a field the form does not define, a value of the wrong type
        # coerced, or a stored path outside its folder.
        out = [Refusal(where, rule, msg) for rule, msg in manifest_refusals(m, assessment)]
    return (None, out) if out else (m, [])


SHA256 = re.compile(r"[0-9a-f]{64}")
CHECK_RULE = re.compile(r"R[BS][0-9]{2}")
FINDING_CLASSES = ("supplied_finding", "context_finding", "unattributed_finding")
# The manifest's form, version 3, as schemas/replay-manifest.schema.yml gives it: each record's
# required fields, then the fields it may also have. Nothing else is a field.
MANIFEST_FIELDS = ("manifest", "stage", "assessment", "written_on", "decision_ref", "state", "combined", "input",
                   "reference", "reference_evidence", "checks", "snapshot", "reference_findings", "left_out")
INPUT_FIELDS = ("commit", "reason", "supplied_by", "supplied", "context", "unresolved", "attribution")
ENTRY_FORMS = {  # part: (required, optional, classes)
    "snapshot.files": (("path", "class", "sha256", "commit"), ("id", "creation_commit", "provenance", "attribution"),
                       SNAPSHOT_CLASSES),
    "reference_findings.files": (("path", "class", "id", "supplied", "creation_commit", "provenance", "sha256",
                                  "commit"), ("attribution",), REFERENCE_CLASSES),
    "reference_findings.left_out": (("path", "class", "id", "creation_commit", "provenance"), ("attribution",),
                                    REFERENCE_LEFT_OUT_CLASSES),
    "left_out": (("path", "class"), (), LEFT_OUT_CLASSES),
}


def is_git_path(v):
    """A path as the manifest may name one: text that unsafe() accepts (relative, no empty, . or ..
    component, no .git, no control character, no backslash)."""
    if not isinstance(v, str):
        return False
    try:
        return unsafe(v.encode("utf-8"))[1] is None
    except UnicodeError:
        return False


def fields_refusals(doc, label, required, optional=()):
    """[messages] when doc is not a mapping of exactly the required fields and some optional ones."""
    if not isinstance(doc, dict):
        return [f"{label} is not a mapping of {', '.join(required)}"]
    out = [f"{label} has no {k}" for k in required if k not in doc]
    out += [f"{label}: {k!r} is not one of its fields ({', '.join(required + optional)})" for k in doc
            if k not in required + optional]
    return out


def attribution_record_refusals(att, assessment, say):
    """The input attribution of a manifest of the type, checked whole, as the schema has it:
    [(rule, message)], ({id: row} or None). null (no record read), or a mapping of exactly file
    (the type's record, which read_manifest() has checked before, RM05), sha256 (64 lowercase hex) and rows, each row as
    attribution_row() checks an input record's, with a full creation commit, a date written as
    text, and one row per finding."""
    if att is None:
        return [], {}
    fields = ("file", "sha256", "rows")
    if not isinstance(att, dict):
        return [("RM06", f"{say} is neither null nor a mapping of {', '.join(fields)}")], None
    out = [("RM06", f"{say} has no {k}") for k in fields if k not in att]
    out += [("RM06", f"{say}: {k!r} is not one of its fields ({', '.join(fields)})") for k in att if k not in fields]
    if "sha256" in att and not (isinstance(att["sha256"], str) and SHA256.fullmatch(att["sha256"])):
        out.append(("RM06", f"{say}: sha256 is not a 64-character lowercase hex hash"))
    rows = att.get("rows")
    if "rows" in att and not isinstance(rows, list):
        out.append(("RM06", f"{say}: rows is not a list"))
    good = {}
    for i, r in enumerate(rows if isinstance(rows, list) else [], 1):
        bad, ok = attribution_row(r, f"{say}, row {i}", "")
        out += [("RM06", b.message) for b in bad]
        if ok is None:
            continue
        if not (isinstance(r["creation_commit"], str) and COMMIT_ID.fullmatch(r["creation_commit"])):
            out.append(("RM06", f"{say}, row {i} ({ok['id']}): creation_commit is not a full commit id"))
        elif not isinstance(r["date"], str) or r["id"] != ok["id"]:
            out.append(("RM06", f"{say}, row {i} ({ok['id']}): id and date are written as text, exactly"))
        elif ok["id"] in good:
            out.append(("RM06", f"{say} gives {ok['id']} more than one row"))
        else:
            good[ok["id"]] = ok
    return out, (None if out else good)


def manifest_refusals(m, assessment):
    """RM06: the manifest checked whole against its
    form, version 3 (schemas/replay-manifest.schema.yml), and the invariants snapshot writes it
    with. [(rule, message)]. A value of the wrong type is refused, never coerced: the text "true"
    is not a boolean, 2.0 not a version, a date YAML read unquoted not text.
    - Every record has exactly its fields; every path is a safe git path, every commit a full id,
      every sha256 64 lowercase hex characters, every id F-NNN, every class and provenance one of
      the form's.
    - Each stored file was read at its boundary: snapshot files at the input commit, reference
      files at the reference commit, which differ.
    - Each path is listed once at its boundary (snapshot files and left_out at the input;
      reference files and their left_out at the reference), and two stored paths never differ
      only in case or Unicode form, which one store could not hold apart.
    - A finding entry has its id (the file's name), creation commit and provenance; another file
      has none. Each finding id is listed once at its boundary.
    - The input's populations are its snapshot classes: supplied the supplied_finding ids,
      context the context_finding ids, unresolved the unattributed_finding ids; a reference
      finding is supplied exactly when its id is.
    - Once every record's form holds: each boundary as its combined flag allows, each finding's
      identity across the boundaries, and the input attribution's rows one to one with the
      findings the history leaves unattributed (boundary_refusals())."""
    out = []

    def bad(msg):
        out.append(("RM06", msg))

    for msg in fields_refusals(m, "the manifest", MANIFEST_FIELDS, ("frozen", "facts")):
        bad(msg)
    if not (type(m.get("stage")) is int and m.get("stage") == REPLAYED):
        bad(f"stage is {m.get('stage')!r}, not {REPLAYED}")
    w = m.get("written_on")
    if not (isinstance(w, str) and as_day(w) is not None):
        bad(f"written_on is {w!r}, not a date written as text YYYY-MM-DD")
    if not (is_text(m.get("decision_ref")) and not holds_malformed(m.get("decision_ref"))):
        bad("decision_ref is not text")
    if not is_git_path(m.get("state")):
        bad(f"state is {m.get('state')!r}, not a safe path from the repository root")
    comb = m.get("combined")
    combined = (False, False)
    msgs = fields_refusals(comb, "combined", ("input", "reference"))
    if not msgs and not all(type(comb[k]) is bool for k in ("input", "reference")):
        msgs = [f"combined is {comb!r}: input and reference are each true or false, never text"]
    for msg in msgs:
        bad(msg)
    if not msgs:
        combined = (comb["input"], comb["reference"])
    inp = m.get("input")
    for msg in fields_refusals(inp, "input", INPUT_FIELDS):
        bad(msg)
    inp = inp if isinstance(inp, dict) else {}
    ref = m.get("reference")
    for msg in fields_refusals(ref, "reference", ("commit", "reason")):
        bad(msg)
    ref = ref if isinstance(ref, dict) else {}
    index = m.get("reference_evidence")
    for msg in fields_refusals(index, "reference_evidence", ("path", "sha256", "source_commit")):
        bad(msg)
    if isinstance(index, dict):
        if index.get("path") != f"{store_folder(assessment)}/{REFERENCE_EVIDENCE}":
            bad("reference_evidence.path is not the type's index")
        if index.get("source_commit") != ref.get("commit"):
            bad("reference_evidence.source_commit differs from reference.commit")
        if not isinstance(index.get("sha256"), str) or not SHA256.fullmatch(index["sha256"]):
            bad("reference_evidence.sha256 is not a SHA-256")
    commits = {}
    for label, doc in (("input", inp), ("reference", ref)):
        c = doc.get("commit")
        if not (isinstance(c, str) and COMMIT_ID.fullmatch(c)):
            bad(f"{label}.commit is {c!r}, not a full commit id")
        else:
            commits[label] = c
        if not is_text(doc.get("reason")):
            bad(f"{label}.reason is not text")
    if len(commits) == 2 and commits["input"] == commits["reference"]:
        bad("input.commit and reference.commit are the same commit")
    if inp.get("supplied_by") not in ("declaration", "provenance") or not isinstance(inp.get("supplied_by"), str):
        bad(f"input.supplied_by is {inp.get('supplied_by')!r}, not declaration or provenance")
    pops = {}
    for k in ("supplied", "context", "unresolved"):
        v = inp.get(k)
        if not (isinstance(v, list) and all(isinstance(x, str) and FINDING_ID.fullmatch(x) for x in v)):
            bad(f"input.{k} is not a list of finding ids F-NNN")
        elif len(set(v)) != len(v):
            bad(f"input.{k} lists an id more than once")
        else:
            pops[k] = set(v)
    if "attribution" not in inp:
        bad("input attribution is missing: it is null or the record's file, sha256 and rows")
        rows = None
    else:
        msgs, rows = attribution_record_refusals(inp["attribution"], assessment, "input attribution")
        out.extend(msgs)
    frozen_rows = None
    if "frozen" in m:
        msgs, frozen_rows = frozen_refusals(m["frozen"], assessment)
        out.extend(msgs)
    checks = m.get("checks")
    if not (isinstance(checks, list) and checks):
        bad("checks is not a list of the checks that held, at least one")
    else:
        for i, c in enumerate(checks, 1):
            msgs = fields_refusals(c, f"checks[{i}]", ("rule", "held"))
            if not msgs and not (isinstance(c["rule"], str) and CHECK_RULE.fullmatch(c["rule"]) and is_text(c["held"])):
                msgs = [f"checks[{i}] is not a rule RB or RS with text"]
            for msg in msgs:
                bad(msg)

    def entries(part):
        top, _, key = part.rpartition(".")
        doc = m.get(top) if top else m
        v = doc.get(key) if isinstance(doc, dict) else None
        if not isinstance(v, list):
            bad(f"{part} is not a list")
            return []
        return v
    for part, fields in (("snapshot", ("folder", "files")), ("reference_findings", ("folder", "files", "left_out"))):
        for msg in fields_refusals(m.get(part), part, fields):
            bad(msg)
    good = {}
    for part, (required, optional, classes) in ENTRY_FORMS.items():
        good[part] = []
        for i, e in enumerate(entries(part), 1):
            label = f"{part}[{i}]" + (f" ({e['path']})" if isinstance(e, dict) and is_git_path(e.get("path")) else "")
            msgs = fields_refusals(e, label, required, optional)
            if msgs:
                for msg in msgs:
                    bad(msg)
                continue
            n = len(out)
            if not is_git_path(e["path"]):
                bad(f"{label}: path {e['path']!r} is not a safe path from the repository root")
            if not (isinstance(e["class"], str) and e["class"] in classes):
                bad(f"{label}: class {e['class']!r} is not one of {', '.join(classes)}")
            if "sha256" in e and not (isinstance(e["sha256"], str) and SHA256.fullmatch(e["sha256"])):
                bad(f"{label}: sha256 is not a 64-character lowercase hex hash")
            for k in ("commit", "creation_commit"):
                if k in e and not (isinstance(e[k], str) and COMMIT_ID.fullmatch(e[k])):
                    bad(f"{label}: {k} is not a full commit id")
            if "id" in e and not (isinstance(e["id"], str) and FINDING_ID.fullmatch(e["id"])):
                bad(f"{label}: id {e['id']!r} is not a finding id F-NNN")
            if "provenance" in e and not (isinstance(e["provenance"], str) and e["provenance"] in PROVENANCES):
                bad(f"{label}: provenance {e['provenance']!r} is not one of {', '.join(PROVENANCES)}")
            if "supplied" in e and type(e["supplied"]) is not bool:
                bad(f"{label}: supplied is {e['supplied']!r}, not true or false")
            if "attribution" in e:
                for msg in fields_refusals(e["attribution"], f"{label}: attribution", ("record", "type")):
                    bad(msg)
                a = e["attribution"]
                if isinstance(a, dict) and set(a) == {"record", "type"} and not (
                        a["record"] == "input" and isinstance(a["type"], str) and a["type"] in ATTRIBUTION_TYPES):
                    bad(f"{label}: attribution is {a!r}: record input, type one of {', '.join(ATTRIBUTION_TYPES)}")
            if len(out) == n:
                good[part].append((label, e))
    snap, refs = good["snapshot.files"], good["reference_findings.files"]
    # Standard v3 ledgers keep their register class. A custom path and the
    # dedicated entry must identify each other, even with a custom --decisions.
    ledgers = [e["path"] for _, e in snap if e["class"] == "facts_ledger"]
    default_ledger = any(e["path"] == "facts.md" and e["class"] == "register" for _, e in snap)
    if "facts" in m:
        if (default_ledger or ledgers != [m["facts"]] or m["facts"] == "facts.md"
                or not is_git_path(m.get("state")) or not facts_allowed(m["facts"], m["state"], assessment)):
            bad("facts must name the unique custom facts ledger")
    elif ledgers or not default_ledger:
        bad("facts must name a custom ledger when the default facts register is absent")
    for label, e in snap:
        if "input" in commits and e["commit"] != commits["input"]:
            bad(f"{label}: commit {e['commit']} is not the input commit: a snapshot file is read at the input")
    for label, e in refs:
        if "reference" in commits and e["commit"] != commits["reference"]:
            bad(f"{label}: commit {e['commit']} is not the reference commit: a reference file is read there")
    for at, parts in (("the input", ("snapshot.files", "left_out")),
                      ("the reference", ("reference_findings.files", "reference_findings.left_out"))):
        seen = {}
        for part in parts:
            for label, e in good[part]:
                if e["path"] in seen:
                    bad(f"{label}: {e['path']} is listed at {at} already, in {seen[e['path']]}: each file once")
                seen.setdefault(e["path"], label)
        ids = {}
        for part in parts:
            for label, e in good[part]:
                if "id" in e:
                    if e["id"] in ids:
                        bad(f"{label}: {e['id']} is listed at {at} already, in {ids[e['id']]}: each finding once")
                    ids.setdefault(e["id"], label)
    for part in ("snapshot.files", "reference_findings.files"):
        folded = {}
        for label, e in good[part]:
            k = unicodedata.normalize("NFC", e["path"]).casefold()
            if k in folded and folded[k] != e["path"]:
                bad(f"{label}: {e['path']} and {folded[k]} differ only in case or Unicode form: one store cannot "
                    "hold both")
            folded.setdefault(k, e["path"])
    finding_parts = ("reference_findings.files", "reference_findings.left_out")
    for part in ("snapshot.files",) + finding_parts:
        for label, e in good[part]:
            finding = part in finding_parts or e["class"] in FINDING_CLASSES
            if finding:
                missing = [k for k in ("id", "creation_commit", "provenance") if k not in e]
                if missing:
                    bad(f"{label}: a finding has {', '.join(missing)} too")
                elif posixpath.basename(e["path"]) != f"{e['id']}.md":
                    bad(f"{label}: id {e['id']} is not the file's name")
            elif any(k in e for k in ("id", "creation_commit", "provenance", "attribution")):
                bad(f"{label}: only a finding has an id, a creation commit, a provenance or an attribution")
    by_class = {c: {e.get("id") for _, e in snap if e["class"] == c} for c in FINDING_CLASSES}
    for k, c in (("supplied", "supplied_finding"), ("context", "context_finding"), ("unresolved", "unattributed_finding")):
        if k in pops and pops[k] != by_class[c]:
            bad(f"input.{k} ({', '.join(sorted(pops[k])) or 'none'}) is not the snapshot's {c} ids "
                f"({', '.join(sorted(x for x in by_class[c] if x)) or 'none'})")
    for label, e in refs:
        if "supplied" in pops and e["supplied"] != (e["id"] in pops["supplied"]):
            bad(f"{label}: supplied is {e['supplied']}, but {e['id']} is {'' if e['id'] in pops['supplied'] else 'not '}"
                "in input.supplied")
    if out:
        return out  # the relationships are read from records whose form holds
    return boundary_refusals(m, assessment, combined, good, rows) + frozen_relation_refusals(m, combined, frozen_rows)


def frozen_refusals(fz, assessment):
    """The freeze a first prepare writes into the manifest (story 2.4), checked whole:
    [(rule, message)], ({id: row} or None). A mapping of exactly date (the UTC date of the first
    prepare, as text), sheet (exactly file, the type's sheet, which read_manifest() has checked
    before, RM05, and sha256) and attribution (null, or the reference attribution record as
    attribution_record_refusals() checks an input record's: file, sha256 and rows)."""
    msgs = [("RM06", m_) for m_ in fields_refusals(fz, "frozen", FROZEN_FIELDS)]
    if msgs:
        return msgs, None
    out = []
    if not (isinstance(fz["date"], str) and as_day(fz["date"]) is not None):
        out.append(("RM06", f"frozen.date is {fz['date']!r}, not a date written as text YYYY-MM-DD"))
    sheet = fz["sheet"]
    msgs = fields_refusals(sheet, "frozen.sheet", ("file", "sha256"))
    out += [("RM06", m_) for m_ in msgs]
    if not msgs and not (isinstance(sheet["sha256"], str) and SHA256.fullmatch(sheet["sha256"])):
        out.append(("RM06", "frozen.sheet: sha256 is not a 64-character lowercase hex hash"))
    msgs, rows = attribution_record_refusals(fz["attribution"], assessment, "frozen reference attribution")
    out += msgs
    return out, (None if out else rows)


def frozen_relation_refusals(m, combined, rows):
    """RM06: the frozen reference attribution, one to one with the manifest's findings. A reference
    of one type (combined.reference false) has none (null); a combined one has the record, whose
    rows are exactly the unattributed reference candidates (reference_findings.files of class
    unattributed_finding), each with the candidate's creation commit. [(rule, message)]."""
    fz = m.get("frozen")
    if fz is None:
        return []
    out = []
    att = fz["attribution"]
    if not combined[1]:
        if att is not None:
            out.append(("RM06", "frozen reference attribution is a record, but the reference is of one type "
                                "(combined.reference false): only a combined reference's unattributed findings "
                                "take rows"))
        return out
    if att is None:
        return [("RM06", "frozen reference attribution is null, but the reference is combined (combined.reference "
                         "true): the record is frozen with the sheet")]
    cands = {e["id"]: e for e in m["reference_findings"]["files"] if e["class"] == "unattributed_finding"}
    for fid in sorted(set(rows) - set(cands)):
        out.append(("RM06", f"frozen reference attribution gives {fid} a row, but {fid} is not an unattributed "
                            "reference candidate"))
    for fid in sorted(set(cands) - set(rows)):
        out.append(("RM06", f"frozen reference attribution has no row for {fid}, an unattributed reference candidate"))
    for fid in sorted(set(cands) & set(rows)):
        if rows[fid]["creation_commit"] != cands[fid]["creation_commit"]:
            out.append(("RM06", f"frozen reference attribution: {fid}'s creation commit is not the manifest's "
                                f"({cands[fid]['creation_commit']})"))
    return out


def input_finding_class(provenance, attributed, assessment):
    """The class snapshot gives a finding at a combined input: by its provenance, or, when the
    history leaves it unattributed, by its row's type (attributed). None for no class."""
    effective = attributed if provenance == "unattributed" else provenance
    return {assessment: "supplied_finding", OTHER[assessment]: "context_finding",
            "unresolved": "unattributed_finding"}.get(effective)


def boundary_refusals(m, assessment, combined, good, rows):
    """RM06: what each boundary's combined flag allows, each finding's identity across the two
    boundaries, and the input attribution's rows one to one with the findings it settles, as
    plan_snapshot() writes them; from the manifest alone, never the history. good holds the entries
    whose form holds ({part: [(label, entry)]}); rows the input attribution's rows by id (None when
    the record is not of its form, refused already). [(rule, message)].
    - The input, of one type: supplied by declaration, no input attribution record, every finding
      a supplied_finding with provenance single and no attribution, no other_type file left out.
    - The input, combined: supplied by provenance; a finding's provenance is this type, the other
      type or unattributed; it has an attribution exactly when unattributed; its class follows the
      provenance, or the attribution's type. The rows are exactly the unattributed findings', each
      with the finding's creation commit and the type of its attribution.
    - The reference: a finding at the input keeps its path, creation commit, provenance and
      attribution; a supplied_finding is a reference_finding stored, supplied; a context_finding or
      unattributed_finding is left out with that class, never stored. A finding new at the
      reference has no attribution; at a reference of one type it is a reference_finding with
      provenance single; at a combined one, a reference_finding of this type, an
      unattributed_finding stored, or the other type's left out (other_type)."""
    out = []

    def bad(msg):
        out.append(("RM06", msg))

    comb_in, comb_ref = combined
    other = OTHER[assessment]
    inp = m["input"]
    at_input = "combined" if comb_in else "of one type"
    want_by = "provenance" if comb_in else "declaration"
    if inp["supplied_by"] in ("declaration", "provenance") and inp["supplied_by"] != want_by:
        bad(f"input.supplied_by is {inp['supplied_by']}, but the input is {at_input} (combined.input "
            f"{str(comb_in).lower()}): it is {want_by} there")
    if not comb_in and inp["attribution"] is not None:
        bad("input attribution is a record, but the input is of one type (combined.input false): only a combined "
            "input's unattributed findings take rows")
    if not comb_in:
        for label, e in good["left_out"]:
            if e["class"] == "other_type":
                bad(f"{label}: the other type's file left out, but the input is of one type (combined.input false)")
    findings = {}  # id: (label, entry), the input's findings
    for label, e in good["snapshot.files"]:
        if e["class"] not in FINDING_CLASSES or "provenance" not in e:
            continue
        findings.setdefault(e["id"], (label, e))
        prov, att = e["provenance"], e.get("attribution")
        if not comb_in:
            if prov != "single" or att is not None or e["class"] != "supplied_finding":
                bad(f"{label}: at an input of one type (combined.input false) a finding is a supplied_finding with "
                    f"provenance single and no attribution, not a {e['class']} with provenance {prov}"
                    + (" and an attribution" if att is not None else ""))
            continue
        if prov not in (assessment, other, "unattributed"):
            bad(f"{label}: provenance {prov} at a combined input: {assessment}, {other} or unattributed")
            continue
        if (prov == "unattributed") != (att is not None):
            bad(f"{label}: provenance {prov} " + ("and no attribution: a finding the history leaves unattributed has "
                                                   "its row's" if att is None else
                                                   "and an attribution: only a finding the history leaves "
                                                   "unattributed has one"))
            continue
        want = input_finding_class(prov, att["type"] if att else None, assessment)
        if e["class"] != want:
            bad(f"{label}: class {e['class']}, but its " + (f"attribution's type is {att['type']}" if att else
                                                            f"provenance is {prov}") + f": it is a {want}")
    if comb_in and rows is not None:
        settled = {fid for fid, (_, e) in findings.items() if e["provenance"] != "unattributed"}
        for fid in sorted(rows):
            if fid in settled:
                bad(f"input attribution gives {fid} a row, but its provenance at the input is "
                    f"{findings[fid][1]['provenance']}: the history settles it, so it takes no row")
            elif fid not in findings:
                bad(f"input attribution gives {fid} a row, but {fid} is not a finding at the input")
        for fid, (label, e) in sorted(findings.items()):
            if fid in settled:
                continue
            row = rows.get(fid)
            if row is None:
                bad(f"{label}: {fid} is unattributed at the input and the input attribution has no row for it")
            elif e.get("attribution") is None:
                continue  # refused above: an unattributed finding has its row's attribution
            elif row["creation_commit"] != e["creation_commit"] or row["type"] != e["attribution"]["type"]:
                bad(f"{label}: its creation commit and attribution type are not its row's in the input attribution "
                    f"({row['creation_commit']}, {row['type']})")
    stored, left = finding_parts = ("reference_findings.files", "reference_findings.left_out")
    inherited = {"supplied_finding": (stored, REFERENCE_CLASS), "context_finding": (left, "context_finding"),
                 "unattributed_finding": (left, "unattributed_finding")}
    new = {(stored, REFERENCE_CLASS): (assessment,) if comb_ref else ("single",),
           (stored, "unattributed_finding"): ("unattributed",) if comb_ref else (),
           (left, "other_type"): (other,) if comb_ref else ()}
    at_ref = "combined" if comb_ref else "of one type"
    for part in finding_parts:
        for label, e in good[part]:
            if "provenance" not in e:
                continue
            src = findings.get(e["id"])
            if src is not None:
                slabel, s_ = src
                where, cls = inherited[s_["class"]]
                if (part, e["class"]) != (where, cls):
                    bad(f"{label}: {e['id']} is a {s_['class']} at the input ({slabel}): at the reference it is "
                        f"{'stored' if where == stored else 'left out'} as a {cls}, not "
                        f"{'stored' if part == stored else 'left out'} as a {e['class']}")
                for k in ("path", "creation_commit", "provenance"):
                    if e[k] != s_[k]:
                        bad(f"{label}: {k} {e[k]} is not the input's ({s_[k]}, {slabel}): a finding at the input "
                            "keeps its identity")
                if e.get("attribution") != s_.get("attribution"):
                    bad(f"{label}: its attribution is not the input's ({slabel}): a finding at the input keeps it")
                continue
            if "attribution" in e:
                bad(f"{label}: {e['id']} is new at the reference and has an attribution: only the input attribution "
                    "gives one, to a finding at the input")
            provs = new.get((part, e["class"]))
            if provs is None:
                bad(f"{label}: {e['id']} is {'stored' if part == stored else 'left out'} as a {e['class']}, which "
                    f"only a finding at the input is, and {e['id']} is not one")
            elif e["provenance"] not in provs:
                where = f"{e['id']} is new at the reference, which is {at_ref} (combined.reference {str(comb_ref).lower()})"
                bad(f"{label}: {where}: there a finding new is " + (
                    f"a {e['class']} with provenance {provs[0]}, not {e['provenance']}" if provs else
                    f"never {'stored' if part == stored else 'left out'} as a {e['class']}"))
    return out


# Publishing by handle: a snapshot is written only relative to folders opened and checked
# (open_folder()), so every file lands in the folders registered, wherever they are moved meanwhile;
# every folder it writes in is checked to be still at its path at each checkpoint, and its undo
# removes only the objects it made, by their identity (write_snapshot()).
WRITE_FD = DIR_FD and all(f in os.supports_dir_fd for f in (os.mkdir, os.rename, os.link, os.unlink, os.rmdir))


class Moved(Exception):
    """The repository or the store is not, at its path, the folder registered: the publication,
    made by handle in the registered folders, is undone there."""


def where_now(fd):
    """The path the folder fd is at now, when the system tells it (F_GETPATH, /proc/self/fd) and
    that path is still this folder (device and inode); else None."""
    path = None
    if fcntl is not None and hasattr(fcntl, "F_GETPATH"):
        try:
            path = os.fsdecode(fcntl.fcntl(fd, fcntl.F_GETPATH, bytes(1024)).rstrip(b"\0"))
        except OSError:
            path = None
    if path is None:
        try:
            path = os.readlink(f"/proc/self/fd/{fd}")
        except OSError:
            return None
    try:
        a, b = os.stat(path, follow_symlinks=False), os.fstat(fd)
    except OSError:
        return None
    return path if (a.st_dev, a.st_ino) == (b.st_dev, b.st_ino) else None


def remove_tree(dir_fd, name, ident):
    """Remove only an empty folder with the recorded identity. Its recorded children
    have already been processed. Even a hard link to a file we made can be a new
    entry that belongs to someone else. Report any entries left, never unlink them."""
    errors = []
    try:
        fd = os.open(name, FOLDER_FLAGS, dir_fd=dir_fd)
    except OSError as e:
        return [f"{name} cannot be opened to be removed ({e.strerror or e})"]
    try:
        try:
            st = os.fstat(fd)
        except OSError as e:
            return [f"{name} cannot be checked ({e.strerror or e})"]
        if (st.st_dev, st.st_ino) != ident:
            return [f"{name} is another folder than the one made: it is left as it is"]
        try:
            entries = list(os.scandir(fd))
        except OSError as e:
            return [f"{name} cannot be listed ({e.strerror or e})"]
        errors.extend(f"{name}/{e.name} is left as it is (still present after cleanup)" for e in entries)
    finally:
        os.close(fd)
    if not errors:
        try:
            os.rmdir(name, dir_fd=dir_fd)
        except OSError as e:
            errors.append(f"{name} cannot be removed ({e.strerror or e})")
    return errors


def fresh_name(dir_fd, prefix, make):
    """A name prefix<random>.partial made in dir_fd by make(name) (which must fail with
    FileExistsError on an existing one): the name."""
    for _ in range(100):
        name = f"{prefix}{os.urandom(6).hex()}.partial"
        try:
            make(name)
            return name
        except FileExistsError:
            continue
    raise FileExistsError(f"no fresh temporary name with the prefix {prefix}")


class Publication:
    """The rollback ledger of a publication made by handle, shared by write_snapshot() and
    prepare (story 3.1): every folder opened (closed at close()), the path each is expected at and
    its identity, and every object made, folder or file, at any depth, in the order made (a folder
    before what it holds): [parent descriptor, name, is a folder, (device, inode) or None while
    unverified, its own descriptor or None]. Each object is recorded the moment it is made, its
    identity once read. still(when), when given, says why the publication's base folders are no
    longer where they were registered (or None); seen holds the identities folders are opened to.
    staged and marker are write_snapshot()'s stage-4 folder and its INCOMPLETE marker; prepare
    has neither."""

    def __init__(self, seen, still=None):
        self.seen, self.still = seen, still
        self.fds, self.where, self.idents, self.made = [], {}, {}, []
        self.staged = self.marker = None

    def close(self):
        for fd in self.fds:
            os.close(fd)

    def opened(self, fd, path):
        self.fds.append(fd)
        self.where[fd] = path
        st = os.fstat(fd)
        self.idents[fd] = (st.st_dev, st.st_ino)
        return fd

    def created(self, parent, name, is_dir):
        """Record an object the moment it is made, before anything else is done with it: until
        its identity is read it is unverified, which the undo leaves and never counts removed."""
        entry = [parent, name, is_dir, None, None]
        self.made.append(entry)
        return entry

    def file_made(self, parent, name, pin=False):
        """write_at()'s hook: the file is recorded as made, then its identity read from its
        descriptor."""
        def hook(fd):
            entry = self.created(parent, name, False)
            st = os.fstat(fd)
            entry[3] = (st.st_dev, st.st_ino)
            if pin:  # keep the inode allocated through the last identity check
                self.fds.append(os.dup(fd))
        return hook

    def require_file(self, entry):
        parent, name, _, ident, _ = entry
        got, why = entry_in(parent, name)
        if why or got is None or got[:2] != ident:
            raise OSError(f"{self.shown(parent, name)}: {why or 'no longer the file made here'}")

    def restore_marker(self):
        # Use the original descriptor even if the stage folder moved. Never
        # overwrite another entry, including a replacement marker.
        fd = self.staged[4]
        try:
            got, why = entry_in(fd, INCOMPLETE)
            if why:
                raise OSError(why)
            if got is not None:
                return None
            write_at(fd, INCOMPLETE, b"", 0o600)
            return f"{self.shown(fd, INCOMPLETE)} (restored after incomplete rollback)"
        except Exception as x:
            return f"{self.where.get(fd, '?')}/{INCOMPLETE} (could not confirm or restore the incomplete marker: {x})"

    def folder(self, parent, name, path):
        """name in the folder parent, made when absent (recorded at once, its identity once it is
        opened), opened by handle."""
        got, why = entry_in(parent, name)
        if why:
            raise OSError(f"{path}: {why}")
        entry = None
        if got is None:
            os.mkdir(name, 0o700, dir_fd=parent)
            entry = self.created(parent, name, True)
        fd, why = sub_folder(parent, name, path, self.seen)
        if why or fd is None:
            raise OSError(why or f"{path} does not exist")
        self.opened(fd, path)
        if entry is not None:
            entry[3], entry[4] = self.idents[fd], fd
        return fd

    def shown(self, parent, name):
        registered = os.path.join(self.where[parent], name)
        now = where_now(parent)
        if now == self.where[parent]:
            return registered
        return (f"{registered} (its folder is no longer there: it is now at {now})" if now else
                f"{registered} (its folder is no longer there, and where it is now cannot be told)")

    def moved(self, when):
        """Why a folder of the publication is not where it is expected: the base folders at their
        paths (still()), or any folder opened here no longer the one opened. None when all hold."""
        why = self.still(when) if self.still is not None else None
        if why:
            return why
        for fd, path in self.where.items():
            try:
                st = os.stat(path, follow_symlinks=False)
                same = (st.st_dev, st.st_ino) == self.idents[fd] and os.path.realpath(path) == path
            except OSError:
                same = False
            if not same:
                return (f"{path} is not the folder the publication opened (another one is there now, or none; "
                        f"found {when})")
        return None

    def check(self, when):
        why = self.moved(when)
        if why:
            raise Moved(why)

    def undo(self, e):
        """Remove what this invocation made, and only that; never raises an OSError of its own:
        it raises PublishError, with the original failure. Whether a folder was moved is checked
        first, before anything is removed, so a folder the undo removes is never taken for one
        moved. Then each object made is decided, a folder before what it holds: it is left when it
        is unverified (made, its identity never read), when its name holds another object or none
        (moved or deleted by someone else: never taken for removed, its location given when it
        can be told), or when it cannot be checked; what a folder left holds is left with it. A
        folder kept is given its write permission back (0700), by its own descriptor, so that
        what it holds can be removed (prepare makes the kit's folders read-only). The rest is
        removed, what a folder holds before the folder, each only if its name still holds the
        object made (device, inode), and a folder only if empty: a folder holding anything else,
        or anything left, is left too. What is not removed is named, with why, a folder before
        what it holds."""
        made, staged, marker, where, shown = self.made, self.staged, self.marker, self.where, self.shown
        try:
            why = str(e) if isinstance(e, Moved) else self.moved("after the failure")
        except Exception as x:
            why = f"whether the folders are still where they were opened cannot be checked after the failure ({x})"
        residual = {}  # the index of an object left in made: why
        inside = set()  # the descriptors of the folders left: what they hold is left with them
        for i, (parent, name, is_dir, ident, own) in enumerate(made):
            try:
                got, why_not = (None, None) if parent in inside or ident is None else entry_in(parent, name)
                if parent in inside:
                    residual[i] = None  # left with the folder holding it, named there
                elif ident is None:
                    residual[i] = (f"{shown(parent, name)} (made here, but its identity could not be read: whether "
                                   "the object at its name is the one made cannot be told; left as it is, unverified)")
                elif why_not:
                    residual[i] = f"{shown(parent, name)} ({why_not})"
                elif got is None or got[:2] != ident:
                    now = where_now(own) if own is not None else None
                    residual[i] = (
                        f"{shown(parent, name)} ("
                        + ("another object is at its name now, left as it is; " if got is not None else "")
                        + ("the one made is no longer at its name: "
                           + (f"it is now at {now}" if now else "whether and where it remains cannot be told")
                           + ")"))
            except Exception as x:
                residual[i] = f"{os.path.join(where.get(parent, '?'), name)} (it cannot be checked: {x})"
            if i in residual and own is not None:
                inside.add(own)
        for i, (parent, name, is_dir, ident, own) in enumerate(made):
            if is_dir and own is not None and i not in residual:
                try:
                    os.fchmod(own, 0o700)
                except Exception:  # its removal below says what is left, and why
                    pass
        under = set()  # the stage-4 folder and the folders made in it
        for m in made:
            if m is staged or m[0] in under:
                under.add(m[4])
        for i in reversed(range(len(made))):
            if i in residual:
                continue
            parent, name, is_dir, ident, own = made[i]
            if made[i] is marker and any(j in residual and made[j][0] in under for j in range(len(made)) if j != i):
                residual[i] = (f"{shown(parent, name)} (kept: what else the folder holds is left, so the publication "
                               "stays marked incomplete)")
                continue
            try:
                errors = list(remove_tree(parent, name, ident) or []) if is_dir else []
                if made[i] is marker and set(os.listdir(parent)) - {INCOMPLETE}:
                    errors.append("kept incomplete marker because the folder still has entries")
                elif not is_dir:
                    got, why_not = entry_in(parent, name)
                    if why_not or got is None or got[:2] != ident:
                        errors.append(why_not or f"{name} is no longer the file made: it is left as it is")
                    else:
                        try:
                            os.unlink(name, dir_fd=parent)
                        except OSError as x:
                            errors.append(f"{name} cannot be removed ({x.strerror or x})")
                got, why_not = entry_in(parent, name)
                if why_not or got is not None or errors:
                    residual[i] = f"{shown(parent, name)} ({'; '.join(errors or [why_not or 'still there'])})"
            except Exception as x:  # a cleanup failure never hides the original one, nor stops the rest
                residual[i] = f"{os.path.join(where.get(parent, '?'), name)} (its removal failed: {x})"
        left = [residual[i] for i in sorted(residual) if residual[i]]
        if staged is not None and staged[4] is not None and any(made[i] is staged for i in residual):
            message = self.restore_marker()
            if message:
                left.append(message)
        raise PublishError(str(e), left, why) from e


def write_snapshot(store, root, snap, text, seen, still=None):
    """Publish in two steps, each to a name this invocation made itself: the type's stage-4
    folder, built under a fresh temporary name in the type's store folder with the INCOMPLETE
    marker first, renamed into place; then the manifest, written to a fresh temporary file in the
    type's replay/ folder and hard-linked to its name, which never replaces a file; last, the
    marker is removed. The type's folders (sre/ in the store and under replay/) are made when
    absent.

    Every step works by handle: the store and replay/ are opened as registered (seen: the store
    as note_store() checked it, the repository and replay/ as the lock found them; open_folder(),
    never through a link), and every folder, file, rename, link and removal is relative to them.
    So the snapshot lands in the registered folders and nowhere else, wherever they are moved
    meanwhile. still() is asked before the rename into place, before the marker is removed and
    after: a reason (the folders are no longer at their paths) undoes the publication (Moved).
    Every object it makes, folder or file at any depth, is recorded the moment it is made, its
    identity once read (Publication). A failure removes what this invocation made, and only that,
    by the same handles (Publication.undo()), and raises PublishError with whatever could not be
    removed, named where it is now. An interruption
    between the steps leaves the marker, or one half, which the next snapshot refuses (RS18)."""
    t = snap.assessment
    if not WRITE_FD:
        raise PublishError("this system cannot write relative to a folder opened without following a link "
                           "(dir_fd for mkdir, rename, link, unlink, rmdir): nothing is written", [])
    sub = TYPE_DIRS[t]
    in_store = os.path.join(store, sub) if sub else store
    final = os.path.join(in_store, STORE_STAGE)
    replay_dir = os.path.join(root, "replay")
    in_repo = os.path.join(replay_dir, sub) if sub else replay_dir
    target = os.path.join(root, *MANIFESTS[t].split("/"))
    p = Publication(seen, still)
    made, where, opened, created, file_made, folder = p.made, p.where, p.opened, p.created, p.file_made, p.folder
    try:
        try:
            sfd, why = open_folders(store, "", seen)
            if why:
                raise OSError(why)
            opened(sfd, store)
            rfd, why = open_folders(root, "replay", seen)
            if why:
                raise OSError(why)
            opened(rfd, replay_dir)
            tfd = folder(sfd, sub, in_store) if sub else sfd
            tmp = fresh_name(tfd, f".{STORE_STAGE}.", lambda n: os.mkdir(n, 0o700, dir_fd=tfd))
            staged = p.staged = created(tfd, tmp, True)
            top = opened(os.open(tmp, FOLDER_FLAGS, dir_fd=tfd), os.path.join(in_store, tmp))
            staged[3], staged[4] = p.idents[top], top
            write_at(top, INCOMPLETE, b"", 0o600, file_made(top, INCOMPLETE, pin=True))
            marker = p.marker = made[-1]
            write_at(top, REFERENCE_EVIDENCE, snap.evidence, 0o444, file_made(top, REFERENCE_EVIDENCE))
            for base, items in ((SNAPSHOT_DIR, snap.files), (REFERENCE_DIR, snap.reference)):
                inner = {"": folder(top, base, os.path.join(where[top], base))}
                for path, _, data, _ in items:
                    parts = path.split("/")
                    at = ""
                    for part in parts[:-1]:
                        nxt = posixpath.join(at, part)
                        if nxt not in inner:
                            inner[nxt] = folder(inner[at], part, os.path.join(where[inner[at]], part))
                        at = nxt
                    write_at(inner[at], parts[-1], data, 0o444, file_made(inner[at], parts[-1]))  # never written again
            p.check("before the snapshot is renamed into place")
            got, why = entry_in(tfd, STORE_STAGE)
            if why or got is not None:
                raise FileExistsError(f"{final} appeared while the snapshot was written")
            os.rename(tmp, STORE_STAGE, src_dir_fd=tfd, dst_dir_fd=tfd)
            staged[1] = STORE_STAGE
            old = os.path.join(in_store, tmp)
            for fd, path in list(where.items()):  # the folders under it are expected under its new name now
                if path == old or path.startswith(old + os.sep):
                    where[fd] = final + path[len(old):]
            mfd = folder(rfd, sub, in_repo) if sub else rfd

            def manifest_file(name):
                fd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=mfd)
                with os.fdopen(fd, "wb") as f:
                    file_made(mfd, name, pin=True)(f.fileno())
                    f.write(text.encode("utf-8"))
                    f.flush()
                    os.fchmod(f.fileno(), 0o644)
                    os.fsync(f.fileno())
            part = fresh_name(mfd, ".manifest.", manifest_file)
            partial = made[-1]
            name = posixpath.basename(MANIFESTS[t])
            p.require_file(partial)
            os.link(part, name, src_dir_fd=mfd, dst_dir_fd=mfd, follow_symlinks=False)
            made.append([mfd, name, False, partial[3], None])  # the same file, linked to its name
            linked = made[-1]
            p.require_file(partial)
            os.unlink(part, dir_fd=mfd)
            made[:] = [m for m in made if m is not partial]
            p.check("before the marker is removed")
            p.require_file(linked)
            p.require_file(marker)
            os.unlink(INCOMPLETE, dir_fd=top)
            made[:] = [m for m in made if m is not marker]  # removed on purpose: never looked for by the undo
            p.check("after the snapshot was published")
        except BaseException as e:  # an interruption too: what was made is removed
            p.undo(e)
    finally:
        p.close()
    return final, target


def write_at(dir_fd, name, data, mode, made=None):
    """A new file name in the folder dir_fd, never an existing one and never through a link,
    flushed to disk. made(descriptor), when given, is called as soon as the file exists, before
    anything is written (write_snapshot() records it there). Its permission bits are mode exactly,
    set on the descriptor (fchmod) and read back, whatever the process's umask: OSError otherwise."""
    fd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, mode, dir_fd=dir_fd)
    with os.fdopen(fd, "wb") as f:
        if made is not None:
            made(f.fileno())
        os.fchmod(f.fileno(), mode)
        got = stat.S_IMODE(os.fstat(f.fileno()).st_mode)
        if got != mode:
            raise OSError(errno.EPERM, f"{name} has the mode {got:o}, not {mode:o}")
        f.write(data)
        f.flush()
        os.fsync(f.fileno())


def copy_target_refusal(retention, root, seen, when):
    """Why the snapshot's copy would not go, or did not go, where the store was registered: the
    repository is not the folder the lock is held on (lock_holds()), or the store at its path is
    not the folder note_store() checked (its identity in seen: device and inode, not through a
    link). None when both hold."""
    why = lock_holds(retention.root, root, seen, when)
    if why:
        return why
    store = retention.store
    try:
        st = os.stat(store, follow_symlinks=False)
    except OSError as e:
        return f"the store {store} cannot be checked {when} ({e.strerror or e})"
    if (not stat.S_ISDIR(st.st_mode) or os.path.realpath(store) != store
            or (st.st_dev, st.st_ino) != seen.get(store)):
        return f"the store {store} is not the folder registered in the inventory (another folder is there now; found {when})"
    return None


CHECKPOINT = "replay-checkpoint.yml"


def checkpoint_clean(g, sha, work=None):
    # No optional index refresh. Include ignored output files, but leave unrelated
    # scratch directories alone.
    flags = g.read("ls-files", "-v", "-z").split("\0")
    if any(row and (row[0].islower() or row[0] == "S") for row in flags):
        raise HistoryError("cannot verify a working tree with assume-unchanged or skip-worktree entries")
    changes = g.read("--no-optional-locks", "status", "--porcelain=v1", "-z", "--untracked-files=all",
                     "--no-renames").split("\0")
    if any(changes):
        raise HistoryError("uncommitted changes: inspect git status. If drafting has not begun, commit the "
                           "accepted stage 3 state, decision and inputs by path, then retry. If stage 4 began "
                           "without a clean boundary, record the Replay limitation and preserve all work.")
    if work is None:
        return
    ignored = g.read("--literal-pathspecs", "ls-files", "--others", "--ignored", "--exclude-standard",
                     "-z", "--", work or ".")
    for path in ignored.split("\0"):
        if path and any(matches(posixpath.relpath(path, work or "."), pattern)
                        for layout in LAYOUTS.values() for pattern in layout["stage_4_work"]):
            raise HistoryError("RS04 ignored stage 4 output: preserve it and document the Replay limitation")
    if g.resolve("HEAD") != sha:
        raise HistoryError("HEAD changed while checking the input, retry before starting stage 4")


def checkpoint_locked(a, retention, seen):
    """Validate every participating state against the same HEAD before one write."""
    root = retention.root
    state = a.state or STATES[a.assessment]
    register = decisions_path(root, a.decisions)
    if not is_git_path(state) or not register or (a.facts is not None and not is_git_path(a.facts)):
        raise HistoryError("use repository-relative state and facts paths and an in-repository decision register")
    g = Git(root, state)
    sha = g.resolve("HEAD")
    why = g.incomplete()
    if why or not sha:
        raise HistoryError(why or "commit the accepted stage 3 inputs before starting stage 4")
    checkpoint_clean(g, sha)
    local, _, why = read_control(root, RECORD, seen)
    code, committed, _ = g.run_bytes("cat-file", "blob", f"{sha}:{RECORD}")
    if why or code or local != committed:
        raise HistoryError(f"commit the current {RECORD} before starting stage 4")
    tree = g.read("rev-parse", "--verify", sha + "^{tree}").strip()
    scopes = {}
    pending = [(a.assessment, state)]
    while pending:
        kind, path = pending.pop()
        source = Git(root, path)
        held = Boundaries(root, path, sha, None, None, None, [], [], [])
        lay, work, out, _ = check_layout(source, held, kind)
        check_input_stages(source, sha, [], out)
        if not out:
            combined, out = combined_markers(source, held, kind, work)
        if not out and combined[0] and not retention.shared_context:
            raise HistoryError("RS25 combined assessment requires permission for shared context")
        if not out and combined[0]:
            refusal = type_refusal(retention.record, OTHER[kind], RECORD)
            if refusal:
                raise HistoryError(str(refusal))
        if not out:
            if a.facts is not None:
                lay = dict(lay, facts=a.facts)
            _, out = plan_snapshot(source, held, register, None, kind, lay, work, (combined[0], False))
        if out:
            for refusal in out:
                print(refusal, file=sys.stderr)
            raise HistoryError("commit stage 3 acceptance and its inputs separately before starting stage 4. "
                               "If drafting already began without a clean input, document the Replay limitation. "
                               "Never delete outputs or rewrite history.")
        decisions = parse_decisions(source.read("show", f"{sha}:{register}"))
        if decisions is None:
            raise HistoryError("the committed decision register cannot be read")
        rep = Report(path)
        blocked = gate(source.doc(sha), REPLAYED, rep, decisions, decisions.conflicts)
        if blocked or rep.errors:
            raise HistoryError("\n".join(blocked + rep.errors))
        ref = source.stages(sha)[0][REPLAYED - 1]["decision_ref"]
        resolution = register_lookup(ref, decisions)
        if resolution != "one":
            raise HistoryError(f"{path}: stage 3 decision {ref} is {resolution} in the committed register")
        scopes[kind] = {"state": path, "commit": sha, "tree": tree}
        if combined[0] and OTHER[kind] not in scopes:
            pending.append((OTHER[kind], posixpath.join(work, TYPE_DIRS[OTHER[kind]], STATE_NAME)))
    text = yaml.safe_dump({"scopes": scopes}, sort_keys=True)
    # Per-worktree private metadata, outside the index even under git add -A.
    git_dir = g.read("rev-parse", "--absolute-git-dir").rstrip("\n")
    old, _, why = read_control(git_dir, CHECKPOINT, seen)
    if why or (old is not None and old != text.encode()):
        raise HistoryError(why or f"{CHECKPOINT} differs from this input. Preserve it and investigate.")
    checkpoint_clean(g, sha, work)
    if old is None:
        left = publish_control(git_dir, CHECKPOINT, text, None, 0o600, seen, folder="")
        if left:
            print(leftovers_note(left), file=sys.stderr)
    print(f"checkpoint verified for {', '.join(sorted(scopes))}: {sha} (tree {tree})")
    return 0


def cmd_snapshot(a, today=None):
    """snapshot: the retention check, then the engagement's lock (RS29 when it cannot be taken),
    held while the other type's manifest is read (its frozen records, RS24) and the snapshot is
    published, so that no prepare of the other type freezes in between."""
    retention = require_retention(a.repo, a.decisions, None, today, assessment=a.assessment)
    seen = {}
    lock, why = engagement_lock(retention.root, seen)
    if why:
        print(Refusal("snapshot", "RS29", why), file=sys.stderr)
        return 1
    try:
        # Under the lock: the retention check again (the leave may have changed while it waited),
        # and the repository still the folder locked; from here on it is the only root used.
        locked = retention.root
        retention = require_retention(a.repo, a.decisions, None, today, assessment=a.assessment)
        why = lock_holds(locked, retention.root, seen, "after the lock was taken")
        if why:
            print(Refusal("snapshot", "RS29", why), file=sys.stderr)
            return 1
        if a.cmd == "checkpoint":
            try:
                return checkpoint_locked(a, retention, seen)
            except (HistoryError, OSError, UnicodeError) as exc:
                print(f"checkpoint blocked: {exc}", file=sys.stderr)
                return 1
            except PublishError as exc:
                print(f"checkpoint blocked: {publish_failure(exc)}", file=sys.stderr)
                return 1
        return snapshot_locked(a, today, retention, seen)
    finally:
        release(lock)


def snapshot_locked(a, today, retention, seen):
    assessment = a.assessment
    state = a.state or STATES[assessment]
    held, refusals = check_boundaries(retention.root, a.input_commit, a.reference_commit, a.reason_input,
                                      a.reason_reference, state)
    if held is not None:
        why = lock_holds(retention.root, held.root, seen, "after the boundary checks")
        if why:
            print(Refusal("snapshot", "RS29", why), file=sys.stderr)
            return 1
    if refusals:
        for r in refusals:
            print(r, file=sys.stderr)
        return 1
    g = Git(held.root, held.state)
    print(f"boundaries hold: input {g.name(held.input)}, reference {g.name(held.reference)}")
    print(f"  assessment: {assessment}")
    print(f"  input {held.input}")
    print(f"    reason: {held.reason_input}")
    print(f"  reference {held.reference}")
    print(f"    reason: {held.reason_reference}")
    print(f"  state file: {held.state}")
    for rule, what in held.checks:
        print(f"  ok {rule}: {what}")
    snap = None
    lay, work, refusals, layout_checks = check_layout(g, held, assessment)
    if a.facts is not None and lay is not None:
        if not is_git_path(a.facts):
            refusals.append(Refusal("snapshot", "RS13", "--facts must be a safe repository-relative Git path"))
        else:
            lay = dict(lay, facts=a.facts)
    register = decisions_path(held.root, a.decisions)
    if register is None:
        refusals.append(Refusal("snapshot", "RS07", f"--decisions {a.decisions} is not inside the engagement "
                                                     f"repository {held.root}: the register is read at the input "
                                                     "commit, so it must be one of its files"))
    if lay is not None and register is not None and not refusals:
        # Combined or not is read from this type's state file at each commit. Shared context is
        # checked before the other type's state file is read or a finding copied (RS25).
        combined, shared = combined_markers(g, held, assessment, work)
        if combined is None:
            combined = (False, False)
        elif any(combined) and not retention.shared_context:
            shared.append(Refusal("snapshot", "RS25", f"the engagement is combined (scope.combined in {held.state}) and "
                                                       "the leave does not cover the other type's shared context: "
                                                       "the snapshot copies its findings and reads its state file; "
                                                       "the record lists both types in assessments, or sets "
                                                       "cross_type_context: true when the leave covers them"))
        if combined[0] and a.supplied is not None:
            shared.append(Refusal("snapshot", "RS26", "--supplied is given, and the input is in a combined "
                                                       "engagement: there each finding's provenance, and the input "
                                                       f"attribution record ({attribution_input(assessment)} in the "
                                                       "store), decide which findings are supplied and which are "
                                                       "context; leave --supplied out"))
        if shared:
            refusals += shared
        else:
            snap, refusals = plan_snapshot(g, held, register, a.supplied, assessment, lay, work, combined,
                                           retention.store)
            if snap is not None:
                snap.checks = sorted(snap.checks + layout_checks + [
                    ("RS27", "the combined marker agrees with the other type's state file at both commits "
                             f"({'combined' if any(combined) else 'one type'})")])
                if any(combined):
                    snap.checks = sorted(snap.checks + [("RS25", "the leave covers the other type's shared context")])
    refusals += store_refusals(retention.store, held.root, assessment)
    if refusals:
        for r in refusals:
            print(r, file=sys.stderr)
        return 1
    text = MANIFEST_HEAD + yaml.safe_dump(manifest(held, retention, snap, today, a.facts), sort_keys=False,
                                          allow_unicode=True, width=10000)
    why = lock_holds(retention.root, held.root, seen, "before publishing")
    if why:  # the last look before anything is written
        print(Refusal("snapshot", "RS29", why), file=sys.stderr)
        return 1
    why = note_store(retention, today or today_utc(), seen)
    if why:  # the store is in the inventory before any client data is copied into it
        print(Refusal("snapshot", "RS30", f"the store cannot be recorded in the deletion inventory ({why}): nothing "
                                          "is written"), file=sys.stderr)
        return 1
    # The copy goes where the store was registered: the repository the lock is held on and the
    # store note_store() checked (their identities in seen), looked at just before the copy (RS31);
    # write_snapshot() then works by handle in those folders, checks every folder it writes in at
    # each checkpoint, and undoes the publication there when one has moved.
    why = copy_target_refusal(retention, held.root, seen, "before the copy")
    if why:
        print(Refusal("snapshot", "RS31", f"{why}: nothing is copied"), file=sys.stderr)
        return 1
    try:
        final, target = write_snapshot(retention.store, held.root, snap, text, seen,
                                       lambda when: copy_target_refusal(retention, held.root, seen, when))
    except PublishError as e:
        if e.residual:
            left = (f"these could not be removed and are left: {', '.join(e.residual)}; delete them under the "
                    "leave before writing again")
        else:
            left = "what it had written is removed"
        moved = isinstance(e.__cause__, Moved)
        why = e.moved
        if why:  # the folders written in (by handle) are not at their paths: said, never hidden
            print(Refusal("snapshot", "RS31", f"{why}: the snapshot was written only in the folders registered, "
                                              f"by handle, and undone there: {left}"), file=sys.stderr)
        if not moved:
            print(Refusal("snapshot", "RS12", f"the snapshot cannot be written ({e}): {left}"), file=sys.stderr)
        return 1
    for rule, what in snap.checks:
        print(f"  ok {rule}: {what}")
    counts = {}
    for _, c, _, _ in snap.files:
        counts[c] = counts.get(c, 0) + 1
    by = ", ".join(f"{c} {counts[c]}" for c in SNAPSHOT_CLASSES if c in counts)
    unattributed = [f[3]["id"] for f in snap.reference if f[1] == "unattributed_finding"]
    print(f"snapshot written: {len(snap.files)} files in {os.path.join(final, SNAPSHOT_DIR)} ({by})")
    print(f"  reference: {len(snap.reference)} findings in {os.path.join(final, REFERENCE_DIR)}"
          + (f", of which unattributed: {', '.join(unattributed)}" if unattributed else ""))
    print(f"  supplied: {', '.join(snap.supplied) or 'none'}")
    if any(snap.combined):
        print(f"  context: {', '.join(snap.populations['context']) or 'none'}")
        print(f"  provenance unresolved: {', '.join(snap.populations['unresolved']) or 'none'}")
        print(f"  the other type's, at the reference: "
              f"{', '.join(x[2]['id'] for x in snap.ref_left_out if x[1] == 'other_type') or 'none'}")
    print(f"  left out: {len(snap.left_out)} files that are not stage {REPLAYED}'s inputs")
    print(f"  manifest: {target}")
    return 0


# ---- verify (story 2.3) ----

def shown_path(p):
    """A path from the filesystem as a person can read it, whatever bytes its name holds."""
    return p.encode("utf-8", "surrogateescape").decode("utf-8", "backslashreplace")


def publication_refusals(store, root, assessment, seen, locked=False):
    """RM07 and RM09, before anything of the type's snapshot is read: its publication is complete.
    Every folder is opened as a handle, from the store and the repository root down (open_folder(),
    sub_folder()), never through a link, and its identity goes into seen ({path: (device, inode)}),
    with the manifest file's: from here on verify reads only these folders and that file. The
    type's folders in the store and under replay/ are real folders when present (RM09); then the
    marker stage-4/.incomplete, a temporary .stage-4.*.partial or .manifest.*.partial (story 2.2's
    two-step publication), or the stage-4 folder without the manifest or the manifest without the
    folder refuse (RM07). Under the engagement's lock (locked: eligibility, prepare and group), a
    temporary .freeze.*.partial beside the manifest refuses too (RM07): no other freeze can be
    under way then, so it is what an interrupted or failed freeze left. Without the lock (verify) it is not looked at:
    the manifest is replaced by a rename, so a temporary file is never
    read as the manifest. Entries are checked and folders listed from their folder's handle; no
    file is opened. A presence that cannot be checked is never taken for an absence (RM09)."""
    t = assessment
    if not DIR_FD:
        return [Refusal("verify", "RM09", "this system cannot open a folder without following a symbolic link "
                                          "(O_NOFOLLOW, O_DIRECTORY and dir_fd), so nothing is read")]
    fds = []

    def folder(dir_fd, name, path, what):
        fd, why = (open_folder(path, None, path, seen) if dir_fd is None else sub_folder(dir_fd, name, path, seen))
        if fd is not None:
            fds.append(fd)
        if why:
            raise Refused(Refusal(path, "RM09", f"{why}: the {what} is a real folder, never a link; nothing in it is "
                                                "read"))
        return fd

    try:
        sfd = folder(None, store, store, "store")
        rfd = folder(None, root, root, "engagement repository")
        tdir = TYPE_DIRS[t]
        tpath = os.path.join(store, tdir) if tdir else store
        tfd = folder(sfd, tdir, tpath, f"{t} type's store folder") if tdir else sfd
        mrel = posixpath.dirname(MANIFESTS[t])  # replay or replay/sre
        mpath, mfd = root, rfd
        for part in mrel.split("/"):
            if mfd is None:
                break
            mpath = os.path.join(mpath, part)
            mfd = folder(mfd, part, mpath, f"{t} type's manifest folder")
        folder_path = os.path.join(tpath, STORE_STAGE)
        target = os.path.join(root, *MANIFESTS[t].split("/"))  # whatever folder the walk above reached
        out, there = [], {}
        for name, dir_fd, path in (("folder", tfd, folder_path), ("manifest", mfd, target)):
            got, why = entry_in(dir_fd, posixpath.basename(path)) if dir_fd is not None else (None, None)
            if why:
                out.append(Refusal(path, "RM09", why))
            there[name] = got
        if out:
            return out
        s4 = None
        if there["folder"] is not None:
            # The look above is the one that counts: the folder opened must be the one it found, and
            # it never takes a second look (absent now, or another folder, refuses).
            mode = there["folder"][2]
            if stat.S_ISLNK(mode) or not stat.S_ISDIR(mode):
                raise Refused(Refusal(folder_path, "RM09", f"{folder_path} "
                                      f"{'is a symbolic link' if stat.S_ISLNK(mode) else 'is not a folder'}: the "
                                      "type's stage-4 folder is a real folder, never a link; nothing in it is read"))
            s4, why = open_folder(STORE_STAGE, tfd, folder_path, seen, there["folder"][:2])
            if why:
                raise Refused(Refusal(folder_path, "RM09", f"{why}, though the check found it there: the type's "
                                                           "stage-4 folder is read only as it was checked"))
            fds.append(s4)
        if there["manifest"] is not None:
            seen[target] = there["manifest"][:2]  # read_manifest() reads this file, or refuses
        if s4 is not None:
            got, why = entry_in(s4, INCOMPLETE)
            if why:
                out.append(Refusal(folder_path, "RM09", f"its marker {INCOMPLETE}: {why}"))
            elif got is not None:
                out.append(Refusal(folder_path, "RM07", f"its marker {INCOMPLETE} is still in place: the snapshot was "
                                                        "left incomplete; delete the folder and the manifest under the "
                                                        "leave, then snapshot again"))
        if (there["folder"] is None) != (there["manifest"] is None):
            half, other = (folder_path, target) if there["folder"] is not None else (target, folder_path)
            out.append(Refusal("verify", "RM07", f"{half} is there and {other} is not: the snapshot was left "
                                                 "incomplete; delete what is there under the leave, then snapshot "
                                                 "again"))
        tops = [(tfd, tpath, (f".{STORE_STAGE}.",)), (mfd, mpath, (".manifest.", ".freeze.") if locked else (".manifest.",))]
        for top_fd, top, prefixes in tops:
            if top_fd is None:
                continue  # confirmed absent: it holds none
            try:
                names = os.listdir(top_fd)
            except OSError as e:
                out.append(Refusal("verify", "RM09", f"{top} cannot be listed ({e.strerror or e}): whether the "
                                                     "snapshot was left incomplete cannot be checked"))
                continue
            for n in sorted(names):
                if not n.endswith(".partial"):
                    continue
                if n.startswith(".freeze.") and ".freeze." in prefixes:
                    out.append(Refusal(os.path.join(top, n), "RM07", "a temporary file of a freeze that failed or was "
                                                                     "interrupted: the manifest beside it is the one "
                                                                     "that counts; delete the temporary file, then run "
                                                                     "this again"))
                elif any(n.startswith(x) for x in prefixes if x != ".freeze."):
                    out.append(Refusal(os.path.join(top, n), "RM07", "a temporary file of an interrupted snapshot: the "
                                                                     "publication is incomplete; delete it, the type's "
                                                                     "stage-4 folder and its manifest under the leave, "
                                                                     "then snapshot again"))
        return out
    except Refused as e:
        return [e.refusal]
    finally:
        for fd in fds:
            os.close(fd)


MAX_DEPTH = 100  # folders below snapshot/ or reference/: deeper is refused (RM09), never walked


def walk_store(fd, base, seen):
    """Everything under the folder open as fd (base, its path), walked with a worklist of folder
    handles, each folder opened from its parent (open_folder()) and never through a link, each
    entry checked without following one: (files {path: (device, inode)}, folders {path}, problems
    {path: why}), with paths from base. Each folder's identity goes into seen. A link, or anything
    that is neither a folder nor a regular file, is a problem; so is a folder that cannot be listed,
    opened or checked, one that is not the folder its entry's check found, an entry that cannot be
    checked, and a folder nested deeper than MAX_DEPTH: never taken for absent. Only the open
    folders on the current path hold a descriptor, and every one is closed."""
    files, folders, problems = {}, set(), {}
    stack = []  # [descriptor, rel, names left], the first the caller's

    def listed(dfd, rel):
        try:
            with os.scandir(dfd) as it:
                return sorted(d.name for d in it)
        except OSError as e:
            problems[rel or "."] = f"cannot be listed ({e.strerror or e})"
            return []
    stack.append([fd, "", listed(fd, "")])
    try:
        while stack:
            dfd, rel, names = stack[-1]
            if not names:
                stack.pop()
                if stack:
                    os.close(dfd)
                continue
            name = names.pop(0)
            r = posixpath.join(rel, name) if rel else name
            try:
                st = os.stat(name, dir_fd=dfd, follow_symlinks=False)
            except OSError as e:
                problems[r] = f"cannot be checked ({e.strerror or e})"
                continue
            if stat.S_ISLNK(st.st_mode):
                problems[r] = "is a symbolic link, never followed"
            elif stat.S_ISREG(st.st_mode):
                files[r] = (st.st_dev, st.st_ino)
            elif not stat.S_ISDIR(st.st_mode):
                problems[r] = "is neither a folder nor a regular file"
            elif len(stack) > MAX_DEPTH:
                folders.add(r)
                problems[r] = f"is nested deeper than {MAX_DEPTH} folders: not walked"
            else:
                folders.add(r)
                path = os.path.join(base, *r.split("/"))
                child, why = open_folder(name, dfd, path, seen, (st.st_dev, st.st_ino))
                if why:
                    problems[r] = why[len(path) + 1:]
                    continue
                stack.append([child, r, listed(child, r)])
    finally:
        for dfd, _, _ in stack[1:]:
            os.close(dfd)
    return files, folders, problems


def stored_hash(dir_fd, name, ident):
    """The SHA-256 of the regular file name in the folder open as dir_fd, opened from it without
    following a link and checked to be the file the walk saw (device and inode): (hash, None) or
    (None, why)."""
    try:
        fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=dir_fd)
    except FileNotFoundError:
        return None, "missing"
    except OSError as e:
        return None, f"cannot be opened ({e.strerror or e})"
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or (st.st_dev, st.st_ino) != ident:
            return None, "is not the regular file the check found there"
        h = hashlib.sha256()
        while True:
            chunk = os.read(fd, 1 << 20)
            if not chunk:
                break
            h.update(chunk)
        return h.hexdigest(), None
    except OSError as e:
        return None, f"cannot be read ({e.strerror or e})"
    finally:
        os.close(fd)


def verify_store(retention, assessment, seen=None, locked=False):
    """verify_store_metadata(), then verify_payload(): (the manifest or None, counts, refusals)."""
    seen = {} if seen is None else seen
    m, counts, out, todo = verify_store_metadata(retention, assessment, seen, locked)
    if out:
        return None, counts, out
    out = verify_payload(retention.store, assessment, m, seen, todo)
    return (None if out else m), counts, out


def verify_store_metadata(retention, assessment, seen=None, locked=False):
    """Steps 1 to 5 below, which open no stored file (folders are listed, entries checked with
    lstat): (the manifest or None, counts, refusals, the files step 6 opens). prepare runs these
    before the eligibility gate and step 6 (verify_payload()) after it (story 3.1), so that no
    client payload is read for a run the gate refuses.

    Story 2.3, FR6: the type's snapshot in the store against its manifest, from the store
    alone; no git, and nothing of the source repository is read. (the manifest or None, counts,
    refusals). Run after the retention check, and in this order; a step that refuses stops verify
    there, so that the manifest is never read for a publication that is not complete, and no
    stored file is opened before the manifest, the leave and the store's inventory hold:
    1. the publication is complete (RM07; RM09 when that cannot be checked);
    2. the manifest, through read_manifest() (RM01 to RM06);
    3. the snapshot's provenance (provenance_refusals(), RT17, RT18): the manifest's leave has an
       entry of this store in the inventory, recorded before the snapshot was written and on the
       device the store is on now, not purged, and leading to the record's leave through the
       recorded transitions;
    4. a combined manifest (other type's data in the snapshot) needs the leave to cover shared
       context (RM08);
    5. the inventory: the type's snapshot/ and reference/ folders are there, empty or not, and
       every entry under them is a real folder or a regular file (RM09), every listed file is
       there (RM10) and nothing else is (RM12); the input attribution record the manifest names,
       beside the stage-4 folder, is there;
    6. only then each listed file is opened and hashed (RM11).
    Every folder is opened from the one above it, from the store down, never through a link, and
    must be the folder checked before (device and inode, from step 1 on): another refuses (RM09).
    seen ({path: (device, inode)}), when a consumer gives it, keeps those identities after it
    returns: the consumer reads the type's stage-4 folder, and the manifest, as verify checked them.
    locked: the caller holds the engagement's lock (publication_refusals())."""
    root, store = retention.root, retention.store
    seen = {} if seen is None else seen
    out = publication_refusals(store, root, assessment, seen, locked)
    if out:
        return None, {}, out, []
    m, out = read_manifest(root, assessment, seen=seen)
    if out:
        return None, {}, out, []
    out = provenance_refusals(retention, m, seen)
    if out:
        return None, {}, out, []
    if any(m["combined"].values()) and not retention.shared_context:
        return None, {}, [Refusal("verify", "RM08", "the manifest is combined (" + ", ".join(
            k for k, v in m["combined"].items() if v) + "): its snapshot holds the other type's findings as "
            "context, and the leave does not cover shared context; the record lists both types in assessments, "
            "or sets cross_type_context: true when the leave covers them")], []
    folder = store_folder(assessment)
    todo = []  # (shown path, folder from the store, name, (device, inode), sha256)
    counts = {}
    for part, sub in (("snapshot", SNAPSHOT_DIR), ("reference_findings", REFERENCE_DIR)):
        rel = f"{folder}/{sub}"
        base = os.path.join(store, *rel.split("/"))
        listed = {e["path"]: e for e in m[part]["files"]}
        counts[part] = len(listed)
        fd, why = open_folders(store, rel, seen)
        if why and why.endswith(" does not exist"):
            # A snapshot has both folders, empty or not: an absent one is missing even when the
            # manifest lists nothing in it.
            out.append(Refusal(base, "RM10", f"missing: the manifest's {part} folder {rel} is not in the store"))
            out += [Refusal(f"{base}/{p}", "RM10", f"missing: {rel} is not in the store") for p in sorted(listed)]
            continue
        if why:
            out.append(Refusal(base, "RM09", f"{why}: the type's {sub} folder is a real folder, never a link"))
            continue
        try:
            files, folders, problems = walk_store(fd, base, seen)
        finally:
            os.close(fd)
        for p, why in sorted(problems.items()):
            out.append(Refusal(os.path.join(base, shown_path(p)), "RM09", why))
        parents = set()
        for p in listed:
            d = posixpath.dirname(p)
            while d and d not in parents:
                parents.add(d)
                d = posixpath.dirname(d)
        for p in sorted(listed):
            full = os.path.join(base, *p.split("/"))
            if p in files:
                todo.append((full, posixpath.join(rel, posixpath.dirname(p)), posixpath.basename(p), files[p],
                             listed[p]["sha256"]))
            elif any(x == "." or under(p, x) for x in problems):
                continue  # reported above (RM09), never taken for missing
            elif p in folders:
                out.append(Refusal(full, "RM09", "is a folder, not the file the manifest lists"))
            else:
                out.append(Refusal(full, "RM10", "missing: the manifest lists it and the store does not hold it"))
        for p in sorted(set(files) - set(listed)):
            out.append(Refusal(os.path.join(base, shown_path(p)), "RM12", "the store holds a file the manifest does "
                                                                          "not list"))
        for p in sorted(folders - parents - set(listed)):
            out.append(Refusal(os.path.join(base, shown_path(p)), "RM12", "the store holds a folder that holds no "
                                                                          "file the manifest lists"))
    att = m["input"]["attribution"]
    if att is not None:
        rel = attribution_input(assessment)
        full = os.path.join(store, *rel.split("/"))
        fd, why = open_folders(store, posixpath.dirname(rel), seen)
        if why:
            out.append(Refusal(full, "RM09", f"{why}: the record is read in the type's own folder of the store"))
        else:
            try:
                st = os.stat(posixpath.basename(rel), dir_fd=fd, follow_symlinks=False)
            except FileNotFoundError:
                out.append(Refusal(full, "RM10", "missing: the manifest's input attribution names it"))
            except OSError as e:
                out.append(Refusal(full, "RM09", f"cannot be checked ({e.strerror or e}): never taken for absent"))
            else:
                if stat.S_ISREG(st.st_mode):
                    todo.append((full, posixpath.dirname(rel), posixpath.basename(rel), (st.st_dev, st.st_ino),
                                 att["sha256"]))
                else:
                    out.append(Refusal(full, "RM09", "the input attribution record is not a regular file (a "
                                                     "symbolic link is never followed)"))
            finally:
                os.close(fd)
        counts["attribution"] = 1
    if out:
        return None, counts, out, []  # the inventory does not hold: no stored file is opened
    return m, counts, [], todo


def verify_payload(store, assessment, m, seen, todo):
    """Step 6 of verify_store(): each file verify_store_metadata() listed (todo) opened from the
    store down, held to the identities it recorded, and hashed (RM09 to RM11); then the reference
    evidence index (D14), read and checked whole. [Refusal]."""
    out = []
    for full, rel, name, ident, want in todo:
        fd, why = open_folders(store, rel, seen)
        if why:
            out.append(Refusal(full, "RM09", why))
            continue
        try:
            got, why = stored_hash(fd, name, ident)
        finally:
            os.close(fd)
        if why == "missing":
            out.append(Refusal(full, "RM10", "missing: it went while the store was checked"))
        elif why:
            out.append(Refusal(full, "RM09", why))
        elif got != want:
            out.append(Refusal(full, "RM11", f"changed: its SHA-256 is {got}, the manifest's {want}"))
    if not out:
        _, refusal = reference_evidence_ids(store, assessment, m, seen)
        if refusal:
            out.append(refusal)
    return out


def provenance_refusals(retention, m, seen=None):
    """The snapshot's own provenance, for every consumer (verify_store()): the retention check
    binds the store to the leave, this binds the manifest read to it. Exactly what it checks is
    listed below, nothing more: a snapshot written under another leave is processed when a valid
    chain of recorded transitions (reauthorize) leads from that leave to the record's, and a
    snapshot restored from a backup is processed when it meets every condition below (one of the
    same store, leave and day cannot be told from the one recorded); one that fails any of them
    refuses. [Refusal]:
    RT17 when the inventory cannot be read or is missing; RT18 when the manifest's leave has no
    entry of this store, is purged, does not lead to the record's leave through the recorded
    transitions, or its entry was recorded after the manifest's written_on (the entry is written
    before the snapshot copies anything, so an older manifest is not the snapshot it records), or
    when the store is on another device than that entry records (another volume at the path)."""
    root, store = retention.root, retention.store
    at = os.path.join(root, *INVENTORY.split("/"))
    inv, _, why = read_inventory(root, seen)
    if why:
        return [Refusal(at, "RT17", f"{why[0][0]} {why[0][1]}: the snapshot's provenance cannot be checked")]
    if inv is None:
        return [Refusal(at, "RT17", "the inventory is missing, and a manifest is there: the snapshot's provenance "
                                    "cannot be checked; a missing inventory is never taken for an empty one")]
    ref = ref_text(retention.record["decision_ref"])
    made = ref_text(m["decision_ref"])
    entry = next((x for x in inv["stores"] if x["store"] == store and x["decision_ref"] == made), None)
    if entry is None:
        return [Refusal(at, "RT18", f"the manifest was written under {made}, and the inventory records no store "
                                    f"{store} under it: not a snapshot the inventory recorded (restored, or from "
                                    "before the inventory); delete it and snapshot again")]
    if any(made in p["decision_refs"] for p in inv["purges"]):
        return [Refusal(at, "RT18", f"the manifest was written under {made}, whose data the inventory records "
                                    "purged: a restored copy of deleted data is never processed")]
    path = chain(inv, store, made)
    if path[-1] != ref:
        return [Refusal(at, "RT18", f"the manifest was written under {made}"
                                    + (f", transferred to {path[-1]} ({' -> '.join(path)})" if len(path) > 1 else "")
                                    + f", not {ref}: a leave reaches a snapshot written under another only by a "
                                      "recorded transition (reauthorize)")]
    written, recorded = as_day(m["written_on"]), as_day(entry["recorded"])
    if written is None or written < recorded:
        return [Refusal(at, "RT18", f"the manifest is dated {m['written_on']}, before the store's entry under {made} "
                                    f"was recorded ({recorded}): the entry is written before its snapshot, so this "
                                    "is an older snapshot, not the one it records")]
    ident = seen.get(store) if seen else None
    if ident is None:
        try:
            st = os.stat(store, follow_symlinks=False)
        except OSError as e:
            return [Refusal(store, "RT18", f"the store cannot be checked ({e.strerror or e}): its device is not "
                                           "established")]
        ident = (st.st_dev, st.st_ino)
    if ident[0] != entry["device"]:
        return [Refusal(at, "RT18", f"the inventory records the store {store} under {made} on device "
                                    f"{entry['device']}, and it is on device {ident[0]} now: another volume at that "
                                    "path, not the store recorded")]
    return []


def cmd_verify(a, today=None):
    assessment = a.assessment
    retention = require_retention(a.repo, a.decisions, None, today, assessment=assessment)
    m, counts, refusals = verify_store(retention, assessment)
    if refusals:
        for r in refusals:
            print(r, file=sys.stderr)
        return 1
    folder = os.path.join(retention.store, *store_folder(assessment).split("/"))
    print(f"verify holds: the {assessment} snapshot in {folder} is the one {MANIFESTS[assessment]} lists")
    print(f"  snapshot: {counts['snapshot']} files, each hash matches; no file missing or extra")
    print(f"  reference: {counts['reference_findings']} files, each hash matches; no file missing or extra")
    if counts.get("attribution"):
        print(f"  input attribution record: {attribution_input(assessment)}, its hash matches")
    print(f"  input {m['input']['commit']}, reference {m['reference']['commit']} (not read: verify needs no "
          "source repository)")
    return 0


# ---- eligibility, prepare and group: the sheet and its freeze (story 2.4) ----

def population(m):
    """The manifest's reference candidates, from the manifest alone: ({id: entry} of this type's
    reference findings, supplied ones included; {id: entry} of the unattributed candidates, whose
    population the reference attribution record decides; {id} of the findings new at the
    reference whose provenance the history settles, this type's or the other's)."""
    at_input = {e["id"] for e in m["snapshot"]["files"] if "id" in e}
    mine, unattributed, settled = {}, {}, set()
    for e in m["reference_findings"]["files"]:
        if e["class"] == "unattributed_finding":
            unattributed[e["id"]] = e
        else:
            mine[e["id"]] = e
            if e["id"] not in at_input:
                settled.add(e["id"])
    settled |= {e["id"] for e in m["reference_findings"]["left_out"] if e["class"] == "other_type"}
    return mine, unattributed, settled


def stage_file(store, assessment, name, seen):
    """A file of the type's stage-4 folder (the sheet or the reference attribution record), read
    from the folder opened from the store down, never through a link, the folders held to the
    identities verify_store() recorded (seen): (bytes, None); (None, None) only on a confirmed
    not-found error; or (None, Refusal RM09): a link, not a regular file, an entry or file that
    cannot be checked or opened, or a file that is not the one its check found."""
    rel = store_folder(assessment)
    path = os.path.join(store, *rel.split("/"), name)
    fd, why = open_folders(store, rel, seen)
    if why:
        return None, Refusal(path, "RM09", f"{why}: the type's stage-4 folder is a real folder, never a link; "
                                           "nothing in it is read")
    try:
        got, why = entry_in(fd, name)
        if why:
            return None, Refusal(path, "RM09", why)
        if got is None:
            return None, None
        if stat.S_ISLNK(got[2]) or not stat.S_ISREG(got[2]):
            return None, Refusal(path, "RM09", "is not a regular file (a symbolic link is never followed)")
        try:
            ffd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
        except OSError as e:
            return None, Refusal(path, "RM09", f"cannot be opened ({e.strerror or e}), though the check found it "
                                               "there: never taken for absent")
        try:
            st = os.fstat(ffd)
            if not stat.S_ISREG(st.st_mode) or (st.st_dev, st.st_ino) != got[:2]:
                return None, Refusal(path, "RM09", "is not the regular file the check found there")
            if name == REFERENCE_EVIDENCE and st.st_nlink != 1:
                return None, Refusal(path, "RM09", "the reference evidence index has another link")
            chunks = []
            while True:
                chunk = os.read(ffd, 1 << 20)
                if not chunk:
                    break
                chunks.append(chunk)
            return b"".join(chunks), None
        except OSError as e:
            return None, Refusal(path, "RM09", f"cannot be read ({e.strerror or e})")
        finally:
            os.close(ffd)
    finally:
        os.close(fd)


def reference_evidence_ids(store, assessment, m, seen):
    """Grouping reads through this helper with the verified manifest and folder identities."""
    index = m["reference_evidence"]
    path = os.path.join(store, store_folder(assessment), REFERENCE_EVIDENCE)
    data, refusal = stage_file(store, assessment, REFERENCE_EVIDENCE, seen)
    if refusal:
        return None, refusal
    if data is None:
        return None, Refusal(path, "RM10", "missing reference evidence index")
    if sha256(data) != index["sha256"]:
        return None, Refusal(path, "RM11", "changed reference evidence index")
    try:
        doc = yaml.load(data.decode("utf-8"), Loader=Loader)
    except (yaml.YAMLError, ValueError, TypeError, AttributeError, OverflowError, RecursionError):
        doc = None
    fields = {"version", "assessment", "stage", "source_commit", "evidence_ids"}
    if (isinstance(doc, dict) and set(doc) == fields
            and type(doc["version"]) is int and doc["version"] == 1
            and type(doc["stage"]) is int and doc["stage"] == REPLAYED
            and doc["assessment"] == assessment and doc["source_commit"] == m["reference"]["commit"]):
        ids = doc["evidence_ids"]
        if (isinstance(ids, list) and all(isinstance(i, str) and EVIDENCE_ID.fullmatch(i) for i in ids)
                and ids == sorted(set(ids))):
            return frozenset(ids), None
    return None, Refusal(path, "RM24", MANIFEST_RULES["RM24"])


def reference_record_refusals(data, m, where):
    """RM16: the reference attribution record's bytes against the manifest. Each row as an input
    record's row (attribution_refusals(), the validator story 2.5's snapshot uses, with RM16): a
    mapping of exactly id, creation_commit, type, reason, actor and date, filled; once per
    finding; the id of an unattributed reference candidate, never one the history settles or a
    finding not new at the reference; the type observability, sre or unresolved; the creation
    commit the manifest's, in full. Then every candidate has its row. (refusals, {id: row})."""
    rows, why = attribution_doc(data)
    if why:
        return [Refusal(where, "RM16", f"the reference attribution record cannot be used: {why}")], {}
    _, unattributed, settled = population(m)
    cands = {fid: e["creation_commit"] for fid, e in unattributed.items()}
    out, good = attribution_refusals(rows, cands, settled, where, rule="RM16", at="new at the reference")
    given = {r["id"].strip() for r in rows if isinstance(r, dict) and is_text(r.get("id"))}
    for fid in sorted(cands):
        if fid not in given:
            out.append(Refusal(where, "RM16", f"{fid} is unattributed at the reference (created at {cands[fid]}, "
                                              "where both stage 4s or neither were drafting): give it its row (id, "
                                              "creation_commit, type, reason, actor, date)"))
    return out, good


def sheet_refusals(data, m, assessment, types, where):
    """The eligibility sheet's bytes against the manifest and the reference attribution
    (types: {id: type} of its rows; empty for a reference of one type). The form first (RM13): UTF-8
    YAML, no key twice, a mapping of exactly assessment (the type), reference_commit (the
    manifest's) and findings, a list of rows, each a mapping of exactly id (F-NNN), supplied (true
    or false), eligibility and reason. Only when the form holds, together: coverage (RM14), every
    finding of the type's reference population (its reference findings, supplied ones included,
    and each unattributed candidate the record gives to the type) exactly once, no other id, each
    row's supplied the manifest's; and the values (RM15), eligibility eligible, unavailable or
    uncertain (D10), and a reason, text, for each not eligible. [Refusal]."""
    def say(rule, msg):
        return Refusal(where, rule, msg)
    try:
        doc = yaml.load(data.decode("utf-8"), Loader=Loader)
    except UnicodeError as e:
        return [say("RM13", f"the sheet cannot be read: {e}")]
    except DuplicateKey as e:
        return [say("RM13", f"the sheet {e}")]
    except (yaml.YAMLError, ValueError, TypeError, AttributeError, OverflowError) as e:
        return [say("RM13", f"the sheet is not YAML: {(str(e).splitlines() or [type(e).__name__])[0]}")]
    msgs = fields_refusals(doc, "the sheet", SHEET_FIELDS)
    if msgs:
        return [say("RM13", x) for x in msgs]
    out = []
    if doc["assessment"] != assessment or not isinstance(doc["assessment"], str):
        out.append(say("RM13", f"the sheet's assessment is {doc['assessment']!r}, not {assessment}: each type has its "
                               "own sheet"))
    if doc["reference_commit"] != m["reference"]["commit"] or not isinstance(doc["reference_commit"], str):
        out.append(say("RM13", f"the sheet's reference_commit is {doc['reference_commit']!r}, not the manifest's "
                               f"{m['reference']['commit']}"))
    rows = doc["findings"]
    if not isinstance(rows, list):
        return out + [say("RM13", "findings is not a list of rows")]
    good = []
    for i, row in enumerate(rows, 1):
        label = f"row {i}"
        msgs = fields_refusals(row, label, SHEET_ROW_FIELDS)
        if msgs:
            out += [say("RM13", x) for x in msgs]
            continue
        fid = row["id"]
        if not (isinstance(fid, str) and FINDING_ID.fullmatch(fid)):
            out.append(say("RM13", f"{label}: id is a finding id F-NNN, not {fid!r}"))
            continue
        if type(row["supplied"]) is not bool:
            out.append(say("RM13", f"{label} ({fid}): supplied is true or false, not {row['supplied']!r}"))
            continue
        good.append((f"{label} ({fid})", row))
    if out:
        return out
    mine, unattributed, _ = population(m)
    want = {fid: e["supplied"] for fid, e in mine.items()}
    want.update({fid: False for fid in unattributed if types.get(fid) == assessment})
    seen = {}
    for label, row in good:
        fid = row["id"]
        if fid in seen:
            out.append(say("RM14", f"{label}: {fid} has a row already ({seen[fid]}): each reference finding once"))
            continue
        seen[fid] = label
        if fid not in want:
            if fid in unattributed:
                t = types.get(fid)
                why = (f"the reference attribution record gives it to {t}" if t else
                       "the reference attribution record does not give it to this type")
                out.append(say("RM14", f"{label}: {fid} is not in the {assessment} reference population: {why}; "
                                       "delete its row"))
            else:
                out.append(say("RM14", f"{label}: {fid} is an unknown id here: it is not a reference finding of the "
                                       f"{assessment} type in the manifest; delete its row"))
            continue
        if row["supplied"] != want[fid]:
            out.append(say("RM14", f"{label}: supplied is {str(row['supplied']).lower()}, but the manifest has "
                                   f"{fid} {'supplied' if want[fid] else 'not supplied'}"))
        e, reason = row["eligibility"], row["reason"]
        valid = isinstance(e, str) and e in ELIGIBILITY_VALUES
        if not valid:
            out.append(say("RM15", f"{label}: eligibility is {'not filled' if e is None else repr(e)}: it is one of "
                                   f"{', '.join(ELIGIBILITY_VALUES)} (D10)"))
        if reason is not None and not (is_text(reason) and not is_placeholder(reason)):
            out.append(say("RM15", f"{label}: reason is text, or null for an eligible finding; not {reason!r}"))
        elif valid and e != "eligible" and reason is None:
            out.append(say("RM15", f"{label}: eligibility {e} needs a reason, text: why the snapshot does not "
                                   "support the claim"))
    for fid in sorted(set(want) - set(seen)):
        out.append(say("RM14", f"{fid} has no row: the sheet covers every finding of the {assessment} reference "
                               "population once"))
    return out


def contradiction_refusals(root, assessment, good, where):
    """RM17: each row of the reference attribution record against the other type's frozen records
    (its input attribution, and its reference attribution once its first prepare froze it), by
    finding id and creation commit: both types' records must agree. The other type's manifest is
    read whole, as other_attribution() reads it for snapshot; one that cannot be used refuses."""
    frozen, out = other_attribution(root, assessment, rule="RM17")
    for fid, row in sorted(good.items()):
        t, which = frozen.get((fid, row["creation_commit"]), (None, None))
        if t is not None and t != row["type"]:
            out.append(Refusal(where, "RM17", f"{fid} is attributed {row['type']} here and {t} in the "
                                              f"{OTHER[assessment]} manifest's {which} attribution record: both "
                                              "types' records must agree"))
    return out


def frozen_check(retention, assessment, m, seen):
    """What group (story 4.2), and every prepare after the first, runs after verify_store(): the
    sheet and the reference attribution record are the files the first prepare froze, and agree
    with what the manifest froze. In phases; a phase that refuses stops it:
    1. RM19 when nothing is frozen;
    2. the bytes: RM18 when the sheet's or the record's SHA-256 is not the frozen one, when one is
       gone, or when a record is there and none was frozen; RM09 when one cannot be checked or read;
    3. the record's rows (RM23): the record file, read as the first prepare read it (its rows as
       reference_record_refusals() gives them), is the manifest's frozen rows, finding by finding
       (matched by id: their order is not compared); the other type reads those rows alone, so
       they must be the file's. When no row differs, phase 4 runs, whatever the order;
    4. the sheet's population (RM23): the frozen sheet holds against the frozen rows as
       sheet_refusals() checks it (every finding of the type's population once, the candidates the
       rows give to the type included, no other id).
    The other type's store is never read. [Refusal]."""
    where = os.path.join(retention.root, *MANIFESTS[assessment].split("/"))
    fz = m.get("frozen")
    if fz is None:
        return [Refusal(where, "RM19", "nothing is frozen: the first prepare checks the eligibility sheet and freezes "
                                       "its hash (and, combined, the reference attribution record's) before any run")]
    out, got = [], {}
    for name, want, what in ((ELIGIBILITY, fz["sheet"]["sha256"], "the eligibility sheet"),
                             (ATTRIBUTION_REFERENCE, (fz["attribution"] or {}).get("sha256"),
                              "the reference attribution record")):
        path = os.path.join(retention.store, *store_folder(assessment).split("/"), name)
        data, bad = stage_file(retention.store, assessment, name, seen)
        if bad:
            out.append(bad)
        elif data is None and want is not None:
            out.append(Refusal(path, "RM18", f"{what} frozen on {fz['date']} is gone: it is read as frozen, never "
                                             "written again"))
        elif data is not None and want is None:
            out.append(Refusal(path, "RM18", f"{what} is there, and none was frozen on {fz['date']}: the frozen "
                                             "reference is of one type"))
        elif data is not None and sha256(data) != want:
            out.append(Refusal(path, "RM18", f"{what} changed since the first prepare ({fz['date']}): its SHA-256 is "
                                             f"{sha256(data)}, the frozen {want}; eligibility is never adjusted after "
                                             "a run"))
        got[name] = (path, data)
    if out:
        return out
    frozen_rows = (fz["attribution"] or {}).get("rows", [])
    if fz["attribution"] is not None:
        path, data = got[ATTRIBUTION_REFERENCE]
        bad, good = reference_record_refusals(data, m, path)
        if bad:
            return [Refusal(path, "RM23", f"the reference attribution record frozen on {fz['date']} does not hold "
                                          f"against the manifest ({r.rule}): {r.message}") for r in bad]
        # By finding id: the order of the rows is not part of either record (RM06 does not fix it).
        by_file, by_manifest = good, {r["id"]: r for r in frozen_rows}
        for fid in sorted(set(by_file) | set(by_manifest)):
            f, g = by_file.get(fid), by_manifest.get(fid)
            if f != g:
                out.append(Refusal(path, "RM23", f"{fid}: the manifest's frozen row is {g!r}, the record's "
                                                 f"{f!r}: the rows the manifest froze are the record's, and the "
                                                 "other type reads them alone"))
        if out:
            return out
    path, data = got[ELIGIBILITY]
    bad = sheet_refusals(data, m, assessment, {r["id"]: r["type"] for r in frozen_rows}, path)
    return [Refusal(path, "RM23", f"the sheet frozen on {fz['date']} does not hold against the frozen reference "
                                  f"attribution ({r.rule}): {r.message}") for r in bad]


def eligibility_gate(retention, assessment, m, seen):
    """The first prepare's check, before it freezes, after verify_store(), in phases; a phase that
    refuses stops it, and nothing after it is read: (sheet bytes, record bytes or None, the
    record's rows {id: row}, refusals).
    1. read: the sheet (absent: RM13) and, for a combined reference, the record (absent: RM16); a
       record there for a reference of one type refuses (RM16); RM09 when either cannot be checked;
    2. the record's rows (RM16);
    3. the sheet (RM13, then RM14 and RM15);
    4. the record against the other type's frozen records (RM17)."""
    store, folder = retention.store, store_folder(assessment)
    sheet_at = os.path.join(store, *folder.split("/"), ELIGIBILITY)
    record_at = os.path.join(store, *folder.split("/"), ATTRIBUTION_REFERENCE)
    combined = m["combined"]["reference"]
    sheet, bad = stage_file(store, assessment, ELIGIBILITY, seen)
    out = [bad] if bad else []
    record, bad = stage_file(store, assessment, ATTRIBUTION_REFERENCE, seen)
    out += [bad] if bad else []
    if not out and sheet is None:
        out.append(Refusal(sheet_at, "RM13", "there is no eligibility sheet: eligibility writes it, and a person fills "
                                             "it before the first prepare"))
    if not out and combined and record is None:
        out.append(Refusal(record_at, "RM16", "there is no reference attribution record, and the reference is "
                                              "combined: eligibility writes it with the sheet"))
    if not out and not combined and record is not None:
        out.append(Refusal(record_at, "RM16", "a reference attribution record is there, and the reference is of one "
                                              "type (combined.reference false): nothing takes a row; delete it"))
    if out:
        return None, None, {}, out
    good = {}
    if combined:
        out, good = reference_record_refusals(record, m, record_at)
        if out:
            return None, None, {}, out
    out = sheet_refusals(sheet, m, assessment, {fid: r["type"] for fid, r in good.items()}, sheet_at)
    if out:
        return None, None, {}, out
    if combined:
        out = contradiction_refusals(retention.root, assessment, good, record_at)
        if out:
            return None, None, {}, out
    return sheet, record, good, []


def replace_manifest(root, assessment, text, seen):
    """The manifest replaced by text, once, for the freeze, under the engagement's lock: written to
    a fresh temporary file (.freeze.*.partial) in the type's replay/ folder, opened from the root
    down and held to the identities verify_store() recorded, given the manifest's own permission
    bits (snapshot writes it 0644; a mode a person narrowed stays narrow), written, flushed
    (fsync), and renamed over the manifest, which must still be the file read, checked before the
    temporary file is made and again just before the rename. A failure removes the temporary file
    and raises PublishError, with the temporary file when it could not be removed (residual)."""
    rel = MANIFESTS[assessment]
    name = posixpath.basename(rel)
    where = os.path.join(root, *rel.split("/"))
    folder = os.path.dirname(where)
    fd, why = open_folders(root, posixpath.dirname(rel), seen)
    if why:
        raise PublishError(why, [])

    def same():
        st = os.stat(name, dir_fd=fd, follow_symlinks=False)
        if not stat.S_ISREG(st.st_mode) or seen.get(where) != (st.st_dev, st.st_ino):
            raise OSError(f"{where} is not the manifest read (another file is there now)")
        return st

    tmp = None
    try:
        try:
            mode = stat.S_IMODE(same().st_mode)
            for _ in range(100):
                cand = f".freeze.{os.getpid()}.{os.urandom(6).hex()}.partial"
                try:
                    tfd = os.open(cand, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=fd)
                except FileExistsError:
                    continue
                tmp = cand
                break
            else:
                raise OSError("no temporary name could be made")
            try:
                os.fchmod(tfd, mode)
                view = memoryview(text.encode("utf-8"))
                while view:
                    n = os.write(tfd, view)
                    if n <= 0:
                        raise OSError("nothing could be written")
                    view = view[n:]
                os.fsync(tfd)
            finally:
                os.close(tfd)
            same()
            os.rename(tmp, name, src_dir_fd=fd, dst_dir_fd=fd)
            tmp = None
        except OSError as e:
            left = []
            if tmp is not None:
                try:
                    os.unlink(tmp, dir_fd=fd)
                except FileNotFoundError:
                    pass
                except OSError:
                    left.append(os.path.join(folder, tmp))
            raise PublishError(e.strerror or str(e), left) from e
    finally:
        os.close(fd)


def sheet_text(m, assessment):
    """The eligibility sheet eligibility writes: every reference finding of the type, a row each
    (id, supplied, eligibility, reason), the supplied ones listed apart after the others, then the
    unattributed candidates, each kept only when the reference attribution record gives it to the
    type. Nothing a person fills is filled."""
    mine, unattributed, _ = population(m)
    def row(fid, supplied):
        return f"  - id: {fid}\n    supplied: {'true' if supplied else 'false'}\n    eligibility:\n    reason:\n"
    def key(fid):
        return int(fid[2:]), fid
    lines = [
        f"# The eligibility sheet of the {assessment} replay (D10; tools/replay.md, \"Eligibility\"), written by\n",
        "# tools/replay.py eligibility from the reference in the store. Before any run a person fills, for\n",
        "# each reference finding, eligibility: eligible (the snapshot supports the claim), unavailable (it\n",
        "# rests on reads made during stage 4) or uncertain, and a reason for each not eligible. Every\n",
        "# reference finding once and no other id: prepare refuses until then. The first prepare freezes\n",
        "# this file's hash in the manifest; an edit after it makes group refuse.\n",
        f"assessment: {assessment}\n",
        f"reference_commit: {m['reference']['commit']}\n",
        "findings:\n",
    ]
    own = sorted((f for f in mine if not mine[f]["supplied"]), key=key)
    sup = sorted((f for f in mine if mine[f]["supplied"]), key=key)
    lines += [row(f, False) for f in own]
    if sup:
        lines.append("  # Supplied: a person wrote these before stage 4. Reproducing one is reported, never counted\n"
                     "  # as a discovery, and none is in the agreement denominator.\n")
        lines += [row(f, True) for f in sup]
    if unattributed:
        lines.append("  # Unattributed at the reference: keep a row only for a finding attribution.yml gives to\n"
                     f"  # {assessment}; delete the others.\n")
        lines += [row(f, False) for f in sorted(unattributed, key=key)]
    if not mine and not unattributed:
        lines[-1] = "findings: []\n"
    return "".join(lines)


def record_text(m, assessment):
    """The reference attribution record eligibility writes in a combined engagement: a row for each
    unattributed reference candidate, its id and creation commit (the manifest's), the rest for a
    person to fill."""
    _, unattributed, _ = population(m)
    lines = [
        f"# The reference attribution record of the {assessment} replay (tools/replay.md, \"Eligibility\"), written\n",
        "# by tools/replay.py eligibility: a row for each finding new at the reference whose provenance the\n",
        "# history leaves unattributed. A person fills type (observability, sre or unresolved), reason,\n",
        "# actor and date (YYYY-MM-DD). The first prepare freezes it with the sheet.\n",
    ]
    if not unattributed:
        return "".join(lines) + "rows: []\n"
    lines.append("rows:\n")
    for fid in sorted(unattributed, key=lambda f: (int(f[2:]), f)):
        lines.append(f"  - id: {fid}\n    creation_commit: {unattributed[fid]['creation_commit']}\n    type:\n"
                     "    reason:\n    actor:\n    date:\n")
    return "".join(lines)


def consumer(a, today, lock=False, payload=True):
    """The start every story 2.4 command shares: the retention check for the type; then, for a
    command that publishes (lock: eligibility, prepare, group), the engagement's lock (engagement_lock();
    RM22 when it cannot be taken); then verify_store() (the publication, the manifest through
    read_manifest(), shared context, the inventory, every hash), before any file of the type's
    stage-4 folder is read. (retention, manifest, seen, the lock's descriptor or None) or the
    refusals printed and exit 1. Under the lock the retention check runs again, and the repository
    must still be the folder locked (lock_holds(); RM22). The lock is released on every refusal
    here, before the SystemExit propagates; after it returns, the caller releases it (release())."""
    retention = require_retention(a.repo, a.decisions, None, today, assessment=a.assessment)
    seen, held = {}, None
    if lock:
        held, why = engagement_lock(retention.root, seen)
        if why:
            print(Refusal(retention.root, "RM22", why), file=sys.stderr)
            sys.exit(1)
    try:
        if lock:
            # The leave may have been withdrawn, or have expired, while the command waited: the
            # retention check runs again under the lock, and its result is the one used.
            locked = retention.root
            retention = require_retention(a.repo, a.decisions, None, today, assessment=a.assessment)
            why = lock_holds(locked, retention.root, seen, "after the lock was taken")
            if why:
                print(Refusal(retention.root, "RM22", why), file=sys.stderr)
                sys.exit(1)
        if payload:
            m, _, rs = verify_store(retention, a.assessment, seen, locked=lock)
            todo = None
        else:  # prepare: the stored files are opened only once the eligibility gate holds
            m, _, rs, todo = verify_store_metadata(retention, a.assessment, seen, locked=lock)
        if rs:
            for r in rs:
                print(r, file=sys.stderr)
            sys.exit(1)
    except BaseException:  # a refusal (SystemExit) too: the lock is released before it propagates
        release(held)
        raise
    return retention, m, seen, held, todo


def release(held):
    """The engagement's lock, released (closing its descriptor drops the flock)."""
    if held is not None:
        os.close(held)


def cmd_eligibility(a, today=None):
    retention, m, seen, held, _ = consumer(a, today, lock=True)
    try:
        return eligibility_write(retention, m, seen, a.assessment)
    finally:
        release(held)


def eligibility_write(retention, m, seen, t):
    """eligibility, under the engagement's lock: the sheet, and for a combined reference the
    reference attribution record, each a new file, written once."""
    folder = os.path.join(retention.store, *store_folder(t).split("/"))
    combined = m["combined"]["reference"]
    if m.get("frozen") is not None:
        print(Refusal(os.path.join(retention.root, *MANIFESTS[t].split("/")), "RM20",
                      f"the sheet was frozen on {m['frozen']['date']} by the first prepare: eligibility never writes "
                      "it again"), file=sys.stderr)
        return 1
    fd, why = open_folders(retention.store, store_folder(t), seen)
    if why:
        print(Refusal(folder, "RM09", f"{why}: the type's stage-4 folder is a real folder, never a link"), file=sys.stderr)
        return 1
    try:
        out = []
        for name in (ELIGIBILITY, ATTRIBUTION_REFERENCE):
            got, why = entry_in(fd, name)
            if why:
                out.append(Refusal(os.path.join(folder, name), "RM09", why))
            elif got is not None:
                out.append(Refusal(os.path.join(folder, name), "RM20", "is already there: eligibility writes the sheet "
                                                                       "(and the record) once, for a person to fill; "
                                                                       "to start again, delete what is there"))
        if out:
            for r in out:
                print(r, file=sys.stderr)
            return 1
        files = [(ELIGIBILITY, sheet_text(m, t))] + ([(ATTRIBUTION_REFERENCE, record_text(m, t))] if combined else [])
        made = []
        try:
            for name, text in files:
                wfd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=fd)
                made.append(name)
                with os.fdopen(wfd, "wb") as f:
                    f.write(text.encode("utf-8"))
                    f.flush()
                    os.fsync(f.fileno())
        except OSError as e:
            left = []
            for name in made:
                try:
                    os.unlink(name, dir_fd=fd)
                except FileNotFoundError:
                    pass
                except OSError:
                    left.append(os.path.join(folder, name))
            print(Refusal(folder, "RM21", f"the sheet cannot be written ({e.strerror or e}): "
                                          + (f"these could not be removed and are left: {', '.join(left)}; delete "
                                             "them, then run eligibility again" if left else
                                             "what it had written is removed")), file=sys.stderr)
            return 1
    finally:
        os.close(fd)
    mine, unattributed, _ = population(m)
    print(f"eligibility sheet written: {os.path.join(folder, ELIGIBILITY)}")
    print(f"  reference findings: {', '.join(sorted(mine, key=lambda f: (int(f[2:]), f))) or 'none'}"
          f" (supplied: {', '.join(f for f in sorted(mine) if mine[f]['supplied']) or 'none'})")
    if combined:
        print(f"  reference attribution record written: {os.path.join(folder, ATTRIBUTION_REFERENCE)}")
        print(f"  unattributed at the reference: {', '.join(sorted(unattributed)) or 'none'}")
    print("  a person fills them; the first prepare checks and freezes them")
    return 0


def cmd_prepare(a, today=None):
    retention, m, seen, held, todo = consumer(a, today, lock=True, payload=False)
    try:
        return prepare_locked(retention, m, seen, a, today, held, todo)
    finally:
        release(held)


def prepare_locked(retention, m, seen, a, today, held, todo):
    """prepare, under the engagement's lock, after verify_store() read the manifest, in phases; a
    phase that refuses stops it. 1. The type's run ledger (story 3.1), read whole (RL01 to RL03),
    continuing the copy committed at HEAD (RL04), every run registered in the inventory (RL03) and
    prepared under the manifest's freeze (RL05: a ledger with runs and no freeze refuses before
    anything is frozen). 2. With --arm, the kit at --kit-commit (RL06). 3. The eligibility gate:
    frozen, the files against the freeze (frozen_check()); else the first prepare's check
    (eligibility_gate(), the other type's frozen records read now, under the lock), then the
    freeze, published once. The stored files are hashed (verify_payload(), todo from
    verify_store_metadata()) only once the gate holds, before the freeze: no client payload is
    read for a prepare the gate refuses. 4. With --arm, the run (prepare_run())."""
    t = a.assessment

    def payload_refused():
        out = verify_payload(retention.store, t, m, seen, todo)
        for r in out:
            print(r, file=sys.stderr)
        return bool(out)
    root = retention.root
    target = os.path.join(root, *MANIFESTS[t].split("/"))
    ledger_at = os.path.join(root, *LEDGERS[t].split("/"))
    doc, _, bad = read_ledger(root, t, seen)
    inv = None
    if not bad:
        inv, _, why = read_inventory(root, seen)
        bad = [("RL03", f"{why[0][0]} {why[0][1]}")] if why else []
    if not bad:
        broken = ledger_continuity(root, t, doc)
        bad = [("RL04", f"{broken}: nothing is prepared")] if broken else []
    if not bad and doc is not None:
        bad = ledger_relations(doc, inv, m, t)
    if bad:
        for rule, msg in bad:
            print(Refusal(ledger_at, rule, msg), file=sys.stderr)
        return 1
    kit = None
    if a.arm:
        kit, why = kit_at(a.kit, a.kit_commit)
        if why:
            print(Refusal(a.kit, "RL06", why), file=sys.stderr)
            return 1
        bound = next((e for e in (doc or {"runs": []})["runs"] if e["arm"] == a.arm), None)
        if bound is not None and (bound["kit_commit"], bound["kit_tree"]) != (kit["commit"], kit["tree"]):
            print(Refusal(ledger_at, "RL12", f"the {a.arm} arm runs the kit at {bound['kit_commit']} (tree "
                                             f"{bound['kit_tree']}, its first run {bound['run']}), and --kit-commit "
                                             f"gives {kit['commit']} (tree {kit['tree']}): an arm's runs share one "
                                             "kit commit and tree"), file=sys.stderr)
            return 1
    if m.get("frozen") is not None:
        out = frozen_check(retention, t, m, seen)
        if out:
            for r in out:
                print(r, file=sys.stderr)
            return 1
        if payload_refused():
            return 1
        both = m["frozen"]["attribution"] is not None
        print(f"eligibility frozen on {m['frozen']['date']}: the sheet{' and the reference attribution record' if both else ''} "
              f"{'are' if both else 'is'} the frozen {'ones' if both else 'one'}")
        if not a.arm:
            print("  a run's workspace: prepare --arm baseline|candidate --kit-commit C --runner DIR")
            return 0
        return prepare_run(retention, m, seen, held, a, today, doc, inv, kit)
    sheet, record, good, out = eligibility_gate(retention, t, m, seen)
    if out:
        for r in out:
            print(r, file=sys.stderr)
        return 1
    if payload_refused():
        return 1
    new = dict(m)
    new["frozen"] = {
        "date": (today or today_utc()).isoformat(),
        "sheet": {"file": sheet_path(t), "sha256": sha256(sheet)},
        "attribution": None if record is None else {"file": attribution_reference(t), "sha256": sha256(record),
                                                    "rows": [good[k] for k in sorted(good)]},
    }
    wrong = manifest_refusals(new, t)
    if wrong:  # never written: the freeze must be a whole manifest that read_manifest() takes
        print(Refusal(target, "RM21", f"the freeze would not be a whole manifest: {wrong[0][1]}"), file=sys.stderr)
        return 1
    text = MANIFEST_HEAD + yaml.safe_dump(new, sort_keys=False, allow_unicode=True, width=10000)
    try:
        replace_manifest(root, t, text, seen)
    except PublishError as e:
        left = (f"; its temporary file could not be removed and is left: {', '.join(e.residual)}: delete it (the next "
                "prepare refuses while it is there, RM07)" if e.residual else "; its temporary file is removed")
        print(Refusal(target, "RM21", f"the freeze cannot be written ({e}): the manifest is as it was{left}"),
              file=sys.stderr)
        return 1
    print(f"eligibility frozen in {MANIFESTS[t]} on {new['frozen']['date']}")
    print(f"  sheet: {sheet_path(t)}, sha256 {new['frozen']['sheet']['sha256']}")
    if record is not None:
        print(f"  reference attribution record: {attribution_reference(t)}, sha256 "
              f"{new['frozen']['attribution']['sha256']}; "
              + (", ".join(f"{k} {good[k]['type']}" for k in sorted(good)) or "no row"))
    print("  both arms run under these hashes; group refuses if either changes")
    if not a.arm:
        print("  a run's workspace: prepare --arm baseline|candidate --kit-commit C --runner DIR")
        return 0
    return prepare_run(retention, new, seen, held, a, today, doc, inv, kit)


def cmd_group_or_report(a, today=None):
    sys.modules.setdefault("replay", sys.modules[__name__])
    import replay_group
    retention, m, seen, held, _ = consumer(a, today, lock=True)
    try:
        out = frozen_check(retention, a.assessment, m, seen)
        if out:
            for refusal in out:
                print(refusal, file=sys.stderr)
            return 1
        if a.cmd == "review-report":
            import replay_second
            name = replay_second.publish(a, retention, m, seen, today)
            print(f"review-report: {store_folder(a.assessment)}/{name}")
            return 0
        if a.cmd == "review-queue":
            import replay_queue
            count = replay_queue.publish(a, retention, m, seen, today)
            print(f"review-queue: {count} run(s) — {store_folder(a.assessment)}/review-queue.json")
            return 0
        if a.cmd == "report":
            import replay_reporting
            replay_reporting.publish(a, retention, m, seen, today)
            print(f"report: {a.assessment} — {store_folder(a.assessment)}/report.md")
            return 0
        count = replay_group.publish(a, retention, m, seen, today)
        both = m["frozen"]["attribution"] is not None
        print(f"group: the eligibility sheet{' and the reference attribution record' if both else ''} "
              f"{'are the ones' if both else 'is the one'} frozen on {m['frozen']['date']}")
        print(f"  {a.assessment}: {count} completed, collected run(s) grouped")
        return 0
    except (replay_group.LifecycleError, OSError, PublishError, ValueError) as exc:
        print(f"{a.cmd}: {exc}", file=sys.stderr)
        return 1
    finally:
        release(held)


# ---- withdrawal and the deletion inventory (story 1.2a) ----

# The engagement's deletion inventory (tools/replay.md, "Withdrawal and deletion"): control
# metadata in the engagement repository, apart from the retention record, which a person may
# replace. It lists every store the snapshot wrote to, every workspace registered before a run
# copies client data into it, every withdrawal and every confirmed purge. Nothing ever removes an entry: a withdrawal or a purge recorded here refuses
# processing under that leave (RT16) whatever a restored copy of the record says, and purge-check
# reads it with the record missing or damaged.
INVENTORY = "replay/inventory.yml"
INVENTORY_NAME = "inventory.yml"
INVENTORY_VERSION = 1
INVENTORY_FIELDS = ("inventory", "stores", "workspaces", "transitions", "withdrawals", "purges")
INVENTORY_ENTRIES = {  # part: the fields of each of its entries, each required
    "stores": ("store", "device", "decision_ref", "recorded"),
    "workspaces": ("path", "device", "assessment", "run", "decision_ref", "registered"),
    "transitions": ("store", "from_ref", "to_ref", "date", "record_ref"),
    "withdrawals": ("decision_ref", "withdrawn_ref", "date"),
    "purges": ("date", "attested_by", "decision_refs", "stores", "workspaces", "attested"),
}
# Parts written only once they have an entry (an inventory without one reads as one with none;
# story 3.1): a preparation pending, recorded before prepare makes anything at the registered
# path; its settlement, once the run is prepared, the workspace retained, or what was made
# verified removed; and what a failed preparation's rollback could not remove. A preparation
# pending and not settled, or a cleanup, stays unresolved until a purge confirmation reconciles
# its workspace (purge-check --resolved; the confirmation's resolved).
INVENTORY_OPTIONAL = {
    "pending": ("path", "assessment", "run", "recorded"),
    "settled": ("path", "assessment", "run", "outcome", "recorded"),
    "cleanups": ("path", "assessment", "run", "residual", "recorded"),
}
# Fields an entry holds only when they have a value: the workspaces a confirmation reconciled.
INVENTORY_ENTRY_OPTIONAL = {"purges": ("resolved",)}
SETTLED = ("prepared", "retained", "rolled_back")
RUN_ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}")
# What the tool cannot see, which the person attests at a purge (with any other item the leave
# names, --attest, given again at the confirmation and recorded in it).
ATTESTED = ("backups of the store, wherever they are kept",
            "copies the model provider retains under its own terms, as the leave names them")
INVENTORY_HEAD = ("# The replay deletion inventory, written by tools/replay.py (tools/replay.md, \"Withdrawal and\n"
                  "# deletion\"). Control metadata, no client data: commit it, never edit or delete it. Entries\n"
                  "# are only ever added; a withdrawal or a purge recorded here refuses processing under that\n"
                  "# leave whatever replay/retention.yml says (RT16).\n")
# The reasons the inventory, a workspace registration, withdraw and purge-check refuse.
INVENTORY_RULES = {
    "RI01": "the inventory cannot be read",
    "RI02": "the inventory is not a whole record of its form",
    "RI03": "the inventory's entries contradict each other, or one is not apart from the repository",
    "RI04": "a workspace is registered without the engagement's lock",
    "RI05": "the workspace's type or run id is malformed",
    "RI06": "the workspace is not an absolute path apart from the repository and every store",
    "RI07": "something is at the workspace's path already, its folder is not there, or it cannot be checked",
    "RI08": "the workspace or its run is registered already, or overlaps a registered workspace",
    "RI09": "the retention check, run again under the lock, refuses",
    "RI10": "the inventory cannot be written, or its write is not established on disk",
    "RI11": "the inventory appended to does not continue the copy committed at HEAD, or that cannot be checked: "
            "nothing is appended to it",
}
WITHDRAW_RULES = {
    "RW01": "the engagement repository's root cannot be found",
    "RW02": "the decision given is not a decision id, or is the leave's own",
    "RW03": "the decision register cannot be read",
    "RW04": "the decision is not in the register",
    "RW05": "the decision is in the register more than once",
    "RW06": "the retention record does not name the leave",
    "RW07": "the leave is withdrawn already, by another decision",
    "RW08": "the engagement's replay lock cannot be taken, or the repository is not the folder locked",
    "RW09": "the withdrawal cannot be written, or its write is not established on disk",
}
PURGE_RULES = {
    "RP01": "the engagement repository's root cannot be found",
    "RP02": "a store still holds something",
    "RP03": "a registered workspace is still there",
    "RP04": "a listed path is unavailable, changed, or cannot be checked: its deletion is not verified",
    "RP05": "nothing is known to delete",
    "RP06": "--confirm without --attested-by, or --attested-by without --confirm, or an empty item",
    "RP07": "the engagement's replay lock cannot be taken, or the repository is not the folder locked",
    "RP08": "the confirmation cannot be written, or its write is not established on disk",
    "RP09": "a confirmation is recorded already and the items attested now are not exactly the items of the one "
            "retried",
    "RP10": "a workspace has an unresolved cleanup: what a failed prepare could not remove is not reconciled "
            "(--resolved PATH), so its deletion is not verified, whatever is at its path",
}
REAUTHORIZE_RULES = {
    "RA01": "the engagement repository's root cannot be found",
    "RA02": "the decision given is not a decision id, or is the record's leave already",
    "RA03": "the decision register cannot be read",
    "RA04": "the decision is not in the register",
    "RA05": "the decision is in the register more than once",
    "RA06": "the retention record does not name the leave and an absolute store",
    "RA07": "the leave is withdrawn or its data purged: it is never transferred",
    "RA08": "the new decision is withdrawn or purged already, or the store's data passed through it already",
    "RA09": "no data is retained under the leave, or what is retained is not bound to it",
    "RA10": "a transition to another decision is recorded and the record does not name it yet",
    "RA11": "the engagement's replay lock cannot be taken, or the repository is not the folder locked",
    "RA12": "the transition cannot be written, or its write is not established on disk",
    "RA13": "the retention check does not hold for the leave that would authorize reading the retained data "
            "(expiry, withdrawal, the types covered, the store, the inventory): nothing of it is read",
}


class Indeterminate(PublishError):
    """The file may be in place, but publication or durability could not be confirmed.
    Callers cannot rely on either its absence or a durable registration."""


def ref_text(v):
    """A decision ref as the inventory keeps it: text, stripped, one line, not a placeholder; or None."""
    if not is_text(v) or holds_malformed(v):
        return None
    v = canon(v)
    return v if v and "\n" not in v and not is_placeholder(v) else None


def is_ref(v):
    """v is a decision ref as the inventory keeps it, exactly: never None."""
    return v is not None and ref_text(v) == v


def empty_inventory():
    return {"inventory": INVENTORY_VERSION, "stores": [], "workspaces": [], "transitions": [], "withdrawals": [],
            "purges": []}


def inventory_refusals(doc, root=None):
    """[(rule, message)]: RI02 when doc is not a whole inventory of its form, every entry with
    exactly its fields, each of its kind (a decision ref never null, in a list too); then RI03 when
    its entries contradict each other: a store and leave twice, a store's transitions not
    one-to-one (two from one leave, two to one leave, one to itself) or in a cycle, a workspace path or a run (type
    and id) registered twice, workspaces inside one another or inside a store, a leave withdrawn twice or by itself, a workspace purged that is not registered or
    purged twice, a leave purged twice, a purge of nothing; and, with root (every reader passes
    the repository's), a store or a workspace that overlaps the repository. Containment is checked
    each time the inventory is read, not only when an entry is written."""
    out = []
    if not isinstance(doc, dict):
        return [("RI02", "the inventory is a mapping of " + ", ".join(INVENTORY_FIELDS))]
    if holds_malformed(doc):
        return [("RI02", "the inventory holds a value its YAML tag cannot hold")]
    for k in INVENTORY_FIELDS:
        if k not in doc:
            out.append(("RI02", f"{k} is missing"))
    for k in doc:
        if k not in INVENTORY_FIELDS and k not in INVENTORY_OPTIONAL:
            out.append(("RI02", f"{k!r} is not a field of the inventory ({', '.join(INVENTORY_FIELDS)}, and "
                                f"{', '.join(INVENTORY_OPTIONAL)} once it has an entry)"))
    if "inventory" in doc and (type(doc["inventory"]) is not int or doc["inventory"] != INVENTORY_VERSION):
        out.append(("RI02", f"inventory is {INVENTORY_VERSION}, the version of its form; not {doc['inventory']!r}"))
    if out:
        return out

    def path(v):
        return isinstance(v, str) and path_ok(v) and os.path.isabs(v) and os.path.normpath(v) == v

    def text(v):
        return is_text(v) and bool(v.strip()) and not is_placeholder(v)

    kinds = {
        "store": path, "path": path, "decision_ref": is_ref, "withdrawn_ref": is_ref, "from_ref": is_ref,
        "to_ref": is_ref, "record_ref": is_ref,
        "device": lambda v: type(v) is int and v >= 0,
        "recorded": lambda v: as_day(v) is not None, "registered": lambda v: as_day(v) is not None,
        "date": lambda v: as_day(v) is not None,
        "assessment": lambda v: isinstance(v, str) and v in TYPES,
        "run": lambda v: isinstance(v, str) and RUN_ID.fullmatch(v) is not None, "attested_by": text,
        "decision_refs": lambda v: isinstance(v, list) and all(is_ref(x) for x in v),
        "stores": lambda v: isinstance(v, list) and all(path(x) for x in v),
        "workspaces": lambda v: isinstance(v, list) and all(path(x) for x in v),
        "attested": lambda v: isinstance(v, list) and len(v) > 0 and all(text(x) for x in v),
        "residual": lambda v: isinstance(v, list) and len(v) > 0 and all(text(x) for x in v),
        "outcome": lambda v: isinstance(v, str) and v in SETTLED,
        "resolved": lambda v: isinstance(v, list) and len(v) > 0 and all(path(x) for x in v),
    }
    parts = dict(INVENTORY_ENTRIES, **{k: f for k, f in INVENTORY_OPTIONAL.items() if k in doc})
    for part, fields in parts.items():
        entries = doc[part]
        if not isinstance(entries, list):
            out.append(("RI02", f"{part} is a list (empty when there is none), not {entries!r}"))
            continue
        extra = INVENTORY_ENTRY_OPTIONAL.get(part, ())
        for n, e in enumerate(entries, 1):
            label = f"{part} entry {n}"
            if not isinstance(e, dict) or set(e) - set(extra) != set(fields):
                out.append(("RI02", f"{label} has exactly the fields {', '.join(fields)}"
                                    + (f" (and {', '.join(extra)} when it has one)" if extra else "")))
                continue
            for k in list(fields) + [x for x in extra if x in e]:
                if not kinds[k](e[k]):
                    out.append(("RI02", f"{label}: {k} is malformed: {e[k]!r}"))
    if out:
        return out

    def twice(keys, what):
        seen = set()
        for k in keys:
            if k in seen:
                out.append(("RI03", f"{what} {k} is listed twice: each once"))
            seen.add(k)

    twice([(s["store"], s["decision_ref"]) for s in doc["stores"]], "the store and leave")
    ws = [w["path"] for w in doc["workspaces"]]
    twice(ws, "the workspace")
    twice([(w["assessment"], w["run"]) for w in doc["workspaces"]], "the run")
    for i, a in enumerate(ws):
        for b in ws[i + 1:]:
            if a != b and overlap(a, b):
                out.append(("RI03", f"the workspaces {a} and {b} overlap: each is a folder of its own"))
    stores = sorted({s["store"] for s in doc["stores"]})
    for a in ws:
        for s in stores:
            if overlap(a, s):
                out.append(("RI03", f"the workspace {a} and the store {s} overlap: a workspace is apart from every "
                                    "store"))
    if root is not None:
        for x in stores + ws:
            if overlap(x, root):
                out.append(("RI03", f"{x} and the engagement repository {root} overlap: never a store or a "
                                    "workspace of the inventory"))
    twice([(t["store"], t["from_ref"]) for t in doc["transitions"]], "the transition from")
    twice([(t["store"], t["to_ref"]) for t in doc["transitions"]], "the transition to")
    for n, t in enumerate(doc["transitions"], 1):
        if t["from_ref"] == t["to_ref"]:
            out.append(("RI03", f"transitions entry {n} leads from {t['from_ref']} to itself"))
    nxt = {(t["store"], t["from_ref"]): t["to_ref"] for t in doc["transitions"]}
    for (st, r) in nxt:
        walked = {r}
        while (st, r) in nxt:
            r = nxt[(st, r)]
            if r in walked:
                out.append(("RI03", f"the transitions of the store {st} run in a cycle through {r}"))
                break
            walked.add(r)
    # A transition carries retained data: its record_ref is the leave it leads from (what the record
    # named), and its chain, followed back, starts at an entry of the same store.
    prev = {(t["store"], t["to_ref"]): t["from_ref"] for t in doc["transitions"]}
    entries = {(s["store"], s["decision_ref"]) for s in doc["stores"]}
    for n, t in enumerate(doc["transitions"], 1):
        if t["record_ref"] != t["from_ref"]:
            out.append(("RI03", f"transitions entry {n}: record_ref {t['record_ref']} is not its from_ref "
                                f"{t['from_ref']}: the record named the leave the data passed from"))
        st, r, walked = t["store"], t["from_ref"], set()
        while (st, r) in prev and r not in walked:
            walked.add(r)
            r = prev[(st, r)]
        if (st, r) not in entries:
            out.append(("RI03", f"transitions entry {n} carries data the inventory does not hold: its chain starts "
                                f"at {r}, and the store {st} has no entry under it"))
    twice([w["decision_ref"] for w in doc["withdrawals"]], "the withdrawal of")
    for w in doc["withdrawals"]:
        if w["withdrawn_ref"] == w["decision_ref"]:
            out.append(("RI03", f"the leave {w['decision_ref']} is withdrawn by its own decision"))
    twice([r for p in doc["purges"] for r in p["decision_refs"]], "the purge of the leave")
    twice([x for p in doc["purges"] for x in p["workspaces"]], "the purge of the workspace")
    for n, p in enumerate(doc["purges"], 1):
        if not p["stores"] and not p["workspaces"]:
            out.append(("RI03", f"purges entry {n} confirms the deletion of nothing"))
        for x in p["workspaces"]:
            if x not in ws:
                out.append(("RI03", f"purges entry {n} names the workspace {x}, which is not registered"))
    reg = {w["path"]: (w["assessment"], w["run"]) for w in doc["workspaces"]}
    for part, what in (("pending", "the preparation pending of"), ("settled", "the settlement of"),
                       ("cleanups", "the cleanup of")):
        twice([c["path"] for c in doc.get(part, [])], what)
        for n, c in enumerate(doc.get(part, []), 1):
            if reg.get(c["path"]) != (c["assessment"], c["run"]):
                out.append(("RI03", f"{part} entry {n} names {c['path']}, which is not the workspace registered for "
                                    f"the {c['assessment']} run {c['run']}"))
    # A preparation's lifecycle (story 3.1): registered, then pending (recorded before anything is
    # made), then at most one of: settled (prepared, retained, rolled_back), or reconciled (the
    # path in the resolved of the one confirmation that confirms that workspace deleted). A
    # cleanup belongs to a pending preparation and is never settled. Each step on or after the one
    # before it.
    registered = {w["path"]: as_day(w["registered"]) for w in doc["workspaces"]}
    pending = {c["path"]: as_day(c["recorded"]) for c in doc.get("pending", [])}
    cleaned = {c["path"]: as_day(c["recorded"]) for c in doc.get("cleanups", [])}
    settled = {c["path"]: as_day(c["recorded"]) for c in doc.get("settled", [])}
    resolved = {x: (n, as_day(p["date"])) for n, p in enumerate(doc["purges"], 1) for x in p.get("resolved", [])}
    for n, c in enumerate(doc.get("pending", []), 1):
        day = registered.get(c["path"])
        if day and pending[c["path"]] < day:
            out.append(("RI03", f"pending entry {n}: {c['path']} is pending from {pending[c['path']]}, before it was "
                                f"registered ({day})"))
    for part, days in (("settled", settled), ("cleanups", cleaned)):
        for n, c in enumerate(doc.get(part, []), 1):
            if c["path"] not in pending:
                out.append(("RI03", f"{part} entry {n} {'settles' if part == 'settled' else 'cleans up after'} "
                                    f"{c['path']}, which has no preparation pending"))
            elif days[c["path"]] < pending[c["path"]]:
                out.append(("RI03", f"{part} entry {n}: {c['path']} is recorded on {days[c['path']]}, before its "
                                    f"preparation was pending ({pending[c['path']]})"))
            if part == "settled" and c["path"] in cleaned:
                out.append(("RI03", f"settled entry {n} settles {c['path']}, which has a cleanup: what rollback left "
                                    "is reconciled at a purge, never settled"))
            if part == "settled" and c["path"] in resolved:
                out.append(("RI03", f"settled entry {n} settles {c['path']}, which purges entry "
                                    f"{resolved[c['path']][0]} reconciles: a preparation is settled or reconciled, "
                                    "never both"))
    twice([x for p in doc["purges"] for x in p.get("resolved", [])], "the reconciliation of")
    for n, p in enumerate(doc["purges"], 1):
        for x in p["workspaces"]:
            if x in pending and x not in settled and x not in p.get("resolved", []):
                out.append(("RI03", f"purges entry {n} confirms {x} deleted, whose preparation is not settled, "
                                    "without reconciling it"))
            if x in settled and as_day(p["date"]) < settled[x]:
                out.append(("RI03", f"purges entry {n} confirms {x} deleted on {as_day(p['date'])}, before its "
                                    f"preparation was settled ({settled[x]})"))
        for x in p.get("resolved", []):
            if x not in pending:
                out.append(("RI03", f"purges entry {n} reconciles {x}, which has no preparation pending"))
                continue
            if x not in p["workspaces"]:
                out.append(("RI03", f"purges entry {n} reconciles {x}, a workspace it does not confirm deleted"))
            last = max(pending[x], cleaned.get(x, pending[x]))
            if resolved[x][1] < last:
                out.append(("RI03", f"purges entry {n} reconciles {x} on {resolved[x][1]}, before what it "
                                    f"reconciles was recorded ({last})"))
    return out


def preparations_to_reconcile(doc):
    """{path: why}: each registered workspace whose preparation is pending and not settled, or has
    a cleanup, reconciled by a purge confirmation or not. Until one reconciles it (its resolved),
    purge-check never takes it for deleted and refuses the confirmation (RP10)."""
    settled = {c["path"] for c in doc.get("settled", [])}
    out = {}
    for c in doc.get("pending", []):
        if c["path"] not in settled:
            out[c["path"]] = (f"the preparation of the {c['assessment']} run {c['run']}, pending since "
                              f"{as_day(c['recorded'])}, never settled: whether what it made is removed is not known")
    for c in doc.get("cleanups", []):
        out[c["path"]] = (f"a failed prepare of the {c['assessment']} run {c['run']} could not remove: "
                          f"{'; '.join(c['residual'])} (recorded {as_day(c['recorded'])})")
    return out


def read_control(root, rel, seen=None):
    """ROOT/rel (replay/retention.yml, replay/inventory.yml, a type's manifest), a control file,
    read under one policy: the root, then each folder of rel, each opened from the one before it
    with O_NOFOLLOW and O_DIRECTORY (open_folder(), sub_folder(); identities into seen), the file
    checked in its folder without following a link (a regular file), opened relative to it with
    O_NOFOLLOW, and the file opened the one checked. (bytes, its stat, None); (None, None, None)
    when a folder on the way or the file is confirmed absent; (None, None, why) otherwise: a link,
    not a folder or not a regular file, changed while it was checked, or this system cannot open
    this way."""
    if not DIR_FD:
        return None, None, ("this system cannot open a folder without following a symbolic link (O_NOFOLLOW, "
                            "O_DIRECTORY and dir_fd), so no control file is read")
    seen = {} if seen is None else seen
    *folders, name = rel.split("/")
    fd, why = open_folder(root, None, root, seen)
    if why:
        return None, None, why
    path = root
    for part in folders:
        path = os.path.join(path, part)
        try:
            sub, why = sub_folder(fd, part, path, seen)
        finally:
            os.close(fd)
        if why:
            return None, None, f"{why}: a control file is read in the repository's own folders only"
        if sub is None:
            return None, None, None
        fd = sub
    path = os.path.join(path, name)
    try:
        got, why = entry_in(fd, name)
        if why:
            return None, None, f"{path}: {why}"
        if got is None:
            return None, None, None
        if stat.S_ISLNK(got[2]):
            return None, None, f"{path} is a symbolic link: a control file is never read through one"
        if not stat.S_ISREG(got[2]):
            return None, None, f"{path} is not a regular file"
        try:
            ffd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
        except OSError as e:
            return None, None, f"{path} cannot be opened ({e.strerror or e})"
        try:
            st = os.fstat(ffd)
            if not stat.S_ISREG(st.st_mode) or (st.st_dev, st.st_ino) != got[:2]:
                return None, None, f"{path} {CHANGED}"
            chunks = []
            while True:
                b = os.read(ffd, 1 << 16)
                if not b:
                    break
                chunks.append(b)
        except OSError as e:
            return None, None, f"{path} cannot be read ({e.strerror or e})"
        finally:
            os.close(ffd)
    finally:
        os.close(fd)
    return b"".join(chunks), st, None


def read_inventory(root, seen=None):
    """The inventory at ROOT/replay/inventory.yml, read with read_control() (seen: the folders the
    caller's lock checked, each still that one): (the record or None
    when confirmed absent, its identity (device, inode) or None, [(rule, message)]). It is read
    whole (inventory_refusals(), containment against the repository included); a key given twice
    refuses. One that cannot be read, or is not whole, is never taken for absent: the caller
    refuses."""
    where = os.path.join(root, *INVENTORY.split("/"))
    data, st, why = read_control(root, INVENTORY, seen)
    if why:
        return None, None, [("RI01", f"{why}: the inventory cannot be read")]
    if data is None:
        return None, None, []
    try:
        doc = yaml.load(data.decode("utf-8"), Loader=Loader)
    except DuplicateKey as e:
        return None, None, [("RI01", f"{where}: {e}")]
    except (yaml.YAMLError, UnicodeError, ValueError, TypeError, AttributeError, OverflowError, RecursionError) as e:
        return None, None, [("RI01", f"{where} is not YAML: {(str(e).splitlines() or [type(e).__name__])[0]}")]
    wrong = inventory_refusals(doc, root)
    if wrong:
        return None, None, [(r, f"{where}: {m}") for r, m in wrong]
    return doc, (st.st_dev, st.st_ino), []


def revoked(inv, ref):
    """Why processing under the leave ref refuses by the inventory inv: its withdrawal or its
    purge recorded there; None when neither is."""
    for w in inv["withdrawals"]:
        if w["decision_ref"] == ref:
            return (f"the inventory ({INVENTORY}) records the withdrawal of the leave {ref} by {w['withdrawn_ref']} on "
                    f"{as_day(w['date'])}: a record that says otherwise is a stale copy and never authorizes "
                    "processing again; stop and deletion stay possible")
    for p in inv["purges"]:
        if ref in p["decision_refs"]:
            return (f"the inventory ({INVENTORY}) records the purge of the leave {ref}'s data, confirmed on "
                    f"{as_day(p['date'])}: processing under it refuses for good")
    return None


class LedgerCommit:
    """Rollback is safe until a link or rename may have made this run visible."""

    def __init__(self):
        self.state = "unpublished"
        self.temporary = None


def publish_control(root, name, text, ident, mode, seen=None, folder="replay", ledger=None):
    """ROOT/FOLDER/NAME (replay/ by default; a run ledger's folder for story 3.1) replaced by text,
    under the engagement's lock. Three outcomes, kept apart:
    - not published: PublishError, raised before the file is in place; the temporary file is
      removed, and named (residual) when it could not be;
    - published but not established on disk: Indeterminate, when the folder cannot be flushed
      after the rename or link: the new file may or may not survive a crash;
    - durably committed: returns the list of temporary files left behind (normally none): a
      cleanup failure after publication is reported apart, never as a failure to publish.
    The text is written to a fresh temporary file (.NAME.*.partial) in replay/, opened from the
    root down without following a link, given mode and flushed (fsync); it is published by
    rename over the file, which must still be the one read (ident, its device and inode, checked
    before the temporary file is made and again just before the rename), or, when ident is None
    (the file absent when read), by a hard link that never replaces one; then replay/ itself is
    flushed (fsync). seen carries the transaction's identities (the repository folder the lock is
    held on, and replay/ as the reads found it): the folders opened to publish must still be those,
    or nothing is published (CHANGED)."""
    fd, why = open_folders(root, folder, seen)
    if why:
        raise PublishError(why, [])

    def same():
        try:
            st = os.stat(name, dir_fd=fd, follow_symlinks=False)
        except FileNotFoundError:
            st = None
        if ident is None and st is not None:
            raise OSError(f"{folder}/{name} appeared while it was written")
        if ident is not None and (st is None or not stat.S_ISREG(st.st_mode) or (st.st_dev, st.st_ino) != ident):
            raise OSError(f"{folder}/{name} is not the file read (another is there now)")

    tmp, left = None, []
    try:
        try:
            same()
            for _ in range(100):
                cand = f".{name}.{os.getpid()}.{os.urandom(6).hex()}.partial"
                try:
                    tfd = os.open(cand, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=fd)
                except FileExistsError:
                    continue
                tmp = cand
                break
            else:
                raise OSError("no temporary name could be made")
            try:
                os.fchmod(tfd, mode)
                view = memoryview(text.encode("utf-8"))
                while view:
                    n = os.write(tfd, view)
                    if n <= 0:
                        raise OSError("nothing could be written")
                    view = view[n:]
                os.fsync(tfd)
            finally:
                os.close(tfd)
            same()
            if ledger is not None:
                # An interrupt can arrive after the system call but before Python
                # resumes. Only a definite syscall failure permits rollback.
                ledger.temporary = os.path.join(root, *folder.split("/"), tmp)
                ledger.state = "uncertain"
            if ident is None:
                os.link(tmp, name, src_dir_fd=fd, dst_dir_fd=fd, follow_symlinks=False)
            else:
                os.rename(tmp, name, src_dir_fd=fd, dst_dir_fd=fd)
                tmp = None
        except (OSError, KeyboardInterrupt) as e:
            if ledger is None and isinstance(e, KeyboardInterrupt):
                raise
            message = getattr(e, "strerror", None) or str(e) or type(e).__name__
            if ledger is not None and ledger.state == "uncertain":
                # Even an I/O error can arrive after a successful rename. Only
                # roll back if the previous ledger (or its absence) is confirmed.
                try:
                    same()
                except OSError as check:
                    if tmp is None or entry_in(fd, tmp) == (None, None):
                        ledger.temporary = None
                    raise Indeterminate(f"{message}: {check}", []) from e
                ledger.state = "unpublished"
            if tmp is not None:
                try:
                    os.unlink(tmp, dir_fd=fd)
                except FileNotFoundError:
                    pass
                except OSError:
                    left.append(os.path.join(root, *folder.split("/"), tmp))
            raise PublishError(message, left) from e
        # Published. The temporary name a link left is removed; a failure there is reported apart.
        if tmp is not None:
            try:
                os.unlink(tmp, dir_fd=fd)
            except FileNotFoundError:
                pass
            except OSError:
                left.append(os.path.join(root, *folder.split("/"), tmp))
        if ledger is not None and not left:
            ledger.temporary = None
        try:
            os.fsync(fd)
            if ledger is not None:
                ledger.state = "committed"
        except OSError as e:
            raise Indeterminate(f"{folder}/{name} is published, but {folder}/ cannot be flushed to disk "
                                f"({e.strerror or e}): whether it survives a crash is not established", left) from e
    finally:
        os.close(fd)
    return left


def write_inventory(root, doc, ident, seen=None):
    """The inventory published (publish_control()), only as a whole record: one that
    inventory_refusals() would refuse is never written (PublishError). Returns the temporary files
    left behind after a durable publication."""
    wrong = inventory_refusals(doc, root)
    if wrong:
        raise PublishError(f"the inventory would not be whole: {wrong[0][1]}", [])
    text = INVENTORY_HEAD + yaml.safe_dump(doc, sort_keys=False, allow_unicode=True, width=10000)
    return publish_control(root, INVENTORY_NAME, text, ident, 0o644, seen)


def publish_failure(e):
    """What a failed publication means, for its refusal: not written (nothing left of it, or its
    temporary file named), or published but not established on disk."""
    if isinstance(e, Indeterminate):
        what = f"{e}: it may be there, and is not taken as written"
    else:
        what = f"{e}; it is not written"
    return what + (residual_note(e) or ("" if isinstance(e, Indeterminate) else "; nothing is left of it"))


# What a write that reported a failure, its entry found on a fresh read, does not establish: said
# alike of a pending record, a settlement and a cleanup (preparation_note()).
UNDURABLE = "whether it survives a crash is not established"


def residual_note(e):
    """The temporary files a failed publication (PublishError e) left, named whatever the
    publication is taken to be (not written, published, or uncertain); empty when none is left."""
    return f"; a temporary file could not be removed and is left: {', '.join(e.residual)}: delete it" if e.residual else ""


def leftovers_note(left):
    """The line a command prints after a durable publication that left a temporary file."""
    if left:
        print(f"  written; a temporary file could not be removed and is left: {', '.join(left)}: delete it")


def settle(root, ident, seen=None, rel=INVENTORY):
    """Before relying on a visible inventory or ledger after an interruption,
    flush the exact file we read and its containing directory again."""
    folder, name = posixpath.split(rel)
    fd, why = open_folders(root, folder, seen)
    if why:
        return why
    try:
        try:
            ffd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
        except OSError as e:
            return f"{rel} cannot be opened ({e.strerror or e})"
        try:
            st = os.fstat(ffd)
            if (st.st_dev, st.st_ino) != ident:
                return f"{rel} {CHANGED}"
            os.fsync(ffd)
        finally:
            os.close(ffd)
        os.fsync(fd)
    except OSError as e:
        return (f"{rel} and {folder}/ cannot be flushed to disk ({e.strerror or e}): whether the entry found "
                "survives a crash is not established")
    finally:
        os.close(fd)
    return None


def committed_inventory(root, rel=INVENTORY):
    """The inventory (or another control file, rel: a run ledger, story 3.1) as committed at HEAD,
    read with one git command: (its text or None when HEAD
    has none or there is no commit yet, None) or (None, why git cannot tell). Only the copy at
    HEAD is compared: an inventory restored before it was ever committed, a copy restored and
    committed again, or a copy on another branch only, is not seen (tools/replay.md, "What the
    inventory guarantees")."""
    try:
        r = subprocess.run(["git", "-C", root, "cat-file", "--batch"], capture_output=True,
                           input=f"HEAD:{rel}\n".encode())
    except OSError as e:
        return None, f"git cannot be run ({e.strerror or e})"
    if r.returncode != 0:
        return None, f"git cat-file fails: {(r.stderr.decode(errors='replace').strip().splitlines() or ['no reason'])[-1]}"
    head, _, data = r.stdout.partition(b"\n")
    f = head.split()
    if len(f) == 2 and f[1] == b"missing":
        return None, None
    if len(f) != 3 or f[1] != b"blob" or not f[2].isdigit() or len(data) < int(f[2]):
        return None, "git cat-file answered what is not a file"
    return data[:int(f[2])].decode("utf-8", "replace"), None


def inventory_continuity(root, inv):
    """Why the working inventory inv (None: absent) does not continue the copy committed at HEAD,
    or None. Entries are only ever added, so each part of the committed copy is the start of the
    same part now; an absent inventory continues no committed one."""
    text, why = committed_inventory(root)
    if why:
        return f"whether the inventory continues the copy committed at HEAD cannot be checked ({why})"
    if text is None:
        return None
    try:
        old = yaml.load(text, Loader=Loader)
    except (yaml.YAMLError, ValueError, TypeError, AttributeError, OverflowError, RecursionError):
        old = None
    if inventory_refusals(old):
        return "the copy committed at HEAD is not a whole inventory: it cannot be compared"
    if inv is None:
        return ("HEAD holds the inventory and the working tree has none: a missing inventory is never taken for an "
                "empty one; restore it from git")
    for part in list(INVENTORY_ENTRIES) + list(INVENTORY_OPTIONAL):
        if inv.get(part, [])[:len(old.get(part, []))] != old.get(part, []):
            return (f"its {part} do not continue the copy committed at HEAD: an entry was removed or changed (an "
                    "older copy restored?); entries are only ever added: restore the latest from git")
    return None


def manifests_there(root):
    """The types whose manifest is in the repository, by its path alone (nothing is opened, so a
    manifest is read only by its consumers): [types]. One whose presence cannot be told is taken
    as there, never as absent: the inventory must then account for it, and its consumers refuse
    it on their own."""
    out = []
    for t in TYPES:
        try:
            os.lstat(os.path.join(root, *MANIFESTS[t].split("/")))
        except (FileNotFoundError, NotADirectoryError):
            continue
        except OSError:
            pass
        out.append(t)
    return out


def chain(inv, store, start):
    """The decisions retained data in store passes through from the leave start, following the
    inventory's transitions (reauthorize): [start, ..., the current one]. inventory_refusals()
    holds them one-to-one and without a cycle; a cycle met all the same ends the walk."""
    nxt = {t["from_ref"]: t["to_ref"] for t in inv["transitions"] if t["store"] == store}
    out = [start]
    while out[-1] in nxt and nxt[out[-1]] not in out:
        out.append(nxt[out[-1]])
    return out


def inventory_processing(root, ref, store):
    """The inventory's part of the retention check for processing: [(rule, message)]. RT17: the
    inventory cannot be read or is not whole; does not continue the copy committed at HEAD, or
    is absent while HEAD holds one (inventory_continuity()); absent while a manifest is there
    (replay activity known; a retention record on its own is not). RT16: a withdrawal or a purge
    recorded of the leave ref, or of any leave the store's data passed through to reach it. RT18:
    retained data not bound to the leave: a manifest there, and the store's entries (each written
    with its manifest's leave, under the lock, before the snapshot copied anything; those of a
    purged leave aside) are none, or one does not lead to ref through the recorded transitions.
    An engagement whose data predates the inventory refuses so (fresh engagements only); a leave
    reaches data retained under another only by a recorded transition (reauthorize)."""
    inv, _, why = read_inventory(root)
    if why:
        return [("RT17", f"{why[0][0]} {why[0][1]}: processing refuses until the inventory is whole again")]
    broken = inventory_continuity(root, inv)
    if broken:
        return [("RT17", broken)]
    there = manifests_there(root)
    if inv is None:
        if there:
            return [("RT17", f"the inventory is missing, and replay activity is known (the {' and '.join(there)} "
                             "manifest): a missing inventory is never taken for an empty one; restore it, or, for "
                             "data retained before the inventory existed, delete that data and snapshot again (fresh "
                             "engagements only)")]
        return []
    if ref is None:
        return []
    purged = {r for p in inv["purges"] for r in p["decision_refs"]}
    starts = sorted({s["decision_ref"] for s in inv["stores"] if s["store"] == store} - purged)
    out = []
    for r in sorted(set(x for st in starts for x in chain(inv, store, st)) | {ref}):
        hit = revoked(inv, r)
        if hit and (r == ref or ref in chain(inv, store, r)):
            out.append(("RT16", hit))
    if out:
        return out
    if there and not starts:
        out.append(("RT18", f"the inventory records no store {store} for the leave {ref}, and replay activity is known "
                            f"(the {' and '.join(there)} manifest): data retained before the inventory recorded it "
                            "(fresh engagements only), or under another store; delete it and snapshot again"))
    for st in starts:
        path = chain(inv, store, st)
        if path[-1] != ref:
            out.append(("RT18", f"the store {store} holds data retained under the leave {st}"
                                + (f", transferred to {path[-1]} ({' -> '.join(path)})" if len(path) > 1 else "")
                                + f", not {ref}: a leave reaches data retained under another only by a recorded "
                                  "transition (reauthorize)"))
    return out


def note_store(retention, today, seen=None):
    """Under the engagement's lock, before the snapshot copies any client data into the store:
    the store (canonical, with the device it is on) and the leave recorded in the inventory, once,
    and durably, so that purge-check lists it whatever later happens to the retention record.
    None when it is recorded (now or before), else why not (the snapshot refuses, RS30, and copies
    nothing): the inventory unreadable, the store unavailable, a write that failed or whose
    durability is not established. An entry found already is relied on only when the store is
    still on the device it records and the entry is established on disk (settle()). seen: the
    lock's identities, carried into every read and the publication."""
    inv, ident, why = read_inventory(retention.root, seen)
    if why:
        return f"{why[0][0]} {why[0][1]}"
    broken = inventory_continuity(retention.root, inv)
    if broken:  # the very inventory appended to, not only the one the retention check read
        return f"RI11 {broken}"
    doc = inv or empty_inventory()
    ref = ref_text(retention.record["decision_ref"])
    try:
        st = os.stat(retention.store, follow_symlinks=False)
    except OSError as e:
        return f"the store {retention.store} cannot be checked ({e.strerror or e})"
    dev = st.st_dev
    if seen is not None and seen.setdefault(retention.store, (st.st_dev, st.st_ino)) != (st.st_dev, st.st_ino):
        return f"the store {retention.store} {CHANGED}"
    found = next((s for s in doc["stores"] if s["store"] == retention.store and s["decision_ref"] == ref), None)
    # The store's current incarnation is its entries not purged: one device. A purged entry is
    # history (its deletion was verified when it was confirmed), so a new volume at the same path
    # starts a new incarnation only once everything retained on the old one is purged.
    purged = {r for p in doc["purges"] for r in p["decision_refs"]}
    other = sorted({s["device"] for s in doc["stores"] if s["store"] == retention.store
                    and s["decision_ref"] not in purged and s["device"] != dev})
    if found is None and other:
        return (f"the inventory records data in the store {retention.store} not yet purged on device "
                f"{', '.join(map(str, other))}, and the store is on device {dev} now: one store is on one device "
                "until what it retained there is purged")
    if found is not None:
        if found["device"] != dev:
            return (f"the inventory records the store {retention.store} under {ref} on device {found['device']}, and "
                    f"it is on device {dev} now: another volume at that path (remounted or replaced); what was "
                    "written where is not established")
        return settle(retention.root, ident, seen)
    doc["stores"].append({"store": retention.store, "device": dev, "decision_ref": ref,
                          "recorded": today.isoformat()})
    try:
        leftovers_note(write_inventory(retention.root, doc, ident, seen))
    except PublishError as e:
        return publish_failure(e)
    return None


def register_workspace(retention, assessment, run, path, held, seen, today=None, decisions=None):
    """Register a run's workspace in the inventory before anything is made at its path or any
    client data is copied into it (prepare --arm calls this, then makes the workspace).
    held is the descriptor engagement_lock() returned for retention.root (its identity in seen):
    the caller holds the lock. retention is the caller's; this function does not trust it to be
    fresh: once the lock is checked, it runs the retention check again, for the type, and uses
    that result (RI09 names the reason it refuses with). Each phase stops at its first refusal,
    before the next reads anything: the lock (RI04); the type (RI05); the retention check for it
    (RI09); the run id (RI05); the path absolute, apart from the repository and the store (RI06);
    nothing at the path yet (RI07); the inventory whole (RI01 to RI03), the path apart from every
    store it lists (RI06), the path and the run not registered, the path inside no registered
    workspace and none inside it (RI08); the folder it is made in there, its device recorded
    (RI07). Then the entry is published, durably (RI10).
    (the canonical path registered, []) or (None, refusals); nothing is made at the path on any
    refusal, and the caller makes nothing there either (RI10 includes a write whose durability is
    not established)."""
    root = retention.root
    where = os.path.join(root, *INVENTORY.split("/"))
    day = today or today_utc()
    try:
        st = os.fstat(held) if isinstance(held, int) and not isinstance(held, bool) else None
    except OSError:
        st = None
    why = None
    if st is None or not stat.S_ISDIR(st.st_mode) or (st.st_dev, st.st_ino) != seen.get(root):
        why = "the descriptor given is not the engagement's lock on its repository folder"
    else:
        try:
            fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except (OSError, AttributeError) as e:
            why = f"the engagement's lock is not held by the descriptor given ({getattr(e, 'strerror', None) or e})"
        else:
            why = lock_holds(root, root, seen, "when the workspace was registered")
    if why:
        return None, [Refusal(where, "RI04", f"{why}: a workspace is registered under the engagement's lock only")]
    if not (isinstance(assessment, str) and assessment in TYPES):
        return None, [Refusal(where, "RI05", f"the type is {' or '.join(TYPES)}, not {assessment!r}")]
    fresh, refusals = check_retention(root, decisions, retention.store, day, assessment=assessment)
    if refusals:
        return None, [Refusal(where, "RI09", f"the retention check under the lock refuses: {r.rule} {r.message}")
                      for r in refusals]
    retention = fresh
    if not (isinstance(run, str) and RUN_ID.fullmatch(run)):
        return None, [Refusal(where, "RI05", f"the run id is letters, digits, '.', '_' and '-', first a letter or a "
                                             f"digit, at most 64; not {run!r}")]
    if not (isinstance(path, str) and path_ok(path) and os.path.isabs(path)):
        return None, [Refusal(where, "RI06", f"the workspace is an absolute path, not {path!r}")]
    canonical = os.path.realpath(path)
    out = []
    if overlap(canonical, root):
        out.append(Refusal(where, "RI06", f"the workspace {canonical} and the engagement repository {root} overlap: "
                                          "client data stays out of its git history"))
    if overlap(canonical, retention.store):
        out.append(Refusal(where, "RI06", f"the workspace {canonical} and the store {retention.store} overlap: "
                                          "the runner reads nothing of the store but its own inputs"))
    if out:
        return None, out
    try:
        os.lstat(canonical)
    except FileNotFoundError:
        pass
    except OSError as e:
        return None, [Refusal(where, "RI07", f"whether {canonical} is there cannot be checked ({e.strerror or e}): "
                                             "never taken for absent")]
    else:
        return None, [Refusal(where, "RI07", f"{canonical} is there already: a workspace is registered before it is "
                                             "made, so nothing at its path escapes the inventory")]
    inv, ident, why = read_inventory(root, seen)
    if why:
        return None, [Refusal(where, r, m) for r, m in why]
    broken = inventory_continuity(root, inv)
    if broken:  # the very inventory appended to, not only the one the retention check read
        return None, [Refusal(where, "RI11", f"{broken}: the workspace is not registered in it; make nothing at its "
                                             "path")]
    doc = inv or empty_inventory()
    ref = ref_text(retention.record["decision_ref"])
    for s in sorted({s["store"] for s in doc["stores"]}):
        if overlap(canonical, s):
            out.append(Refusal(where, "RI06", f"the workspace {canonical} and the store {s} the inventory lists "
                                              "overlap"))
    for w in doc["workspaces"]:
        if overlap(canonical, w["path"]):
            out.append(Refusal(where, "RI08", f"{canonical} {'is' if canonical == w['path'] else 'overlaps'} the "
                                              f"workspace registered for {w['assessment']} {w['run']} "
                                              f"({w['path']}): each workspace once, a folder of its own"))
        if (w["assessment"], w["run"]) == (assessment, run):
            out.append(Refusal(where, "RI08", f"the {assessment} run {run} has a workspace registered already "
                                              f"({w['path']}): a run id is never reused"))
    if out:
        return None, out
    parent = os.path.dirname(canonical)
    try:
        pst = os.stat(parent, follow_symlinks=False)
        if not stat.S_ISDIR(pst.st_mode):
            raise NotADirectoryError(errno.ENOTDIR, "not a folder")
    except OSError as e:
        return None, [Refusal(where, "RI07", f"the workspace's folder {parent} is not there or cannot be checked "
                                             f"({e.strerror or e}): it is made before the workspace is registered")]
    doc["workspaces"].append({"path": canonical, "device": pst.st_dev, "assessment": assessment, "run": run,
                              "decision_ref": ref, "registered": day.isoformat()})
    try:
        leftovers_note(write_inventory(root, doc, ident, seen))
    except PublishError as e:
        return None, [Refusal(where, "RI10", f"the workspace cannot be registered ({publish_failure(e)}): make "
                                             "nothing at its path")]
    return canonical, []


def read_record_file(root, seen=None):
    """The retention record for withdraw, which rewrites it: (text, its identity, its permission
    bits, the record as a mapping, None) or (None, None, None, None, why). Read with
    read_control() (never through a link, a regular file, the file opened the one checked); parsed
    with the record's loader (a key given twice refuses); its decision_ref must be usable text,
    the leave the withdrawal names. Its other fields are not checked: a damaged record is still
    withdrawn."""
    where = os.path.join(root, RECORD)
    data, st, why = read_control(root, RECORD, seen)
    if why:
        return None, None, None, None, why
    if data is None:
        return None, None, None, None, f"there is no record at {where}"
    try:
        text = data.decode("utf-8")
    except UnicodeError as e:
        return None, None, None, None, f"{where} cannot be read ({e})"
    try:
        doc = yaml.load(text, Loader=Loader)
    except (yaml.YAMLError, ValueError, TypeError, AttributeError, OverflowError, RecursionError) as e:
        return None, None, None, None, f"{where} is not YAML: {(str(e).splitlines() or [type(e).__name__])[0]}"
    if not isinstance(doc, dict):
        return None, None, None, None, f"{where} is not a mapping"
    if ref_text(doc.get("decision_ref")) is None:
        return None, None, None, None, (f"the record's decision_ref is missing or not usable text "
                                        f"({doc.get('decision_ref')!r})")
    return text, (st.st_dev, st.st_ino), stat.S_IMODE(st.st_mode), doc, None


def record_set(text, doc, key, ref):
    """The record's text with key (withdrawn_ref, decision_ref) set to ref, every other line as it
    was (comments kept): (text, None), or (None, why) when the line cannot be rewritten so that
    the result reads as the same record with key ref and nothing else changed. A key not there
    is added as the last line."""
    line = re.compile(re.escape(key) + r"[ \t]*:")
    lines = text.splitlines(keepends=True)
    hits = [i for i, x in enumerate(lines) if line.match(x)]
    if hits:
        i = hits[0]
        nxt = lines[i + 1] if i + 1 < len(lines) else ""
        if nxt[:1] in (" ", "\t", "-"):
            return None, f"{key}'s value runs over more than one line"
        lines[i] = f"{key}: {ref}\n"
    else:
        if lines and not lines[-1].endswith("\n"):
            lines[-1] += "\n"
        lines.append(f"{key}: {ref}\n")
    new = "".join(lines)
    try:
        got = yaml.load(new, Loader=Loader)
    except (yaml.YAMLError, ValueError, TypeError, AttributeError, OverflowError, RecursionError):
        got = None
    if (not isinstance(got, dict) or got.get(key) != ref or set(got) != set(doc) | {key}
            or any(repr(got[k]) != repr(doc[k]) for k in doc if k != key)):
        return None, f"the rewritten record would not read as the same record with {key} set"
    return new, None


def register_refusal(root, decisions, ref, where, rules, what):
    """Whether ref is exactly one decision of the register (ROOT/decisions.md unless decisions),
    for withdraw and reauthorize: None, or the Refusal, under rules (unreadable, absent, listed
    more than once). what names the act the decision records."""
    reg_path = decisions or os.path.join(root, REGISTER)
    try:
        with open(reg_path, encoding="utf-8") as f:
            register = parse_decisions(f.read())
    except (OSError, UnicodeError) as e:
        return Refusal(where, rules[0], f"cannot read the register {reg_path}: {e}")
    if register is None:
        return Refusal(where, rules[0], f"{reg_path} has no table with ID and Decided by")
    state = register_lookup(ref, register)
    if state == "absent":
        return Refusal(where, rules[1], f"{ref} is not in the decision register {reg_path}: the {what} is recorded "
                                        "as a decision first")
    if state == "duplicate":
        return Refusal(where, rules[2], f"{ref} is in the decision register {reg_path} more than once: a {what} "
                                        "names one decision")
    return None


def cmd_withdraw(a, today=None):
    """withdraw D-NN: the engagement's lock (RW08), then, under it, withdraw_locked()."""
    root = repo_root(a.repo)
    if root is None:
        print(Refusal(a.repo, "RW01", "not inside a git repository: the record and the inventory are read at its "
                                      "root (git rev-parse --show-toplevel)"), file=sys.stderr)
        return 1
    ref = ref_text(a.decision)
    if ref is None:
        print(Refusal("withdraw", "RW02", f"the withdrawal names one decision of the register, as text: not "
                                          f"{a.decision!r}"), file=sys.stderr)
        return 1
    seen = {}
    lock, why = engagement_lock(root, seen)
    if why:
        print(Refusal(root, "RW08", why), file=sys.stderr)
        return 1
    try:
        locked, root = root, repo_root(a.repo)
        why = lock_holds(locked, root, seen, "after the lock was taken") if root else "the repository is gone"
        if why:
            print(Refusal(locked, "RW08", why), file=sys.stderr)
            return 1
        return withdraw_locked(root, ref, a.decisions, today or today_utc(), seen)
    finally:
        release(lock)


def withdraw_locked(root, ref, decisions, day, seen=None):
    """withdraw, under the engagement's lock. The tool checks that ref is one decision of the
    register, not what it says: that the decision withdraws the leave is the person's judgment
    (tools/replay.md, "Withdrawal and deletion"). Every check runs before anything is written: the
    inventory whole (RI01 to RI03) and continuing the copy committed at HEAD (RI11); the record
    names the leave (RW06); ref is not the leave's
    own decision (RW02); ref is exactly one decision of the register (RW03 to RW05); the leave is
    not withdrawn by another decision, in the inventory or in the record (RW07). Then the
    withdrawal is published, the inventory first (the durable evidence, which refuses processing
    on its own, RT16), then withdrawn_ref in the record. A retry with the same decision keeps the
    first entry, its date included, relies on it once it is established on disk (settle(); RW09
    otherwise), and completes the record if it was not rewritten. seen: the lock's identities,
    carried into every read and publication."""
    where = os.path.join(root, RECORD)
    inv_at = os.path.join(root, *INVENTORY.split("/"))
    inv, inv_ident, why = read_inventory(root, seen)
    if why:
        for r, m in why:
            print(Refusal(inv_at, r, m), file=sys.stderr)
        return 1
    broken = inventory_continuity(root, inv)
    if broken:
        print(Refusal(inv_at, "RI11", f"{broken}: the withdrawal is not appended to it; nothing is written"),
              file=sys.stderr)
        return 1
    text, ident, mode, rec, why = read_record_file(root, seen)
    if why:
        print(Refusal(where, "RW06", f"{why}: the withdrawal is recorded against the leave the record names; "
                                     "while the record is missing or damaged no processing runs (RT01 to RT05)"),
              file=sys.stderr)
        return 1
    leave = ref_text(rec["decision_ref"])
    if ref == leave:
        print(Refusal(where, "RW02", f"{ref} is the leave itself: a later decision of the register withdraws it"),
              file=sys.stderr)
        return 1
    wrong = register_refusal(root, decisions, ref, where, ("RW03", "RW04", "RW05"), "withdrawal")
    if wrong:
        print(wrong, file=sys.stderr)
        return 1
    doc = inv or empty_inventory()
    earlier = next((w for w in doc["withdrawals"] if w["decision_ref"] == leave), None)
    if earlier is not None and earlier["withdrawn_ref"] != ref:
        print(Refusal(inv_at, "RW07", f"the leave {leave} was withdrawn by {earlier['withdrawn_ref']} on "
                                      f"{as_day(earlier['date'])}: that withdrawal and its date are kept; nothing "
                                      "is written"), file=sys.stderr)
        return 1
    w = rec.get("withdrawn_ref")
    if ref_text(w) is not None and ref_text(w) != ref:
        print(Refusal(where, "RW07", f"the record says the leave {leave} is withdrawn by {ref_text(w)}: one "
                                     "withdrawal is kept; nothing is written"), file=sys.stderr)
        return 1
    new_text, why_not = (None, None) if ref_text(w) == ref else record_set(text, rec, "withdrawn_ref", ref)
    if earlier is not None:
        why = settle(root, inv_ident, seen)
        if why:
            print(Refusal(inv_at, "RW09", f"the withdrawal is in the inventory, but it is not established on disk "
                                          f"({why}): nothing is written; run withdraw again"), file=sys.stderr)
            return 1
    if earlier is None:
        doc["withdrawals"].append({"decision_ref": leave, "withdrawn_ref": ref, "date": day.isoformat()})
        try:
            leftovers_note(write_inventory(root, doc, inv_ident, seen))
        except PublishError as e:
            print(Refusal(inv_at, "RW09", f"the withdrawal cannot be recorded ({publish_failure(e)}); the record is "
                                          "left as it is: run withdraw again"), file=sys.stderr)
            return 1
    # The durable revocation precedes stop even on retries after a crash.
    sys.modules.setdefault("replay", sys.modules[__name__])
    import replay_lifecycle
    stop_status = replay_lifecycle.stop_locked(root, seen)
    if new_text is not None:
        try:
            leftovers_note(publish_control(root, os.path.basename(RECORD), new_text, ident, mode, seen))
        except PublishError as e:
            print(Refusal(where, "RW09", f"the withdrawal is recorded in {INVENTORY}, which refuses processing under "
                                         f"{leave} (RT16); the record cannot be rewritten ({publish_failure(e)}): "
                                         "run withdraw again to complete it"), file=sys.stderr)
            return 1
    when = as_day(earlier["date"]) if earlier is not None else day
    if earlier is not None and new_text is None:
        print(f"withdraw: the leave {leave} was withdrawn by {ref} on {when}; nothing is written")
        print(f"  inventory: {INVENTORY} records it")
        print(f"  record: {RECORD} " + (f"left as it is ({why_not}); the inventory refuses processing on its own "
                                        "(RT16)" if why_not else "says so already"))
    else:
        print(f"withdrawn: the leave {leave}, by {ref}, on {when}" + (" (recorded then, kept)" if earlier else ""))
        print(f"  inventory: {INVENTORY}" + (" (already)" if earlier else ""))
        if new_text is not None:
            print(f"  record: {RECORD}, withdrawn_ref: {ref}")
        elif why_not:
            print(f"  record: {RECORD} left as it is ({why_not}); the inventory refuses processing on its own (RT16)")
        else:
            print(f"  record: {RECORD} says so already")
    print("  processing refuses from now on (RT10, RT16); stopping and deleting stay possible: "
          "purge-check lists what to delete")
    return stop_status


def cmd_reauthorize(a, today=None):
    """reauthorize D-NN: the engagement's lock (RA11), then, under it, reauthorize_locked()."""
    root = repo_root(a.repo)
    if root is None:
        print(Refusal(a.repo, "RA01", "not inside a git repository: the record and the inventory are read at its "
                                      "root (git rev-parse --show-toplevel)"), file=sys.stderr)
        return 1
    ref = ref_text(a.decision)
    if ref is None:
        print(Refusal("reauthorize", "RA02", f"the transition names one decision of the register, as text: not "
                                             f"{a.decision!r}"), file=sys.stderr)
        return 1
    seen = {}
    lock, why = engagement_lock(root, seen)
    if why:
        print(Refusal(root, "RA11", why), file=sys.stderr)
        return 1
    try:
        locked, root = root, repo_root(a.repo)
        why = lock_holds(locked, root, seen, "after the lock was taken") if root else "the repository is gone"
        if why:
            print(Refusal(locked, "RA11", why), file=sys.stderr)
            return 1
        return reauthorize_locked(root, ref, a.decisions, today or today_utc(), seen)
    finally:
        release(lock)


def reauthorize_locked(root, to, decisions, day, seen=None):
    """reauthorize, under the engagement's lock: the data retained in the record's store under
    its leave passes to the decision to, which the record then names. The tool checks that to is
    one decision of the register, not what it says: that it authorizes this data is the person's
    judgment. Every check runs before anything is written: the inventory whole (RI01 to RI03) and
    continuing the copy committed at HEAD (RI11); the record names its leave and an absolute store
    (RA06); to is one decision of the register (RA03 to RA05). A transition recorded from the
    record's leave to another decision refuses (RA10), to this one is a retry (pending): its entry
    and date are kept, and the record is completed only once the entry is established on disk
    (settle(); RA12) and the checks below hold now, the pending transition set aside; the record
    naming to after a transition to it: nothing is written, once that is established on disk.
    The checks: to is not the record's leave (RA02); the leave, or any leave the data passed
    through, is not withdrawn or purged, in the inventory or the record (RA07: withdrawal means
    deletion); to is not withdrawn or purged and the data never passed through it (RA08); the
    store's data is there, every entry of it leading to the leave (RA09). Then the transition is
    published, the inventory first (the data refuses processing under the old leave from then on,
    RT18), then decision_ref in the record; processing under to still needs the whole retention
    check to hold. seen: the lock's identities, carried into every read and publication."""
    where = os.path.join(root, RECORD)
    inv_at = os.path.join(root, *INVENTORY.split("/"))
    inv, inv_ident, why = read_inventory(root, seen)
    if why:
        for r, m in why:
            print(Refusal(inv_at, r, m), file=sys.stderr)
        return 1
    broken = inventory_continuity(root, inv)
    if broken:
        print(Refusal(inv_at, "RI11", f"{broken}: the transition is not appended to it; nothing is written"),
              file=sys.stderr)
        return 1
    text, ident, mode, rec, why = read_record_file(root, seen)
    s = rec.get("store") if rec is not None else None
    if not why and not (is_text(s) and not holds_malformed(s) and path_ok(s.strip()) and os.path.isabs(s.strip())):
        why = f"the record's store {s!r} is not an absolute path"
    if why:
        print(Refusal(where, "RA06", f"{why}: the transition is recorded for the store and leave the record names"),
              file=sys.stderr)
        return 1
    store, cur = os.path.realpath(s.strip()), ref_text(rec["decision_ref"])
    wrong = register_refusal(root, decisions, to, where, ("RA03", "RA04", "RA05"), "transition")
    if wrong:
        print(wrong, file=sys.stderr)
        return 1
    doc = inv or empty_inventory()
    ts = [t for t in doc["transitions"] if t["store"] == store]
    pending = next((t for t in ts if t["from_ref"] == cur), None)
    if pending is not None and pending["to_ref"] != to:
        print(Refusal(inv_at, "RA10", f"the data in {store} was transferred from {cur} to {pending['to_ref']} on "
                                      f"{as_day(pending['date'])}, and the record does not name it yet: run "
                                      f"reauthorize {pending['to_ref']} to complete it; nothing is written"),
              file=sys.stderr)
        return 1
    done = next((t for t in ts if t["to_ref"] == cur), None)
    if pending is not None or (cur == to and done is not None):
        why = settle(root, inv_ident, seen)
        if why:
            print(Refusal(inv_at, "RA12", f"the transition is in the inventory, but it is not established on disk "
                                          f"({why}): nothing is written; run reauthorize {to} again"),
                  file=sys.stderr)
            return 1
    if pending is None and cur == to and done is not None:
        print(f"reauthorize: the data in {store} passed from {done['from_ref']} to {to} on {as_day(done['date'])}; "
              "the record and the inventory say so already, nothing is written")
        return 0
    if pending is None and cur == to:
        print(Refusal(where, "RA02", f"{to} is the record's leave already: a transition names another decision"),
              file=sys.stderr)
        return 1
    # The checks hold now, for a first transition and for completing a pending one alike: the
    # pending entry (its date kept) is set aside, so a withdrawal or a purge recorded since it
    # refuses, and the data still has to be there, bound to the leave.
    base = doc if pending is None else dict(doc, transitions=[t for t in doc["transitions"] if t is not pending])
    ts = [t for t in base["transitions"] if t["store"] == store]
    purged = {r for p in base["purges"] for r in p["decision_refs"]}
    starts = sorted({x["decision_ref"] for x in base["stores"] if x["store"] == store} - purged)
    passed = sorted({r for st in starts for r in chain(base, store, st)} | {cur})
    w = rec.get("withdrawn_ref")
    if ref_text(w) is not None:
        print(Refusal(where, "RA07", f"the record says the leave {cur} is withdrawn by {ref_text(w)}: withdrawal "
                                     "means deletion, never a transfer; nothing is written"), file=sys.stderr)
        return 1
    for r in passed:
        hit = revoked(base, r)
        if hit:
            print(Refusal(inv_at, "RA07", f"{hit}; withdrawal means deletion: the data is never transferred; "
                                          "nothing is written"), file=sys.stderr)
            return 1
    hit = revoked(base, to)
    if hit or to in passed or any(to in (t["from_ref"], t["to_ref"]) for t in ts):
        print(Refusal(inv_at, "RA08", (hit or f"the data in {store} passed through {to} already") + ": a "
                                      "transition leads to a decision never withdrawn, purged or passed through; "
                                      "nothing is written"), file=sys.stderr)
        return 1
    there = manifests_there(root)
    bound = [st for st in starts if chain(base, store, st)[-1] == cur]
    if not there or not bound or len(bound) != len(starts):
        print(Refusal(inv_at, "RA09", (f"no data is retained in {store}: no manifest is there" if not there else
                                       f"the inventory has no entry of {store} leading to {cur}" if not bound else
                                       f"data in {store} is retained under a leave that does not lead to {cur}")
                                      + "; nothing is written"), file=sys.stderr)
        return 1
    # The data itself, not only its metadata. First the leave that authorizes reading it, for each
    # type whose manifest is there: the whole retention check (expiry, withdrawal, the types the
    # leave covers, the store, the inventory), under the record's leave, or under to once a pending
    # transition passed the data to it; a refusal reads nothing of the data (RA13).
    allowed = {}
    for t in there:
        held, refusals = check_retention(root, decisions, store, day, assessment=t,
                                         leave=to if pending is not None else None)
        if refusals:
            for r in refusals:
                print(Refusal(where, "RA13", f"the retained {t} data cannot be read under "
                                             f"{to if pending is not None else cur}: {r}; nothing of it is read, "
                                             "nothing is written"), file=sys.stderr)
            return 1
        allowed[t] = held
    # Then each type's publication, both types, from the listings alone (no file is opened, as
    # purge-check lists the store with no leave): absent (no folder, no manifest, no temporary
    # file), complete (verified next), or incomplete, which refuses (RA09).
    for t in TYPES:
        rs = publication_refusals(store, root, t, seen, locked=True)
        if rs:
            for r in rs:
                print(Refusal(inv_at, "RA09", f"the {t} publication in {store} is incomplete or cannot be checked: "
                                              f"{r}; nothing is written"), file=sys.stderr)
            return 1
    # Last, each complete snapshot whole and bound to the leave (verify_store(), every hash).
    for t in there:
        _, _, rs = verify_store(allowed[t], t, seen, locked=True)
        if rs:
            for r in rs:
                print(Refusal(inv_at, "RA09", f"the {t} snapshot retained in {store} is not there whole, or not "
                                              f"bound to {allowed[t].record['decision_ref']}: {r}; nothing is "
                                              "written"), file=sys.stderr)
            return 1
    new_text, why_not = record_set(text, rec, "decision_ref", to)
    if new_text is None:
        print(Refusal(where, "RA12", f"the record's decision_ref cannot be rewritten ({why_not}): "
                                     + ("the transition is recorded in the inventory; complete the record by hand, "
                                        f"decision_ref: {to}" if pending else "nothing is written")),
              file=sys.stderr)
        return 1
    if pending is None:
        doc["transitions"].append({"store": store, "from_ref": cur, "to_ref": to, "date": day.isoformat(),
                                   "record_ref": cur})
        try:
            leftovers_note(write_inventory(root, doc, inv_ident, seen))
        except PublishError as e:
            print(Refusal(inv_at, "RA12", f"the transition cannot be recorded ({publish_failure(e)}); the record is "
                                          "left as it is: run reauthorize again"), file=sys.stderr)
            return 1
    try:
        leftovers_note(publish_control(root, os.path.basename(RECORD), new_text, ident, mode, seen))
    except PublishError as e:
        print(Refusal(where, "RA12", f"the transition is recorded in {INVENTORY}, which refuses processing under "
                                     f"{cur} (RT18); the record cannot be rewritten ({publish_failure(e)}): run "
                                     f"reauthorize {to} again to complete it"), file=sys.stderr)
        return 1
    when = as_day(pending["date"]) if pending is not None else day
    print(f"reauthorized: the data in {store}, from {cur} to {to}, on {when}"
          + (" (recorded then, kept)" if pending is not None else ""))
    print(f"  inventory: {INVENTORY}" + (" (already)" if pending is not None else ""))
    print(f"  record: {RECORD}, decision_ref: {to}")
    print(f"  the transfer is recorded: the data is never processed under {cur} again (RT18); processing under {to} "
          "still needs the retention check to hold (replay.py retention); purge-check lists the store whatever "
          "the chain")
    return 0


def cmd_purge_check(a, today=None):
    """purge-check: needs no retention check, and works with the record missing, damaged, expired
    or withdrawn. --confirm takes the engagement's lock (RP07) and records the confirmation."""
    if a.confirm and ref_text(a.attested_by) is None:
        print(Refusal("purge-check", "RP06", "--confirm records the person's attestation: name them with "
                                             "--attested-by"), file=sys.stderr)
        return 1
    if not a.confirm and a.attested_by is not None:
        print(Refusal("purge-check", "RP06", "--attested-by goes with --confirm"), file=sys.stderr)
        return 1
    extra = a.attest or []
    if any(not (is_text(x) and x.strip()) for x in extra):
        print(Refusal("purge-check", "RP06", "an --attest item is empty"), file=sys.stderr)
        return 1
    attested = list(ATTESTED) + [x.strip() for x in extra]
    root = repo_root(a.repo)
    if root is None:
        print(Refusal(a.repo, "RP01", "not inside a git repository: the inventory is read at its root "
                                      "(git rev-parse --show-toplevel)"), file=sys.stderr)
        return 1
    day = today or today_utc()
    resolved = [os.path.normpath(x) if isinstance(x, str) and x else x for x in (a.resolved or [])]
    if not a.confirm:
        return purge_locked(root, attested, None, day, resolved=resolved)
    seen = {}
    lock, why = engagement_lock(root, seen)
    if why:
        print(Refusal(root, "RP07", why), file=sys.stderr)
        return 1
    try:
        locked, root = root, repo_root(a.repo)
        why = lock_holds(locked, root, seen, "after the lock was taken") if root else "the repository is gone"
        if why:
            print(Refusal(locked, "RP07", why), file=sys.stderr)
            return 1
        return purge_locked(root, attested, a.attested_by.strip(), day, seen, resolved)
    finally:
        release(lock)


def path_left(path, device, own=False):
    """Whether what is at path is gone, pinned to the folder it was recorded in: ("gone", None),
    ("there", st) or ("unverified", why). The same policy holds whether something is at path or
    not: its parent folder is there, reached without a symbolic link (its canonical path is
    itself), and, when the device was recorded (device not None), on that device; otherwise the
    location is unverified, never a deletion and never a deletion target, so an unmounted volume
    or a folder put in place of the recorded one never reads as a deletion, and what is at a
    changed location is never named as the registered one. own: the device recorded is path's
    own (a store): one that is there is checked by store_left() on the folder it opens (its
    canonical path, its device), and its parent against the device only when it is gone; a
    workspace's device is its parent's. Nothing is followed."""
    try:
        st = os.lstat(path)
    except FileNotFoundError:
        st = None
    except OSError as e:
        return "unverified", f"cannot be checked ({e.strerror or e})"
    if own and st is not None:
        return "there", st
    parent = os.path.dirname(path)
    what = "is there, but" if st is not None else "is not there, and"
    try:
        pst = os.stat(parent, follow_symlinks=False)
    except OSError as e:
        if st is not None:
            return "unverified", (f"is there, but its folder {parent} cannot be checked ({e.strerror or e}): not "
                                  "verified as the location recorded")
        return "unverified", (f"is not there, nor is its folder {parent} ({e.strerror or e}): unavailable (a volume "
                              "not mounted?), not verified deleted")
    if not stat.S_ISDIR(pst.st_mode) or os.path.realpath(parent) != parent:
        return "unverified", f"{what} its folder {parent} is not the folder recorded (a link or not a folder)"
    if device is not None and pst.st_dev != device:
        return "unverified", (f"{what} its folder {parent} is on another device than the one recorded: changed or "
                              + ("unavailable, not verified deleted" if st is None else
                                 "remounted, not verified as the location recorded"))
    return ("there", st) if st is not None else ("gone", None)


def store_left(store, device):
    """What is left of a store, its identity pinned: ([entries left], [names listed] or None,
    None), [] when it is verified gone or empty, or (None, None, why) when it is unavailable,
    changed or cannot be checked. The store is opened once without following a link (O_NOFOLLOW,
    O_DIRECTORY), checked to be on the device recorded, listed through that descriptor, and its
    path checked to still be the folder opened after the listing; nothing in it is opened. The
    names are those of the listing (None when nothing was listed: a link or not a folder), so
    what the output says of the store's folders is what was listed."""
    how, got = path_left(store, device, own=True)
    if how == "gone":
        return [], None, None
    if how == "unverified":
        return None, None, got
    if stat.S_ISLNK(got.st_mode):
        return [f"{store} (a symbolic link; nothing is followed)"], None, None
    if not stat.S_ISDIR(got.st_mode):
        return [f"{store} (not a folder)"], None, None
    if os.path.realpath(store) != store:
        return None, None, "is reached through a symbolic link now: changed, not the folder recorded"
    try:
        fd = os.open(store, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    except OSError as e:
        return None, None, f"cannot be opened ({e.strerror or e})"
    try:
        st = os.fstat(fd)
        if (st.st_dev, st.st_ino) != (got.st_dev, got.st_ino):
            return None, None, CHANGED
        if device is not None and st.st_dev != device:
            return None, None, "is on another device than the one recorded: changed, not the store recorded"
        try:
            names = sorted(os.listdir(fd))
        except OSError as e:
            return None, None, f"cannot be listed ({e.strerror or e})"
    finally:
        os.close(fd)
    try:
        again = os.lstat(store)
    except OSError:
        again = None
    if again is None or (again.st_dev, again.st_ino) != (st.st_dev, st.st_ino):
        return None, None, CHANGED
    return [os.path.join(store, n) for n in names], names, None


def reconciled_item(path, why):
    """The description a confirmation's attested items hold for a workspace it reconciles; the
    reconciliation itself is the path in its resolved."""
    return f"reconciled by hand, {path}: {why}"


def purge_locked(root, attested, by, day, seen=None, resolved=()):
    """purge-check: list, then check what the tool can see, then (by, under the lock) record the
    confirmation. Listed: every store of the inventory and the one the record names, read as far
    as it can be (the record missing, damaged, expired or withdrawn); both types' store folders
    in each; every registered workspace; the items a person attests. A store is deleted when it
    is verified gone or empty, a workspace when nothing is at its path, each pinned to the folder
    and device recorded (store_left(), path_left()). Anything left (RP02, RP03), or unavailable,
    changed or that cannot be checked (RP04), refuses the confirmation and nothing is written.
    The inventory's containment is checked as it is read (read_inventory()); the record's store
    is checked against the repository and every workspace here. The confirmation is an
    authoritative entry: an inventory that does not continue the copy committed at HEAD refuses
    it (RI11) before anything is listed; the listing alone goes on, and says so, for recovery. A
    confirmation whose stores, workspaces and leaves are all confirmed already is kept as it is,
    nothing written, once it is established on disk (settle(); RP08) and when every item attested
    now is attested in each confirmation that covers what is listed now: an attestation belongs to
    the deletion event it was recorded with, never to a later one (RP09 otherwise: it would be
    recorded nowhere). seen: the lock's identities, carried into every read and the
    publication (--confirm)."""
    inv_at = os.path.join(root, *INVENTORY.split("/"))
    inv, ident, why = read_inventory(root, seen)
    if why:
        for r, m in why:
            print(Refusal(inv_at, r, m), file=sys.stderr)
        return 1
    broken = inventory_continuity(root, inv)
    if broken and by is not None:
        print(Refusal(inv_at, "RI11", f"{broken}: a confirmation is never recorded against it, since it may omit "
                                      "what was registered; nothing is written (purge-check without --confirm still "
                                      "lists it)"), file=sys.stderr)
        return 1
    doc = inv or empty_inventory()
    out = []
    # A preparation pending and never settled, or what a failed prepare could not remove (a
    # cleanup), is reconciled only by a person: --resolved PATH, recorded by path in the
    # confirmation's resolved, its description among the items attested. Until a confirmation
    # holds the path, the workspace is never taken for deleted, its path gone or not (RP10).
    todo = preparations_to_reconcile(doc)
    unknown = [x for x in resolved if x not in todo]
    if unknown:
        print(Refusal("purge-check", "RP06", f"--resolved {', '.join(map(str, unknown))}: the inventory records no "
                                             "preparation pending or cleanup of that workspace"), file=sys.stderr)
        return 1
    resolved = sorted(set(resolved))
    done_resolved = {x for p in doc["purges"] for x in p.get("resolved", [])}
    attested = list(attested) + [reconciled_item(x, todo[x]) for x in resolved]
    unresolved = {x: why for x, why in todo.items() if x not in done_resolved and x not in resolved}
    rdoc, rwhy = load_record(root)
    if rdoc is not None:
        rwhy = field_refusals(rdoc, os.path.join(root, RECORD))
    rref = ref_text(rdoc.get("decision_ref")) if rdoc is not None else None
    rstore = None
    if rdoc is not None and "store" in rdoc:
        s = rdoc["store"]
        if is_text(s) and not holds_malformed(s) and path_ok(s.strip()) and os.path.isabs(s.strip()):
            rstore = os.path.realpath(s.strip())
        else:
            out.append(Refusal(os.path.join(root, RECORD), "RP04", f"the record's store {s!r} is not an absolute "
                                                                   "path: what it names cannot be checked"))
    stores = sorted({s["store"] for s in doc["stores"]} | ({rstore} if rstore else set()))
    # Each store's current incarnation: its entries not purged (one device; note_store() keeps it
    # so), or, when every entry is purged, its latest. A purged entry on another device is history.
    gone_refs = {r for p in doc["purges"] for r in p["decision_refs"]}
    devices, latest = {}, {}
    for s in doc["stores"]:
        latest[s["store"]] = s["device"]
        if s["decision_ref"] not in gone_refs:
            devices.setdefault(s["store"], set()).add(s["device"])
    for s, d in latest.items():
        devices.setdefault(s, {d})
    print(f"purge-check: {root}")
    if rdoc is None:
        state = f"cannot be read ({rwhy[0].rule})"
    elif rwhy:
        state = f"damaged ({', '.join(sorted({r.rule for r in rwhy}))})"
    else:
        state = "readable"
    print(f"  retention record: {state}; leave {rref or 'unknown'}" + (f", store {rstore}" if rstore else ""))
    if broken:
        print(f"  inventory: {broken}; listed as it is, and --confirm refuses until it is restored (RI11)")
    for w in doc["withdrawals"]:
        print(f"  withdrawn: {w['decision_ref']} by {w['withdrawn_ref']} on {as_day(w['date'])}")
    for s in stores:
        if overlap(s, root):
            out.append(Refusal(s, "RP04", f"overlaps the engagement repository {root}: never listed as a store"))
            continue
        if len(devices.get(s, ())) > 1:
            out.append(Refusal(s, "RP04", f"the inventory records the store's data not purged on "
                                          f"{len(devices[s])} devices: which folder is the store is not established, never taken for deleted"))
            print(f"  store {s}: cannot be checked")
            continue
        left, names, why = store_left(s, next(iter(devices[s])) if s in devices else None)
        if why:
            out.append(Refusal(s, "RP04", f"the store {why}: never taken for deleted"))
            print(f"  store {s}: cannot be checked")
            continue
        print(f"  store {s}: {'deleted' if not left else f'{len(left)} entries left'}")
        # Each type's folder, from the listing above (its first part among the names listed), never
        # from another look at the path; nothing listed (a link, not a folder): nothing said.
        for t in TYPES if names is not None else ():
            top = store_folder(t).split("/")[0]
            folder = os.path.join(s, *store_folder(t).split("/"))
            print(f"    {t}: " + (f"{folder} not there" if top not in names else f"{folder} left" if
                                  top == store_folder(t) else f"{os.path.join(s, top)} left (what it holds is not looked at)"))
        for x in left:
            out.append(Refusal(s, "RP02", f"{x} is still there: delete the store's content"))
    for w in doc["workspaces"]:
        p = w["path"]
        if rstore and overlap(p, rstore):
            out.append(Refusal(p, "RP04", f"the workspace and the record's store {rstore} overlap: what is deleted "
                                          "where is not established, never taken for deleted"))
            print(f"  workspace {w['assessment']} {w['run']}: {p} cannot be checked")
            continue
        pending = unresolved.get(p)
        if pending is not None:
            out.append(Refusal(p, "RP10", f"{pending}; delete what is left wherever it is now, then give --resolved {p}"))
        how, why = path_left(p, w["device"])
        if how == "gone" and pending is not None:
            print(f"  workspace {w['assessment']} {w['run']}: {p} not verified deleted: unresolved preparation")
            continue
        if how == "gone":
            print(f"  workspace {w['assessment']} {w['run']}: {p} deleted")
            continue
        if how == "unverified":
            out.append(Refusal(p, "RP04", f"the workspace {why}: never taken for deleted, and nothing there is "
                                          "taken for the workspace registered"))
            print(f"  workspace {w['assessment']} {w['run']}: {p} cannot be checked (not verified as the location "
                  "registered)")
            continue
        print(f"  workspace {w['assessment']} {w['run']}: {p} left")
        out.append(Refusal(p, "RP03", f"the {w['assessment']} workspace of {w['run']} is still there: delete it"))
    print("  attested by a person (the tool cannot see these):")
    for x in attested:
        print(f"    - {x}")
    for p in doc["purges"]:
        print(f"  purge confirmed on {as_day(p['date'])} by {p['attested_by']}: leaves "
              f"{', '.join(p['decision_refs']) or 'none'}")
    if out:
        for r in out:
            print(r, file=sys.stderr)
        return 1
    paths = set(stores)
    workspaces = {w["path"] for w in doc["workspaces"]}
    refs = {s["decision_ref"] for s in doc["stores"]} | {w["decision_ref"] for w in doc["workspaces"]}
    refs |= {rref} if rref else set()
    refs |= {t[k] for t in doc["transitions"] for k in ("from_ref", "to_ref")}
    done_paths = {x for p in doc["purges"] for x in p["stores"]}
    done_ws = {x for p in doc["purges"] for x in p["workspaces"]}
    done_refs = {r for p in doc["purges"] for r in p["decision_refs"]}
    confirmed = ((paths or workspaces) and paths <= done_paths and workspaces <= done_ws and refs <= done_refs
                 and set(resolved) <= done_resolved)
    if by is None:
        print("  nothing the tool can see is left; "
              + ("the purge is confirmed already (above)" if confirmed else
                 "once the attested items are deleted too, confirm with --confirm --attested-by NAME, "
                 "giving every --attest item again: the confirmation records the items given with it"))
        return 0
    if not paths and not workspaces:
        print(Refusal(inv_at, "RP05", "no store and no workspace is known: nothing is confirmed"), file=sys.stderr)
        return 1
    if confirmed:
        covering = [p for p in doc["purges"]
                    if paths & set(p["stores"]) or workspaces & set(p["workspaces"]) or refs & set(p["decision_refs"])]
        # The confirmation retried is the latest of them, and a retry is that confirmation again:
        # the items attested now are exactly its items. One more refuses (it would be recorded
        # nowhere), one fewer too (the retry would not say what was confirmed); an item only an
        # earlier confirmation holds is that one's, and is never asked again.
        for p in covering[-1:]:
            new = [x for x in attested if x not in p["attested"]]
            lacking = [x for x in p["attested"] if x not in attested]
            if set(p.get("resolved", [])) != set(resolved):  # also seen in the items: each has its description
                new.append(f"resolved {', '.join(resolved) or 'nothing'}")
                lacking.append(f"resolved {', '.join(p.get('resolved', [])) or 'nothing'}")
            if new or lacking:
                what = "; ".join(
                    ([f"{', '.join(map(repr, new))} is not attested in it"] if new else [])
                    + ([f"{', '.join(map(repr, lacking))} is attested in it and not given now"] if lacking else []))
                print(Refusal(inv_at, "RP09", f"the purge is confirmed already, on {as_day(p['date'])}, and the items "
                                              f"given now are not the items of that confirmation: {what}; a retry "
                                              "gives exactly the items confirmed, an attestation belongs to the "
                                              "deletion it was recorded with, and a confirmation is never changed; "
                                              "nothing is written"), file=sys.stderr)
                return 1
        why = settle(root, ident, seen)
        if why:
            print(Refusal(inv_at, "RP08", f"the confirmation is in the inventory, but it is not established on disk "
                                          f"({why}): nothing is written; run purge-check --confirm again"),
                  file=sys.stderr)
            return 1
        print("  confirmed already: the confirmation above is kept as it is; nothing is written")
        return 0
    again = sorted(set(resolved) & done_resolved)
    if again:  # a reconciliation belongs to the confirmation that recorded it, never to a later one
        print(Refusal(inv_at, "RP06", f"--resolved {', '.join(again)}: reconciled already by an earlier confirmation; "
                                      "nothing is written"), file=sys.stderr)
        return 1
    entry = {"date": day.isoformat(), "attested_by": by, "decision_refs": sorted(refs - done_refs),
             "stores": sorted(paths), "workspaces": sorted(workspaces - done_ws), "attested": attested}
    if resolved:
        entry["resolved"] = list(resolved)
    doc["purges"].append(entry)
    try:
        leftovers_note(write_inventory(root, doc, ident, seen))
    except PublishError as e:
        print(Refusal(inv_at, "RP08", f"the confirmation cannot be written ({publish_failure(e)})"), file=sys.stderr)
        return 1
    print(f"purge confirmed on {day} by {by}: recorded in {INVENTORY}; processing under "
          f"{', '.join(sorted(refs - done_refs)) or 'no new leave'} refuses for good (RT16)")
    return 0


# ---- prepare: a run's workspace and the run ledger (story 3.1) ----

# The run ledger of each type, in the engagement repository beside its manifest (control metadata,
# no client data): every run prepare made, appended once, never removed. Run ids are per ledger.
LEDGERS = {"observability": "replay/runs.yml", "sre": "replay/sre/runs.yml"}
LEDGER_NAME = "runs.yml"
LEDGER_VERSION = 1
LEDGER_FIELDS = ("ledger", "assessment", "runs")
RUN_FIELDS = ("run", "assessment", "arm", "kit_version", "kit_commit", "kit_tree", "workspace", "decision_ref",
              "prepared", "frozen", "outcome", "collection")
STATUS_FIELDS = ("outcome", "collection")  # set by later stories; the rest of an entry is its identity, never changed
ARMS = ("baseline", "candidate")
OUTCOMES = ("completed", "blocked", "failed", "stopped")  # null until the run ends
COLLECTIONS = ("prepared", "running", "collected", "discarded")
RUN_OF = re.compile(r"(baseline|candidate)-([1-9][0-9]{0,8})")
KIT_VERSION = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+[0-9A-Za-z.+-]*")
KIT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))  # the kit this tool is part of
KIT_DIR = "kit"
INSTRUCTIONS = "CLAUDE.md"
# git in a workspace or the kit reads no system or global configuration, and no replace ref.
GIT_ENV = {"GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": os.devnull, "GIT_NO_REPLACE_OBJECTS": "1"}
GIT_CONFIG = b"[core]\n\trepositoryformatversion = 0\n\tfilemode = true\n\tbare = false\n\tlogallrefupdates = true\n"
LEDGER_HEAD = ("# The run ledger of a replay, written by tools/replay.py prepare (tools/replay.md, \"Prepare\").\n"
               "# Control metadata, no client data: commit it, never edit or delete it. A run is appended once;\n"
               "# later steps record preflight, outcome and collection status.\n")
PREPARE_RULES = {
    "RL01": "the run ledger cannot be read",
    "RL02": "the run ledger is not a whole record of its form",
    "RL03": "the ledger's runs contradict each other, its type, or the deletion inventory",
    "RL04": "the ledger does not continue the copy committed at HEAD, or that cannot be checked",
    "RL05": "the eligibility freeze does not hold for the ledger's runs",
    "RL06": "the kit cannot be read at the arm's commit",
    "RL07": "the run id is in the ledger or the inventory already",
    "RL08": "a snapshot file cannot be copied into the workspace as the manifest lists it",
    "RL09": "the state file's working copy cannot be made with only the permitted changes",
    "RL10": "the workspace cannot be made",
    "RL11": "the run cannot be appended to the ledger",
    "RL12": "an arm's runs do not share one kit commit and tree",
}


class PrepareError(Exception):
    """A step of making the workspace that refuses, under its rule; the undo keeps it as the cause."""

    def __init__(self, rule, message):
        super().__init__(message)
        self.rule = rule


def frozen_of(m):
    """The freeze a run is prepared under, as its ledger entry records it: {sheet, attribution}
    (the SHA-256 of the frozen sheet, and of the frozen reference attribution record or null), or
    None when the manifest has no freeze."""
    fz = m.get("frozen")
    if fz is None:
        return None
    return {"sheet": fz["sheet"]["sha256"], "attribution": (fz["attribution"] or {}).get("sha256")}


def ledger_refusals(doc, assessment):
    """[(rule, message)]: RL02 when doc is not a whole run ledger of its form, every run with
    exactly its fields, each of its kind; then RL03 when it contradicts itself or its type: a
    ledger or a run of another type, a run id that is not its arm's (ARM-N), a run id or a
    workspace given twice."""
    if not isinstance(doc, dict):
        return [("RL02", "the ledger is a mapping of " + ", ".join(LEDGER_FIELDS))]
    if holds_malformed(doc):
        return [("RL02", "the ledger holds a value its YAML tag cannot hold")]
    out = [("RL02", f"{k} is missing") for k in LEDGER_FIELDS if k not in doc]
    out += [("RL02", f"{k!r} is not a field of the ledger ({', '.join(LEDGER_FIELDS)})") for k in doc
            if k not in LEDGER_FIELDS]
    if "ledger" in doc and (type(doc["ledger"]) is not int or doc["ledger"] != LEDGER_VERSION):
        out.append(("RL02", f"ledger is {LEDGER_VERSION}, the version of its form; not {doc['ledger']!r}"))
    if "assessment" in doc and doc["assessment"] not in TYPES:
        out.append(("RL02", f"assessment is {' or '.join(TYPES)}, not {doc['assessment']!r}"))
    if "runs" in doc and not isinstance(doc["runs"], list):
        out.append(("RL02", f"runs is a list (empty when there is none), not {doc['runs']!r}"))
    if out:
        return out

    def sha(v):
        return isinstance(v, str) and SHA256.fullmatch(v) is not None

    kinds = {
        "run": lambda v: isinstance(v, str) and RUN_OF.fullmatch(v) is not None,
        "assessment": lambda v: isinstance(v, str) and v in TYPES,
        "arm": lambda v: isinstance(v, str) and v in ARMS,
        "kit_version": lambda v: isinstance(v, str) and KIT_VERSION.fullmatch(v) is not None,
        "kit_commit": lambda v: isinstance(v, str) and COMMIT_ID.fullmatch(v) is not None,
        "kit_tree": lambda v: isinstance(v, str) and COMMIT_ID.fullmatch(v) is not None,
        "workspace": lambda v: isinstance(v, str) and path_ok(v) and os.path.isabs(v) and os.path.normpath(v) == v,
        "decision_ref": is_ref,
        "prepared": lambda v: as_day(v) is not None,
        "frozen": lambda v: (isinstance(v, dict) and set(v) == {"sheet", "attribution"} and sha(v["sheet"])
                             and (v["attribution"] is None or sha(v["attribution"]))),
        "outcome": lambda v: v is None or (isinstance(v, str) and v in OUTCOMES),
        "collection": lambda v: isinstance(v, str) and v in COLLECTIONS,
    }
    for n, e in enumerate(doc["runs"], 1):
        if not isinstance(e, dict) or set(e) - {"preflight"} != set(RUN_FIELDS):
            out.append(("RL02", f"runs entry {n} has exactly the fields {', '.join(RUN_FIELDS)}"))
            continue
        if "preflight" in e:
            check = e["preflight"]
            if (not isinstance(check, dict) or set(check) != {"result", "network_attested"}
                    or type(check["network_attested"]) is not bool
                    or check["result"] not in ("passed", "refused")
                    or (check["result"] == "passed" and not check["network_attested"])):
                out.append(("RL02", f"runs entry {n}: malformed preflight record"))
        for k in RUN_FIELDS:
            if not kinds[k](e[k]):
                out.append(("RL02", f"runs entry {n}: {k} is malformed: {e[k]!r}"))
    if out:
        return out
    if doc["assessment"] != assessment:
        out.append(("RL03", f"the ledger is the {doc['assessment']} type's, and it is read for {assessment}: each type "
                            "has its own ledger"))
    ids, paths = set(), set()
    for n, e in enumerate(doc["runs"], 1):
        if e["assessment"] != doc["assessment"]:
            out.append(("RL03", f"runs entry {n} ({e['run']}) is of the {e['assessment']} type, in the "
                                f"{doc['assessment']} ledger"))
        if RUN_OF.fullmatch(e["run"]).group(1) != e["arm"]:
            out.append(("RL03", f"runs entry {n}: the run id {e['run']} is not of its arm, {e['arm']}"))
        if e["run"] in ids:
            out.append(("RL03", f"the run {e['run']} is listed twice: a run id is never reused"))
        if e["workspace"] in paths:
            out.append(("RL03", f"the workspace {e['workspace']} is listed twice"))
        ids.add(e["run"])
        paths.add(e["workspace"])
    kits = {}
    for e in doc["runs"]:
        first = kits.setdefault(e["arm"], e)
        if (e["kit_commit"], e["kit_tree"]) != (first["kit_commit"], first["kit_tree"]):
            out.append(("RL12", f"the run {e['run']} runs the kit at {e['kit_commit']}, and the {e['arm']} arm's first "
                                f"run {first['run']} at {first['kit_commit']}: an arm's runs share one kit commit and "
                                "tree"))
    return out


def ledger_relations(doc, inv, m, assessment):
    """[(rule, message)], the ledger's runs against the deletion inventory and the manifest, one to
    one: RL03 when a run has no workspace registered for it in the inventory (the same type, run
    id, path, leave and day); then RL05 when a run is in the ledger and the manifest has no freeze
    (eligibility would be frozen after a run was prepared), or a run was prepared under another
    freeze (its sheet's or record's hash not the manifest's) or before it."""
    out = []
    reg = {(w["assessment"], w["run"]): w for w in (inv or empty_inventory())["workspaces"]}
    for e in doc["runs"]:
        w = reg.get((assessment, e["run"]))
        if w is None:
            out.append(("RL03", f"the run {e['run']} has no workspace registered in the inventory ({INVENTORY}): a "
                                "workspace is registered before it is made"))
        elif (w["path"], w["decision_ref"], as_day(w["registered"])) != (e["workspace"], e["decision_ref"],
                                                                           as_day(e["prepared"])):
            out.append(("RL03", f"the run {e['run']} is not the workspace the inventory registered for it "
                                f"({w['path']} under {w['decision_ref']} on {as_day(w['registered'])}; the ledger has "
                                f"{e['workspace']} under {e['decision_ref']} on {e['prepared']})"))
    if out or not doc["runs"]:
        return out
    fz = frozen_of(m)
    if fz is None:
        return [("RL05", f"the ledger holds {len(doc['runs'])} run(s), and the manifest has no freeze: eligibility is "
                         "frozen at the first prepare, before any run, and never after one (a manifest from before "
                         "the freeze restored?)")]
    for e in doc["runs"]:
        if e["frozen"] != fz:
            out.append(("RL05", f"the run {e['run']} was prepared under the freeze {e['frozen']}, and the manifest's is "
                                f"{fz}: both arms run under one freeze"))
        elif as_day(e["prepared"]) < as_day(m["frozen"]["date"]):
            out.append(("RL05", f"the run {e['run']} was prepared on {e['prepared']}, before the freeze of "
                                f"{m['frozen']['date']}"))
    return out


def read_ledger(root, assessment, seen=None):
    """The type's run ledger, read with read_control() (never through a link, a regular file, the
    file opened the one checked): (the ledger or None when confirmed absent, its identity or None,
    [(rule, message)]). A key given twice refuses (RL01); it is checked whole (ledger_refusals())."""
    rel = LEDGERS[assessment]
    where = os.path.join(root, *rel.split("/"))
    data, st, why = read_control(root, rel, seen)
    if why:
        return None, None, [("RL01", f"{why}: the run ledger cannot be read")]
    if data is None:
        return None, None, []
    try:
        doc = yaml.load(data.decode("utf-8"), Loader=Loader)
    except DuplicateKey as e:
        return None, None, [("RL01", f"{where}: {e}")]
    except (yaml.YAMLError, UnicodeError, ValueError, TypeError, AttributeError, OverflowError, RecursionError) as e:
        return None, None, [("RL01", f"{where} is not YAML: {(str(e).splitlines() or [type(e).__name__])[0]}")]
    wrong = ledger_refusals(doc, assessment)
    if wrong:
        return None, None, wrong
    return doc, (st.st_dev, st.st_ino), []


def ledger_continuity(root, assessment, doc):
    """Why the working ledger doc (None: absent) does not continue the copy committed at HEAD, or
    None. Runs are only ever appended, and a run's identity (every field but its outcome and
    collection status) never changes: each committed run is the run at its place now."""
    text, why = committed_inventory(root, LEDGERS[assessment])
    if why:
        return f"whether the ledger continues the copy committed at HEAD cannot be checked ({why})"
    if text is None:
        return None
    try:
        old = yaml.load(text, Loader=Loader)
    except (yaml.YAMLError, ValueError, TypeError, AttributeError, OverflowError, RecursionError):
        old = None
    if ledger_refusals(old, assessment):
        return "the copy committed at HEAD is not a whole ledger of this type: it cannot be compared"
    if doc is None:
        return "HEAD holds the ledger and the working tree has none: a missing ledger is never taken for an empty one"
    for n, e in enumerate(old["runs"]):
        now = doc["runs"][n] if n < len(doc["runs"]) else None
        if now is None or any(now[k] != e[k] for k in RUN_FIELDS if k not in STATUS_FIELDS):
            return (f"the run {e['run']} committed at HEAD is not the run at its place now: a run was removed or "
                    "changed (an older ledger restored?); runs are only ever appended")
    return None


def next_run(arm, doc, inv, assessment):
    """The run id prepare assigns: ARM-N, N one more than the highest of the arm's ids in the
    ledger and in the inventory's registrations of the type (a preparation that failed after its
    registration keeps its id: it is never given again)."""
    ns = [0]
    for run in [e["run"] for e in (doc or {"runs": []})["runs"]] + [
            w["run"] for w in (inv or empty_inventory())["workspaces"] if w["assessment"] == assessment]:
        got = RUN_OF.fullmatch(run)
        if got and got.group(1) == arm:
            ns.append(int(got.group(2)))
    return f"{arm}-{max(ns) + 1}"


def kit_version(readme):
    """The kit version from its README status table, as scripts/version.sh reads it (the third
    column of the first row after the fourth line that holds a version), or None."""
    for line in readme.decode("utf-8", "replace").splitlines()[4:]:
        cells = line.split("|")
        if len(cells) > 2 and re.search(r"[0-9]+\.[0-9]+\.[0-9]+", cells[2]):
            v = re.sub(r"\s", "", cells[2])
            return v if KIT_VERSION.fullmatch(v) else None
    return None


def kit_at(kit, rev):
    """The kit at the arm's commit, read with git from the kit repository kit (nothing checked
    out, no replace ref, no system or global configuration): ({commit, tree, version, files:
    [(path, mode, bytes)]}, None) or (None, why). Every entry is a regular file at a safe path:
    a symbolic link, a submodule or an unsafe path refuses, never followed or written."""
    if not is_text(rev) or not rev.strip() or rev.startswith("-"):
        return None, f"--kit-commit names no commit: {rev!r}"

    def git(*args, data=None):
        try:
            r = subprocess.run(["git", "-C", kit, *args], capture_output=True, input=data, env=dict(os.environ, **GIT_ENV))
        except OSError as e:
            raise HistoryError(f"git cannot be run ({e.strerror or e})") from e
        if r.returncode != 0:
            raise HistoryError(f"git {args[0]} fails: "
                               f"{(r.stderr.decode('utf-8', 'replace').strip().splitlines() or [f'exit {r.returncode}'])[-1]}")
        return r.stdout

    try:
        commit = git("rev-parse", "--verify", "--quiet", "--end-of-options", f"{rev}^{{commit}}").decode().strip()
        tree = git("rev-parse", "--verify", "--quiet", f"{commit}^{{tree}}").decode().strip()
        listing = git("ls-tree", "-r", "-z", "--full-tree", commit)
    except HistoryError as e:
        return None, f"the kit repository {kit} has no commit {rev!r} ({e})"
    entries = []
    for rec in listing.split(b"\0"):
        if not rec:
            continue
        meta, _, raw = rec.partition(b"\t")
        mode, kind, oid = meta.decode("ascii").split()
        path, why = unsafe(raw)
        if why:
            return None, f"the kit's tree at {commit[:12]} holds an unsafe path {shown(raw)}: {why}"
        if mode == "120000":
            return None, f"the kit's tree at {commit[:12]} holds a symbolic link, {path}: never followed or written"
        if kind != "blob" or mode not in ("100644", "100755"):
            return None, f"the kit's tree at {commit[:12]} holds {path}, of mode {mode} ({kind}), not a file"
        entries.append((path, mode, oid))
    try:
        out = git("cat-file", "--batch", data="".join(f"{oid}\n" for _, _, oid in entries).encode())
    except HistoryError as e:
        return None, f"the kit's files at {commit[:12]} cannot be read ({e})"
    files, at = [], 0
    for path, mode, oid in entries:
        head_end = out.find(b"\n", at)
        head = out[at:head_end].split() if head_end >= 0 else []
        if len(head) != 3 or head[0].decode() != oid or head[1] != b"blob" or not head[2].isdigit():
            return None, f"the kit's file {path} at {commit[:12]} cannot be read"
        size = int(head[2])
        data = out[head_end + 1:head_end + 1 + size]
        if len(data) != size:
            return None, f"the kit's file {path} at {commit[:12]} cannot be read whole"
        files.append((path, mode, data))
        at = head_end + 1 + size + 1
    readme = next((d for p, _, d in files if p == "README.md"), None)
    version = kit_version(readme) if readme is not None else None
    if version is None:
        return None, f"the kit at {commit[:12]} states no version (README.md's status table): not a kit commit"
    return {"commit": commit, "tree": tree, "version": version, "files": files}, None


def working_state(data, arm, run):
    """The state file's working copy, from its bytes at the input (verified against the manifest
    before): the same text with stage 4's status set to draft and, at the end, a replay block
    (replay: {arm, run}); every other byte, comments included, as it was. (text, None), or
    (None, why) when it cannot be made so that it reads as the input's state with exactly those
    two changes: not UTF-8 or YAML, not a block mapping, a key twice, a replay block already, no
    single stage 4 with a status, stage 4 confirmed."""
    try:
        text = data.decode("utf-8")
        node = yaml.compose(text, Loader=Loader)
        doc = yaml.load(text, Loader=Loader)
    except (UnicodeError, yaml.YAMLError, ValueError, TypeError, AttributeError, OverflowError, RecursionError) as e:
        return None, f"it is not YAML ({(str(e).splitlines() or [type(e).__name__])[0]})"
    if not isinstance(doc, dict) or not isinstance(node, yaml.MappingNode) or node.flow_style or holds_malformed(doc):
        return None, "it is not a block mapping of the state's form"
    if "replay" in doc:
        return None, "it has a replay block already: the state at the input is never a replay's"
    stages = next((v for k, v in node.value if isinstance(k, yaml.ScalarNode) and k.value == "stages"), None)
    found = []
    for item in (stages.value if isinstance(stages, yaml.SequenceNode) else []):
        if not isinstance(item, yaml.MappingNode):
            continue
        keys = {k.value: v for k, v in item.value if isinstance(k, yaml.ScalarNode)}
        if isinstance(keys.get("number"), yaml.ScalarNode) and keys["number"].value == str(REPLAYED):
            found.append(keys.get("status"))
    if len(found) != 1 or not isinstance(found[0], yaml.ScalarNode):
        return None, f"it has no single stage {REPLAYED} with a status"
    status = found[0]
    if status.value == "confirmed":
        return None, f"stage {REPLAYED} is confirmed in it: not the state at the input"
    new = text[:status.start_mark.index] + "draft" + text[status.end_mark.index:]
    new += ("" if new.endswith("\n") else "\n") + f"replay:\n  arm: {arm}\n  run: {run}\n"
    want = dict(doc)
    want["stages"] = [dict(s, status="draft") if isinstance(s, dict) and s.get("number") == REPLAYED else s
                      for s in doc["stages"]]
    want["replay"] = {"arm": arm, "run": run}
    try:
        got = yaml.load(new, Loader=Loader)
    except (yaml.YAMLError, ValueError, TypeError, AttributeError, OverflowError, RecursionError):
        got = None
    if got != want:
        return None, ("the working copy would not read as the input's state with only stage 4's status (draft) and "
                      "the replay block changed")
    return new, None


def stored_file(store, rel, seen):
    """A file of the store at rel (from the store), read from its folder opened from the store
    down, never through a link, each folder the one verify_store() checked (seen): (bytes, None)
    or (None, why)."""
    fd, why = open_folders(store, posixpath.dirname(rel), seen)
    if why:
        return None, why
    try:
        try:
            ffd = os.open(posixpath.basename(rel), os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
        except OSError as e:
            return None, f"cannot be opened ({e.strerror or e})"
        try:
            if not stat.S_ISREG(os.fstat(ffd).st_mode):
                return None, "is not a regular file"
            chunks = []
            while True:
                chunk = os.read(ffd, 1 << 20)
                if not chunk:
                    break
                chunks.append(chunk)
            return b"".join(chunks), None
        except OSError as e:
            return None, f"cannot be read ({e.strerror or e})"
        finally:
            os.close(ffd)
    finally:
        os.close(fd)


def workspace_layout(m, assessment):
    """(the working folder, the paths of the working copies) of the manifest's snapshot: the state
    file (class state), the shared owner questions in the working folder, and every finding
    (supplied, context, unattributed), each in findings/ of the working folder; by class and path
    as the verified manifest gives them, never by a file's content. The type folder is the state
    file's; for SRE the working folder is its parent."""
    folder = posixpath.dirname(m["state"])
    work = posixpath.dirname(folder) if assessment == "sre" else folder
    questions = posixpath.join(work, "owner-questions.md") if work else "owner-questions.md"
    writable = {e["path"] for e in m["snapshot"]["files"]
                if e["class"] == "state" or e["class"] in FINDING_CLASSES or e["path"] == questions}
    return work, writable


def make_workspace(retention, m, seen, path, assessment, arm, run, kit, entry):
    """The workspace at path, registered already, made by handle (Publication): opened from the
    runner folder it was registered in (its device the one recorded), never through a link, each
    object recorded the moment it is made. In order: the snapshot's files at the engagement's own
    paths, each read from the store by handle and checked against the manifest's SHA-256 before it
    is written, and read back after (RL08): read-only (0444), but the working copies (0644), the
    state file transformed (working_state(), RL09); the working folder's findings/; the
    instructions file from the 3.3a renderer (0444); the kit at the arm's commit (files 0444, or
    0555 when executable); a local git repository with no remote (.git written by hand: HEAD,
    config, objects/, refs/), checked with git; then the kit's folders made read-only (0555);
    last, publish the ledger entry. Undo only while the ledger is known to be unpublished.
    Keep the workspace if publication has succeeded or its outcome is uncertain.
    The registration stays in the inventory whatever happens: purge-check lists the path."""
    store, root = retention.store, retention.root
    parent, name = os.path.dirname(path), os.path.basename(path)
    work, writable = workspace_layout(m, assessment)
    base = f"{store_folder(assessment)}/{SNAPSHOT_DIR}"

    def still(when):
        return lock_holds(root, root, seen, when)
    p = Publication(seen, still)
    ledger = LedgerCommit()
    hashes = {}

    def located():
        """None when the workspace is still the folder prepare made, at its registered path (the
        runner folder it was made in, by identity, and the entry there, by identity); else why
        not, or why that cannot be told. Never undoes anything: a run the ledger may name stays."""
        if top is None or top[3] is None or rfd is None:
            return "the workspace's identity was never read"
        try:
            fd, why = open_folder(parent, None, parent, {})
            if why:
                return f"the runner folder {why}"
            try:
                st = os.fstat(fd)
                if (st.st_dev, st.st_ino) != p.idents[rfd]:
                    return f"the runner folder {parent} is not the folder the workspace was made in"
                got, why = entry_in(fd, name)
            finally:
                os.close(fd)
        except OSError as x:
            return f"whether it is there cannot be checked ({x.strerror or x})"
        if why:
            return f"whether it is there cannot be checked ({why})"
        if got is None:
            return "nothing is at that path"
        if tuple(got[:2]) != tuple(top[3]):
            return "what is at that path is not the folder prepare made"
        return None

    top = rfd = None

    def check_workspace(when):
        p.check(when)
        for item in p.made:
            parent, name, is_dir, ident, _ = item
            if is_dir:
                continue
            p.require_file(item)
            expected = hashes.get((parent, name))
            if expected is not None:
                digest, why = stored_hash(parent, name, ident)
                if why or digest != expected:
                    raise PrepareError("RL10", f"{p.shown(parent, name)}: {why or 'changed after copying'}")

    try:
        try:
            inv, _, why = read_inventory(root, seen)
            reg = next((w for w in (inv or empty_inventory())["workspaces"]
                        if (w["assessment"], w["run"], w["path"]) == (assessment, run, path)), None) if not why else None
            if reg is None:
                raise PrepareError("RL10", f"the inventory holds no registration of {path} for the {assessment} run "
                                           f"{run}: nothing is made at a path purge-check cannot list")
            rfd, why = open_folder(parent, None, parent, seen)
            if why:
                raise PrepareError("RL10", f"the runner folder {why}")
            p.opened(rfd, parent)
            if p.idents[rfd][0] != reg["device"] or os.path.realpath(parent) != parent:
                raise PrepareError("RL10", f"the runner folder {parent} is not on the device the inventory recorded "
                                           f"({reg['device']}), or is reached through a link now")
            got, why = entry_in(rfd, name)
            if why or got is not None:
                raise PrepareError("RL10", f"{path} {why or 'is there already'}: a workspace is made once, by prepare")
            os.mkdir(name, 0o700, dir_fd=rfd)
            top = p.created(rfd, name, True)
            wfd, why = sub_folder(rfd, name, path, seen)
            if why or wfd is None:
                raise PrepareError("RL10", why or f"{path} is not there after it was made")
            p.opened(wfd, path)
            top[3], top[4] = p.idents[wfd], wfd
            inner = {"": wfd}

            def into(rel):
                at = ""
                for part in [x for x in rel.split("/") if x]:
                    nxt = posixpath.join(at, part)
                    if nxt not in inner:
                        inner[nxt] = p.folder(inner[at], part, os.path.join(path, *nxt.split("/")))
                    at = nxt
                return inner[at]

            def place(rel, data, mode, want, rule):
                dfd, leaf = into(posixpath.dirname(rel)), posixpath.basename(rel)
                write_at(dfd, leaf, data, mode, p.file_made(dfd, leaf))
                hashes[dfd, leaf] = want
                got, why = stored_hash(dfd, leaf, p.made[-1][3])
                if why or got != want:
                    raise PrepareError(rule, f"{os.path.join(path, *rel.split('/'))}: the copy written "
                                             + (why or f"has the SHA-256 {got}, not {want}"))
            copies = 0
            for e in m["snapshot"]["files"]:
                data, why = stored_file(store, f"{base}/{e['path']}", seen)
                if why or sha256(data) != e["sha256"]:
                    raise PrepareError("RL08", f"{os.path.join(store, *base.split('/'), *e['path'].split('/'))} "
                                               + (why or f"has the SHA-256 {sha256(data)}, not the manifest's "
                                                         f"{e['sha256']}") + ": nothing more is copied")
                if e["class"] == "state":
                    text, why = working_state(data, arm, run)
                    if why:
                        raise PrepareError("RL09", f"{e['path']}: {why}")
                    data = text.encode("utf-8")
                place(e["path"], data, 0o644 if e["path"] in writable else 0o444, sha256(data),
                      "RL09" if e["class"] == "state" else "RL08")
                copies += e["path"] in writable
            into(posixpath.join(work, "findings"))
            sys.modules.setdefault("replay", sys.modules[__name__])  # one module, run as a script too
            import replay_instructions  # the 3.3a renderer, which imports this module as replay
            try:
                text = replay_instructions.render_arm(m, kit)
            except (KeyError, ValueError, OSError) as x:
                raise PrepareError("RL10", f"the instructions cannot be rendered ({x})") from x
            place(INSTRUCTIONS, text.encode("utf-8"), 0o444, sha256(text.encode("utf-8")), "RL10")
            kit_folders = [into(KIT_DIR)]
            for rel, mode, data in kit["files"]:
                had = set(inner)
                dfd = into(posixpath.join(KIT_DIR, posixpath.dirname(rel)))
                kit_folders += [inner[x] for x in inner if x not in had]
                leaf = posixpath.basename(rel)
                write_at(dfd, leaf, data, 0o555 if mode == "100755" else 0o444, p.file_made(dfd, leaf))
                hashes[dfd, leaf] = sha256(data)
            gfd = into(".git")
            for leaf, data in (("HEAD", b"ref: refs/heads/main\n"), ("config", GIT_CONFIG)):
                write_at(gfd, leaf, data, 0o644, p.file_made(gfd, leaf))
            for rel in (".git/objects/info", ".git/objects/pack", ".git/refs/heads", ".git/refs/tags"):
                into(rel)
            check_workspace("before the workspace's repository is checked")
            env = dict(os.environ, **GIT_ENV)
            try:
                top_git = subprocess.run(["git", "-C", path, "rev-parse", "--show-toplevel"], capture_output=True,
                                         env=env)
                remotes = subprocess.run(["git", "-C", path, "remote"], capture_output=True, env=env)
            except OSError as x:
                raise PrepareError("RL10", f"git cannot be run in the workspace ({x.strerror or x})") from x
            if (top_git.returncode != 0 or os.path.realpath(top_git.stdout.decode("utf-8", "replace").strip()) != path
                    or remotes.returncode != 0 or remotes.stdout.strip()):
                raise PrepareError("RL10", f"{path} is not a git repository of its own with no remote")
            for fd in kit_folders:
                os.fchmod(fd, 0o555)
            # The workspace established on disk before the ledger can name it: every folder made
            # (its entries), then the runner folder (the workspace's own entry).
            try:
                for fd in list(dict.fromkeys(inner.values())) + [rfd]:
                    os.fsync(fd)
            except OSError as x:
                raise PrepareError("RL10", f"{path}: the workspace cannot be flushed to disk ({x.strerror or x}): the "
                                           "run is not appended") from x
            publish_ledger(retention, m, seen, assessment, entry, ledger, check_workspace)
            return copies, located()
        except BaseException as e:
            if ledger.state == "unpublished":
                p.undo(e)
            state = "durably published" if ledger.state == "committed" else "publication or durability is uncertain"
            temporary = f"; check temporary path {ledger.temporary}" if ledger.temporary else ""
            where = located()
            err = PrepareError("RL11", f"{run}: ledger {state} ({str(e) or type(e).__name__}); " + (
                f"workspace retained at {path}" if where is None else
                f"the workspace is not undone, and is not established at {path}: {where}") + temporary)
            err.located = where
            raise err from e
    finally:
        p.close()


def publish_ledger(retention, m, seen, assessment, entry, ledger=None, check_workspace=None):
    """The run appended to the type's ledger, under the engagement's lock, once its workspace is
    made: the ledger read again (read_ledger()), and on that very read, before anything is
    appended: its continuity with HEAD (RL04), the run id in neither the ledger nor (for another
    path) the inventory (RL07), and the new ledger whole against the inventory and the freeze
    (RL03, RL05); then published (publish_control(), RL11). Raises PrepareError."""
    root = retention.root
    rel = LEDGERS[assessment]
    doc, ident, why = read_ledger(root, assessment, seen)
    if why:
        raise PrepareError(why[0][0], why[0][1])
    broken = ledger_continuity(root, assessment, doc)
    if broken:
        raise PrepareError("RL04", f"{broken}: nothing is appended to it")
    doc = doc or {"ledger": LEDGER_VERSION, "assessment": assessment, "runs": []}
    inv, _, why = read_inventory(root, seen)
    if why:
        raise PrepareError("RL03", f"{why[0][0]} {why[0][1]}")
    if any(e["run"] == entry["run"] for e in doc["runs"]):
        raise PrepareError("RL07", f"the run {entry['run']} is in the ledger already: a run id is never reused")
    clash = [w for w in inv["workspaces"] if (w["assessment"], w["run"]) == (assessment, entry["run"])
             and w["path"] != entry["workspace"]]
    if clash:
        raise PrepareError("RL07", f"the run {entry['run']} is registered for another workspace ({clash[0]['path']})")
    new = dict(doc, runs=doc["runs"] + [entry])
    wrong = ledger_refusals(new, assessment) or ledger_relations(new, inv, m, assessment)
    if wrong:
        raise PrepareError(wrong[0][0], f"the ledger would not hold with the run appended: {wrong[0][1]}")
    text = LEDGER_HEAD + yaml.safe_dump(new, sort_keys=False, allow_unicode=True, width=10000)
    if check_workspace is not None:
        check_workspace("before the run is appended to the ledger")
    try:
        leftovers_note(publish_control(root, LEDGER_NAME, text, ident, 0o644, seen, posixpath.dirname(rel), ledger))
    except Indeterminate as e:
        if ledger is not None:
            ledger.state = "uncertain"
            if e.residual:
                ledger.temporary = e.residual[0]
        raise PrepareError("RL11", str(e)) from e
    except PublishError as e:
        raise PrepareError("RL11", f"the run cannot be appended to {rel} ({publish_failure(e)})") from e


def preparation_note(retention, seen, part, entry):
    """An entry appended to the deletion inventory's part (pending, settled, cleanups) under the
    engagement's lock, on the inventory as read now, which must continue its copy at HEAD; the
    whole inventory checked before it is written (write_inventory()). (None, False) when it is
    recorded durably; else (why, uncertain): uncertain when it may be published (Indeterminate,
    or a failure after which the inventory cannot be read again), "published" when the write
    failed yet the inventory read again holds the entry (why then says, in the same words for
    every part, that its survival across a crash is not established: UNDURABLE), False only when
    the inventory read again shows it is not written. A temporary file the failed write left is
    named in why whichever of these it is (residual_note())."""
    root = retention.root
    inv, ident, why = read_inventory(root, seen)
    if why:
        return f"{why[0][0]} {why[0][1]}", False
    broken = inventory_continuity(root, inv)
    if broken:
        return broken, False
    doc = dict(inv or empty_inventory())
    doc[part] = list(doc.get(part, [])) + [entry]
    try:
        leftovers_note(write_inventory(root, doc, ident, seen))
    except PublishError as e:
        if isinstance(e, Indeterminate):
            return publish_failure(e), True
        # A failure is "not written" only when the inventory read again shows it: an error can
        # arrive after the rename took effect, as for the ledger.
        again, _, why = read_inventory(root, seen)
        if why:
            return (f"{e}{residual_note(e)}; whether it was published cannot be told: the inventory cannot be read "
                    f"again ({why[0][0]} {why[0][1]})"), True
        if entry in (again or {}).get(part, []):
            return f"{e}{residual_note(e)}; yet the inventory read again holds it: {UNDURABLE}", "published"
        return publish_failure(e), False
    return None, False


def record_cleanup(retention, seen, assessment, run, path, residual, day):
    """What a failed preparation's rollback could not remove, recorded in the inventory's cleanups
    before prepare returns: purge-check refuses (RP10) until a person reconciles it. If this
    fails, the preparation pending recorded before anything was made stays unsettled, and
    purge-check refuses it the same way. As preparation_note()."""
    return preparation_note(retention, seen, "cleanups", {
        "path": path, "assessment": assessment, "run": run, "residual": [str(x) for x in residual],
        "recorded": day.isoformat()})


def settle_preparation(retention, seen, assessment, run, path, outcome, day):
    """The preparation pending at path settled (outcome: prepared, retained, rolled_back): only
    once the ledger is committed, the workspace retained whole, or what was made verified
    removed. As preparation_note(): unless it is uncertain, a failure leaves it pending."""
    return preparation_note(retention, seen, "settled", {
        "path": path, "assessment": assessment, "run": run, "outcome": outcome, "recorded": day.isoformat()})


def prepare_run(retention, m, seen, held, a, today, doc, inv, kit):
    """prepare --arm, under the engagement's lock, once the ledger, the kit and the eligibility gate
    hold (m is the frozen manifest): the run id assigned, the workspace registered
    (register_workspace(): RI), made and verified (make_workspace()), and the run appended to the
    ledger (publish_ledger()). 0 or 1."""
    t, arm, day = a.assessment, a.arm, today or today_utc()
    where = os.path.join(retention.root, *LEDGERS[t].split("/"))
    run = next_run(arm, doc, inv, t)
    runner = a.runner
    path = os.path.join(runner, f"{t}-{run}")
    canonical, out = register_workspace(retention, t, run, path, held, seen, day, a.decisions)
    if out:
        for r in out:
            print(r, file=sys.stderr)
        return 1
    # The preparation pending, durably, before anything is made at the path: whatever happens next
    # (a crash, a cleanup that cannot be recorded), purge-check refuses (RP10) until it is settled
    # or a person reconciles it.
    why, uncertain = preparation_note(retention, seen, "pending", {"path": canonical, "assessment": t, "run": run,
                                                                    "recorded": day.isoformat()})
    if why:
        known = {"published": "; the inventory read again holds it pending, so purge-check refuses (RP10) until a "
                              f"person gives --resolved {canonical}",
                 True: "; whether it is recorded pending is not established: if it is, purge-check refuses (RP10) "
                       f"until a person gives --resolved {canonical}"}.get(uncertain, "")
        print(Refusal(canonical, "RL10", f"the preparation cannot be recorded as pending in {INVENTORY} ({why}): "
                                         f"nothing is made at {canonical}; it stays registered, and the run id {run} "
                                         f"is never given again{known}"), file=sys.stderr)
        return 1
    entry = {"run": run, "assessment": t, "arm": arm, "kit_version": kit["version"], "kit_commit": kit["commit"],
             "kit_tree": kit["tree"], "workspace": canonical,
             "decision_ref": ref_text(retention.record["decision_ref"]), "prepared": day.isoformat(),
             "frozen": frozen_of(m), "outcome": None, "collection": "prepared"}

    def settle(outcome, located=None):
        """A settlement only of what is established: a workspace prepared or retained is settled
        only while it is still the folder made at its registered path (located None)."""
        if located is not None:
            return (f" The preparation stays pending in {INVENTORY}: the workspace is not established at its "
                    f"registered path ({located}), so purge-check refuses (RP10) until a person reconciles it "
                    f"and gives --resolved {canonical}.")
        why, uncertain = settle_preparation(retention, seen, t, run, canonical, outcome, day)
        if why is None:
            return ""
        if uncertain == "published":
            return (f" The settlement ({outcome}) is in {INVENTORY} as read again, though its write reported a "
                    f"failure ({why}).")
        if uncertain:
            return (f" Whether the settlement ({outcome}) is recorded in {INVENTORY} is not established ({why}): if "
                    f"it is not, the preparation is pending and purge-check refuses (RP10) until a person gives "
                    f"--resolved {canonical}.")
        return (f" The settlement could not be written to {INVENTORY} ({why}): the preparation stays pending, and "
                f"purge-check refuses (RP10) until a person gives --resolved {canonical}.")
    try:
        copies, located = make_workspace(retention, m, seen, canonical, t, arm, run, kit, entry)
    except PrepareError as e:  # the ledger may hold the run: the workspace is never undone
        print(Refusal(where, e.rule, str(e) + settle("retained", getattr(e, "located", "not checked"))),
              file=sys.stderr)
        return 1
    except PublishError as e:
        cause = e.__cause__
        rule = cause.rule if isinstance(cause, PrepareError) else "RL10"
        left = "; what it had made is removed" + (settle("rolled_back") if not e.residual else "")
        if e.residual:
            why, uncertain = record_cleanup(retention, seen, t, run, canonical, e.residual, day)
            left = (f"; what could not be removed is left: {'; '.join(e.residual)}; "
                    + (f"it is recorded in the inventory as an unresolved cleanup: purge-check refuses (RP10) until "
                       f"a person deletes it and gives --resolved {canonical}" if why is None else
                       f"{ {'published': 'it is in the inventory as read again, though its write failed', True: 'whether it is recorded in the inventory is not established'}.get(uncertain, 'it could not be recorded in the inventory')} "
                       f"({why}); either way the preparation stays pending there, never settled, so purge-check "
                       f"refuses (RP10) until a person deletes it and gives --resolved {canonical}"))
        print(Refusal(canonical if rule in ("RL08", "RL09", "RL10") else where, rule,
                      f"{e}{left}. The workspace stays registered in the inventory ({INVENTORY}), so purge-check "
                      f"lists {canonical}; the run id {run} is never given again"), file=sys.stderr)
        return 1
    if located is not None:
        print(Refusal(canonical, "RL10", f"the run {run} is appended to the ledger, but once it was the workspace "
                                         f"was no longer established at {canonical}: {located}."
                                         + settle("prepared", located)), file=sys.stderr)
        return 1
    print(f"run {run} prepared ({t}, arm {arm}): workspace {canonical}")
    print(f"  kit {kit['version']} at {kit['commit']} (tree {kit['tree']}), read-only in {KIT_DIR}/")
    print(f"  snapshot: {len(m['snapshot']['files'])} files, each verified against the manifest; {copies} working "
          f"copies writable, the rest read-only; state {m['state']} with stage {REPLAYED} in draft and replay: "
          f"{{arm: {arm}, run: {run}}}")
    print(f"  instructions: {INSTRUCTIONS}; a local git repository with no remote")
    print(f"  ledger: {LEDGERS[t]}, outcome none, collection prepared; registered in {INVENTORY}")
    note = settle("prepared")
    if note:
        print(f"  note:{note}")
    return 0


def main(argv=None, today=None):
    """The command line. today is not an option: only a Python caller (the tests) passes it."""
    ap = argparse.ArgumentParser(prog="replay.py", description="Replay a confirmed stage 4 under a retention record.")
    sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("retention", help="does replay/retention.yml hold?")
    r.add_argument("--repo", default=".", metavar="DIR", help="a folder of the engagement repository (default: .)")
    r.add_argument("--decisions", metavar="FILE", help="the decision register (default: ROOT/decisions.md)")
    r.add_argument("--store", metavar="PATH", help="the store a command will use: must be the recorded one")
    cp = sub.add_parser("checkpoint", help="verify and record the clean input before the original stage 4")
    cp.add_argument("--repo", default=".", metavar="DIR")
    cp.add_argument("--assessment", choices=TYPES, default=DEFAULT_TYPE)
    cp.add_argument("--decisions", metavar="FILE")
    cp.add_argument("--state", metavar="PATH")
    cp.add_argument("--facts", metavar="PATH")
    sn = sub.add_parser("snapshot", help="check the boundaries and write the snapshot, the reference and the manifest")
    sn.add_argument("--repo", default=".", metavar="DIR", help="a folder of the engagement repository (default: .)")
    sn.add_argument("--decisions", metavar="FILE", help="the decision register (default: ROOT/decisions.md)")
    sn.add_argument("--assessment", choices=TYPES, default=DEFAULT_TYPE,
                    help=f"the assessment type replayed (default: {DEFAULT_TYPE})")
    sn.add_argument("--input-commit", required=True, metavar="A",
                    help="the last commit before stage 4 began drafting")
    sn.add_argument("--reference-commit", required=True, metavar="B",
                    help="the commit that first confirms stage 4 after A")
    sn.add_argument("--reason-input", metavar="TEXT", help="why A is the input boundary (required)")
    sn.add_argument("--reason-reference", metavar="TEXT", help="why B is the reference boundary (required)")
    sn.add_argument("--facts", metavar="PATH", help="facts ledger from the repository root (default: facts.md)")
    sn.add_argument("--state", metavar="PATH",
                    help=f"the state file, from the repository root (default: the type's, {STATES['observability']} "
                         f"or {STATES['sre']})")
    sn.add_argument("--supplied", type=supplied_arg, metavar="IDS",
                    help="the findings a person wrote before stage 4, F-001,F-002, or none; required when "
                         "findings are at the input of an engagement of one type, refused in a combined one")
    v = sub.add_parser("verify", help="check the type's snapshot in the store against its manifest")
    v.add_argument("--repo", default=".", metavar="DIR", help="a folder of the engagement repository (default: .)")
    v.add_argument("--decisions", metavar="FILE", help="the decision register (default: ROOT/decisions.md)")
    v.add_argument("--assessment", choices=TYPES, default=DEFAULT_TYPE,
                   help=f"the assessment type whose snapshot is verified (default: {DEFAULT_TYPE})")
    for name, what in (("eligibility", "write the type's eligibility sheet (and, combined, its reference attribution "
                                        "record) from the reference in the store"),
                       ("prepare", "check the filled sheet and record, and freeze their hashes in the manifest at the "
                                   "first prepare; with --arm, make a run's workspace and append it to the run ledger"),
                       ("group", "verify the freeze and group completed, collected runs for adjudication"),
                       ("review-queue", "prepare a private second review from verified collections"),
                       ("review-report", "audit and report a private second review"),
                       ("report", "publish the selected assessment’s Replay report from verified decisions")):
        c = sub.add_parser(name, help=what)
        c.add_argument("--repo", default=".", metavar="DIR", help="a folder of the engagement repository (default: .)")
        c.add_argument("--decisions", metavar="FILE", help="the decision register (default: ROOT/decisions.md)")
        c.add_argument("--assessment", choices=TYPES, default=DEFAULT_TYPE,
                       help=f"the assessment type (default: {DEFAULT_TYPE})")
        if name == "review-report":
            c.add_argument("--phase", choices=("prepare", "select", "finalize"), required=True)
            c.add_argument("--sample-per-stratum", type=int)
            c.add_argument("--budget-minutes", type=int)
        if name == "review-queue":
            c.add_argument("--receipt-format", choices=("current", "0.24.3"), default="current",
                           help="original controller receipt format for the entire assessment (default: current)")
        if name == "prepare":
            c.add_argument("--arm", choices=ARMS, help="make a run of this arm: its workspace and its ledger entry")
            c.add_argument("--kit-commit", metavar="C", help="with --arm: the kit commit the run uses (required)")
            c.add_argument("--runner", metavar="DIR", help="with --arm: the runner's folder, where the workspace "
                                                           "TYPE-RUN is made (required; absolute)")
            c.add_argument("--kit", metavar="DIR", help=f"with --arm: the kit's git repository (default: this kit, {KIT})")
    collect = sub.add_parser("collect", help="publish a finished run and delete its workspace")
    collect.add_argument("run", metavar="ARM-N")
    collect.add_argument("--assessment", choices=TYPES, default=DEFAULT_TYPE)
    collect.add_argument("--repo", default=".", metavar="DIR")
    collect.add_argument("--decisions", metavar="FILE")
    collect.add_argument("--kit", default=KIT, metavar="DIR", help="kit repository used by prepare")
    stop = sub.add_parser("stop", help="stop both types and list their discarded workspaces for deletion")
    stop.add_argument("--repo", default=".", metavar="DIR")
    launch = sub.add_parser("launch", help="start a prepared run only after successful preflight")
    launch.add_argument("run", metavar="ARM-N")
    launch.add_argument("--assessment", choices=TYPES, default=DEFAULT_TYPE)
    launch.add_argument("--repo", default=".", metavar="DIR")
    launch.add_argument("--decisions", metavar="FILE")
    launch.add_argument("--kit", default=KIT, metavar="DIR", help="kit repository used by prepare")
    launch.add_argument("--attest-model-only", action="store_true",
                        help="confirm only the approved model endpoint is reachable for this run")
    wd = sub.add_parser("withdraw", help="record the leave's withdrawal: in the deletion inventory, then in the record")
    wd.add_argument("decision", metavar="D-NN", help="the register decision that withdraws the leave")
    wd.add_argument("--repo", default=".", metavar="DIR", help="a folder of the engagement repository (default: .)")
    wd.add_argument("--decisions", metavar="FILE", help="the decision register (default: ROOT/decisions.md)")
    ra = sub.add_parser("reauthorize", help="record that the retained data passes to a later decision: in the "
                                            "deletion inventory, then in the record")
    ra.add_argument("decision", metavar="D-NN", help="the register decision the retained data passes to")
    ra.add_argument("--repo", default=".", metavar="DIR", help="a folder of the engagement repository (default: .)")
    ra.add_argument("--decisions", metavar="FILE", help="the decision register (default: ROOT/decisions.md)")
    pc = sub.add_parser("purge-check", help="list what to delete, check what the tool can see, and with --confirm "
                                            "record the dated confirmation")
    pc.add_argument("--repo", default=".", metavar="DIR", help="a folder of the engagement repository (default: .)")
    pc.add_argument("--confirm", action="store_true", help="record the confirmation, when nothing listed is left")
    pc.add_argument("--attested-by", metavar="NAME", help="with --confirm: the person who attests the deletion")
    pc.add_argument("--attest", action="append", metavar="TEXT",
                    help="another item the leave names that the tool cannot see (repeatable)")
    pc.add_argument("--resolved", action="append", metavar="PATH",
                    help="a workspace whose preparation is pending and never settled, or whose cleanup (what a failed "
                         "prepare could not remove) is recorded, that a person has reconciled by hand: recorded by "
                         "path in the confirmation's resolved (repeatable)")
    a = ap.parse_args(argv)
    if not os.path.isdir(a.repo):
        print(f"replay.py: {a.repo} is not a folder", file=sys.stderr)
        return 2
    if a.cmd in ("checkpoint", "snapshot"):
        return cmd_snapshot(a, today)
    if a.cmd == "verify":
        return cmd_verify(a, today)
    if a.cmd == "prepare" and a.arm is None and (a.kit_commit, a.runner, a.kit) != (None, None, None):
        ap.error("prepare: --kit-commit, --runner and --kit go with --arm")
    if a.cmd == "prepare" and a.arm is not None and (a.kit_commit is None or a.runner is None):
        ap.error("prepare --arm needs --kit-commit C and --runner DIR")
    if a.cmd == "prepare" and a.arm is not None and a.kit is None:
        a.kit = KIT
    if a.cmd in ("eligibility", "prepare"):
        return {"eligibility": cmd_eligibility, "prepare": cmd_prepare}[a.cmd](a, today)
    if a.cmd in ("group", "report", "review-queue", "review-report"):
        return cmd_group_or_report(a, today)
    if a.cmd in ("stop", "launch", "collect"):
        sys.modules.setdefault("replay", sys.modules[__name__])
        import replay_lifecycle
        try:
            if a.cmd == "stop":
                return replay_lifecycle.stop(a.repo)
            if a.cmd == "collect":
                import replay_collect
                replay_collect.collect(a, today)
                print(f"collected {a.assessment} {a.run}")
                return 0
            replay_lifecycle.launch(a)
            print(f"started {a.assessment} {a.run}")
            return 0
        except (replay_lifecycle.LifecycleError, OSError, PublishError) as exc:
            print(f"{a.cmd}: {exc}", file=sys.stderr)
            return 1
    if a.cmd == "withdraw":
        return cmd_withdraw(a, today)
    if a.cmd == "reauthorize":
        return cmd_reauthorize(a, today)
    if a.cmd == "purge-check":
        return cmd_purge_check(a, today)
    return cmd_retention(a, today)


if __name__ == "__main__":
    sys.exit(main())
