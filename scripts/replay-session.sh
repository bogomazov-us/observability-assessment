#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Acquire or release a Replay issue from the agent's own session.
set -euo pipefail
if [[ $# != 2 || ! $1 =~ ^(claim|release)$ || ! $2 =~ ^[0-9]+$ ]]; then
  echo "Usage: bash scripts/replay-session.sh claim|release ISSUE" >&2
  exit 2
fi
repo=bogomazov-us/observability-assessment
session=$(python3 - <<'PY'
import os
import uuid
thread = os.environ.get("CODEX_THREAD_ID") or os.environ.get("REPLAY_SESSION")
if not thread:
    raise SystemExit("Set REPLAY_SESSION once per agent session outside Codex")
print(uuid.uuid5(uuid.NAMESPACE_URL, "https://github.com/bogomazov-us/observability-assessment/replay/" + thread))
PY
)
echo "Replay session $session"
url=$(gh workflow run replay-board.yml --repo "$repo" --ref main \
  -f operation="$1" -f issue="$2" -f session_id="$session")
echo "$url"
run=${url##*/}
if [[ ! $run =~ ^[0-9]+$ ]]; then
  echo "No run ID returned. Do not start work without confirmation." >&2
  exit 1
fi
gh run watch "$run" --repo "$repo" --exit-status
if [[ $1 == claim ]]; then
  result=$(gh run view "$run" --repo "$repo" --log)
  grep -qF 'Claim confirmed' <<<"$result" || { echo "Unconfirmed claim" >&2; exit 1; }
fi
echo "$1 confirmed for #$2 ($session)"
