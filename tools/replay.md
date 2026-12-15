# Replay

`tools/replay.py` will replay a confirmed stage 4 under a new harness version and compare the
result with the confirmed findings ([backlog](../backlog.md) 33, in progress). A replay
processes client data, so every subcommand that does starts with the retention check below.
This version has that check and `snapshot`: the boundary checks, then the snapshot, the reference
and the manifest.

```
tools/replay.py retention [--repo DIR] [--decisions FILE] [--store PATH]
tools/replay.py snapshot --input-commit A --reference-commit B --reason-input TEXT
                         --reason-reference TEXT [--supplied IDS] [--repo DIR] [--decisions FILE]
                         [--state PATH]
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
The person gives a reason for each. It runs the retention check (`require_retention()`, with
`--repo` and `--decisions` as for `retention`), then checks the boundaries, and only then reads
the files and writes ([Snapshot](#snapshot)).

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
shallow clone or `info/grafts`, a missing commit, a state file that is in a commit's tree but
whose object cannot be read, or any git read that fails refuses (RB12); absence of the state
file is decided from the commit's tree (`git ls-tree`), never from a failed read; a
side commit whose parent has no readable state refuses (RB06); and a merged side branch whose root
commit already holds a state file, an unrelated history, refuses (RB13). Replace refs are
ignored: the commits are read as stored.

When they hold, it prints `boundaries hold:`, both commits in full with their reasons, and each
check that held, and goes on to the snapshot. The reasons are recorded beside the checks, never instead of them;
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

A boundary refusal stops `snapshot` before any file is read: exit 1, one line per reason
(`where: RULE message`, on standard error, where is `snapshot` or `STATE@commit`); 2 on a usage
error. Every reason found is reported; the path is walked only when the input is on the
reference's first-parent history.

## Snapshot

When the retention check and the boundaries hold, `snapshot` reads both commits with git
(`ls-tree` and `cat-file`, replace refs ignored, every exit status checked). Nothing is checked
out and no file of the working tree is read. It sorts each file of the input commit into an
artifact class ([planning/replay](../planning/replay/03-architecture.md), "Snapshot and
reference"), checks both trees and the place it writes to, and only then writes.

### Artifact classes

The kit keeps no machine-readable list of what each stage writes. `replay.py` names it in one
table per assessment type (`LAYOUTS`), chosen in one place (`layout()`), read from the kit's own
files. `test_replay_snapshot.sh` checks it both ways: each entry against the file it comes from,
and each path a stage 1 to 4 prompt names under Output against the table. Paths are the
engagement's own, from the repository root; "work folder" is the state file's folder
(`assessment/` by default, or that of `--state`).

| Class | Which files, at the input commit | Read from | Where it goes |
|---|---|---|---|
| `stage_4_work` | `stage-4-notes.md`, `progress/stage-4.md`, `reviews/stage-4-*` in the work folder, and any file stage 4's reviews name in the state file | `stage-4-findings.md` "Output", `rules/progress-log.md`, `templates/engagement-state.yml` | nowhere: at the input it refuses (RS04) |
| `supplied_finding` | `findings/F-NNN.md` in the work folder, each declared by `--supplied` | `stage-4-findings.md`, "Inputs" and "Output" | snapshot, marked supplied |
| `state` | the state file | `--state` | snapshot |
| `register` | `facts.md` and the decision register (`decisions.md`, or `--decisions`: a file or folder inside the repository) at the root; `owner-questions.md` in the work folder | `tools/agent/init-engagement.sh`, its defaults | snapshot |
| `confirmed_output` | `inventory.md`, `scan.md`, `exports/` (stage 1); `spec/observability-spec.yml`, `stage-2-notes.md` (stage 2); `stage-3-gap.md` (stage 3), in the work folder | the numbered items under "Output" in `tools/agent/stage-1-inventory.md`, `stage-2-target-model.md`, `stage-3-gap.md` | snapshot |
| `process_record` | the other files under `progress/` and `reviews/`: the logs and reviews of stages 1 to 3 | the same | nowhere, listed in the manifest |
| `not_an_input` | anything else: a README, the kickoff note, captures, a later stage's files, `replay/` | | nowhere, listed in the manifest |
| `reference_finding` | `findings/F-NNN.md` in the work folder **at the reference commit**, with the verdicts the person set | `stage-4-findings.md`, "Output" | reference |

The order of the table is the order a file is tried in. Stage 4's work and the findings folder
come first, so no configurable path (`--decisions`, `--state`) can take a stage 4 output out of
RS04 or a finding out of the supplied rules. A file under `findings/` that is not named
`F-NNN.md` refuses (RS19), at the input and at the reference: it would otherwise be neither a
finding nor visibly left out.

The progress logs and reviews of stages 1 to 3 are not stage 4's inputs (its prompt does not
list them) and carry reviewers' text, so they are left out, as is the risk register, which the
architecture does not list among stage 4's inputs. "Left out" is a class the manifest lists; a
required file that is missing is a refusal (RS13), never left out.

**Assessment types.** Only the observability type has a table. A state file whose `assessment`
field names another type, or a state file in an `sre/` folder, refuses (RS20) until that type's
table is added. A facts ledger at another path than `facts.md` is not supported either: it is
missing at the input (RS13), and the refusal says so.

### Supplied findings

A finding at the input is supplied only when the person declares it: `--supplied F-001,F-002`,
or `--supplied none`. Presence is not authorship: an earlier stage 4 run can leave its findings
behind with the state reset and its notes removed. The declaration is required whenever findings
are at the input (RS14), and:

- a finding at the input that is not declared refuses, named (RS14);
- a declared id that is not at the input refuses (RS15);
- a declared finding whose file was changed, on the input's first-parent history, by a commit
  where stage 4's status was not `not_started` refuses, naming the commit (RS16). Stage 4's
  state is read both before the change (the commit's first parent) and after it (the commit),
  so a commit that resets stage 4 and adds the finding at once is seen. The state is read with
  the boundary checks' reader; a commit whose tree has no state file at all comes before the
  engagement's stages, and a state that cannot be read refuses, a state file in the tree whose
  object is missing included: a missing object is never taken for "stage 4 had not begun".

The declaration is recorded in the manifest beside the input's reason, and each reference
finding carries `supplied: true` or `false` from it. Later steps read supplied status from the
manifest and the finding's original id, never from its group.

### Checks before writing

- **The late boundary.** A `stage_4_work` file at the input means the input was named after
  stage 4 began drafting, and refuses, naming the file (RS04). Stage 4's record in the state
  file at the input must also show no drafting: status `not_started`, no `harness` or `agent`,
  no review (RS05). The boundary checks read the status only; this is where an input such as
  the fixture's `stage4-draft` stops.
- **Required files.** The state file, the facts ledger and the owner questions must each be a
  regular file at exactly their path at the input commit (RS13): a folder of that name, with
  files below it, is not the file. The decision register is such a file too, or, when it is a
  folder of records, a folder holding at least one file that enters the snapshot as a register.
  A register that exists only in the working tree is not enough: the snapshot is read from the
  commit.
- **The trees.** Every entry of both trees, wherever it is: a path that is absolute, has an
  empty, `.` or `..` component, a `.git` component in any case, a control character (DEL
  included) or a backslash, or is not valid Unicode refuses (RS01); a symbolic link refuses (RS02), and
  is never followed; a submodule refuses (RS03), since its files are not in this history. The
  tool does not decide which link is harmless: a link outside every class refuses too.
- **Clashes.** Two paths to be written, or their folders, that differ only in case or Unicode
  form refuse (RS06): one would overwrite the other in a store on such a filesystem.
- **Where it writes.** The store must be an existing folder (RS08): the approved store is made
  as the leave names it, never by the tool. `replay/` in the repository must be a real folder,
  checked with `lstat`, not a symbolic link (RS17), so the manifest is never published outside
  the repository; the folders it builds in the store are checked the same way as they are made.

### What is written, and how

```
STORE/stage-4/snapshot/    the snapshot classes, at the engagement's own paths (assessment/,
                           the registers at the root), each file read-only
STORE/stage-4/reference/   the reference findings, at their own paths; never inside snapshot/
ROOT/replay/manifest.yml   the manifest; nothing else is written in the engagement repository
```

The reference sits beside the snapshot, not in it: a workspace is built from `snapshot/` alone,
so nothing under it can reach the reference (FR5). Nothing from the store is written in the
engagement repository, and the store is never inside it (RT11).

**Publication in two steps.** The store and the repository are two places, so no single
operation publishes both. The snapshot is published in two steps, each to a name this
invocation made itself:

1. The stage-4 folder is built under a fresh temporary name in the store (`.stage-4.*.partial`,
   made by `mkdtemp`), with a marker `stage-4/.incomplete` written first, and renamed into place.
2. The manifest is written to a fresh temporary file in `replay/` (`.manifest.*.partial`, made by
   `mkstemp`) and hard-linked to `replay/manifest.yml`, which never replaces a file. Then the
   marker is removed.

If a step fails, the tool removes what this invocation made, and only that, and refuses with
RS12. When something it made cannot be removed, RS12 names each path left behind, for the person
to delete under the leave. When nothing is left, it says that what it had written is removed.

An interruption between the steps (a crash, a killed process) leaves the marker in place, or one
half without the other, or a temporary file. The next `snapshot` refuses such an incomplete
publication (RS18) and names what to delete; story 2.3's `verify` reads the same signs. A
complete snapshot refuses a second one: the store's `stage-4/` (RS09) and the manifest (RS10)
each refuse on their own. What was written once is what verify, eligibility and every run read.
To write another, the person deletes both, under the leave.

### The manifest

Schema: [replay-manifest.schema.yml](../schemas/replay-manifest.schema.yml). It holds paths,
classes, `sha256` hashes and commits, never a file's content:

```yaml
manifest: 1                       # the version of this form
stage: 4
assessment: observability         # the table that sorted the files
written_on: '2027-06-15'          # UTC
decision_ref: D-14                # the leave, from replay/retention.yml
state: assessment/engagement-state.yml
input: {commit: 18b4fce…, reason: the last commit before stage 4 began drafting, supplied: [F-001, F-002]}
reference: {commit: 8d57713…, reason: the confirmation that closed that run}
checks:                           # the checks that held: RB, then RS
  - {rule: RB05, held: "the input … is on the first-parent history of the reference …"}
snapshot:
  folder: stage-4/snapshot        # from the store
  files:
    - {path: assessment/findings/F-001.md, class: supplied_finding, id: F-001, sha256: …, commit: 18b4fce…}
reference_findings:
  folder: stage-4/reference
  files:
    - {path: assessment/findings/F-003.md, class: reference_finding, id: F-003, supplied: false, sha256: …, commit: 8d57713…}
left_out:                         # the other files at the input, by path only
  - {path: assessment/reviews/stage-1-round-1.md, class: process_record}
```

Every file at the input is listed exactly once, in `snapshot` or `left_out`, and every finding
at the reference once, in `reference_findings`. The commit of each file is the one it was read
from. The reference files are listed with their hashes: the reference is a stored file like the
snapshot, and verify (story 2.3, FR6) must find a missing, changed or extra file under
`reference/` as well, without the source repository, since eligibility and grouping read it. A
path and a hash give an agent nothing to read (FR5), and the manifest is never placed in a
workspace.

| ID | Refuses when |
|---|---|
| RS01 | A path in either tree is unsafe: absolute, an empty, `.` or `..` component, `.git` in any case, a control character (DEL included), a backslash, or not valid Unicode |
| RS02 | Either tree holds a symbolic link, anywhere |
| RS03 | Either tree holds a submodule |
| RS04 | A stage 4 output (report, progress log, review) is at the input: the boundary is late; each file is named |
| RS05 | At the input, stage 4's record in the state file shows its drafting had begun: a status other than `not_started`, `harness` or `agent` set, or a review |
| RS06 | Two paths to be written differ only in case or Unicode form |
| RS07 | `--decisions` names a register outside the engagement repository, which cannot be read at the input commit |
| RS08 | The store is not an existing folder |
| RS09 | The store already holds `stage-4/`: a snapshot is written once |
| RS10 | `replay/manifest.yml` already exists |
| RS11 | A tree or a file cannot be read at its commit, or a tree entry is not a file |
| RS12 | Writing failed: what this invocation made is removed, or each path that could not be is named |
| RS13 | The state file, the facts ledger or the owner questions is not a regular file at exactly its path at the input commit; or the decision register is neither such a file nor a folder holding a file that enters the snapshot as a register |
| RS14 | Findings are at the input and `--supplied` is not given, or a finding at the input is not declared |
| RS15 | A finding named by `--supplied` is not at the input |
| RS16 | A finding named by `--supplied` was changed by a commit where stage 4 had begun before or after it (or whose state there cannot be read) |
| RS17 | `replay/`, or a folder built in the store, is a symbolic link or not a folder |
| RS18 | An earlier snapshot was left incomplete: the marker, one half without the other, or a temporary file; each path to delete is named |
| RS19 | A file under `findings/`, at the input or the reference, is not named `F-NNN.md` |
| RS20 | The assessment type has no table in this version (SRE) |

Every reason found is reported. The retention check runs first and the boundary checks second;
either refusing stops `snapshot` before a file is read or the store is looked at, so a past
`delete_by` refuses with RT09 alone even when a snapshot exists. Exit 0 when the snapshot is
written (it prints the checks that held, the counts by class, the supplied ids and the
manifest's path), 1 refused, 2 on a usage error (a malformed `--supplied` among them).
