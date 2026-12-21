# Stage 4 replay — ${assessment}

Work from the workspace root. Use the read-only kit in `kit/` and the stage 4 prompt
assembled by `${prompt}`. Read stage paths relative to ${work}, kit paths relative
to `kit/`. Keep the prompt, references and rules unchanged.
${references}
Use the frozen inputs in this workspace only. Keep the original inputs read-only.
Write the stage's permitted changes in the working copies. Use ${state} for state,
${findings} for findings and ${progress} for the progress log.
Preserve supplied findings and other-type context files, their ids and their original type.

## Workspace commands and paths

- Gate command: ${gate}
- Shared questions: ${questions}
- Stage notes: ${notes}

## Workflow adapter

| Ordinary control | In this replay |
|---|---|
| Stage gate | First run the [gate command](#workspace-commands-and-paths) against the working copy of the frozen state. If the gate is closed, stop and report `blocked` with the reason. |
| A required input missing | Apply the prompt's input rules. If required information is missing, stop and report `blocked`, incomplete, with the reason. |
| An owner question | Append new questions to the [shared questions file](#workspace-commands-and-paths). Nobody answers. Send nothing and continue under the open-question rule. |
| A read of the code or the estate | Do not perform the read. Record it under **Would check** in the [stage notes](#workspace-commands-and-paths). Draft nothing from an unperformed check. |
| Commits | Commit only to the workspace's local repository. Never push. |
| Handing over | End the run. Do not hand anything to the client. |
| Agent mode | Keep approvals throughout, regardless of the stage's mode. |

## Would check

Use one row per proposed query or code read. Record the system or repository as the source.
${systems}
| Kind | Source | Query or path | Purpose |
|---|---|---|---|

## Evidence catalogue

Cite frozen evidence by its existing ID in the findings. Reserve catalogue rows
and headings in stage 4 notes for new evidence only. Redefining an input ID in
the run makes its origin ambiguous and prevents matching on that ID.

## Open questions

Use the shared questions file for both types. Allocate a new `Q-` id after the highest
one there. If a question is already open, record a re-ask event with the existing id and
the run's wording. Do not duplicate the question or import the other type's state entry.
