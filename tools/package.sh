#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Build what is handed to the client from an allowlist: the assessment report and the evidence
# bundle (tools/assessment-pdf.sh), plus each file the manifest names on a "deliver" line, and
# nothing else (method/agent-data-handling.md, "How outputs are stored, and what may leave").
#
#   tools/package.sh --manifest FILE --project NAME --out-dir DIR [--name PREFIX] [--draft]
#       [--decisions PATH] [--replace]
#
# The manifest is the one tools/assessment-pdf.sh reads, with one more document word:
#
#   deliver     roadmap.md                a file handed over as it is, path relative to the
#   deliver     spec-set/observability-spec.yml     manifest's folder; one path per line
#
# The package is one commit. HEAD is resolved once to its full id, and only what the package
# reads is taken from that commit, blob by blob (git cat-file, so no .gitattributes filter or
# export rule applies), into an empty temporary folder: the manifest, the sources it lists, the
# state files and the decision register. Nothing else of the repository is there for the PDF
# build to reach, and a file that is ignored or not committed does not exist for the package.
#
# Refusals (exit 1; nothing is written to DIR):
# - the manifest's folder is not in a git work tree, git status fails, or the folder has a
#   change not committed (tracked, or untracked and not ignored, whatever
#   status.showUntrackedFiles says);
# - the manifest, a source, a state file or the decision register is not a regular committed
#   file (missing, a directory, a symbolic link, a submodule); paths are literal, not patterns;
# - a path in replay/ or under the recorded store, even for a draft. The delivery
#   sources themselves may be identical to their frozen copies;
# - a report, evidence or deliver path that is absolute, has a "." or ".." part, or a part that
#   is hidden (starts with "."), __MACOSX, scratch, progress, reviews or exports: working files
#   and raw exports do not leave, through a PDF or as a file, even when listed;
# - a report or evidence source that embeds a resource (a Markdown image, an HTML img, link,
#   iframe, object, embed, source, video, audio, script or style tag, a CSS url() or @import):
#   a PDF holds the listed text only; a figure is handed over on a deliver line, or written into
#   the source as a base64 data: PNG or JPEG (tools/render-pdf.py), which is part of the text: a
#   Markdown image of one, or an img with only alt and src, is not refused here. That scan is an
#   early, readable refusal; the boundary is the renderer, tools/render-pdf.py, which loads no
#   resource a document asks for (an SVG image included) and fails the build when one is asked;
# - a deliver line with more than one path, a deliver path named twice, or one whose first part
#   is SHA256SUMS or named like a built PDF (NAME-report-*.pdf, NAME-evidence-*.pdf);
# - without --draft: "report summary.md" is not the first report line (the final report opens
#   with the summary, and the summary check, G21, runs on it); or tools/stagegate.py acceptance does not complete with
#   "acceptance ok: ready_for_delivery" or "acceptance ok: accepted". It reads engagement-state.yml
#   beside the manifest, and sre/engagement-state.yml; a combined engagement needs both, each
#   with six stages confirmed, the SRE file without an acceptance record and, from validated on,
#   no provisional answer; from validated on every recorded answer has a known actor; and
#   acceptance.by and every current answered_by are {name, role}, not free text (G18, G17;
#   warning W09 until 0.22.0);
# - a state file records a correction (a supersession, superseded_by or superseded_ref, or
#   scope.lead_corrections) and no decision register is found: the correction changes who
#   authorized what only once its decision is verified there (tools/stagegate.md); the register
#   is passed to both the acceptance check (G18) and the summary check (G21);
# - the report build fails, including on G21, or it does not give both the report and the
#   evidence PDF;
# - NAME-VERSION or its zip already exists in DIR, unless --replace.
#
# --decisions PATH names the decision register by its path in the repository at that commit
# (relative to the repository root); without it, decisions.md beside the manifest, then at the
# repository root, if committed.
#
# --draft builds at any acceptance state, without the acceptance check and without requiring
# the summary, and always marks the version COMMIT-draft, in the names and in every page footer.
# A draft of an engagement already accepted keeps its summary as it is, acceptance included: the
# draft mark is the version, not the text.
#
# Output: DIR/NAME-VERSION/ with the two PDFs, the deliver files at their paths and SHA256SUMS,
# and DIR/NAME-VERSION.zip of that folder; NAME defaults as in tools/assessment-pdf.sh. The zip
# is read back against SHA256SUMS before it is published. Its member order, dates and modes are
# fixed; the PDFs may differ from one build to the next. The package is assembled in DIR and
# moved into place; with --replace the earlier package is moved aside first and moved back if
# the new one cannot be put in place; if even that fails, it is left in DIR/.package-old.* and
# the message names it. Exit 2: usage or an unreadable manifest. Tests:
# tools/tests/test_package.sh.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
MANIFEST=""; PROJECT=""; OUTDIR=""; NAME=""; DRAFT=0; DECPATH=""; REPLACE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --manifest) MANIFEST="$2"; shift 2 ;;
    --project) PROJECT="$2"; shift 2 ;;
    --out-dir) OUTDIR="$2"; shift 2 ;;
    --name) NAME="$2"; shift 2 ;;
    --decisions) DECPATH="$2"; shift 2 ;;
    --draft) DRAFT=1; shift ;;
    --replace) REPLACE=1; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
[ -n "$MANIFEST" ] && [ -n "$PROJECT" ] && [ -n "$OUTDIR" ] && [ -f "$MANIFEST" ] || {
  echo "usage: package.sh --manifest FILE --project NAME --out-dir DIR [--name PREFIX] [--draft] [--decisions PATH] [--replace]" >&2; exit 2; }
BASE="$(cd "$(dirname "$MANIFEST")" && pwd)"
MNAME="$(basename "$MANIFEST")"
refuse() { echo "package: $*" >&2; exit 1; }
export GIT_LITERAL_PATHSPECS=1

# One commit, clean.
git -C "$BASE" rev-parse --is-inside-work-tree >/dev/null 2>&1 || refuse "$BASE is not in a git work tree"
st="$(git -C "$BASE" status --porcelain --untracked-files=all -- .)" || refuse "git status failed under $BASE"
[ -z "$st" ] || { printf '%s\n' "$st" >&2; refuse "changes not committed under $BASE; commit them, then package"; }
SHA="$(git -C "$BASE" rev-parse --verify "HEAD^{commit}")"
COMMIT="$(git -C "$BASE" rev-parse --short "$SHA")"
REL="$(git -C "$BASE" rev-parse --show-prefix)"   # the manifest's folder in the repository, with a trailing /
mode() { git -C "$BASE" ls-tree --full-tree "$SHA" -- "$1" | awk -v p="$1" -F'\t' '$2 == p { split($1, a, " "); print a[1] }'; }
regular() { case "$(mode "$1")" in 100644|100755) return 0 ;; esac; return 1; }   # a repository path

TMP="$(mktemp -d)"; STAGE=""
cleanup() { rm -rf "$TMP"; [ -z "$STAGE" ] || rm -rf "$STAGE"; }
trap cleanup EXIT
SNAP="$TMP/snap"; mkdir -p "$SNAP"
# take REPO_PATH from the commit to SNAP/DEST
ROOT="$(git -C "$BASE" rev-parse --show-toplevel)"
python3 -IB "$HERE/package-paths.py" "$ROOT" "$SHA" "$MANIFEST" "$OUTDIR" > "$TMP/exclusions" ||
  refuse "could not establish replay boundaries"
take() {
  local excluded ancestor
  case "/$1/" in */replay/*) refuse "$1 is a replay path" ;; esac
  while IFS= read -r -d '' excluded; do
    case "$ROOT/$1/" in "$excluded/"*) refuse "$1 is inside the replay store" ;; esac
    # On a case-insensitive volume Git and retention can spell the same
    # directory differently. Check every existing ancestor before cat-file.
    ancestor="$1"
    while [ -n "$ancestor" ]; do
      if [ "$ROOT/$ancestor" -ef "$excluded" ]; then
        refuse "$1 is inside the replay store"
      fi
      case "$ancestor" in */*) ancestor="${ancestor%/*}" ;; *) break ;; esac
    done
  done < "$TMP/exclusions"
  mkdir -p "$(dirname "$SNAP/$2")"
  git -C "$BASE" cat-file blob "$SHA:$1" > "$SNAP/$2"
}

regular "$REL$MNAME" || refuse "the manifest $MNAME is not a regular file committed at $COMMIT"
take "$REL$MNAME" "$MNAME"

# The allowlist: every source a regular committed file in the folder, none a working file.
DELIVER=(); SEEN="|"; SUMMARY=0; FIRST=""
RESOURCE='!\[|<(img|link|iframe|object|embed|source|video|audio|script|style)[[:space:]>/]|url\(|@import'
DATA_URL='data:image/(png|jpeg);base64,[A-Za-z0-9+/=]*'
DATA_MD='!\[[^]]*\]\('"$DATA_URL"'\)'
DATA_IMG='<img( alt="[^"<>]*" src="'"$DATA_URL"'"| src="'"$DATA_URL"'"( alt="[^"<>]*")?)[[:space:]]*/?>'
while read -r part file extra; do
  case "$part" in
    ''|\#*|assessment) continue ;;
    report|evidence|deliver) ;;
    *) continue ;;  # tools/assessment-pdf.sh reports an unknown word
  esac
  [ "$part" != deliver ] || [ -z "$extra" ] || refuse "deliver $file $extra: one path per deliver line, no selectors"
  case "/$file/" in
    //*|*/../*|*//*) refuse "$part $file: the path is absolute or leaves the manifest's folder" ;;
    */./*) refuse "$part $file: write the path plainly, without a . part" ;;
  esac
  IFS=/ read -r -a parts <<<"$file"
  for p in "${parts[@]}"; do
    case "$p" in
      .*|__MACOSX|scratch|progress|reviews|exports)
        refuse "$part $file: '$p' is a working file or a raw export, and does not leave" ;;
    esac
  done
  regular "$REL$file" || refuse "$part $file is not a regular file committed at $COMMIT"
  [ -f "$SNAP/$file" ] || take "$REL$file" "$file"
  if [ "$part" != deliver ]; then
    # An early, readable refusal; the renderer itself loads no resource (tools/render-pdf.py).
    # An image written into the source (a data: URL) is text, not a resource: taken out first.
    set +e; sed -E "s#$DATA_MD##g; s#$DATA_IMG##g" "$SNAP/$file" > "$TMP/scan"; sc=$?
    grep -Eiq "$RESOURCE" "$TMP/scan"; g=$?; set -e
    [ $sc -eq 0 ] && [ $g -le 1 ] || refuse "$part $file could not be scanned for embedded resources"
    if [ $g -eq 0 ]; then
      grep -Ein "$RESOURCE" "$TMP/scan" | head -3 >&2
      refuse "$part $file embeds a resource (an image, an HTML resource or a CSS url); a PDF holds the listed text only, and a figure goes on a deliver line"
    fi
    if [ "$part" = report ]; then
      [ -n "$FIRST" ] || FIRST="$file"
      [ "$file" != summary.md ] || SUMMARY=1
    fi
    continue
  fi
  case "${parts[0]}" in
    SHA256SUMS|*-report-*.pdf|*-evidence-*.pdf) refuse "deliver $file: '${parts[0]}' is the name of a file the package makes" ;;
  esac
  case "$SEEN" in *"|$file|"*) refuse "deliver $file is listed twice" ;; esac
  SEEN="$SEEN$file|"; DELIVER+=("$file")
done < "$SNAP/$MNAME"

# The state files and the decision register, from the commit.
STATES=()
for f in engagement-state.yml sre/engagement-state.yml; do
  [ -n "$(mode "$REL$f")" ] || continue
  regular "$REL$f" || refuse "$f is not a regular file committed at $COMMIT"
  take "$REL$f" "$f"; STATES+=("$SNAP/$f")
done
DEC=()
if [ -n "$DECPATH" ]; then
  regular "$DECPATH" || refuse "--decisions $DECPATH is not a regular file committed at $COMMIT (a path from the repository root)"
  take "$DECPATH" ".decisions.md"; DEC=(--decisions "$SNAP/.decisions.md")
else
  for d in "${REL}decisions.md" decisions.md; do
    regular "$d" && { take "$d" ".decisions.md"; DEC=(--decisions "$SNAP/.decisions.md"); break; }
  done
fi

if [ $DRAFT -eq 0 ]; then
  [ $SUMMARY -eq 1 ] && [ "$FIRST" = summary.md ] || refuse "the final package opens with the summary: 'report summary.md' is the first report line of $MNAME (a draft may go without it)"
  [ ${#STATES[@]} -gt 0 ] || refuse "no engagement state is committed beside the manifest; a package is built from ready_for_delivery on, or with --draft"
  # A correction record (a supersession, a lead correction) changes who authorized what only when
  # its decision is verified in the register: without one, the final package is refused.
  if [ ${#DEC[@]} -eq 0 ]; then
    set +e; corr="$(python3 -I - "${STATES[@]}" <<'PY'
import sys, yaml
found = []
for p in sys.argv[1:]:
    d = yaml.safe_load(open(p, encoding="utf-8")) or {}
    d = d if isinstance(d, dict) else {}
    if any(isinstance(q, dict) and ("superseded_by" in q or "superseded_ref" in q) for q in d.get("questions") or []):
        found.append("a superseded question")
    if isinstance(d.get("scope"), dict) and "lead_corrections" in d["scope"]:
        found.append("a lead correction")
print(" and ".join(sorted(set(found))))
PY
)"; ccode=$?; set -e
    [ $ccode -eq 0 ] || refuse "the state files could not be read for correction records"
    [ -z "$corr" ] || refuse "the state records $corr, which rests on a decision in the register: give the decision register (--decisions PATH, or decisions.md committed beside the manifest or at the repository root)"
  fi
  set +e; acc="$(python3 "$HERE/stagegate.py" acceptance "${STATES[@]}" ${DEC[@]+"${DEC[@]}"} 2>&1)"; code=$?; set -e
  ok="$(sed -n 's/^acceptance ok: //p' <<<"$acc")"
  if [ $code -ne 0 ] || [ -z "$ok" ]; then
    printf '%s\n' "$acc" >&2; refuse "the acceptance record does not hold or could not be checked (exit $code)"
  fi
  case "$ok" in
    ready_for_delivery|accepted) ;;
    *) refuse "acceptance.state is $ok at $COMMIT; a package is built from ready_for_delivery on, or with --draft" ;;
  esac
  ACC="$ok"; VERSION="$COMMIT"
else
  ACC="not checked"; VERSION="$COMMIT-draft"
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

# Publish. The new package is assembled in DIR; an earlier one is moved aside to a backup that
# the exit trap does not remove, and moved back if the new one cannot be put in place.
python3 -IB "$HERE/package-paths.py" "$ROOT" "$SHA" "$MANIFEST" "$OUTDIR" \
  "$OUTDIR/$PKG" "$OUTDIR/$PKG.zip" >/dev/null || refuse "unsafe publication path"
mkdir -p "$OUTDIR" 2>/dev/null || refuse "cannot create $OUTDIR"
if [ $REPLACE -eq 0 ] && { [ -e "$OUTDIR/$PKG" ] || [ -e "$OUTDIR/$PKG.zip" ]; }; then
  refuse "$OUTDIR/$PKG already exists; pass --replace to replace it"
fi
STAGE="$(mktemp -d "$OUTDIR/.package-new.XXXXXX" 2>/dev/null)" || refuse "cannot write to $OUTDIR"
mv "$TMP/$PKG" "$TMP/$PKG.zip" "$STAGE/" || refuse "cannot write the package to $OUTDIR"
BACKUP="$(mktemp -d "$OUTDIR/.package-old.XXXXXX" 2>/dev/null)" || refuse "cannot write to $OUTDIR"
# restore: move what was set aside back; on failure keep the backup and say where it is.
restore() {
  local ok=0 x
  for x in "$PKG" "$PKG.zip"; do
    [ -e "$BACKUP/$x" ] || continue
    rm -rf "${OUTDIR:?}/$x" 2>/dev/null || true
    mv "$BACKUP/$x" "$OUTDIR/" || ok=1
  done
  if [ $ok -eq 0 ]; then rmdir "$BACKUP" 2>/dev/null || true; return 0; fi
  return 1
}
undone() {
  if restore; then refuse "$1; the earlier package, if any, is back in place"
  else refuse "$1; the earlier package could not be put back and is kept in $BACKUP: move it back by hand"; fi
}
for x in "$PKG" "$PKG.zip"; do
  if [ -e "$OUTDIR/$x" ] && ! mv "$OUTDIR/$x" "$BACKUP/"; then undone "could not move the earlier $x aside"; fi
done
for x in "$PKG" "$PKG.zip"; do
  if ! mv "$STAGE/$x" "$OUTDIR/"; then
    rm -rf "${OUTDIR:?}/$PKG" "$OUTDIR/$PKG.zip" 2>/dev/null || true
    undone "could not move the package into $OUTDIR"
  fi
done
rm -rf "$BACKUP"
echo "$OUTDIR/$PKG.zip"
[ $DRAFT -eq 0 ] || echo "package: a draft; the acceptance record was not checked" >&2
[ $DRAFT -eq 1 ] || echo "package: acceptance.state is $ACC" >&2
exit 0
