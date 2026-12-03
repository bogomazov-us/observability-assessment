#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/package.sh. Every refusal leaves the output folder absent: an uncommitted or
# untracked change; a manifest or acceptance record that is ignored and not committed; a working
# file or raw export on any manifest line, even committed; a path outside the folder, a symbolic
# link, a pattern; a deliver line with two paths, twice, or named SHA256SUMS; an acceptance state
# before ready_for_delivery or one that fails G18. With the PDF tools: a ready engagement packages
# the two PDFs, the deliver files and SHA256SUMS; --draft always marks the version; a stale summary
# (G21), a missing evidence bundle or a deliver file named as a PDF stops it; an existing package
# is kept unless --replace, and kept when the replacement cannot be published.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tool="$here/../package.sh"
T="$(mktemp -d)"; trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
fail=0
ok() { echo "✓ $*"; }
ko() { echo "✗ $*"; fail=1; }
run() { set +e; out="$("$@" 2>&1)"; code=$?; set -e; }
G() { git -C "$R" -c user.email=tester -c user.name=t "$@"; }
commit() { G add -A; G commit -qm "$1"; }

# A repository with the engagement in a subfolder, eng/, and a file outside it.
R="$T/repo"; E="$R/eng"; mkdir -p "$E/progress" "$E/.scratch" "$E/reviews" "$E/exports"
printf 'outside\n' > "$R/outside.md"
printf '# Observability assessment — stage 1: inventory\n\n## 1. Result\n\nL-07 is live (E-101).\n\n## 4. Records\n\n### L-07 — prober\n\n- Evidence: E-101\n\n## Appendix A. Evidence catalog\n\n### E-101 — prober runs\n\n- Checked at: 10:00\n- Result: 1 440 a day\n- Limits: one day\n' > "$E/s1.md"
printf '# Roadmap\n\nW-01 first.\n' > "$E/roadmap.md"
printf 'notes\n' > "$E/progress/stage-1.md"
printf 'round\n' > "$E/reviews/stage-1.md"
printf 'raw\n' > "$E/exports/raw.md"
printf 'raw\n' > "$E/.scratch/export.csv"
printf '.scratch/\nlocal-*\n' > "$E/.gitignore"
# The state: six stages confirmed, the owner answered, acceptance as given.
state() { python3 -I - "$E/engagement-state.yml" "$1" <<'PY'
import sys, yaml
st = [{"number": n, "status": "confirmed", "confirmed_by": "lead", "confirmed_on": f"2026-02-0{n}",
       "decision_ref": f"D-2{n}", "reviews": []} for n in range(1, 7)]
d = {"scope": {"decision_ref": "D-01", "access_granted_on": "2026-01-05"}, "stages": st,
     "questions": [{"id": "Q-01", "question": "x", "to": "owner", "blocks": [3], "answer_ref": "D-06",
                    "answered_by": "product owner"}]}
if sys.argv[2] != "none":
    d["acceptance"] = {"state": sys.argv[2], "on": "2026-03-01", "by": "lead", "decision_ref": "D-40"}
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY
}
state ready_for_delivery
MAN='report    s1.md  1
evidence  s1.md  4 A
deliver   roadmap.md
'
printf '%s' "$MAN" > "$E/manifest.txt"
G init -q; commit one
pk() { run "$tool" --manifest "$E/manifest.txt" --project Demo --out-dir "$T/out" "$@"; }
# refused: exit 1, the message, and nothing written
refused() { [ $code -eq 1 ] && grep -q -- "$1" <<<"$out" && [ ! -e "$T/out" ]; }
line() { printf '%s%s\n' "$MAN" "$1" > "$E/manifest.txt"; commit "$1"; }

run "$tool" --manifest "$E/manifest.txt" --project Demo
[ $code -eq 2 ] && ok "usage without --out-dir" || ko "usage: exit $code: $out"

printf 'edit\n' >> "$E/roadmap.md"; pk
refused "changes not committed" && ok "a tracked change is refused" || ko "dirty: exit $code: $out"
G checkout -q -- eng/roadmap.md
printf 'new\n' > "$E/new.md"; G config status.showUntrackedFiles no; pk
refused "changes not committed" && ok "an untracked file is refused, whatever status.showUntrackedFiles says" || ko "untracked: exit $code: $out"
G config --unset status.showUntrackedFiles; rm "$E/new.md"

# what is not committed does not exist for the package
mv "$E/manifest.txt" "$E/local-manifest.txt"; G rm -q --cached eng/manifest.txt; G commit -qm "manifest ignored"
run "$tool" --manifest "$E/local-manifest.txt" --project Demo --out-dir "$T/out"
refused "the manifest local-manifest.txt is not committed" && ok "an ignored manifest does not authorize a package" || ko "ignored manifest: exit $code: $out"
mv "$E/local-manifest.txt" "$E/manifest.txt"; commit "manifest back"
G rm -q --cached eng/engagement-state.yml; printf 'engagement-state.yml\n' >> "$E/.gitignore"; commit "state ignored"; pk
refused "acceptance.state is none (no engagement state" && ok "a ready state that is ignored and not committed does not authorize a package" || ko "ignored state: exit $code: $out"
sed -i.bak '/^engagement-state.yml$/d' "$E/.gitignore"; rm -f "$E/.gitignore.bak"; commit "state back"
state validated; commit "validated"; pk
refused "acceptance.state is validated in engagement-state.yml" && ok "before ready_for_delivery is refused" || ko "validated: exit $code: $out"

# working files and raw exports, on any line, committed or not
G add -f eng/.scratch/export.csv; G commit -qm "scratch forced in"
for l in "deliver progress/stage-1.md" "report reviews/stage-1.md" "evidence exports/raw.md" \
         "evidence .scratch/export.csv"; do
  line "$l"; pk
  set -- $l; p="${2%%/*}"
  refused "'$p' is a working file or a raw export" || ko "forbidden '$l': exit $code: $out"
done; ok "working files and raw exports are refused on report, evidence and deliver lines, even committed"
line "report ./reviews/stage-1.md"; pk
refused "write the path plainly" && ok "a path is written plainly, as the report build reads it" || ko "dot: exit $code: $out"
line "report ../outside.md"; pk
refused "leaves the manifest's folder" && ok "a tracked file outside the folder is refused" || ko "outside: exit $code: $out"
ln -s ../outside.md "$E/link.md"; line "deliver link.md"; pk
refused "link.md is not a regular file" && ok "a symbolic link is refused" || ko "symlink: exit $code: $out"
rm "$E/link.md"
line "deliver road*.md"; pk
refused "road\*.md is not a regular file" && ok "a path is literal, not a pattern" || ko "pattern: exit $code: $out"
line "deliver roadmap.md extra"; pk
refused "one path per deliver line" && ok "a deliver line takes one path" || ko "extra: exit $code: $out"
printf 'x\n' > "$E/SHA256SUMS"; line "deliver SHA256SUMS"; pk
refused "SHA256SUMS is the package's own" && ok "a deliver file named SHA256SUMS is refused" || ko "sums: exit $code: $out"
rm "$E/SHA256SUMS"
printf '%s' "$MAN" > "$E/manifest.txt"; printf 'deliver roadmap.md\n' >> "$E/manifest.txt"; commit "twice"; pk
refused "deliver roadmap.md is listed twice" && ok "a deliver path named twice is refused" || ko "twice: exit $code: $out"
printf '%s' "$MAN" > "$E/manifest.txt"; state none; commit "unset"; pk
refused "acceptance.state is none" && ok "an unset acceptance is refused" || ko "unset: exit $code: $out"
python3 -I - "$E/engagement-state.yml" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["stages"][5]["status"] = "draft"
d["acceptance"] = {"state": "ready_for_delivery", "on": "2026-03-01", "by": "lead", "decision_ref": "D-40"}
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY
commit "ready with stage 6 in draft"; pk
refused "the acceptance record does not hold (G18)" && ok "an acceptance record that fails G18 is refused" || ko "G18: exit $code: $out"

# The build itself needs the PDF tools.
for t in pandoc weasyprint pdftotext pdffonts; do
  command -v "$t" >/dev/null && continue
  [ -n "${KIT_REQUIRE_PDF_TOOLS:-}" ] && { echo "✗ $t not found, and KIT_REQUIRE_PDF_TOOLS is set"; exit 1; }
  echo "- skipped: package build: $t not found (needs pandoc, weasyprint, pdftotext, pdffonts)"; exit $fail
done
c="$(G rev-parse --short HEAD)"; pk --draft
[ $code -eq 0 ] && [ -f "$T/out/observability-assessment-$c-draft.zip" ] \
  && pdftotext "$T/out/observability-assessment-$c-draft/observability-assessment-report-$c-draft.pdf" - | grep -q "$c-draft" \
  && ok "--draft builds before acceptance, the version reads COMMIT-draft" || ko "draft: exit $code: $out"
rm -rf "$T/out"
state ready_for_delivery; commit "ready"; c="$(G rev-parse --short HEAD)"
pk --draft
[ $code -eq 0 ] && [ -f "$T/out/observability-assessment-$c-draft.zip" ] && [ ! -e "$T/out/observability-assessment-$c.zip" ] \
  && ok "--draft is a draft at ready_for_delivery too" || ko "draft ready: exit $code: $out"
rm -rf "$T/out"
pk
P="$T/out/observability-assessment-$c"
list="$(python3 -I -c 'import sys, zipfile; print("\n".join(zipfile.ZipFile(sys.argv[1]).namelist()))' "$P.zip" 2>/dev/null || true)"
want="observability-assessment-$c/SHA256SUMS
observability-assessment-$c/observability-assessment-evidence-$c.pdf
observability-assessment-$c/observability-assessment-report-$c.pdf
observability-assessment-$c/roadmap.md"
[ $code -eq 0 ] && [ "$(sort <<<"$list")" = "$want" ] && (cd "$P" && shasum -a 256 -c SHA256SUMS >/dev/null) \
  && [ -z "$(find "$T/out" -maxdepth 1 -name '.package.*')" ] \
  && ok "ready_for_delivery packages the PDFs, the deliver files and SHA256SUMS, nothing else" \
  || ko "package: exit $code: $out; zip: $list"
before="$(shasum -a 256 "$P.zip")"
pk
[ $code -eq 1 ] && grep -q "already exists; pass --replace" <<<"$out" && [ "$(shasum -a 256 "$P.zip")" = "$before" ] \
  && ok "an existing package is not overwritten" || ko "exists: exit $code: $out"
chmod a-w "$T/out"; pk --replace; chmod u+w "$T/out"
[ $code -eq 1 ] && [ "$(shasum -a 256 "$P.zip")" = "$before" ] && [ -f "$P/SHA256SUMS" ] \
  && ok "a replacement that cannot be published keeps the earlier package" || ko "replace fail: exit $code: $out"
pk --replace
[ $code -eq 0 ] && [ -f "$P.zip" ] && ok "--replace replaces it" || ko "replace: exit $code: $out"
rm -rf "$T/out"
printf 'report s1.md 1\ndeliver roadmap.md\n' > "$E/manifest.txt"; commit "no evidence"; pk
refused "no evidence PDF" && ok "a package without the evidence bundle is refused" || ko "no evidence: exit $code: $out"
cp "$E/roadmap.md" "$E/observability-assessment-report-x.pdf"
printf '%sdeliver observability-assessment-report-x.pdf\n' "$MAN" > "$E/manifest.txt"; commit "pdf name"; pk
refused "is the name of a built PDF" && ok "a deliver file named as a built PDF is refused" || ko "pdf name: exit $code: $out"
rm "$E/observability-assessment-report-x.pdf"
printf '# Observability assessment — summary\n\nProject: Demo · Version: x · Date: 2026-03-01 · Stages accepted: 1–2 ·\nDocument status: draft\nTargets and verdicts: the client'"'"'s\nAcceptance: ready for delivery\n\n## 1. Answer\n\nText.\n' > "$E/summary.md"
printf 'report summary.md\n%s' "$MAN" > "$E/manifest.txt"; commit "stale summary"; pk
refused "rewrite it, then build" && grep -q "Stages accepted reads '1–2'" <<<"$out" \
  && ok "a summary that disagrees with the state stops the package (G21)" || ko "G21: exit $code: $out"
exit $fail
