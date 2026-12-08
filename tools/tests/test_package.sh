#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/package.sh. Every refusal leaves the output folder absent: an uncommitted or
# untracked change; a manifest, state file or decision register that is not a regular committed
# file; a working file or raw export on any manifest line, even committed; a path outside the
# folder, a symbolic link, a pattern; a report or evidence source that embeds a resource; a
# deliver line with two paths, twice, or under a name the package makes; a final package without
# the summary; an acceptance state before ready_for_delivery, one that fails G18, a combined
# engagement whose SRE file is not done, and an acceptance check that fails or says nothing. With
# the PDF tools: a ready engagement packages the two PDFs, the deliver files and SHA256SUMS;
# --draft always marks the version, and a draft of an accepted engagement keeps its summary; a
# stale summary (G21) or a missing evidence bundle stops it; a current free-text answer is refused
# (G17), in a combined SRE file and at the end of a supersession chain too, a frozen one holds back
# accepted, a settled one builds; a free-text acceptance actor is refused
# (G18; it built with W09 until 0.22.0), a structured one builds, accepted set by a delegate is refused; an existing package is kept unless
# --replace, and kept when the replacement cannot be published or put in place. A final package whose
# state records a supersession or a lead correction is refused without the decision register, and
# refused when a correction's ref does not resolve or the files of a combined engagement disagree.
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
# The state: six stages confirmed, the owner answered, acceptance as given (recorded by the lead when
# ready_for_delivery, else by the sponsor, as {name, role}; BY gives another actor as JSON, OBO beside it).
state() { python3 -I - "${2:-$E/engagement-state.yml}" "$1" "${3:-}" <<'PY'
import json, os, sys, yaml
st = [{"number": n, "status": "confirmed", "confirmed_by": "lead", "confirmed_on": f"2026-02-0{n}",
       "decision_ref": f"D-2{n}", "reviews": []} for n in range(1, 7)]
d = {"scope": {"decision_ref": "D-01", "access_granted_on": "2026-01-05"}, "stages": st,
     "questions": [{"id": "Q-01", "question": "x", "to": "owner", "blocks": [3], "answer_ref": "D-06",
                    "answered_by": {"name": "product owner", "role": "owner"}}]}
if sys.argv[3]:  # sre, combined, with stage 6 in draft
    d["assessment"] = "sre"; d["scope"]["combined"] = True; st[5]["status"] = "draft"
if sys.argv[2] != "none":
    by = ({"name": "engagement lead", "role": "lead"} if sys.argv[2] == "ready_for_delivery"
          else {"name": "Sam Lee", "role": "owner"})
    if os.environ.get("BY"):
        by = json.loads(os.environ["BY"])
    d["acceptance"] = {"state": sys.argv[2], "on": "2026-03-01", "by": by, "decision_ref": "D-40"}
    if os.environ.get("OBO"):
        d["acceptance"]["on_behalf_of"] = os.environ["OBO"]
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY
}
summary() { printf '# Observability assessment — summary\n\nProject: Demo · Version: x · Date: 2026-03-01 · Stages accepted: %s ·\nDocument status: %s\nTargets and verdicts: the client'"'"'s\nAcceptance: %s\n\n## 1. Answer\n\nText.\n' "$@" > "$E/summary.md"; }
state ready_for_delivery; summary 1–6 draft "ready for delivery"
MAN0='report    s1.md  1
evidence  s1.md  4 A
deliver   roadmap.md
'
MAN="report    summary.md
$MAN0"
printf '%s' "$MAN" > "$E/manifest.txt"
G init -q; commit one
pk() { run "$tool" --manifest "$E/manifest.txt" --project Demo --out-dir "$T/out" "$@"; }
# refused: exit 1, the message, and nothing written
refused() { [ $code -eq 1 ] && grep -q -- "$1" <<<"$out" && [ ! -e "$T/out" ]; }
line() { printf '%s%s\n' "$MAN" "$1" > "$E/manifest.txt"; commit "$1"; }
# a command on PATH ahead of the real one: STUBS/NAME runs BODY, then the real command
STUBS="$T/stubs"; mkdir -p "$STUBS"
stub() { printf '#!/bin/sh\n%s\nexec %s "$@"\n' "$2" "$(command -v "$1")" > "$STUBS/$1"; chmod +x "$STUBS/$1"; }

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
refused "the manifest local-manifest.txt is not a regular file committed" && ok "an ignored manifest does not authorize a package" || ko "ignored manifest: exit $code: $out"
mv "$E/local-manifest.txt" "$E/manifest.txt"; commit "manifest back"
G rm -q --cached eng/engagement-state.yml; printf 'engagement-state.yml\n' >> "$E/.gitignore"; commit "state ignored"; pk
refused "no engagement state is committed" && ok "a ready state that is ignored and not committed does not authorize a package" || ko "ignored state: exit $code: $out"
sed -i.bak '/^engagement-state.yml$/d' "$E/.gitignore"; rm -f "$E/.gitignore.bak"; commit "state back"
mv "$E/engagement-state.yml" "$E/state.yml"; ln -s state.yml "$E/engagement-state.yml"; commit "state linked"; pk
refused "engagement-state.yml is not a regular file committed" && ok "a state file that is a symbolic link is refused" || ko "state link: exit $code: $out"
rm "$E/engagement-state.yml"; mv "$E/state.yml" "$E/engagement-state.yml"; commit "state plain"
pk --decisions eng/decisions.md
refused "decisions eng/decisions.md is not a regular file committed" && ok "a decision register that is not committed is refused" || ko "decisions: exit $code: $out"
state validated; commit "validated"; pk
refused "acceptance.state is validated" && ok "before ready_for_delivery is refused" || ko "validated: exit $code: $out"
state ready_for_delivery; printf '%s' "$MAN0" > "$E/manifest.txt"; commit "no summary"; pk
refused "'report summary.md' is the first report line" && ok "a final package without the summary is refused" || ko "no summary: exit $code: $out"
printf '%sreport    summary.md\n' "$MAN0" > "$E/manifest.txt"; commit "summary last"; pk
refused "'report summary.md' is the first report line" && ok "a final package whose report does not open with the summary is refused" || ko "summary last: exit $code: $out"
printf '%s' "$MAN" > "$E/manifest.txt"; commit "summary back"

# the acceptance check fails closed: it must complete and say the state
stub python3 'case "$2" in acceptance) exit 3 ;; esac'
PATH="$STUBS:$PATH" pk
refused "could not be checked (exit 3)" && ok "an acceptance check that fails is a refusal" || ko "check exit 3: exit $code: $out"
stub python3 'case "$2" in acceptance) exit 0 ;; esac'
PATH="$STUBS:$PATH" pk
refused "could not be checked (exit 0)" && ok "an acceptance check that says nothing is a refusal" || ko "check silent: exit $code: $out"
rm "$STUBS/python3"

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
# a source that would pull in another file
printf '# Fig\n\n![chart](roadmap.md)\n' > "$E/f1.md"
printf '# Fig\n\n<IMG src="roadmap.md">\n' > "$E/f2.md"
printf '# Fig\n\n<div style="background: url(roadmap.md)">x</div>\n' > "$E/f3.md"
for l in "report f1.md" "evidence f2.md" "report f3.md"; do
  line "$l"; pk
  refused "embeds a resource" || ko "resource '$l': exit $code: $out"
done; ok "a report or evidence source that embeds a resource is refused"
# an image written into the source as a data: URL is text, not a resource; another data: type is
png="iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFElEQVR4nGOUkzvBgA0wYRUdtBIAz3YBFFtyrsEAAAAASUVORK5CYII="
printf '# Fig\n\nL-01.\n\n![slo](data:image/png;base64,%s)\n\n<img alt="d" src="data:image/png;base64,%s">\n' "$png" "$png" > "$E/f4.md"
line "evidence f4.md"; pk
# The scan passes it; the build that follows needs the PDF tools. With all four the package is
# built; without them the one refusal allowed is the build naming the missing tools.
have_pdf=1; for t in pandoc weasyprint pdftotext pdffonts; do command -v "$t" >/dev/null || have_pdf=0; done
if [ $have_pdf -eq 1 ]; then
  [ $code -eq 0 ] && ok "a data: image written into the source is not a resource; the package is built" \
    || ko "data image: exit $code: $out"
else
  [ $code -eq 1 ] && ! grep -q "embeds a resource" <<<"$out" && grep -q "not found on PATH" <<<"$out" \
    && ok "a data: image written into the source passes the scan (the build stops: no PDF tools here)" \
    || ko "data image without PDF tools: exit $code: $out"
fi
rm -rf "$T/out"
bad=0; for x in 'data:text/html,x' 'data:image/svg+xml;base64,PHN2Zy8+' "data:image/png;base64,$png\" style=\"background: url(roadmap.md)" "data:image/png;base64,$png\" alt=\"a\" alt=\"b"; do
  printf '# Fig\n\n<img src="%s">\n' "$x" > "$E/f5.md"
  line "evidence f5.md"; pk
  refused "embeds a resource" || { ko "data '$x': exit $code: $out"; bad=1; }
done; [ $bad -eq 1 ] || ok "another data: type, an SVG, or an img with more than one alt and a src is a resource"
line "report f1.md"; stub grep 'case "$1" in -Eiq) exit 2 ;; esac'
PATH="$STUBS:$PATH" pk; rm "$STUBS/grep"
refused "could not be scanned for embedded resources" && ok "a resource scan that fails is a refusal" || ko "scan fail: exit $code: $out"
rm "$E"/f[123].md
mkdir -p "$E/SHA256SUMS"; printf 'x\n' > "$E/SHA256SUMS/x"
cp "$E/roadmap.md" "$E/observability-assessment-report-x.pdf"
mkdir -p "$E/demo-evidence-1.pdf"; printf 'x\n' > "$E/demo-evidence-1.pdf/y"
for f in SHA256SUMS/x observability-assessment-report-x.pdf demo-evidence-1.pdf/y; do
  line "deliver $f"; pk
  refused "'${f%%/*}' is the name of a file the package makes" || ko "reserved '$f': exit $code: $out"
done; ok "a deliver path under a name the package makes is refused"
rm -r "$E/SHA256SUMS" "$E/observability-assessment-report-x.pdf" "$E/demo-evidence-1.pdf"
printf '%sdeliver roadmap.md\n' "$MAN" > "$E/manifest.txt"; commit "twice"; pk
refused "deliver roadmap.md is listed twice" && ok "a deliver path named twice is refused" || ko "twice: exit $code: $out"
printf '%s' "$MAN" > "$E/manifest.txt"; state none; commit "unset"; pk
refused "acceptance.state is unset" && ok "an unset acceptance is refused" || ko "unset: exit $code: $out"
python3 -I - "$E/engagement-state.yml" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["stages"][5]["status"] = "draft"
d["acceptance"] = {"state": "ready_for_delivery", "on": "2026-03-01", "by": {"name": "engagement lead", "role": "lead"}, "decision_ref": "D-40"}
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY
commit "ready with stage 6 in draft"; pk
refused "the acceptance record does not hold" && grep -q "G18" <<<"$out" \
  && ok "an acceptance record that fails G18 is refused" || ko "G18: exit $code: $out"
mkdir -p "$E/sre"; state ready_for_delivery
python3 -I - "$E/engagement-state.yml" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["scope"]["combined"] = True
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY
state ready_for_delivery "$E/sre/engagement-state.yml" sre; commit "combined, SRE stage 6 in draft"; pk
refused "the sre file has stages 1–5 confirmed" && ok "a combined engagement needs six confirmed stages in the SRE file too" || ko "combined: exit $code: $out"
G rm -rq eng/sre; state ready_for_delivery; commit "observability alone"

# A final package whose authorization rests on a correction record (a supersession mark, or
# scope.lead_corrections) needs the decision register, and passes it to G18 and G21.
corr() {  # $1 super | lead | none, $2 the correction's decision ref, $3 the state file
  python3 -I - "${3:-$E/engagement-state.yml}" "$1" "${2:-D-50}" <<'PY'
import sys, yaml
f, kind, ref = sys.argv[1:4]
d = yaml.safe_load(open(f)); d["scope"]["lead"] = "Ada Smith"
if kind in ("super", "both"):
    d["questions"][0].update(answered_by={"name": "Ada Smith", "role": "lead"}, superseded_by="Q-02", superseded_ref="D-41")
    d["questions"].append({"id": "Q-02", "question": "y", "to": "owner", "blocks": [3], "answer_ref": "D-42",
                           "answered_by": {"name": "Dana Lee", "role": "owner"}})
if kind in ("lead", "both"):
    d["scope"]["lead_corrections"] = [{"name": "Bo Chen", "decision_ref": ref, "date": "2026-01-25"}]
yaml.safe_dump(d, open(f, "w"), sort_keys=False)
PY
}
register() { { printf '| ID | Decision | Decided by |\n|---|---|---|\n'
  for i in 01 06 21 22 23 24 25 26 40 41 42 50 51; do printf '| D-%s | x | sponsor |\n' "$i"; done; } > "$E/decisions.md"; }
BY='{"name": "Sam Lee", "role": "owner"}' state accepted; summary 1–6 "accepted by Sam Lee, sponsor on 2026-03-01 (D-40)" accepted
corr super; commit "superseded, no register"; pk
refused "the state records a superseded question, which rests on a decision in the register" \
  && ok "a supersession that settles a provisional answer, without the register, is refused" || ko "super no register: exit $code: $out"
BY='{"name": "Sam Lee", "role": "owner"}' state accepted; corr lead; commit "lead correction, no register"; pk
refused "the state records a lead correction, which rests on a decision in the register" \
  && ok "a lead correction without the register is refused" || ko "lead no register: exit $code: $out"
register; BY='{"name": "Sam Lee", "role": "owner"}' state accepted; corr lead D-98; commit "lead correction, unresolved"; pk
refused "the acceptance record does not hold" && grep -q "G17 lead_corrections\[0\].decision_ref: D-98 is not in the decision register" <<<"$out" \
  && ok "a lead correction whose ref is not in the register is refused" || ko "lead unresolved: exit $code: $out"
mkdir -p "$E/sre"; BY='{"name": "Sam Lee", "role": "owner"}' state accepted; corr lead D-50
BY='{"name": "Sam Lee", "role": "owner"}' state accepted "$E/sre/engagement-state.yml" sre; corr lead D-51 "$E/sre/engagement-state.yml"
python3 -I - "$E/engagement-state.yml" "$E/sre/engagement-state.yml" <<'PY'
import sys, yaml
for f in sys.argv[1:]:
    d = yaml.safe_load(open(f)); d["scope"]["combined"] = True; d["stages"][5]["status"] = "confirmed"
    yaml.safe_dump(d, open(f, "w"), sort_keys=False)
PY
commit "combined, the corrections differ"; pk
refused "the acceptance record does not hold" && grep -q "disagree on the lead corrections" <<<"$out" \
  && ok "a combined engagement whose files record different corrections is refused" || ko "combined corrections: exit $code: $out"

# Who answered: the acceptance check reads every answer with lint's form rule (G17). A current
# free-text answer is refused, in a combined engagement's SRE file too; a superseded answer
# frozen in free text while its replacement is open is provisional and holds back accepted; once
# the replacement is answered and the register given, it is history (built, below).
ans() {  # $1 the answered_by of Q-01 as JSON; $2 super | open | none; $3 the state file
  python3 -I - "${3:-$E/engagement-state.yml}" "$1" "${2:-none}" <<'PY'
import json, sys, yaml
f, by, kind = sys.argv[1:4]
d = yaml.safe_load(open(f)); d["questions"][0]["answered_by"] = json.loads(by)
if kind in ("super", "open"):
    d["questions"][0].update(superseded_by="Q-02", superseded_ref="D-41")
    q2 = {"id": "Q-02", "question": "y", "to": "owner", "blocks": []}
    if kind == "super":
        q2.update(answer_ref="D-42", answered_by={"name": "Dana Lee", "role": "owner"})
    d["questions"].append(q2)
yaml.safe_dump(d, open(f, "w"), sort_keys=False)
PY
}
G rm -rq eng/sre; register; state accepted; ans '"product owner"'; commit "accepted, a free-text answer"; pk
refused "the acceptance record does not hold" && grep -q "G17 answered_by is free text ('product owner')" <<<"$out" \
  && ok "a current free-text answer is refused by the acceptance check (G17), as lint refuses it" || ko "free-text answer: exit $code: $out"
state accepted; ans '"product owner"' open; commit "accepted, frozen free text, replacement open"; pk
refused "the acceptance record does not hold" && grep -q "Q-01 is still the lead's, or given on an owner's behalf, or free text frozen on a superseded question" <<<"$out" \
  && ! grep -q "G17 answered_by is free text" <<<"$out" \
  && ok "a superseded answer frozen in free text is not refused for its form, and is provisional: accepted waits" || ko "frozen: exit $code: $out"
state accepted; ans '{"name": "product owner", "role": "owner"}' super; python3 -I - "$E/engagement-state.yml" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["questions"][1]["answered_by"] = "sponsor"
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY
commit "accepted, a free-text last answer"; pk
refused "the acceptance record does not hold" && grep -q "G17 answered_by is free text ('sponsor')" <<<"$out" \
  && ok "a free-text answer at the end of a chain is refused" || ko "free-text terminal: exit $code: $out"
mkdir -p "$E/sre"; state accepted; state none "$E/sre/engagement-state.yml" sre; ans '"platform owner"' none "$E/sre/engagement-state.yml"
python3 -I - "$E/engagement-state.yml" "$E/sre/engagement-state.yml" <<'PY'
import sys, yaml
for f in sys.argv[1:]:
    d = yaml.safe_load(open(f)); d["scope"]["combined"] = True; d["stages"][5]["status"] = "confirmed"
    yaml.safe_dump(d, open(f, "w"), sort_keys=False)
PY
commit "combined, a free-text answer in the SRE file"; pk
refused "the acceptance record does not hold" && grep -q "G17 answered_by is free text ('platform owner')" <<<"$out" \
  && ok "a combined engagement with a free-text answer in the SRE file is refused" || ko "combined free text: exit $code: $out"
G rm -rq eng/sre eng/decisions.md; state ready_for_delivery; summary 1–6 draft "ready for delivery"; commit "no corrections"

# The build itself needs the PDF tools (pdf_tools: skip, or fail in CI).
# shellcheck source=tools/tests/pdf-tools.sh
. "$here/pdf-tools.sh"
pt=0; pdf_tools "package build" || pt=$?
[ $pt -eq 0 ] || exit $(( fail || pt == 2 ))
state none; printf '%s' "$MAN0" > "$E/manifest.txt"; commit "draft"; c="$(G rev-parse --short HEAD)"; pk --draft
[ $code -eq 0 ] && [ -f "$T/out/observability-assessment-$c-draft.zip" ] \
  && pdftotext "$T/out/observability-assessment-$c-draft/observability-assessment-report-$c-draft.pdf" - | grep -q "$c-draft" \
  && ok "--draft builds before acceptance and without the summary, the version reads COMMIT-draft" || ko "draft: exit $code: $out"
rm -rf "$T/out"
state ready_for_delivery; printf '%s' "$MAN" > "$E/manifest.txt"; commit "ready"; c="$(G rev-parse --short HEAD)"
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
[ $code -eq 0 ] && [ "$(LC_ALL=C sort <<<"$list")" = "$want" ] && (cd "$P" && shasum -a 256 -c SHA256SUMS >/dev/null) \
  && [ -z "$(find "$T/out" -maxdepth 1 -name '.package*')" ] \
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
[ $code -eq 0 ] && [ -f "$P.zip" ] && [ -z "$(find "$T/out" -maxdepth 1 -name '.package*')" ] \
  && ok "--replace replaces it" || ko "replace: exit $code: $out"
before="$(shasum -a 256 "$P.zip")"; printf 'mark\n' > "$P/mark"
stub mv 'case "$*" in *.package-new.*/*.zip*) exit 1 ;; esac'
PATH="$STUBS:$PATH" pk --replace; rm "$STUBS/mv"
[ $code -eq 1 ] && grep -q "is back in place" <<<"$out" && [ "$(shasum -a 256 "$P.zip")" = "$before" ] && [ -f "$P/mark" ] \
  && [ -z "$(find "$T/out" -maxdepth 1 -name '.package*')" ] \
  && ok "a replacement that cannot be put in place puts the earlier package back" || ko "replace rollback: exit $code: $out"
stub mv 'case "$*" in *.zip*.package-old.*) exit 1 ;; esac'
PATH="$STUBS:$PATH" pk --replace; rm "$STUBS/mv"
[ $code -eq 1 ] && grep -q "could not move the earlier .*zip aside; the earlier package, if any, is back in place" <<<"$out" \
  && [ "$(shasum -a 256 "$P.zip")" = "$before" ] && [ -f "$P/mark" ] && [ -z "$(find "$T/out" -maxdepth 1 -name '.package*')" ] \
  && ok "a replacement whose earlier zip cannot be moved aside puts the earlier folder back" || ko "aside fail: exit $code: $out"
stub mv 'case "$*" in *.package-new.*/*.zip*|*.package-old.*/?*) exit 1 ;; esac'
PATH="$STUBS:$PATH" pk --replace; rm "$STUBS/mv"
B="$(find "$T/out" -maxdepth 1 -name '.package-old.*')"
[ $code -eq 1 ] && grep -q "could not be put back and is kept in $B" <<<"$out" && [ -n "$B" ] \
  && [ "$(cd "$B" && shasum -a 256 "$(basename "$P").zip" | cut -d' ' -f1)" = "${before%% *}" ] && [ -f "$B/$(basename "$P")/mark" ] \
  && ok "when even the restore fails, the earlier package is kept in the named backup" || ko "restore fail: exit $code: $out"
rm -rf "$T/out"
# who set the state (backlog 36): free text is refused (G18 since 0.23.0; it built with W09 until
# 0.22.0); the structured form builds; accepted set by a delegate is refused; by the owner builds
BY='"lead"' state ready_for_delivery; commit "ready, free-text actor"; pk
refused "the acceptance record does not hold" && grep -q "acceptance: G18 by is free text ('lead')" <<<"$out" && ! grep -q " W09 " <<<"$out" \
  && ok "ready_for_delivery with a free-text actor is refused (G18), without --strict" || ko "legacy actor: exit $code: $out"
BY='{"name": "Ada Smith", "role": "lead"}' state ready_for_delivery; commit "ready, structured"; c="$(G rev-parse --short HEAD)"; pk
[ $code -eq 0 ] && [ -f "$T/out/observability-assessment-$c.zip" ] && ! grep -q " W09 " <<<"$out"   && ok "ready_for_delivery with a structured actor is built, without W09" || ko "structured actor: exit $code: $out"
rm -rf "$T/out"
BY='{"name": "Bo Chen", "role": "delegate"}' OBO=sponsor state accepted
summary 1–6 "accepted by Bo Chen, deputy on 2026-03-01 (D-40)" accepted; commit "accepted by a delegate"; pk
refused "the acceptance record does not hold" && grep -q "G18 by is role delegate on behalf of 'sponsor'" <<<"$out"   && ok "accepted set by a delegate is refused" || ko "delegate accepted: exit $code: $out"
BY='{"name": "Sam Lee", "role": "owner"}' state accepted
summary 1–6 "accepted by Sam Lee, sponsor on 2026-03-01 (D-40)" accepted; commit "accepted by the owner"; c="$(G rev-parse --short HEAD)"; pk
[ $code -eq 0 ] && [ -f "$T/out/observability-assessment-$c.zip" ] && ! grep -q " W09 " <<<"$out"   && ok "accepted set by the owner in their own name is built" || ko "owner accepted: exit $code: $out"
rm -rf "$T/out"
register; BY='{"name": "Sam Lee", "role": "owner"}' state accepted; ans '"product owner"' super
commit "accepted, free text kept as settled history"; c="$(G rev-parse --short HEAD)"; pk
[ $code -eq 0 ] && [ -f "$T/out/observability-assessment-$c.zip" ] && ! grep -q "G17" <<<"$out" \
  && ok "a settled superseded answer in free text is history: the package is built" || ko "settled history: exit $code: $out"
rm -rf "$T/out"; G rm -q eng/decisions.md; state accepted; commit "accepted, no register"
# the state and summary committed just above, accepted by the owner: the draft is built from them
c="$(G rev-parse --short HEAD)"; pk --draft
[ $code -eq 0 ] && pdftotext "$T/out/observability-assessment-$c-draft/observability-assessment-report-$c-draft.pdf" - | tr -s ' \n' '  ' | grep -q "accepted by Sam Lee" \
  && ok "a draft of an accepted engagement keeps its summary, acceptance included" || ko "draft accepted: exit $code: $out"
rm -rf "$T/out"
state ready_for_delivery; summary 1–6 draft "ready for delivery"
printf '<svg xmlns="http://www.w3.org/2000/svg" width="300" height="40"><text x="0" y="20">SYNTHETIC_MARKER</text></svg>\n' > "$T/secret.svg"
printf '# Fig\n\nText.\n\n<svg xmlns="http://www.w3.org/2000/svg" width="300" height="40"><image href="%s" width="300" height="40"/></svg>\n' "$T/secret.svg" > "$E/fig.md"
line "report fig.md"; pk
refused "the report build failed" && grep -q "asks for a resource, and none is loaded: file://$T/secret.svg" <<<"$out" \
  && ok "an inline SVG that points at an unlisted file stops the build, and nothing is published" || ko "svg: exit $code: $out"
rm "$E/fig.md"
printf 'report summary.md\nreport s1.md 1\ndeliver roadmap.md\n' > "$E/manifest.txt"; commit "no evidence"; pk
refused "no evidence PDF" && ok "a package without the evidence bundle is refused" || ko "no evidence: exit $code: $out"
summary 1–2 draft "ready for delivery"; printf '%s' "$MAN" > "$E/manifest.txt"; commit "stale summary"; pk
refused "the report build failed" && grep -q "Stages accepted reads '1–2'" <<<"$out" \
  && ok "a summary that disagrees with the state stops the package (G21)" || ko "G21: exit $code: $out"
rm -rf "$T/out"
# Correction records with the register: built. Without any, no register is needed (as before).
state ready_for_delivery; summary 1–6 draft "ready for delivery"; commit "plain again"; c="$(G rev-parse --short HEAD)"; pk
[ $code -eq 0 ] && [ -f "$T/out/observability-assessment-$c.zip" ] && ok "no correction records and no register: built as before" || ko "plain: exit $code: $out"
rm -rf "$T/out"
register; BY='{"name": "Sam Lee", "role": "owner"}' state accepted; summary 1–6 "accepted by Sam Lee, sponsor on 2026-03-01 (D-40)" accepted
corr super; commit "superseded, with the register"; c="$(G rev-parse --short HEAD)"; pk
[ $code -eq 0 ] && [ -f "$T/out/observability-assessment-$c.zip" ] \
  && ok "a supersession that settles a provisional answer, with the register beside the manifest, is built" || ko "super register: exit $code: $out"
rm -rf "$T/out"
BY='{"name": "Sam Lee", "role": "owner"}' state accepted; corr both; commit "both mechanisms, with the register"; c="$(G rev-parse --short HEAD)"; pk
[ $code -eq 0 ] && [ -f "$T/out/observability-assessment-$c.zip" ] \
  && ok "a supersession and a lead correction, both valid with the register, are built" || ko "both register: exit $code: $out"
rm -rf "$T/out"
exit $fail
