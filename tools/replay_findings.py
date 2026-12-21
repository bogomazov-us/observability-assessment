# SPDX-License-Identifier: Apache-2.0
"""Stage 4 inputs for grouping (Replay 4.1). No filesystem discovery or CLI.

After verify_store and frozen_check, give FindingReader the checked manifest and,
for SRE, the text of the snapshot's service-catalogue.md. reference(load) calls
load(entry) only for selected manifest entries. run(outputs) takes collected text
by original finding id. Both return {id: Finding}. The caller owns safe store
access, hash checks and retention. Evidence ids remain local to each side until
story 4.2 qualifies them.
"""
from dataclasses import dataclass
import re

import recordcheck
import replay


@dataclass(frozen=True)
class Finding:
    units: frozenset[str]
    unknown_services: frozenset[str]
    evidence: frozenset[str]
    severity: str | None
    dimension: str | None
    model: str | None
    gaps: frozenset[str] = frozenset()

    @property
    def malformed(self):
        return not self.evidence


def service_ids(catalogue):
    """Only service rows count, regardless of tier or confirmation status."""
    ids = set()
    for head, rows in recordcheck.tables(catalogue.splitlines()):
        if "id" not in head or "service" not in head:
            continue
        column = head.index("id")
        for _, cells in rows:
            if column < len(cells):
                value = cells[column].strip("`")
                if re.fullmatch(rf"S-{recordcheck.ID}", value):
                    ids.add(value)
    return frozenset(ids)


def dimension_ref(tail, *, sre=False):
    """Comparison key after the Model name, independent of Markdown decoration.

    templates/finding.md gives an observability id or a versioned number.
    sre/example/worked-example.md uses a number. Preserve explicit versions:
    replay arms can use different kits, so never assume the current numbering.
    """
    # End at a field label, not at emphasis around the dimension itself.
    paragraph = re.split(r"\n\s*\n|·|\*\*[^*\n]+:\*\*|\n\*\*[^*\n]+\.\*\* ", tail, maxsplit=1)[0]
    plain = " ".join(paragraph.replace("**", "").replace("`", "").split()).strip(" .,;")
    # SRE drafts often explain a secondary dimension after the primary one.
    # Keep the version part of the key. Never guess from prose alone.
    if sre:
        annotated = re.fullmatch(r"(dimension [0-9]+(?:,? model version [0-9]+)?) \(([^()]+)\)(?:\. .+)?",
                                 plain, re.I)
        if annotated:
            label, note = annotated.groups()
            if re.fullmatch(r"model version [0-9]+", note, re.I):
                plain = f"{label}, {note}"
            elif not re.search(r"\bmodel version\b", note, re.I):
                plain = label
    number = re.fullmatch(r"dimension (\d+)(?:,? *model version (\d+))?", plain, re.I)
    if number:
        version = f", model version {number[2]}" if number[2] else ""
        return f"dimension {number[1]}{version}"
    # The fixture uses "dimension `id`". The template also allows a bare id.
    named = re.fullmatch(r"(?:dimension\s+)?([a-z][a-z0-9_]*)", plain, re.I)
    return f"dimension {named[1]}" if named else None


def parse_finding(text, services=None):
    """None selects function units. Even an empty service catalogue selects SRE."""
    lines = text.splitlines()
    _, seen = recordcheck.section(lines, "What we see")
    evidence = frozenset(re.findall(rf"\bE-{recordcheck.ID}\b", seen or ""))
    if services is None:
        units = frozenset(re.findall(r"\bJ\d+\.\d+\b", text))
        unknown = frozenset()
    else:
        cited = frozenset(re.findall(rf"\bS-{recordcheck.ID}\b", text))
        units, unknown = cited & services, cited - services
    severity = next((recordcheck.finding_severity(line) for line in lines
                     if line.startswith("**Severity:**")), None)
    model = recordcheck.finding_model(text)
    dimension = dimension_ref(text[model.end():], sre=model[1].lower() == "sre") if model else None
    if (model and dimension is None and model[1].lower() == "sre"
            and re.match(r"(?:$|[\s.,;·])", text[model.end():])):
        # Older SRE findings put the number in the last sentence before Model.
        # Stay in the same labelled paragraph, including soft line breaks.
        before = re.split(r"\n[ \t]*\n", text[:model.start()])[-1]
        label = "**What follows.**"
        body = " ".join(before.removeprefix(label).split())
        if before.startswith(label) and "**" not in body:
            moves = re.search(r"(?:^|[.!?] )Moves SRE dimension ([0-9]+)\.$", body)
            if moves:
                dimension = f"dimension {moves[1]}"
    gaps = frozenset(re.findall(rf"\bG-{recordcheck.ID}\b", seen or ""))
    return Finding(units, unknown, evidence, severity[1] if severity else None,
                   dimension, model[1].lower() if model else None, gaps)


class FindingReader:
    def __init__(self, manifest, catalogue=None):
        assessment = manifest["assessment"]
        if assessment not in replay.TYPES or (assessment == "sre") != (catalogue is not None):
            raise ValueError("only SRE requires the frozen service catalogue")
        self.services = service_ids(catalogue) if catalogue is not None else None
        self.context = set(manifest["input"]["context"]) | set(manifest["input"]["unresolved"])
        selected, candidates, _ = replay.population(manifest)
        attribution = manifest["frozen"]["attribution"]
        for row in attribution["rows"] if attribution else ():
            if row["type"] == assessment:
                selected[row["id"]] = candidates[row["id"]]
        self.entries = selected

    def reference(self, load):
        return {fid: parse_finding(load(entry), self.services) for fid, entry in self.entries.items()}

    def run(self, outputs):
        return {fid: parse_finding(text, self.services) for fid, text in outputs.items()
                if fid not in self.context}
