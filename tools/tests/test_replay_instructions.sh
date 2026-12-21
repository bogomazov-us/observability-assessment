#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# The workspace instructions carry the adapter. The kit's stage prompts stay pinned.
set -euo pipefail
cd "$(dirname "$0")/../.."
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export KIT_HARNESS=0.0.0+golden
G=tools/tests/fixtures/prompts
P=tools/agent/prompt.sh
R=tools/replay_instructions.py
"$P" 4 > "$T/before"
"$P" --assessment sre 4 > "$T/sre-before"
cmp "$T/before" "$G/stage-4.md"
cmp "$T/sre-before" "$G/sre-stage-4.md"
ln -s "$PWD" "$T/kit"
for type in observability sre; do
  python3 "$R" --assessment "$type" > "$T/CLAUDE.md"
  cp "$T/CLAUDE.md" "$T/$type.md"
  if [ "$type" = sre ]; then
    (cd "$T" && "kit/$P" --assessment sre 4) > "$T/after"
    cmp "$T/after" "$T/sre-before"
  else
    (cd "$T" && "kit/$P" 4) > "$T/after"
    cmp "$T/after" "$T/before"
  fi
done
echo "✓ stage 4 matches both golden prompts with and without instructions"
if python3 "$R" --assessment invalid >"$T/bad" 2>"$T/err"; then exit 1; fi
[ ! -s "$T/bad" ]
python3 - "$T" <<'PY'
from pathlib import Path
import shlex
import sys

sys.path.insert(0, "tools")
from replay_instructions import render

temp = Path(sys.argv[1])
for kind, sub, flags in (("observability", "", ""), ("sre", "sre/", "--assessment sre ")):
    for work in ("assessment/", "custom path/team/", "mixed|dir/", ""):
        folder = work + sub
        state = folder + "engagement-state.yml"
        doc = render(kind, state)
        if work == "assessment/":
            assert doc == render(kind)
            assert doc.encode() == (temp / f"{kind}.md").read_bytes()
        assert "$" not in doc and "__" not in doc
        for path in (state, work + "findings/", folder + "progress/stage-4.md"):
            assert f"`{path}`" in doc, path
        assert f"`kit/tools/agent/prompt.sh {flags}4`" in doc
        section = doc.split("## Workspace commands and paths\n", 1)[1].split("## Workflow adapter", 1)[0]
        raw = section.split("- Gate command: `", 1)[1].split("`", 1)[0]
        assert shlex.split(raw) == ["python3", "kit/tools/stagegate.py", "check", state, "4"], raw
        assert f"- Shared questions: `{work}owner-questions.md`" in section
        assert f"- Stage notes: `{folder}stage-4-notes.md`" in section
        expected = {
            "Stage gate": ["[gate command](#workspace-commands-and-paths)", "frozen state", "stop", "`blocked`", "reason"],
            "A required input missing": ["stop", "`blocked`", "incomplete", "reason"],
            "An owner question": ["[shared questions file](#workspace-commands-and-paths)", "Nobody answers", "continue"],
            "A read of the code or the estate": [
                "[stage notes](#workspace-commands-and-paths)", "Do not perform", "Would check", "Draft nothing"],
            "Commits": ["only", "local repository", "Never push"],
            "Handing over": ["End the run", "Do not hand anything to the client"],
            "Agent mode": ["approvals throughout"],
        }
        rows = doc.split("## Workflow adapter\n", 1)[1].strip().split("\n\n", 1)[0].splitlines()[2:]
        assert len(rows) == len(expected)
        for row in rows:
            label, text = row.strip("|").split("|")
            for part in expected.pop(label.strip()):
                assert part in text, (kind, label, part)
        assert not expected
        assert "| Kind | Source | Query or path | Purpose |" in doc
        assert "Cite frozen evidence by its existing ID" in doc
        assert "re-ask event" in doc and "existing id" in doc and "highest" in doc
        for item in ("kit/sre/agent/reference/stage-4-reference.md",
                     "kit/tools/agent/reference/evidence-sources.md", "delivery pipeline",
                     "incident tracker", "paging tool", "backup console", "infrastructure as code"):
            assert (item in doc) == (kind == "sre"), item
        if kind == "sre":
            assert "sre/findings/" not in doc and "sre/owner-questions.md" not in doc
    print(f"✓ {kind}: all adapter controls and paths at default, custom and root layouts")

source = Path("templates/replay-instructions.md").read_bytes()
rows = source.split(b"## Workflow adapter\n", 1)[1].strip().split(b"\n\n", 1)[0].splitlines()[2:]
assert len(rows) == 7
for kind in ("observability", "sre"):
    for row in rows:
        for replacement in (b"", row.replace(b" | ", b" | Changed ", 1)):
            try:
                render(kind, template_bytes=source.replace(row, replacement))
            except ValueError as exc:
                assert "workflow adapter" in str(exc)
            else:
                raise AssertionError((kind, row))
for broken in (b"", b"$state", b"\xff"):
    try:
        render("sre", template_bytes=broken)
    except ValueError:
        continue
    raise AssertionError("invalid committed template accepted")

special = render("observability", "a`|b/state.yml")
assert "a`|b/owner-questions.md" in special
assert "``a`|b/state.yml``" in special
assert "check ./-state.yml 4" in render("observability", "-state.yml")

for kind, state in (("unknown", None), ("sre", "assessment/state.yml"),
                    ("observability", "sre/state.yml"), ("observability", "/state.yml"),
                    ("sre", "../sre/state.yml"), ("sre", "invalid\n/sre/state.yml")):
    try:
        render(kind, state)
    except ValueError:
        continue
    raise AssertionError((kind, state))
print("✓ unknown types and mismatched or invalid state paths refused")
PY
