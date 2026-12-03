#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Build what is handed to the client from an allowlist: the assessment report and the evidence
# bundle (tools/assessment-pdf.sh), plus each file the manifest names on a "deliver" line, and
# nothing else (method/agent-data-handling.md, "How outputs are stored, and what may leave").
#
#   tools/package.sh --manifest FILE --project NAME --out-dir DIR [--name PREFIX] [--draft]
#       [--decisions FILE] [--replace]
#
# The manifest is the one tools/assessment-pdf.sh reads, with one more document word:
#
#   deliver     roadmap.md                a file handed over as it is, path relative to the
#   deliver     spec-set/observability-spec.yml     manifest's folder; one path per line
#
# The package is one commit. HEAD is resolved once to its full id; the manifest's folder is
# taken from that commit (git archive) into a temporary snapshot, and the manifest, the state
# files, the summary check and every source are read there, never from the working tree. A
# file that is ignored or not committed does not exist for the package.
#
# Refusals (exit 1; nothing is written to DIR):
# - the manifest's folder is not in a git work tree, or it has a change not committed (tracked,
#   or untracked and not ignored, whatever status.showUntrackedFiles says);
# - the manifest is not committed;
# - a report, evidence or deliver path that is absolute, climbs out with "..", has a "." part, or has a part
#   that is hidden (starts with "."), __MACOSX, scratch, progress, reviews or exports: working
#   files and raw exports do not leave, through a PDF or as a file, even when listed;
# - a source that is not a regular committed file (missing, a directory, a symbolic link, a
#   submodule); paths are literal, never patterns;
# - a deliver line with more than one path, a deliver path named twice, or one at the top of the
#   folder named SHA256SUMS or like a built PDF (NAME-report-*.pdf, NAME-evidence-*.pdf);
# - without --draft: acceptance.state is not ready_for_delivery or accepted, or the acceptance
#   record fails tools/stagegate.py lint (G18). It is read from engagement-state.yml beside the
#   manifest (the observability file, which holds acceptance in a combined engagement), or from
#   sre/engagement-state.yml when the SRE assessment is alone; a combined SRE file alone is
#   refused;
# - the report build fails, including on the summary check (G21), or it does not give both the
#   report and the evidence PDF;
# - NAME-VERSION or its zip already exists in DIR, unless --replace.
#
# --draft builds at any acceptance state and always marks the version COMMIT-draft, in the
# names and in every page footer; nothing in a draft says it was accepted.
#
# Output: DIR/NAME-VERSION/ with the two PDFs, the deliver files at their paths and
# SHA256SUMS, and DIR/NAME-VERSION.zip of that folder; NAME defaults as in
# tools/assessment-pdf.sh. The zip is checked against SHA256SUMS before it is published. Its
# member order, dates and modes are fixed; the PDFs may differ from one build to the next.
# The package is assembled next to DIR and moved into place; with --replace the earlier
# package is kept until the new one is in place. Exit 2: usage or an unreadable manifest.
# Tests: tools/tests/test_package.sh.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
MANIFEST=""; PROJECT=""; OUTDIR=""; NAME=""; DRAFT=0; DECISIONS=""; REPLACE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --manifest) MANIFEST="$2"; shift 2 ;;
    --project) PROJECT="$2"; shift 2 ;;
    --out-dir) OUTDIR="$2"; shift 2 ;;
    --name) NAME="$2"; shift 2 ;;
    --decisions) DECISIONS="$2"; shift 2 ;;
    --draft) DRAFT=1; shift ;;
    --replace) REPLACE=1; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
[ -n "$MANIFEST" ] && [ -n "$PROJECT" ] && [ -n "$OUTDIR" ] && [ -f "$MANIFEST" ] || {
  echo "usage: package.sh --manifest FILE --project NAME --out-dir DIR [--name PREFIX] [--draft] [--decisions FILE] [--replace]" >&2; exit 2; }
BASE="$(cd "$(dirname "$MANIFEST")" && pwd)"
MNAME="$(basename "$MANIFEST")"
refuse() { echo "package: $*" >&2; exit 1; }
export GIT_LITERAL_PATHSPECS=1

# One commit, clean.
git -C "$BASE" rev-parse --is-inside-work-tree >/dev/null 2>&1 || refuse "$BASE is not in a git work tree"
[ -z "$(git -C "$BASE" status --porcelain --untracked-files=all -- .)" ] || {
  git -C "$BASE" status --short --untracked-files=all -- . >&2; refuse "changes not committed under $BASE; commit them, then package"; }
SHA="$(git -C "$BASE" rev-parse --verify "HEAD^{commit}")"
COMMIT="$(git -C "$BASE" rev-parse --short "$SHA")"
REL="$(git -C "$BASE" rev-parse --show-prefix)"   # the manifest's folder in the repository, with a trailing /
mode() { git -C "$BASE" ls-tree --full-tree "$SHA" -- "$1" | awk -v p="$1" -F'\t' '$2 == p { split($1, a, " "); print a[1] }'; }
regular() { case "$(mode "$REL$1")" in 100644|100755) return 0 ;; esac; return 1; }
regular "$MNAME" || refuse "the manifest $MNAME is not committed at $COMMIT"

TMP="$(mktemp -d)"; STAGE=""
cleanup() { rm -rf "$TMP"; [ -z "$STAGE" ] || rm -rf "$STAGE"; }
trap cleanup EXIT
SNAP="$TMP/snap"; mkdir -p "$SNAP"
TOP="$(git -C "$BASE" rev-parse --show-toplevel)"   # git archive in a subfolder reads only that subfolder
git -C "$TOP" archive --format=tar "$SHA:${REL%/}" | tar -x -C "$SNAP"
[ -f "$SNAP/$MNAME" ] || refuse "the commit snapshot has no $MNAME"

# The allowlist: every source a regular committed file in the folder, none a working file.
DELIVER=(); SEEN="|"
while read -r part file extra; do
  case "$part" in
    ''|\#*|assessment) continue ;;
    report|evidence|deliver) ;;
    *) continue ;;  # tools/assessment-pdf.sh reports an unknown word
  esac
  [ "$part" != deliver ] || [ -z "$extra" ] || refuse "deliver $file $extra: one path per deliver line, no selectors"
  path="$file"
  case "/$path/" in
    //*|*/../*|*//*) refuse "$part $file: the path is absolute or leaves the manifest's folder" ;;
    */./*) refuse "$part $file: write the path plainly, without a . part" ;;
  esac
  IFS=/ read -r -a parts <<<"$path"
  for p in "${parts[@]}"; do
    case "$p" in
      .*|__MACOSX|scratch|progress|reviews|exports)
        refuse "$part $file: '$p' is a working file or a raw export, and does not leave" ;;
    esac
  done
  regular "$path" || refuse "$part $file is not a regular file committed at $COMMIT"
  [ "$part" = deliver ] || continue
  [ "$path" != SHA256SUMS ] || refuse "deliver $file: SHA256SUMS is the package's own"
  case "$path" in */*) ;; *-report-*.pdf|*-evidence-*.pdf) refuse "deliver $file is the name of a built PDF" ;; esac
  case "$SEEN" in *"|$path|"*) refuse "deliver $file is listed twice" ;; esac
  SEEN="$SEEN$path|"; DELIVER+=("$path")
done < "$SNAP/$MNAME"

# The acceptance record, from the commit.
STATE=""
if [ -f "$SNAP/engagement-state.yml" ]; then STATE="$SNAP/engagement-state.yml"
elif [ -f "$SNAP/sre/engagement-state.yml" ]; then STATE="$SNAP/sre/engagement-state.yml"; fi
[ -n "$DECISIONS" ] || { git -C "$BASE" cat-file -e "$SHA:decisions.md" 2>/dev/null \
  && git -C "$BASE" show "$SHA:decisions.md" > "$TMP/decisions.md" && DECISIONS="$TMP/decisions.md"; } || true
DEC=(); [ -n "$DECISIONS" ] && DEC=(--decisions "$DECISIONS")
ACC="none"; COMBINED_SRE=0
if [ -n "$STATE" ]; then
  read -r ACC COMBINED_SRE < <(python3 -I -c 'import sys, yaml
d = yaml.safe_load(open(sys.argv[1])) or {}
d = d if isinstance(d, dict) else {}
a = d.get("acceptance") if isinstance(d.get("acceptance"), dict) else {}
s = d.get("scope") if isinstance(d.get("scope"), dict) else {}
print(a.get("state") or "none", int(d.get("assessment") == "sre" and s.get("combined") is True))' "$STATE") \
    || refuse "cannot read ${STATE#"$SNAP"/} (PyYAML is required: pip install -r requirements.txt)"
fi
if [ $DRAFT -eq 0 ]; then
  [ "$COMBINED_SRE" -eq 0 ] || refuse "a combined engagement records acceptance in engagement-state.yml beside the manifest, and it is not committed"
  case "$ACC" in
    ready_for_delivery|accepted) ;;
    *) refuse "acceptance.state is $ACC${STATE:+ in ${STATE#"$SNAP"/}}${STATE:- (no engagement state beside the manifest)} at $COMMIT; a package is built from ready_for_delivery on, or with --draft" ;;
  esac
  set +e; lint="$(python3 "$HERE/stagegate.py" lint "$STATE" ${DEC[@]+"${DEC[@]}"} 2>&1)"; code=$?; set -e
  [ $code -ne 2 ] || refuse "the state file cannot be linted: $lint"
  if grep -q ' G18 ' <<<"$lint"; then grep ' G18 ' <<<"$lint" >&2; refuse "the acceptance record does not hold (G18)"; fi
  VERSION="$COMMIT"
else
  VERSION="$COMMIT-draft"
fi

# Build from the snapshot; the summary check (G21) runs inside the report build.
NAMEARG=(); [ -n "$NAME" ] && NAMEARG=(--name "$NAME")
"$HERE/assessment-pdf.sh" --manifest "$SNAP/$MNAME" --project "$PROJECT" --version "$VERSION" \
  --out-dir "$TMP/pdf" ${NAMEARG[@]+"${NAMEARG[@]}"} ${DEC[@]+"${DEC[@]}"} || refuse "the report build failed"
REPORT="$(find "$TMP/pdf" -maxdepth 1 -name "*-report-$VERSION.pdf")"
[ "$(printf '%s\n' "$REPORT" | grep -c .)" -eq 1 ] || refuse "the build gave no single report PDF"
PREFIX="$(basename "$REPORT" "-report-$VERSION.pdf")"
EVIDENCE="$TMP/pdf/$PREFIX-evidence-$VERSION.pdf"
[ -f "$EVIDENCE" ] || refuse "the build gave no evidence PDF; a package holds the report and the evidence bundle (an evidence line in the manifest)"
[ "$(find "$TMP/pdf" -maxdepth 1 -name '*.pdf' | wc -l | tr -d ' ')" -eq 2 ] || refuse "the build gave other PDFs than the report and the evidence bundle"
PKG="$PREFIX-$VERSION"
for f in ${DELIVER[@]+"${DELIVER[@]}"}; do
  case "$f" in "$(basename "$REPORT")"|"$(basename "$EVIDENCE")") refuse "deliver $f is the name of a built PDF" ;; esac
done
mkdir -p "$TMP/$PKG"
cp "$REPORT" "$EVIDENCE" "$TMP/$PKG/"
for f in ${DELIVER[@]+"${DELIVER[@]}"}; do
  mkdir -p "$TMP/$PKG/$(dirname "$f")"
  cp "$SNAP/$f" "$TMP/$PKG/$f"
done
python3 -I - "$TMP/$PKG" "$TMP/$PKG.zip" <<'PY'
import hashlib, os, sys, zipfile
root, out = sys.argv[1], sys.argv[2]
files = sorted(os.path.relpath(os.path.join(d, f), root) for d, _, fs in os.walk(root) for f in fs)
def digest(b): return hashlib.sha256(b).hexdigest()
sums = "".join(f"{digest(open(os.path.join(root, f), 'rb').read())}  {f}\n" for f in files)
with open(os.path.join(root, "SHA256SUMS"), "w") as s:
    s.write(sums)
name = os.path.basename(root)
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for f in files + ["SHA256SUMS"]:
        info = zipfile.ZipInfo(f"{name}/{f}", date_time=(1980, 1, 1, 0, 0, 0))
        info.external_attr = 0o644 << 16
        z.writestr(info, open(os.path.join(root, f), "rb").read(), zipfile.ZIP_DEFLATED)
# The zip as published: readable, each member once, each file matching SHA256SUMS.
with zipfile.ZipFile(out) as z:
    names = z.namelist()
    if z.testzip() is not None or len(names) != len(set(names)) or names.count(f"{name}/SHA256SUMS") != 1:
        sys.exit("package: the zip does not read back")
    listed = dict(reversed(line.split("  ", 1)) for line in z.read(f"{name}/SHA256SUMS").decode().splitlines())
    if sorted(listed) != files or any(digest(z.read(f"{name}/{f}")) != h for f, h in listed.items()):
        sys.exit("package: the zip does not match SHA256SUMS")
PY

# Publish: assembled next to DIR, then moved into place; an earlier package is kept until then.
mkdir -p "$OUTDIR"
if [ $REPLACE -eq 0 ] && { [ -e "$OUTDIR/$PKG" ] || [ -e "$OUTDIR/$PKG.zip" ]; }; then
  refuse "$OUTDIR/$PKG already exists; pass --replace to replace it"
fi
STAGE="$(mktemp -d "$OUTDIR/.package.XXXXXX")" || refuse "cannot write to $OUTDIR"
mv "$TMP/$PKG" "$TMP/$PKG.zip" "$STAGE/"
mkdir "$STAGE/old"
for x in "$PKG" "$PKG.zip"; do [ ! -e "$OUTDIR/$x" ] || mv "$OUTDIR/$x" "$STAGE/old/"; done
if ! { mv "$STAGE/$PKG" "$OUTDIR/" && mv "$STAGE/$PKG.zip" "$OUTDIR/"; }; then
  rm -rf "${OUTDIR:?}/$PKG" "$OUTDIR/$PKG.zip"
  for x in "$PKG" "$PKG.zip"; do [ ! -e "$STAGE/old/$x" ] || mv "$STAGE/old/$x" "$OUTDIR/"; done
  refuse "could not move the package into $OUTDIR; the earlier one, if any, is kept"
fi
echo "$OUTDIR/$PKG.zip"
[ $DRAFT -eq 0 ] || echo "package: a draft: acceptance.state is $ACC" >&2
exit 0
