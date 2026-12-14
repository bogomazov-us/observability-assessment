# Replay

`tools/replay.py` will replay a confirmed stage 4 under a new harness version and compare the
result with the confirmed findings ([backlog](../backlog.md) 33, in progress). A replay
processes client data, so every subcommand that does starts with the retention check below.
This version has that check and the boundary checks of `snapshot`; it writes no snapshot yet.

```
tools/replay.py retention [--repo DIR] [--decisions FILE] [--store PATH]
tools/replay.py snapshot --input-commit A --reference-commit B --reason-input TEXT
                         --reason-reference TEXT [--repo DIR] [--decisions FILE] [--state PATH]
```

`retention` finds the engagement repository that holds `DIR` (default: the current folder): its
root is git's top level (`git rev-parse --show-toplevel`), not `DIR` itself. It reads
`replay/retention.yml` there and exits 0 when the record holds, 1 with one line per reason when
it does not (`file: RULE message`, on standard error), 2 on a usage error. `--decisions` is the
decision register, `decisions.md` at the root by default. `--store` is the store a command is
about to use: it must be the recorded one. Needs git, Python 3.10+ and PyYAML; no network.

## The record

The client's written leave is recorded as a decision of the register first; the record repeats
its fields, each once:

```yaml
decision_ref: D-14            # exactly one decision of the register
store: /srv/replay-store/engagement-x   # the approved store, as the leave names it
environment: isolated runner, no client credentials
model_provider: the provider the leave names
responsible: the engagement lead
data_categories: [evidence exports, scan report, findings, transcripts]
delete_by: 2027-08-31         # the last day, inclusive, read in UTC
withdrawn_ref: null           # a later decision that withdraws the leave
assessments: [observability, sre]   # the types the leave covers; absent: observability only
cross_type_context: false     # the leave covers the other type's shared context; absent: false
```

**The types the leave covers** (D13). `assessments` is a non-empty list of `observability` and/or
`sre`, each once, written from the leave like every other field. A record without it, written
before the field existed, covers observability only. A field present but empty, null, not a list,
or with an unknown or repeated type refuses (RT04); the types are written in lower case. Before
adding a type, check that the leave's data categories cover that type's data (for SRE: the
incident, paging, deploy and backup exports).

`cross_type_context` is `true` or `false`; absent, false. A combined engagement's snapshot of one
type copies the other type's findings as context and reads its state file for provenance; the
person sets it true only when the leave's data categories cover those findings and that state
metadata. It never authorizes a replay of the other type. Shared context is covered when
`assessments` lists both types or `cross_type_context` is true. Any other value, null, the text
`"true"` or a malformed `!!bool maybe` included, refuses (RT04). Write `true` or `false`: the
record is read as YAML 1.1, so `yes`, `on`, `no` and `off` are read as booleans too and pass.

Schema: [replay-retention.schema.yml](../schemas/replay-retention.schema.yml). The schema checks
the form; the tool is the authority. The schema cannot see a key given twice (a YAML reader keeps
the last one), and it reads only ASCII square brackets as a placeholder; the tool refuses both.

**A value its YAML tag cannot hold** (`!!bool maybe`, `!!timestamp D-14`, `!!null D-15`, or an
untagged `2027-13-01`, which YAML reads as a timestamp) is never repaired into text, a boolean or
null: the field that holds it, anywhere in a list, refuses (RT04), and a key written that way is
not a field (RT05). Repairing a value YAML cannot construct must never turn malformed leave into a
valid permission: `assessments: [!!bool sre]` covers no type, and `withdrawn_ref: !!null D-15`
does not clear a withdrawal. A tag that fits its value (`!!null null`, `!!bool true`) reads as
usual.

`decision_ref` is resolved with the register rules of [stagegate.py](stagegate.md) (the same
code): an id listed twice names no decision, whatever its Decided by cells. The tool does not
read the decision's wording: whether the fields reflect the client's real permission is the
person's responsibility. For the same reason a withdrawal in the register alone does not stop a
replay: `withdrawn_ref` does, which the withdrawal command writes.

**The store** is one path: the recorded text with symbolic links and `..` resolved once. That
canonical path is compared with the repository root and with `--store`, and the check returns it
to the command, which uses it from then on. The store and the repository must not overlap either
way: the store inside the repository, or the repository inside the store. A leave that names git
history as the store is not supported in this version.

## The shared check

Every subcommand that processes client data calls `require_retention()` first, and a refusal
stops it; there is no override. It returns the record, the repository root and the canonical
store, with the types the leave covers (`assessments`) and whether it covers shared context
(`shared_context`). `check_retention(..., processing=False)` leaves out RT09 and RT10 for the
commands that must stay possible after expiry or withdrawal (stopping a run, checking a purge).

The check takes the command's assessment type: `require_retention(..., assessment=TYPE)` and
`check_retention(..., assessment=TYPE)` refuse with RT15 when the leave does not cover it, so a
leave for observability alone never authorizes SRE processing. `require_retention()` checks
observability unless told otherwise, the type of a command without `--assessment`: `snapshot`
covers observability only in this version, and so needs a leave that covers it. A command that
takes `--assessment` (story 2.5) passes the type it was given. `retention` itself checks no type
(`assessment=None`) and names the types covered. The type is never checked with
`processing=False`: stopping and deleting stay available for both types whatever the list says.

It does not leave out the other rules: a missing or damaged record still refuses. Stopping and
deleting must not depend on the record being sound, so story 1.2 makes `stop` and `purge-check`
work when the retention record is missing or malformed too, rather than calling this check.

"Today" is the UTC date of the clock. The command line and the environment cannot change it;
only a caller in Python can pass another day, which is how the tests fix one.

## Rules

| ID | Refuses when |
|---|---|
| RT01 | There is no `replay/retention.yml`, or it cannot be read |
| RT02 | The record is not YAML, or not a mapping |
| RT03 | A field is missing or empty (`withdrawn_ref` is present, with null) |
| RT04 | A field is malformed: text fields not text or a template placeholder, `data_categories` not a list of text, `delete_by` not exactly `YYYY-MM-DD` and a real date (a time, a week date or any other form is not), `withdrawn_ref` neither null nor text, `assessments` present but empty, null, not a list, or with an unknown or repeated type, `cross_type_context` present but not `true` or `false`; any field holding a value its YAML tag cannot hold |
| RT05 | The record has a field other than the eight above, `assessments` and `cross_type_context`; a key written with a tag it cannot hold (`!!bool assessments`) is such a field |
| RT06 | The register cannot be read, or has no table with ID and Decided by |
| RT07 | `decision_ref` is not in the register |
| RT08 | `decision_ref` is in the register more than once |
| RT09 | Today (UTC) is after `delete_by`; on `delete_by` itself the check passes |
| RT10 | `withdrawn_ref` names a decision: the leave is withdrawn |
| RT11 | `store` is not an absolute path, or, resolved, overlaps the repository root (either inside the other) |
| RT12 | `--store` (the store a command uses), resolved, is not the recorded store, resolved |
| RT13 | A key is given twice in one mapping, or a merge key (`<<`) is used: a later value would replace an earlier one unseen |
| RT14 | `DIR` is not inside a git repository, so the root cannot be found |
| RT15 | A command that processes one assessment type's data runs for a type the leave does not cover: not in `assessments`, or not observability for a record without it |

Every reason found is reported, not only the first; RT01, RT02, RT13 and RT14 stop the check
before the fields are read.

## Boundaries

`snapshot` names the two commits a replay of stage 4 is read from ([planning/replay](../planning/replay/03-architecture.md),
"Snapshot and reference"): the **input commit**, the last before the original stage 4 began
drafting, and the **reference commit**, the confirmation that closed that same run of the stage.
The person gives a reason for each. This version runs the retention check (`require_retention()`,
with `--repo` and `--decisions` as for `retention`), then checks the boundaries, and writes
nothing: writing the snapshot, the reference and the manifest is the next story.

The state file (`assessment/engagement-state.yml` from the root, or `--state`) is read at each
commit with `git show`, never from the working tree, and with the readers of
[stagegate.py](stagegate.md) (the same code). A value YAML cannot construct (a date such as
`2027-13-01`) is a state that cannot be read. Where a stage must be confirmed, the status must be
`confirmed` and each confirmation field (`confirmed_by`, `confirmed_on`, `decision_ref`) filled:
the test `stagegate.py check` applies to the previous stage. That is a check of the fields'
presence, not the gate's lint of the whole state file, which this check does not run. Where a
confirmation refuses (stage 4 at the input, or between the commits), status `confirmed` alone
counts. The checks:

1. The input is on the reference's **first-parent history**: following each commit's first
   parent from the reference reaches the input. Ancestry alone is not enough: an input on a side
   branch merged into the main line is an ancestor of the reference, but not a state the main
   line was in.
2. At the input, stages 1 to 3 are confirmed and stage 4 is not.
3. At the reference, stage 4 is confirmed.
4. On the first-parent path between them, no commit has stage 4 confirmed. Comparing the two ends
   cannot see a confirmation that was re-opened in between; the walk can. The reference is the
   first confirmation after the input, so both belong to one run of the stage.
5. No merge on that path, the reference included, brings a side branch on which stage 4's record
   changes at any commit, compared with each of its parents. The whole record counts, not only
   the status: a side branch that keeps stage 4 confirmed but brings another run's
   `decision_ref` or `confirmed_on` refuses too. Which run such a reference closes is ambiguous,
   so it refuses; a merge whose side branches leave stage 4's record alone passes, octopus,
   nested and criss-cross merges included. A field written as null where it was absent is a
   change.
6. No merge on that path brings a side commit, or a side parent, where stage 4 is already
   confirmed. A side branch on which nothing changes can still carry an earlier run's
   confirmation into the reference; the reference must confirm stage 4 itself, on the
   first-parent line, where the commit before it has stage 4 unconfirmed.

The walk needs the whole history. A change it cannot establish is not taken for no change: a
shallow clone or `info/grafts`, a missing commit, or any git read that fails refuses (RB12); a
side commit whose parent has no readable state refuses (RB06); and a merged side branch whose root
commit already holds a state file, an unrelated history, refuses (RB13). Replace refs are
ignored: the commits are read as stored.

When they hold, it prints `boundaries hold:`, both commits in full with their reasons, and each
check that held, and exits 0. The reasons are recorded beside the checks, never instead of them;
a reason does not excuse a refusal. `check_boundaries()` returns the same as a structure (the
root, both commits, the reasons, the path, the merges read, the checks) for the snapshot to be
written from.

These checks read the status only. An input where stage 4 is `draft` passes, with or without
stage 4 outputs: stage 4 is not confirmed there. Whether drafting had begun at the input (D4: the
input is the last commit before it did) is decided by the snapshot's check file by file (story
2.2), which refuses an input where a stage 4 output exists and names the file.

| ID | Refuses when |
|---|---|
| RB01 | `--reason-input` or `--reason-reference` is missing, blank or a template placeholder |
| RB02 | A commit cannot be resolved in the engagement repository (a revision starting with `-` is never passed to git) |
| RB03 | The commits are unrelated: neither is an ancestor of the other |
| RB04 | The reference is not after the input: the commits are reversed, or the same |
| RB05 | The input is an ancestor of the reference, but not on its first-parent history |
| RB06 | The state file cannot be read at the input, the reference, a commit between them, a commit of a merged side branch or a parent of one: absent, not YAML (a value YAML cannot construct included) or its stages malformed |
| RB07 | At the input, a stage 1 to 3 is not confirmed, or is marked confirmed with a confirmation field empty |
| RB08 | At the input, stage 4 is confirmed |
| RB09 | At the reference, stage 4 is not confirmed, or is marked confirmed with a confirmation field empty |
| RB10 | Stage 4 is confirmed at a commit on the first-parent path between the input and the reference |
| RB11 | A merge on that path brings a side branch on which stage 4's record changes (any field, not only the status) |
| RB12 | The history cannot be read whole: a shallow clone, `info/grafts`, a missing commit or a failed git read |
| RB13 | A merge on that path brings an unrelated history: a side branch whose root commit holds a state file |
| RB14 | A merge on that path brings a side commit or side parent where stage 4 is already confirmed: a confirmation inherited, not made on the first-parent line |

Exit 0 when the boundaries hold, 1 refused (one line per reason, `where: RULE message`, on
standard error, where is `snapshot` or `STATE@commit`), 2 on a usage error. Every reason found
is reported; the path is walked only when the input is on the reference's first-parent history.
