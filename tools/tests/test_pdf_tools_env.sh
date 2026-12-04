#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# KIT_REQUIRE_PDF_TOOLS: unset, empty or 0 lets the PDF tests skip when a PDF tool is missing;
# any other value (CI sets 1) makes a missing tool a failure. One helper, tools/tests/pdf-tools.sh,
# decides for every test that builds a PDF; each of them is run here with no PDF tool on the PATH.
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 2
fail=0
empty="$(mktemp -d)"; trap 'rm -rf "$empty"' EXIT
# Every command on the PATH but the four PDF tools
IFS=: read -r -a dirs <<<"$PATH"
for d in "${dirs[@]}"; do
  for p in "$d"/*; do
    c="${p##*/}"
    case "$c" in pandoc|weasyprint|pdftotext|pdffonts) continue ;; esac
    [ -x "$p" ] && [ ! -e "$empty/$c" ] && ln -s "$p" "$empty/$c"
  done
done
# python3 itself, not a version manager's shim that needs its own PATH
rm -f "$empty/python3"; ln -s "$(python3 -c 'import sys; print(sys.executable)')" "$empty/python3"
# The helper itself
for case in "unset:1" ":1" "0:1" "1:2" "yes:2"; do
  v="${case%:*}"; want="${case##*:}"
  if [ "$v" = unset ]; then out="$(env -u KIT_REQUIRE_PDF_TOOLS PATH="$empty" bash -c '. tools/tests/pdf-tools.sh; pdf_tools t')"; code=$?
  else out="$(env KIT_REQUIRE_PDF_TOOLS="$v" PATH="$empty" bash -c '. tools/tests/pdf-tools.sh; pdf_tools t')"; code=$?; fi
  [ $code -eq "$want" ] || { echo "✗ pdf_tools with KIT_REQUIRE_PDF_TOOLS=$v: exit $code, want $want: $out"; fail=1; }
done
# Each test that builds a PDF uses it, and acts on it: with 0 it does not fail for the tools, with 1 it fails
for t in tools/tests/test_example.sh tools/tests/test_report_pdf.sh tools/tests/test_package.sh; do
  grep -q 'pdf-tools.sh' "$t" || { echo "✗ $t does not source tools/tests/pdf-tools.sh"; fail=1; continue; }
  out0="$(env KIT_REQUIRE_PDF_TOOLS=0 PATH="$empty" bash "$t" 2>&1)"; c0=$?
  out1="$(env KIT_REQUIRE_PDF_TOOLS=1 PATH="$empty" bash "$t" 2>&1)"; c1=$?
  [ $c0 -eq 0 ] && grep -q -- "- skipped: .*not found" <<<"$out0" && ! grep -q "KIT_REQUIRE_PDF_TOOLS=0" <<<"$out0" \
    || { echo "✗ $t with KIT_REQUIRE_PDF_TOOLS=0 and no PDF tools: exit $c0, no skip: $(tail -3 <<<"$out0")"; fail=1; }
  [ $c1 -ne 0 ] && grep -q "not found, and KIT_REQUIRE_PDF_TOOLS=1" <<<"$out1" \
    || { echo "✗ $t with KIT_REQUIRE_PDF_TOOLS=1 and no PDF tools: exit $c1: $(tail -3 <<<"$out1")"; fail=1; }
done
[ $fail -eq 0 ] && echo "✓ KIT_REQUIRE_PDF_TOOLS: unset, empty and 0 skip; 1 or any other value requires the tools (helper and its three users)"
exit $fail
