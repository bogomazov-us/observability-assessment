#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Builds the fictional engagement repository the replay tests read: build.sh DEST.
# DEST must be absent or empty. What each commit, tag and stub run is for: README.md here.
set -euo pipefail
[ $# -eq 1 ] || { echo "usage: build.sh DEST" >&2; exit 2; }
exec python3 "$(cd "$(dirname "$0")" && pwd)/build.py" "$1"
