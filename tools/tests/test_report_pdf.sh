#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/report-pdf.sh: a clean source builds and passes; an id that does not reach the
# PDF text fails the build; the whole-assessment build follows the types it holds.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tool="$here/../report-pdf.sh"
# The PDF build needs pandoc, weasyprint and poppler (pdf_tools: skip, or fail in CI).
# shellcheck source=tools/tests/pdf-tools.sh
. "$here/pdf-tools.sh"
pdf_tools "report PDF builds" || exit $(( $? == 2 ))
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
printf '# Stage 3 — gap\n\n## 1. Result\n\nG-01 rests on E-001 and L-07.\n\n| ID | Object | Result | Evidence |\n|---|---|---|---|\n| G-01 | `signal.name` | differs | E-001 |\n' > "$tmp/ok.md"
"$tool" --project Demo --stage 3 --version abc1234 --out "$tmp/ok.pdf" "$tmp/ok.md" >/dev/null \
  || { echo "✗ clean source: expected exit 0"; exit 1; }
echo "✓ clean source"
cp "$tmp/ok.md" "$tmp/hidden.md"; printf '\n<!-- E-099 -->\n' >> "$tmp/hidden.md"
if "$tool" --project Demo --stage 3 --version abc1234 --out "$tmp/h.pdf" "$tmp/hidden.md" >/dev/null; then
  echo "✗ an id missing from the PDF text: expected a failure"; exit 1; fi
echo "✓ an id missing from the PDF text fails"
cp "$tmp/ok.md" "$tmp/html.md"; printf '\n<div class="pb"></div>\n' >> "$tmp/html.md"
if "$tool" --project Demo --stage 3 --version abc1234 --out "$tmp/x.pdf" "$tmp/html.md" >/dev/null; then
  echo "✗ HTML in the Markdown: expected a failure"; exit 1; fi
echo "✓ HTML in the Markdown fails"
printf '# Stage 1\n\nG-01 rests on E-001 and E-002.\n\n## Appendix A\n\n### E-001 — a check\n\n- Checked at: 10:00\n- Result: ok\n\n### E-001 — again\n\n- Data window: 7 d\n- Result: ok\n- Limits: none\n' > "$tmp/cat.md"
out="$("$tool" --project Demo --stage 1 --version abc1234 --out "$tmp/c.pdf" "$tmp/cat.md" 2>&1)" && { echo "✗ a broken catalog: expected a failure"; exit 1; }
grep -q "defined more than once: E-001" <<<"$out" || { echo "✗ repeated evidence id not reported"; exit 1; }
grep -q "without a catalog entry: E-002" <<<"$out" || { echo "✗ unresolved evidence id not reported"; exit 1; }
grep -q "E-001 (no limits)" <<<"$out" || { echo "✗ missing evidence field not reported"; exit 1; }
echo "✓ evidence catalog: repeated, unresolved and incomplete entries fail"
printf '# Stage 4\n\nF-001 rests on E-001 and E-002.\n\n## Evidence catalog\n\n| E-id | Check | Window | Result | Limits |\n|---|---|---|---|---|\n| E-001 | a | 7 d | ok | none |\n| E-002 | b | 7 d | ok |  |\n' > "$tmp/tab.md"
out="$("$tool" --project Demo --stage 4 --version abc1234 --out "$tmp/t.pdf" "$tmp/tab.md" 2>&1)" && { echo "✗ a table catalog with an empty limit: expected a failure"; exit 1; }
grep -q "E-002 (no limits)" <<<"$out" || { echo "✗ table catalog field not checked"; exit 1; }
grep -q "without a catalog entry" <<<"$out" && { echo "✗ table catalog ids not resolved"; exit 1; }
echo "✓ evidence catalog as a table: ids resolve, empty fields fail"
# The whole assessment: chapters chosen by section, the report's evidence ids resolved in the bundle.
asm="$here/../assessment-pdf.sh"
mkdir -p "$tmp/a"
printf '# Observability assessment — stage 1: inventory\n\n## 1. Result\n\nL-07 is live (E-101).\n\n## 4. Records\n\n### L-07 — prober\n\n- Evidence: E-101\n\n## Appendix A. Evidence catalog\n\n### E-101 — prober runs\n\n- Checked at: 10:00\n- Result: 1 440 a day\n- Limits: one day\n' > "$tmp/a/s1.md"
printf 'report    s1.md  1\nevidence  s1.md  4 A\n' > "$tmp/a/m.txt"
"$asm" --manifest "$tmp/a/m.txt" --project Demo --version abc1234 --out-dir "$tmp/a/out" >/dev/null \
  || { echo "✗ assessment: expected exit 0"; exit 1; }
pdftotext "$tmp/a/out/observability-assessment-report-abc1234.pdf" - | grep -q "Records" \
  && { echo "✗ assessment: the records went into the report"; exit 1; }
pdftotext "$tmp/a/out/observability-assessment-evidence-abc1234.pdf" - | grep -q "1 440 a day" \
  || { echo "✗ assessment: the catalog is missing from the evidence bundle"; exit 1; }
sed -i.bak 's/(E-101)/(E-109)/' "$tmp/a/s1.md"
out="$("$asm" --manifest "$tmp/a/m.txt" --project Demo --version abc1234 --out-dir "$tmp/a/out" 2>&1)" \
  && { echo "✗ assessment: an id missing from the evidence bundle: expected a failure"; exit 1; }
grep -q "without a catalog entry: E-109" <<<"$out" || { echo "✗ assessment: unresolved id not reported"; exit 1; }
echo "✓ assessment: report and evidence split by section; report ids resolve in the bundle"
grep -q "under columns Window (or Checked at), Result and Limits" <<<"$out" \
  || { echo "✗ assessment: the catalog format not named on failure"; exit 1; }
echo "✓ assessment: a failing catalog check names the format it expects"
# The types set the title and the file names: from the sources, or from "assessment" lines.
mkdir -p "$tmp/s/sre"
printf '# SRE assessment — stage 1: inventory\n\n## 1. Result\n\nB-01 is measured (E-201).\n\n## Appendix A. Evidence catalog\n\n### E-201 — baseline\n\n- Data window: 30 d\n- Result: 3 pages\n- Limits: one export\n' > "$tmp/s/sre/s1.md"
printf 'report    sre/s1.md  1\nevidence  sre/s1.md  A\n' > "$tmp/s/m.txt"
"$asm" --manifest "$tmp/s/m.txt" --project Demo --version abc1234 --out-dir "$tmp/s/out" >/dev/null \
  || { echo "✗ assessment, SRE: expected exit 0"; exit 1; }
txt="$(pdftotext "$tmp/s/out/sre-assessment-report-abc1234.pdf" - | tr -s ' \n' ' ')"
grep -q "SRE assessment — Demo" <<<"$txt" && grep -q "Stage 1: inventory" <<<"$txt" && ! grep -qi "observability" <<<"$txt" \
  && [ -f "$tmp/s/out/sre-assessment-evidence-abc1234.pdf" ] \
  || { echo "✗ assessment, SRE: title, chapter title or file names"; exit 1; }
cp "$tmp/a/s1.md" "$tmp/s/s1.md"; sed -i.bak 's/(E-109)/(E-101)/' "$tmp/s/s1.md"
printf 'report    s1.md  1\nreport    sre/s1.md  1\nevidence  s1.md  A\nevidence  sre/s1.md  A\n' > "$tmp/s/both.txt"
"$asm" --manifest "$tmp/s/both.txt" --project Demo --version abc1234 --out-dir "$tmp/s/out" >/dev/null \
  && pdftotext "$tmp/s/out/observability-sre-assessment-report-abc1234.pdf" - | tr -s ' \n' ' ' | grep -q "Observability and SRE assessment — Demo" \
  || { echo "✗ assessment, combined: title or file name"; exit 1; }
printf 'assessment sre\nreport    s1.md  1\nevidence  s1.md  A\n' > "$tmp/s/named.txt"
"$asm" --manifest "$tmp/s/named.txt" --project Demo --version abc1234 --out-dir "$tmp/s/named" >/dev/null \
  && [ -f "$tmp/s/named/sre-assessment-report-abc1234.pdf" ] || { echo "✗ assessment: an assessment line not followed"; exit 1; }
echo "✓ assessment: title and file names follow the types (SRE, combined, named in the manifest)"
# The wide-table note is for the report; the bundle's records are built without it. A selector
# that matches no section is reported.
mkdir -p "$tmp/w"
printf '# Records\n\n| A | B | C | D | E | F | G |\n|---|---|---|---|---|---|---|\n| L-01 | 2 | 3 | 4 | 5 | 6 | 7 |\n' > "$tmp/w/wide.md"
printf '# Chapter\n\n## 1. Result\n\nL-01 is short.\n' > "$tmp/w/ch.md"
printf 'report    ch.md  1 7\nevidence  wide.md\n' > "$tmp/w/m.txt"
out="$("$asm" --manifest "$tmp/w/m.txt" --project Demo --version abc1234 --out-dir "$tmp/w/out" 2>&1)" \
  || { echo "✗ assessment: wide records in the bundle: expected exit 0"; exit 1; }
grep -q "columns; at most four" <<<"$out" && { echo "✗ assessment: the bundle's wide table noted"; exit 1; }
grep -q 'ch.md: no section matches "7"' <<<"$out" || { echo "✗ assessment: an unmatched selector not reported"; exit 1; }
printf 'report    wide.md\n' > "$tmp/w/r.txt"
out="$("$asm" --manifest "$tmp/w/r.txt" --project Demo --version abc1234 --out-dir "$tmp/w/out" 2>&1)" || true
grep -q "table of 7 columns" <<<"$out" || { echo "✗ assessment: a wide table in the report not noted"; exit 1; }
echo "✓ assessment: wide tables noted in the report only; an unmatched selector reported"
mkdir -p "$tmp/noid"; printf '# Note\n\nNo record is cited here.\n' > "$tmp/noid/n.md"
"$tool" --project Demo --stage 1 --version abc1234 --out "$tmp/noid/n.pdf" "$tmp/noid/n.md" >/dev/null 2>&1 \
  || { echo "✗ a source that cites no id fails the build"; exit 1; }
echo "✓ a source that cites no id builds"
# The renderer loads nothing a source points at: an SVG image or an HTML img of an unlisted file
# stops the build, and no PDF is left.
mkdir -p "$tmp/res"
printf '<svg xmlns="http://www.w3.org/2000/svg" width="300" height="40"><text x="0" y="20">SYNTHETIC_MARKER</text></svg>\n' > "$tmp/secret.svg"
printf '# Fig\n\nL-01.\n\n<svg xmlns="http://www.w3.org/2000/svg" width="300" height="40"><image href="%s" width="300" height="40"/></svg>\n' "$tmp/secret.svg" > "$tmp/res/svg.md"
printf '# Fig\n\nL-01.\n\n<img src="../secret.svg">\n' > "$tmp/res/img.md"
printf '# Fig\n\nL-01.\n\n![fig](../secret.svg)\n' > "$tmp/res/mdimg.md"
for f in svg img mdimg; do
  set +e; out="$("$tool" --project Demo --stage 1 --version abc1234 --out "$tmp/res/$f.pdf" "$tmp/res/$f.md" 2>&1)"; c=$?; set -e
  [ $c -eq 1 ] && grep -q "asks for a resource, and none is loaded: file://.*secret.svg" <<<"$out" && [ ! -e "$tmp/res/$f.pdf" ] \
    || { echo "✗ a source with an $f resource: exit $c: $out"; exit 1; }
done
echo "✓ the renderer loads no resource a source points at (SVG image, HTML img, Markdown image); the build stops"
# An image written into the source as a base64 data: PNG or JPEG is part of the text: it is
# embedded, from Markdown and from HTML alike, and a link to a file keeps only its text.
# Anything else is refused and no PDF is left: an SVG or other data: type, base64 that does not
# decode, bytes that are not an image, a truncated image, a type that does not match the bytes,
# and more than 5 MiB. The images are 8x8 fictional pixels, built into the text.
png="iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFElEQVR4nGOUkzvBgA0wYRUdtBIAz3YBFFtyrsEAAAAASUVORK5CYII="
jpg="/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDABALDA4MChAODQ4SERATGCgaGBYWGDEjJR0oOjM9PDkzODdASFxOQERXRTc4UG1RV19iZ2hnPk1xeXBkeFxlZ2P/2wBDARESEhgVGC8aGi9jQjhCY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2P/wAARCAAIAAgDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDHooorhPqD/9k="
images() { pdfimages -list "$1" | tail -n +3 | wc -l | tr -d ' '; }
printf '# Fig\n\nL-01. See [the roadmap](roadmap.md).\n\n![slo](data:image/png;base64,%s)\n' "$png" > "$tmp/res/md-png.md"
printf '# Fig\n\nL-01.\n\n<img alt="d" src="data:image/jpeg;base64,%s">\n' "$jpg" > "$tmp/res/html-jpg.md"
for f in md-png html-jpg; do
  set +e; out="$("$tool" --project Demo --stage 1 --version abc1234 --out "$tmp/res/$f.pdf" "$tmp/res/$f.md" 2>&1)"; c=$?; set -e
  [ $c -eq 0 ] && [ "$(images "$tmp/res/$f.pdf")" -eq 1 ] || { echo "✗ $f: exit $c: $out"; exit 1; }
done
pdftotext "$tmp/res/md-png.pdf" - | grep -q "See the roadmap." || { echo "✗ a relative link should keep its text only"; exit 1; }
bad() { printf '# Fig\n\nL-01.\n\n![x](data:%s)\n' "$2" > "$tmp/res/bad-$1.md"; }
bad svg "image/svg+xml;base64,$(printf '<svg xmlns="http://www.w3.org/2000/svg" width="9" height="9"/>' | base64 | tr -d '\n')"
bad gif "image/gif;base64,R0lGODlhAQABAAAAACw="
bad plain "image/png,not-base64"
bad b64 "image/png;base64,@@@@"
bad notimage "image/png;base64,$(printf 'not an image' | base64)"
bad truncated "image/png;base64,$(python3 -c 'import base64,sys; b=base64.b64decode(sys.argv[1]); print(base64.b64encode(b[:40]).decode())' "$png")"
bad mismatch "image/jpeg;base64,$png"
bad big "image/png;base64,$(python3 -c 'import base64,sys; b=base64.b64decode(sys.argv[1]); print(base64.b64encode(b + bytes(5*1024*1024)).decode())' "$png")"
for f in svg gif plain b64 notimage truncated mismatch big; do
  set +e; out="$("$tool" --project Demo --stage 1 --version abc1234 --out "$tmp/res/bad-$f.pdf" "$tmp/res/bad-$f.md" 2>&1)"; c=$?; set -e
  [ $c -eq 1 ] && grep -Eq "asks for a resource, and none is loaded|an image did not load" <<<"$out" && [ ! -e "$tmp/res/bad-$f.pdf" ] \
    || { echo "✗ data: $f should be refused: exit $c: $out"; exit 1; }
done
echo "✓ data: PNG and JPEG are embedded (Markdown and HTML); SVG, GIF, plain, bad base64, not an image, truncated, mismatched and over 5 MiB are refused"
# The size guards each decide: an image of exactly 5 MiB renders, one of 49 megapixels that
# compresses small is refused before it is loaded.
bound="$(python3 -c 'import base64,sys; b=base64.b64decode(sys.argv[1]); print(base64.b64encode(b + bytes(5*1024*1024 - len(b))).decode())' "$png")"
printf '# Fig\n\nL-01.\n\n![x](data:image/png;base64,%s)\n' "$bound" > "$tmp/res/at-limit.md"
set +e; out="$("$tool" --project Demo --stage 1 --version abc1234 --out "$tmp/res/at-limit.pdf" "$tmp/res/at-limit.md" 2>&1)"; c=$?; set -e
[ $c -eq 0 ] && [ "$(images "$tmp/res/at-limit.pdf")" -eq 1 ] || { echo "✗ an image of exactly 5 MiB should render: exit $c: $out"; exit 1; }
python3 - "$tmp/res/pixels.md" <<'PY'
import base64, struct, sys, zlib
w = h = 7000  # 49 megapixels of grey zero, a few kilobytes compressed
def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
raw = zlib.compress(b"\0" * ((w + 1) * h), 9)
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 0, 0, 0, 0)) + chunk(b"IDAT", raw) + chunk(b"IEND", b"")
open(sys.argv[1], "w").write("# Fig\n\nL-01.\n\n![x](data:image/png;base64,%s)\n" % base64.b64encode(png).decode())
PY
set +e; out="$("$tool" --project Demo --stage 1 --version abc1234 --out "$tmp/res/pixels.pdf" "$tmp/res/pixels.md" 2>&1)"; c=$?; set -e
[ $c -eq 1 ] && grep -q "over the 40000000 pixel limit" <<<"$out" && [ ! -e "$tmp/res/pixels.pdf" ] \
  || { echo "✗ 49 megapixels should be refused: exit $c: $out"; exit 1; }
echo "✓ size guards: exactly 5 MiB renders; 49 megapixels is refused before it is loaded"
# A render that fails leaves no PDF and no partial file; an earlier PDF at OUT is not kept when
# the new document asks for a resource.
mkdir -p "$tmp/part"; printf 'old\n' > "$tmp/part/out.pdf"
set +e; out="$("$tool" --project Demo --stage 1 --version abc1234 --out "$tmp/part/out.pdf" "$tmp/res/svg.md" 2>&1)"; c=$?; set -e
[ $c -eq 1 ] && [ ! -e "$tmp/part/out.pdf" ] && [ -z "$(find "$tmp/part" -name '.render-*')" ] \
  || { echo "✗ a refused render left a PDF or a partial file: exit $c: $out"; exit 1; }
py=python3; python3 -c 'import weasyprint' 2>/dev/null || read -r -a py < <(sed -n '1s/^#! *//p' "$(command -v weasyprint)")
printf '<p>\xff\xfe</p>\n' > "$tmp/part/bad.html"; printf 'old\n' > "$tmp/part/new.pdf"
set +e; out="$("${py[@]}" "$here/../render-pdf.py" "$tmp/part/new.pdf" "$tmp/part/bad.html" 2>&1)"; c=$?; set -e
[ $c -eq 1 ] && grep -q "the render failed, no PDF is left: UnicodeDecodeError" <<<"$out" && [ ! -e "$tmp/part/new.pdf" ] \
  && [ -z "$(find "$tmp/part" -name '.render-*')" ] \
  || { echo "✗ a render that raises left a PDF or a partial file: exit $c: $out"; exit 1; }
echo "✓ a failed render, refused or raising, leaves no PDF (an earlier one removed) and no partial file"
# An image that passes the decoder but that WeasyPrint then fails to load still fails the
# build: the decoder is replaced here by one that passes anything.
printf '<p>x</p><img src="data:image/png;base64,AAAA">\n' > "$tmp/part/loadfail.html"
set +e; out="$("${py[@]}" - "$here/../render-pdf.py" "$tmp/part/loadfail.pdf" "$tmp/part/loadfail.html" <<'PY' 2>&1
import importlib.util, sys
spec = importlib.util.spec_from_file_location("render", sys.argv[1]); m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
m.data_image = lambda url: (({"string": b"not an image", "mime_type": "image/png"}, None) if url.startswith("data:") else (None, None))
sys.exit(m.main(sys.argv[2:]))
PY
)"; c=$?; set -e
[ $c -eq 1 ] && grep -q "an image did not load" <<<"$out" && [ ! -e "$tmp/part/loadfail.pdf" ] \
  || { echo "✗ an image WeasyPrint fails to load should fail the build: exit $c: $out"; exit 1; }
echo "✓ an image WeasyPrint fails to load fails the build, no PDF left"
mode() { python3 -c 'import os, sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$1"; }
: > "$tmp/part/fresh"
[ "$(mode "$tmp/noid/n.pdf")" = "$(mode "$tmp/part/fresh")" ] \
  || { echo "✗ the PDF's mode $(mode "$tmp/noid/n.pdf") is not a new file's $(mode "$tmp/part/fresh")"; exit 1; }
echo "✓ the PDF gets a new file's mode under the umask"
# KIT_WEASYPRINT_PYTHON names the interpreter; a path with spaces holds
mkdir -p "$tmp/py dir"; printf '#!/bin/sh\nexec %s "$@"\n' "${py[*]}" > "$tmp/py dir/python"; chmod +x "$tmp/py dir/python"
KIT_WEASYPRINT_PYTHON="$tmp/py dir/python" "$tool" --project Demo --stage 1 --version abc1234 --out "$tmp/part/sp.pdf" "$tmp/noid/n.md" >/dev/null 2>&1 \
  && [ -f "$tmp/part/sp.pdf" ] || { echo "✗ KIT_WEASYPRINT_PYTHON with a space in its path"; exit 1; }
set +e; out="$(KIT_WEASYPRINT_PYTHON="$tmp/none" "$tool" --project Demo --stage 1 --version abc1234 --out "$tmp/part/x.pdf" "$tmp/noid/n.md" 2>&1)"; c=$?; set -e
[ $c -eq 2 ] && grep -q "does not import weasyprint" <<<"$out" || { echo "✗ a KIT_WEASYPRINT_PYTHON that does not import weasyprint: exit $c: $out"; exit 1; }
echo "✓ KIT_WEASYPRINT_PYTHON names the interpreter, a path with spaces included; a wrong one stops the build"
