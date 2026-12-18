#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Record an external request for changes on the reviewed PR revision.
set -euo pipefail
if [[ $# != 2 || ! $1 =~ ^[1-9][0-9]*$ || ! $2 =~ ^[0-9a-f]{40}$ ]]; then
  echo "Usage: bash scripts/replay-review.sh PR FULL_REVIEWED_SHA" >&2
  exit 2
fi
repo=bogomazov-us/observability-assessment
head=$(gh pr view "$1" --repo "$repo" --json state,baseRefName,isCrossRepository,headRefOid \
  --jq 'select(.state=="OPEN" and .baseRefName=="main" and .isCrossRepository==false) | .headRefOid')
if [[ $head != "$2" ]]; then
  echo "Expected an open internal PR to main at the reviewed SHA. No label added." >&2
  exit 1
fi
label="replay:changes-requested:${2:0:20}"
names=$(gh api --paginate "repos/$repo/labels?per_page=100" --jq '.[].name')
if ! grep -Fxq "$label" <<<"$names"; then
  gh label create "$label" --repo "$repo" --color B60205 --description "External review requested changes on $2"
fi
gh pr edit "$1" --repo "$repo" --add-label "$label"
