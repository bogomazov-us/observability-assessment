#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Build what is handed to the client from an allowlist: the assessment report and the evidence
# bundle (tools/assessment-pdf.sh), plus each file the manifest names on a "deliver" line, and
# nothing else (method/agent-data-handling.md, "How outputs are stored, and what may leave").
#
#   tools/package.sh --manifest FILE --project NAME --out-dir DIR [--name PREFIX] [--draft]
#
# The manifest is the one tools/assessment-pdf.sh reads, with one more document word:
#
#   deliver     roadmap.md                a file handed over as it is, path relative to the
#   deliver     spec-set/observability-spec.yml     manifest's folder; one per line, no selectors
#
# Refusals (exit 1, nothing is written):
# - the manifest's folder is not in a git work tree, or it has changes not committed (tracked or
#   untracked): the package is the commit, and its name carries that commit;
# - a report, evidence or deliver source is not tracked by git;
# - a deliver path that is absolute, climbs out with "..", or has a part that is hidden (starts
#   with "."), __MACOSX, scratch, progress, reviews or exports: working files and raw exports
#   do not leave, even when listed;
# - acceptance.state is not ready_for_delivery or accepted, read from engagement-state.yml beside
#   the manifest (the observability file, which holds acceptance in a combined engagement), or
#   else sre/engagement-state.yml. --draft builds anyway: the version reads COMMIT-draft in the
#   name and in every page footer, and nothing says it was accepted.
#
# Output: DIR/NAME-VERSION/ with the two PDFs, the deliver files at their paths and SHA256SUMS,
# and DIR/NAME-VERSION.zip of that folder. NAME defaults as in tools/assessment-pdf.sh. Exit 2:
# usage or an unreadable manifest. Tests: tools/tests/test_package.sh.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
MANIFEST=""; PROJECT=""; OUTDIR=""; NAME=""; DRAFT=0
while [ $# -gt 0 ]; do
  case "$1" in
    --manifest) MANIFEST="$2"; shift 2 ;;
    --project) PROJECT="$2"; shift 2 ;;
    --out-dir) OUTDIR="$2"; shift 2 ;;
    --name) NAME="$2"; shift 2 ;;
    --draft) DRAFT=1; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
[ -n "$MANIFEST" ] && [ -n "$PROJECT" ] && [ -n "$OUTDIR" ] && [ -f "$MANIFEST" ] || {
  echo "usage: package.sh --manifest FILE --project NAME --out-dir DIR [--name PREFIX] [--draft]" >&2; exit 2; }
BASE="$(cd "$(dirname "$MANIFEST")" && pwd)"
refuse() { echo "package: $*" >&2; exit 1; }

# The commit, clean.
git -C "$BASE" rev-parse --is-inside-work-tree >/dev/null 2>&1 || refuse "$BASE is not in a git work tree"
[ -z "$(git -C "$BASE" status --porcelain -- .)" ] || {
  git -C "$BASE" status --short -- . >&2; refuse "changes not committed under $BASE; commit them, then package"; }
COMMIT="$(git -C "$BASE" rev-parse --short HEAD)"

# The allowlist, and every source tracked.
DELIVER=()
while read -r part file _; do
  case "$part" in
    ''|\#*|assessment) continue ;;
    report|evidence|deliver) ;;
    *) continue ;;  # tools/assessment-pdf.sh reports an unknown word
  esac
  git -C "$BASE" ls-files --error-unmatch -- "$file" >/dev/null 2>&1 || refuse "$part $file is not tracked by git"
  [ "$part" = deliver ] || continue
  case "/$file/" in
    */../*|//*) refuse "deliver $file: the path is absolute or leaves the manifest's folder" ;;
  esac
  IFS=/ read -r -a parts <<<"$file"
  for p in "${parts[@]}"; do
    case "$p" in
      .*|__MACOSX|scratch|progress|reviews|exports)
        refuse "deliver $file: '$p' is a working file or a raw export, and does not leave" ;;
    esac
  done
  DELIVER+=("$file")
done < "$MANIFEST"

# The acceptance state.
STATE=""
for st in "$BASE/engagement-state.yml" "$BASE/sre/engagement-state.yml"; do [ -f "$st" ] && { STATE="$st"; break; }; done
ACC="none"
if [ -n "$STATE" ]; then
  ACC="$(python3 -I -c 'import sys, yaml
d = yaml.safe_load(open(sys.argv[1])) or {}
a = d.get("acceptance") if isinstance(d, dict) else None
print((a or {}).get("state") or "none" if isinstance(a, dict) or a is None else "none")' "$STATE")" \
    || refuse "cannot read $STATE (PyYAML is required: pip install -r requirements.txt)"
fi
VERSION="$COMMIT"
case "$ACC" in
  ready_for_delivery|accepted) ;;
  *) [ $DRAFT -eq 1 ] || refuse "acceptance.state is $ACC${STATE:+ in ${STATE#"$BASE"/}}${STATE:- (no engagement state beside the manifest)}; a package is built from ready_for_delivery on, or with --draft"
     VERSION="$COMMIT-draft" ;;
esac

# Build into a fresh folder; nothing is left behind on a failure.
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
NAMEARG=(); [ -n "$NAME" ] && NAMEARG=(--name "$NAME")
"$HERE/assessment-pdf.sh" --manifest "$MANIFEST" --project "$PROJECT" --version "$VERSION" \
  --out-dir "$TMP/pdf" ${NAMEARG[@]+"${NAMEARG[@]}"} || refuse "the report build failed"
REPORT="$(ls "$TMP/pdf"/*-report-"$VERSION".pdf)"
PREFIX="$(basename "$REPORT" "-report-$VERSION.pdf")"
PKG="$PREFIX-$VERSION"
mkdir -p "$TMP/$PKG"
cp "$TMP/pdf"/*.pdf "$TMP/$PKG/"
for f in ${DELIVER[@]+"${DELIVER[@]}"}; do
  mkdir -p "$TMP/$PKG/$(dirname "$f")"
  git -C "$BASE" show "HEAD:./$f" > "$TMP/$PKG/$f"   # the committed file, not the working copy
done
python3 -I - "$TMP/$PKG" "$TMP/$PKG.zip" <<'PY'
import hashlib, os, sys, zipfile
root, out = sys.argv[1], sys.argv[2]
files = sorted(os.path.relpath(os.path.join(d, f), root) for d, _, fs in os.walk(root) for f in fs)
with open(os.path.join(root, "SHA256SUMS"), "w") as s:
    for f in files:
        s.write(f"{hashlib.sha256(open(os.path.join(root, f), 'rb').read()).hexdigest()}  {f}\n")
name = os.path.basename(root)
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for f in files + ["SHA256SUMS"]:
        info = zipfile.ZipInfo(f"{name}/{f}", date_time=(1980, 1, 1, 0, 0, 0))
        info.external_attr = 0o644 << 16
        z.writestr(info, open(os.path.join(root, f), "rb").read(), zipfile.ZIP_DEFLATED)
PY
mkdir -p "$OUTDIR"
rm -rf "${OUTDIR:?}/$PKG" "$OUTDIR/$PKG.zip"
mv "$TMP/$PKG" "$TMP/$PKG.zip" "$OUTDIR/"
echo "$OUTDIR/$PKG.zip"
[ $DRAFT -eq 1 ] && [ "$VERSION" != "$COMMIT" ] && echo "package: a draft: acceptance.state is $ACC" >&2
exit 0
