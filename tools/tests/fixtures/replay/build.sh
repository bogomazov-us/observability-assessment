#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Builds a fictional engagement repository the replay tests read:
#   build.sh [--engagement observability|sre|combined] DEST
# Observability by default. DEST must be absent or empty. What each commit, tag and stub run is
# for: README.md here.
set -euo pipefail
[ $# -eq 1 ] || { [ $# -eq 3 ] && [ "$1" = --engagement ]; } \
  || { echo "usage: build.sh [--engagement observability|sre|combined] DEST" >&2; exit 2; }
exec python3 "$(cd "$(dirname "$0")" && pwd)/build.py" "$@"
