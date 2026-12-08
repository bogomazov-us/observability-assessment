# Replay

`tools/replay.py` will replay a confirmed stage 4 under a new harness version and compare the
result with the confirmed findings ([backlog](../backlog.md) 33, in progress). A replay
processes client data, so every subcommand that does starts with the retention check below.
This version has that check only.

```
tools/replay.py retention [--repo DIR] [--decisions FILE] [--store PATH]
```

`retention` reads `replay/retention.yml` in the engagement repository `DIR` (default: the
current folder) and exits 0 when the record holds, 1 with one line per reason when it does not
(`file: RULE message`, on standard error), 2 on a usage error. `--decisions` is the decision
register, `DIR/decisions.md` by default. `--store` is the store a command is about to use: it
must be the recorded one. Needs Python 3.10+ and PyYAML; no network.

## The record

The client's written leave is recorded as a decision of the register first; the record repeats
its fields:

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
the form; the tool is the authority.

`decision_ref` is resolved with the register rules of [stagegate.py](stagegate.md) (the same
code): an id listed twice names no decision, whatever its Decided by cells. The tool does not
read the decision's wording: whether the fields reflect the client's real permission is the
person's responsibility. For the same reason a withdrawal in the register alone does not stop a
replay: `withdrawn_ref` does, which the withdrawal command writes.

## The shared check

Every subcommand that processes client data calls `require_retention()` first, and a refusal
stops it; there is no override flag. `check_retention(..., processing=False)` leaves out RT09
and RT10 for the commands that must stay possible after expiry or withdrawal (stopping a run,
checking a purge).

"Today" is the UTC date. `REPLAY_TODAY=YYYY-MM-DD` replaces it, for tests; a run that uses it
says so on standard error.

## Rules

| ID | Refuses when |
|---|---|
| RT01 | There is no `replay/retention.yml`, or it cannot be read |
| RT02 | The record is not YAML, or not a mapping |
| RT03 | A field is missing or empty (`withdrawn_ref` is present, with null) |
| RT04 | A field is malformed: text fields not text or a template placeholder, `data_categories` not a list of text, `delete_by` not a date (a time is not a date), `withdrawn_ref` neither null nor text |
| RT05 | The record has a field other than the eight above |
| RT06 | The register cannot be read, or has no table with ID and Decided by |
| RT07 | `decision_ref` is not in the register |
| RT08 | `decision_ref` is in the register more than once |
| RT09 | Today (UTC) is after `delete_by`; on `delete_by` itself the check passes |
| RT10 | `withdrawn_ref` names a decision: the leave is withdrawn |
| RT11 | `store` is not an absolute path, or lies inside the engagement repository |
| RT12 | `--store` (the store a command uses) is not the recorded store |

Every reason found is reported, not only the first.
