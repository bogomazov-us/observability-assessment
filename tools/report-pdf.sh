#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Build one stage report (or its evidence bundle) into a PDF with the kit's report style,
# then check it. See templates/stage-report.md.
#
#   tools/report-pdf.sh --project NAME --stage "3 Gap" --version COMMIT --out FILE.pdf \
#       [--title TITLE] [--part TEXT] [--landscape] [--no-toc] [--ids REGEX] [--external FILE]...
#       FILE.md [FILE.md ...]
#
# Sources are plain Markdown, concatenated in order. Relative links keep their text only
# (the target is not in the PDF); web links stay live. The footer carries project, stage,
# version and page (--part replaces "stage STAGE" there); the build history goes to the PDF metadata.
# Checks: every id the sources cite (default: L-, E-, G-, F-, D-, REC- with two or three
# digits) is found in the PDF's text; every font is embedded; no HTML in the Markdown. When the
# sources hold an evidence catalog — headings "### E-NNN — name", or table rows whose first cell
# is the id — every cited E- id resolves to an entry here or in an --external file (another
# stage's report, not rendered), no entry id is repeated, and each entry states its window
# ("Checked at" or "window"), "Result" and "Limits" (for a table: those columns, filled).
# The PDF is rendered by tools/render-pdf.py, which loads no resource a source points at (an
# image file, an SVG, a style sheet, a URL): a source that asks for one stops the build. The one
# exception is a PNG or JPEG written into the source as a base64 data: URL (render-pdf.py).
# Needs pandoc, weasyprint, pdftotext, pdffonts, and Python 3 for the catalog check.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJECT=""; STAGE=""; VERSION=""; OUT=""; TITLE=""; PART=""; LANDSCAPE=""; TOC="--toc"
IDS='\b(L|E|G|F|D|REC)-[0-9]{2,3}\b'
FILES=(); EXTERNAL=()
while [ $# -gt 0 ]; do
  case "$1" in
    --project) PROJECT="$2"; shift 2 ;;
    --stage) STAGE="$2"; shift 2 ;;
    --version) VERSION="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    --title) TITLE="$2"; shift 2 ;;
    --part) PART="$2"; shift 2 ;;
    --landscape) LANDSCAPE=1; shift ;;
    --no-toc) TOC=""; shift ;;
    --ids) IDS="$2"; shift 2 ;;
    --external) EXTERNAL+=("$2"); shift 2 ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) FILES+=("$1"); shift ;;
  esac
done
[ -n "$PROJECT" ] && [ -n "$STAGE" ] && [ -n "$VERSION" ] && [ -n "$OUT" ] && [ ${#FILES[@]} -gt 0 ] || {
  echo "usage: report-pdf.sh --project NAME --stage STAGE --version COMMIT --out FILE.pdf FILE.md..." >&2; exit 2; }
for f in "${FILES[@]}"; do [ -f "$f" ] || { echo "missing source: $f" >&2; exit 2; }; done
missing=(); for t in pandoc weasyprint pdftotext pdffonts python3; do command -v "$t" >/dev/null || missing+=("$t"); done
[ ${#missing[@]} -eq 0 ] || { echo "report-pdf.sh: needs ${missing[*]}, not found on PATH (CONTRIBUTING.md, \"Requirements\")" >&2; exit 2; }
# The footer and the title say "stage" themselves; "--stage 'Stage 5'" would print it twice.
STAGE="${STAGE#[Ss]tage }"
[ -n "$TITLE" ] || TITLE="Observability assessment — stage $STAGE"
[ -n "$PART" ] || PART="stage $STAGE"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
: > "$TMP/src.md"
for f in "${FILES[@]}"; do
  # a link to anything but the web keeps its text; an image (![..](..)) is left to the renderer
  perl -pe 's/(?<!!)\[([^\]]+)\]\((?!https?:)[^)]*\)/$1/g' "$f" >> "$TMP/src.md"
  printf '\n\n' >> "$TMP/src.md"
done
# The first heading of the sources is the title; the title block repeats it otherwise.
perl -0pi -e 's/\A\s*# [^\n]*\n//' "$TMP/src.md"

pandoc "$TMP/src.md" -f gfm -t html5 -s $TOC --toc-depth=2 -M document-css=false \
  --metadata title="$TITLE" --metadata date="$PROJECT · version $VERSION" \
  --metadata keywords="built $(date -u +%Y-%m-%dT%H:%MZ) from ${FILES[*]##*/}" \
  -o "$TMP/report.html"
"$HERE/wide-tables.pl" "$TMP/report.html"
{
  printf '@page { @bottom-left { content: "%s · %s · %s"; font: 8.5pt "IBM Plex Sans", Helvetica, Arial, sans-serif; color: #4b5563; } }\n' \
    "$PROJECT" "$PART" "$VERSION"
  [ -n "$LANDSCAPE" ] && printf '@page { size: A4 landscape; }\n'
} > "$TMP/page.css"
mkdir -p "$(dirname "$OUT")"
# WeasyPrint through tools/render-pdf.py, which loads no resource the document asks for: the
# PDF holds the sources' text (data: PNG and JPEG images included) and the kit's style, and
# nothing a source points at.
# The interpreter: KIT_WEASYPRINT_PYTHON when set, else python3, else the one the weasyprint
# command's first line names (a pipx install). Each is an argument list, so a path with spaces
# holds; a shebang is split on spaces ("/usr/bin/env python3"), so there set the variable.
WPY=()
wpy() { "$@" -c 'import weasyprint' 2>/dev/null && WPY=("$@"); }
if [ -n "${KIT_WEASYPRINT_PYTHON:-}" ]; then
  wpy "$KIT_WEASYPRINT_PYTHON" || { echo "report-pdf.sh: KIT_WEASYPRINT_PYTHON=$KIT_WEASYPRINT_PYTHON does not import weasyprint" >&2; exit 2; }
else
  wpy python3 || { read -r -a shebang < <(sed -n '1s/^#! *//p' "$(command -v weasyprint)"); [ ${#shebang[@]} -eq 0 ] || wpy "${shebang[@]}"; } || true
fi
[ ${#WPY[@]} -gt 0 ] || { echo "report-pdf.sh: no Python here imports weasyprint (python3, the one the weasyprint command runs, or set KIT_WEASYPRINT_PYTHON)" >&2; exit 2; }
"${WPY[@]}" "$HERE/render-pdf.py" "$OUT" "$TMP/report.html" "$HERE/report.css" "$TMP/page.css" \
  || { echo "✗ $OUT not built"; exit 1; }

FAIL=0
# Form checks on the sources: no HTML for print effects; wide tables are named.
HTML="$(perl -ne '$c=!$c if /^\s*```/; print "$ARGV:$.: $_" if !$c && /<\/?(div|span|br|p|table|font|style)\b/i' "${FILES[@]}")"
[ -n "$HTML" ] && { echo "✗ HTML in the Markdown (print effects belong in the export style):"; echo "$HTML" | head -5; FAIL=1; }
perl -ne '$c=!$c if /^\s*```/; if (!$c && /^\|.*\|\s*$/ && !/^\|[\s:|-]+\|\s*$/) { $n=()=/\|/g; print "! $ARGV:$.: table of ".($n-1)." columns; at most four of running text\n" if $n-1>5 && !$seen{"$ARGV"}{$n}++ }' "${FILES[@]}"
# Evidence catalog: references resolve, ids are unique, entries carry their fields. One
# implementation, shared with the finding check: tools/recordcheck.py (tools/recordcheck.md).
EXT=(); for x in ${EXTERNAL[@]+"${EXTERNAL[@]}"}; do EXT+=(--external "$x"); done
python3 "$HERE/recordcheck.py" catalog "${FILES[@]}" ${EXT[@]+"${EXT[@]}"} || FAIL=1
TEXT="$(pdftotext "$OUT" - | tr -s ' \n' ' ')"
MISSING="$({ grep -ohE "$IDS" "$TMP/src.md" || true; } | sort -u | while read -r id; do
  printf '%s' "$TEXT" | grep -qF -- "$id" || echo "$id"; done)"
[ -n "$MISSING" ] && { echo "✗ ids cited in the sources but not found in the PDF text:"; echo "$MISSING" | head -20; FAIL=1; }
pdffonts "$OUT" | awk 'NR>2 && $(NF-4)!="yes" {bad=1} END {exit bad}' || { echo "✗ a font is not embedded"; FAIL=1; }
[ $FAIL -eq 0 ] && echo "✓ $OUT"
exit $FAIL
