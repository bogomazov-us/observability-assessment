# SPDX-License-Identifier: Apache-2.0
"""Offline lexical hints for a reviewer, independent of strict grouping.

Pass verified finding text and the original groups from ONE run of ONE assessment.
For example, with the tools directory on the import path:

    from replay_alternatives import suggest_alternatives

    hints = suggest_alternatives(reference_texts, replay_texts, groups, limit=2)
    for hint in hints:
        # Look up both texts locally before deciding whether the risks overlap.
        pair = reference_texts[hint.reference], replay_texts[hint.replay]

Terms can contain engagement data. Keep hints inside the same retention boundary
as findings. A similarity is neither evidence of a match nor an adjudication.
"""
import math
import re
from collections import Counter
from collections.abc import Iterable, Mapping
from dataclasses import dataclass

from replay_grouping import Group, check_accounting


@dataclass(frozen=True)
class Alternative:
    reference: str
    replay: str
    shape: str  # original replay component, including new and malformed
    similarity: float
    terms: tuple[str, ...]  # strongest shared terms first


# Keep substantive prose. Template fields repeat even across unrelated findings.
_PROSE = {"what we see", "why it matters", "closing criterion"}
_LABELS = _PROSE | {"links", "confidence and limits", "limits", "severity", "implementation",
                    "model", "verification", "decision", "what follows"}
_NAMES = "|".join(sorted(_LABELS))
_LABEL = re.compile(rf"\*{{1,2}}({_NAMES})[.:]?\*{{1,2}}|^#{{1,6}}\s+({_NAMES})[.:]?\s*$", re.I)
# Compact SRE examples put status and metadata after a bold finding title.
_COMPACT = re.compile(r"^\*\*(F-\d+\b[^*]*)\*\*\s+(?:confirmed|assumption|disputed|"
                      r"refuted|inconclusive|resolved)\b", re.I)
_STOP = set("""
    about after agent also and are assessment been before but can could evidence
    finding findings for from has have into level model not only should status
    that the their there these they this through was were what when where which
    will with without would
""".split())


def _words(text):
    # Whole alphabetic words only. Ignore F-001, E-01, J1.2, P2, dates, etc.
    # Keep the title and unlabeled prose even when the finding is malformed.
    keep = True
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            keep = True
        if not line or line.startswith("|"):
            continue
        title = _COMPACT.match(line)
        if title:
            yield from _tokens(title[1])
            keep = False
            line = line[title.end():]
        start = 0
        for label in _LABEL.finditer(line):
            if keep:
                yield from _tokens(line[start:label.start()])
            keep = (label[1] or label[2]).casefold() in _PROSE
            start = label.end()
        if keep:
            yield from _tokens(line[start:])


def _tokens(text):
    for word in re.findall(r"\b[^\W\d_]{3,}\b", text.casefold()):
        if word not in _STOP:
            yield word


def _vectors(documents):
    counts = [Counter(_words(text)) for text in documents]
    frequency = Counter(term for doc in counts for term in doc)
    # Smoothed IDF retains terms common to both documents in a two-finding run.
    idf = {term: 1 + math.log((len(counts) + 1) / (n + 1))
           for term, n in frequency.items()}
    for doc in counts:
        weights = {term: (1 + math.log(n)) * idf[term] for term, n in doc.items()}
        norm = math.hypot(*weights.values())
        yield {term: weight / norm for term, weight in weights.items()}


def suggest_alternatives(reference: Mapping[str, str], replay: Mapping[str, str],
                         groups: Iterable[Group], *, limit: int = 3) -> tuple[Alternative, ...]:
    """Rank out-of-component replay findings for each reference by TF-IDF cosine.

    Require at least two distinct shared words. Show up to five contributors
    and keep every tie at the limit, comparing similarities to six decimals.
    Sort by reference ID, descending similarity and then replay ID for display.
    Return no rows for references with no candidates. Reject incomplete groups.
    """
    if type(limit) is not int or limit < 1:
        raise ValueError("limit must be a positive integer")
    groups = tuple(groups)
    check_accounting(groups, reference, replay)
    excluded = {}
    for group in groups:
        excluded.update(dict.fromkeys(group.reference, frozenset(group.replay)))
    shapes = {fid: g.shape for g in groups for fid in g.replay}
    vectors = _vectors([*reference.values(), *replay.values()])
    left = {fid: next(vectors) for fid in reference}
    right = {fid: next(vectors) for fid in replay}

    result = []
    for cid, x in sorted(left.items()):
        candidates = []
        for rid, y in right.items():
            if rid in excluded[cid]:
                continue
            shared = x.keys() & y.keys()
            if len(shared) < 2:
                continue
            contributions = {term: x[term] * y[term] for term in shared}
            similarity = round(math.fsum(contributions.values()), 6)
            terms = sorted(shared, key=lambda t: (-contributions[t], t))
            candidates.append(Alternative(cid, rid, shapes[rid], similarity, tuple(terms[:5])))
        candidates.sort(key=lambda a: (-a.similarity, a.replay))
        for i, hint in enumerate(candidates):
            if i >= limit and hint.similarity < candidates[limit - 1].similarity:
                break
            result.append(hint)
    return tuple(result)
