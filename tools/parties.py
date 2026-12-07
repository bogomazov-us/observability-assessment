# SPDX-License-Identifier: Apache-2.0
"""Who a recorded party is: shared by stagegate.py, harness-metrics.py and recordcheck.py, so all
read a name, a role and the lead the same way. Side-effect free; imported, never run.

A value is compared after normalize(): Unicode NFC, full-width brackets and commas read as
their ASCII separators, a typographic apostrophe as ', case and runs of space ignored. Nothing
is transliterated: "José" is not "Jose".
"""
import datetime
import re
import unicodedata

# A part of a value that is the engagement lead's role.
LEAD_ROLES = ("lead", "engagement lead", "the lead", "the engagement lead")
# A part of a value that is a proxy's role: whoever it is, the answer is not the owner's own.
# "deputy" is not one: a deputy can be the owner of a decision in their own right (W08 only).
PROXY_ROLES = ("delegate", "proxy", "the delegate", "the proxy", "a delegate", "a proxy")
# Separators only: these become their ASCII form; letters and digits are left as they are.
SEPARATORS = str.maketrans({"（": "(", "）": ")", "［": "[", "］": "]", "，": ",", "、": ",",
                            "【": "[", "】": "]", "’": "'", "‘": "'", "＇": "'"})
SPLIT = re.compile(r"[,()\[\]]")
# Words that make a part a role, a team or no one in particular: a part holding one of them, as a
# whole word, is not a person's name (is_named). English, the kit's language; a list, not a
# reading of meaning. A name holding one of them is refused: a known limit (tools/recordcheck.md).
ROLE_WORDS = frozenset("""
    admin administrator analyst architect board ceo cfo champion chief cio ciso committee
    consultant coo coordinator council cpo cso cto custodian delegate department desk developer
    developers devops director engineer engineering engineers finance function group guild head hr
    it lead leads legal management manager marketing nobody office officer call oncall
    operations ops owner owners platform practice president product proxy qa representative sales
    security service someone specialist sponsor squad sre staff steward support tba tbd team teams
    tribe unit unknown vp
""".split())


def normalize(v):
    """A role or a name, compared with case, spacing, Unicode form and separator width ignored."""
    if not isinstance(v, str):
        return ""
    s = unicodedata.normalize("NFC", v).translate(SEPARATORS)
    return " ".join(s.strip().lower().split())


def parts_of(v):
    """The parts of a value split at commas and brackets, each normalized: "Ada Smith (lead)",
    "Ada Smith [lead]" and "Ada Smith, lead" have the parts "ada smith" and "lead"."""
    return [p for p in (" ".join(x.split()) for x in SPLIT.split(normalize(v))) if p]


def is_placeholder(v):
    s = normalize(v)
    return len(s) >= 2 and s.startswith("[") and s.endswith("]")


def has_placeholder(v):
    """True when any part of v is still a template placeholder in square brackets ("[Name], platform
    lead", "Ada Smith, [role]"), read before parts_of splits the brackets away."""
    return isinstance(v, str) and re.search(r"\[[^\]]*\]", normalize(v)) is not None


def role_words_in(v):
    """The ROLE_WORDS in v, as whole words; hyphens and apostrophes split words, so
    "Platform-Engineering" holds "platform" and "engineering"."""
    return [w for w in re.findall(r"[^\W_]+", normalize(v)) if w in ROLE_WORDS]


def is_named(v):
    """True when v names a person in the form "Name, role" or "Name (role)": no placeholder
    (has_placeholder), at least two parts (parts_of), the first holding a letter and no ROLE_WORDS,
    a later one holding a letter. "Ada Smith, platform lead" and "Ada Smith (platform lead)" are
    named; "platform team", "DevOps lead", "Ada Smith" alone (no role to say who she is to the
    client), "platform team, DevOps", "Platform-Engineering, checkout", "[Name], platform lead"
    and "Ada Smith, [role]" are not. The form is the structure the check reads; what the role
    says is the reader's, never checked."""
    if not isinstance(v, str) or has_placeholder(v):
        return False
    parts = parts_of(v)
    if len(parts) < 2 or not re.search(r"[^\W\d_]", parts[0]):
        return False
    if not any(re.search(r"[^\W\d_]", x) for x in parts[1:]):
        return False
    return not role_words_in(parts[0])


def lead_names(scope):
    """The lead's names: scope.lead, and scope.former_leads when the lead changed during the
    engagement. A value still in square brackets is unfilled and matches nobody."""
    if not isinstance(scope, dict):
        return []
    names = [scope.get("lead")]
    former = scope.get("former_leads")
    if isinstance(former, list):
        names += former
    return [n for n in (normalize(x) for x in names) if n and not is_placeholder(n)]


# A lead correction: a name recorded as the lead by mistake, removed from the lead's names by a
# decision in the register (scope.lead_corrections; tools/stagegate.md, "Correcting the lead's names").
CORRECTION_KEYS = ("name", "decision_ref", "date")


def corrections(scope):
    """scope.lead_corrections as a list of mappings; [] when absent or malformed (validate_scope
    reports a malformed one)."""
    v = scope.get("lead_corrections") if isinstance(scope, dict) else None
    return [c for c in v if isinstance(c, dict)] if isinstance(v, list) else []


def corrected_names(scope):
    """The names removed from the lead's names by a correction, normalized."""
    return [n for n in (normalize(c.get("name")) for c in corrections(scope)) if n]


def is_lead(v, scope):
    """True when v is the lead: v is a lead name as a whole ("Ada Smith, architect" for that same
    compound scope.lead), or one whole part of v is a lead role or a lead name ("Name, engagement
    lead", "Name (lead)"). Identity only: wording that says the answer was given for someone else
    does not make its actor the lead."""
    name = normalize(v)
    if not name:
        return False
    named = lead_names(scope)
    if name in named:
        return True
    return any(x in LEAD_ROLES or x in named for x in parts_of(name))


def validate_scope(scope):
    """Messages for the scope fields that say who the lead is, empty when sound. A malformed one
    would silently change who is the lead (a former lead's review read as independent), so every
    reader refuses it: stagegate.py (G17) and harness-metrics.py (H10). scope.lead, when present,
    is text; scope.former_leads, when present, is a list of names, none blank or a placeholder;
    scope.lead_corrections, when present, is validate_corrections()'s list.
    Pass the value as the file has it: absent (None) is sound, anything else that is not a
    mapping is not."""
    out = []
    if scope is None:
        return out
    if not isinstance(scope, dict):
        return [f"scope is a mapping (decision_ref, access_granted_on, lead, …); got {scope!r}"]
    lead = scope.get("lead")
    if lead is not None and not isinstance(lead, str):
        out.append(f"lead is the engagement lead's name; got {lead!r}")
    if "former_leads" in scope:
        former = scope["former_leads"]
        if not (isinstance(former, list) and all(isinstance(x, str) and normalize(x) and not is_placeholder(x)
                                                 for x in former)):
            out.append(f"former_leads lists the names of leads replaced during the engagement; got {former!r}")
    if "lead_corrections" in scope:
        out += validate_corrections(scope)
    return out


def is_date(v):
    if isinstance(v, datetime.datetime):
        return False  # a timestamp is not a date: 2027-01-25T14:30:00Z
    if isinstance(v, datetime.date):
        return True
    try:
        return isinstance(v, str) and bool(re.fullmatch(r"\d{4}-\d{2}-\d{2}", v.strip())) \
            and bool(datetime.date.fromisoformat(v.strip()))
    except ValueError:
        return False


def validate_corrections(scope):
    """scope.lead_corrections: a list of {name, decision_ref, date}, each a name removed from the
    lead's names by mistake, the decision that removed it and its date. A corrected name is not a
    lead name in the same file (scope.lead or scope.former_leads), nor corrected twice: the
    correction says the person was never the lead, for the whole engagement."""
    v = scope.get("lead_corrections")
    if not isinstance(v, list):
        return [f"lead_corrections lists {{name, decision_ref, date}}, one per name removed by mistake; got {v!r}"]
    out, seen, leads = [], set(), lead_names(scope)
    for i, c in enumerate(v):
        where = f"lead_corrections[{i}]"
        if not isinstance(c, dict):
            out.append(f"{where} is {{name, decision_ref, date}}; got {c!r}")
            continue
        extra = sorted(str(k) for k in c if k not in CORRECTION_KEYS)
        if extra:
            out.append(f"{where} has name, decision_ref and date only; got {', '.join(extra)}")
        name = c.get("name")
        if not (isinstance(name, str) and normalize(name) and not is_placeholder(name)):
            out.append(f"{where}.name is the name removed from the lead's names; got {name!r}")
        elif normalize(name) in seen:
            out.append(f"{where}.name {name!r} is corrected twice")
        elif normalize(name) in leads:
            out.append(f"{where}.name {name!r} is still scope.lead or in scope.former_leads: a correction "
                       "removes the name it names")
        else:
            seen.add(normalize(name))
        ref = c.get("decision_ref")
        if not (isinstance(ref, str) and normalize(ref) and not is_placeholder(ref)):
            out.append(f"{where}.decision_ref is the decision-register id of the correction; got {ref!r}")
        if not is_date(c.get("date")):
            out.append(f"{where}.date is the date of the correction (YYYY-MM-DD); got {c.get('date')!r}")
    return out
