# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0
# Sourced by the tests that build a PDF. pdf_tools LABEL: 0 when pandoc, weasyprint, pdftotext
# and pdffonts are all on the PATH; 1 (says "skipped") when one is missing and
# KIT_REQUIRE_PDF_TOOLS is unset, empty or 0; 2 (says ✗) when one is missing and it is anything
# else (CI sets 1). Tested by test_pdf_tools_env.sh.
pdf_tools() {
  local t; for t in pandoc weasyprint pdftotext pdffonts; do
    command -v "$t" >/dev/null && continue
    [ "${KIT_REQUIRE_PDF_TOOLS:-0}" != 0 ] && { echo "✗ $t not found, and KIT_REQUIRE_PDF_TOOLS=$KIT_REQUIRE_PDF_TOOLS"; return 2; }
    echo "- skipped: $1: $t not found (needs pandoc, weasyprint, pdftotext, pdffonts)"; return 1
  done
}
