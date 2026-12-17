#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# FR17: even a commissioned delivery whose sources are also frozen stays deliverable.
set -euo pipefail
cd "$(dirname "$0")/../.."
T="$(mktemp -d)"; trap 'chmod -R u+w "$T"; rm -rf "$T"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME="Replay Fixture" GIT_AUTHOR_EMAIL=fixture@replay GIT_COMMITTER_NAME="Replay Fixture" \
  GIT_COMMITTER_EMAIL=fixture@replay GIT_AUTHOR_DATE=2027-07-10T09:00:00+00:00 GIT_COMMITTER_DATE=2027-07-10T09:00:00+00:00
E="$T/eng"; A="$E/assessment"; S="$T/store"; F=tools/tests/fixtures/replay
"$F/build.sh" --engagement combined "$E"
mkdir -p "$E/replay" "$S/sre"
cat > "$E/replay/retention.yml" <<EOF
decision_ref: D-22
store: $S
environment: an isolated runner with no client credentials
model_provider: the provider approved in D-02
responsible: the engagement lead
data_categories: [evidence exports, the scan report, incident, paging, deploy and backup exports, findings, transcripts]
delete_by: 2027-10-31
withdrawn_ref: null
assessments: [observability, sre]
EOF
python3 - "$F/combined/attribution-input.yml" "$E" >"$S/sre/attribution-input.yml" <<'PY'
import subprocess, sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
for r in doc["rows"]:
    r["creation_commit"] = subprocess.check_output(["git", "-C", sys.argv[2], "rev-parse",
                                                   r["creation_commit"]+"^{commit}"], text=True).strip()
print(yaml.safe_dump(doc))
PY
marker="replay-only-$(basename "$T")"
snapshot() {
  local type="$1" prefix="$2" dir="$3"; shift 3
  python3 -c 'import sys, datetime; sys.path.insert(0, "tools"); import replay
sys.exit(replay.main(sys.argv[1:], today=datetime.date(2027, 7, 15)))' snapshot --repo "$E" \
    --assessment "$type" --input-commit "${prefix}input" --reference-commit "${prefix}reference" \
    --reason-input "the last commit before stage 4 began drafting" --reason-reference "the confirmation that closed that run" "$@"
  # Deliberate extra store-only file after snapshot publication. Never commit the canary.
  chmod u+w "$dir/snapshot"
  echo "$marker" > "$dir/snapshot/canary"
}
snapshot observability "" "$S/stage-4" --supplied F-001,F-002
snapshot sre sre- "$S/sre/stage-4"
G() { git -C "$E" "$@"; }
commit() { G add -A; G commit -qm "$1"; }
deny() {
  local reason="$1"; shift
  local rc=0
  "$@" >"$T/log" 2>&1 || rc=$?
  if [ "$rc" != 1 ] || ! grep -qF "$reason" "$T/log" || [ -e "$T/out" ]; then
    cat "$T/log"; echo "✗ expected refusal: $reason" >&2; exit 1
  fi
}
pkg() { tools/package.sh --manifest "$A/list" --out-dir "$T/out" --project Demo --draft "$@"; }
mkdir -p "$A/nested/replay" "$A/store" "$A/store-neighbour"
cp .gitattributes "$E/"
echo 'deliver scan.md' > "$A/list"
cp "$A/list" "$E/replay/list"
echo 'frozen' > "$A/store/report.md"
echo 'original' > "$A/store-neighbour/report.md"
cp "$A/list" "$A/nested/replay/list"
ln -s "$S" "$T/alias"
ln -s "$S/stage-4/snapshot/canary" "$A/linked"
commit controls
deny 'under replay/' pkg --manifest "$E/replay/list"
deny 'under replay/' pkg --out-dir "$T/alias/output"
[ ! -e "$S/output" ]
deny 'replay path' pkg --manifest "$A/nested/replay/list"
deny 'replay path' pkg --decisions replay/retention.yml
echo 'deliver linked' > "$A/list"; commit link
deny 'not a regular file' pkg
# A misplaced store (already invalid for replay) is still excluded from packaging.
ln -s "$A" "$T/alias-root"
echo "store: $T/alias-root/../assessment/store" > "$E/replay/retention.yml"
for part in deliver report evidence; do
  echo "$part nested/replay/list" > "$A/list"; commit "$part replay"
  deny 'replay path' pkg
  echo "$part store/report.md" > "$A/list"; commit "$part store"
  deny 'inside the replay store' pkg
done
echo 'deliver store-neighbour/report.md' > "$A/list"; commit neighbour
deny 'inside the replay store' pkg --decisions assessment/store/report.md
echo "store: $S" > "$E/replay/retention.yml"
deny 'inside the replay store' pkg --decisions assessment/store/report.md
deny 'under replay/' pkg --out-dir "$S/out"
echo "✓ replay and both committed and live store paths refused before publication"

# Source export, fixed template copies and the kit's release list.
# shellcheck source=scripts/files.sh
. scripts/files.sh
for chapter in "${KIT_FILES[@]}"; do
  case "$chapter" in replay/*) echo "✗ release includes $chapter"; exit 1 ;; esac
done
git -C "$E" archive --format=tar HEAD > "$T/archive.tar"
tar -tf "$T/archive.tar" > "$T/names"
grep -qx 'assessment/store-neighbour/report.md' "$T/names"
if grep -q '^replay/' "$T/names"; then exit 1; fi
git init -q "$T/new"
git -C "$T/new" config user.name "Test Lead"
git -C "$T/new" config user.email lead@t
export OA_GH=/usr/bin/true
init() { tools/agent/init-engagement.sh --repo "$T/new" --code "$E" --assessment sre --assessment observability "$@"; }
deny 'replay/ is reserved' init --work replay/output
ln -s replay "$T/new/alias"
deny 'replay/ is reserved' init --instructions alias/template
init --skills .agents/skills > "$T/init.log"
[ ! -e "$T/new/replay" ]
if grep -r -F "$marker" "$T/new" || G grep -F "$marker" HEAD; then exit 1; fi
echo "✓ Git archive omits replay and fresh combined init copies no replay data"

# shellcheck source=tools/tests/pdf-tools.sh
. tools/tests/pdf-tools.sh
rc=0; pdf_tools "Replay delivery" || rc=$?
[ "$rc" = 0 ] || exit $(( rc == 2 ))
cat > "$A/list" <<'EOF'
assessment observability
assessment sre
report scan.md
evidence sre/inventory.md
deliver store-neighbour/report.md
deliver scan.md
deliver sre/inventory.md
EOF
commit delivery
pkg --name delivery
unzip -q "$T/out/"*.zip -d "$T/unpacked"
cmp "$T/unpacked/"*/scan.md "$S/stage-4/snapshot/assessment/scan.md"
cmp "$T/unpacked/"*/sre/inventory.md "$S/sre/stage-4/snapshot/assessment/sre/inventory.md"
cmp "$T/unpacked/"*/store-neighbour/report.md "$A/store-neighbour/report.md"
if grep -rF "$marker" "$T/unpacked"; then exit 1; fi
for pdf in "$T/unpacked/"*/*.pdf; do
  pdftotext "$pdf" "$T/text"
  if grep -F "$marker" "$T/text"; then exit 1; fi
done
echo "✓ combined delivery packages the original files identical to frozen ones, no canary"
