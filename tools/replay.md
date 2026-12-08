# Replay

`tools/replay.py` will replay a confirmed stage 4 under a new harness version and compare the
result with the confirmed findings ([backlog](../backlog.md) 33, in progress). A replay
processes client data, so every subcommand that does starts with the retention check below.
This version has that check only.

```
tools/replay.py retention [--repo DIR] [--decisions FILE] [--store PATH]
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
```

Schema: [replay-retention.schema.yml](../schemas/replay-retention.schema.yml). The schema checks
the form; the tool is the authority. The schema cannot see a key given twice (a YAML reader keeps
the last one), and it reads only ASCII square brackets as a placeholder; the tool refuses both.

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
store. `check_retention(..., processing=False)` leaves out RT09 and RT10 for the commands that
must stay possible after expiry or withdrawal (stopping a run, checking a purge).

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
| RT04 | A field is malformed: text fields not text or a template placeholder, `data_categories` not a list of text, `delete_by` not exactly `YYYY-MM-DD` and a real date (a time, a week date or any other form is not), `withdrawn_ref` neither null nor text |
| RT05 | The record has a field other than the eight above |
| RT06 | The register cannot be read, or has no table with ID and Decided by |
| RT07 | `decision_ref` is not in the register |
| RT08 | `decision_ref` is in the register more than once |
| RT09 | Today (UTC) is after `delete_by`; on `delete_by` itself the check passes |
| RT10 | `withdrawn_ref` names a decision: the leave is withdrawn |
| RT11 | `store` is not an absolute path, or, resolved, overlaps the repository root (either inside the other) |
| RT12 | `--store` (the store a command uses), resolved, is not the recorded store, resolved |
| RT13 | A key is given twice in one mapping, or a merge key (`<<`) is used: a later value would replace an earlier one unseen |
| RT14 | `DIR` is not inside a git repository, so the root cannot be found |

Every reason found is reported, not only the first; RT01, RT02, RT13 and RT14 stop the check
before the fields are read.
