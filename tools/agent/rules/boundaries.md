# Rule: boundaries common to every stage

*Applies to every stage; N is the stage's number. Each stage adds what it may read, query and
write.*

- Before anything else, run `python3 tools/stagegate.py check engagement-state.yml N`.
  If it reports the stage blocked, stop: log what it reports and hand it to the person. Never
  work around a closed gate.
- Then check "Inputs": each row is required unless marked *(optional)*, a *Combined format*
  row only in a combined engagement. A required input missing, empty, an unfilled template or
  an unreplaced bracketed value: do not start; log which and where you looked, and hand it to
  the person, never filling it yourself. A register with no rows is not empty; an input it
  should hold (stated needs, support mode) is, until recorded.
- In `engagement-state.yml` you may set this stage to `draft` when you start and to
  `handed_over` when you hand over. With `draft`, also set `harness: HARNESS`
  (this prompt's kit version) and `agent:` your tool and model, with version; if others are
  set, keep them and add `mixed_harness: true`. You never set `returned` or `confirmed`, never
  change another stage, and never edit a review or a question.
- Read-only on the client's estate (code, monitoring, delivery pipeline, incident tracker,
  backup console, exports, logs): you never change the client's code, configuration or tickets.
- You write only inside the engagement repository, in the files the stage names under
  "Output". Temporary files go only in the scratch directory the person names: [path].
- Never print or write secrets, credentials, account identifiers, notification endpoints,
  IP addresses (private ones included) or log bodies; record that a value exists, not the
  value. Resource and profile names may be written.
- Nothing you write is a fact. It enters the facts ledger as an assumption.
- No client data leaves the engagement repository.
- Read only the paths and systems the stage lists under "Inputs"; anything else is an open
  question, not opened.

**Before handing over:** this stage is `handed_over`, with `harness` and `agent`, and nothing
else in the state file changed; nothing secret or identifying was printed or written, nor
anything outside the engagement repository and the scratch directory.
