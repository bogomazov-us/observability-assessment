# Observability assessment — [client]

Instructions for an agent working in this engagement repository. The agent drafts the
assessment stages of the kit; a person confirms every result.
`tools/agent/init-engagement.sh` writes this file into the repository with the paths filled in,
under the name the agent tool reads (`AGENTS.md` unless told otherwise); the person fills in
the rows still in square brackets.

## Where things are

| What | Path | Access |
|---|---|---|
| This repository | `.` | read and write, on the assessment branch only; the paths below are relative to its root (in a worktree elsewhere, to the main checkout's) |
| The client's code | __CODE__ | read only |
| The kit | `__KIT__` | read only: prompts in `tools/agent/`, templates in `templates/`, tools in `tools/` |
| The assessment's working folder | `__WORK__` | what the stages read and write, laid out as the table "Artifact paths" in `__KIT__/tools/agent/setup.md`; a path in a stage prompt is relative to this folder, except under `tools/`, `templates/` and `method/`, which are in the kit |
| Facts ledger | `__FACTS__` | agent rows enter as *assumption* |
| Decision register | `__DECISIONS__` | written by the person, read by the agent |
| Risk register | `__RISKS__` | written by the person; the agent hands over proposed rows |
| Scratch | `__SCRATCH__` | temporary files only; nothing else is written outside this repository |
| The client's tools | [tool] through [read-only token, profile or server; named, never pasted] | read only |

Not read, even when present: `.env`, `*.tfstate`, `*.tfvars`, credential folders, backups, and
the client's raw data exports unless the stage prompt lists them.

## Types in this engagement

| Type | Working folder | State file | Stage prompt |
|---|---|---|---|
__TYPES__

Owner questions and findings are shared, in `__WORK__`. Where a step below names the working
folder, the state file or `prompt.sh N`, use the row of the stage's type.

## How a stage runs

For an original stage 4 with Replay enabled, the person first commits stage 3 acceptance
and inputs, then inserts `--replay .` before `4` in the prompt command from this repository.
In combined work, prepare both prompts before starting either type. Wait for the verified
checkpoint before any model call, state change, log, finding, report or review. On refusal,
stop without logging and hand the reason to the person. See `__KIT__/method/agent-replay.md`.

1. The person starts a stage, never the agent. The stage prompt is printed by
   `bash __KIT__/tools/agent/prompt.sh N`: the stage file and the rule files every stage
   shares. Where the agent tool loads skills, the person may start it as the skill
   `oa-stage-N-…` instead; it prints the same prompt. Inputs the prompt lists and the person
   has not given are named and not substituted.
2. Before anything else: `python3 __KIT__/tools/stagegate.py check
   __WORK__/engagement-state.yml N`. When it reports the stage blocked, stop and hand over
   what it reports. Set this stage to `draft` when you start and `handed_over` when you hand
   over; never `returned` or `confirmed`, and never another stage.
3. Work on the assessment branch or the worktree made for it, never on the main branch.
4. Keep `__WORK__/progress/stage-N.md`: a round line with the gate check's result
   (`round 1 — started`, later `round N — resumed`), the plan, each step started and done,
   each commit, each wait for a person (`waiting — <for what>`) and `resumed`, each stop.
   Before appending, read the time zone the log states at its top and keep it; a new log
   states UTC and uses `date -u`. Add a date line when the day changes. Times are read from
   the clock, never estimated.
5. Commit only your own files, by path. Pull before you push.
6. Stop at the end of the stage and hand over the list of what you could not cite, and the
   open owner questions as one batch. The next stage starts only when a person has confirmed
   this one in `engagement-state.yml`.

## Rules

- **Read only outside this repository.** No change to the client's code, monitoring
  configuration, tickets or cloud account. No apply, deploy, delete or write call of any kind.
- **Every claim cites its evidence:** the query and its time range, `file:line`, or the export
  file. A claim says no more than its check (`__KIT__/tools/agent/rules/claims.md`).
- **Agent output is an assumption** in the facts ledger until a person has confirmed it.
- **A signal reported as live is confirmed by the person through another path** (the tool's
  own interface, a browser, a query the person writes), never by re-running the agent's query.
- **Owner questions are not decided here.** Candidate answers are marked as candidates, and
  open questions are handed over as one batch per stage, stage 6 included, in
  `__WORK__/owner-questions.md` and the format of `__KIT__/templates/owner-questions.md`. An
  owner's answer is recorded in the decision register with the date and who decided before any
  document cites it.
- **Names come from the glossary** that stage 2 fixes. A name it lacks, or a thing it names
  differently, is an open question.
- **Secrets and personal data are never printed or written:** no token, key, password, cookie,
  account id, IP address, user email or name, and no log body. From logs: counts and
  classifications only.
- **A permission refusal is reported, never worked around.** The person does the blocked step.
- **The stage's Mode line decides auto mode, never the tool's offer.** The person checks the
  active mode against it before submitting a stage prompt or resuming a stage; where you can see
  the mode, check it too before your first call. Do not accept, ask for or turn on auto mode.
  If it is on where the Mode line does not allow it, write a harness note and stop. Never call
  a client system in auto mode: ask the person to switch it off first. A read-only call the
  stage lists that the tool's classifier refuses (not a permission rule the person set) is not
  retried another way: write a harness note in the progress log and hand the call to the
  person, with no secret or identifier in it:
  `10:12 harness note — classifier refused a read-only call: gh run list; handed to the person`
  (`__KIT__/tools/agent/README.md`, "Agent mode").
- **Nothing from here leaves this repository** except what the person sends. Generic lessons
  go to the kit's backlog only rewritten without the client's names.

The agent's permissions enforce the read-only boundary as well; this file alone does not.

## Sandbox

Three checks, and this file is only the list for the second. Do not run `gh` outside the
sandbox to get past a TLS failure.

1. **Init preflight.** `tools/agent/init-engagement.sh` runs on the machine where the engagement
   is set up. It checks the Python packages it knows how to import, a git identity, and that
   `gh` on that machine shows an HTTP response from GitHub. Any HTTP status counts. A local
   credentials message with no status does not. This preflight does not run inside the agent
   tool, and it does not configure the tool.
2. **The agent tool's own permissions.** Copy the domains on the Allow line into the agent
   tool's sandbox settings. Init checks that the line is still in this file. It does not apply
   the settings. A certificate error on the preflight is fixed by pointing `SSL_CERT_FILE` or
   `GIT_SSL_CAINFO` at the sandbox CA bundle, and by those permissions, not by leaving the
   sandbox.
3. **The runtime that runs the stages.** Before stage 1, run `gh` inside that runtime and
   confirm it shows an HTTP response. The init preflight does not establish this.

Allow: `github.com` `api.github.com` `codeload.github.com` `uploads.github.com` `objects.githubusercontent.com` `raw.githubusercontent.com` `gist.github.com`
