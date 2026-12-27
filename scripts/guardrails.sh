#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Guardrails: run before every commit, in CI on every push, and before every release.
#   scripts/guardrails.sh             all checks
#   scripts/guardrails.sh --tag vX.Y.Z  also check the tag matches the README version
#
# Denylist: words that must never appear (former clients, employers, people, systems).
# It is NOT stored in this repository — that would publish the very names it protects.
# Source, in order: $GUARDRAIL_DENYLIST (one term per line; CI secret), else .guardrails-denylist
# (local, git-ignored). Missing, the check is skipped — pull requests from forks get no
# secrets — unless GUARDRAIL_REQUIRE_DENYLIST=1 (pushes to main, releases), then it fails.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2
source scripts/files.sh
source scripts/patterns.sh

FAIL=0
fail() { echo "✗ $*"; FAIL=1; }
ok()   { echo "✓ $*"; }

TRACKED=()
while IFS= read -r f; do TRACKED+=("$f"); done < <(git ls-files --cached --others --exclude-standard)
TEXT=()
for f in "${TRACKED[@]}"; do [ -f "$f" ] && [ "$f" != LICENSE ] && [ "$f" != LICENSE-CODE ] && TEXT+=("$f"); done

# 1. Denylist
DENY="${GUARDRAIL_DENYLIST:-}"
[ -z "$DENY" ] && [ -f .guardrails-denylist ] && DENY="$(cat .guardrails-denylist)"
if [ -z "$DENY" ]; then
  if [ "${GUARDRAIL_REQUIRE_DENYLIST:-}" = 1 ]; then fail "denylist missing: set the GUARDRAIL_DENYLIST secret"
  else echo "! denylist not available — check skipped (it runs on main and on release)"; fi
else
  hits=0
  while IFS= read -r term; do
    term="${term%%#*}"; term="$(echo "$term" | sed 's/[[:space:]]*$//')"
    [ -z "$term" ] && continue
    if grep -n -i -w -F -- "$term" "${TEXT[@]}" >/dev/null 2>&1; then
      # print file:line only, never the term itself: CI logs are public
      grep -n -i -w -F -- "$term" "${TEXT[@]}" | cut -d: -f1,2 | sed 's/^/  denylisted term at /'
      hits=1
    fi
  done <<< "$DENY"
  [ $hits -eq 0 ] && ok "no denylisted terms" || fail "denylisted terms found"
fi

# 2. Secrets and personal data patterns
phits=0
for p in "${SENSITIVE_PATTERNS[@]}"; do
  out="$(grep -n -E -- "$p" "${TEXT[@]}" 2>/dev/null | grep -v -E "$SENSITIVE_ALLOW")"
  if [ -n "$out" ]; then echo "$out" | cut -d: -f1,2 | sed 's/^/  sensitive pattern at /'; phits=1; fi
done
[ $phits -eq 0 ] && ok "no secrets, e-mails, IPs or internal hosts" || fail "sensitive patterns found"

if command -v gitleaks >/dev/null; then
  gitleaks git --no-banner --redact --log-level error . && ok "gitleaks: clean" || fail "gitleaks found secrets"
else
  [ -n "${CI:-}" ] && fail "gitleaks not installed" || echo "! gitleaks not installed locally — skipped"
fi

# 3. Only expected file types (no client documents, captures or binaries)
bad=0
for f in "${TRACKED[@]}"; do
  case "$f" in
    example/journey-health.html) expected=73f4c4b25b1bf6f3cb18159e61b28c35ba26f8a21cd9266c3a8b948a54e20638 ;;
    .github/readme/journey.png) expected=18b3b8dc15a32e5a21f55dce8abd66049e82f705639aa3a0be90fa9ee9f9e4a5 ;;
    .github/readme/maturity.png) expected=9e2c42458b2eb124a0ad6bc7a168498e287f516984cb4d591d6c83203f5f25b2 ;;
    .github/readme/report.png) expected=90dd06755245b2a01846627172ce99b26114d787b2c85f858443a38f71f880fe ;;
    .github/readme/roadmap.png) expected=f98f6d62c38884a8a6998c1aa5f3626865cd07bc8cc4409147b149076de48cc7 ;;
    .github/readme/walkthrough.gif) expected=939bb77afdd202cd03ad9c8b8de21976f05c19695df4c811d8e6772f7e733528 ;;
    *.md|*.sh|*.css|*.yml|*.py|*.pl|LICENSE|LICENSE-CODE|.gitignore|.gitattributes|requirements.txt|ruff.toml) continue ;;
    *) echo "  unexpected file: $f"; bad=1; continue ;;
  esac
  # Pin the reviewed synthetic previews and offline demo. Keep scanning HTML as text.
  if [ ! -f "$f" ] || [ -L "$f" ] || [ "$(shasum -a 256 < "$f" | cut -d ' ' -f1)" != "$expected" ]; then
    echo "  unreviewed example or README preview: $f"; bad=1
  fi
done
[ $bad -eq 0 ] && ok "only approved sources and reviewed synthetic assets tracked" || fail "unexpected files (binaries, captures, client documents?)"

# 4. Every Markdown file is in the build, every build file exists
miss=0
for f in "${TRACKED[@]}"; do
  [[ "$f" == *.md && "$f" != CONTRIBUTING.md && "$f" != CHANGELOG.md ]] || continue
  # Skill wrappers are installed into an engagement, not read in the PDF; their README is.
  [[ "$f" == tools/agent/skills/*/SKILL.md || "$f" == sre/agent/skills/*/SKILL.md ]] && continue
  # The replay renderer consumes this workspace template outside the kit PDF.
  [[ "$f" == templates/replay-instructions.md ]] && continue
  # Test fixtures are inputs to the tool tests, not kit pages.
  [[ "$f" == tools/tests/fixtures/* ]] && continue
  # GitHub's own templates are for contributors on GitHub, not kit pages.
  [[ "$f" == .github/* ]] && continue
  # Planning documents for work in progress are not kit pages.
  [[ "$f" == planning/* ]] && continue
  # Read the full list. Early grep exit can send printf SIGPIPE under pipefail.
  printf '%s\n' "${KIT_FILES[@]}" | grep -Fx -- "$f" >/dev/null || { echo "  not in scripts/files.sh: $f"; miss=1; }
done
for f in "${KIT_FILES[@]}"; do [[ "$f" == "PART: "* ]] || [ -f "$f" ] || { echo "  listed but missing: $f"; miss=1; }; done
[ $miss -eq 0 ] && ok "build list matches files" || fail "build list out of sync"

# 5. Relative links resolve
broken=0
for f in "${TRACKED[@]}"; do
  [[ "$f" == *.md ]] || continue
  # Golden prompts keep the links of tools/agent/, where they resolve.
  [[ "$f" == tools/tests/fixtures/prompts/* ]] && continue
  dir="$(dirname "$f")"
  while IFS= read -r link; do
    target="${link%%#*}"
    [ -z "$target" ] && continue
    case "$target" in http*|mailto:*|../../releases) continue ;; esac
    [ -e "$dir/$target" ] || { echo "  broken link in $f: $link"; broken=1; }
  done < <(grep -oE '\]\([^)]+\)' "$f" | sed -E 's/^\]\((.*)\)$/\1/')
done
[ $broken -eq 0 ] && ok "relative links resolve" || fail "broken links"

# 6. No angle-bracket placeholders outside code: Markdown renders <placeholder> as an HTML tag
#    and the text disappears from the PDF and from GitHub. Use [placeholder] or `code`.
ph=0
for f in "${TRACKED[@]}"; do
  [[ "$f" == *.md ]] || continue
  perl -ne 'if (/^\s*```/) { $c = !$c; next } next if $c; s/`[^`]*`//g;
    print "  raw placeholder at $ARGV:$.\n" if /<(?!\/?(?:br|b|i|sup|sub)\b)[^\s<>=][^<>]*(>|$)/;' "$f" | grep . && ph=1
done
[ $ph -eq 0 ] && ok "no raw angle-bracket placeholders" || fail "raw placeholders (use [text] or \`code\`)"

# 7. Consistency: week numbers only in the calendar, id prefixes and status lists as in
#    method/records.md, stage gates as the prompts say (scripts/consistency.py; exceptions with
#    a reason in scripts/consistency-allow.yml).
if out="$(python3 scripts/consistency.py 2>&1)"; then ok "consistent with the calendar, records.md and the stage prompts"
else echo "$out"; fail "inconsistencies (fix them, or add a reasoned line to scripts/consistency-allow.yml)"; fi

# 8. Version and tag
VERSION="$(scripts/version.sh)"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] && ok "README version $VERSION" || fail "README version not semver"
scripts/changelog.sh "$VERSION" >/dev/null 2>&1 && ok "CHANGELOG has a section for $VERSION" || fail "CHANGELOG.md has no section for $VERSION"
if [ "${1:-}" = "--tag" ]; then
  [ "${2:-}" = "v$VERSION" ] && ok "tag ${2} matches README" || fail "tag ${2:-<none>} does not match README version v$VERSION"
fi

exit $FAIL
