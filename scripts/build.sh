#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Build the kit into one PDF: dist/observability-assessment-kit-v<version>.pdf
#   scripts/build.sh                       build into dist/
#   scripts/build.sh --downloads           build and copy to ~/Downloads (local use)
#   scripts/build.sh --config FILE [--downloads]
#       build an edition defined outside this repository: FILE is a bash file that may set
#       KIT_TITLE, KIT_SUBTITLE, KIT_AUTHOR, KIT_LICENCE, KIT_FOOTER, KIT_NAME, KIT_OUT_DIR
#       and KIT_FILES (paths relative to this repository, or absolute). CONFIG_DIR is set to
#       the directory of FILE before it is read. KIT_FILES may hold "PART: Title | Sentence"
#       entries (format in scripts/files.sh): then each part gets a page and the contents two
#       levels; without them the kit builds flat, as before parts existed.
# Needs pandoc and weasyprint. Same script runs locally and in CI.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG=""; DOWNLOADS=""
while [ $# -gt 0 ]; do
  case "$1" in
    --config) CONFIG="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; shift 2 ;;
    --downloads) DOWNLOADS=1; shift ;;
    *) echo "unknown argument: $1" >&2; exit 1 ;;
  esac
done
missing=(); for t in pandoc weasyprint; do command -v "$t" >/dev/null || missing+=("$t"); done
[ ${#missing[@]} -eq 0 ] || { echo "build.sh: needs ${missing[*]}, not found on PATH (CONTRIBUTING.md, \"Requirements\")" >&2; exit 2; }
cd "$ROOT"
source scripts/files.sh

KIT_TITLE="Observability Assessment Kit"
KIT_SUBTITLE="Method, templates and practice for observability and SRE assessments"
KIT_AUTHOR="Ivan Bogomazov · bogomazov.us"
KIT_LICENCE="CC BY 4.0, code Apache 2.0"
KIT_FOOTER="Observability Assessment Kit · CC BY 4.0 · code Apache 2.0"
KIT_NAME="observability-assessment-kit"
KIT_OUT_DIR="$ROOT/dist"
# shellcheck source=/dev/null disable=SC2034 # the edition config is chosen at run time and reads CONFIG_DIR
if [ -n "$CONFIG" ]; then CONFIG_DIR="$(dirname "$CONFIG")"; source "$CONFIG"; fi

VERSION="$(scripts/version.sh)"
[ ! -f CHANGELOG.md ] || scripts/changelog.sh "$VERSION" >/dev/null  # no section for the version: stop
DATE="$(date -u +%Y-%m-%d)"
mkdir -p "$KIT_OUT_DIR"
OUT="$KIT_OUT_DIR/${KIT_NAME}-v${VERSION}.pdf"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# A chapter that is listed but missing fails the build: a PDF without it would look complete.
MISSING=(); SHIFT=0
for f in "${KIT_FILES[@]}"; do
  case "$f" in "PART: "*) SHIFT=1; continue ;; esac
  [ -f "$f" ] || MISSING+=("$f")
done
if [ ${#MISSING[@]} -gt 0 ]; then
  echo "✗ chapters listed but not found:" >&2; printf '    %s\n' "${MISSING[@]}" >&2
  exit 1
fi

: > "$TMP/kit.md"
ROMAN=(I II III IV V VI VII VIII IX X XI XII XIII XIV XV XVI XVII XVIII XIX XX); PARTS=0
for f in "${KIT_FILES[@]}"; do
  # A part: its own page, a level-1 heading; the chapters under it are shifted one level down.
  case "$f" in "PART: "*)
    entry="${f#PART: }"; title="${entry%%|*}"; title="${title%"${title##*[![:space:]]}"}"
    sentence=""; [[ "$entry" == *"|"* ]] && sentence="${entry#*|}" && sentence="${sentence#"${sentence%%[![:space:]]*}"}"
    printf '<div class="part">\n\n# Part %s · %s\n\n%s\n\n</div>\n\n' "${ROMAN[$PARTS]}" "$title" "$sentence" >> "$TMP/kit.md"
    PARTS=$((PARTS + 1)); continue ;;
  esac
  # relative links do not work inside one PDF: keep the link text only.
  # Spec-set skeletons are demoted one level so they run on under the spec-set page
  # instead of each starting a new, mostly empty page. With parts, every chapter is one level down.
  demote=$SHIFT
  case "$f" in templates/spec-set/README.md) ;; templates/spec-set/*) demote=$((SHIFT + 1)) ;; esac
  # A chapter with a table wider than six columns is set landscape as a whole, so the table does
  # not leave its heading alone on a portrait page.
  wide="$(perl -ne '$c=!$c if /^\s*```/; if (!$c && /^\|.*\|\s*$/) { $n=()=/\|/g; $w=1 if $n-1>6 } END { print $w?1:0 }' "$f")"
  [ "$wide" = 1 ] && printf '<div class="landscape">\n\n' >> "$TMP/kit.md"
  # The PDF includes the worked example in full. Drop standalone README previews
  # before flattening relative links so their alt text does not appear as !text.
  perl -pe 's{^!\[[^\]]+\]\(\./\.github/readme/[a-z]+\.(?:gif|png)\)\s*$}{} if $ARGV =~ m{(?:^|/)README\.md$};
    s/\[([^\]]+)\]\((?!https?:)[^)]*\)/$1/g;
    if (/^\s*```/) { $c = !$c } elsif (!$c && /^(#{1,6}) /) { $l = length($1) + '"$demote"'; $l = 6 if $l > 6; s/^#+/"#" x $l/e }' "$f" >> "$TMP/kit.md"
  [ "$wide" = 1 ] && printf '\n\n</div>\n' >> "$TMP/kit.md"
  printf '\n\n' >> "$TMP/kit.md"
  # After the README: what changed in this version, from the changelog section of the version
  # being built (not the top one, which may be "Unreleased").
  if [ "$f" = README.md ] && [ -f CHANGELOG.md ]; then
    [ "$SHIFT" = 1 ] && printf '#' >> "$TMP/kit.md"
    printf '# What is new in this version\n\n' >> "$TMP/kit.md"
    awk -v v="$VERSION" '/^## /{ if (on) exit; on = ($2 == v) } on' CHANGELOG.md \
      | sed '1s/^## /**/; 1s/$/**/' \
      | perl -pe 's/\[([^\]]+)\]\((?!https?:)[^)]*\)/$1/g' >> "$TMP/kit.md"
    printf '\n\nThe full history is in CHANGELOG.md.\n\n' >> "$TMP/kit.md"
  fi
done

pandoc "$TMP/kit.md" -f gfm -t html5 -s --toc --toc-depth=$((SHIFT + 1)) \
  --metadata title="$KIT_TITLE" -M document-css=false \
  --metadata subtitle="$KIT_SUBTITLE" \
  --metadata author="$KIT_AUTHOR" \
  --metadata date="v${VERSION} · ${DATE}${KIT_LICENCE:+ · $KIT_LICENCE}" \
  -o "$TMP/kit.html"
tools/wide-tables.pl "$TMP/kit.html"
printf '@page { @bottom-left { content: "%s"; } }\n@page :first { @bottom-left { content: none; } }\n' "$KIT_FOOTER" > "$TMP/footer.css"
STYLES=(-s scripts/pdf.css); [ "$SHIFT" = 1 ] && STYLES+=(-s scripts/pdf-parts.css)
weasyprint "${STYLES[@]}" -s "$TMP/footer.css" "$TMP/kit.html" "$OUT"

if [ -n "$DOWNLOADS" ]; then cp "$OUT" "$HOME/Downloads/"; echo "$HOME/Downloads/$(basename "$OUT")"; else echo "$OUT"; fi
