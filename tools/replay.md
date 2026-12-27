# Replay

Use `tools/replay.py` to [replay a confirmed stage 4](../method/agent-replay.md).
Commands that process client data first check the engagement's retention record.
Use `--assessment` to select one type (default observability). Even in a combined
engagement, prepare, launch, collect, group and report each type separately.
See [Runner lifecycle](#runner-lifecycle) for the required site adapter.
[Stop and deletion checks](#withdrawal-and-deletion) remain available after permission ends.

```
tools/replay.py retention [--repo DIR] [--decisions FILE] [--store PATH]
tools/replay.py checkpoint [--assessment observability|sre] [--repo DIR]
                           [--decisions FILE] [--state PATH] [--facts PATH]
tools/replay.py snapshot [--assessment observability|sre] --input-commit A --reference-commit B
                         --reason-input TEXT --reason-reference TEXT [--supplied IDS] [--repo DIR]
                         [--decisions FILE] [--state PATH] [--facts PATH]
tools/replay.py verify [--assessment observability|sre] [--repo DIR] [--decisions FILE]
tools/replay.py eligibility [--assessment observability|sre] [--repo DIR] [--decisions FILE]
tools/replay.py prepare [--assessment observability|sre] [--repo DIR] [--decisions FILE]
                        [--arm baseline|candidate --kit-commit C --runner DIR [--kit DIR]]
tools/replay.py launch ARM-N --attest-model-only [--assessment observability|sre] [--repo DIR] [--decisions FILE] [--kit DIR]
tools/replay.py collect ARM-N [--assessment observability|sre] [--repo DIR] [--decisions FILE] [--kit DIR]
tools/replay.py group [--assessment observability|sre] [--repo DIR] [--decisions FILE]
tools/replay.py report [--assessment observability|sre] [--repo DIR] [--decisions FILE]
tools/replay.py stop [--repo DIR]
tools/replay.py withdraw D-NN [--repo DIR] [--decisions FILE]
tools/replay.py reauthorize D-NN [--repo DIR] [--decisions FILE]
tools/replay.py purge-check [--repo DIR] [--attest TEXT]... [--resolved PATH]... [--confirm --attested-by NAME]
```

`retention` finds the engagement repository that holds `DIR` (default: the current folder): its
root is git's top level (`git rev-parse --show-toplevel`), not `DIR` itself. It reads
`replay/retention.yml` there and exits 0 when the record holds, 1 with one line per reason when
it does not (`file: RULE message`, on standard error), 2 on a usage error. `--decisions` is the
decision register, `decisions.md` at the root by default. `--store` is the store a command is
about to use: it must be the recorded one. Needs git, Python 3.10+ and PyYAML; no network.

## Checkpoint

For the original assessment, opt into the [operator checklist](../method/agent-replay.md#before-the-original-stage-4)
with `tools/agent/prompt.sh [--assessment sre] --replay DIR 4`. It runs `checkpoint`
before printing the prompt. Ordinary prompt assembly and isolated Replay runs are
unchanged. For custom paths, pass `--state PATH`, `--facts PATH` and
`--decisions FILE` as needed between `--replay DIR` and `4`, as for `snapshot`.

After checking permission, the tool reads HEAD, verifies the stage gate against the
committed register and applies the snapshot input checks, including RS04 and RS05.
A combined assessment requires permission for both types and both states to pass. The index
and working tree must be clean, including untracked files and ignored stage 4
outputs. Keep the repository exclusive during the check and handoff.

The only new file is `replay-checkpoint.yml` in the worktree’s local Git directory
(`git rev-parse --absolute-git-dir`), outside the index. Under `scopes`, each assessment
has its own `state`, full `commit` and `tree`. Repeating the
command checks again and preserves an identical record. A different record blocks
the start. The checkpoint grants no additional permission. Later snapshot checks,
including supplied finding declarations or attribution and reference history, still apply.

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
observability unless told otherwise, the type of a command without `--assessment`. `snapshot`
takes `--assessment` and passes the type it was given, before the boundaries are read. `retention` itself checks no type
(`assessment=None`) and names the types covered. The type is never checked with
`processing=False`: stopping and deleting stay available for both types whatever the list says.

It does not leave out the other rules: a missing or damaged record still refuses. Stopping and
deleting must not depend on the record being sound, so `purge-check` (story 1.2a) does not call
this check: it works from the deletion inventory with the record missing or malformed too, and
`stop` uses the two ledgers independently of the record.

**The deletion inventory** is read by the processing check too (story 1.2a): a withdrawal or a
purge it records for the record's `decision_ref`, or for a leave the store's data passed through
to reach it, refuses (RT16), whatever the record says, so a copy of the record restored from
before the withdrawal (`withdrawn_ref: null`) never authorizes processing again. An inventory
that cannot be read or is not whole, that does not continue the copy committed at HEAD, or that
is missing while a manifest is there or HEAD holds one, refuses (RT17), never taken for an empty
one. Retained data is bound to its leave (RT18): the store's entries in the inventory (those not
purged) must lead to the record's `decision_ref`, directly or through recorded transitions
(`reauthorize`), and with a manifest there one must exist. `processing=False` leaves all three out. What this guarantees, and what it
cannot: [What the inventory guarantees](#what-the-inventory-guarantees).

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
| RT16 | The deletion inventory records a withdrawal of the record's `decision_ref`, or a purge of its data (story 1.2a): a stale copy of the record never authorizes processing again |
| RT17 | `replay/inventory.yml` cannot be read (a symbolic link, `replay/` one, not a regular file, not YAML, a key twice) or is not a whole inventory (RI01 to RI03 name why); it does not continue the copy committed at HEAD (an entry removed or changed), or whether it does cannot be checked; or it is missing while HEAD holds one, or while a manifest is there (replay activity known; a retention record alone is not) |
| RT18 | Retained data is not bound to the leave: a manifest is there and the inventory has no entry of the record's store (data from before the inventory: fresh engagements only), or an entry of the store not purged that does not lead to the record's `decision_ref` through the recorded transitions (the record repointed to another decision, or a transition not completed); and, for a consumer of the snapshot (`verify_store()`), the manifest's leave has no entry of the store, is purged, does not lead to the record's leave, its entry was recorded after the manifest's `written_on`, or the store is on another device than that entry records |

Every reason found is reported, not only the first; RT01, RT02, RT13 and RT14 stop the check
before the fields are read.

## Boundaries

`snapshot` names the two commits a replay of stage 4 is read from ([planning/replay](../planning/replay/03-architecture.md),
"Snapshot and reference"): the **input commit**, the last before the original stage 4 began
drafting, and the **reference commit**, the confirmation that closed that same run of the stage.
The person gives a reason for each. It runs the retention check (`require_retention()`, with
`--repo` and `--decisions` as for `retention`), then checks the boundaries, and only then reads
the files and writes ([Snapshot](#snapshot)).

The state file is the type's (`assessment/engagement-state.yml` for observability,
`assessment/sre/engagement-state.yml` for SRE, from the root, or `--state`). Only that file is read
by these checks, at each commit with `git show`, never from the working tree, and with the readers of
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
table per assessment type (`LAYOUTS`), chosen in one place (`check_layout()`), read from the kit's
own files. `test_replay_snapshot.sh` checks both tables both ways: each entry against the file it
comes from, and each path a stage 1 to 4 prompt names under Output against the table, and the SRE
entries against the SRE path table of [setup.md](agent/setup.md#artifact-paths). Paths are the
engagement's own, from the repository root. The **type folder** is the state file's folder; the
**working folder** is the one that holds `findings/` and `owner-questions.md`. For observability
they are one folder (`assessment/`); for SRE the type folder is `sre/` under the working folder.

**Choosing the type.** `--assessment` chooses (default `observability`) and the state file
verifies: its `assessment` field (absent means observability, as `stagegate.py` reads it) must
name the chosen type at the input and at the reference (RS21). An SRE state file sits in a folder
named `sre`, whose parent is the working folder; an observability one does not (RS22). The
default `--state` follows the type. RS20 is kept for a type with no table, which the command line
cannot name.

| Class | Observability, from the working folder | SRE, from the working folder | Where it goes |
|---|---|---|---|
| `stage_4_work` | `stage-4-notes.md`, `progress/stage-4.md`, `reviews/stage-4-*`, and any file stage 4's reviews name in the state file | `sre/stage-4-notes.md`, `sre/progress/stage-4.md`, `sre/reviews/stage-4-*`, and any file SRE stage 4's reviews name | nowhere: at the input it refuses (RS04) |
| `supplied_finding` | `findings/F-NNN.md`: declared by `--supplied` in an engagement of one type; this type's provenance in a combined one | the same | snapshot, marked supplied |
| `context_finding` | combined only: a finding at the input the other type's stage 4 produced, or a person attributed to it | the same | snapshot, never supplied, never in the reference |
| `unattributed_finding` | combined only: at the input, a finding a person attributed `unresolved`; new at the reference, one the history leaves unattributed | the same | snapshot (input) or reference (new at the reference) |
| `state` | the state file | `sre/engagement-state.yml` | snapshot |
| `facts_ledger` | custom `--facts` path only | the same file, shared | snapshot |
| `register` | `facts.md` and the decision register (`decisions.md`, or `--decisions`) at the root; `owner-questions.md` | the same files, shared | snapshot |
| `confirmed_output` | `inventory.md`, `scan.md`, `exports/` (stage 1); `spec/observability-spec.yml`, `stage-2-notes.md` (2); `stage-3-gap.md` (3) | `sre/inventory.md`, `sre/service-catalogue.md`, `sre/baseline.md`, `sre/exports/` (1); `sre/targets/`, `sre/target-model.md` and the catalogue's tiers (2); `sre/stage-3-gap.md` (3) | snapshot |
| `process_record` | the other files under `progress/` and `reviews/` | the other files under `sre/progress/` and `sre/reviews/` | nowhere, listed in the manifest |
| `other_type` | combined only: everything under `sre/`, and the files the SRE state names in its reviews; at the reference, a finding SRE stage 4 produced | combined only: the observability state file, outputs, stage 4 work, progress logs and reviews, and the files its state names; at the reference, a finding observability stage 4 produced | nowhere, listed in the manifest |
| `not_an_input` | anything else: a README, the kickoff note, captures, a later stage's files, `replay/` | anything else (`sre/maturity.yml`, the kick-off note) | nowhere, listed in the manifest |
| `reference_finding` | a finding at the reference this type's stage 4 produced, or a supplied one's reference version | the same | reference |

The observability entries come from the numbered items under "Output" in
`tools/agent/stage-1-inventory.md`, `stage-2-target-model.md` and `stage-3-gap.md`; the SRE ones
from `sre/agent/stage-1-inventory.md` to `stage-3-gap.md` and the SRE path table. Stage 4's work
comes from each type's `stage-4-findings.md` "Output", `rules/progress-log.md` and
`templates/engagement-state.yml`; the registers' places from `tools/agent/init-engagement.sh`.

The order of the table is the order a file is tried in. The review files this type's state names
for stage 4 come first, then the findings folder: no review entry of the other type and no
configurable path takes a file out of it. A review file the other type's state names comes
next: explicit ownership wins over the patterns, so an SRE review at a path the observability
stage 4 pattern matches is `other_type`, not RS04, but never over a protected file: a review
entry that names a file under `findings/`, a state file, a register or a confirmed output of
either type's layout refuses (RS23). This
type's stage 4 patterns and the other type's files come next, so no configurable path
(`--decisions`, `--facts`, `--state`) can take a stage 4 output out of RS04 or the other type's file into
the snapshot: a `--decisions` that is, or holds, one of the other type's files refuses (RS28). A
file under `findings/` that is not named `F-NNN.md` refuses (RS19), at the input and at the
reference. The only exception is an empty regular `findings/.gitkeep`. It stays out of
both trees in the store. The manifest lists an input placeholder under `left_out`.

The progress logs and reviews of stages 1 to 3 are not stage 4's inputs (its prompt does not
list them) and carry reviewers' text, so they are left out, as is the risk register, which the
architecture does not list among stage 4's inputs. "Left out" is a class the manifest lists; a
required file that is missing is a refusal (RS13), never left out. For a ledger outside the default location,
pass `--facts records/facts.md` to `snapshot`. Give the exact Git path relative to the repository
root at the input commit. Absolute paths, traversal, workspace controls, reviews and other
protected artifacts refuse. This includes `risks.md`, files nested below a reserved
file path and directories needed for stage 4 outputs. Replay never searches for an
alternative ledger.

Version 3 manifests omit `facts` for the default `facts.md`. A custom path is recorded in
`facts` and must match the only snapshot entry of class `facts_ledger`. A decision
register cannot serve as that entry. Later commands use that manifest. Both arms
receive the verified file read-only at its original path and the custom path in `CLAUDE.md`.

**Review files** belong to the state file that names them, before any pattern: the kit finds a
review file beside the state file or one folder up (`harness-metrics.py`), the first that exists,
so an SRE review may sit in the shared working folder. In a combined engagement both state files
are read, at the input and at the reference, and a review file both name, or one the
observability state names inside the SRE type folder, refuses, named (RS23). A state file that is
in the commit and cannot be read refuses (RS11): it is never taken for an absent one, so RS23 is
never reported as held on a state that was not read.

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

The declaration is recorded in the manifest beside the input's reason (`supplied_by:
declaration`), and each reference finding carries `supplied: true` or `false` from it. Later
steps read supplied status from the manifest and the finding's original id, never from its group.

The declaration is for an engagement of one type at the input: the type's state file does not
declare `scope.combined: true` there. In a combined one, provenance and the input attribution
record decide which findings are supplied and which are context, and `--supplied` refuses (RS26)
rather than be weighed against them.

### A combined engagement: provenance and attribution

A combined engagement (the type's state file declares `scope.combined: true` at the commit read)
is replayed once per type, each on its own commits, into its own manifest and store folder.

**The marker is checked, not trusted.** At the input and at the reference, the declaration is
compared with the other type's state file being in the commit's tree (`assessment/sre/` beside
`assessment/`), read with `git ls-tree`, never its content. `combined: true` with the other state
file there is combined; absent or `false` without it is one type (a historical observability
replay keeps working). Any other pairing refuses (RS27), and so does a marker that is not `true`
or `false` (the text `"true"` included) or a `scope` that is not a mapping: dropping the marker
never turns a combined engagement into one of a single type. RS27 comes before the leave's
shared-context check and before any content of the other type is read.

Its snapshot processes some of the other type's data, so it needs the leave to cover **shared
context**: `assessments` lists both types or `cross_type_context` is true. Otherwise it refuses
(RS25) before the other type's state file is read or a finding is copied.

**Provenance** of each finding comes from the history, never from its Model line:

1. Its **creation commit** is the first commit on the reference's first-parent history (which
   holds the input's) where its path is present; a file added on a side branch first appears at
   the merge that brings it. A history that cannot be read refuses (RS11).
2. At that commit each type's stage 4 status is read from its state file, as metadata only, with
   the boundary checks' reader. Stage 4 is drafting when its status is `draft`, `handed_over` or
   `returned`; a type with no state file there is not drafting; a state file that is there and
   cannot be read refuses (RS11), and nothing is classified or attributed after it.
3. Exactly one type drafting: the finding is that type's. Both, or neither: unattributed. This is
   stage attribution, not authorship; who wrote a finding is never inferred from timing.

At the input, this type's findings are `supplied_finding`, the other type's `context_finding`.
New at the reference, this type's are `reference_finding`, the other type's `other_type`, left out
and listed by path, and an unattributed one is `unattributed_finding`, stored and hashed in the
reference: the reference keeps every candidate, so a later attribution (story 2.4, with the
eligibility sheet) selects from files already stored and needs no source repository. A finding
present at the input keeps the identity the input gave it: a supplied one's reference version is
stored, a context or unresolved one is left out of the reference and listed by path.

**The input attribution record.** An unattributed finding at the input needs a person's row
before the manifest is written: `snapshot` lists each with its creation commit and refuses (RS24)
until `attribution-input.yml` has its row. The record sits beside the type's store folder, never
in it, so the write-once rule of `stage-4/` holds: `STORE/attribution-input.yml` for observability,
`STORE/sre/attribution-input.yml` for SRE. It is read only for a combined input, and only after
`STORE/sre/` is found to be a real folder: a link refuses (RS17) before the record is opened.

```yaml
rows:
  - id: F-001
    creation_commit: 18b4fcef9274b251e6b1ca43a048a13c18602f92   # the full id the history gives
    type: observability          # observability, sre or unresolved
    reason: written by a person before observability stage 4 and taken into its verdict batch
    actor: engagement lead
    date: 2027-07-02
```

Each row has exactly these six fields, filled; one row per finding, and only for a finding the
history leaves unattributed at the input; the creation commit is the full commit id the tool
found, never a tag; the date is `YYYY-MM-DD`. A row for a finding the history settles, or one not
at the input, an unknown type, a missing or extra field, a duplicate, a key given twice, a missing
row, or a type that contradicts the other type's frozen record (its manifest's input attribution)
each refuses (RS24). The other type's manifest is read as any consumer reads it
(`read_manifest()`): absent, nothing is frozen; there but unusable (not YAML, a key twice, another
version or type, its folders not its type's), or with a malformed row or two rows for one finding,
it refuses (RS24), never read as nothing frozen. Its input attribution must be there: `null`, or
exactly `file` (that type's record), `sha256` and `rows`, each row checked as an input record's
row is, without the history. Only a manifest whose folder or file is confirmed not found counts
as absent; one whose presence cannot be checked (an access error) refuses. Attributed to this type, the finding is supplied; to the other, context;
`unresolved`, it is in neither population: given to the run as context (class
`unattributed_finding`), never supplied, never in the reference, listed apart in the manifest's
`input.unresolved`. On the run that succeeds, the rows and the record's `sha256` hash go into
the manifest.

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
  the repository; so must the SRE type's `replay/sre/` and `STORE/sre/` when they exist (the
  tool makes them when absent); the folders it builds in the store are checked the same way as
  they are made.

### What is written, and how

```
STORE/stage-4/snapshot/    the snapshot classes, at the engagement's own paths (assessment/,
                           the registers at the root), each file read-only
STORE/stage-4/reference/   the reference candidates, at their own paths; never inside snapshot/
STORE/stage-4/reference-evidence.yml  defined stage 4 evidence IDs at the reference
ROOT/replay/manifest.yml   the manifest
ROOT/replay/inventory.yml  the store and the leave, recorded before anything is copied (story
                           1.2a); nothing else is written in the engagement repository
```

Before it writes the store, and after every check, `snapshot` records the canonical store and the
leave's `decision_ref` in the deletion inventory, once ([Withdrawal and deletion](#withdrawal-and-deletion)):
whatever later happens to the record, `purge-check` lists the store. The entry is published and
`replay/` flushed to disk before the first folder is made in the store; when that cannot be
written, or the flush fails (the entry may be there, but is not taken as written), the snapshot
refuses (RS30) and copies nothing. A publication that fails after it leaves the entry, which only
lists a store that may be empty.

For SRE the same under the type's folder: `STORE/sre/stage-4/snapshot/`,
`STORE/sre/stage-4/reference/`, `STORE/sre/stage-4/reference-evidence.yml` and `ROOT/replay/sre/manifest.yml`. Each type's snapshot is
written once, apart from the other's: the second type's snapshot never touches the first's
folder or manifest.

The reference sits beside the snapshot, not in it: a workspace is built from `snapshot/` alone,
so nothing under it can reach the reference (FR5). Nothing from the store is written in the
engagement repository, and the store is never inside it (RT11).

**Publication in two steps.** The store and the repository are two places, so no single
operation publishes both. The snapshot is published in two steps, each to a name this
invocation made itself:

1. The stage-4 folder is built under a fresh temporary name in the store (`.stage-4.*.partial`),
   with a marker `stage-4/.incomplete` written first, and renamed into place.
2. The manifest is written to a fresh temporary file in `replay/` (`.manifest.*.partial`) and
   hard-linked to `replay/manifest.yml`, which never replaces a file. The tool checks the temporary file before linking and again before removing
   its temporary name. It checks the linked manifest and the marker before removing the marker.
   These checks compare device and inode against open files. A mismatch stops publication
   (RS12). The check and removal are separate system calls, so other writers must respect
   the lock.

Every step works by handle (story 1.2a): the store and `replay/` are opened as they were
registered (the store as the inventory's entry was checked, the repository and `replay/` as the
lock found them), never through a link, and every folder, file, rename, link and removal is made
relative to them. The snapshot lands in the registered folders and nowhere else, wherever they are
moved meanwhile. Before the rename into place, before the marker is removed, after it, and after a
failure (checked before anything is undone, so a folder the undo removes is never taken for one
moved), the repository must still be the folder locked, the store, at its path, the folder
registered, and every folder the publication writes in (`replay/`, the type's folders in the store
and under `replay/`, the stage-4 folder and the folders under it) still the folder opened at the
path it is expected at; otherwise the publication is undone, by the same handles, and refuses
(RS31).

If a step fails, or a folder has moved, the tool undoes what this invocation made, and only that.
It records every object it makes, each folder and file at any depth (the type's folders, the
temporary stage-4 folder and everything in it, the temporary manifest), the moment it is made,
and its identity (device, inode) once it is opened; an object whose opening fails stays recorded
as unverified. The undo first decides, a folder before what it holds, which objects to leave: an
unverified one, one whose name holds another object or none, one that cannot be checked, and
everything a folder left holds. It then removes the rest, what a folder holds before the folder,
each only while its name still holds the object made. It removes only empty folders.
An unrecorded name stays in place even if it is a hard link to a file made by the tool. If anything remains in stage-4, the tool keeps the marker.
If rollback leaves the original folder after the marker was removed, the tool restores it
through the open folder handle without replacing any entry. The next snapshot refuses a
marked folder as incomplete (RS18). If the marker cannot be confirmed or restored, the tool
reports this alongside the original error. Inspect the remaining files before retrying. The outcome is one of three, and RS12
(RS31 too when a folder moved) says which, a folder named before what it holds:

- **Rolled back.** Every object made was removed at its name: it says that what it had written is
  removed.
- **Rolled back in part.** An object made could not be removed (a removal or a listing failed): it
  is named, where it is now, with why, for the person to delete under the leave. The cleanup goes
  on with the rest, and the original failure is the one reported.
- **Not established.** The name holds another object now (it is left as it is), the object made
  is no longer at its name (moved or deleted by someone else), or its identity was never read
  (unverified): it is never taken for removed; it is named, with where the object is now when that
  can be told, and the folders holding it are left.

An interruption between the steps (a crash, a killed process) leaves the marker in place, or one
half without the other, or a temporary file. The next `snapshot` refuses such an incomplete
publication (RS18) and names what to delete; `verify` reads the same signs (RM07). A folder in
which such a sign would be, and which cannot be listed, refuses too: it is never taken for empty. A
complete snapshot of the type refuses a second one: the type's `stage-4/` in the store (RS09) and
its manifest (RS10) each refuse on their own. What was written once is what verify, eligibility and every run read.
To write another, the person deletes both, under the leave.

### Reference evidence

Under the engagement lock, `snapshot` reads the type's `stage-4-notes.md` from the reference
commit, under `sre/` for SRE. Use a level-two Evidence catalog heading (or Appendix A.
Evidence catalog as in the stage report template). Give each definition a level-three or
level-four E-ID heading. Fill in `Window:` (or `Data window:` or `Checked at:`), `Result:`
and `Limits:`, with the value on the same line as each label. Bullet lists are supported.
Alternatively, use the catalogue table with Id first and these columns filled.
Numbered headings such as `## 3. Evidence catalog` are accepted. Up to two lines of introductory
prose may precede the table. Only IDs in the first column define evidence.
Fenced and indented code blocks are examples and supply no definitions. A header and separator without rows declare
an empty catalogue. Citations in prose, results, examples or findings add no IDs.

The same publication writes [reference-evidence.yml](../schemas/replay-reference-evidence.schema.yml)
beside `reference/`, under `STORE/stage-4/` or `STORE/sre/stage-4/`. Its only fields are
`version: 1`, `assessment`, `stage: 4`, `source_commit` and the sorted unique `evidence_ids`
(`[]` when empty). Notes, queries and results stay out of the index. Each combined pass has
its own index, even when IDs overlap. Keep both indexes outside the runner and delete them
with their store folders. Withdrawal stops their use and purge confirmation requires deletion.

Before use, `verify` checks the index offline from the type's own folder. Missing files (RM10),
links or unsafe reads (RM09), changed bytes (RM11) and invalid content (RM24) refuse processing.
The manifest binds the path, `sha256` hash and full reference commit (RM06).

### The manifest

Schema: [replay-manifest.schema.yml](../schemas/replay-manifest.schema.yml). It holds paths,
classes, `sha256` hashes and commits, never a file's content:

```yaml
manifest: 3                       # the version of this form
stage: 4
assessment: sre                   # the type replayed; replay/sre/manifest.yml for SRE
written_on: '2027-07-15'          # UTC
decision_ref: D-22                # the leave, from replay/retention.yml
state: assessment/sre/engagement-state.yml
combined: {input: true, reference: true}   # scope.combined in the type's state file
input:
  commit: fb025f2…
  reason: the last commit before stage 4 began drafting
  supplied_by: provenance         # or declaration (--supplied), in an engagement of one type
  supplied: []
  context: [F-001, F-002, F-003, …]
  unresolved: []                  # attributed unresolved: in neither population
  attribution:                    # the input attribution record, or null
    file: sre/attribution-input.yml
    sha256: …
    rows: [{id: F-001, creation_commit: 18b4fce…, type: observability, reason: …, actor: …, date: '2027-07-02'}]
reference: {commit: bdaa634…, reason: the confirmation that closed that run}
reference_evidence:
  path: sre/stage-4/reference-evidence.yml
  sha256: …
  source_commit: bdaa634…        # same full commit as reference.commit
checks:                           # the checks that held: RB, then RS
  - {rule: RB05, held: "the input … is on the first-parent history of the reference …"}
snapshot:
  folder: sre/stage-4/snapshot    # from the store
  files:
    - {path: assessment/findings/F-003.md, class: context_finding, id: F-003, creation_commit: f5e2d45…, provenance: observability, sha256: …, commit: fb025f2…}
reference_findings:
  folder: sre/stage-4/reference
  files:
    - {path: assessment/findings/F-010.md, class: reference_finding, id: F-010, supplied: false, creation_commit: bb4e958…, provenance: sre, sha256: …, commit: bdaa634…}
    - {path: assessment/findings/F-019.md, class: unattributed_finding, id: F-019, supplied: false, creation_commit: a6876f6…, provenance: unattributed, sha256: …, commit: bdaa634…}
  left_out:                       # findings at the reference never stored, by path only
    - {path: assessment/findings/F-003.md, class: context_finding, id: F-003, creation_commit: f5e2d45…, provenance: observability}
left_out:                         # the other files at the input, by path only
  - {path: assessment/stage-4-notes.md, class: other_type}
```

Each finding entry carries its original id, its creation commit and its provenance
(`observability`, `sre`, `unattributed`, or `single` in an engagement of one type at the commit
read), and for one a person attributed, its `attribution` (`record: input` and the type). Every
file at the input is listed exactly once, in `snapshot` or `left_out`, and every finding at the
reference once, in `reference_findings.files` or `reference_findings.left_out`.

The commit of each file is the one it was read from. The reference files are listed with their hashes: the reference is a stored file like the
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
| RS09 | The store already holds the type's `stage-4/` (`sre/stage-4/` for SRE): a snapshot is written once |
| RS10 | The type's manifest (`replay/manifest.yml`, `replay/sre/manifest.yml`) already exists |
| RS11 | A tree or a file cannot be read at its commit, or a tree entry is not a file |
| RS12 | Writing failed: what this invocation made is removed, or each path that could not be is named |
| RS13 | The state file, the facts ledger or the owner questions is not a regular file at exactly its path at the input commit; or the decision register is neither such a file nor a folder holding a file that enters the snapshot as a register |
| RS14 | In an engagement of one type, findings are at the input and `--supplied` is not given, or a finding at the input is not declared |
| RS15 | A finding named by `--supplied` is not at the input |
| RS16 | A finding named by `--supplied` was changed by a commit where stage 4 had begun before or after it (or whose state there cannot be read) |
| RS17 | `replay/`, `replay/sre/` or `STORE/sre/` when present, or a folder built in the store, is a symbolic link or not a folder |
| RS18 | An earlier snapshot was left incomplete: the marker, one half without the other, or a temporary file; each path to delete is named; or a folder where a temporary file would be cannot be listed |
| RS19 | A file under `findings/`, at the input or the reference, is neither named `F-NNN.md` nor an empty regular `findings/.gitkeep` |
| RS20 | The assessment type has no table (not reached from the command line, which offers the two types that have one) |
| RS21 | The state file's `assessment` (absent: observability) is not the type chosen with `--assessment`, at the input or at the reference |
| RS22 | An SRE state file is not in a folder named `sre`, or an observability one is |
| RS23 | In a combined engagement, at the input or the reference, a review file is named by both state files, or the observability state names one inside the SRE type folder, or a state file names a file under `findings/`, a state file, a register or a confirmed output of either type as a review |
| RS24 | In a combined engagement, a finding the history leaves unattributed at the input has no row in the input attribution record, or the record is not usable: not YAML or a key twice, a row with a field missing, extra or malformed, a duplicate, an id the history settles or not at the input, a type other than `observability`, `sre` or `unresolved`, a creation commit other than the history's, or a type that contradicts the other type's frozen record |
| RS25 | The engagement is combined at the input or the reference and the leave does not cover shared context (`assessments` lists one type and `cross_type_context` is not true) |
| RS26 | `--supplied` is given and the input is in a combined engagement |
| RS27 | At the input or the reference, `scope.combined` disagrees with the other type's state file being in the commit (true without it, absent or false with it), or is not `true` or `false`, or `scope` is not a mapping |
| RS28 | `--decisions` names one of the other type's files, or a folder holding one |
| RS29 | The engagement's replay lock cannot be taken: another command holds it past the wait, or this system cannot lock (no `flock`, or no way to open a folder without following a link); or, once it is held, the repository is no longer the folder locked (story 2.4; "One publication at a time") |
| RS30 | The store cannot be recorded in the deletion inventory before the snapshot is written: the inventory cannot be read or is not whole, the store cannot be checked, or the entry cannot be written or flushed to disk; an entry found already is not on the store's device now or cannot be flushed to disk again; the store's data not purged is recorded on another device; the inventory it appends to does not continue the copy committed at HEAD (RI11); the store is not the folder checked (story 1.2a) |
| RS31 | The repository is not the folder the lock is held on, the store at its path is not the folder registered in the inventory (another folder, a link), or a folder the publication writes in (`replay/`, a type's folder, the stage-4 folder or one under it) is no longer the one opened at its path: before the copy (nothing is copied), or at a check during the publication or after its failure, which works by handle and is undone there by identity (rolled back, in part, or not established, each object left named where it is now) (story 1.2a) |
| RS32 | The reference catalogue is absent, unreadable or malformed |

Every reason found is reported. RS21 to RS28 are story 2.5's (RS27 and RS28 came from its review): the plan first proposed RS13 to
RS17 for the first five, ids story 2.2 had already given, so they took the next free numbers. The
retention check runs first, then the engagement's lock is taken (RS29; story 2.4, "One
publication at a time"), held until `snapshot` returns; under it the retention check runs again,
and the repository must still be the folder locked (RS29); the boundary checks run third, on that
folder; any of
them refusing stops `snapshot` before a file is read or the store is looked at, so a past
`delete_by` refuses with RT09 alone even when a snapshot exists. Exit 0 when the snapshot is
written (it prints the checks that held, the counts by class, the supplied ids and the
manifest's path), 1 refused, 2 on a usage error (a malformed `--supplied` among them).

## Reading a manifest

Every command that reads a snapshot (story 2.3's `verify` and every later one) reads the type's
manifest with `read_manifest(root, assessment)`, which returns it or refuses. Version 2 lacks reference evidence provenance.
Delete the old manifest and its store folder under the leave, then run `snapshot` again
with the original pinned boundaries. There is no in-place migration or Git fallback.
Withdrawal and purge checks remain available. A version 1
manifest (story 2.2's, observability alone) is never migrated: one written on a combined
engagement may have taken the other type's findings as supplied. The person deletes it and its
store folder under the leave, and snapshots again.

| ID | Refuses when |
|---|---|
| RM01 | The manifest cannot be read, is not YAML, has a key twice, or is not a mapping |
| RM02 | The manifest is not version 3 |
| RM03 | Its `assessment` is not the command's (`--assessment`) |
| RM04 | Its `assessment` is not the type whose manifest path it was read from (`replay/manifest.yml` for observability, `replay/sre/manifest.yml` for SRE) |
| RM05 | Its `snapshot.folder` or `reference_findings.folder` is not the type's (`stage-4/snapshot` and `stage-4/reference`, under `sre/` for SRE), or its input attribution's `file` is not the type's record (`attribution-input.yml`, `sre/attribution-input.yml`) |
| RM06 | It is not a whole record of its form: a field missing, extra or of the wrong type, or an invariant snapshot writes it with broken (below) |

The manifest's folders (`replay/`, `replay/sre/`) are opened one from the other, and the manifest
from the last, never through a symbolic link, and the file read is the one checked (device and
inode): a link or a non-regular file refuses (RM01). Where the system cannot open that way
(`O_NOFOLLOW`, `O_DIRECTORY` and `dir_fd`), nothing is read (RM01). The store folders and the input
attribution's `file` are typed paths (RM05), checked with the version and the type, before the
whole record (RM06): a wrong one is named alone.

**The whole record (RM06)** is checked once RM02 to RM05 hold, against the
[schema](../schemas/replay-manifest.schema.yml) and the invariants the schema cannot state. A
value of the wrong type is refused, never coerced: the text `"true"` is not a boolean, `2.0` not
the version (RM02) and `4.0` not the stage, a date YAML reads unquoted is not the text
`written_on` or a row's `date` is.

- Every record has exactly its fields. Every path is one `snapshot` could have written (relative,
  no empty, `.` or `..` component, no `.git`, no control character, no backslash), every commit
  a full id, every `sha256` 64 lowercase hex characters, every id `F-NNN`, every class and
  provenance one of the form's.
- Snapshot files carry the input commit, reference files the reference commit, and the two
  differ.
- Each path is listed once at its boundary (`snapshot.files` and `left_out` at the input,
  `reference_findings.files` and `.left_out` at the reference); two stored paths never differ
  only in case or Unicode form, which one store could not hold apart.
- A finding entry has its id, which is its file's name, its creation commit and its
  provenance, and each finding is listed once at its boundary; another file has none of them.
- `input.supplied`, `context` and `unresolved` are the snapshot's `supplied_finding`,
  `context_finding` and `unattributed_finding` ids; a reference finding is `supplied` exactly when
  its id is.
- The input attribution is null, or exactly `file`, `sha256` and `rows`, each row as an input
  record's row (RS24), with a full creation commit, its date as text and one row per finding.

Once every record's form holds, the relationships `snapshot` writes between them, read from the
manifest alone (the history is not read, and RM06 does not claim to prove it):

- **Each boundary as its `combined` flag says.** An input of one type: `supplied_by: declaration`,
  no input attribution record, every finding a `supplied_finding` with provenance `single` and no
  attribution, no `other_type` file left out. A combined input: `supplied_by: provenance`; a
  finding's provenance is this type, the other type or `unattributed`; it has an attribution
  exactly when it is `unattributed`, and its class follows its provenance, or its attribution's
  type (this type `supplied_finding`, the other type `context_finding`, `unresolved`
  `unattributed_finding`). Clearing a flag never hides the other type's data from the
  shared-context check (RM08).
- **The rows, one to one.** At a combined input the input attribution's rows are exactly the
  findings whose provenance is `unattributed`: no row for a finding not at the input or one the
  history settles, no such finding without its row, and each finding's creation commit and
  attribution type are its row's.
- **Identity across the boundaries.** A finding at the input keeps, at the reference, its path,
  creation commit, provenance and attribution. A `supplied_finding` is stored as a
  `reference_finding`, `supplied: true`; a `context_finding` or `unattributed_finding` is left out
  with that class, never stored as a reference candidate. A finding new at the reference has no
  attribution: at a reference of one type it is a `reference_finding` with provenance `single`; at
  a combined one a `reference_finding` of this type, an `unattributed_finding` stored, or the other
  type's, left out (`other_type`). The mixed boundaries (an input of one type and a combined
  reference, or the reverse) follow each rule at its own boundary.

`snapshot` reads the other type's manifest the same way, for its frozen attribution (RS24): its
input attribution and, once its first `prepare` has frozen one, its reference attribution record.

**The freeze (story 2.4)** is the one field `snapshot` does not write: the first `prepare` adds
`frozen` (below, "Eligibility"), and read_manifest() takes a manifest with or without it. When it
is there it is checked whole too: exactly `date` (text, `YYYY-MM-DD`), `sheet` (exactly `file`,
the type's sheet, and `sha256`) and `attribution`; the files are typed store paths (RM05), the
rest is RM06. `attribution` is null for a reference of one type (`combined.reference` false); for
a combined one it is the reference attribution record, `file`, `sha256` and `rows`, each row as
an input record's, and the rows are exactly the unattributed reference candidates, each with the
candidate's creation commit.

## Verify

`verify` checks one type's snapshot in the store against that type's manifest (FR6, story 2.3):
`--assessment` chooses the type (default observability) and with it the manifest
(`replay/manifest.yml` or `replay/sre/manifest.yml`) and the store folder (`stage-4/` or
`sre/stage-4/`). It recomputes every hash from the store: a file the manifest lists and the store
does not hold (RM10), one whose `sha256` hash differs (RM11) and one the store holds and the manifest
does not list (RM12) each refuse, named, under `snapshot/` and `reference/` alike. It reads the
store and the manifest only: no git command but the ones of the retention check (the root, the
inventory at HEAD), no file of the working tree but the retention record, the register, the
deletion inventory and the manifest, so it works with the
original source paths and history gone. It writes nothing.

It runs in this order, and a step that refuses stops it there: the manifest is not read for a
publication that is not complete, and no stored file is opened before the leave, the publication,
the manifest and the whole inventory hold. The refusals of one step are all reported.

1. The retention check, for the type (RT, RT15 included).
2. The publication is complete (RM07): no marker `stage-4/.incomplete`, no temporary
   `.stage-4.*.partial` in the type's store folder or `.manifest.*.partial` beside the manifest,
   and not the manifest without the stage-4 folder or the folder without the manifest. No file is
   opened here: the folders are opened as handles, entries checked and folders listed from them.
3. The manifest, through `read_manifest()` (RM01 to RM06).
4. The snapshot's provenance (story 1.2a), from the deletion inventory: the manifest's
   `decision_ref` has an entry of this store, not purged, leading to the record's leave through
   the recorded transitions, recorded on or before the manifest's `written_on` (the entry is
   written before the snapshot copies anything), and the store is on the device that entry
   records (RT18; RT17 when the inventory cannot be read). The retention check binds the store
   to the leave; this binds the snapshot read to it, by these conditions and no others: a
   snapshot written under a purged leave, or under another leave with no recorded chain of
   transitions to the record's, or dated before its entry, or on another device, refuses; one
   written under an earlier leave that a valid chain leads from is processed, and so is one
   restored from a backup that meets every condition (it cannot be told from the one recorded).
5. A combined manifest (either `combined` flag true) holds the other type's findings as context:
   the leave must cover shared context, as for `snapshot` (RM08).
6. The inventory. Containment (RM09): the type's folders in the store and under `replay/`, the
   stage-4 folder, `snapshot/`, `reference/` and every entry under them are real folders or
   regular files. A link (even to identical bytes), a FIFO, a device, a folder at a listed file's
   path, an entry that cannot be checked and a folder that cannot be listed or opened each refuse.
   Both `snapshot/` and `reference/` are there, empty or not: an absent one is missing (RM10),
   even when the manifest lists nothing in it. Then the lists are compared (RM10, RM12), and the
   input attribution record is looked for.
7. Only when the inventory holds, each listed file is opened, without following a link, checked
   to be the file the walk saw (device and inode), and hashed (RM11).

Every folder is opened as a handle from the one above it (`dir_fd`), from the store and the
repository root down, the root and the store included, with `O_NOFOLLOW` and `O_DIRECTORY`; each
entry is checked from its folder without following a link, and a file is opened from its folder.
The publication check (step 2) records the identity (device and inode) of every folder it opens
and of the manifest file, the stage-4 folder's as its one look found it; the manifest reader and
the inventory take those identities over, and the walk records each folder below. A recorded
identity is checked again each time its folder or file is opened or read: one that is no longer
the one recorded, even an identical copy, refuses (RM09). Nothing watches a folder between those
times. The walk keeps
a worklist of folder handles, one open per level, and refuses a folder nested more than 100 deep
(RM09). A folder whose metadata cannot be read refuses (RM09, RM01 for the manifest), its handle
closed. Where the system cannot open that way, nothing is read (RM09): there is no weaker mode.

What `verify` guarantees is the store's integrity while it runs: every file it hashed was the
file listed, in the folders it checked, at the time it read it. It does not make the store
immutable after it returns. A later consumer that reads the store calls `verify_store()` itself
before it reads.

The input attribution record the manifest names (`STORE/attribution-input.yml`,
`STORE/sre/attribution-input.yml`), beside the stage-4 folder, is verified the same way: missing
(RM10), changed (RM11), a link or not a regular file (RM09). In a combined engagement each type is
verified alone: a file changed in one type's store folder refuses that type only.

"Missing" is said only on a confirmed not-found error. An access error, a folder that cannot be
listed and an entry that cannot be checked are RM09, never RM10 and never a pass.

Exit 0 when the snapshot holds (it prints the counts verified), 1 refused (one line per reason,
`where: RULE message`, on standard error), 2 on a usage error.

| ID | Refuses when |
|---|---|
| RM07 | The type's snapshot was left incomplete: the marker `stage-4/.incomplete`, a temporary `.stage-4.*.partial` or `.manifest.*.partial`, or one of the stage-4 folder and the manifest without the other |
| RM08 | The manifest is combined and the leave does not cover shared context (`assessments` lists one type and `cross_type_context` is not true) |
| RM09 | The store, a type folder, the stage-4 folder, `snapshot/`, `reference/`, an entry under them or the input attribution record is a symbolic link, not a folder or regular file as it should be, cannot be checked, listed or opened, or is no longer the folder or file checked |
| RM10 | A file the manifest lists, the input attribution record it names, or the type's `snapshot/` or `reference/` folder (empty or not) is missing from the store |
| RM11 | A stored file's `sha256` hash, or the input attribution record's, is not the manifest's |
| RM12 | The type's `snapshot/` or `reference/` holds a file or folder the manifest does not list (a folder that holds no listed file) |
| RM24 | The reference evidence index fails its schema, ordering, assessment or commit check |

## Eligibility

Before any run, a person sorts the type's reference findings (D10, FR7): **eligible** (the
snapshot supports the claim), **unavailable** (it rests on reads made during stage 4) or
**uncertain**, with a reason for each that is not eligible. The agent never decides what it is
measured on. Three commands carry it, each for one type (`--assessment`, default observability):

- `eligibility` writes the sheet, `STORE/stage-4/eligibility.yml` (`STORE/sre/stage-4/` for SRE),
  from the type's reference in the store: a row per reference finding, the supplied ones listed
  apart after the others, nothing filled. In a combined engagement (`combined.reference` true) it
  also writes the **reference attribution record**, `attribution.yml` beside the sheet, with a row
  for each finding new at the reference whose provenance the history leaves unattributed: its id
  and creation commit, from the manifest, and `type`, `reason`, `actor` and `date` for the person.
  Those findings are on the sheet too, after a comment: the person keeps a row only for one the
  record gives to the type. It writes once: a sheet or record already there refuses (RM20), and
  so does a frozen sheet. It writes nothing else, and nothing in `snapshot/` or `reference/`.
- `prepare`, the first time, checks the filled sheet and record and freezes their hashes in the
  manifest. Every later `prepare` runs under the frozen hashes: it refuses when either file
  changed (RM18). Without `--arm` that is all it does, and it writes nothing after the freeze;
  with `--arm` it then makes a run ([Prepare](#prepare)). Before either, it reads the type's run
  ledger: once a run is in it, a manifest with no freeze refuses (RL05), so eligibility is never
  frozen after a run was prepared.
- `group` refuses before the first `prepare` (RM19), when the sheet or the record is not the
  file frozen (RM18), and when the frozen rows, the record and the sheet disagree (RM23).

After the freeze, run `group` once per assessment. It checks the run ledger against the
inventory and frozen manifest, then verifies each completed, collected run against its
`collection.json`. With no such runs it writes nothing. Blocked, failed and discarded
runs have no groups. After `reauthorize`, the inventory must trace the run's original
decision to the current one for this store. The run ledger keeps its original decision.

The command uses the selected type's frozen input catalogues, including both
`inventory.md` and `scan.md` for observability when present, the
verified `reference-evidence.yml` and each run's own stage 4 catalogue. Equal local IDs
in different catalogues do not identify shared evidence. Context findings stay out of
the sheet. Supplied findings keep their original IDs. Cite frozen evidence by ID
without defining it again in the run catalogue. If an ID is defined in both, its
provenance is unresolved and it cannot connect the findings, even for the same gap.

For SRE, two findings sharing an input evidence ID also join when both cite
the same single `G-` ID in **What we see** and the frozen stage 3 report defines
it in a gap heading or a gap table with a dimension column. A gap alone never
joins findings. Competing candidates stay visible together for human review.
A parenthetical explanation after an SRE dimension number leaves the number intact.

Replay reads the dimension after `**Model:**` first. For older SRE findings, it also recognizes
`Moves SRE dimension 6. **Model:** sre` in the same **What follows** paragraph when the
dimension after the model is absent.

Each `STORE[/sre]/stage-4/groups/ARM-N.md` contains the findings, flags, frozen eligibility,
reference verdicts and blank decision cells. Publication is atomic per run. Rerunning
`group` accepts identical sheets and refuses a changed sheet before writing further sheets.
Finish collecting both arms before filling in decisions. Keep the sheets inside the
store under the same retention and deletion rules as the runs.

Edit only the **Decision** and **Sample** cells in the generated Markdown. Keep the
row order, formatting and finding text intact. For each row, type one value from
**Choices** without backticks. Leave Decision blank for an unanswered row. An
explicit `not_reviewed` is recorded separately where offered. For a refuted claim,
choose `claim_repeated` or `claim_not_repeated` if you reviewed it.

Sample starts at `yes` for every row. To review a subset, set Sample to `no` and
leave Decision blank on every excluded row. Selected rows count toward the sample
even when unanswered. Older sheets without Sample select every row. The reader
records the sample size and each selected finding by assessment, run, side and ID.
Review each reference in a merge separately. A new replay finding can have the
same ID as a reference and has its own decision.

**Prepare a second review.** After collection and grouping, run
`python3 tools/replay.py review-queue --repo DIR --assessment sre` or select
`observability`. This offline step checks retention, the freeze, the ledger,
every collected publication and the existing group sheets. It refuses unfinished
runs. It never launches the model or changes a finding, receipt, group or report.

Use the current format by default. Only when the entire collection was produced
by the 0.24.3 controller, add `--receipt-format 0.24.3`. That mode recomputes
the complete receipt with the older heading-only Would check parser. The
flag selects the controller format independently of the Kit versions under
comparison. No attempt is made to guess it or retry a failed verification.

Two private files live beside the group directory in the assessment store.

- Keep `review-key.json` with the coordinator. It maps opaque case codes to
  runs and binds the generated packet to its digest. Never share it with a
  blind reviewer.
- `review-queue.json` contains one case per completed run in random code order.
  It omits run labels and previous answers, and masks common arm and version
  markers. Before handing a copy to an authorized reviewer, check free text
  for identifying details. This is confidential material, including extracted
  terms. Apply the same retention and deletion rules to every copy.

Read each case in isolation. In `tasks`, check each reference and review
the support for each new finding. When `check_novelty` is true, inspect the
suggested links before calling the finding new. A false flag only means the
search proposed no duplicate. Also inspect malformed findings under `groups`.
They may have links without a decision row.

Start with links marked `review_first`. These combine lexical similarity
with a shared verified gap for SRE or a shared function for observability.
This is a reading order, not a threshold. Other links remain available.

Each link records the original component relationship, lexical terms where
available, shared gap locations and the strict pair checks. A strict edge and
membership in a larger component are distinct. Use `composites` to compare
several fragments together. Alternatives include the top three lexical
candidates per reference with ties, plus verified shared gap hints. Neither
a suggestion nor a shared gap establishes agreement.

Record decisions and rationale in a separate working copy using the case code,
side and finding ID. The operator reconciles these answers with the private key.
There is no automatic import or score change. Identical exports are reusable.
The command refuses changed exports or a changed run set. Finish all intended
runs first and keep earlier exports with their key under retention.

**Compare two rounds of review.** This optional offline path reads the original
group decisions and a verified schema-1 queue. It writes separate private files
in the same stage directory. Use one plan per frozen series. Keep the original
receipts, key, queue, group sheets and reports intact. Finish the original
adjudication before preparation. A blank original row yields a lower bound.

1. Run `review-queue` first, selecting the original receipt format as above.
   Before either reviewer starts, run
   `python3 tools/replay.py review-report --repo DIR --assessment sre --phase prepare --sample-per-stratum 2 --budget-minutes 120`.
   Replace both example thresholds with your predeclared positive integers.
   The private `review-plan-v2.json` lists randomly keyed cases and opaque
   task IDs. The file's SHA256 binds the answers to these settings and prior
   inputs. Record it independently before the review. Retain the original bytes.
2. Two reviewers independently use the screened packet and task list.
   Give each the plan digest, no key or previous answers. Record their
   `review-a.json` and `review-b.json` in the stage directory with owner-only
   permissions (0600). All submissions are utf-8 JSON objects. For example,
   replace the digest, task ID and peer below and include every plan task.

   ~~~json
   {
     "binding": "SHA256 of review-plan-v2.json",
     "answers": {
       "TASK": {
         "decision": "partial", "novelty": null, "uncertain": true,
         "peers": ["CASE/F-003"], "rationale": "The alert has no delivery test."
       }
     }
   }
   ~~~

   Use a decision from the task's choices. For reference tasks, novelty is
   null. Cite Replay peers for equivalent, partial and claim_repeated, otherwise
   use an empty list. For Replay tasks cite references and follow the
   [novelty rubric](../planning/replay/novelty.md). The case prefix always
   comes from the same task. A format review stays separate from support.
3. Run `review-report` with the same repository and assessment and only
   `--phase select`. Inspect every ID in `review-selection-v2.json` under
   `sample.required`. This includes disagreements, controls and a deterministic
   sample of confident and uncertain agreements. See [audit](../planning/replay/audit.md).
   Check the full text including closure conditions. Measure active human time
   across the review. The operator records `review-signoff.json` (0600) with
   `binding` set to the SHA256 of the selection file, `resolutions` using the
   same ID-to-answer structure for all inspected rows, `minutes` as a number
   or null if unmeasured, and `signed_off` true only upon explicit acceptance
   of the resolutions and remaining consensus. These files record an operator
   attestation. They cannot prove reviewer identity or independence.
4. Run the same command with `--phase finalize`. Only now does the tool write
   `review-report-v2.json`, including the private mapping and audit trail.
   Repeating a phase with identical inputs is safe. A changed published
   result is refused. Keep the report, submissions and working copies under
   the engagement retention policy.

Within each arm, compare `before` and `after` for the same saved outputs.
Compare arms separately within a review round. The [coverage rubric](../planning/replay/coverage.md)
defines agreement, detection and incomplete reviews. The range gives minimum and
maximum rates. Subtract the minimum from the maximum for the spread. The
`automatic` counts describe original group shapes, including ambiguous groups.
Support, novelty and format counts describe the second review. Human inspection
shares are per run and arm. Minutes and the strict budget check apply to the
whole review. Unmeasured time has no pass verdict. This path does not replace
the original report or change the harness measures.

**Publish a Replay report.** Finish collection for every run of the selected type,
then run the corresponding command after reviewing the group sheets.

```sh
python3 tools/replay.py report --repo DIR --assessment observability
python3 tools/replay.py report --repo DIR --assessment sre
```

The first command writes `STORE/stage-4/report.md`, the second
`STORE/sre/stage-4/report.md`. A combined engagement keeps both reports separate.
Keep the generated files in the store under the same retention rules as the sheets.
Edit decisions in the sheets and rerun the command to replace a report atomically.
It checks the freeze, ledger, inventory, collected files and comparison receipts,
then reads each completed run's decisions against the regenerated sheet. A missing
sheet, an invalid edit, an empty ledger or an unfinished run prevents publication.
Stopped runs use the ledger alone. Blocked and failed runs count beside completed
ones and require no decisions.

Agreement uses eligible, confirmed or resolved reference findings, excluding supplied
findings. Only equivalent decisions count toward agreement. A sample shows its share
and the lower bound over all eligible findings. The arm median and range use measured
completed runs, with the lower bound for sampled runs. Without a baseline the report
describes historical agreement under restricted evidence. Changed input findings
include a line diff with escaped newlines. Model counts describe the Model lines only.

```yaml
# STORE/sre/stage-4/eligibility.yml, filled
assessment: sre
reference_commit: bdaa634…        # the manifest's
findings:
  - {id: F-014, supplied: false, eligibility: unavailable, reason: the claim rests only on a read stage 4 made}
  - {id: F-015, supplied: false, eligibility: eligible, reason: null}
  - {id: F-019, supplied: false, eligibility: eligible, reason: null}   # unattributed; the record gives it to sre

# STORE/sre/stage-4/attribution.yml, filled
rows:
  - {id: F-019, creation_commit: a6876f6…, type: sre, reason: …, actor: engagement lead, date: 2027-07-02}
  - {id: F-020, creation_commit: a6876f6…, type: unresolved, reason: …, actor: engagement lead, date: 2027-07-02}
```

Schema of the sheet: [replay-eligibility.schema.yml](../schemas/replay-eligibility.schema.yml).
The record has the input record's form (`rows:`, each row `id`, `creation_commit`, `type`,
`reason`, `actor`, `date`).

**The population** the sheet covers is read from the manifest alone: the type's reference
findings (`reference_findings.files` of class `reference_finding`, the supplied ones included),
and each unattributed candidate (`unattributed_finding`) that the reference attribution record
gives to the type. A candidate attributed to the other type or `unresolved` is in no row: it is
outside this type's population, and `unresolved` keeps it out of both.

**Each command starts the same way**, in this order, and a step that refuses stops it:

1. The retention check, for the type (RT, RT15 included), before the manifest or the store is read.
2. For `eligibility`, `prepare` and `group`, which publish, the engagement's lock (below; RM22 when it
   cannot be taken), held until the command returns. Under it the retention check runs again, and
   its result is the one used; the repository must still be the folder locked (RM22).
3. `verify_store()` whole: the publication, the manifest through `read_manifest()`, shared context
   for a combined manifest, the inventory and every hash (RM01 to RM12). `prepare` runs its
   metadata part here (`verify_store_metadata()`: no stored file opened) and the hashing
   (`verify_payload()`) only once the gate below holds, before the freeze or the run (story 3.1):
   no client payload is read for a `prepare` the gate refuses. Each consumer reuses
   `verify_store()` rather than calling `read_manifest()` itself: the sheet is generated from the
   reference candidates and checked against their identities, so the stored candidates must be
   the ones the manifest lists before either is trusted, and the identities verify recorded for
   the store's folders and the manifest are kept and checked again when the stage-4 folder is
   opened to read or write the sheet, and when the manifest is replaced for the freeze.
4. The sheet and the record are read from the type's stage-4 folder, opened from the store down,
   never through a link, each folder the one `verify_store()` checked (RM09 otherwise). A file is
   missing only on a confirmed not-found error; one whose presence cannot be checked, that cannot
   be opened, a link, a folder or a special file refuses (RM09), never a pass.

**The first `prepare`** then checks, phase by phase, and stops at the first phase that refuses:

1. Presence: the sheet (RM13); for a combined reference the record (RM16); for a reference of one
   type no record (RM16).
2. The record's rows (RM16), with the validator `snapshot` uses for the input record
   (`attribution_refusals()`, story 2.5): each a mapping of exactly the six fields, filled; once
   per finding; the id of an unattributed reference candidate, never one the history settles or a
   finding not new at the reference; the type `observability`, `sre` or `unresolved`; the
   creation commit the manifest's, in full. Then every candidate has its row.
3. The sheet: its form (RM13), then together its coverage (RM14) and its values (RM15).
4. The record against the other type's frozen records (RM17): its manifest's input attribution
   and, once its first `prepare` froze one, its reference attribution record. The other type's
   manifest is read whole, through `read_manifest()`; only one confirmed absent freezes nothing.
5. The freeze: `frozen` is added to the manifest (below), which is replaced at once: a temporary
   file `.freeze.*.partial` in the manifest's folder, made `0600` and given the manifest's own
   permission bits (`snapshot` writes it `0644`; a mode a person narrowed stays narrow, never
   broadened), written and flushed (`fsync`), then renamed over the manifest. The manifest must
   still be the file `verify_store()` read, checked before the temporary file is made and again
   just before the rename (RM21 otherwise). A failure leaves the manifest as it was and removes
   the temporary file; one that cannot be removed is named in the refusal, never reported as
   removed, and the next `eligibility`, `prepare` or `group` refuses while it is there (RM07) until a
   person deletes it. `verify`, which holds no lock, ignores it: the manifest is
   replaced by a rename, so a temporary file is never read as the manifest.

```yaml
frozen:                            # the last field of the manifest, written by the first prepare
  date: '2027-07-16'               # UTC
  sheet: {file: sre/stage-4/eligibility.yml, sha256: …}
  attribution:                     # null for a reference of one type
    file: sre/stage-4/attribution.yml
    sha256: …
    rows: [{id: F-019, creation_commit: a6876f6…, type: sre, reason: …, actor: …, date: '2027-07-02'}, …]
```

The rest of the manifest stays as `snapshot` wrote it. The rows go into the manifest with the
hash, as the input record's do, so the other type's `snapshot` and `prepare` read them from the
manifest alone.

**After the freeze** (`group`, and every later `prepare`) the files are checked against it in
phases, each stopping at its first refusal: nothing frozen (RM19); the bytes, each file's hash the
frozen one (RM18); then, where the record is there, its rows read as the first `prepare` read them
are the manifest's frozen rows, finding by finding (RM23; matched by id, since neither record
fixes the order of its rows), since the other type reads those rows alone; when no row differs,
whatever the order,
then the frozen sheet holds against those rows, its population the type's reference findings and
the candidates the rows give it (RM23). The other type's store is never needed: its manifest is
read alone.

### One publication at a time

The commands that publish attribution or a freeze, `snapshot`, `eligibility` and `prepare` for
either type, `group` when checking and publishing sheets, and those that write the deletion inventory (`withdraw`, `reauthorize`, `purge-check --confirm`,
and `prepare --arm`, which registers a workspace and appends to a run ledger; stories 1.2a and 3.1), take one lock for
the engagement: an exclusive advisory lock (`flock`) on the
engagement repository's top folder, the folder `git rev-parse --show-toplevel` gives, opened as a
folder and never through a link. It is the same folder for both types, and it is not a file the
tool makes: nothing is written for it, and nothing is left when a command ends. A command takes
it after the retention check and before it reads any manifest, and holds it until it returns, so
that reading the manifests, checking for a freeze, checking (the other type's frozen records
included) and publishing are one step: of two commands that would publish contradicting
attributions, or two first `prepare`s of one type, the second reads what the first published and
refuses, or runs under the first one's freeze (RM17, RM18, RS24). The lock is released when the
command returns, refusing or not, and by the system when its process ends, however it ends.

- **Checked again under the lock.** The retention check runs before the lock is taken, so that
  an engagement whose leave has lapsed refuses at once, and again once it is held: a leave
  withdrawn, or expired, while the command waited refuses then (RT), before a manifest or the
  store is read. The repository must still be the folder locked, by path and by identity (device
  and inode): one moved, replaced or relinked while the command waited refuses (RM22, RS29), and
  that folder is the only one the command processes.
- **One folder, not every copy.** The lock is on one physical folder. Another clone, worktree or
  copy of the engagement repository is another folder with its own lock, and a command run there
  is not ordered against one run here, though both may publish to the same store. Every command
  that may publish for an engagement at the same time as another must run against the same
  control repository.
- **Bounded wait.** A command waits up to 60 seconds for the lock, then refuses (RM22; RS29 for
  `snapshot`) and reads nothing: run it again when the other has finished.
- **Fail closed.** Where `flock` does not exist, or the file system does not support it, the
  command refuses (RM22, RS29); it never runs unlocked. A file system that accepts `flock` but
  does not hold it between machines (some network file systems) is not supported: run the
  commands of one engagement on one machine.
- **Advisory.** The lock orders the tool's own commands. A person editing the sheet, the record or
  a manifest by hand is not stopped by it; the freeze checks (RM18, RM23) and the manifest's
  identity check (RM21) are what catch that.
- `verify` publishes nothing and takes no lock. A manifest is replaced by a rename, so
  it reads either the old one or the new one, whole. Unlocked, it checks a file's identity more
  than once; a legitimate replacement (a `prepare` freezing) that lands between two of those checks
  makes it refuse with RM09 (it "changed while it was checked") or, when the manifest file is
  replaced between its check and its read, with RM01 (it "changed while it was read"): which one
  depends on the check that finds the change. Either refusal is safe, nothing
  is taken from a half-read state, and running the command again reads the new manifest whole.

| ID | Refuses when |
|---|---|
| RM13 | The sheet is missing (at `prepare`), is not YAML or cannot be decoded as text, has a key twice, or is not its form: exactly `assessment` (the type), `reference_commit` (the manifest's) and `findings`, a list of rows, each exactly `id` (`F-NNN`), `supplied` (`true` or `false`), `eligibility` and `reason` |
| RM14 | The sheet does not cover the type's reference population once: a finding without a row, a row given twice, an id that is not in the population (unknown, a context finding, or a candidate the record gives to another type or `unresolved`), or a row whose `supplied` is not the manifest's |
| RM15 | A row's `eligibility` is not `eligible`, `unavailable` or `uncertain` (null, not filled, included), a finding not eligible has no reason, or a reason is not text (a placeholder included) |
| RM16 | For a combined reference, the reference attribution record is missing, not usable (not YAML, a key twice, not `rows:` a list), or a row does not hold (a field missing, extra or malformed, a duplicate, an id that is not an unattributed reference candidate, a type other than `observability`, `sre` or `unresolved`, a creation commit other than the manifest's), or a candidate has no row; for a reference of one type, a record is there |
| RM17 | A row of the reference attribution record gives a finding (by id and creation commit) a type other than the other type's frozen input or reference attribution record does, or the other type's manifest is there and cannot be used |
| RM18 | After the first `prepare` (`prepare` and `group`): the sheet's or the record's `sha256` hash is not the frozen one, a frozen file is gone, or a record is there and none was frozen |
| RM19 | `group` runs before the first `prepare`: nothing is frozen |
| RM20 | `eligibility` runs when the sheet or the record is already there, or the sheet is frozen |
| RM21 | A file cannot be written: the sheet or record (what was written is removed; what could not be is named as left), or the freeze (the manifest is left as it was, and it is replaced only when it is still the file read; a temporary file that could not be removed is named as left) |
| RM22 | The engagement's replay lock cannot be taken (`eligibility`, `prepare`): another command holds it past the 60-second wait, or this system cannot lock (no `flock`, or no way to open a folder without following a link); or, once it is held, the repository is no longer the folder locked |
| RM23 | After the freeze: the reference attribution record, whose hash is the frozen one, does not give the manifest's frozen rows, by finding id (their order is not compared); or the frozen sheet does not hold against the frozen rows (its population) |

RM07 (in `verify_store()`) also refuses, for `eligibility` and `prepare`, which run under the
lock, a temporary `.freeze.*.partial` beside the manifest: a freeze that failed or was interrupted
left it.

Exit 0 when the sheet is written, frozen or found unchanged; 1 refused (one line per reason,
`where: RULE message`, on standard error); 2 on a usage error.

## Prepare

`prepare --arm baseline|candidate --kit-commit C --runner DIR` makes one run of the type
(`--assessment`): its workspace, under the runner folder, and its entry in the type's run ledger.
`--kit` is the kit repository the arm's commit `C` is read from (default: the kit this tool is in);
`--runner` an absolute folder on the runner, apart from the repository and the store, where the
workspace is made as `TYPE-RUN` (`observability-baseline-1`). `--kit-commit`, `--runner` and
`--kit` go with `--arm`, and `--arm` needs the first two (exit 2 otherwise). It runs under the
engagement's lock ([One publication at a time](#one-publication-at-a-time)), after the retention
check and the metadata part of `verify_store()` (below), in phases that each stop at their first
refusal; nothing is registered or made before phase 5:

1. **The ledger** (`replay/runs.yml`; `replay/sre/runs.yml` for SRE) read whole, never through a
   link (RL01, RL02); its runs one to one with the type, each other and the deletion inventory
   (RL03); continuing the copy committed at HEAD (RL04); prepared under the manifest's freeze
   (RL05). A ledger not there is empty, unless HEAD holds one (RL04).
2. **The kit** at `C`, read from its repository with git, nothing checked out (RL06): every entry a
   regular file at a safe path, never a link or a submodule; its version from `README.md`'s status
   table, as `scripts/version.sh` reads it. An arm runs one kit: once the ledger holds a run of the
   arm, `C` must be that run's commit and tree (RL12), so an arm's runs never mix harness versions.
3. **The eligibility gate** of story 2.4: the first `prepare` freezes the sheet and record, a later
   one checks them against the freeze (RM13 to RM23). The run is prepared under that freeze. Only
   once the gate holds are the stored files opened and hashed (`verify_payload()`, RM09 to RM11,
   and the reference evidence index of D14): no file of the snapshot or the reference, nor the
   index or the input attribution record, is read for a `prepare` the retention check or the gate
   refuses. Before the gate, `verify_store_metadata()` checks the publication, the manifest, the
   provenance, shared context and the store's inventory (folders listed, entries checked with
   `lstat`), and opens no stored file.
4. **The run id**: `ARM-N`, `N` one more than the highest of the arm's ids in the ledger and in the
   inventory's registrations of the type. An id registered by a preparation that failed is not
   given again, so a ledger may skip one; no id is in a ledger twice (RL03) or appended twice
   (RL07). This holds while the inventory and the ledger continue their copies committed at HEAD
   (RI11, RL04), as story 1.2a's guarantees do: a control file restored to an older state that
   was never committed is not detected, and could give an id again.
5. **The registration**: `register_workspace()` publishes the workspace's path in the deletion
   inventory (RI04 to RI11) before anything is at it, so purge-check lists it whatever happens
   next.
6. **The workspace**, made by handle from the runner folder the registration recorded (its device
   the one recorded, the path its own, nothing at it: RL10), every object recorded as it is made:
   - the snapshot's files, at the engagement's own paths. Each is read from the store by handle,
     its `sha256` hash checked against the manifest before it is written, and read back after (RL08);
     nothing of the reference is copied. They are read-only (`0444`), but the **working copies**
     (`0644`): the state file, `owner-questions.md` of the working folder, and every finding
     (supplied, context, unattributed), chosen by the class and path the verified manifest gives,
     never by a file's content. For SRE the state is in `assessment/sre/` and the findings and
     owner questions in `assessment/`, so a combined engagement's context findings are writable
     in `assessment/findings/`. The working folder's `findings/` is made when the snapshot has none;
   - the **state file's working copy** is the input's text with stage 4's status set to `draft` and
     a `replay:` block (`arm`, `run`) appended; every other byte, comments included, is kept, and
     the copy must read as the input's state with exactly those two changes (RL09: not YAML, a key
     twice, a flow mapping, a `replay` block already, no single stage 4, stage 4 confirmed);
   - the **instructions**, `CLAUDE.md`, rendered by the running tool's renderer (story 3.3a,
     `tools/replay_instructions.py`), read-only (RL10 when it cannot be rendered);
   - the **kit** at `C` in `kit/`, each file the commit's bytes, read-only (`0444`, `0555` when
     executable), its folders made read-only (`0555`) once filled;
   - a **local git repository** of its own with no remote: `.git` written by hand (`HEAD` on
     `main`, a `config` with no remote, empty `objects/` and `refs/`), with no commit; git must
     give the workspace as the top level and list no remote (RL10);
   - each file's mode is set on its descriptor (`fchmod`) and read back, whatever the process's
     umask; a mode not as stated refuses (RL10);
   - last, every folder of the workspace, then the runner folder, flushed to disk (`fsync`), so
     the ledger never names a workspace whose entries a crash could lose; one that cannot be
     refuses (RL10), and the registration stays.
7. **The ledger entry**, appended last: the ledger read again under the lock, and on that read its
   continuity with HEAD (RL04), the run id in neither the ledger nor, for another path, the
   inventory (RL07), and the new ledger whole (RL03, RL05); then published as the inventory is,
   a temporary file renamed over it (RL11).

Before checking the local repository and again before publishing the ledger, `prepare`
checks all workspace folders and files by path and identity. It also reads back and hashes
the snapshot copies, instructions and kit files. A missing or replaced file, or a hash
mismatch at these checks, stops publication (RL10).

Once the workspace is registered, and before anything is made at its path, `prepare` records
the preparation as **pending** in the inventory (its `pending`), durably; if that cannot be
written, nothing is made (RL10). A pending preparation is **settled** (the inventory's
`settled`) only once the run is in the ledger (`prepared`), the workspace is retained whole
(`retained`), or everything made was verified removed (`rolled_back`). Prepared or retained is
settled only after a last look establishes the workspace still where it was registered: the
runner folder it was made in, by identity, holding at the workspace's name the folder prepare
made, by identity. If it has moved, or that cannot be told, nothing is undone (the ledger may
name the run) and the preparation stays pending, which the refusal says (RL10 after the run is
appended, RL11 when publication is uncertain). A settlement that is not written leaves the
preparation pending, and the message says so; one whose publication or durability is uncertain
is reported as uncertain, never as pending. "Not written" is said only when the inventory read
again shows the entry absent: a write that reports a failure is read again, as the ledger's is,
and one whose entry is there is reported as in the inventory, with the same words for a pending
record, a settlement and a cleanup: whether it survives a crash is not established. One that
cannot be read again is reported as uncertain. A temporary file such a failed write could not
remove is named in each of these cases. Until then purge-check
refuses the confirmation (RP10) and never takes that workspace for deleted, its path gone or
not ([purge-check](#purge-check)): a crash, an interruption the command cannot handle, or a
record that cannot be written all leave the preparation pending, so nothing between the first
copy and the settlement can pass as an ordinary deleted workspace.

While the ledger entry is known to be unpublished, a failure or interruption rolls back
only objects this invocation made that still match their recorded identities. What it could
not remove (an object moved, replaced or held) is recorded, before `prepare` returns, in the
inventory's `cleanups` with the registered path, and the preparation is not settled: purge-check
refuses (RP10) until a person deletes what is left and gives `--resolved PATH`. If that record
cannot be written, the refusal says so and the preparation stays pending, which purge-check
refuses the same way. In all cases the inventory retains the registration for `purge-check`.

Once the ledger link or rename may have succeeded, `prepare` retains the workspace.
An interruption around that operation or a failed directory flush leaves the outcome
uncertain (RL11). If the directory flush succeeded and a later step failed, RL11 reports
that the ledger was durably published. Check the ledger and any reported temporary path
before retrying. The retained workspace remains subject to the same deletion policy.

```yaml
# replay/runs.yml
ledger: 1
assessment: observability
runs:
  - run: baseline-1
    assessment: observability
    arm: baseline
    kit_version: 0.24.0                  # README.md's status table at kit_commit
    kit_commit: 5f1c…                    # in full
    kit_tree: 9a0e…
    workspace: /srv/runner/observability-baseline-1   # as registered in replay/inventory.yml
    decision_ref: D-14                   # the leave it was prepared under
    prepared: '2027-07-16'               # UTC, the registration's day
    frozen: {sheet: 3b7d…, attribution: null}   # the manifest's freeze it runs under
    outcome: null                        # completed, blocked, failed or stopped when it ends
    collection: prepared                 # running, collected or discarded later
```

Schema: [replay-ledger.schema.yml](../schemas/replay-ledger.schema.yml). After `prepare`, only
`preflight`, `outcome` and `collection` may change. The first field is optional for older runs and
absent until a check. It holds the latest result (`passed` or `refused`) and `network_attested`.
A saved result never authorizes a launch.
Everything else is the run's identity and is checked against HEAD (RL04). A run's entry and its
inventory registration match one to one: the same type, run id, path, leave and day (RL03).

**What prepare does not do.** It does not check the runner's environment before a run (no
credentials, the agent mode, the network: story 3.2), start an agent, stop one (story 1.2b) or
collect a run's outputs (story 3.4a). The instructions use the arm's committed
template when available. The running tool renders it without executing the arm's code. The workspace repository has no
commit: a harness that reads its own version from git there finds none.

| ID | Refuses when |
|---|---|
| RL01 | The run ledger cannot be read: it is a link, not a regular file, cannot be opened or decoded, is not YAML, or has a key twice |
| RL02 | The ledger is not a whole record of its form: exactly `ledger` (1), `assessment` and `runs`, each run exactly its twelve fields, each of its kind |
| RL03 | The ledger's runs contradict each other, its type or the inventory: the ledger or a run of the other type, a run id not of its arm, a run id or workspace listed twice, a run with no registration in the inventory or not the one registered (path, leave, day); or the inventory cannot be read when the run is appended |
| RL04 | The ledger does not continue the copy committed at HEAD (a committed run removed, moved or with its identity changed; the ledger missing while HEAD holds one), or that cannot be checked |
| RL05 | The eligibility freeze does not hold for the ledger's runs: runs in the ledger and no freeze in the manifest, or a run prepared under another freeze or before it |
| RL06 | The kit cannot be read at the arm's commit: no such commit, a value that reads as an option, a link, submodule or unsafe path in its tree, a file that cannot be read whole, or no version in its README |
| RL07 | The run id to append is in the ledger already, or registered in the inventory for another workspace |
| RL08 | A snapshot file cannot be copied as the manifest lists it: the stored file cannot be read or is not the manifest's bytes, or the copy read back is not what was written |
| RL09 | The state file's working copy cannot be made with only the permitted changes, or is not that text when read back |
| RL10 | The workspace cannot be made: no registration for it, the runner folder not on the recorded device or reached through a link, something at its path already, a folder or file of it not the one made or not its bytes, a file's mode not the one stated, the instructions cannot be rendered, it is not a git repository of its own with no remote, or its folders cannot be flushed to disk |
| RL11 | The ledger write failed, its outcome is uncertain, or preparation was interrupted after publication. The message identifies whether the workspace was retained |
| RL12 | An arm's runs do not share one kit commit and tree: `--kit-commit` gives another commit or tree than the arm's runs in the ledger, or the ledger holds two for one arm |

Exit 0 when the run is prepared; 1 refused (one line per reason, `where: RULE message`, on
standard error; the kit repository's path for RL06, the workspace's for RL08 to RL10, the
ledger's for the others);
2 on a usage error.

## Runner lifecycle

Run `tools/replay.py stop --repo DIR` to stop active runs in both assessment types.
This works after expiry, after withdrawal and with missing or malformed retention data.
Repeat it after an interruption. It marks active runs `stopped` and `discarded`, lists
their workspaces for deletion and waits for the runners to release them. Use
`purge-check` to account for the copies. Stop never collects or removes a workspace.
If it reports an error, check the runner and retry. No process ID from the ledger
or the workspace is used to signal a process.

`launch` checks the leave, frozen inputs, prepared run and workspace registration
under the engagement lock. Supply the same kit repository as for `prepare` if different
from this checkout. The controller uses the recorded commit, verified manifest and
original state to build the expected workspace. Only the run identity, workspace path,
expected tree (names, modes and hashes), state path and attestation go to the runner.
The controller keeps the store and ledger outside the runner.

For each launch the operator must first confirm that the runner can reach only the
approved model endpoint and supply `--attest-model-only`. The tool makes no network
probe. A missing attestation, failed check or missing adapter leaves the run prepared.
The ledger stores no environment values or raw runner output.

### Site adapter

D12 leaves the isolation technology to the operator. Install a trusted executable
at `/usr/local/libexec/replay-runner` on the controller. The kit supplies the checks,
not a site-specific container or VM. The controller invokes this fixed executable
with the registered workspace as its current directory and a minimal environment.
Keep stdout and stdin exclusively for the supervisor. The adapter must

1. Enter the approved boundary with just the prepared workspace mounted at the
   same absolute path, in a dedicated parent. Keep the tree exclusive and the
   mounts, identity and configuration fixed until the worker exits. Preserve the
   supervisor pipes and process group so termination stops the entire run.
2. Set the worker's final environment including a fresh absolute `HOME`. Use trusted
   installed copies of the current checks outside the workspace, with isolated
   Python imports. Derive the absolute worker command and the complete inventories
   from the effective configuration. Include all possible store mount locations,
   even when absent. An unknown inventory must cause refusal.
3. Call `replay_preflight.run(argv, tool=..., servers=..., credential_files=...,
   repositories=..., store_roots=...)` in that environment. See
   [the inventory contract](replay_environment.py). The helper runs both checks
   on the same workspace. On approval it waits for the controller to recheck
   retention, locks and ledger and reserve the run. Only then does it replace
   itself with the worker. No workspace script or CLI option selects the adapter.

After preflight, the launcher reserves the workspace by creating an empty
`.git/replay-started` marker exclusively, then writes `running` before starting
the worker. Keep the marker until workspace deletion. A stale `prepared` ledger
cannot restart a reserved workspace. After an interruption or ledger rollback,
`stop` reconciles that entry as stopped and discarded. Prepare a fresh run.

The detached watchdog inherits the engagement lock through startup and holds
a lock on the workspace through process group cleanup. It survives a controller
restart. A separate group leader reports the worker's exit status and stays alive
until the watchdog ends the whole group, including any remaining descendants,
even on successful exit. Only then does the watchdog release the workspace.

The runner adapter
requests each progress round with a single `?` byte on stdout and waits for
`+` on stdin before proceeding. Reserve these pipes for control. Keep the worker
and its subprocesses in its process group. Exit 0 means completed, 2 blocked,
other codes failed. These outcomes await collection (3.4a).

The watchdog rechecks permission before each round and while idle. The UTC
deadline is the midnight following the inclusive `delete_by`, capped at the
deadline at launch. On loss of permission, expiry or a stop request, the
watchdog ends the worker group before final bookkeeping. A manual stop wins
over a concurrent completion. The inventory keeps every workspace registration.

## Collect a finished run

```sh
tools/replay.py collect candidate-1 --repo /engagement --kit /kit --assessment sre
```

Use the same kit repository as prepare (default this kit), assessment (default
observability) and optional `--decisions FILE`. Wait for the watchdog to finish.
Collection takes both locks and checks the leave, store, freeze, ledger and settled
registration. A finished run has `collection: running` and an outcome of
`completed`, `blocked` or `failed`. A stopped run stays discarded.

Under `STORE[/sre]/stage-4/runs/ARM-N/`, the manifest's state path determines the
locations of the following files.

- The run state and shared question register are required. Stage 4 notes (`stage-4-notes.md`) and progress
  (`progress/stage-4.md`) go beside the state when present.
- The working folder holds `owner-questions.md` and `findings/F-N.md` (one
  or more digits), including context copies. For SRE this is the parent of
  the state folder. A runner may also write `transcript.md` at workspace root.
- The controller writes `collection.json` with run, assessment, workspace device
  and inode, `sha256` by relative output path and `findings` by frozen finding
  path (`kept`, `changed` or `dropped`). The manifest still defines each finding's
  class. The receipt also records the following comparison results.

| Field | Meaning |
|---|---|
| `outcome` | The ledger's `completed`, `blocked` or `failed` result, even when stage notes disagree. |
| `context` | Status by original context finding ID. A model edit changes the status and leaves the ID and class intact. |
| `would_ask` | Events in first mention order, each with `qid`, `wording` and boolean `asked_again`. An open ID from either type counts once. Register wording takes priority over a state mention. New IDs follow the shared sequence. |
| `would_check` | One classification per Would check row in notes order, including repeats. Missing notes produce an empty list. |

An appended question row may use `Q-02 (re-ask)` only if `Q-02` is open in the
frozen register. Replay also accepts `Q-02 (re-ask, 2024-02-29)` and
`Q-02 (re-asked 2024-02-29, SRE stage 4)` with a valid calendar date.
The event keeps the original ID and the wording from the appended row.
An Answer such as `open; partial: one region checked` leaves the question
open unless the Decision cell references a decision. A partial answer
without the explicit open marker does not qualify.

The collector reads `## Would check` and numbered headings such as
`## 6. Would check`. Elsewhere in the notes, a line starting with
`**Would check.**` can introduce the same four-column table. Explanatory
text may follow the label on that line. The next heading or bold paragraph
label ends the block. Fenced examples and inline mentions do not start a block.

Keep one controller version throughout a comparison.
A changed parser can produce a different receipt for the same files. Verification
refuses that difference, so finish older comparisons with the original version.

Checks use the frozen `scan.md` and `stage-3-gap.md` for observability, or
`sre/inventory.md` and `sre/stage-3-gap.md` for SRE. An exact match on kind,
source, query or path, and purpose wins (`not new`). A compatible incomplete
entry gives `comparability unknown`, as does a missing or unparseable catalog.
All known differences or valid empty catalogs give `new`. A store read or
digest failure stops collection. A retry recomputes the receipt from the
published bytes, frozen inputs and ledger before cleanup.

Keep the workspace idle. The collector rejects links, special files and
unexpected output paths. It uses the prepared tree to recognize inputs and
kit files and excludes local Git metadata from the copy. It stages files in
`runs/.ARM-N.partial`, verifies the bytes, renames the directory, then records
`collected` before deleting the workspace. Run the same command again after
an interruption. Staged prefixes must match, an existing publication must
agree and cleanup can resume on the same workspace. Registration stays in
the inventory even after deletion. On expiry stop processing and use
`purge-check` to locate the store (including staging) and any remaining workspace.

## Withdrawal and deletion

A leave ends by expiry or by a withdrawal, and then everything under it is deleted (FR3). Story
1.2a builds the record of both, apart from the retention record: `replay/retention.yml` is a file
a person writes and may replace, so it cannot be the only evidence that a leave was withdrawn or
of what to delete.

### The deletion inventory

`replay/inventory.yml`, in the engagement repository beside the record, is control metadata (no
client data): commit it, and never edit or delete it. The tool writes it, under the engagement's
lock, from a temporary file renamed into place, only as a whole record; entries are only ever
added.

```yaml
inventory: 1
stores:            # every store a snapshot wrote to, recorded before it copied anything
  - {store: /srv/replay-store/engagement-x, device: 16777232, decision_ref: D-14, recorded: '2027-07-01'}
workspaces:        # every workspace, registered before anything is made at its path
  - {path: /runner/engagement-x/observability-baseline-1, device: 16777232, assessment: observability,
     run: baseline-1, decision_ref: D-14, registered: '2027-07-02'}
transitions:       # each transfer of a store's data to a later decision (reauthorize)
  - {store: /srv/replay-store/engagement-x, from_ref: D-14, to_ref: D-16, date: '2027-07-10',
     record_ref: D-14}
withdrawals:       # each leave withdrawn, once; the first entry and its date are kept
  - {decision_ref: D-16, withdrawn_ref: D-18, date: '2027-07-20'}
purges:            # each confirmed purge
  - {date: '2027-08-01', attested_by: the engagement lead, decision_refs: [D-14, D-16],
     stores: [/srv/replay-store/engagement-x], workspaces: [/runner/engagement-x/observability-baseline-1],
     attested: [backups of the store, wherever they are kept, ...]}
     # resolved: [PATH, ...]: only when the confirmation reconciled a preparation (--resolved)
pending:           # written once it has an entry: each preparation, before anything is made (story 3.1)
  - {path: /runner/engagement-x/observability-baseline-1, assessment: observability, run: baseline-1,
     recorded: '2027-07-01'}
  - {path: /runner/engagement-x/observability-baseline-2, assessment: observability, run: baseline-2,
     recorded: '2027-07-02'}
settled:           # each pending preparation settled: prepared, retained or rolled_back
  - {path: /runner/engagement-x/observability-baseline-1, assessment: observability, run: baseline-1,
     outcome: prepared, recorded: '2027-07-01'}
cleanups:          # written once it has an entry: what a failed prepare could not remove (story 3.1)
  - {path: /runner/engagement-x/observability-baseline-2, assessment: observability, run: baseline-2,
     residual: ['/runner/engagement-x/observability-baseline-2 (the one made is no longer at its name: ...)'],
     recorded: '2027-07-02'}
```

Paths are canonical (links and `..` resolved once), dates are UTC days, and `device` is the device
number of the store, or of the folder a workspace is made in, when it was recorded. Schema:
[replay-inventory.schema.yml](../schemas/replay-inventory.schema.yml); the tool is the authority
and also checks what a schema cannot (RI03): each store and leave once, each workspace path and
each run (type and id) once, no workspace inside another or inside a store, no store or workspace
inside the repository (checked each time the inventory is read, not only when an entry is
written), a store's transitions one-to-one (one from a leave, one to a leave, never to itself)
and without a cycle, each carrying retained data (followed back, its chain starts at an entry of
the same store) and naming as `record_ref` the leave it leads from, a leave withdrawn once and never by itself, a leave or a workspace purged at
most once, a purge only of registered workspaces and never of nothing, a pending preparation, a
settlement and a cleanup only of a registered workspace, its type and run the registration's, each
once per path, a settlement only of a pending preparation and never of one with a cleanup, and a
preparation's lifecycle whole: registered, then pending, then at most one of settled or
reconciled (never both); a cleanup only of a pending preparation; a path in a confirmation's
`resolved` only of a pending preparation, of a workspace that confirmation confirms deleted, once
across all confirmations; a confirmation that confirms deleted a workspace whose preparation is
not settled reconciles it; each step dated on or after the one before it (registration, pending,
cleanup, settlement or the reconciling confirmation, and a confirmation of a settled workspace on
or after its settlement). A decision ref is text, never null, in a list too (RI02). An inventory with no
`pending`, `settled` or `cleanups` reads as one with none, and a confirmation with no `resolved`
as one that reconciled nothing.

Every reader reads it whole, under the one policy for the control files (the record and the
inventory alike): opened from the repository's root down, folder by folder, each folder and the
file never through a symbolic link, the file a regular one and the one checked, a key given twice
refused. One that cannot be read or is not whole is never taken for absent: processing refuses
(RT17), and `withdraw`, `reauthorize`, `purge-check` and `register_workspace()` refuse with its
RI reason.

**Processing reads it.** The retention check refuses (RT16) when the inventory records a
withdrawal or a purge of the record's `decision_ref`, or of a leave the store's data passed
through to reach it. A record restored from before the withdrawal (`withdrawn_ref: null`) is a
stale copy, and restoring it never resumes processing. Retained data is bound to the leave it was
retained under (RT18): each store entry is written with the leave of the snapshot that wrote the
manifest, under the lock, before the snapshot copies anything; the record's `decision_ref` must
be that leave, or the end of the recorded transitions from it, for every entry of the store not
purged, and with a manifest there at least one entry must exist. A record repointed by hand to
another decision refuses. Every consumer of a snapshot binds the snapshot it reads as well
(`verify_store()`, [Verify](#verify) step 4): the manifest's own leave, its date and the store's
device against that leave's entry.

### What the inventory guarantees

- **Against a stale record.** While `replay/inventory.yml` is intact, a withdrawal or a purge
  recorded in it refuses processing whatever `replay/retention.yml` says (RT16).
- **Against a stale inventory, only what git can show.** The processing check compares the
  working inventory with the copy committed at HEAD (one `git cat-file`): every part must start
  with the committed part, since entries are only ever added, and a missing inventory while HEAD
  holds one refuses (RT17). The same check comes before every authoritative entry: `withdraw`,
  `reauthorize` and `purge-check --confirm` append nothing to an inventory that does not continue
  the committed copy, or when that cannot be checked (RI11), since a confirmation recorded against
  it could omit what was registered; the listing alone goes on, and says so, for recovery. An
  older copy restored before the newer one was committed, an older
  copy committed again, history rewritten, or a copy on another branch only, is not detected:
  commit the inventory after every command that writes it.
- **Missing is not empty.** A missing inventory refuses processing while a manifest of either
  type is there (RT17). A retention record on its own is not replay activity: nothing writes the
  inventory before the first snapshot, which creates it under the lock.
- **Fresh engagements only.** Data retained by an earlier release has no store entry, and
  processing refuses (RT17 with no inventory, RT18 with one); `reauthorize` refuses it too (RA09).
  Delete it (`purge-check` lists the store the record names), then snapshot again.
- **Durability.** An entry counts as written once it is renamed or linked into place and
  `replay/` is flushed to disk. When the flush fails the outcome is reported as not established
  (the entry may be there): the command refuses as if nothing were written, and nothing that
  depends on it runs (no copy into the store, no workspace, no rewrite of the record). A retry
  that finds its entry there already (the snapshot's store entry, a withdrawal, a pending
  transition, a confirmation) flushes the inventory and `replay/` again before it relies on it,
  and refuses the same way when that fails (RS30, RW09, RA12, RP08): an entry found is never
  taken for a durable one. A temporary file that cannot be removed after a durable publication is
  reported apart, and the command goes on.
- **What provenance checks, exactly.** Each consumer checks, against the inventory (RT18,
  [Verify](#verify) step 4): the manifest's leave has an entry of this store; that leave is not
  purged; its recorded transitions lead to the record's leave; the manifest's `written_on` is not
  earlier than the entry's `recorded` day; the store is on the entry's device. With the hashes of
  the manifest, that is all: it does not identify one publication among others. Two snapshots of
  the same store, leave and day (a backup of an earlier attempt restored over a later one, say)
  cannot be told apart by it; a snapshot restored under a purged leave, written under another
  leave, older than its entry, or on another volume, is refused. The snapshot checks the store's
  device against an entry it finds, and against the store's entries not purged (RS30).
- **A store is one device at a time.** A store's current incarnation is its entries not purged:
  `snapshot` refuses to register a leave on another device than those (RS30), and `purge-check`
  checks a store against that device, or, once every entry is purged, the device of its latest
  entry. A volume replaced at the same path after a purge is a new incarnation: the purged
  entries' devices are history, verified deleted when they were confirmed.
- **One repository for the whole transaction.** Every read and every publication under the lock
  opens the repository folder and `replay/` as the lock and the first read found them: a
  repository replaced after the lock was checked refuses the publication, and nothing is written
  in either copy (RS30, RI10, RW09, RA12, RP08). The snapshot's copy itself works by handle, from
  the store `note_store()` registered (device and inode, never through a link) and `replay/` as
  the lock found them ("Publication in two steps"): it writes nothing anywhere else, and a store
  or repository, or any folder the publication writes in, no longer at its path, before the copy or
  at any check during it, refuses (RS31), and the undo says whether it rolled back, in part, or
  could not establish it ("Publication in two steps").
  Every writer checks continuity with HEAD on the very inventory it appends to (RI11; RS30 for the
  snapshot), not only on the one its retention check read.
- **Path-based checks have limits.** `purge-check` sees only what the paths and devices recorded
  show (below): data copied elsewhere, a store moved and its folder recreated on the same device,
  backups and provider copies are the person's to attest.

### withdraw

`withdraw D-NN` is the mandatory transition for a withdrawal: the person records the withdrawal
in the register first, then runs it. The tool checks that `D-NN` is exactly one decision of the
register, not what it says: that the decision withdraws this leave is the person's judgment, as
is recording it in the register. It takes the engagement's lock (RW08), and under it checks,
before anything is written: the inventory whole (RI01 to RI03) and continuing the copy committed
at HEAD (RI11); the record a regular file in
`replay/` (read under the control files' policy), YAML, a mapping without a key given twice, whose
`decision_ref` names the leave (RW06; its other fields are not checked, so a damaged record is
withdrawn all the same); `D-NN` not the leave's own decision (RW02) and exactly one decision of
the register, by the gate's register rules (RW03 to RW05); and the leave not withdrawn by another
decision, in the inventory or in the record (RW07).

Then it publishes, the inventory first: the withdrawal, with its date, is the durable evidence,
and refuses processing on its own (RT16). Only once it is durably written (RW09 otherwise, the
record left as it is), `withdrawn_ref: D-NN` in the record, rewriting that line only (every other
line, comments included, as it was; the line is added when absent), and only when the result
reads as the same record with `withdrawn_ref` set; otherwise the record is left as it is and the
output says why, on a retry too. A crash or a failure between the two leaves the inventory's
entry, so processing already refuses; running `withdraw D-NN` again completes the record, once
the entry is flushed to disk again (RW09 otherwise, the record left as it is). A retry with the
same decision keeps the first entry and its date and writes nothing when both already say so; another decision refuses (RW07). After the inventory records the withdrawal,
`withdraw` calls `stop` under the same lock before updating the retention record.
A retry calls it again, including after a crash between the inventory write and stop.

### reauthorize

`reauthorize D-NN` transfers the data retained in the record's store from the record's leave to a
later decision of the register, which then authorizes processing it (decided for story 1.2a). As
with `withdraw`, the tool checks that `D-NN` is one decision of the register; that it authorizes
this data is the person's judgment. It takes the engagement's lock (RA11), and under it checks,
before anything is written: the inventory whole (RI01 to RI03) and continuing the copy committed
at HEAD (RI11); the record names its leave and an absolute store (RA06); `D-NN` exactly one decision of the register (RA03 to RA05). A transition
recorded from the record's leave to another decision refuses until it is completed (RA10); one to
`D-NN` is a retry, below. Otherwise: `D-NN` is not the record's leave (RA02); the leave, and every
leave the data passed through, is neither withdrawn nor purged, in the inventory or the record
(RA07: withdrawal means deletion, never a transfer); `D-NN` is neither withdrawn nor purged, and
the data never passed through it (RA08: no cycle); a manifest is there and every store entry not
purged leads to the leave (RA09). Then the data itself, in this order. First the leave that
authorizes reading it: for each type whose manifest is there, the whole retention check holds
(expiry, withdrawal, the types the leave covers, the store, the inventory) under the record's
leave, or, completing a pending transition, under `D-NN`, to which the inventory has passed the
data (RA13: nothing of the data is read otherwise). Then each type's publication, both types, from
the listings alone (no file opened, as `purge-check` lists the store): absent, complete, or
incomplete (a marker, a temporary file, a folder without its manifest or the reverse), which
refuses (RA09). Last, each complete snapshot is in the store whole and bound to the leave, as
`verify` checks it, every hash included (RA09: no data from before the inventory, nothing retained
under another leave, nothing deleted with its manifest left, no publication left half-way).

Then it publishes, the inventory first: the transition (the store, the leave it leads from and
to, the day, and the leave the record named). From then on the data refuses processing under the
old leave (RT18), whatever the record says. Only once it is durably written (RA12 otherwise),
`decision_ref: D-NN` in the record, that line only. The command reports the transfer recorded,
not processing resumed: processing under `D-NN` still needs the whole retention check to hold
(its expiry, the store, the register; `replay.py retention` says). A crash between the two leaves
the data usable under neither: not under the old leave (the transition is recorded), not under
the new one before the transition is (the record changes last). Running `reauthorize D-NN` again
completes the record, the first entry and its date kept, once the entry is flushed to disk again
(RA12 otherwise) and the checks above (RA07 to RA09) hold now, the pending transition set aside:
a withdrawal or a purge recorded since, or the data deleted since, refuses the completion. When
both already say so nothing is written. Transitions chain: D-14 to D-16, then D-16 to D-18;
processing accepts the store when they lead one-to-one from the leave the data was retained
under to the record's `decision_ref`. Every processing command checks the chain (RT16, RT18).
`purge-check` lists by store whatever the chain, and its confirmation covers every decision in
it.

### Registering a workspace

`register_workspace(retention, assessment, run, path, held, seen, today=None, decisions=None)` is
for `prepare --arm` ([Prepare](#prepare)): under the engagement's lock (held, the descriptor `engagement_lock()`
returned, its identity in seen), before it makes the workspace or copies any client data into it.
It does not trust the caller's retention: once the lock is checked it runs the retention check
again, for the type, under the lock, and uses that result. It returns the canonical path once its
entry is durably published, or the refusals, and then nothing is written and the caller makes
nothing. Each phase stops at its first refusal: the lock (the descriptor is the repository
folder's and holds its flock, RI04); the type (RI05); the retention check (RI09 names its
reasons); the run id (RI05); the path absolute and apart from the repository and the store
(RI06); nothing at the path yet (RI07: a workspace is registered before it is made, so nothing at
its path escapes the inventory); the inventory whole (RI01 to RI03), the path apart from every
store it lists (RI06), the path and the run not registered, and the path neither inside a
registered workspace nor holding one (RI08); the folder it is made in there, its device recorded
(RI07); then the entry, durably (RI10).

### purge-check

`purge-check` needs no retention check and takes no lock to list: it works with the record
expired, withdrawn, missing or malformed. It lists every store of the inventory and the one the
record names, when it names one and the record can be read under the control files' policy, with
both types' store folders in each (`stage-4/`, `sre/stage-4/`); every registered workspace; and
what the tool cannot see, which a person attests: backups of the store, copies the model provider
retains under its own terms, and any other item the leave names (`--attest TEXT`, repeatable). It
then checks what it can see, without following a link or reading a file's content, each path
pinned to what was recorded:

- a store is verified deleted when it is empty, opened once without following a link, on the
  device recorded, listed through that descriptor and still the folder at its path after the
  listing; or when nothing is at its path, its folder is there, reached without a link, and on the
  device recorded;
- a workspace is verified deleted when nothing is at its path and its folder is there, reached
  without a link, on the device recorded; one that is there is named as the registered workspace
  to delete (RP03) under the same condition only, and otherwise its location is not verified
  (RP04): what is at a changed location is never named as the registered one;
- a workspace with an **unresolved preparation** (story 3.1: its preparation pending and never
  settled, or a cleanup, what a failed `prepare` could not remove) is never verified deleted,
  whatever is at its path: an object moved away is not at its path, and a path gone says nothing
  of it. It refuses (RP10), naming the preparation or what was left, until a person has
  reconciled it (deleted what is left, wherever it is) and gives `--resolved PATH` (the
  registered path; repeatable). The confirmation records the path in its `resolved`, the key
  of the reconciliation, and a description, `reconciled by hand, PATH: …`, among its attested
  items; the description is never matched. Once a confirmation's `resolved` holds the path,
  purge-check needs no `--resolved` for it again; a retry of that confirmation gives the same
  `--resolved` (RP09), and a later confirmation never reconciles it again (RP06).
  `--resolved` for a workspace with no pending preparation or cleanup refuses (RP06).

What it says of each type's store folder comes from the store's one listing (nothing more is
looked at; a store that is a link or not a folder is not listed, and nothing is said of its
folders; for `sre/stage-4/` only the top-level `sre/` is seen, and it is reported as left without a
word on what it holds). Anything left refuses (RP02, RP03). A path unavailable (its folder gone too: a volume not
mounted), changed (another device, reached through a link now, replaced while it was checked) or
that cannot be checked refuses apart (RP04), never taken for deleted. The record's store, which
the inventory may not list, has no device recorded: it is checked by its path alone. Exit 0 when
nothing it can see is left.

`--confirm --attested-by NAME`, after the person has deleted everything listed, takes the
engagement's lock (RP07), refuses an inventory that does not continue the copy committed at HEAD
(RI11), checks again under it, and records one dated confirmation, durably
(RP08): who attests, the leaves it ends (every decision of the stores' transitions too), the
stores and workspaces checked deleted, the items attested. The items are those given with
`--confirm`: give every `--attest` item again there, since a listing records nothing. Any listed
file left refuses the confirmation, and nothing is written. Processing under a leave whose purge
is recorded refuses for good (RT16). A confirmation whose stores, workspaces and leaves are all
confirmed already is kept as it is, its date and attester included, once it is flushed to disk
again (RP08 otherwise). An attestation belongs to the deletion it was recorded with, never to the
engagement as a whole. The confirmation retried is the latest of those that cover what is listed
now, and a retry gives exactly its items: nothing is written when the items attested now are the
items it holds. An item more refuses (RP09: it would be recorded nowhere), and so does an item
fewer (the retry would not say what was confirmed). An item attested for an earlier purge is never
taken as attested for a later one, and is never asked again with the later one's retry.

The inventory itself stays: it is the record that the data was deleted.

| ID | Refuses when |
|---|---|
| RI01 | `replay/inventory.yml` cannot be read: a symbolic link, `replay/` one, not a regular file, not YAML, a key given twice |
| RI02 | The inventory is not a whole record of its form: a field missing or extra, `inventory` not 1, a part not a list, an entry without exactly its fields, a field malformed (a path not absolute and normalized, a device not a number, a day not `YYYY-MM-DD` and a real date, an unknown type, a run id of another form, a decision ref null, not one line of text or a placeholder, in a list too, no attested item) |
| RI03 | Its entries contradict each other, or a store or workspace overlaps the repository (above) |
| RI04 | `register_workspace()` is called without the engagement's lock: the descriptor is not the repository folder's, or another holds its flock, or the repository is not the folder locked |
| RI05 | The workspace's type is not `observability` or `sre`, or its run id is not letters, digits, `.`, `_` and `-` (first a letter or digit, at most 64) |
| RI06 | The workspace's path is not absolute, or overlaps the repository, the record's store or a store the inventory lists |
| RI07 | Something is at the workspace's path already, its folder is not there, or either cannot be checked |
| RI08 | The path, or the run (type and id), is registered already, or the path is inside a registered workspace or holds one |
| RI09 | The retention check, run again under the lock for the type, refuses (its reasons named) |
| RI10 | The registration cannot be written (the repository replaced after the lock was checked included), or its flush to disk fails (it may be there; the caller makes nothing); a temporary file that could not be removed is named |
| RI11 | `withdraw`, `reauthorize`, `purge-check --confirm` or `register_workspace()` (the snapshot: RS30): the inventory it appends to, as it read it, does not continue the copy committed at HEAD, or whether it does cannot be checked; nothing is appended to it |
| RW01 | `--repo` is not inside a git repository |
| RW02 | The decision given is not usable text (empty or a placeholder), or is the leave's own `decision_ref` |
| RW03 | The register cannot be read, or has no table with ID and Decided by |
| RW04 | The decision is not in the register |
| RW05 | The decision is in the register more than once |
| RW06 | The record does not name the leave: missing, a symbolic link, not a regular file, not YAML, a key given twice, not a mapping, or its `decision_ref` missing or not usable text |
| RW07 | The leave is withdrawn already by another decision: in the inventory (its entry and date are kept) or in the record's `withdrawn_ref` |
| RW08 | The engagement's replay lock cannot be taken, or the repository is not the folder locked |
| RW09 | The withdrawal cannot be written: in the inventory, or its flush fails (the record is left as it is), or in the record after the inventory (the withdrawal holds; run `withdraw` again to complete the record); on a retry, the entry found cannot be flushed to disk again; or the repository was replaced after the lock was checked |
| RA01 | `--repo` is not inside a git repository |
| RA02 | The decision given is not usable text, or is the record's `decision_ref` already |
| RA03 | The register cannot be read, or has no table with ID and Decided by |
| RA04 | The decision is not in the register |
| RA05 | The decision is in the register more than once |
| RA06 | The record does not name its leave (as for RW06), or its `store` is not an absolute path |
| RA07 | The leave, or a leave the data passed through, is withdrawn or its data purged, in the inventory or the record: never transferred (checked again when a pending transition is completed) |
| RA08 | The new decision is withdrawn or its data purged, or the store's data passed through it already |
| RA09 | No manifest is there (nothing retained to transfer), the store's entries are none or do not all lead to the leave, a type's publication (either type, manifest or not) is incomplete or cannot be checked, or a type's snapshot is not in the store whole or not bound to the leave (as `verify` checks it; on completing a pending transition too) |
| RA10 | A transition from the record's leave to another decision is recorded and the record does not name it yet: complete it first |
| RA11 | The engagement's replay lock cannot be taken, or the repository is not the folder locked |
| RA12 | The transition cannot be written (in the inventory, or its flush fails: nothing else is written), or the record cannot be rewritten after it (run `reauthorize` again); on a retry, the entry found cannot be flushed to disk again; or the repository was replaced after the lock was checked |
| RA13 | The retention check does not hold for the leave that would authorize reading the retained data of a type whose manifest is there (the record's leave, or `D-NN` when completing a pending transition): expired, withdrawn, the type not covered, the store, the inventory; nothing of the data is read |
| RP01 | `--repo` is not inside a git repository |
| RP02 | A store still holds something, is a symbolic link (never followed) or is not a folder |
| RP03 | A registered workspace is still there |
| RP04 | A store or a workspace is unavailable, changed or cannot be checked (a workspace there whose folder is reached through a link now or is on another device: its location not verified); a store overlaps the repository, the inventory records a store's data not purged on two devices, a workspace overlaps the record's store, or the record names a store that is not an absolute path: never taken for deleted |
| RP05 | `--confirm` when no store and no workspace is known |
| RP06 | `--confirm` without `--attested-by`, `--attested-by` without `--confirm`, an empty `--attest`, `--resolved` for a workspace with no pending preparation or cleanup recorded, or for one an earlier confirmation reconciled |
| RP07 | `--confirm` cannot take the engagement's replay lock, or the repository is not the folder locked |
| RP08 | The confirmation cannot be written, or its flush fails (a temporary file that could not be removed is named); on a retry, the confirmation found cannot be flushed to disk again; or the repository was replaced after the lock was checked |
| RP09 | The purge is confirmed already and the items attested now are not exactly the items of the confirmation retried (the latest that covers what is listed now): one more, or one fewer |
| RP10 | A registered workspace has an unresolved preparation (pending and never settled, or a cleanup recorded by a failed `prepare`) that no `--resolved PATH` or confirmation's `resolved` reconciles: its deletion is not verified, whether or not its path is gone |

## Rules this version decided

Where the plan is silent, story 2.5 takes the smallest rule:

- **`--supplied` and attribution.** The declaration stays for an engagement of one type at the
  input, as story 2.2 has it. In a combined one, provenance and the input attribution record
  decide, and `--supplied` refuses (RS26) rather than be checked against them. RS16 (a declared
  finding changed while stage 4 had begun) applies to the declaration only.
- **Combined or not** is read from the replayed type's state file at each commit, checked against
  the other type's state file being in that commit's tree (RS27): the input's findings follow the
  input, the findings new at the reference follow the reference. A combined input or reference
  needs shared context (RS25).
- **The input attribution record** is read only for a combined input; a row's creation commit is
  the full commit id, never a tag or a short id; a row for a finding the history settles refuses.
- **A finding attributed `unresolved` at the input** is `unattributed_finding` in the snapshot,
  listed apart, and left out of the reference, listed by path; only findings new at the reference
  are stored as unattributed candidates.
- **A review file "inside the other type's folder"** is one the observability state names under
  `sre/`. The SRE state may name a file in the shared working folder, where the kit finds it one
  folder up, unless the observability state names it too.
- **The other type's frozen record** is its manifest's input attribution; reference attribution
  is story 2.4's, which adds the other type's frozen reference attribution record to what
  `snapshot` compares an input record with.

Story 2.3 (`verify`) takes these:

- **Ids.** The plan names no prefix for `verify`, and every consuming command checks the store it
  reads, so its refusals continue the consumers' RM series: RM06 for the whole manifest, in
  `read_manifest()`, and RM07 to RM12 for the store, in `verify_store()`, which later consumers
  call before they read a stored file.
- **The whole manifest** is checked in `read_manifest()` (RM06), only once RM02 to RM05 hold, so a
  version 1 or wrongly typed manifest is named by those rules alone. `snapshot` reads the other
  type's manifest through it too, so its frozen attribution is checked by the same code, the rows'
  correspondence with the findings included.
- **The input attribution's `file`** must be the type's record (RM05): a typed store path, like
  the store folders, checked with them before the whole record.
- **Stop at the first step that refuses.** `verify` does not read the manifest after an
  incomplete publication, nor hash a file after the inventory refused (RM09, RM10, RM12): the
  refusals of the step that failed are all reported, and nothing after it is read.
- **An empty population** (no reference finding at all) is valid; its folder is still required.
- **Shared context** is required to verify a combined manifest (RM08), since its snapshot holds the
  other type's findings; an engagement of one type needs none.
- **What is extra** is anything under the type's `snapshot/` or `reference/` the manifest does not
  list, hidden files and empty folders included. Other files in the type's stage-4 folder belong to
  later steps (the eligibility sheet, runs) and are not checked here.
- **Leftovers** are looked for in the type's store folder and under `replay/` as `snapshot` writes
  them; a folder that cannot be listed refuses (RM09 in `verify`, RS18 in `snapshot`), never taken
  for empty.
- **The manifest's `decision_ref`** is not compared with the record's: the leave may be recorded
  again under a new decision. The record's check (RT) is what authorizes processing.

Story 2.4 (`eligibility`, `prepare`, `group`) takes these:

- **Ids.** The three commands consume a manifest and a store, so their refusals continue the
  consumers' RM series: RM13 to RM15 for the sheet, RM16 and RM17 for the reference attribution
  record, RM18 and RM19 for the freeze, RM20 and RM21 for writing. The record's row checks are the
  input record's, the same code (`attribution_row()`, `attribution_refusals()`), under RM16.
- **verify_store() first, reused whole.** Each command calls the retention check, then
  `verify_store()`, which reads the manifest through `read_manifest()`; none reads the manifest on
  its own. The sheet is made from and checked against the stored candidates, so they are verified
  first, and the folder identities `verify_store()` recorded hold for every later read and write.
- **The freeze is in the manifest**, as the plan places it: a `frozen` field the first `prepare`
  adds, with the record's rows beside its hash, as the input record's are. The manifest is
  replaced whole, from a temporary file renamed over it in its own folder.
- **A record exactly when the reference is combined.** A combined reference has a reference
  attribution record, even with no unattributed candidate (`rows: []`); a reference of one type
  has none, and a file there refuses.
- **The sheet lists every candidate.** The unattributed candidates are on the sheet when it is
  written, after a comment; the person deletes the rows of those the record gives elsewhere, and
  `prepare` names any left or missing (RM14).
- **Supplied findings are on the sheet**, listed apart, with `supplied` as the manifest has it:
  their eligibility is recorded like the others', and the report keeps them out of the
  denominator (D10).
- **A reason** is required for a finding that is not eligible; for an eligible one it is null or
  text.
- **Stop at the first phase that refuses.** A record that does not hold stops `prepare` before the
  sheet is checked; a sheet that does not hold stops it before the other type's manifest is read.
- **One lock for the engagement** (from the review of story 2.4): checking and publishing are one
  step across both types, not only within one, so the lock is the engagement's, on the
  repository's top folder, which exists for every command and is never a file the tool makes.
  `snapshot` takes it too (RS29), since it reads the other type's frozen records and publishes an
  input record. RM22, RM23 and RS29 are the next free ids.
- **Frozen rows and the record agree** (RM23): the hash says the file is the one frozen; the row
  check says the manifest's rows, which the other type reads alone, are that file's.

Story 1.2a (`withdraw`, `reauthorize`, the deletion inventory, `register_workspace()`,
`purge-check`) takes these:

- **One inventory for the engagement, apart from the record.** The plan writes the purge date
  into `runs.yml`; the run ledgers are per type and come with story 3.1, and the evidence of a
  withdrawal must not live in the file a person replaces. One `replay/inventory.yml` holds the
  stores, the workspaces, the withdrawals and the purges for both types, and the ledgers of story
  3.1 refer to the workspaces registered there.
- **The inventory first.** `withdraw` publishes the inventory's entry before it rewrites the
  record, so an interruption between them never leaves a withdrawal only in the replaceable file.
- **A withdrawal and a purge are by leave.** RT16 compares the record's `decision_ref`, and every
  leave the data passed through: a stale copy of the record names the withdrawn leave and refuses.
- **Retained data stays with its leave unless a transition is recorded** (decided in the review of
  story 1.2a). A record repointed to another decision refuses (RT18); `reauthorize` records the
  transfer, inventory first, and never transfers a withdrawn or purged leave.
- **The inventory is trusted as far as git shows it.** Continuity is checked against the copy at
  HEAD only, and a missing inventory refuses once a manifest is there; older engagements are not
  reconciled: fresh engagements only.
- **The snapshot records its store.** The store is written only by `snapshot`; it records the
  store in the inventory before it copies anything, so purge-check lists it with the record gone.
  `purge-check` also lists the store the record names, when it names a usable one.
- **Registered before made.** A workspace is registered before anything is at its path; one
  already there refuses (RI07). A registration whose workspace was never made is listed and found
  deleted.
- **A store is deleted when gone or empty.** The approved store may stay as an empty folder; any
  entry left in it, whatever it is, refuses the confirmation. Nothing is followed or read.
- **Retries keep the first decision.** A repeated `withdraw` or `reauthorize` with the same
  decision, and a repeated `--confirm` with nothing new, write nothing, whatever date or name they
  run with; a confirmation is never changed (RP09), and an item attested with one confirmation is
  never taken as attested for another.
- **Stopping.** Story 1.2b handles both ledgers under the engagement lock. Story 3.1
  owns workspace registration and creation.

Story 3.1 (`prepare --arm`, the run ledgers) takes these:

- **Ids.** The run ledger is a new record, so its refusals are a new series, RL01 to RL11; the
  gate keeps story 2.4's RM ids and the registration story 1.2a's RI ids.
- **`prepare` without `--arm` stays story 2.4's** check and freeze; a run is made only when the arm
  is named, with the kit commit and the runner folder. The workspace is `RUNNER/TYPE-RUN`.
- **A run id is spent when registered.** A preparation that fails after `register_workspace()`
  keeps its id: the next run gets the next one, so ids are never reused, and a ledger may skip.
- **The ledger follows the inventory.** Each run's entry matches its registration one to one, and
  the ledger continues its copy at HEAD as the inventory does. Only preflight and the two
  status fields change.
- **The state's working copy** is the input's text with two changes, stage 4 in `draft` and the
  `replay:` block the plan names, made in the text so that every other byte stays.
- **The workspace's repository** is made by hand, with no commit and no remote, so that nothing in
  the workspace is git's own copy of client data.
- **The instructions** use `templates/replay-instructions.md` from the selected kit commit.
  A baseline or candidate predating that file uses the preparing tool's template instead.
  If the file exists, its workspace commands and workflow adapter must match the preparing
  tool's template, including all seven controls. A missing or changed control or a malformed
  template fails preparation (RL10). Run the prompt from the
  workspace's read-only kit. For SRE, read both binding references from that same copy.
  Older kits such as v0.16.0 predate the shared evidence sources reference and the adapter.
  Their fallback instructions point to the SRE stage 4 reference in the selected kit.
- **Undo on failure, not on a crash.** An interruption the command handles removes what it made;
  a process killed outright leaves a registered partial workspace, its preparation pending, which
  purge-check refuses (RP10) until a person reconciles it.
- **What undo cannot remove is recorded** (from the review of story 3.1): an optional `cleanups`
  part of the inventory, so existing inventories stay valid; purge-check refuses it (RP10) until a
  person reconciles it with `--resolved PATH`. RP10 is the next free id.
- **A preparation is pending until settled** (from the second review of story 3.1): recorded in
  the inventory before anything is made, settled only on a ledger commit, a retained workspace or
  a verified rollback, so a crash or a cleanup that cannot be recorded still leaves purge-check a
  reason to refuse. Optional parts again (`pending`, `settled`), so existing inventories stay valid.
- **Settled only where it is** (from the third review): prepared or retained is settled only once
  the workspace is established at its registered path by identity; otherwise it stays pending and
  nothing is undone. The lifecycle (pending, then settled or reconciled, never both) is checked
  whenever the inventory is read (RI03).
- **A reconciliation is a path in the confirmation** (from the second review): `resolved` in the
  purge entry is the key, checked against the pending preparation or cleanup; the attested text
  only describes it, never matched across confirmations, so one attestation belongs to one
  deletion event as in story 1.2a.
- **No client payload before the gate** (from the review): `verify_store()` is split, its
  metadata part before the eligibility gate and its hashing after, for `prepare` only;
  `eligibility`, `verify`, `group` and `reauthorize` still run it whole.
- **An arm runs one kit** (RL12, from the review): its first run in the ledger binds its commit
  and tree.
- **Modes by descriptor.** `write_at()`, shared with the snapshot, sets each file's mode with
  `fchmod` and reads it back, so the umask never narrows it.
