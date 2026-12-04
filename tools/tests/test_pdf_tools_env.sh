#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# KIT_REQUIRE_PDF_TOOLS: unset, empty or 0 lets the PDF tests skip when a PDF tool is missing;
# any other value (CI sets 1) makes a missing tool a failure. The three PDF tests read it alike.
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 2
fail=0
expr='[ "${KIT_REQUIRE_PDF_TOOLS:-0}" != 0 ]'
for f in tools/tests/test_example.sh tools/tests/test_report_pdf.sh tools/tests/test_package.sh; do
  grep -qF "$expr" "$f" || { echo "✗ $f does not read KIT_REQUIRE_PDF_TOOLS as $expr"; fail=1; }
done
# The check itself, from test_example.sh, with no PDF tool on the PATH
fn="$(sed -n '/^pdf_tools() {/,/^}/p' tools/tests/test_example.sh)"
empty="$(mktemp -d)"; trap 'rm -rf "$empty"' EXIT
for case in "unset:1" ":1" "0:1" "1:2" "yes:2"; do
  v="${case%:*}"; want="${case##*:}"
  if [ "$v" = unset ]; then out="$(env -u KIT_REQUIRE_PDF_TOOLS PATH="$empty" "$BASH" -c "$fn"'; pdf_tools t')"; code=$?
  else out="$(env KIT_REQUIRE_PDF_TOOLS="$v" PATH="$empty" "$BASH" -c "$fn"'; pdf_tools t')"; code=$?; fi
  [ $code -eq "$want" ] || { echo "✗ KIT_REQUIRE_PDF_TOOLS=$v: exit $code, want $want: $out"; fail=1; }
done
[ $fail -eq 0 ] && echo "✓ KIT_REQUIRE_PDF_TOOLS: unset, empty and 0 skip; 1 or any other value requires the tools"
exit $fail
