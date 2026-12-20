# SPDX-License-Identifier: Apache-2.0
"""Render the replay workspace's CLAUDE.md without reading engagement data.

For prepare, call render(assessment, state_path) with the validated manifest's
type and workspace-relative state path. Write the returned text as UTF-8 at
the workspace root. The caller owns retention and all workspace I/O.
The CLI writes the same bytes to stdout, for example
python3 tools/replay_instructions.py --assessment sre --state work/sre/engagement-state.yml
prepare passes template_bytes from the arm commit when available. Only the kit template is read. No engagement, Git repository or network is needed.
"""
import argparse
from pathlib import Path
import posixpath
import shlex
from string import Template
import sys

import replay


TEMPLATE = Path(__file__).resolve().parents[1] / "templates/replay-instructions.md"


def code(text):
    """Fence a literal path or command outside tables, preserving its raw text."""
    fence = "`"
    while fence in text:
        fence += "`"
    if text.startswith(("`", " ")) or text.endswith(("`", " ")):
        text = f" {text} "
    return fence + text + fence


def render_arm(manifest, kit):
    """Render from pinned arm files for both prepare and workspace verification."""
    files = {path: data for path, _, data in kit["files"]}
    template = files.get("templates/replay-instructions.md")
    legacy_sre = (template is None and "sre/agent/reference/stage-4-reference.md" in files
                  and "tools/agent/reference/evidence-sources.md" not in files)
    return render(manifest["assessment"], manifest["state"], facts=manifest.get("facts"),
                  template_bytes=template, legacy_sre=legacy_sre)


def render(assessment, state_path=None, *, facts=None, template_bytes=None, legacy_sre=False):
    """Return the complete instructions, or raise ValueError for invalid input."""
    if assessment not in replay.TYPES:
        raise ValueError("unknown assessment type")
    state = replay.STATES[assessment] if state_path is None else state_path
    if not replay.is_git_path(state):
        raise ValueError("state must be a workspace-relative Git path")
    folder = posixpath.dirname(state)
    sre = assessment == "sre"
    if (posixpath.basename(folder) == "sre") != sre:
        raise ValueError("only an SRE state belongs in an sre folder")
    work = posixpath.dirname(folder) if sre else folder
    gate_path = "./" + state if state.startswith("-") else state
    # An older baseline may predate the adapter. Never execute code from the arm.
    template = Template((TEMPLATE.read_bytes() if template_bytes is None else template_bytes).decode("utf-8"))
    if template_bytes is not None:
        # The arm supplies its wording outside the controls. Both arms must run
        # under the same gate, paths and review rules as the preparing tool.
        start, end = "## Workspace commands and paths", "## Would check"
        canonical = TEMPLATE.read_text(encoding="utf-8")
        section = canonical[canonical.index(start):canonical.index(end)]
        text = template.template.replace("\r\n", "\n")
        if (text.count(start) != 1 or text.count(end) != 1 or text.count("## Workflow adapter") != 1
                or text[text.index(start):text.index(end)] != section):
            raise ValueError("incompatible workflow adapter in arm template")
        fields = {match["named"] or match["braced"] for match in template.pattern.finditer(template.template)}
        required = {"assessment", "state", "work", "findings", "questions", "notes", "progress",
                    "prompt", "gate", "references", "systems"}
        if required - fields:
            raise ValueError("incomplete replay template: missing " + ", ".join(sorted(required - fields)))
    if facts is not None and not replay.facts_allowed(facts, state, assessment):
        raise ValueError("invalid facts ledger path")
    references = ("Read the binding reference in the arm's kit, "
                  "`kit/sre/agent/reference/stage-4-reference.md`.\n" if legacy_sre else
                  "Read both binding references in the arm's kit, "
                  "`kit/sre/agent/reference/stage-4-reference.md` and "
                  "`kit/tools/agent/reference/evidence-sources.md`.\n")
    return template.substitute(
        assessment=assessment, state=code(state), work=code(work or "."),
        findings=code(posixpath.join(work, "findings/")),
        questions=code(posixpath.join(work, "owner-questions.md")) + (
            "\n- Read-only facts ledger: " + code(facts) if facts and facts != "facts.md" else ""),
        notes=code(posixpath.join(folder, "stage-4-notes.md")),
        progress=code(posixpath.join(folder, "progress/stage-4.md")),
        prompt="kit/tools/agent/prompt.sh " + ("--assessment sre " if sre else "") + "4",
        gate=code(shlex.join(["python3", "kit/tools/stagegate.py", "check", gate_path, "4"])),
        references=references if sre else "",
        systems=("Include the delivery pipeline, incident tracker, paging tool, backup console "
                 "and infrastructure as code.\n" if sre else ""),
    )


def main():
    parser = argparse.ArgumentParser(description="Render stage 4 replay instructions to stdout.")
    parser.add_argument("--assessment", choices=replay.TYPES, default=replay.DEFAULT_TYPE)
    parser.add_argument("--state", help="state file path relative to the workspace root")
    parser.add_argument("--facts", help="facts ledger relative to the workspace root")
    args = parser.parse_args()
    try:
        result = render(args.assessment, args.state, facts=args.facts)
    except (KeyError, ValueError, OSError) as exc:
        parser.error(str(exc))
    sys.stdout.buffer.write(result.encode("utf-8"))


if __name__ == "__main__":
    main()
