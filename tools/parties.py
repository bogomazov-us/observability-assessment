# SPDX-License-Identifier: Apache-2.0
"""Who a recorded party is: shared by stagegate.py, harness-metrics.py and recordcheck.py, so all
read a name, a role and the lead the same way. Side-effect free; imported, never run.

A value is compared after normalize(): Unicode NFC, full-width brackets and commas read as
their ASCII separators, a typographic apostrophe as ', case and runs of space ignored. Nothing
is transliterated: "José" is not "Jose".
"""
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
    is text; scope.former_leads, when present, is a list of names, none blank or a placeholder.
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
    return out
