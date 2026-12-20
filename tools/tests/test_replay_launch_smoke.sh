#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
T="$(mktemp -d)"
trap 'chmod -R u+w "$T"; rm -rf "$T"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME="Replay Fixture" GIT_AUTHOR_EMAIL=fixture@replay
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"

# Keep kit_at small while using the actual stage instructions for both types.
kit="$T/kit"
mkdir -p "$kit"/{tools,sre}/agent/reference "$kit/templates"
cp tools/agent/prompt.sh tools/agent/stage-4-*.md "$kit/tools/agent/"
cp -R tools/agent/rules "$kit/tools/agent/"
cp sre/agent/stage-4-*.md "$kit/sre/agent/"
for file in sre/agent/reference/stage-4-reference.md tools/agent/reference/evidence-sources.md templates/replay-instructions.md; do
  cp "$file" "$kit/$file"
done
printf '# Fixture\n\n| Author | Version | Licence |\n|---|---|---|\n| Fixture | 0.23.0 | none |\n' >"$kit/README.md"
git -C "$kit" init -q -b main
git -C "$kit" add -A
git -C "$kit" commit -qm fixture
git -C "$kit" tag baseline
sed 's/0.23.0/0.24.0+5e1f0aa/' "$kit/README.md" >"$kit/candidate"
mv "$kit/candidate" "$kit/README.md"
git -C "$kit" commit -qam candidate
git -C "$kit" tag candidate
PYTHONPATH=tools python3 -B tools/tests/check_replay_launch.py "$T"
