#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/recordcheck.py on the fictional records in fixtures/records/: both assessment
# types pass as written; each rule is tripped by breaking a copy, one change at a time; the
# catalog check that tools/report-pdf.sh runs and the finding check agree on the same catalog;
# the card check (RC10) passes a named owner or an open owner question, and nothing else.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tool="$here/../recordcheck.py"
fx="$here/fixtures/records"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "✓ $*"; }
ko() { echo "✗ $*"; fail=1; }
run() { set +e; out="$("$@" 2>&1)"; code=$?; set -e; }
full() {  # full DIR: the finding check with every record given
  run "$tool" findings "$1"/findings/F-*.md --catalog "$1/catalog.md" --gaps "$1/gaps.md" \
    --owner-questions "$1/owner-questions.md" --decisions "$1/decisions.md"
}
# case NAME RULE FILE PERL-EXPRESSION: break a copy of the observability records, expect RULE
case_() {
  local name="$1" rule="$2" file="$3" expr="$4" d="$T/$1"
  rm -rf "$d"; cp -R "$fx/observability" "$d"
  perl -0pi -e "$expr" "$d/$file"
  full "$d"
  [ $code -eq 1 ] && grep -q " $rule " <<<"$out" && ok "$rule $name" || ko "$rule $name: exit $code: $out"
}

for kind in observability sre; do
  full "$fx/$kind"
  [ $code -eq 0 ] && grep -q "This does not confirm any claim" <<<"$out" && ! grep -q "^note:" <<<"$out" \
    && ok "$kind records pass with every record given, and say a pass confirms no claim" || ko "$kind: exit $code: $out"
done
grep -q "D-21" "$fx/sre/owner-questions.md" && [ "$(grep -c '| D-21 |$' "$fx/sre/owner-questions.md")" -eq 2 ] \
  && ok "one D- id may cover a batch of findings (sre fixture)" || ko "sre fixture: D-21 not shared"

# Expected records after the SRE stage 4 reconciliation example. A duplicate
# restore stays in the notes. The partial overlap contributes only the paging
# risk, with both drafts' evidence. Key expiry needs a separate remedy.
d="$T/reconciled"
cp -R "$fx/sre" "$d"
cat >> "$d/catalog.md" <<'EOF'
| E-111 | Orders backup job | 2027-07-02 | Missed | One job |
| E-112 | Paging export | 2027-07-02 | No matching page | One shift |
| E-113 | Signing key audit | 2027-07-02 | Key expired | One key |
EOF
cat >> "$d/gaps.md" <<'EOF'

## G-15 — missed backup page
Evidence E-111 and E-112.

## G-16 — expired key
Evidence E-113.
EOF
draft() {
  cat > "$d/findings/$1.md" <<EOF
# $1 · $2

| Status | Date | Source | Evidence level |
|---|---|---|---|
| assumption | 2027-07-02 | export | tenant |

**Severity:** P2, because $3 · **Decision:** proposed · **Implementation:** absent · **Verification:** untested.

**What we see.** $2 ($4). Gap $5.

**Confidence and limits.** Low, only one sample was checked.

**Why it matters.** $3

**What follows.** $6 **Model:** sre

**Closing criterion.** $7

**Links.** $8
EOF
}
draft F-015 "Missed orders backup without a recorded page" "Recovery could lose orders." \
  "E-111, E-112" G-15 "Test paging. Owner: operations." "A missed job reaches the responder." F-011
draft F-016 "Expired signing key" "Orders could fail." E-113 G-16 \
  "Rotate the key. Owner: identity lead." "A signed order verifies." G-16
full "$d"
[ "$code" -eq 0 ] && ok "SRE reconciled findings resolve" || ko "SRE reconciliation: $out"
# A lost catalog entry from the second draft must fail.
perl -ni -e 'print unless /E-112/' "$d/catalog.md"
full "$d"
[ "$code" -eq 1 ] && grep -q 'RC05.*E-112' <<<"$out" \
  && ok "SRE second draft needs its evidence" || ko "SRE lost evidence: $out"

run "$tool" findings "$fx"/sre/findings/F-*.md
[ $code -eq 0 ] && grep -q "note: D- references not verifiable" <<<"$out" \
  && grep -q "note: confirmed findings: the decision behind the verdict is not verifiable" <<<"$out" \
  && ok "no registers given: not verifiable, said, not passed silently" || ko "no registers: exit $code: $out"

case_ "file name and title differ"         RC01 findings/F-002.md 's/^# F-002/# F-020/m'
case_ "status not one of the six"          RC02 findings/F-002.md 's/\| assumption \|/| agreed |/'
case_ "status table without a date"        RC02 findings/F-002.md 's/\| 2027-04-28 \|/| last week |/'
case_ "no status table at all"             RC02 findings/F-002.md 's/\| Status \|/| State |/'
case_ "status table after another, broken" RC02 findings/F-002.md 's/^(# F-002[^\n]*\n)/$1\n| Field | Value |\n|---|---|\n| a | b |\n/m; s/\| assumption \|/| agreed |/'
case_ "severity without its reason"        RC03 findings/F-002.md 's/P2, because[^·]*·/P2 ·/'
case_ "no severity line"                   RC03 findings/F-002.md 's/^\*\*Severity:\*\*.*\n//m'
case_ "what we see cites no evidence"      RC04 findings/F-002.md 's/ \(E-303\)//'
case_ "confidence and limits empty"        RC04 findings/F-002.md 's/(\*\*Confidence and limits\.\*\*)[^\n]*/$1 Medium./'
case_ "dangling G- reference"              RC05 findings/F-002.md 's/Gap G-03/Gap G-09/'
case_ "dangling F- reference"              RC05 findings/F-002.md 's/\*\*Links\.\*\* F-001/**Links.** F-007/'
case_ "dangling D- reference"              RC05 findings/F-001.md 's/F-002; D-08/F-002; D-99/'
case_ "E- id cited without a catalog entry" RC05 findings/F-002.md 's/\(E-303\)/(E-309)/'
case_ "verdict batch names a D- id the register lacks" RC05 owner-questions.md 's/\| D-08 \|/| D-98 |/'
case_ "catalog entry without its limits"   RC06 catalog.md 's/\nLimits: one payment provider[^\n]*//'
case_ "confirmed with no D- id in the batch" RC07 owner-questions.md 's/\| D-08 \|/| |/'
case_ "confirmed, not in the batch at all" RC07 owner-questions.md 's/\| F-001 \|/| F-005 |/'
case_ "status disagrees with the batch"    RC08 findings/F-001.md 's/\| confirmed \| 2027-05-03/| disputed | 2027-05-03/'
case_ "gap id defined twice"               RC09 gaps.md 's/\| G-03 \|/| G-01 |/'

# The stage 3 report form: each G- id in the main results table and in its own record. The
# record defines the id; the table row refers to it. Two records of one id still fail RC09.
form='s/\z/\n## 4. Records\n\n### G-01 — A timeout reads as a decline\n\nEvidence: E-301.\n\n### G-03 — The tile counts views\n\nEvidence: E-303.\n/'
d="$T/form"; rm -rf "$d"; cp -R "$fx/observability" "$d"
perl -0pi -e "$form" "$d/gaps.md"
full "$d"
[ $code -eq 0 ] && ok "RC09 a G- id in the results table and in its record is defined once" || ko "gap report form: exit $code: $out"
case_ "gap record written twice in the report form" RC09 gaps.md "$form"'; s/### G-03/### G-01/'
run "$tool" findings "$fx"/observability/findings/F-*.md --gaps "$here/../../example/agent/stage-3-gap.md"
[ $code -eq 0 ] && ok "RC09 the stage 3 example report passes as --gaps" || ko "stage 3 example: exit $code: $out"

# A reason in another language is a reason; a status table after another table is still found
d="$T/lang"; rm -rf "$d"; cp -R "$fx/observability" "$d"
perl -0pi -CSD -e 's/P2, because[^·]*·/P2, потому что плитка считает просмотры ·/; s/^(# F-002[^\n]*\n)/$1\n| Field | Value |\n|---|---|\n| a | b |\n/m' "$d/findings/F-002.md"
full "$d"
[ $code -eq 0 ] && ok "a severity reason in Cyrillic passes RC03; the status table found after another table" || ko "non-Latin reason or later status table: exit $code: $out"
d="$T/digits"; rm -rf "$d"; cp -R "$fx/observability" "$d"
perl -0pi -e 's/P2, because[^·]*·/P2 — 42 ·/' "$d/findings/F-002.md"
full "$d"
[ $code -eq 1 ] && grep -q " RC03 " <<<"$out" && ok "RC03 a reason of punctuation and digits only" || ko "digits-only reason: exit $code: $out"

# One implementation: the catalog check of report-pdf.sh and the finding check see the same entry.
d="$T/shared"; rm -rf "$d"; cp -R "$fx/observability" "$d"
perl -0pi -e 's/ \| Sampled traces only \|/ | |/' "$d/catalog.md"
run "$tool" catalog "$d/catalog.md" "$d/findings/F-001.md"
a=$code; grep -q "E-302 (no limits)" <<<"$out" && ca=1 || ca=0
full "$d"
[ $a -eq 1 ] && [ $ca -eq 1 ] && [ $code -eq 1 ] && grep -q "RC06 evidence entry E-302 lacks limits" <<<"$out" \
  && ok "catalog and finding checks agree on an incomplete entry" || ko "shared catalog check: $a/$ca/$code: $out"
run "$tool" catalog "$fx/observability/catalog.md" "$fx/observability/findings/F-001.md"
[ $code -eq 0 ] && [ -z "$out" ] && ok "catalog check: a sound catalog prints nothing" || ko "catalog clean: exit $code: $out"
run "$tool" catalog "$fx/observability/findings/F-001.md"
[ $code -eq 0 ] && ok "catalog check: sources without a catalog are not checked, as before" || ko "no catalog: exit $code: $out"
run "$tool" catalog "$fx/observability/findings/F-001.md" --external "$fx/observability/catalog.md"
[ $code -eq 0 ] && ok "catalog check: citations resolve in an external catalog" || ko "external: exit $code: $out"

# Cards: an owner is "Name, role", or a role with an open Q- that names the card (RC10).
cards() {  # cards DIR [more options]: the card check with the owner questions of DIR
  local d="$1"; shift
  run "$tool" cards "$d/recommendations.md" --owner-questions "$d/owner-questions.md" "$@"
}
for kind in observability sre; do
  cards "$fx/$kind"
  [ $code -eq 0 ] && ! grep -q "^note:" <<<"$out" && ok "$kind cards pass: owner named, or an open question asks who" \
    || ko "$kind cards: exit $code: $out"
done
# card NAME RULE FILE PERL-EXPRESSION: break a copy, expect RULE from the card check
card() {
  local name="$1" rule="$2" file="$3" expr="$4" d="$T/card-$1"
  rm -rf "$d"; cp -R "$fx/observability" "$d"
  perl -0pi -CSD -Mutf8 -e "$expr" "$d/$file"
  cards "$d"
  if [ "$rule" = pass ]; then
    [ $code -eq 0 ] && ok "cards: $name passes" || ko "cards: $name: exit $code: $out"
  else
    [ $code -eq 1 ] && grep -q " $rule " <<<"$out" && ok "$rule $name" || ko "$rule $name: exit $code: $out"
  fi
}
card "owner a role alone"                 RC10 recommendations.md 's/Bo Chen, payments technical owner/payments technical owner/'
card "owner a team, comma and all"        RC10 recommendations.md 's/Bo Chen, payments technical owner/platform team, DevOps/'
card "owner a name with no role"          RC10 recommendations.md 's/Bo Chen, payments technical owner/Bo Chen/'
card "owner still a placeholder"          RC10 recommendations.md 's/Bo Chen, payments technical owner/[Name, role]/'
card "no owner line"                      RC10 recommendations.md 's/^- \*\*Owner\.\*\* Bo Chen[^\n]*\n//m'
card "role, question answered (D- id)"    RC10 owner-questions.md 's/(\| F-001 \| )\| \| \|$/$1"The checkout manager." | Sponsor, 2027-06-10 | D-09 |/m'
card "role, question answered, no D- yet" RC10 owner-questions.md 's/(\| F-001 \| )\| \| \|$/$1"The checkout manager." | | |/m'
card "role, question not about the card"  RC10 owner-questions.md 's/REC-02/REC-03/g'
card "role, question not in the batch"    RC10 recommendations.md 's/\(Q-05\)/(Q-07)/'
card "role, no question cited"            RC10 recommendations.md 's/ \(Q-05\)//'
card "named in brackets"                  pass recommendations.md 's/Bo Chen, payments technical owner/Bo Chen (payments technical owner)/'
card "named in Cyrillic"                  pass recommendations.md 's/Bo Chen, payments technical owner/Анна Белова, владелец платежей/'
card "named while a question is open"     pass recommendations.md 's/Head of e-commerce \(Q-05\)/Bo Chen, head of e-commerce (Q-05)/'
# Review regressions: each a false pass before.
card "a question id and no role"          RC10 recommendations.md 's/Head of e-commerce \(Q-05\)/Q-05/'
card "a name still a placeholder"         RC10 recommendations.md 's/Bo Chen, payments technical owner/[Name], platform lead/'
card "a role still a placeholder"         RC10 recommendations.md 's/Bo Chen, payments technical owner/Ada Smith, [role]/'
card "a hyphenated role as the name"      RC10 recommendations.md 's/Bo Chen, payments technical owner/Platform-Engineering, checkout/'
card "two owner lines"                    RC10 recommendations.md 's/^(- \*\*Owner\.\*\* Bo Chen[^\n]*\n)/$1- **Owner.** Ada Smith, checkout manager\n/m'
card "the same card twice, tables only"   RC10 recommendations.md 's/(\n\| REC-02 \|)/\n| REC-01 | Linked findings | Effort S\/M\/L | Impact H\/M\/L |\n|---|---|---|---|\n| Again | F-001 | S | L |\n\n- **Description.** A second card under the same id.\n$1/'
card "a heading, its table, then another" RC10 recommendations.md 's/^(\| REC-01 \| Linked)/### REC-01 · Timeouts\n\n$1/m; s/(\n\| REC-02 \|)/\n| REC-01 | Linked findings | Effort S\/M\/L | Impact H\/M\/L |\n|---|---|---|---|\n| Again | F-001 | S | L |\n$1/'
card "a question defined twice"           RC10 owner-questions.md 's/^(\| Q-05 [^\n]*)\| \| \| \|$/| Q-05 | Who owns REC-02? | REC-02 | | F-001 | "Ada Smith." | Sponsor, 2027-06-01 | D-09 |\n$1| | | |/m'
card "a batch without Answer or Decision" RC10 owner-questions.md 's/\| Answer \| Decided by, date \| Decision \|/| Note | Decided by, date | Outcome |/'
card "the card id only in Rests on"       RC10 owner-questions.md 's/owns REC-02, the page/owns the page/; s/\| REC-02 \| \(a\)/| Stage 6 | (a)/; s/\| F-001 \| \| \| \|$/| F-001, REC-02 | | | |/m'
card "an answer of a name, no D- yet"     RC10 owner-questions.md 's/(\| F-001 \| )\| \| \|$/$1Ada Smith | | |/m'
card "an answer that says pending"        pass owner-questions.md 's/(\| F-001 \| )\| \| \|$/$1pending | | |/m'
card "an answer awaiting the sponsor"     pass owner-questions.md 's/(\| F-001 \| )\| \| \|$/$1Awaiting the sponsor | | |/m'
card "an answer still a placeholder"      pass owner-questions.md 's/(\| F-001 \| )\| \| \|$/$1\[the answer] | | |/m'
card "an answer of a dash"                pass owner-questions.md 's/(\| F-001 \| )\| \| \|$/$1\x{2014} | | |/m'
card "an owner wrapped over two lines"    pass recommendations.md 's/Bo Chen, payments technical owner/Bo Chen,\n  payments technical owner/'
card "a role and question wrapped"        pass recommendations.md 's/Head of e-commerce \(Q-05\)/Head of\n  e-commerce (Q-05)/'
card "a wrapped placeholder"              RC10 recommendations.md 's/Bo Chen, payments technical owner/Bo Chen,\n  [role]/'
# Review round 2 regressions.
card "a truncated question row"           RC10 owner-questions.md 's/^\| Q-05 \|[^\n]*$/| Q-05 | Who owns REC-02? |/m'
card "an indented second owner line"      RC10 recommendations.md 's/^(- \*\*Owner\.\*\* Bo Chen[^\n]*\n)/$1  **Owner.** Ada Smith, checkout manager\n/m'
card "a card heading after a wrapped owner" RC10 recommendations.md 's/Bo Chen, payments technical owner\n/Bo Chen,\n  payments technical owner\n   ### REC-03 · Another card\n/'
card "an answer with no recorded decision" RC10 owner-questions.md 's/(\| F-001 \| )\| \| \|$/$1Ada Smith | | |/m'
card "a column named Answer options"      RC10 owner-questions.md 's/\| Answer \| Decided by, date \|/| Answer options | Decided by, date |/'
card "the Decision column twice"          RC10 owner-questions.md 's/(\| Answer \| )Decided by, date \| Decision \|/$1Decision | Decision |/'
card "a question about another matter"    RC10 owner-questions.md 's/Who on the e-commerce side owns REC-02, the page on paid-but-not-placed orders\?/What budget does REC-02 need?/'
card "an owner of Unknown"                RC10 recommendations.md 's/Head of e-commerce \(Q-05\)/Unknown (Q-05)/'
card "an owner of TBD"                    RC10 recommendations.md 's/Head of e-commerce \(Q-05\)/TBD (Q-05)/'
card "an owner line in a tilde fence"     RC10 recommendations.md 's/^(- \*\*Owner\.\*\* Bo Chen[^\n]*\n)/~~~\n$1~~~\n/m'
card "a long fence holding a short one"   RC10 recommendations.md 's/^(- \*\*Owner\.\*\* Bo Chen[^\n]*\n)/````\n```\n$1````\n/m'
card "a question in full-width brackets"  pass recommendations.md 's/Head of e-commerce \(Q-05\)/Head of e-commerce \x{FF08}Q-05\x{FF09}/'
# Review round 3 regressions.
card "a question only in a tilde fence"   RC10 owner-questions.md 's/(## Stage 6 batch\n\n)/$1~~~\n/; s/\z/~~~\n/'
card "a question in a long fence"         RC10 owner-questions.md 's/(## Stage 6 batch\n\n)/$1````\n```\n/; s/\z/```\n````\n/'
card "a row with an extra cell"           RC10 owner-questions.md 's/ · \(b\) another person/ | (b) another person/'
card "an escaped pipe, answered row"      RC10 owner-questions.md 's/ · \(b\) another person/ \\| (b) another person/; s/(\| F-001 \| )\| \| \|$/$1"The checkout manager." | Sponsor, 2027-06-10 | D-09 |/m'
card "an escaped pipe, open row"          pass owner-questions.md 's/ · \(b\) another person/ \\| (b) another person/'
card "a separator row narrower than its header" RC10 owner-questions.md 's/^\|---\|---\|---\|---\|---\|---\|---\|---\|$/|---|---|/m'
card "a withdrawn question"               RC10 owner-questions.md 's/(\| F-001 \| )\| \| \|$/$1withdrawn | Sponsor, 2027-06-10 | D-09 |/m'
cards "$T/card-an escaped pipe, answered row"
grep -q "Q-05 is answered" <<<"$out" && ok "RC10 an escaped pipe keeps Answer and Decision in place" || ko "escaped pipe answered: $out"
cards "$T/card-a withdrawn question" --strict
grep -q "Q-05 was withdrawn (.*): name an owner, or cite a new open question" <<<"$out" \
  && ok "RC10 a withdrawn question: name an owner or cite a new one, said" || ko "withdrawn message: $out"
cards "$T/card-a separator row narrower than its header" --strict
grep -q "RC10 a question batch is a malformed table: 8 columns in its header, 2 in its separator row" <<<"$out" \
  && ok "RC10 a separator row narrower than its header is a malformed table" || ko "separator width: $out"
cards "$T/card-a row with an extra cell" --strict
grep -q "Q-05 is a malformed row" <<<"$out" && ok "RC10 a row whose cells outnumber its header is malformed" || ko "extra cell: $out"
cards "$T/card-an answer with no recorded decision"
grep -q "Q-05 has an answer but no recorded decision (.*); reconcile it with the lead before updating the owner" <<<"$out" \
  && ok "RC10 an answer with no D- id: reconcile with the lead, said" || ko "unrecorded answer message: $out"
cards "$T/card-a truncated question row" --strict
[ $code -eq 1 ] && grep -q "RC10 Q-05 is a malformed row" <<<"$out" && ok "RC10 a truncated row is malformed, never open, under --strict too" \
  || ko "truncated row strict: exit $code: $out"
d="$T/card-q-files"; rm -rf "$d"; cp -R "$fx/observability" "$d"
printf '| Q | Question | Blocks | Answer | Decision |\n|---|---|---|---|---|\n| Q-05 | Who owns REC-02? | REC-02 | | |\n' >"$d/more-questions.md"
cards "$d" --owner-questions "$d/more-questions.md"
[ $code -eq 1 ] && grep -q "RC10 Q-05 defined more than once (first at .*owner-questions.md:" <<<"$out" \
  && ok "RC10 a question defined in two batch files, both places named" || ko "Q- across files: exit $code: $out"
# A stage 6 with no card says so, with its reason
d="$T/card-none"; mkdir -p "$d"
printf '# Recommendations\n\n**No recommendation cards.** No finding was confirmed; V-01 and V-02 come first.\n' >"$d/r.md"
run "$tool" cards "$d/r.md"
[ $code -eq 0 ] && grep -q "0 card(s)" <<<"$out" && ok "cards: no card, said with its reason, passes" || ko "no-card marker: exit $code: $out"
printf '# Recommendations\n\n**No recommendation cards.** [why]\n' >"$d/r.md"
run "$tool" cards "$d/r.md"
[ $code -eq 1 ] && grep -q " RC10 .*without its reason" <<<"$out" && ok "RC10 the no-card line without its reason" || ko "marker no reason: exit $code: $out"
printf '# Recommendations\n\n**No recommendation cards.** Reason: [why]\n' >"$d/r.md"
run "$tool" cards "$d/r.md"
[ $code -eq 1 ] && grep -q " RC10 .*without its reason" <<<"$out" && ok "RC10 the no-card line with a placeholder after a word" || ko "marker partial placeholder: exit $code: $out"
cp "$fx/observability/recommendations.md" "$d/r.md"; printf '\n**No recommendation cards.** None needed.\n' >>"$d/r.md"
run "$tool" cards "$d/r.md" --owner-questions "$fx/observability/owner-questions.md"
[ $code -eq 1 ] && grep -q " RC10 .*but the file has 2 card" <<<"$out" && ok "RC10 the no-card line beside cards" || ko "marker and cards: exit $code: $out"
cards "$T/card-role, question answered (D- id)"
grep -q "Q-05 is answered (.*): write the owner it named" <<<"$out" \
  && ok "RC10 says which question was answered and asks for the owner it named" || ko "RC10 answered: $out"
run "$tool" cards "$fx/observability/recommendations.md"
[ $code -eq 0 ] && grep -q "note: Q- owner questions not verifiable" <<<"$out" && grep -q "0 wait on an open owner question (checked), 1 cite a question not checked" <<<"$out" \
  && ok "cards, no owner questions given: not verifiable, said and counted, not passed silently" || ko "cards no batch: exit $code: $out"
run "$tool" cards "$fx/observability/recommendations.md" --strict
[ $code -eq 1 ] && grep -q " RC10 REC-02 .*--strict" <<<"$out" && ok "RC10 --strict fails a question it cannot check" || ko "strict: exit $code: $out"
run "$tool" cards "$fx/observability/catalog.md"
[ $code -eq 1 ] && grep -q " RC10 no REC- card" <<<"$out" && ok "RC10 a file with no card and no no-card line" || ko "no card: exit $code: $out"

run "$tool" findings "$T/none/F-001.md"
[ $code -eq 2 ] && ok "unreadable finding exits 2" || ko "unreadable: exit $code"

exit $fail
