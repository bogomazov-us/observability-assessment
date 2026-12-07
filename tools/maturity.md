# Maturity profile check

`tools/maturity.py` reads a scoring file (skeleton: `templates/maturity.yml`), checks it against
the scoring rules in [maturity-model.md](../method/maturity-model.md), and prints the profile
for the report. It never computes an average.

```
tools/maturity.py maturity.yml            # check, then print the profile (Markdown)
tools/maturity.py --check maturity.yml    # check only
tools/maturity.py --pair obs.yml sre.yml  # combined format: check both files and their overlaps
tools/maturity.py --migrate old.yml > new.yml  # a model version 2 file from a version 1 one
```

Exit 0: clean (warnings may be printed). Exit 1: rule violations, one line each as
`file: dimension N: RULE message`. Exit 2: the file cannot be read or is not YAML. Needs
Python 3.10+ and PyYAML.

## Models

`model:` names the dimension table: `observability` (the default, when absent) or `sre`
(dimensions 1–10 of [sre/maturity-model.md](../sre/maturity-model.md); none optional, so every
N/A records `agreed_by`).

`model_version:` the observability model version. 2 is current: dimensions 1–15, 14 and 15 optional,
each with its `id`, required and checked against the number. Dimension 15 was added within
version 2 (0.21.0): a file without it is valid, and absent means not assessed. Absent or 1: the 12 dimensions
of version 1 (12 optional), checked with warning W02; no ids and no `na_criteria` there. `--migrate` checks the version 1 file and its result and prints a version 2 file by the
table in [maturity-model.md, "Model versions"](../method/maturity-model.md#model-versions): new
and re-scored dimensions come out `not_scored` with the version 1 score in the reason and the
version 1 entry under `v1_record`; dimension 15 is not written; comments
are not kept; free text and references in other files are not rewritten. It refuses a version 2
file.

What a version 2 file says about the dimensions:

| Term | Meaning |
|---|---|
| Catalog | The dimensions the model defines: 1–15 |
| Optional | 14 and 15: they apply only where the client uses them (14) or a function in scope is served by a language model (15); their N/A needs no `agreed_by` |
| Structurally valid file | A non-empty list of dimensions from the catalog, each listed once, each entry passing the rules below. The check has never required every dimension to be listed |
| Older version 2 file | One written before 15 existed (0.21.0): valid as it is, with 15 absent. What it was valid under in 0.20.1 it stayed valid under through 0.22.0 (a warning, W04, was added); since 0.23.0 a criterion N/A on a dimension it does not list is an error (M19) |
| Listed | Present in the file, with one of the four statuses |
| Absent | Not listed: not assessed. The profile shows nothing for it and no rule asks for it |
| Assessed | Its applicability or its maturity was examined: a listed dimension whose status rests on that examination. A listed dimension can still be awaiting it (`not_scored` with that reason) |
| Scored | `scored` or `partial`: a level with its evidence and confidence |
| `not_scored` | No defensible level yet: the evidence, or the decision on applicability, is pending or could not be obtained. A gap with its reason, shown in the profile |
| `na` | Does not apply, with the reason (and `agreed_by` outside 14 and 15); left out of the profile and listed under it |

`na_criteria:` a criterion that does not apply to the scope (scoring rule 5): the dimension, the
criterion, the reason and `agreed_by`. A criterion of a dimension the file does not list is an
error (M19; warning W04 from 0.21.0 to 0.22.0, announced there): list the dimension, with any of
the four statuses (`not_scored` while it is not assessed, `na` where it does not apply), and keep
the exclusion. The profile lists them under the table.

In the combined format a dimension may carry `refers_to: <other model>/<n or id>`, e.g.
`refers_to: observability/alert_quality` or `refers_to: sre/4`: the topic is scored there. An
observability number is read in the version of the paired observability file, so write the id
(warning W03 otherwise). `--pair` applies the overlap table of
[sre/maturity-model.md](../sre/maturity-model.md) (the tool's `OVERLAPS`; `tools/tests/test_records.sh` checks they match).
It prints no profile.

## Schema

`schemas/maturity.schema.yml` is a JSON Schema (draft-07) written in YAML, for an editor to flag
structural errors while typing. Three contracts, from the narrowest:

- **The schema: the canonical document an editor checks.** Field names, types, statuses, levels
  1–5, evidence types, confidence, text that is not blank, the dimension numbers of the model and
  version as integers, the name of each number when one is given, and each version 2 number with
  its id. Empty (`null`) is allowed where the tool reads it as absent (a level, confidence,
  `refers_to`, `agreed_by` or `na_criteria`). `refers_to` takes canonical values only: `sre/4`,
  not `sre/04`. Unknown field names are refused. `v1_record`, written by `--migrate`, is an opaque
  historical record whose fields are not checked.
- **This tool: what is accepted, the records of earlier versions included.** It ignores unknown
  fields, reads `sre/04` as `sre/4`, and checks the rules that tie fields together (M03,
  M06–M09, M11, the pair rules), which no schema here does. It is the authority.
- **What draft-07 validation establishes.** Only the structure. Draft-07 takes `2.0` as the
  integer 2, where this tool requires an integer (M16); a format such as a date is checked only
  by a validator that checks formats.

The template and the examples name the schema on their first line,
`# yaml-language-server: $schema=../schemas/maturity.schema.yml`, with the path relative to the
file; the YAML language server (VS Code's YAML extension, and editors that use the server) reads
a schema written in YAML. In a copy elsewhere, correct the path or delete the line. An unquoted
template placeholder such as `[1-5]` is a one-item list and shows as an error until it is
filled; a quoted one is text and is not flagged.

The dimension tables of the schema are generated from this tool's `DIMENSIONS_V2`,
`DIMENSIONS_V1` and `SRE_DIMENSIONS` by `scripts/schema-fragments.py --write`.
`tools/tests/test_schemas.sh` fails when they differ, compares the schema's other value sets
with this tool's constants, and validates the examples, the templates and an explicit list of
the files this tool accepts in its tests.

## Rules

| ID | Check | Scoring rule |
|---|---|---|
| M01 | Scope lists journeys and services | 1 Scope first |
| M02 | Dimension number is in the model (1–15, version 1: 1–12, SRE 1–10); a name, if given, matches it | dimensions table |
| M03 | No dimension listed twice | 7 the profile |
| M04 | Status is scored, partial, not_scored or na | 2, 4, 5 |
| M05 | A scored level is an integer 1–5 | 2 |
| M06 | Partial has the coverage written out and a partial level above the scored one | 2 partial |
| M07 | Every score names its evidence; level 1 names the search that came back empty | 3 evidence per score; 4 |
| M08 | Above level 2 (the partial level included; version 1 files: the scored level) at least one piece of tool evidence: export, query, trace, code, config | 3 |
| M09 | Low confidence with a level, or partial level (version 1 files: the scored level only), above 2 | 6 confidence |
| M10 | Confidence is high, medium or low | 6 |
| M11 | Not scored and N/A carry a reason and no level | 4, 5 |
| M12 | No overall number (`average`, `overall`, `score`) in the file | 7 no overall average |
| M13 | Each evidence item has a known type and a reference | 3 |
| M14 | `model` is observability or sre | dimensions table |
| M15 | `refers_to` is `<other model>/<n or id>` with a dimension of that model | combined format |
| M16 | `model_version` is the integer 1 or 2 (observability); the SRE model has none, so any `model_version` in an SRE file is refused | Model versions |
| M17 | Every version 2 dimension carries the id of its number; version 1 and SRE carry none | Model versions |
| M18 | `na_criteria` only in version 2; each item names the dimension, criterion, reason and `agreed_by` | 5 N/A |
| M19 | A `na_criteria` item names a dimension the file lists (any status). List the dimension and keep the exclusion: an agreed exclusion records a client decision and is not dropped silently. Warning W04 until 0.22.0 | 5 N/A |
| P01 | `--pair`: an overlap topic is scored in both files (except releases, scored in both) | combined format |
| P02 | `--pair`: `refers_to` points at a dimension not scored in the other file, or not in its version | combined format |
| P03 | `--pair`: a dimension of an overlap topic refers to anything but the topic's counterpart in the paired version | combined format |
| W01 | Warning: N/A without `agreed_by` outside an optional dimension (observability 14 and 15; version 1: 12) | 5 the client agrees |
| W02 | Warning: an observability file of model version 1 | Model versions |
| W03 | Warning (`--pair`): an SRE file refers to observability by number, not id | Model versions |
| W04 | Retired in 0.23.0: now M19, an error. The code is not reused | 5 N/A |

## Output

From the worked example's profile (`example/maturity.yml`), after the line
`**Model:** observability, version 2` and the scope:

| Dimension | Level | Coverage | Evidence | Confidence |
|---|---|---|---|---|
| 1 Business-function model | 2 | journeys listed, no functions | product wiki; interviews | medium |
| 2 Telemetry coverage | not scored | extract only | — | — |
| 4 Error semantics | 2 (partial 3) | classified on C1 only | `slots` and `payments` error handlers | high |
| 6 Business outcome data | 2 | outcomes reconstructable from the orders database by hand | ad-hoc query | high |
| 7 SLOs | 1 | none | SLO list, empty; no SLO in contracts or wiki | high |
| 8 Alert quality | 2 | per-service 5xx alerts, no owners | alert export | high |

(Rows for the other not-scored dimensions omitted here.) Below the table:

- **Left out as N/A:** 14 Operational analytics — client does not intend to use it this year
- **Criteria N/A:** the `na_criteria`, if any
- **Distribution:** 1 dimension at 1, 4 at 2, 8 not scored
- **Block the next step:** the dimensions marked `blocks_next_step`, or "none marked" — the
  tool does not choose them
- **What moves the score fastest:** the `moves_fastest` list, if given

Tests: `tools/tests/test_maturity.sh` (the worked example passes; one fixture per rule fails; versions, migration, SRE and pair fixtures).
The fixtures test the file's structure and rules, not whether the evidence named holds the
level: that is the reviewer's reading against the model.
