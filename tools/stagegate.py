#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check an engagement state file: may a stage start, and is the file itself sound.

    tools/stagegate.py check engagement-state.yml N [--decisions FILE]
    tools/stagegate.py lint engagement-state.yml [--since REV] [--decisions FILE] [--summary FILE]
                                                              with --since, also against the file at a git
                                                              revision and the review files it named there.
                                                              --decisions reads Decided by when answered_by
                                                              is absent. It never guesses an actor.

Exit: 0 clean (warnings allowed) or stage may start, 1 rule violations or stage blocked,
2 usage or parse error. Gates: tools/agent/README.md, "Gates"; rule IDs: tools/stagegate.md.
The tool only reads: a person sets a stage to confirmed by editing the file.
"""
import argparse
import datetime
import math
import os
import re
import subprocess
import sys

try:
    import yaml
except ImportError:
    print("stagegate.py: PyYAML is required (pip install pyyaml)", file=sys.stderr)
    sys.exit(2)

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from parties import PROXY_ROLES, is_lead, lead_names, normalize, parts_of  # noqa: E402
from parties import is_placeholder as parties_placeholder, validate_scope  # noqa: E402
from parties import corrected_names, corrections  # noqa: E402

STAGES = {
    1: "Inventory",
    2: "Target model",
    3: "Gap",
    4: "Findings",
    5: "Maturity",
    6: "Recommendations",
}
STATUSES = ("not_started", "draft", "handed_over", "returned", "confirmed")
CONFIRMATION = ("confirmed_by", "confirmed_on", "decision_ref")
# Recorded with a confirmation when known: the lead's hours reworking the stage's output.
# Absent means not measured, never zero; set once, with the confirmation (G12).
CONFIRMATION_OPTIONAL = ("rework_hours",)
# Set with the confirmation when the lead confirmed in the client's place. Part of the
# confirmation, so G12 treats a later edit as a rewrite. Absent means the lead confirmed
# as lead, which is the lead's role and is not a warning.
OWNER_MARK = ("acting_as_owner",)
# An answer given on someone else's behalf, in free text: "answering for the sponsor", "acting as
# owner", "on behalf of the sponsor", "on the sponsor's behalf", "representing the sponsor",
# "delegated by the CTO", "authorized by the sponsor", "proxy for DevOps". Not when "not" comes
# right before it ("not acting for"). A small grammar, not a reading of meaning: "never acting
# for" still reads as a proxy. It says nothing about who the actor is (is_lead).
PROXY = re.compile(r"(?<!\bnot )\b(?:(?:answering|acting|answered|acted) (?:for|as)|on behalf of"
                   r"|on \S[^,]*?'s behalf|representing|in place of|delegated (?:by|to|from)"
                   r"|delegate (?:of|for)|authori[sz]ed by|proxy (?:for|of))\b")
# A part that is someone's proxy: "sponsor's proxy", "the CTO's delegate".
POSSESSIVE_PROXY = re.compile(r"(?P<p>.+)'s (?:proxy|delegate)")
# The proxy wording that names whose answer it was, as one whole part after the actor.
PRINCIPAL_FORMS = [re.compile(x) for x in (
    r"(?:answering|acting|answered|acted) (?:for|as) (?P<p>.+)", r"on behalf of (?P<p>.+)",
    r"on (?P<p>.+)'s behalf", r"representing (?P<p>.+)", r"in place of (?P<p>.+)",
    r"delegated (?:by|from) (?P<p>.+)", r"delegate (?:of|for) (?P<p>.+)",
    r"authori[sz]ed by (?P<p>.+)", r"proxy (?:for|of) (?P<p>.+)", r"(?P<p>.+)'s (?:proxy|delegate)")]
DELEGATED_TO = re.compile(r"delegated to (?P<a>.+)")
# A second part that is a role, which a "Name, ROLE" restatement may drop (G12). Kept small: any
# other second part ("Smith, Alice", "Alice Smith (Bob Jones)") is kept in the name, whole.
ROLE_PART = re.compile(r"(?:(?:product|service|system|business|data|technical|platform|process|risk) )?owner"
                       r"|(?:executive )?sponsor|(?:the )?(?:engagement )?lead"
                       r"|ceo|cto|cio|cfo|coo|cso|ciso|cdo|cpo|chro"
                       r"|(?:head|director|vp) of \w[\w -]*|vp \w[\w -]*")
# Free text whose authority is ambiguous, which only the structured form settles (W08).
PROXY_HINT = re.compile(r"[()\[\]]|\bfor\b|\bbehalf\b|\bdelegat\w*|\bauthori[sz]\w*|\bproxy\b|\bdeputy\b"
                        r"|\brepresent\w*")
# The structured answer: answered_by: {name, role}, and on_behalf_of beside it on the question.
# owner is the client's own answer; lead and delegate, or any on_behalf_of, are provisional.
ANSWER_ROLES = ("owner", "lead", "delegate")
ANSWER_KEYS = ("name", "role")
# A question replaced by another: superseded_by names the question that replaces it, and
# superseded_ref the decision-register id of the replacement. The old question and its answer stay.
SUPERSEDE = ("superseded_by", "superseded_ref")
RECHECK = ("done", "not_done")  # optional: the sample re-check by another path
ASSESSMENTS = ("observability", "sre")  # absent: observability
# Who prepared a review: a person alone, or a person working with an assistant (an AI tool),
# which the review then names in assistant. Read by harness-metrics.py to split the shares.
PREPARED = ("person", "person_with_assistant")
# What drafted a stage: the kit version its prompts were assembled from (harness) and the
# agent's tool and model (agent). Set by the agent with draft; kept with the confirmation (G12).
DRAFTED = ("harness", "agent", "mixed_harness")
# A kit version, with optional build metadata: 0.18.0, v0.18.0, 0.18.0+1a2b3c4, 0.18.0+1a2b3c4.dirty.
HARNESS = re.compile(r"^v?\d+\.\d+\.\d+(\+[0-9A-Za-z.-]+)?$")
# The report's state after the six stages. Not inferred from a confirmed stage or from
# scope.access_granted_on. validated and later name a client's decision.
ACCEPTANCE = ("technically_complete", "validated", "ready_for_delivery", "accepted")
ACCEPTANCE_CLIENT = ("validated", "ready_for_delivery", "accepted")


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


def is_placeholder(v):
    """A template placeholder: the whole value is still in square brackets, ASCII or full-width
    (parties.is_placeholder)."""
    return is_text(v) and parties_placeholder(v)


def party(v):
    """A role or a name, normalized (parties.normalize): case, spacing, Unicode form and
    separator width ignored."""
    return normalize(v) if is_text(v) else ""


def strip_article(v):
    return v[4:] if v.startswith("the ") else v


def on_behalf(v):
    """True when free text says the answer was given for someone else: proxy wording (PROXY), a
    part that is a proxy role ("Bo, delegate"), or a possessive one ("sponsor's proxy")."""
    name = party(v)
    if not name:
        return False
    if PROXY.search(name):
        return True
    return any(x in PROXY_ROLES or POSSESSIVE_PROXY.fullmatch(x) for x in parts_of(name))


def text_kind(v, scope):
    """How free text reads: "lead", "proxy", or None for the owner's own answer."""
    if is_lead(v, scope):
        return "lead"
    if on_behalf(v):
        return "proxy"
    return None


def text_grammar(v, scope):
    """The narrow grammar a free-text actor may be restated from automatically, or None.

    Returns (actors, principal): the names the structured form may use for who answered, and
    whose answer it was. Recognised: one part ("Bo Chen", "product owner"); "Name, ROLE" with
    ROLE one more part in the small ROLE_PART list ("Alice Smith, product owner", "Ada Smith
    (lead)"), restated as the first part or the whole text; any other two parts that are not
    proxy wording ("Smith, Alice") only as the whole text; "Name, PROXY Principal" with PROXY one of PRINCIPAL_FORMS ("Bo, acting for
    DevOps", "Bo (on behalf of the sponsor)", "Bo, on the sponsor's behalf"); and
    "Principal, delegated to Name". The actor and the principal are each one whole part.
    Anything else is not restated automatically.
    """
    parts = parts_of(v)
    if len(parts) == 1:
        if PROXY.search(parts[0]) or on_behalf(parts[0]):
            return None
        return ({parts[0]}, None)
    if len(parts) != 2:
        return None
    first, second = parts
    if PROXY.search(first) or on_behalf(first):
        return None
    m = DELEGATED_TO.fullmatch(second)
    if m:
        return ({m.group("a")}, first)
    for form in PRINCIPAL_FORMS:
        m = form.fullmatch(second)
        if m:
            return ({first}, m.group("p"))
    if PROXY.search(second) or on_behalf(second):
        return None
    if ROLE_PART.fullmatch(second):
        return ({first, party(v)}, None)
    return ({party(v)}, None)


def resolve_answer(q, scope, decisions=None, conflicts=frozenset(), historical=False):
    """Who answered a question, and how the answer reads. Side-effect free: lint, the acceptance
    and summary checks and --since all read this one result.

    Returns a dict:
      answered  answer_ref is set
      source    "state" (answered_by), "register" (Decided by, via --decisions) or None
      value     the raw actor: text or {name, role}
      actor     the normalized name of who answered, or None when none can be read
      role      the structured role, or None for free text
      principal the normalized on_behalf_of, or None
      kind      None (the owner's own answer, final), "lead" or "proxy" (provisional)
      missing   the G17 message when no actor can be read
      errors    G17 messages: the answer contradicts itself or is malformed
      hint      True when free text is ambiguous authority (W08)

    historical: the answer of a settled superseded question (supersession). Its recorded role is
    kept as written and checked for form, but it is not current authority: role lead on a name a
    lead correction removed is not an error there.
    """
    conflicts = set(conflicts or ()) | set(getattr(decisions, "conflicts", ()))
    a = {"answered": False, "source": None, "value": None, "actor": None, "role": None,
         "principal": None, "kind": None, "missing": None, "errors": [], "hint": False}
    if not isinstance(q, dict):
        return a
    a["answered"] = is_text(q.get("answer_ref"))
    if not a["answered"]:
        for k in ("answered_by", "on_behalf_of"):
            if k in q:
                a["errors"].append(f"{k} set while the question is open; remove it, or record the answer")
        return a
    by, obo = q.get("answered_by"), q.get("on_behalf_of")
    if "on_behalf_of" in q:
        if not is_text(obo) or is_placeholder(obo):
            a["errors"].append(f"on_behalf_of names whose answer this is (a name or role); got {obo!r}")
        else:
            a["principal"] = party(obo)
    if by is None or (isinstance(by, str) and not by.strip()):
        ref = q.get("answer_ref")
        recovered = decisions.get(ref) if isinstance(decisions, dict) else None
        if ref in conflicts:
            a["missing"] = (f"{ref} is in the register more than once, with different Decided by values. "
                            "Reconcile the register. The check does not pick an actor.")
        elif decisions is None:
            a["missing"] = ("answered (answer_ref set) without answered_by. Resume an existing engagement "
                            "with --decisions DECISIONS.md, which reads that row's Decided by, or reconcile "
                            "by hand and set answered_by. The check does not guess an actor.")
        elif recovered is None or not is_text(recovered) or is_placeholder(recovered):
            a["missing"] = (f"answered_by is absent and {ref} has no Decided by to recover. "
                            "Reconcile by hand and set answered_by. The check does not guess an actor.")
        else:
            a.update(source="register", value=recovered)
    elif isinstance(by, str):
        if is_placeholder(by):
            a["missing"] = ("answered_by is still a template placeholder. Record who answered. "
                            "An unfilled scope.lead is allowed; an answered question is not.")
        else:
            a.update(source="state", value=by)
    elif isinstance(by, dict):
        a.update(source="state", value=by)
    else:
        a["errors"].append(f"answered_by is text or {{name, role}}; got {by!r}")
        return a
    if a["value"] is not None:
        read_actor(a, a["value"], scope, q.get("on_behalf_of"), historical=historical)
        free_text_rule(a, q, historical)
    return a


def free_text_rule(a, q, historical=False):
    """The one form rule for an answer's actor, applied wherever an answer is read (lint, check,
    acceptance, summary, and the settlement of a supersession chain): free text in answered_by is
    refused (G17; warning W09 until 0.22.0). Two records keep the form they were recorded in:
    Decided by recovered from the register (source "register"), and the answer of a settled
    superseded question (historical). A third is frozen but not yet settled: a question that
    carries a superseded_by mark, whose replacement is still open or unverified. G12 forbids
    restating it, so it is not refused; it is read as provisional (kind "frozen"), never final,
    so it authorizes nothing until the chain settles."""
    if a["source"] != "state" or not isinstance(a["value"], str) or historical:
        return a
    if is_text(q.get("superseded_by")):
        a["kind"] = a["kind"] or "frozen"
        return a
    a["errors"].append(free_text_message("answered_by", a["value"]))
    return a


def free_text_message(field, value):
    if field == "answered_by":
        return (f"answered_by is free text ({value!r}): an actor is recorded, not parsed. Record answered_by: "
                "{name, role: owner|lead|delegate}, with on_behalf_of beside it when someone answered for the "
                "owner; restating it on the same answer_ref is allowed within G12's grammar "
                "(tools/stagegate.md, \"Who answered, and on whose behalf\")")
    return (f"by is free text ({value!r}): an actor is recorded, not parsed. Record by: {{name, role: "
            "owner|lead|delegate}, with on_behalf_of beside it when someone acted for the owner; restating it "
            "on the same decision ref is allowed (tools/stagegate.md, \"Who set the state\")")


# How read_actor words its messages: (field, who acted, what they gave, where on_behalf_of goes).
ANSWER_WORDS = ("answered_by", "who answered", "an answer", "question")
ACCEPTANCE_WORDS = ("by", "who set the state", "a decision", "acceptance record")


def read_actor(a, v, scope, raw_obo=None, words=ANSWER_WORDS, historical=False):
    """Fill a (resolve_answer's dict, its principal already read) from v, the actor as text or
    {name, role}. One reading of a name, a role and a principal, shared by an answer
    (answered_by) and the acceptance record (by); words only word the messages."""
    field, who, what, host = words
    if isinstance(v, dict):
        extra = sorted(str(k) for k in v if k not in ANSWER_KEYS)
        name, role = v.get("name"), v.get("role")
        a["role"] = role
        if extra:
            a["errors"].append(f"{field} has name and role only; got {', '.join(extra)}"
                               + (f". on_behalf_of goes beside {field}, on the {host}" if "on_behalf_of" in v else ""))
        if not is_text(name) or is_placeholder(name):
            a["errors"].append(f"{field}.name is {who}, a name or a role; got {name!r}")
            a["kind"] = "proxy" if role != "lead" else "lead"
            return a
        a["actor"] = party(name)
        leads = lead_names(scope)
        if role not in ANSWER_ROLES:
            a["errors"].append(f"{field}.role is one of {', '.join(ANSWER_ROLES)}; got {role!r}")
        elif role != "lead" and is_lead(name, scope):
            a["errors"].append(f"{field}.name is the lead and role is {role}. The lead acting is "
                               f"role lead: not {what} of the client's.")
        elif role == "lead" and a["actor"] in corrected_names(scope):
            if not historical:
                a["errors"].append(f"{field}.role is lead, and {name!r} was removed from the lead's names by a "
                                   "correction (scope.lead_corrections): the record says they acted as lead. "
                                   "Record the answer again with a new answer_ref, or replace the question "
                                   "(superseded_by), which keeps this record as history.")
        elif role == "lead" and leads and a["actor"] not in leads:
            a["errors"].append(f"{field}.role is lead, and {name!r} is not scope.lead "
                               f"({scope.get('lead')!r}) nor in scope.former_leads. Write the lead's name "
                               "exactly as scope.lead has it.")
        elif role == "delegate" and not a["principal"]:
            a["errors"].append(f"{field}.role is delegate without on_behalf_of: name whose "
                               f"{what.split()[-1]} it is")
        elif role == "owner" and not a["principal"] and on_behalf(name):
            a["errors"].append(f"{field}.name reads as {what} on someone's behalf, and role is owner "
                               "with no on_behalf_of. Record role delegate and on_behalf_of.")
        if role == "lead" or is_lead(name, scope):
            a["kind"] = "lead"
        elif role != "owner" or a["principal"] or on_behalf(name):
            a["kind"] = "proxy"
        names = {a["actor"]}
    else:
        a["actor"] = party(v)
        a["kind"] = text_kind(v, scope) or ("proxy" if a["principal"] else None)
        a["hint"] = bool(on_behalf(v) or PROXY_HINT.search(party(v)))
        g = text_grammar(v, scope)
        names = g[0] if g else {a["actor"]} | set(parts_of(v)[:1])
        if g and g[1] and a["principal"] and strip_article(g[1]) != strip_article(a["principal"]):
            a["errors"].append(f"on_behalf_of {raw_obo!r} is not the principal the text names "
                               f"({g[1]!r}). Record one: {field}: {{name, role}} with on_behalf_of.")
    if a["principal"] and (a["principal"] in names or strip_article(a["principal"]) in
                           {strip_article(n) for n in names}):
        a["errors"].append(f"on_behalf_of names {who}; it names the one they acted for"
                           if words is not ANSWER_WORDS else
                           "on_behalf_of names who answered; it names the one they answered for")
    return a


def resolve_by(acc, scope):
    """Who set the acceptance state, read as an answer's actor is (read_actor): by is
    {name, role}, with on_behalf_of beside it on the record, or free text kept from older records
    (legacy, read from its wording). Side-effect free: lint, the acceptance and summary checks
    and --since all read this one result. Returns resolve_answer's dict, with legacy set for text;
    an absent or blank by has no actor and no error (the state decides whether one is needed)."""
    a = {"answered": False, "source": None, "value": None, "actor": None, "role": None,
         "principal": None, "kind": None, "missing": None, "errors": [], "hint": False, "legacy": False}
    if not isinstance(acc, dict):
        return a
    by, obo = acc.get("by"), acc.get("on_behalf_of")
    if "on_behalf_of" in acc:
        if not is_text(obo) or is_placeholder(obo):
            a["errors"].append(f"on_behalf_of names whose decision this is (a name or role); got {obo!r}")
        else:
            a["principal"] = party(obo)
    if by is None or (isinstance(by, str) and not by.strip()):
        if a["principal"]:
            a["errors"].append("on_behalf_of without by: record who set the state")
        return a
    if isinstance(by, str):
        if is_placeholder(by):
            return a
        a["legacy"] = True
    elif not isinstance(by, dict):
        a["errors"].append(f"by is {{name, role}}; got {by!r}")
        return a
    a.update(source="state", value=by)
    read_actor(a, by, scope, obo, ACCEPTANCE_WORDS)
    if a["legacy"]:
        # the same form rule as an answer's (free_text_rule): refused, still read from its wording
        a["errors"].append(free_text_message("by", by))
    return a


def authority_errors(state, acc, who, require=True):
    """Who may set this state (G18), from resolve_by's result: validated and accepted are the
    client's authorization, so not the lead (by name or role lead) and not someone acting for the
    owner (role delegate, or any on_behalf_of; free text: W03's proxy wording). ready_for_delivery
    is the record that the package is ready, and the lead or a delegate may set it. Read by lint
    and the acceptance check, and by the summary check (G21) before it reads Document status.
    With no actor (by absent, null or a placeholder) validated and accepted are refused unless
    require is False: lint reports that itself, as a missing field or a placeholder."""
    if state not in ("validated", "accepted"):
        return []
    if not who["actor"]:
        if not require or who["errors"]:
            return []
        return [f"{state} needs the client's owner recorded in by: {{name, role: owner}}"]
    if who["kind"] == "lead":
        return [f"by is the lead ({by_name(acc.get('by'))!r}). {state} is authorized by the client. "
                "ready_for_delivery is the record that the package is ready, and the lead may record it."]
    if who["kind"] == "proxy":
        return [(f"by reads as someone acting for the client ({acc.get('by')!r})" if who["legacy"] else
                 f"by is role {who['role']}" + (f" on behalf of {acc.get('on_behalf_of')!r}"
                                                if who["principal"] else ""))
                + f". {state} is authorized by the client's owner in their own name (role owner, no "
                "on_behalf_of); a delegate or proxy does not authorize it. Record the owner's own decision "
                "with a new decision ref. ready_for_delivery may be recorded by the lead."]
    return []


def by_name(v):
    """The name acceptance.by records: the structured name, or the free text itself."""
    return v.get("name") if isinstance(v, dict) else v


def has_by(v):
    """True when acceptance.by holds an actor: a mapping, or text that is not a placeholder."""
    return isinstance(v, dict) or (is_text(v) and not is_placeholder(v))


def answer_who(a):
    if a["kind"] == "frozen":
        return "in free text on a superseded question, kept as recorded"
    return "by the lead" if a["kind"] == "lead" else "on an owner's behalf"


def same_answer(old_q, old_scope, new_q, new_scope):
    """None when the new answer says what the old one said, else why not (same_actor)."""
    return same_actor(old_q.get("answered_by"), party(old_q.get("on_behalf_of")), old_scope,
                      new_q.get("answered_by"), party(new_q.get("on_behalf_of")))


def same_actor(old_by, old_p, old_scope, new_by, new_p, field="answered_by"):
    """None when the new actor says what the old one said, else why not. Read for an answer
    (answered_by, on_behalf_of) and for the acceptance record (by, on_behalf_of).

    A structured actor is kept as it is. Free text is kept, or restated once in the structured
    form within text_grammar(): the structured name is exactly the actor, any on_behalf_of is
    exactly the principal, and the role is what the text read under the scope in effect when it
    was recorded. The reading under each file's own scope is compared by the caller.
    """
    if isinstance(old_by, dict):
        if not (isinstance(new_by, dict) and party(old_by.get("name")) == party(new_by.get("name"))
                and old_by.get("role") == new_by.get("role") and old_p == new_p):
            return "a structured " + ("answer" if field == "answered_by" else "actor") + " is kept as it is"
    elif field == "by" and new_p != old_p and not isinstance(new_by, dict):
        return "free text is restated as {name, role}, with on_behalf_of beside it, not as text"
    elif isinstance(new_by, dict) or new_p != old_p:
        why = restatement(old_by, old_p, old_scope, new_by, new_p, field)
        if why:
            return why
    elif party(old_by) != party(new_by):
        return "the actor changed"
    return None


def restatement(old_text, old_p, old_scope, new_by, new_p, field="answered_by"):
    """None when new_by and new_p restate the free text old_text within text_grammar()."""
    g = text_grammar(old_text, old_scope)
    if g is None:
        return (f"{old_text!r} is not in the form that is restated automatically "
                "(\"Name\", \"Name, role\", \"Name, acting for Principal\")")
    actors, principal = g
    if principal and old_p and strip_article(principal) != strip_article(old_p):
        return (f"{old_text!r} names {principal!r} and on_behalf_of names {old_p!r}: which one is not "
                "restated automatically")
    principal = principal or old_p or None
    kind = text_kind(old_text, old_scope) or ("proxy" if principal else None)
    name = party(new_by.get("name")) if isinstance(new_by, dict) else party(new_by)
    role = new_by.get("role") if isinstance(new_by, dict) else None
    if isinstance(new_by, dict) and name not in actors:
        return f"{field}.name {new_by.get('name')!r} is not who " + ("answered" if field == "answered_by" else "acted") + f" in {old_text!r}"
    if not isinstance(new_by, dict) and name != party(old_text):
        return "the actor changed"
    if (new_p or None) != (principal or None) and not (new_p and principal
                                                       and strip_article(new_p) == strip_article(principal)):
        return (f"on_behalf_of {new_p or None!r} is not whose "
                + ("answer" if field == "answered_by" else "decision") + f" {old_text!r} was"
                + (f" ({principal!r})" if principal else ""))
    if role is not None:
        want = {"lead": ("lead",), "proxy": ("delegate",), None: ("owner",)}[kind]
        if kind == "proxy" and principal is None:
            return f"{old_text!r} names no principal to restate as on_behalf_of"
        if role not in want:
            return f"{old_text!r} reads as role {want[0]}, not {role}"
    return None


def lead_named(scope):
    """True when scope.lead holds a name, not a placeholder."""
    v = scope.get("lead") if isinstance(scope, dict) else None
    return is_text(v) and not is_placeholder(v)


def as_date(v):
    if isinstance(v, datetime.date):
        return v
    if isinstance(v, str):
        try:
            return datetime.date.fromisoformat(v.strip())
        except ValueError:
            return None
    return None


def is_stage(v):
    """A stage number: the integer 1-6. True and 1.0 compare equal to 1 in a dict, and are not one."""
    return isinstance(v, int) and not isinstance(v, bool) and v in STAGES


def is_hours(v):
    """Hours: a finite, non-negative number. Absent is checked by the caller."""
    return isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v) and v >= 0


def records_hours(doc):
    """True when the file records hours anywhere: then a missing value is worth a warning."""
    for s in doc.get("stages") or [] if isinstance(doc, dict) else []:
        if not isinstance(s, dict):
            continue
        if "rework_hours" in s:
            return True
        if any(isinstance(r, dict) and "review_hours" in r for r in s.get("reviews") or []):
            return True
    return False


def stages_by_number(doc, rep):
    """Index the stages list by number, reporting malformed and duplicate entries."""
    out = {}
    stages = doc.get("stages") if isinstance(doc, dict) else None
    if not isinstance(stages, list):
        rep.error("stages", "G02", "stages must be a list of the six stages")
        return out
    for i, s in enumerate(stages):
        n = s.get("number") if isinstance(s, dict) else None
        if not is_stage(n):
            rep.error(f"stages[{i}]", "G02", f"number must be the integer 1–6, got {n!r}")
            continue
        if n in out:
            rep.error(f"stage {n}", "G03", "listed twice")
            continue
        out[n] = s
    for n in STAGES:
        if n not in out:
            rep.error(f"stage {n}", "G02", "missing; list every stage, not_started if it has not begun")
    return out


def split_row(line):
    """Cells of a Markdown table row. A pipe escaped as \\| stays inside its cell."""
    s = line.strip()
    if s.startswith("|"):
        s = s[1:]
    if s.endswith("|") and not s.endswith("\\|"):
        s = s[:-1]
    cells, buf, escaped = [], [], False
    for ch in s:
        if escaped:
            buf.append(ch)
            escaped = False
        elif ch == "\\":
            escaped = True
        elif ch == "|":
            cells.append("".join(buf).strip())
            buf = []
        else:
            buf.append(ch)
    if escaped:
        buf.append("\\")
    cells.append("".join(buf).strip())
    return cells


def markdown_tables(text):
    """Each run of table lines. A blank or other line ends the table, so a later table is not more rows of the first."""
    block = []
    for line in text.splitlines():
        if line.lstrip().startswith("|"):
            block.append(line)
        elif block:
            yield block
            block = []
    if block:
        yield block


def is_rule(cells):
    return bool(cells) and set("".join(cells)) <= set("-: ")


class Register(dict):
    """The decision register: Decided by per id, the ids whose actors disagree (conflicts), and
    every id listed more than once, whatever its actor (duplicates). One object, so every
    consumer of resolve_answer() reports a conflict the same way. Recovering an actor reads
    conflicts; a reference a correction rests on (register_ref) reads duplicates."""
    conflicts = frozenset()
    duplicates = frozenset()


def load_decisions(path):
    """Map each decision id to its Decided by cell, and the ids whose actors disagree
    (parse_decisions). A file that cannot be read, or has no decision table, is exit 2."""
    try:
        with open(path, encoding="utf-8") as f:
            text = f.read()
    except OSError as e:
        print(f"stagegate.py: cannot read decisions {path}: {e}", file=sys.stderr)
        sys.exit(2)
    out = parse_decisions(text)
    if out is None:
        print(f"stagegate.py: {path} has no Decided by column", file=sys.stderr)
        sys.exit(2)
    return out, out.conflicts


def parse_decisions(text):
    """The register (Register) read from the text of a decisions file, or None when no table has
    both ID and Decided by. Shared with tools/replay.py, which resolves a retention decision by
    the same rules.

    Only a table whose header has both ID and Decided by is a decision table. A later table
    with another header is not read as more rows of it. An id with two different actors is a
    conflict and is left out of the map: the check does not pick one. The same actor twice is
    one row. An empty cell is stored as "".
    """
    out, conflicts, found, seen, duplicates = Register(), set(), False, set(), set()
    for table in markdown_tables(text):
        header = split_row(table[0])
        low = [c.lower() for c in header]
        if "id" not in low or "decided by" not in low:
            continue
        found = True
        id_col, decided = low.index("id"), low.index("decided by")
        for line in table[1:]:
            cells = split_row(line)
            if is_rule(cells):
                continue
            ident = cells[id_col].strip("`") if id_col < len(cells) else ""
            if not ident or ident.lower() == "id":
                continue
            who = cells[decided].strip() if decided < len(cells) else ""
            if ident in seen:
                duplicates.add(ident)
            seen.add(ident)
            if ident in conflicts:
                continue
            if ident in out and party(out[ident]) != party(who):
                conflicts.add(ident)
                del out[ident]
                continue
            out[ident] = who
    if not found:
        return None
    out.conflicts = conflicts
    out.duplicates = duplicates
    return out


def lint_prepared(r, where, measuring, rep):
    """G19: prepared is person or person_with_assistant; assistant names the tool and model, and is
    there only with an assistant. W05: hours are recorded and prepared is not."""
    if "prepared" not in r:
        if "assistant" in r:
            rep.error(where, "G19", "assistant without prepared: person_with_assistant")
        elif measuring:
            rep.warn(where, "W05", "no prepared: who reviewed is not recorded, and the harness target is not read")
        return
    p, a = r.get("prepared"), r.get("assistant")
    if p not in PREPARED:
        rep.error(where, "G19", f"prepared must be one of {', '.join(PREPARED)}; got {p!r}")
    elif p == "person_with_assistant" and (not is_text(a) or is_placeholder(a)):
        rep.error(where, "G19", "prepared with an assistant: assistant names the tool and model, with its version; "
                                f"got {a!r}")
    elif p == "person" and "assistant" in r:
        rep.error(where, "G19", "assistant set while prepared is person; a review with an assistant is "
                                "person_with_assistant")


def lint(doc, rep, decisions=None, conflicts=None):
    kind = doc.get("assessment", "observability") if isinstance(doc, dict) else "observability"
    if kind not in ASSESSMENTS:
        rep.error("assessment", "G13", f"must be one of {', '.join(ASSESSMENTS)}, or absent for observability; got {kind!r}")
    scope = doc.get("scope") if isinstance(doc, dict) else None
    if not isinstance(scope, dict):
        rep.error("scope", "G01", "scope must record the agreement and the access before stage 1")
    stages = stages_by_number(doc, rep)
    measuring = records_hours(doc)
    if isinstance(scope, dict):
        scope = auth_scope(doc, decisions, conflicts or ())

    for n, s in sorted(stages.items()):
        where = f"stage {n}"
        status = s.get("status")
        if status not in STATUSES:
            rep.error(where, "G04", f"status must be one of {', '.join(STATUSES)}, got {status!r}")
            continue
        if status == "confirmed":
            missing = [k for k in CONFIRMATION if not is_text(s.get(k)) and as_date(s.get(k)) is None]
            if missing:
                rep.error(where, "G05", f"confirmed without {', '.join(missing)}")
            elif as_date(s.get("confirmed_on")) is None:
                rep.error(where, "G05", f"confirmed_on is not a date (YYYY-MM-DD): {s.get('confirmed_on')!r}")
            prev = stages.get(n - 1)
            if n > 1 and prev is not None and prev.get("status") != "confirmed":
                rep.error(where, "G06", f"confirmed while stage {n - 1} is {prev.get('status')}")
            elif n > 1 and prev is not None:
                d, p = as_date(s.get("confirmed_on")), as_date(prev.get("confirmed_on"))
                if d and p and d < p:
                    rep.error(where, "G07", f"confirmed on {d}, before stage {n - 1} ({p})")
        elif any(s.get(k) for k in CONFIRMATION) or any(k in s for k in CONFIRMATION_OPTIONAL):
            rep.error(where, "G05", f"carries confirmation fields while {status}; a stage is confirmed or it is not")
        if "rework_hours" in s and not is_hours(s.get("rework_hours")):
            rep.error(where, "G15", f"rework_hours must be a number of hours, 0 or more; got {s.get('rework_hours')!r}")
        elif status == "confirmed" and measuring and "rework_hours" not in s:
            rep.warn(where, "W02", "confirmed without rework_hours: rework not measured")
        if status in ("draft", "handed_over", "returned") and n > 1:
            prev = stages.get(n - 1)
            if prev is not None and prev.get("status") != "confirmed":
                rep.warn(where, "W01", f"{status} while stage {n - 1} is {prev.get('status')}: "
                                      "work started before its gate opened")
        recheck = s.get("recheck")
        if recheck is not None and recheck not in RECHECK:
            rep.error(where, "G14", f"recheck must be done or not_done, got {recheck!r}")
        elif recheck == "not_done" and not is_text(s.get("recheck_reason")):
            rep.error(where, "G14", "recheck not_done without recheck_reason")
        if "acting_as_owner" in s:
            if status != "confirmed":
                rep.error(where, "G05", f"acting_as_owner while {status}; it is set with the confirmation, or not at all")
            elif s.get("acting_as_owner") is not True:
                rep.error(where, "G17", f"acting_as_owner must be true, got {s.get('acting_as_owner')!r}")
            else:
                rep.warn(where, "W03", "confirmed by the lead acting as owner: the mark stays with the confirmation. "
                                      "It does not by itself keep targets provisional once owner questions are answered by the client.")
        if ("harness" in s) != ("agent" in s):
            rep.error(where, "G20", "harness and agent are set together, or neither")
        if "mixed_harness" in s and (s.get("mixed_harness") is not True or "harness" not in s):
            rep.error(where, "G20", f"mixed_harness is true, beside the harness that first drafted the stage; "
                                    f"got {s.get('mixed_harness')!r}")
        for k in DRAFTED[:2]:
            v = s.get(k)
            if k not in s:
                continue
            if not is_text(v) or is_placeholder(v):
                rep.error(where, "G20", f"{k} must name what drafted the stage; got {v!r}")
            elif k == "harness" and not HARNESS.match(str(v).strip()):
                rep.error(where, "G20", f"harness must be the kit version the prompts came from "
                                        f"(e.g. 0.18.0 or 0.18.0+1a2b3c4); got {v!r}")
            elif status == "not_started":
                rep.error(where, "G20", f"{k} set while not_started; the agent sets it with draft")
        if measuring and status in ("draft", "handed_over", "returned", "confirmed") and "harness" not in s:
            rep.warn(where, "W06", "no harness: the kit version that drafted this stage is not recorded")
        reviews = s.get("reviews", [])
        if not isinstance(reviews, list):
            rep.error(where, "G08", "reviews must be a list")
            continue
        for j, r in enumerate(reviews):
            ok = isinstance(r, dict) and as_date(r.get("date")) and is_text(r.get("by")) and is_text(r.get("file"))
            if not ok:
                rep.error(f"{where} review {j + 1}", "G08", "a review needs date (YYYY-MM-DD), by and file")
            elif "review_hours" in r and not is_hours(r.get("review_hours")):
                rep.error(f"{where} review {j + 1}", "G15",
                          f"review_hours must be a number of hours, 0 or more; got {r.get('review_hours')!r}")
            elif measuring and "review_hours" not in r:
                rep.warn(f"{where} review {j + 1}", "W02", "no review_hours: review not measured")
            if ok:
                lint_prepared(r, f"{where} review {j + 1}", measuring, rep)
                if r.get("prepared") == "person" and not is_lead(r.get("by"), scope) and not lead_named(scope):
                    rep.warn(f"{where} review {j + 1}", "W07", "prepared by a person, and scope.lead names no lead: "
                                                            "the review cannot be told from the lead's, is "
                                                            "unrecorded, and the harness target is not read")

    seen_questions = set()
    conflicts = conflicts or set()
    for msg in scope_errors(doc.get("scope") if isinstance(doc, dict) else None):
        rep.error("scope", "G17", msg)
    for msg in scope_decision_errors(doc.get("scope") if isinstance(doc, dict) else None, decisions, conflicts):
        rep.error("scope", "G17", msg)
    superseded, supersede_errors = supersession(doc, decisions, conflicts)
    for qid, msg in supersede_errors:
        rep.error(f"question {qid}", "G09", msg)
    for i, q in enumerate(doc.get("questions") or [] if isinstance(doc, dict) else []):
        where = f"question {q.get('id', i + 1) if isinstance(q, dict) else i + 1}"
        if isinstance(q, dict) and is_text(q.get("id")):
            if canon(q["id"]) in seen_questions:
                rep.error(where, "G09", f"question id {canon(q['id'])} is listed twice (ids compare after the "
                                        "surrounding whitespace is stripped)")
            seen_questions.add(canon(q["id"]))
        if not isinstance(q, dict) or not is_text(q.get("id")) or not is_text(q.get("question")):
            rep.error(where, "G09", "a question needs id and question")
            continue
        blocks = q.get("blocks", [])
        if not isinstance(blocks, list) or any(not is_stage(b) for b in blocks):
            rep.error(where, "G09", f"blocks must list stage numbers, the integers 1–6, got {blocks!r}")
        if q.get("answer_ref") is not None and not is_text(q.get("answer_ref")):
            rep.error(where, "G09", "answer_ref is the decision-register id, or absent while open")
        current = canon(q["id"]) not in superseded
        ans = resolve_answer(q, scope, decisions, conflicts, historical=not current)
        for msg in ([ans["missing"]] if ans["missing"] else []) + ans["errors"]:
            rep.error(where, "G17", msg)
        if ans["actor"] and ans["kind"] and current:
            note = " (Decided by on the register; answered_by is not in the state file yet)" \
                if ans["source"] == "register" else ""
            if ans["kind"] == "frozen":
                rep.warn(where, "W03", f"answered {answer_who(ans)} ({ans['value']!r}): frozen by the supersession "
                                      "(G12), so not refused as free text, and provisional, not the client's answer, "
                                      "until the question that replaces it is answered and the chain settles "
                                      "(--decisions)")
            else:
                rep.warn(where, "W03", f"answered {answer_who(ans)}{note}, acting as owner: not the client's answer; "
                                      "the report states that targets and verdicts are not yet the client's")
        if ans["hint"] and current:
            field = "Decided by on the register" if ans["source"] == "register" else "answered_by"
            rep.warn(where, "W08", f"ambiguous authority: {field} is free text ({ans['value']!r}) whose wording "
                                  "is parsed, not understood. Record answered_by: {name, role: owner|lead|delegate}, "
                                  "and on_behalf_of when someone answered for the owner.")
        for b in blocks if isinstance(blocks, list) else []:
            if is_stage(b) and b in stages and stages[b].get("status") == "confirmed" and not is_text(q.get("answer_ref")) \
                    and current:
                rep.error(where, "G10", f"still open, but stage {b}, which it blocks, is confirmed")
    lint_acceptance(doc, stages, rep, decisions)
    return stages


def answers(doc, decisions):
    """(question id, resolve_answer result) for each question with an id, open or answered; the
    answer of a settled superseded question is read as history (resolve_answer, historical)."""
    scope = auth_scope(doc, decisions)
    done = supersession(doc, decisions)[0]
    out = []
    for q in doc.get("questions") or [] if isinstance(doc, dict) else []:
        if isinstance(q, dict) and is_text(q.get("id")):
            out.append((q["id"], resolve_answer(q, scope, decisions, historical=canon(q["id"]) in done)))
    return out


def canon(v):
    """An identifier (a question id, a decision ref) as compared everywhere: exact, after the
    surrounding whitespace is stripped. Case and inner spacing count: "q-03" is not "Q-03"."""
    return v.strip() if isinstance(v, str) else v


def register_lookup(ref, decisions, conflicts=()):
    """How ref stands in the register: "one" decision, "duplicate" (listed more than once,
    whatever the Decided by values) or "absent". The rule register_ref reports; tools/replay.py
    reads it for a retention record's decision_ref."""
    ref = canon(ref)
    if ref in set(conflicts or ()) | set(getattr(decisions, "conflicts", ())) | set(getattr(decisions, "duplicates", ())):
        return "duplicate"
    if not isinstance(decisions, dict) or ref not in decisions:
        return "absent"
    return "one"


def register_ref(ref, decisions, conflicts=()):
    """None when ref is exactly one decision of the register (--decisions), else why not: absent,
    or listed more than once, whatever the Decided by values (register_lookup). Read for a
    supersession (superseded_ref) and a lead correction (decision_ref). The id resolves; whether
    the decision says what the record claims is the reviewer's check."""
    state = register_lookup(ref, decisions, conflicts)
    if state == "duplicate":
        return f"{canon(ref)} is in the decision register more than once: a reference names one decision"
    if state == "absent":
        return f"{canon(ref)} is not in the decision register"
    return None


def scope_decision_errors(scope, decisions, conflicts=()):
    """G17 for the lead corrections' references, with the register: each decision_ref is exactly
    one decision (register_ref). Read by every consumer that relies on the corrected names (lint,
    check, acceptance, summary); without the register there is nothing to report, and
    auth_scope does not apply the corrections."""
    if decisions is None:
        return []
    out = []
    for i, c in enumerate(corrections(scope)):
        ref = c.get("decision_ref")
        why = register_ref(ref, decisions, conflicts) if is_text(ref) and not is_placeholder(ref) else None
        if why:
            out.append(f"lead_corrections[{i}].decision_ref: {why}. A correction of the lead's names is backed "
                       "by one recorded decision")
    return out


def auth_scope(doc, decisions=None, conflicts=()):
    """The scope as authorization reads it (who is the lead, for W03, G17, G18, G21). A lead
    correction counts only when its decision_ref is verified in the register: without the
    register, or with a reference that is absent or listed twice, its name is read as the lead's
    again (fail closed). The scope as written is what G17 validates (scope_errors)."""
    scope = doc.get("scope") if isinstance(doc, dict) and isinstance(doc.get("scope"), dict) else {}
    cs = corrections(scope)
    if not cs:
        return scope
    keep, back = [], []
    for c in cs:
        ref = c.get("decision_ref")
        verified = decisions is not None and is_text(ref) and not is_placeholder(ref) \
            and register_ref(ref, decisions, conflicts) is None
        (keep if verified else back).append(c)
    if not back:
        return scope
    out = dict(scope)
    out["lead_corrections"] = keep
    prior = scope.get("former_leads")
    prior = list(prior) if isinstance(prior, list) else []  # a malformed list is G17's to report
    out["former_leads"] = prior + [c["name"] for c in back if is_text(c.get("name"))]
    return out


def duplicate_ids(doc):
    """The question ids listed more than once, compared as canon() compares them (" Q-02 " is
    "Q-02"). Reported as G09 by lint and by the acceptance and summary checks; while there is one,
    the supersession graph settles nothing."""
    seen, dup = set(), []
    for q in doc.get("questions") or [] if isinstance(doc, dict) else []:
        if isinstance(q, dict) and is_text(q.get("id")):
            k = canon(q["id"])
            if k in seen and k not in dup:
                dup.append(k)
            seen.add(k)
    return dup


class Settled(set):
    """The settled superseded questions, with ends: question id -> the answered question its chain
    ends at, and final: those whose terminal answer is the owner's own (kind None)."""
    ends = {}
    final = frozenset()


def supersession(doc, decisions=None, conflicts=()):
    """(settled, errors): the ids of superseded questions that are history, and G09 messages as
    (question id, message). The graph is resolved once, here, for every consumer.

    superseded_by names another question of the file, superseded_ref the decision of the
    replacement; both or neither. With decisions (--decisions), superseded_ref is exactly one
    decision of the register (register_ref). A question is settled when its whole chain is sound
    (every mark in it valid, no missing target, no cycle), ends at a question with no mark, that
    question is answered, and the register was given: without --decisions nothing is settled, and
    the superseded question stays current. A settled question blocks no stage, and its answer is
    not current (W03, G18, G21). An unsettled one blocks what it lists, so a chain blocks the
    earliest stage any open question in it names until its last question is answered.

    The last question settles the chain only through its own answer: answer_ref is exactly one
    decision of the register (register_ref) and the answer has an actor that passes G17. If its
    actor is provisional (the lead, a delegate, on_behalf_of), the chain is settled for stage
    gating, as any answer is (W03), but the superseded answer is not final: G18 and G21 still
    count it (Settled.final)."""
    if duplicate_ids(doc):
        return Settled(), []
    qs = {canon(k): q for k, q in questions_by_id(doc).items()}
    marks, broken, errors = {}, set(), []
    for qid, q in qs.items():
        if not any(k in q for k in SUPERSEDE):
            continue
        to, ref = q.get("superseded_by"), q.get("superseded_ref")
        bad = len(errors)
        if not is_text(to) or is_placeholder(to):
            errors.append((qid, f"superseded_by names the question that replaces this one, by its id; got {to!r}"))
        elif canon(to) == qid:
            errors.append((qid, "superseded_by names this question itself"))
        elif canon(to) not in qs:
            errors.append((qid, f"superseded_by names {canon(to)}, which is not a question in this file: the "
                                "question that replaces it is listed, with its own id"))
        if not is_text(ref) or is_placeholder(ref):
            errors.append((qid, "superseded_ref is the decision-register id of the replacement, required with "
                                f"superseded_by; got {ref!r}"))
        elif decisions is not None and register_ref(ref, decisions, conflicts):
            errors.append((qid, f"superseded_ref: {register_ref(ref, decisions, conflicts)}. A supersession is "
                                "backed by one recorded decision"))
        if len(errors) == bad:
            marks[qid] = canon(to)
        else:
            broken.add(qid)
    settled, ends, final = Settled(), {}, set()
    scope = auth_scope(doc, decisions, conflicts) if decisions is not None else {}
    for qid in sorted(marks):
        path, cur = [qid], marks[qid]
        while cur in marks and cur not in path:
            path.append(cur)
            cur = marks[cur]
        if cur in path:
            loop = path[path.index(cur):]
            errors.append((qid, "superseded_by makes a cycle (" + " → ".join(path + [cur]) + ")"
                                + ("" if qid in loop else f": its chain enters the cycle at {cur}")
                                + "; the last question of a chain is the current one"))
        elif cur in broken:
            errors.append((qid, f"its chain of superseded_by reaches {cur}, whose mark breaks G09: it "
                                "supersedes nothing until the chain is sound"))
        elif decisions is not None and is_text(qs[cur].get("answer_ref")):
            last = qs[cur]
            ref = last.get("answer_ref")
            why = "its answer_ref is a placeholder" if is_placeholder(ref) else register_ref(ref, decisions, conflicts)
            a = resolve_answer(last, scope, decisions, conflicts)
            if not why and (a["missing"] or a["errors"] or not a["actor"]):
                why = "its answer has no actor that passes G17"
            if why:
                errors.append((qid, f"its chain ends at {cur}, and {why}: the supersession settles nothing "
                                    "until the answer that replaces it is recorded"))
            else:
                settled.add(qid)
                ends[qid] = cur
                if not a["kind"]:
                    final.add(qid)
    settled.ends, settled.final = ends, frozenset(final)
    return settled, errors


def scope_errors(scope):
    """G17 for the scope fields that say who the lead is (parties.validate_scope); every consumer
    checks them, since a malformed one would silently change who is the lead."""
    return validate_scope(scope)


def unknown_reason(doc, decisions, qid):
    """The resolver's reason a question has no actor, as lint reports it (one register object)."""
    for i, a in answers(doc, decisions):
        if i == qid:
            return a["missing"] or "; ".join(a["errors"]) or "no actor"
    return "no actor"


def unknown_actors(doc, decisions):
    """Answered questions with no actor that can be read: they cannot be told from provisional ones."""
    gone = supersession(doc, decisions)[0]
    return [qid for qid, a in answers(doc, decisions) if a["answered"] and not a["actor"] and canon(qid) not in gone]


def invalid_answers(doc, decisions):
    """(question id, G17 message) for each answer that contradicts itself or is malformed."""
    return [(qid, m) for qid, a in answers(doc, decisions) for m in a["errors"]]


def outstanding_provisional(doc, decisions):
    """Questions whose current answer is still provisional: given by the lead, or on an owner's
    behalf (wording, role lead or delegate, or on_behalf_of).

    A superseded answer points at a new decision ref and a client actor, so it is not listed; nor
    is the answer of a settled superseded question (supersession): its chain is sound, its last
    question answered, and every superseded_ref resolved in the register. acting_as_owner on a
    stage is history and is not an outstanding answer.
    """
    gone = supersession(doc, decisions)[0].final
    return [qid for qid, a in answers(doc, decisions) if a["actor"] and a["kind"] and canon(qid) not in gone]


ACCEPTANCE_PHRASE = {
    None: "not yet technically complete",
    "technically_complete": "technically complete",
    "validated": "validated by the client's owners",
    "ready_for_delivery": "ready for delivery",
    "accepted": "accepted",
}
SUMMARY_LABELS = ("Stages accepted", "Document status", "Targets and verdicts", "Acceptance")
TARGETS = ("the client's", "not yet the client's")
RANGE = r"(none|1(?:\s*[–-]\s*[1-6])?)"
STAGES_ONE = re.compile(rf"^{RANGE}$", re.I)
STAGES_TWO = re.compile(rf"^observability\s+{RANGE}\s*[,;]\s*sre\s+{RANGE}$", re.I)
PENDING = re.compile(r"<!--\s*pending\s*:(.*?)-->", re.S)
PENDING_BODY = re.compile(r"^(?:(observability|sre)\s+)?stages?\s+([1-6])(?:\s*[–-]\s*([1-6]))?$", re.I)
COMMENT = re.compile(r"<!--.*?(?:-->|\Z)", re.S)
# A fenced block: up to three spaces, three or more backticks or tildes; it closes on a line of
# the same character, at least as many, or runs to the end of the file.
FENCE = re.compile(r"(?ms)^[ \t]{0,3}((`|~)\2{2,})[^\n]*\n.*?(?:^[ \t]{0,3}\1\2*[ \t]*$|\Z)")
SECTION = re.compile(r"(?m)^ {0,3}##[ \t]")
CODE_SPAN = re.compile(r"(`+)[^`].*?\1", re.S)
DOC_ACCEPTED = re.compile(r"^accepted by (.+) on (\d{4}-\d{2}-\d{2}) \(([^()]+)\)$", re.I)
# Brackets that are not a placeholder: a link, image or reference ([x](..), [x][y], [x]:), a
# checkbox ([ ], [x]), a footnote ([^1]), a number, or record ids ([E-101], [J1.1], [D-12, D-14]).
BRACKET = re.compile(r"\[([^\[\]]*)\](?![(\[:])")
REFDEF = re.compile(r"(?m)^[ \t]{0,3}\[([^\]]+)\]:")
ID = r"[A-Za-z][A-Za-z0-9]*[-.]?\d[\w.\-]*"
ID_LIST = re.compile(rf"^{ID}(?:\s*[,;]\s*{ID})*$")


def blank(text, pattern):
    """The text with every match of pattern replaced by spaces, its newlines kept: positions and
    line numbers stay those of the file."""
    return pattern.sub(lambda m: re.sub(r"[^\n]", " ", m.group(0)), text)


def line_of(text, pos):
    return text.count("\n", 0, pos) + 1


def confirmed_through(doc):
    """The last stage confirmed in order: 0 when stage 1 is not confirmed."""
    stages = {s.get("number"): s for s in doc.get("stages") or [] if isinstance(s, dict)}
    done = 0
    while done + 1 in stages and stages[done + 1].get("status") == "confirmed":
        done += 1
    return done


def range_end(v):
    """'none' is 0, '1' is 1, '1–N' is N."""
    v = v.strip().lower()
    if v == "none":
        return 0
    nums = [int(x) for x in re.findall(r"\d", v)]
    return nums[-1]


def state_shape(states, rep, where, rule="G21", decisions=None):
    """What G21 reads must be there and unambiguous: a mapping, a known assessment type, the six
    stages once each, acceptance absent or a mapping with a state, questions a list of mappings
    with an id. Other findings of the state file are lint's, not this check's."""
    ok = True
    for path, doc in states:
        name = os.path.basename(os.path.dirname(path)) + "/" + os.path.basename(path)
        def bad(msg):
            nonlocal ok
            ok = False
            rep.error(where, rule, f"{name}: {msg}; " + ("the summary cannot be read against it" if rule == "G21"
                                                          else "the acceptance cannot be read from it"))
        if not isinstance(doc, dict) or not doc:
            bad("not an engagement state")
            continue
        if doc.get("assessment", "observability") not in ("observability", "sre"):
            bad(f"assessment is observability or sre, not {doc.get('assessment')!r}")
        if "scope" in doc and not isinstance(doc["scope"], dict):
            bad("scope is not a mapping")
        shape = Report(name)
        for n, st in stages_by_number(doc, shape).items():
            if st.get("status") not in STATUSES:
                bad(f"stage {n} status is one of {', '.join(STATUSES)}, not {st.get('status')!r}")
        for e in shape.errors:
            bad(e.split(": ", 1)[1])
        acc = doc.get("acceptance", None)
        if acc is not None and not (isinstance(acc, dict) and "state" in acc
                                    and (acc["state"] is None or is_text(acc["state"]))):
            bad("acceptance is a mapping with a state, the state a word")
        elif isinstance(acc, dict):
            if acc.get("by") is not None and not (is_text(acc["by"]) or isinstance(acc["by"], dict)):
                bad(f"acceptance.by is {{name, role}} (or text from an older record), not {acc['by']!r}")
            else:
                who = resolve_by(acc, auth_scope(doc, decisions))
                # the summary check reads who set the state as G18 does; the acceptance check
                # gets the same findings from lint_acceptance
                for msg in who["errors"] + (authority_errors(acc.get("state"), acc, who) if rule == "G21" else []):
                    bad(f"acceptance: G18 {msg}")
        qs = doc.get("questions", [])
        if qs is not None and not (isinstance(qs, list) and all(isinstance(q, dict) and is_text(q.get("id")) for q in qs)):
            bad("questions is a list, each with an id")
        elif isinstance(qs, list):
            for q in qs:
                for k in ("answer_ref", "answered_by", "on_behalf_of") + SUPERSEDE:
                    if k in q and q[k] is not None and not is_text(q[k]) \
                            and not (k == "answered_by" and isinstance(q[k], dict)):
                        bad(f"question {q['id']}: {k} is text" + (" or {name, role}" if k == "answered_by" else "")
                            + f", not {q[k]!r}")
            # the same actor routine as lint: an answer that contradicts itself (G17) is not read
            for qid, msg in invalid_answers(doc, decisions):
                bad(f"question {qid}: G17 {msg}")
            # and the same supersession graph: a broken chain is not read either
            for qid, msg in supersession(doc, decisions)[1]:
                bad(f"question {qid}: G09 {msg}")
        for msg in scope_errors(doc.get("scope")):
            bad(f"scope: G17 {msg}")
        for msg in scope_decision_errors(doc.get("scope"), decisions):
            bad(f"scope: G17 {msg}")
        for qid in duplicate_ids(doc):
            bad(f"question {qid}: G09 question id {qid} is listed twice (ids compare after the surrounding "
                "whitespace is stripped)")
    return ok


def correction_records(scope):
    """The lead corrections as comparable records: (normalized name, decision_ref exact after
    stripping, date as YYYY-MM-DD), order-insensitive."""
    return {(normalize(c.get("name")), canon(c.get("decision_ref")), str(c.get("date")).strip())
            for c in corrections(scope)}


def lead_agreement(obs, sre):
    """Messages when the two state files of a combined engagement disagree on who the lead is.
    The lead corrections are engagement-wide: both files carry the same records (name, decision
    ref and date), in any order. The lead's names (scope.lead and scope.former_leads) agree too,
    when both files name a lead, or as soon as either file records a correction: a file that
    names no lead is then not left out. Read where both files are read together: the summary
    (G21) and the acceptance check (G18). lint reads one file and cannot see the other."""
    a, b = scope_of(obs), scope_of(sre)
    out = []
    corrected = bool(corrections(a) or corrections(b))
    for label, get in (("the lead's names (scope.lead, scope.former_leads)", lambda x: set(lead_names(x))),
                       ("the lead corrections (scope.lead_corrections: name, decision_ref, date)", correction_records)):
        x, y = get(a), get(b)
        if label.startswith("the lead's") and not (x and y) and not corrected:
            continue  # a file that names no lead does not contradict the other (W07 is its own finding)
        if x != y:
            out.append(f"the observability and SRE state files disagree on {label}: "
                       f"observability {sorted(x)}, SRE {sorted(y)}. They are engagement-wide: apply a "
                       "correction or a lead change to both files in one change")
    return out


def check_summary(path, states, rep, decisions=None):
    """G21: the summary says what the engagement state says.

    states is a list of (path, doc): one state file, or both in a combined engagement. The four
    header lines are read in the visible text only (not in a comment or a code block), each once:
    Stages accepted ("none", "1" or "1–N"; in a combined engagement "observability 1–N, SRE
    1–M"), the last stage confirmed in order; Document status, "draft" until acceptance.state is
    accepted, then "accepted by NAME[, TITLE] on DATE (REF)" with by.name (free text in by is refused,
    G18, before this is read), the date and the ref; the title is optional and not checked against by.role;
    Targets and verdicts, "not yet the client's" while any owner answer in either file is still
    provisional (the lead's, or given on an owner's behalf), else "the client's", which a question with no recorded actor leaves
    unconfirmed; Acceptance, the phrase for acceptance.state, read from the observability file.
    In the body a section not yet written is marked "<!-- pending: stage N -->" (or stages N–M,
    with "observability" or "SRE" first in a combined engagement); the mark is an error once
    that stage is confirmed. From ready_for_delivery on, no comment and no placeholder is left.
    Prose is not read.
    """
    where = "summary"
    try:
        with open(path, encoding="utf-8") as f:
            text = f.read()
    except OSError as e:
        rep.error(where, "G21", f"cannot read the summary: {e}")
        return
    if not state_shape(states, rep, where, decisions=decisions):
        return
    docs = [d for _, d in states]
    obs = [d for d in docs if d.get("assessment", "observability") != "sre"]
    sre = [d for d in docs if d.get("assessment") == "sre"]
    combined = any((d.get("scope") or {}).get("combined") is True for d in docs)
    if len(obs) > 1 or len(sre) > 1:
        rep.error(where, "G21", "give one state file per assessment type")
        return
    if combined and not (obs and sre):
        rep.error(where, "G21", "a combined engagement's summary is read against both state files: "
                                "engagement-state.yml and sre/engagement-state.yml")
        return
    if obs and sre and not all((d.get("scope") or {}).get("combined") is True for d in docs):
        rep.error(where, "G21", "an observability and an SRE state file together are a combined engagement: "
                                "both carry scope.combined: true")
        return
    combined = bool(obs and sre)
    if combined:
        for msg in lead_agreement(obs[0], sre[0]):
            rep.error(where, "G21", msg)
    authority = obs[0] if obs else sre[0]
    code = blank(blank(text, FENCE), CODE_SPAN)     # the text with code blocks and spans blanked
    visible = blank(code, COMMENT)                  # and comments
    first = SECTION.search(visible)
    header = visible[:first.start()] if first else visible

    values = {}
    for k in SUMMARY_LABELS:
        found = re.findall(rf"(?m)(?:^ {{0,3}}|(?<=\S) · ){re.escape(k)}:[ \t]*([^·\n]*)", header)
        if not found:
            rep.error(where, "G21", f"the header has no '{k}:' line (templates/report.md)")
            continue
        if len(found) > 1:
            rep.error(where, "G21", f"the header has '{k}:' {len(found)} times; it has one")
            continue
        v = " ".join(found[0].split()).replace("’", "'")
        if not v or "[" in v or "|" in v:
            rep.error(where, "G21", f"'{k}: {v}' is not a value; write the one value that holds")
            continue
        values[k] = v

    v = values.get("Stages accepted")
    if v is not None:
        if combined:
            m = STAGES_TWO.match(v)
            if not m:
                rep.error(where, "G21", f"Stages accepted reads '{v}'; a combined engagement writes "
                                        "'observability 1–N, SRE 1–M' (or none)")
            else:
                for label, said, doc in (("observability", m.group(1), obs[0]), ("SRE", m.group(2), sre[0])):
                    done = confirmed_through(doc)
                    if range_end(said) != done:
                        rep.error(where, "G21", f"Stages accepted reads {label} '{said}', and the {label} state "
                                                f"file has " + (f"stages 1–{done} confirmed" if done else "no stage confirmed"))
        elif not STAGES_ONE.match(v):
            rep.error(where, "G21", f"Stages accepted reads '{v}'; it reads none, 1 or 1–N")
        else:
            done = confirmed_through(authority)
            if range_end(v) != done:
                rep.error(where, "G21", f"Stages accepted reads '{v}', and the state file has "
                                        + (f"stages 1–{done} confirmed" if done else "no stage confirmed"))

    acc = authority.get("acceptance") if isinstance(authority.get("acceptance"), dict) else {}
    state = acc.get("state")
    known_state = state in ACCEPTANCE_PHRASE
    if not known_state:
        rep.error(where, "G21", f"acceptance.state {state!r} is not a state (G18); the summary cannot be read against it")

    v = values.get("Document status")
    if v is not None and known_state:
        if state != "accepted":
            if v.lower() != "draft":
                rep.error(where, "G21", f"Document status reads '{v}'; it reads 'draft' until acceptance.state is "
                                        f"accepted (it is {state or 'unset'})")
        else:
            m = DOC_ACCEPTED.match(v)
            if not m:
                rep.error(where, "G21", f"Document status reads '{v}'; at accepted it reads "
                                        "'accepted by NAME[, TITLE] on YYYY-MM-DD (REF)'")
            else:
                who, on, ref = m.group(1), m.group(2), m.group(3).strip()
                diff = []
                name = by_name(acc.get("by"))
                by = party(name) if is_text(name) else ""
                if isinstance(acc.get("by"), dict):
                    # the structured name is the actor's name position: the first parts, as parties splits them
                    named = parts_of(name) if is_text(name) else []
                    if not named or parts_of(who)[:len(named)] != named:
                        diff.append(f"by.name {name!r}")
                elif not by or (by != party(who) and by not in [party(x) for x in who.split(",")]):
                    diff.append(f"by {name!r}")
                if on != str(acc.get("on")):
                    diff.append(f"on {acc.get('on')}")
                if ref != str(acc.get("decision_ref")):
                    diff.append(f"decision_ref {acc.get('decision_ref')}")
                if diff:
                    rep.error(where, "G21", f"Document status reads '{v}'; acceptance has {', '.join(diff)}")

    v = values.get("Targets and verdicts")
    if v is not None:
        lead, unknown, why = [], [], ""
        for doc in docs:
            tag = f"{doc.get('assessment', 'observability')} " if combined else ""
            lead += [tag + q for q in outstanding_provisional(doc, decisions)]
            ids = unknown_actors(doc, decisions)
            unknown += [tag + q for q in ids]
            why = why or (f" {tag}{ids[0]}: {unknown_reason(doc, decisions, ids[0])}" if ids else "")
        if v.lower() not in TARGETS:
            rep.error(where, "G21", f"Targets and verdicts reads '{v}'; it reads one of: {', '.join(TARGETS)}")
        elif lead and v.lower() != TARGETS[1]:
            rep.error(where, "G21", f"Targets and verdicts reads '{v}'; it reads '{TARGETS[1]}' "
                                    f"({', '.join(lead)} still provisional: the lead's, or given on an owner's behalf, "
                                    "or free text frozen on a superseded question)")
        elif not lead and unknown and v.lower() == TARGETS[0]:
            rep.error(where, "G21", f"Targets and verdicts reads '{v}', and {', '.join(unknown)} has no recorded "
                                    "actor: record answered_by, or give the decision register (--decisions)." + why)
        elif not lead and not unknown and v.lower() != TARGETS[0]:
            rep.error(where, "G21", f"Targets and verdicts reads '{v}'; it reads '{TARGETS[0]}' "
                                    "(no owner answer is still provisional)")

    v = values.get("Acceptance")
    if v is not None and known_state and v.lower() != ACCEPTANCE_PHRASE[state]:
        rep.error(where, "G21", f"Acceptance reads '{v}'; acceptance.state says '{ACCEPTANCE_PHRASE[state]}'")

    for m in PENDING.finditer(code):
        at = f"line {line_of(text, m.start())}"
        p = PENDING_BODY.match(" ".join(m.group(1).split()))
        if not p:
            rep.error(where, "G21", f"{at}: a pending mark reads 'pending: stage N' or 'pending: stages N–M'")
            continue
        kind, first, last = (p.group(1) or "").lower(), int(p.group(2)), int(p.group(3) or p.group(2))
        if last < first:
            rep.error(where, "G21", f"{at}: a pending range runs upwards, {last}–{first}")
            continue
        if combined and not kind:
            rep.error(where, "G21", f"{at}: in a combined engagement a pending mark names observability or SRE")
            continue
        doc = (sre[0] if kind == "sre" else obs[0]) if combined else authority
        if kind and not combined and kind != authority.get("assessment", "observability"):
            rep.error(where, "G21", f"{at}: the pending mark names {kind}, and the engagement is "
                                    f"{authority.get('assessment', 'observability')}")
            continue
        if first <= confirmed_through(doc):
            rep.error(where, "G21", f"{at}: a section is pending on {kind + ' ' if kind else ''}stage {first}, "
                                    "which is confirmed; write it from the stage")

    if state in ("ready_for_delivery", "accepted"):
        for m in COMMENT.finditer(code):
            rep.error(where, "G21", f"line {line_of(text, m.start())}: a comment or pending mark is left at "
                                    f"{state}; the delivered summary has none")
        refs = {r.strip().lower() for r in REFDEF.findall(visible)}
        for m in BRACKET.finditer(visible):
            inner = " ".join(m.group(1).split())
            if inner.lower() in ("", "x") or inner.startswith("^") or inner.isdigit() \
                    or ID_LIST.match(inner) or inner.lower() in refs:
                continue
            rep.error(where, "G21", f"line {line_of(text, m.start())}: '[{inner[:60]}]' is a placeholder left at {state}")


def check_acceptance(states, rep, decisions=None):
    """G18 for a package: the acceptance record holds, read from the commit's state files.

    The record is the observability file's, or the SRE file's when the SRE assessment is alone. It
    passes G18 as lint reads it. In a combined engagement both files are given, each has its six
    stages confirmed, and from validated on neither has an answer that is still provisional: the
    record's dates that say the other type was checked are not taken in place of that file, and
    the SRE file carries no acceptance of its own. From validated on, every recorded answer in
    either file has a known actor (answered_by, or Decided by in the register): an answer whose
    actor is unknown cannot be told from a provisional one.
    Returns the state ("unset" when there is none), or None when the record does not hold.
    """
    where = "acceptance"
    if not state_shape(states, rep, where, "G18", decisions):
        return None
    docs = [d for _, d in states]
    obs = [d for d in docs if d.get("assessment", "observability") != "sre"]
    sre = [d for d in docs if d.get("assessment") == "sre"]
    combined = any((d.get("scope") or {}).get("combined") is True for d in docs)
    if len(obs) > 1 or len(sre) > 1:
        rep.error(where, "G18", "give one state file per assessment type")
        return None
    if (combined or (obs and sre)) and not (obs and sre and all((d.get("scope") or {}).get("combined") is True
                                                               for d in docs)):
        rep.error(where, "G18", "a combined engagement gives both state files, each with scope.combined: true")
        return None
    if obs and sre:
        for msg in lead_agreement(obs[0], sre[0]):
            rep.error(where, "G18", msg)
    authority = obs[0] if obs else sre[0]
    inner = Report("state")
    lint_acceptance(authority, stages_by_number(authority, Report("state")), inner, decisions)
    for e in inner.errors:
        rep.error(where, "G18", e.split(" G18 ", 1)[-1])
    acc = authority.get("acceptance") if isinstance(authority.get("acceptance"), dict) else {}
    state = acc.get("state")
    if obs and sre and sre[0].get("acceptance") is not None:
        rep.error(where, "G18", "the SRE file of a combined engagement carries an acceptance record; "
                                "acceptance is recorded on the observability file only")
    if state in ACCEPTANCE_CLIENT:
        for doc in docs:
            kind = f"{doc.get('assessment', 'observability')} " if obs and sre else ""
            unknown = unknown_actors(doc, decisions)
            if unknown:
                rep.error(where, "G18", f"{state}, and {kind}{', '.join(unknown)} has no recorded actor: "
                                        "record answered_by, or give the decision register. "
                                        f"{unknown[0]}: {unknown_reason(doc, decisions, unknown[0])}")
    if obs and sre:
        for doc in docs:
            kind = doc.get("assessment", "observability")
            done = confirmed_through(doc)
            if state in ACCEPTANCE and done < 6:
                rep.error(where, "G18", f"{state}, and the {kind} file has " +
                          (f"stages 1–{done} confirmed" if done else "no stage confirmed") + ", not six")
            pending = outstanding_provisional(doc, decisions)
            if state in ACCEPTANCE_CLIENT and pending:
                rep.error(where, "G18", f"{state}, and {kind} {pending[0]} is still provisional")
    return None if rep.errors else (state or "unset")


def lint_acceptance(doc, stages, rep, decisions=None):
    """The report's acceptance is its own state. Six confirmed stages do not set it, and
    access granted does not either. Absent is allowed until the stages are all confirmed,
    and then it is a warning (W04), not a closed gate.

    For a combined engagement the observability file is authoritative. The person lints the
    SRE file and records that date; this check does not open the other file.
    """
    if not isinstance(doc, dict):
        return
    kind = doc.get("assessment", "observability")
    scope = auth_scope(doc, decisions)
    combined = scope.get("combined") is True
    if kind == "sre" and combined:
        if doc.get("acceptance"):
            rep.error("acceptance", "G18",
                      "a combined assessment records acceptance on the observability state file. "
                      "Lint this SRE file, and when all six stages are confirmed record that date as "
                      "acceptance.other_type_checked on the observability file. This file does not carry the state.")
        elif all(n in stages and stages[n].get("status") == "confirmed" for n in STAGES):
            rep.warn("acceptance", "W04",
                     "six stages are confirmed. Record acceptance on the observability state file, not on this one.")
        return
    if "acceptance" not in doc or doc.get("acceptance") is None:
        if all(n in stages and stages[n].get("status") == "confirmed" for n in STAGES):
            rep.warn("acceptance", "W04",
                     "six stages are confirmed and acceptance is unset: confirming the stages does not "
                     "accept the report, and access granted does not either; set acceptance.state")
        return
    acc = doc.get("acceptance")
    if not isinstance(acc, dict):
        rep.error("acceptance", "G18", "acceptance must record the report's state, after the six stages")
        return
    state = acc.get("state")
    if state not in ACCEPTANCE:
        rep.error("acceptance", "G18",
                  f"state must be one of {', '.join(ACCEPTANCE)}, got {state!r}; "
                  "access granted and a confirmed stage are not this state. "
                  "\"not yet technically complete\" is what the report says when this field is absent, not a state.")
        return
    for key in ("by", "decision_ref"):
        if state not in ACCEPTANCE_CLIENT and is_placeholder(acc.get(key)):
            rep.error("acceptance", "G18", f"{key} is still a template placeholder. Record the value. "
                                          "A decision ref is not checked against a numeric pattern.")
    who = resolve_by(acc, scope)
    for msg in who["errors"]:
        rep.error("acceptance", "G18", msg)
    confirmed6 = as_date((stages.get(6) or {}).get("confirmed_on"))
    if not all(n in stages and stages[n].get("status") == "confirmed" for n in STAGES):
        missing = next(n for n in STAGES if stages.get(n, {}).get("status") != "confirmed")
        got = stages.get(missing, {}).get("status", "missing")
        rep.error("acceptance", "G18",
                  f"{state} while stage {missing} is {got}; six confirmed stages are required, "
                  "and confirming them does not set this state")
    on = None
    if state in ACCEPTANCE_CLIENT:
        missing_fields = []
        for key in ("by", "decision_ref"):
            if is_placeholder(acc.get(key)):
                rep.error("acceptance", "G18", f"{key} is still a template placeholder. Record the value. "
                                              "A decision ref is not checked against a numeric pattern.")
            elif not (has_by(acc.get(key)) if key == "by" else is_text(acc.get(key))):
                missing_fields.append(key)
        if "on" not in acc or acc.get("on") is None:
            missing_fields.insert(0, "on")
        elif as_date(acc.get("on")) is None:
            rep.error("acceptance", "G18", f"on is not a date (YYYY-MM-DD): {acc.get('on')!r}")
        else:
            on = as_date(acc.get("on"))
        if missing_fields:
            rep.error("acceptance", "G18",
                      f"{state} without {', '.join(missing_fields)}: the date, who set it, and the decision-register id")
        pending = outstanding_provisional(doc, decisions)
        if pending:
            rep.error("acceptance", "G18",
                      f"outstanding provisional answer {pending[0]} is still the lead's, or given on an owner's behalf, "
                      "or free text frozen on a superseded question that has not settled. "
                      + ("It is frozen (G12) and is not changed: answer the question that replaces it, with the "
                         "owner's own decision, and lint with --decisions so the chain settles"
                         if dict(answers(doc, decisions)).get(pending[0], {}).get("kind") == "frozen" else
                         "Supersede it with a new decision ref")
                      + f" before {state}. technically_complete may stand while it does. "
                      "A past acting_as_owner mark does not block this state.")
        for msg in authority_errors(state, acc, who, require=False):
            rep.error("acceptance", "G18", msg)
    elif "on" in acc and acc.get("on") is not None:
        if as_date(acc.get("on")) is None:
            rep.error("acceptance", "G18", f"on is not a date (YYYY-MM-DD): {acc.get('on')!r}")
        else:
            on = as_date(acc.get("on"))
    if on and confirmed6 and on < confirmed6:
        rep.error("acceptance", "G18", f"on {on} is before stage 6 was confirmed ({confirmed6})")
    if combined:
        checked = acc.get("other_type_checked")
        checked_on = as_date(checked)
        if checked_on is None:
            rep.error("acceptance", "G18",
                      "combined assessment: other_type_checked is the date the other type's state file was linted "
                      "with all six stages confirmed. The check does not open that file.")
        elif confirmed6 and checked_on < confirmed6:
            rep.error("acceptance", "G18",
                      f"other_type_checked {checked_on} is before stage 6 was confirmed ({confirmed6})")
        elif on and checked_on > on:
            rep.error("acceptance", "G18",
                      f"other_type_checked {checked_on} is after acceptance.on ({on})")
        if state in ("validated", "ready_for_delivery", "accepted"):
            provisional_on = as_date(acc.get("other_type_provisional_checked"))
            if provisional_on is None:
                rep.error("acceptance", "G18",
                          "combined assessment: other_type_provisional_checked is the date outstanding provisional "
                          "answers were reconciled on both types. It is not other_type_checked. "
                          "The check does not open the other file.")
            elif on and provisional_on > on:
                rep.error("acceptance", "G18",
                          f"other_type_provisional_checked {provisional_on} is after acceptance.on ({on})")


def confirmation_gaps(s):
    """The confirmation fields a stage marked confirmed leaves empty: none when its confirmation
    is whole. The gate's test of a confirmed stage; replay.py reads stages at commits with it."""
    return [k for k in CONFIRMATION if not is_text(s.get(k)) and as_date(s.get(k)) is None]


def gate(doc, n, rep, decisions=None, conflicts=None):
    """Reasons stage n may not start; empty when it may."""
    stages = lint(doc, rep, decisions, conflicts)
    blocked = []
    if n == 1:
        scope = doc.get("scope") or {}
        if not is_text(scope.get("decision_ref")):
            blocked.append("scope not agreed: scope.decision_ref is empty")
        if as_date(scope.get("access_granted_on")) is None:
            blocked.append("read-only access not recorded: scope.access_granted_on is empty")
    else:
        prev = stages.get(n - 1, {})
        if prev.get("status") != "confirmed":
            blocked.append(f"stage {n - 1} ({STAGES[n - 1]}) is {prev.get('status', 'missing')}, not confirmed")
        elif confirmation_gaps(prev):
            blocked.append(f"stage {n - 1} ({STAGES[n - 1]}) is marked confirmed, but its confirmation "
                           f"lacks one of {', '.join(CONFIRMATION)}")
    gone = supersession(doc, decisions, conflicts)[0]
    for q in doc.get("questions") or []:
        if isinstance(q, dict) and isinstance(q.get("blocks"), list) and n in q["blocks"] and not is_text(q.get("answer_ref")) \
                and canon(q.get("id")) not in gone:
            blocked.append(f"question {q.get('id')} is open and blocks stage {n}")
    return blocked


def questions_by_id(doc):
    """The first question of each id. Lint rejects a repeated id (G09); this does not merge the copies."""
    out = {}
    for q in doc.get("questions") or [] if isinstance(doc, dict) else []:
        if isinstance(q, dict) and is_text(q.get("id")) and q["id"] not in out:
            out[q["id"]] = q
    return out


def since_answers(old_doc, new_doc, rev, rep, decisions, restored=None):
    """answered_by and on_behalf_of stay with their answer_ref. A new decision ref is how they are
    superseded.

    Each answer is read with the scope of its own file: the old one with the scope at REV, the
    new one with the current scope, so replacing scope.lead does not turn the former lead's
    answers into the owner's (list the former lead in scope.former_leads). Restating free text
    once in the structured form is not a rewrite when it is within same_answer()'s narrow
    grammar. The legacy exception is the first time answered_by is written for an answer_ref that
    had none. With --decisions that value must be the register's Decided by, or restate it the
    same way. Without it, the write is the person's reconciliation, not a verified identity. An
    answered question does not disappear: deleting or renumbering it would skip this comparison.
    restored is the current scope with the names a lead correction removed since REV put back
    (since_leads): an answer that reads as the owner's only because of that correction is not a
    rewrite, and the correction's audit (W10) lists it.
    """
    def scope_of(doc):
        return doc.get("scope") if isinstance(doc, dict) and isinstance(doc.get("scope"), dict) else {}
    old_scope, new_scope = scope_of(old_doc), scope_of(new_doc)
    news = questions_by_id(new_doc)
    for qid, old in questions_by_id(old_doc).items():
        old_ref = old.get("answer_ref")
        if not is_text(old_ref):
            continue
        where = f"question {qid}"
        new = news.get(qid)
        if not isinstance(new, dict):
            rep.error(where, "G12", f"answered ({old_ref}) at {rev} and since removed or renumbered. An answered "
                                  "question stays; a later answer is a new decision ref on the same question.")
            continue
        new_ref = new.get("answer_ref")
        if not is_text(new_ref):
            rep.error(where, "G12", f"answer_ref {old_ref} removed since {rev}. An answered question keeps a "
                                  "decision ref; a later answer is a new, non-empty decision ref.")
            continue
        if old_ref != new_ref:
            continue
        old_by, new_by = old.get("answered_by"), new.get("answered_by")
        old_obo = old.get("on_behalf_of")
        found = None
        if isinstance(old_by, dict) or is_text(old_by):
            why = same_answer(old, old_scope, new, new_scope)
            if why:
                found = (f"answered_by rewritten since {rev} while answer_ref is {old_ref}: {why}. Supersede it "
                         "with a new decision ref (a corrective decision), not by editing the answer.")
        elif is_text(old_obo) and party(old_obo) != party(new.get("on_behalf_of")):
            found = f"on_behalf_of rewritten since {rev} while answer_ref is {old_ref}. Supersede it with a new decision ref."
        elif (isinstance(new_by, dict) or is_text(new_by)) and isinstance(decisions, dict):
            recovered = decisions.get(old_ref)
            if recovered is None or not is_text(recovered) or is_placeholder(recovered):
                rep.error(where, "G17", f"adding answered_by for {old_ref} cannot be checked: the register has no "
                                      "Decided by. Reconcile by hand. The check does not guess an actor.")
                continue
            why = same_answer({**old, "answered_by": recovered}, old_scope, new, new_scope)
            if why:
                found = (f"answered_by added since {rev} does not match Decided by on {old_ref}: {why}. The "
                         "migration copies that cell, or restates it as {name, role}; a different actor or "
                         "authority is a new decision ref.")
        if not found:
            o = resolve_answer(old, old_scope, decisions)
            n = resolve_answer(new, new_scope, decisions)
            corrected = restored is not None and resolve_answer(new, restored, decisions)["kind"] == "lead"
            if o["actor"] and o["kind"] and n["actor"] and not n["kind"] and not corrected:
                found = (f"answer {old_ref} read as provisional ({answer_who(o)}) at {rev} and now reads as the "
                         "owner's. Only a new decision ref records the owner's answer; a lead replaced since "
                         "is listed in scope.former_leads.")
        if found:
            rep.error(where, "G12", found)


def scope_of(doc):
    return doc.get("scope") if isinstance(doc, dict) and isinstance(doc.get("scope"), dict) else {}


def since_leads(old_doc, new_doc, rev, rep, decisions=None):
    """The lead's names are append-only: every name that was the lead at REV (scope.lead and
    scope.former_leads) is still the lead now, so a former lead's answers, reviews and acceptance
    stay the lead's. The one exception is a lead correction added since REV
    (scope.lead_corrections): it removes a name recorded by mistake, names a name that was the
    lead at REV, and needs --decisions, where lint checks that its decision_ref resolves (G17).
    The corrections themselves are append-only. Returns the current scope with the names
    corrected since REV put back, for since_answers, or None when no correction was added; warns
    W10 with the reviews and answers the correction reclassifies."""
    old_scope, new_scope = scope_of(old_doc), scope_of(new_doc)
    old_c, new_c = old_scope.get("lead_corrections"), new_scope.get("lead_corrections")
    old_c = old_c if isinstance(old_c, list) else []
    added = []
    if old_c and not (isinstance(new_c, list) and new_c[:len(old_c)] == old_c):
        rep.error("scope", "G12", f"lead_corrections changed since {rev}: a correction is appended, never edited or removed")
    elif isinstance(new_c, list):
        added = [c for c in new_c[len(old_c):] if isinstance(c, dict)]
    old_leads, new_leads = lead_names(old_scope), lead_names(new_scope)
    fixed, shown = set(), {}
    for c in added:
        name, ref = normalize(c.get("name")), c.get("decision_ref")
        if name and name not in old_leads:
            rep.error("scope", "G12", f"lead correction {ref} names {c.get('name')!r}, who was not the lead at {rev}: "
                                      "a correction removes a name the lead's names held")
            continue
        if decisions is None:
            rep.error("scope", "G12", f"lead correction {ref} added since {rev} cannot be checked: give the decision "
                                      "register with --decisions, where its decision_ref is a recorded decision")
            continue
        fixed.add(name)
        shown[name] = c.get("name").strip()
    dropped = [n for n in old_leads if n not in new_leads and n not in fixed]
    if dropped:
        rep.error("scope", "G12", f"{', '.join(dropped)} was the lead at {rev} and is no longer: a replaced lead "
                                  "goes into scope.former_leads, and the lead's names only grow. A name recorded "
                                  "by mistake is removed by a correction in scope.lead_corrections, backed by a "
                                  "decision in the register (--decisions).")
    fixed = sorted(n for n in fixed if n in old_leads and n not in new_leads)
    if not fixed:
        return None
    restored = dict(new_scope)
    prior = new_scope.get("former_leads")
    restored["former_leads"] = (list(prior) if isinstance(prior, list) else []) + fixed
    rep.warn("scope", "W10", f"lead correction since {rev} removes {', '.join(shown[n] for n in fixed)} from the lead's names. "
                             "Records in the file now that read differently than they would with those names "
                             f"restored: {'; '.join(reclassified(new_doc, restored, new_scope, decisions)) or 'none'}. "
                             "Check each before committing; the correction stays in scope.lead_corrections.")
    return restored


def reclassified(doc, before, after, decisions=None):
    """The records of doc (the file now, not the file at REV) that read differently under after
    (the scope now) than under before (the scope now with the corrected names restored): reviews
    no longer the lead's (self), answers no longer the lead's (provisional), and acceptance.by.
    A record added since REV is listed too: it is read as the correction would have it."""
    out = []
    for n, s in sorted(stages_by_number(doc, Report("audit")).items()):
        for j, r in enumerate(s.get("reviews") or []):
            by = r.get("by") if isinstance(r, dict) else None
            if is_text(by) and is_lead(by, before) and not is_lead(by, after):
                to = {"person": "independent" if lead_named(after) else "unrecorded",
                      "person_with_assistant": "assisted"}.get(r.get("prepared"), "unrecorded")
                out.append(f"stage {n} review {j + 1} by {by!r}: self → {to}")
    gone = supersession(doc, decisions)[0]
    for q in doc.get("questions") or [] if isinstance(doc, dict) else []:
        if not (isinstance(q, dict) and is_text(q.get("id"))):
            continue
        h = canon(q["id"]) in gone
        o, a = resolve_answer(q, before, decisions, historical=h), resolve_answer(q, after, decisions, historical=h)
        if o["kind"] == "lead" and a["kind"] != "lead" and a["actor"]:
            to = "final, the owner's" if a["kind"] is None else "provisional, on an owner's behalf"
            out.append(f"question {q['id']} ({q.get('answer_ref')}): the lead's → {to}"
                       + (" (superseded)" if h else ""))
    acc = doc.get("acceptance") if isinstance(doc, dict) else None
    if isinstance(acc, dict) and has_by(acc.get("by")):
        o, a = resolve_by(acc, before), resolve_by(acc, after)
        if o["kind"] == "lead" and a["kind"] != "lead":
            out.append(f"acceptance.by {by_name(acc.get('by'))!r}: no longer the lead's")
    return out


FROZEN = ("question", "blocks", "answer_ref", "answered_by", "on_behalf_of")


def since_supersession(old_doc, new_doc, rev, rep, decisions=None):
    """A supersession is recorded once, and what it replaced is frozen: superseded_by and
    superseded_ref, once set, stay as they were (canon: exact after stripping), and so do the
    superseded question's question, blocks, answer_ref, answered_by and on_behalf_of, compared
    with REV whenever the question existed then and carries a mark in either version, the
    revision that first adds the mark included. A question created with a mark has only lint's
    checks. A superseded question, open or answered, stays. A mark added since REV needs --decisions,
    where lint checks that superseded_ref resolves (G09)."""
    olds = questions_by_id(old_doc)
    for qid, new in questions_by_id(new_doc).items():
        old = olds.get(qid)
        if is_text(new.get("superseded_by")) and not (isinstance(old, dict) and any(k in old for k in SUPERSEDE)) \
                and decisions is None:
            rep.error(f"question {qid}", "G12", f"superseded_by added since {rev} cannot be checked: give the decision "
                                                "register with --decisions, where superseded_ref is a recorded decision")
    news = questions_by_id(new_doc)
    for qid, old in olds.items():
        new = news.get(qid)
        if not any(k in old for k in SUPERSEDE):
            # a mark added since REV to a question that existed then: what it replaces is the
            # question as it was at REV, so its payload is compared in the same revision
            if isinstance(new, dict) and any(k in new for k in SUPERSEDE):
                frozen = [k for k in FROZEN if (k in old) != (k in new) or old.get(k) != new.get(k)]
                if frozen:
                    rep.error(f"question {qid}", "G12", f"{', '.join(frozen)} changed since {rev} on a question "
                                                        "superseded in the same change: the mark replaces the "
                                                        "question as it was; a later answer goes on the question "
                                                        "that replaces it")
            continue
        if not isinstance(new, dict):
            if not is_text(old.get("answer_ref")):
                rep.error(f"question {qid}", "G12", f"superseded at {rev} and since removed or renumbered: a "
                                                    "superseded question stays, readable, beside the one that replaces it")
            continue
        changed = [k for k in SUPERSEDE if (k in old) != (k in new) or canon(old.get(k)) != canon(new.get(k))]
        if changed:
            rep.error(f"question {qid}", "G12", f"{' and '.join(changed)} changed or removed since {rev}: a "
                                                "supersession is recorded once and kept")
        frozen = [k for k in FROZEN if (k in old) != (k in new) or old.get(k) != new.get(k)]
        if frozen:
            rep.error(f"question {qid}", "G12", f"{', '.join(frozen)} changed since {rev} on a superseded question: "
                                                "what a supersession replaced is kept as it was; a later answer goes "
                                                "on the question that replaces it")


def since_acceptance(old_doc, new_doc, rev, rep):
    """Acceptance moves one step at a time. A new decision ref reopens or corrects it.

    Deleting the block is not a transition. The new date is not before the previous one.
    """
    old = old_doc.get("acceptance") if isinstance(old_doc, dict) else None
    new = new_doc.get("acceptance") if isinstance(new_doc, dict) else None
    if not isinstance(old, dict) and not isinstance(new, dict):
        return
    if isinstance(old, dict) and not isinstance(new, dict):
        rep.error("acceptance", "G18", f"acceptance removed since {rev}. Reopen by setting an earlier state "
                                      "with a new decision ref, not by deleting it.")
        return
    if not isinstance(new, dict):
        return
    old_state = old.get("state") if isinstance(old, dict) else None
    new_state = new.get("state")
    if new_state not in ACCEPTANCE:
        return
    try:
        oi = -1 if old_state is None else ACCEPTANCE.index(old_state)
    except ValueError:
        return
    ni = ACCEPTANCE.index(new_state)
    old_ref = old.get("decision_ref") if isinstance(old, dict) else None
    new_ref = new.get("decision_ref")
    old_by = old.get("by") if isinstance(old, dict) else None
    ref_changed = is_text(new_ref) and new_ref != old_ref
    old_scope = old_doc.get("scope") if isinstance(old_doc, dict) and isinstance(old_doc.get("scope"), dict) else {}
    new_scope = new_doc.get("scope") if isinstance(new_doc.get("scope"), dict) else {}
    new_by = new.get("by")
    # The actor on the same decision ref: unchanged, or free text restated once as {name, role}
    # within the answers' grammar (same_actor), read under the scope at REV.
    old_p = party(old.get("on_behalf_of")) if isinstance(old, dict) else ""
    new_p = party(new.get("on_behalf_of"))
    # Three cases on the same decision ref: (a) the first actor where the record had no decision
    # ref yet passes; (b) the same actor, or free text restated once as {name, role}, passes;
    # (c) any other actor, a new one on a decision ref that recorded none included, is a change.
    by_changed = None
    if has_by(old_by) and has_by(new_by):
        by_changed = same_actor(old_by, old_p, old_scope, new_by, new_p, "by")
    elif has_by(new_by) and is_text(old_ref):
        by_changed = f"a new actor on {old_ref}, which recorded none"
    elif has_by(old_by) and not has_by(new_by):
        by_changed = "by removed"
    if not ref_changed and new_state in ("validated", "accepted") and not by_changed and has_by(old_by):
        o, n = resolve_by(old, old_scope), resolve_by(new, new_scope)
        if o["actor"] and o["kind"] and n["actor"] and not n["kind"]:
            rep.error("acceptance", "G18", f"by {by_name(new_by)!r} read as the lead or a proxy at {rev} and now reads "
                                          "as the client's, on the same decision ref: the lead's names changed, not "
                                          "who authorized it. The client's authorization is a new decision ref.")
    old_on = as_date(old.get("on")) if isinstance(old, dict) else None
    new_on = as_date(new.get("on"))
    if old_on and new_on and new_on < old_on:
        rep.error("acceptance", "G18", f"on {new_on} is before the previous acceptance decision ({old_on})")
    if old_on and new_on is None and (ni < oi or (ni == oi and ref_changed)):
        rep.error("acceptance", "G18",
                  f"a dated acceptance cannot be reopened or corrected since {rev} without a date "
                  f"that is not before {old_on}. The first technically complete state may be undated.")
    if by_changed and not ref_changed:
        rep.error("acceptance", "G18",
                  f"by changed since {rev} on the same decision ref ({by_changed}). A different approver is a new "
                  "decision, including on a forward step.")
    if new_state == "accepted" and old_state != "accepted" and isinstance(old, dict) and not ref_changed:
        rep.error("acceptance", "G18",
                  f"accepted since {rev} needs a new decision ref: the sponsor's decision, not the previous state's.")
    if ni == oi + 1:
        return
    if ni == oi:
        if is_text(new_ref) and new_ref != old_ref:
            return
        changed = []
        if by_changed or party(by_name(old_by)) != party(by_name(new_by)) and not (has_by(old_by) and has_by(new_by)):
            changed.append("by")
        if (old_ref or None) != (new_ref or None) and not (not is_text(old_ref) and not is_text(new_ref)):
            changed.append("decision_ref")
        if old_on != new_on:
            changed.append("on")
        if changed:
            rep.error("acceptance", "G18",
                      f"{new_state} rewritten since {rev} ({', '.join(changed)}) on the same decision ref. "
                      "Correct it with a new decision ref.")
        return
    if ni < oi and is_text(new_ref) and new_ref != old_ref:
        return
    previous = "absent" if oi < 0 else old_state
    if ni > oi + 1:
        rep.error("acceptance", "G18",
                  f"{previous} to {new_state} skips a state since {rev}. Move one step at a time.")
    else:
        rep.error("acceptance", "G18",
                  f"{previous} to {new_state} since {rev} needs a new decision ref. "
                  "The same ref does not reopen or correct the record.")


def since(doc, path, rev, rep, decisions=None):
    """Compare with the file at a git revision: reviews only grow, confirmations stay as written,
    recorded review files stay as they were (G16), and an answer's actor stays with its decision ref."""
    d, name = os.path.split(os.path.abspath(path))
    git = lambda *args: subprocess.run(["git", "-C", d, *args], capture_output=True, text=True)
    try:
        if git("rev-parse", "--verify", "--quiet", f"{rev}^{{commit}}").returncode != 0:
            print(f"stagegate.py: --since {rev}: no such revision, or {path} is not in a git repository", file=sys.stderr)
            sys.exit(2)
        shown = git("show", f"{rev}:./{name}")
    except FileNotFoundError as e:
        print(f"stagegate.py: --since needs git: {e}", file=sys.stderr)
        sys.exit(2)
    if shown.returncode != 0:
        print(f"stagegate.py: {name} did not exist at {rev}. On the first confirmation, pass the commit "
              f"that added it: git log --diff-filter=A --format=%h -- {name}", file=sys.stderr)
        sys.exit(2)
    old_text = shown.stdout
    old_doc = yaml.safe_load(old_text) or {}
    old = stages_by_number(old_doc, Report(f"{path}@{rev}"))
    new = stages_by_number(doc, Report(path))
    for n, o in sorted(old.items()):
        s = new.get(n, {})
        old_r, new_r = o.get("reviews") or [], s.get("reviews") or []
        if new_r[:len(old_r)] != old_r:
            rep.error(f"stage {n}", "G11", f"reviews changed since {rev}: a review is appended, never edited or removed")
        for k in DRAFTED[:2]:
            if k in o and s.get(k) != o.get(k):
                rep.error(f"stage {n}", "G20", f"{k} changed since {rev}: a stage keeps the {k} that first drafted it; "
                                               "a later round on another one leaves it and sets mixed_harness: true")
        if o.get("mixed_harness") is True and s.get("mixed_harness") is not True:
            rep.error(f"stage {n}", "G20", f"mixed_harness removed since {rev}")
        if o.get("status") == "confirmed" and s.get("status") == "confirmed":
            changed = [k for k in CONFIRMATION + CONFIRMATION_OPTIONAL + OWNER_MARK + DRAFTED if o.get(k) != s.get(k)]
            if changed:
                rep.error(f"stage {n}", "G12", f"confirmation rewritten since {rev}: {', '.join(changed)}")
    restored = since_leads(old_doc, doc, rev, rep, decisions)
    since_answers(old_doc, doc, rev, rep, decisions, restored)
    since_supersession(old_doc, doc, rev, rep, decisions)
    since_acceptance(old_doc, doc, rev, rep)
    recorded_reviews(old, d, rev, rep)


def recorded_reviews(old, d, rev, rep):
    """G16: a review file the state named at REV is, byte for byte, what it was at REV.

    The path is read beside the state file, or one folder up (sre/ inside a report), as
    harness-metrics.py reads it. A file named at REV that git cannot show at REV is an error, never
    taken for a new review: the record it should hold cannot be compared."""
    seen = set()
    for n, o in sorted(old.items()):
        for r in o.get("reviews") or []:
            rel = r.get("file") if isinstance(r, dict) else None
            if not is_text(rel) or rel in seen:
                continue
            seen.add(rel)
            where = f"stage {n} review {rel}"
            if os.path.isabs(rel):
                rep.error(where, "G16", "a review file is named relative to the state file")
                continue
            for cand in (rel, os.path.join("..", rel)):
                shown = subprocess.run(["git", "-C", d, "show", f"{rev}:./{cand}"], capture_output=True)
                if shown.returncode == 0:
                    break
            else:
                rep.error(where, "G16", f"named at {rev}, but git cannot show it at {rev}: commit review "
                          "files with the state file that names them; a recorded review cannot be checked")
                continue
            try:
                with open(os.path.join(d, cand), "rb") as f:
                    now = f.read()
            except OSError:
                rep.error(where, "G16", f"recorded at {rev} and since deleted: a recorded review is kept")
                continue
            if now != shown.stdout:
                rep.error(where, "G16", f"recorded at {rev} and since edited: a later change goes in a new "
                          f"round's file (git diff {rev} -- {cand})")


def read_state(text):
    """The state file (text or an open file) as every command reads it: empty is an empty mapping. Raises
    yaml.YAMLError. replay.py reads the file at a commit (git show) with it."""
    return yaml.safe_load(text) or {}


def load(path):
    try:
        with open(path) as f:
            return read_state(f)
    except (OSError, yaml.YAMLError) as e:
        print(f"stagegate.py: cannot read {path}: {e}", file=sys.stderr)
        sys.exit(2)


def main():
    ap = argparse.ArgumentParser(description="Check an engagement state file.")
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("check", help="may stage N start?")
    c.add_argument("state")
    c.add_argument("stage", type=int, choices=sorted(STAGES))
    c.add_argument("--decisions", metavar="FILE",
                   help="decision register; Decided by supplies a missing answered_by")
    li = sub.add_parser("lint", help="check the state file")
    li.add_argument("state")
    li.add_argument("--since", metavar="REV", help="also compare with the file at this git revision")
    li.add_argument("--decisions", metavar="FILE",
                    help="decision register; Decided by supplies a missing answered_by")
    ac = sub.add_parser("acceptance", help="does the acceptance record hold? (G18, for a package)")
    ac.add_argument("state", nargs="+", help="the state file; in a combined engagement both")
    ac.add_argument("--decisions", metavar="FILE",
                    help="decision register; Decided by supplies a missing answered_by")
    for p in (li, ac):
        p.add_argument("--strict", action="store_true",
                       help="accepted for compatibility, changes nothing: since 0.23.0 free text in acceptance.by "
                            "(G18) and in a current answered_by (G17) is refused by every command")
    su = sub.add_parser("summary", help="does summary.md say what the state says? (G21)")
    su.add_argument("summary")
    su.add_argument("state", nargs="+", help="the state file; in a combined engagement both")
    su.add_argument("--decisions", metavar="FILE",
                    help="decision register; Decided by supplies a missing answered_by")
    a = ap.parse_args()

    if a.cmd == "acceptance":
        rep = Report(", ".join(a.state))
        decisions, _ = load_decisions(a.decisions) if a.decisions else (None, None)
        state = check_acceptance([(p, load(p)) for p in a.state], rep, decisions)
        for line in rep.errors + rep.warnings:
            print(line, file=sys.stderr)
        if rep.errors or state is None:
            return 1
        print(f"acceptance ok: {state}")
        return 0

    if a.cmd == "summary":
        try:
            with open(a.summary, encoding="utf-8") as f:
                f.read()
        except (OSError, UnicodeError) as e:
            print(f"stagegate.py: cannot read {a.summary}: {e}", file=sys.stderr)
            return 2
        rep = Report(a.summary)
        decisions, _ = load_decisions(a.decisions) if a.decisions else (None, None)
        check_summary(a.summary, [(p, load(p)) for p in a.state], rep, decisions)
        for line in rep.errors:
            print(line, file=sys.stderr)
        if rep.errors:
            return 1
        print(f"G21 ok: {a.summary} says what {', '.join(a.state)} says")
        return 0

    doc = load(a.state)
    rep = Report(a.state)
    decisions, conflicts = load_decisions(a.decisions) if a.decisions else (None, None)
    if a.cmd == "check":
        blocked = gate(doc, a.stage, rep, decisions, conflicts)
        for line in rep.errors + rep.warnings:
            print(line, file=sys.stderr)
        if blocked or rep.errors:
            for b in blocked:
                print(f"stage {a.stage} blocked: {b}")
            if rep.errors and not blocked:
                print(f"stage {a.stage} blocked: the state file has errors")
            return 1
        print(f"stage {a.stage} ({STAGES[a.stage]}) may start")
        return 0

    lint(doc, rep, decisions, conflicts)
    if a.since:
        since(doc, a.state, a.since, rep, decisions)
    for line in rep.errors + rep.warnings:
        print(line, file=sys.stderr)
    return 1 if rep.errors else 0


if __name__ == "__main__":
    sys.exit(main())
