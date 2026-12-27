#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Assembles a stage's task prompt: the stage file, then the rule files every stage names.
#   tools/agent/prompt.sh [--assessment TYPE] [--replay DIR] N [OUT.md]
# Writes to stdout when OUT.md is omitted. N is the stage number, 1 to 6.
# TYPE is observability (the default, stage files in tools/agent/) or sre (sre/agent/); for sre
# the rules' engagement-state.yml and progress/stage-N.md become sre/engagement-state.yml and
# sre/progress/stage-N.md.
set -euo pipefail

usage() { echo "usage: $0 [--assessment TYPE] [--replay DIR] N [OUT.md]" >&2; exit 2; }
TYPE=observability
if [ "${1:-}" = --assessment ]; then [ $# -ge 2 ] || usage; TYPE="$2"; shift 2; fi
replay=()
if [ "${1:-}" = --replay ]; then
  [ "$#" -ge 3 ] || usage
  replay=(--repo "$2")
  shift 2
  while [ "$#" -gt 1 ]; do
    case "$1" in
      --state|--facts|--decisions) replay+=("$1" "$2"); shift 2 ;;
      *) usage ;;
    esac
  done
  [ "${1:-}" = 4 ] || usage
fi
[ $# -ge 1 ] && [ $# -le 2 ] || usage
N="$1"
case "$N" in [1-6]) ;; *) usage ;; esac
DIR="$(cd "$(dirname "$0")" && pwd)"
SUB=""
case "$TYPE" in
  observability) SDIR="$DIR" ;;
  sre) SDIR="$DIR/../../sre/agent"; SUB="; s#engagement-state\.yml#sre/&#g; s#progress/stage-#sre/&#g" ;;
  *) echo "unknown assessment type: $TYPE (observability or sre)" >&2; exit 1 ;;
esac
STAGE=("$SDIR"/stage-"$N"-*.md)
[ -f "${STAGE[0]}" ] || { echo "no $TYPE prompt for stage $N" >&2; exit 1; }
RULES=(boundaries evidence claims owner-questions progress-log)
# Check before emitting a prompt. A failed gate must never truncate an output.
if [ "${#replay[@]}" -gt 0 ]; then
  python3 "$DIR/../replay.py" checkpoint --assessment "$TYPE" "${replay[@]}" >&2
fi
# The harness version the agent records with draft: the kit version, plus the kit's commit when it
# is under git (.dirty when the prompts differ from it). KIT_HARNESS overrides it (tests pin it).
harness() {
  local v c
  v="$("$DIR/../../scripts/version.sh" 2>/dev/null || true)"; [ -n "$v" ] || v=0.0.0
  if c="$(git -C "$DIR" rev-parse --short=7 HEAD 2>/dev/null)"; then
    [ -z "$(git -C "$DIR/../.." status --porcelain -- tools/agent sre/agent 2>/dev/null)" ] || c="$c.dirty"
    v="$v+$c"
  fi
  echo "$v"
}
HARNESS="${KIT_HARNESS:-$(harness)}"

assemble() {
  cat "${STAGE[0]}"
  for r in "${RULES[@]}"; do
    [ -f "$DIR/rules/$r.md" ] || { echo "missing rule file: rules/$r.md" >&2; exit 1; }
    printf '\n---\n\n'
    sed "s/stage-N\.md/stage-$N.md/g; s/N is the stage's number\./N = $N./; s/check engagement-state\.yml N\`/check engagement-state.yml $N\`/; s/HARNESS/$HARNESS/g$SUB" "$DIR/rules/$r.md"
  done
}

if [ $# -eq 2 ]; then assemble > "$2"; else assemble; fi
