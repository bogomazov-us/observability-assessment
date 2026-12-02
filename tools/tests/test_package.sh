#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/package.sh: every refusal comes before any file is written (an uncommitted
# change, an untracked source, a working file or raw export on a deliver line, an acceptance
# state before ready_for_delivery); with the PDF tools, a ready engagement packages the two PDFs,
# the deliver files and SHA256SUMS, and --draft marks the version.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tool="$here/../package.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "✓ $*"; }
ko() { echo "✗ $*"; fail=1; }
run() { set +e; out="$("$@" 2>&1)"; code=$?; set -e; }

# A small engagement: one stage chapter, a summary, a roadmap to deliver, a scratch file, a state.
E="$T/eng"; mkdir -p "$E/progress" "$E/.scratch"
printf '# Observability assessment — stage 1: inventory\n\n## 1. Result\n\nL-07 is live (E-101).\n\n## 4. Records\n\n### L-07 — prober\n\n- Evidence: E-101\n\n## Appendix A. Evidence catalog\n\n### E-101 — prober runs\n\n- Checked at: 10:00\n- Result: 1 440 a day\n- Limits: one day\n' > "$E/s1.md"
printf '# Roadmap\n\nW-01 first.\n' > "$E/roadmap.md"
printf 'notes\n' > "$E/progress/stage-1.md"
printf 'raw\n' > "$E/.scratch/export.csv"
printf '.scratch/\n' > "$E/.gitignore"
state() { cat > "$E/engagement-state.yml" <<YML
scope: {decision_ref: D-01, access_granted_on: 2026-01-05}
stages: []
$1
YML
}
state "acceptance: {state: ready_for_delivery, on: 2026-03-01, by: lead, decision_ref: D-40}"
printf 'report    s1.md  1\nevidence  s1.md  4 A\ndeliver   roadmap.md\n' > "$E/manifest.txt"
git -C "$E" init -q; git -C "$E" -c user.email=tester -c user.name=t add -A
git -C "$E" -c user.email=tester -c user.name=t commit -qm one
commit() { git -C "$E" -c user.email=tester -c user.name=t commit -qam "$1"; }

run "$tool" --manifest "$E/manifest.txt" --project Demo
[ $code -eq 2 ] && ok "usage without --out-dir" || ko "usage: exit $code: $out"

printf 'edit\n' >> "$E/roadmap.md"
run "$tool" --manifest "$E/manifest.txt" --project Demo --out-dir "$T/out"
[ $code -eq 1 ] && grep -q "changes not committed" <<<"$out" && [ ! -e "$T/out" ] \
  && ok "an uncommitted change is refused, nothing written" || ko "dirty: exit $code: $out"
git -C "$E" checkout -q -- roadmap.md

printf 'deliver   progress/stage-1.md\n' >> "$E/manifest.txt"; commit "progress listed"
run "$tool" --manifest "$E/manifest.txt" --project Demo --out-dir "$T/out"
[ $code -eq 1 ] && grep -q "deliver progress/stage-1.md: 'progress' is a working file" <<<"$out" && [ ! -e "$T/out" ] \
  && ok "a progress log on a deliver line is refused" || ko "progress: exit $code: $out"

sed -i.bak '$d' "$E/manifest.txt"; rm -f "$E/manifest.txt.bak"
printf 'deliver   ../outside.md\n' >> "$E/manifest.txt"; commit "outside listed"
run "$tool" --manifest "$E/manifest.txt" --project Demo --out-dir "$T/out"
[ $code -eq 1 ] && grep -q "not tracked by git\|leaves the manifest" <<<"$out" \
  && ok "a path outside the folder is refused" || ko "outside: exit $code: $out"

sed -i.bak '$d' "$E/manifest.txt"; rm -f "$E/manifest.txt.bak"
printf 'deliver   .scratch/export.csv\n' >> "$E/manifest.txt"; commit "scratch listed"
run "$tool" --manifest "$E/manifest.txt" --project Demo --out-dir "$T/out"
[ $code -eq 1 ] && grep -q "deliver .scratch/export.csv" <<<"$out" \
  && ok "the scratch directory is refused, even when listed" || ko "scratch: exit $code: $out"
sed -i.bak '$d' "$E/manifest.txt"; rm -f "$E/manifest.txt.bak"; commit "scratch unlisted"

state "acceptance: {state: validated, on: 2026-03-01, by: owner, decision_ref: D-39}"; commit "validated"
run "$tool" --manifest "$E/manifest.txt" --project Demo --out-dir "$T/out"
[ $code -eq 1 ] && grep -q "acceptance.state is validated" <<<"$out" && [ ! -e "$T/out" ] \
  && ok "before ready_for_delivery is refused" || ko "validated: exit $code: $out"
state ""; commit "no acceptance"
run "$tool" --manifest "$E/manifest.txt" --project Demo --out-dir "$T/out"
[ $code -eq 1 ] && grep -q "acceptance.state is none" <<<"$out" \
  && ok "an unset acceptance is refused" || ko "unset: exit $code: $out"

# The build itself needs the PDF tools.
for t in pandoc weasyprint pdftotext pdffonts; do
  command -v "$t" >/dev/null && continue
  [ -n "${KIT_REQUIRE_PDF_TOOLS:-}" ] && { echo "✗ $t not found, and KIT_REQUIRE_PDF_TOOLS is set"; exit 1; }
  echo "- skipped: package build: $t not found (needs pandoc, weasyprint, pdftotext, pdffonts)"; exit $fail
done
c="$(git -C "$E" rev-parse --short HEAD)"
run "$tool" --manifest "$E/manifest.txt" --project Demo --out-dir "$T/out" --draft
[ $code -eq 0 ] && [ -f "$T/out/observability-assessment-$c-draft.zip" ] \
  && pdftotext "$T/out/observability-assessment-$c-draft/observability-assessment-report-$c-draft.pdf" - | grep -q "$c-draft" \
  && ok "--draft builds, the version reads COMMIT-draft" || ko "draft: exit $code: $out"
state "acceptance: {state: ready_for_delivery, on: 2026-03-01, by: lead, decision_ref: D-40}"; commit "ready"
c="$(git -C "$E" rev-parse --short HEAD)"
run "$tool" --manifest "$E/manifest.txt" --project Demo --out-dir "$T/out"
P="$T/out/observability-assessment-$c"
list="$(python3 -I -c 'import sys, zipfile; print("\n".join(zipfile.ZipFile(sys.argv[1]).namelist()))' "$P.zip" 2>/dev/null || true)"
want="observability-assessment-$c/SHA256SUMS
observability-assessment-$c/observability-assessment-evidence-$c.pdf
observability-assessment-$c/observability-assessment-report-$c.pdf
observability-assessment-$c/roadmap.md"
[ $code -eq 0 ] && [ "$(sort <<<"$list")" = "$want" ] && (cd "$P" && shasum -a 256 -c SHA256SUMS >/dev/null) \
  && ok "ready_for_delivery packages the PDFs, the deliver files and SHA256SUMS, nothing else" \
  || ko "package: exit $code: $out; zip: $list"
exit $fail
