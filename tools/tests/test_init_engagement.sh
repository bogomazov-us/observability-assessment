#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for tools/agent/init-engagement.sh: it writes the instructions with every path filled
# in, the state file the gate reads, the ledger and registers; keeps what exists unless
# --force, never replaces a ledger or register, and refuses bad arguments. Without --assessment
# the result is the one pinned in fixtures/init/default.md; --assessment sre adds WORK/sre/.
# --skills installs the rule skills always, each type's stage skills only for that type.
# Paths written are relative to the repository; registers named by flag are the host's, never
# created or written; the owner-questions copy links into the kit.
# The environment check is hermetic here: a git identity in this process, a fake gh that
# succeeds, and no CA-bundle variables. Failure cases override those.
set -euo pipefail
cd "$(dirname "$0")/../.."
KIT="$(pwd)"
INIT=tools/agent/init-engagement.sh
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
unset SSL_CERT_FILE GIT_SSL_CAINFO
export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --file "$GIT_CONFIG_GLOBAL" user.name "Test Lead"
git config --file "$GIT_CONFIG_GLOBAL" user.email "lead@t"
cat > "$T/gh-ok" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$T/gh-ok"
export OA_GH="$T/gh-ok"
fail=0
ok() { echo "✓ $*"; }
ko() { echo "✗ $*"; fail=1; }

R="$T/eng"; mkdir -p "$R" "$T/code-a" "$T/code-b"; git -C "$R" init -q
out="$("$INIT" --repo "$R" --code "$T/code-a" --code "$T/code-b" --skills skills)"
rel() { python3 -c 'import os,sys; R=os.path.realpath; print(os.path.relpath(R(sys.argv[1]), R(sys.argv[2])))' "$1" "$2"; }
K="$(rel "$KIT" "$R")"  # the kit as the instructions name it: relative to the repository
snapshot() {  # snapshot DIR STDOUT: what init wrote and printed, kit and temporary paths masked
  { echo "## stdout"; printf '%s\n' "$2" | grep -v "^warning: the kit is in the home folder"
    echo "## files"; (cd "$1" && find . -path ./.git -prune -o -print | LC_ALL=C sort)
    for f in AGENTS.md facts.md decisions.md .gitignore; do echo "## $f"; cat "$1/$f"; done
  } | sed "s|$K|[kit]|g; s|$KIT|[kit]|g; s|$T|[tmp]|g"
}
links() {  # links FILE: every relative Markdown link in FILE resolves from FILE's folder
  python3 - "$1" <<'PY'
import os, re, sys
f = sys.argv[1]; d = os.path.dirname(f)
bad = [l for l in re.findall(r"\]\(([^)#]+)(?:#[^)]*)?\)", open(f).read())
       if not re.match(r"[a-z]+:", l) and not os.path.exists(os.path.join(d, l))]
sys.exit(1 if bad else 0)
PY
}
snapshot "$R" "$out" | diff - tools/tests/fixtures/init/default.md >/dev/null \
  && ok "no --assessment: output as pinned" || ko "no --assessment: output differs from fixtures/init/default.md"
schema_line() {  # schema_line FILE [KIT]: line 1 names KIT's state schema by a path relative to FILE
  python3 - "$1" "${2:-$KIT}/schemas/engagement-state.schema.yml" <<'PY'
import os, re, sys
f, want = sys.argv[1:]
m = re.fullmatch(r"# yaml-language-server: \$schema=(\S+)\n", open(f).readline())
sys.exit(0 if m and not os.path.isabs(m[1])
         and os.path.realpath(os.path.join(os.path.dirname(f), m[1])) == os.path.realpath(want) else 1)
PY
}
cmp -s <(tail -n +2 "$R/assessment/engagement-state.yml") <(tail -n +2 templates/engagement-state.yml) \
  && cmp -s "$R/risks.md" templates/risk-register.md && ok "no --assessment: templates copied as they are, but for the schema line" \
  || ko "no --assessment: a template copy differs"
schema_line "$R/assessment/engagement-state.yml" && ok "state file: its schema line is a relative path that reaches the kit's schema file" \
  || ko "state file: the schema line does not resolve to schemas/engagement-state.schema.yml"
grep -q "](" "$R/assessment/owner-questions.md" && links "$R/assessment/owner-questions.md" \
  && ok "owner questions: links resolve from the engagement" || ko "owner questions: a link breaks in the engagement"
diff <(sed 's/](.*)/]()/g' templates/owner-questions.md) <(sed 's/](.*)/]()/g' "$R/assessment/owner-questions.md") >/dev/null \
  && ok "owner questions: only the links differ from the template" || ko "owner questions: text changed"
absolute() {  # absolute DIR: the files init wrote that name the kit or a code checkout by an absolute path
  find "$1" -path "$1/.git" -prune -o -type f -print | while read -r f; do
    sed "s|$(rel "$KIT" "$(dirname "$f")")||g; s|$(rel "$KIT" "$1")||g" "$f" | grep -qF -e "$KIT" -e "$T" && echo "$f"
  done; true
}
[ -z "$(absolute "$R")" ] && ok "no absolute machine-local path in the files written" \
  || ko "an absolute machine-local path written: $(absolute "$R")"

[ -f "$R/AGENTS.md" ] && ok "instructions written" || ko "no AGENTS.md: $out"
grep -q "__[A-Z]*__" "$R/AGENTS.md" && ko "placeholder left in AGENTS.md" || ok "no placeholder left"
grep -qF "\`bash $K/tools/agent/prompt.sh N\`" "$R/AGENTS.md" && [ -f "$R/$K/tools/agent/prompt.sh" ] \
  && ok "kit path written, relative" || ko "kit path missing"
grep -qF "\`../code-a\`" "$R/AGENTS.md" && grep -qF "\`../code-b\`" "$R/AGENTS.md" \
  && ok "every code checkout listed" || ko "code checkout missing"
grep -qF "assessment/engagement-state.yml" "$R/AGENTS.md" && ok "state file path written" || ko "state path missing"
grep -q '\[client\]' "$R/AGENTS.md" && ok "client left for the person" || ko "client row filled or lost"
python3 tools/stagegate.py check "$R/assessment/engagement-state.yml" 2 >/dev/null 2>&1 \
  && ko "gate open for stage 2 on a fresh state" || ok "gate shut for stage 2 on a fresh state"
[ -f "$R/assessment/owner-questions.md" ] && [ -d "$R/assessment/progress" ] \
  && ok "owner questions and progress folder" || ko "working folder incomplete"
grep -q "| ID | Fact | Status | Source | Date |" "$R/facts.md" && ok "facts ledger" || ko "facts ledger"
grep -q "| ID | Decision |" "$R/decisions.md" && ok "decision register" || ko "decision register"
grep -q '`O-01`' "$R/facts.md" && ok "ledger names O- ids" || ko "ledger header without O- ids"
grep -q "ADR file, cited under Evidence" "$R/decisions.md" && ok "register points architecture decisions to an ADR" || ko "register header without the ADR rule"
grep -q "| ID | Risk | Source | Owner | Status | Date | Decision |" "$R/risks.md" && ok "risk register created" || ko "risk register not created"
grep -qF "| \`risks.md\` |" "$R/AGENTS.md" && ok "risk register named in the instructions" || ko "risk register not named"
[ "$(ls -d "$R"/skills/oa-* | wc -l | tr -d ' ')" -eq "$(ls -d tools/agent/skills/oa-* | wc -l | tr -d ' ')" ] \
  && ok "skills installed" || ko "skills not installed"
skills() { ls -d "$1"/skills/$2 2>/dev/null | wc -l | tr -d ' '; }  # skills REPO GLOB: how many installed
[ "$(skills "$R" 'oa-sre-*')" -eq 0 ] && ok "observability alone: no SRE stage skills" || ko "observability alone: SRE stage skills installed"
grep -qx ".scratch/" "$R/.gitignore" && [ -d "$R/.scratch" ] && ok "scratch ignored" || ko "scratch not ignored"
[ -z "$(git -C "$R" log --oneline 2>/dev/null)" ] && ok "nothing committed" || ko "something committed"

echo "| F-1 | kept | assumption | x | 2026-01-01 |" >> "$R/facts.md"
echo "| R-01 | kept | blind spot | x | open | 2026-01-01 | |" >> "$R/risks.md"
echo "local" >> "$R/AGENTS.md"
echo "# confirmed" >> "$R/assessment/engagement-state.yml"
out="$("$INIT" --repo "$R" --code "$T/code-a")"
grep -q "F-1" "$R/facts.md" && grep -q "^local$" "$R/AGENTS.md" && ok "re-run keeps what exists" || ko "re-run replaced a file"
grep -q "R-01" "$R/risks.md" && ok "re-run keeps the risk register" || ko "re-run replaced the risk register"
[ "$(grep -c "^.scratch/$" "$R/.gitignore")" -eq 1 ] && ok "gitignore line added once" || ko "gitignore line repeated"
"$INIT" --repo "$R" --code "$T/code-a" --force >/dev/null
grep -q "^local$" "$R/AGENTS.md" && ko "--force: instructions not replaced" || ok "--force replaces instructions"
grep -q "F-1" "$R/facts.md" && ok "--force never replaces the ledger" || ko "--force replaced the ledger"
grep -q "R-01" "$R/risks.md" && ok "--force never replaces the risk register" || ko "--force replaced the risk register"
grep -q "^# confirmed$" "$R/assessment/engagement-state.yml" && ok "--force never replaces the state file" || ko "--force replaced the state file"

"$INIT" --repo "$R" --code "$T/code-a" --instructions OTHER.md --work work >/dev/null
[ -f "$R/OTHER.md" ] && grep -qF "work/engagement-state.yml" "$R/OTHER.md" \
  && ok "instructions name and working folder chosen" || ko "--instructions or --work ignored"

mkdir -p "$R/04-risks"; echo "existing" > "$R/04-risks/risk-register.md"
"$INIT" --repo "$R" --code "$T/code-a" --instructions THIRD.md --risks 04-risks/risk-register.md >/dev/null
grep -qx "existing" "$R/04-risks/risk-register.md" && grep -qF "04-risks/risk-register.md" "$R/THIRD.md" \
  && ok "--risks points at an existing register" || ko "--risks ignored or the register replaced"

"$INIT" --repo "$R" --code "$T/code-a" --instructions .claude/CLAUDE.md >/dev/null
[ -f "$R/.claude/CLAUDE.md" ] && ok "--instructions takes a subpath" || ko "--instructions subpath not written"

# A host knowledge base: registers named by flag are never created or written.
H="$T/host"; mkdir -p "$H/adr" "$H/kb"; git -C "$H" init -q
printf '# ADR 1\n\nStatus: accepted\n' > "$H/adr/0001-scope.md"; cp "$H/adr/0001-scope.md" "$T/adr.md"
rc=0; out="$("$INIT" --repo "$H" --code "$T/code-a" --decisions adr --facts kb/facts.md --risks kb/risks.md 2>/dev/null)" || rc=$?
[ "$rc" = 1 ] && [ -f "$H/AGENTS.md" ] && ok "host: a missing register exits 1 after writing the rest" \
  || ko "host: a missing register exits $rc"
[ "$(ls "$H/adr")" = "0001-scope.md" ] && cmp -s "$H/adr/0001-scope.md" "$T/adr.md" \
  && ok "host: a folder of ADRs left as it is" || ko "host: the ADR folder written to"
[ ! -e "$H/kb/facts.md" ] && [ ! -e "$H/kb/risks.md" ] && grep -q "missing kb/facts.md (given by --facts): not created" <<<"$out" \
  && grep -q "missing kb/risks.md (given by --risks)" <<<"$out" && ok "host: a missing register reported, not created" \
  || ko "host: a missing register created or not reported"
"$INIT" --repo "$H" --code "$T/code-a" --decisions adr/0001-scope.md --instructions B.md --force >/dev/null
cmp -s "$H/adr/0001-scope.md" "$T/adr.md" && grep -qF "| \`adr/0001-scope.md\` |" "$H/B.md" \
  && ok "host: an ADR file as the decisions file, nothing written to it" || ko "host: the ADR file changed"
"$INIT" --repo "$H" --code "$T/code-a" --scratch "$T/scr" --instructions C.md >/dev/null
grep -qF "| \`../scr\` |" "$H/C.md" && ! grep -qF "$T" "$H/C.md" && ! grep -qxF "../scr/" "$H/.gitignore" \
  && ok "host: a scratch folder outside the repository written relative" || ko "host: scratch path absolute"

S="$T/both"; mkdir -p "$S"; git -C "$S" init -q
"$INIT" --repo "$S" --code "$T/code-a" --assessment sre >/dev/null
[ -f "$S/assessment/sre/engagement-state.yml" ] && grep -qx "assessment: sre" "$S/assessment/sre/engagement-state.yml" \
  && ok "sre: state file names its type" || ko "sre: no state file, or no assessment: sre"
schema_line "$S/assessment/sre/engagement-state.yml" && ok "sre: its schema line is a relative path that reaches the kit's schema file from sre/" \
  || ko "sre: the schema line does not resolve to schemas/engagement-state.schema.yml"
python3 tools/stagegate.py lint "$S/assessment/sre/engagement-state.yml" >/dev/null 2>&1 \
  && ok "sre: state file passes the linter" || ko "sre: state file fails the linter"
for d in progress exports targets; do [ -f "$S/assessment/sre/$d/.gitkeep" ] || ko "sre: no sre/$d/"; done
[ -f "$S/assessment/owner-questions.md" ] && [ -d "$S/assessment/findings" ] \
  && ok "sre: owner questions and findings shared at the working folder" || ko "sre: shared files missing"
[ ! -e "$S/assessment/engagement-state.yml" ] && [ ! -e "$S/assessment/captures" ] && [ ! -e "$S/assessment/progress" ] \
  && ok "sre alone: no observability state or folders" || ko "sre alone: observability files made"
grep -qF "| sre | \`assessment/sre\` | \`assessment/sre/engagement-state.yml\` | \`bash $(rel "$KIT" "$S")/tools/agent/prompt.sh --assessment sre N\` |" "$S/AGENTS.md" \
  && ok "sre: types block row" || ko "sre: types block row missing"
! grep -qE "assessment/engagement-state.yml|assessment/progress/|prompt.sh N\`|\`oa-stage-" "$S/AGENTS.md" \
  && grep -qF "assessment/sre/progress/stage-N.md" "$S/AGENTS.md" && grep -qF "\`oa-sre-stage-N-" "$S/AGENTS.md" \
  && grep -qF "check
   assessment/sre/engagement-state.yml N" "$S/AGENTS.md" \
  && ok "sre alone: the steps name only SRE paths" || ko "sre alone: an observability path in the steps"
grep -q "__[A-Z]*__" "$S/AGENTS.md" && ko "sre: placeholder left" || ok "sre: no placeholder left"
grep -q "^| observability |" "$S/AGENTS.md" && ko "sre alone: observability row" || ok "sre alone: no observability row"
[ "$(grep -c "^## Types in this engagement$" templates/agent-instructions.md)" -eq 1 ] \
  && ! grep -qiE "^\| (observability|sre) \|" templates/agent-instructions.md \
  && ok "template: the block once, no per-type rows" || ko "template: block missing, repeated or per-type"
grep -q "^## Types in this engagement$" "$R/AGENTS.md" && ko "no --assessment: types block shown" || ok "no --assessment: no types block"

"$INIT" --repo "$S" --code "$T/code-a" --assessment sre --skills skills >/dev/null
[ "$(skills "$S" 'oa-rule-*')" -eq "$(ls -d tools/agent/skills/oa-rule-* | wc -l | tr -d ' ')" ] \
  && ok "sre alone: rule skills installed" || ko "sre alone: rule skills missing"
[ "$(skills "$S" 'oa-sre-stage-*')" -eq "$(ls -d sre/agent/skills/oa-sre-stage-* | wc -l | tr -d ' ')" ] \
  && ok "sre alone: SRE stage skills installed" || ko "sre alone: SRE stage skills missing"
[ "$(skills "$S" 'oa-stage-*')" -eq 0 ] && ok "sre alone: no observability stage skills" || ko "sre alone: observability stage skills installed"

echo "| F-2 | kept | assumption | x | 2026-01-01 |" >> "$S/facts.md"
echo "# sre confirmed" >> "$S/assessment/sre/engagement-state.yml"
echo "sre step" >> "$S/assessment/sre/progress/stage-1.md"
echo "| Q-01 | kept |" >> "$S/assessment/owner-questions.md"
out="$("$INIT" --repo "$S" --code "$T/code-a" --assessment sre --assessment observability --skills skills --force)"
grep -q "^# sre confirmed$" "$S/assessment/sre/engagement-state.yml" && grep -qx "sre step" "$S/assessment/sre/progress/stage-1.md" \
  && grep -q "F-2" "$S/facts.md" && grep -q "Q-01" "$S/assessment/owner-questions.md" \
  && ok "both, --force: sre state, progress log, ledger and questions kept" || ko "both, --force: a record replaced"
grep -qx "assessment: sre" "$S/assessment/engagement-state.yml" && ko "both: observability state file names sre" \
  || { [ -f "$S/assessment/engagement-state.yml" ] && [ -d "$S/assessment/captures" ] \
       && ok "both: observability state and folders added" || ko "both: observability files missing"; }
[ "$(grep -A5 "^## Types in this engagement$" "$S/AGENTS.md" | grep -cE "^\| (observability|sre) \|")" -eq 2 ] \
  && grep -q "^# Observability and SRE assessment" "$S/AGENTS.md" && ok "both: two rows, observability first" || ko "both: types block or title wrong"
grep -q "no skills in .*sre/agent/skills" <<<"$out" || [ -d sre/agent/skills ] \
  && ok "both: missing SRE skills skipped with a note" || ko "both: no note for missing SRE skills"
[ -d "$S/skills/oa-stage-1-inventory" ] && ok "both: observability skills installed" || ko "both: observability skills missing"
[ "$(skills "$S" 'oa-*')" -eq $(( $(ls -d tools/agent/skills/oa-* sre/agent/skills/oa-* | wc -l) )) ] \
  && ok "both: rule, observability and SRE stage skills installed" || ko "both: a skill set missing"
# The kit in the home folder, the repository outside it: init warns that the paths name it.
F="$T/fromhome"; mkdir -p "$F"; git -C "$F" init -q
HOME="$(dirname "$KIT")" "$INIT" --repo "$F" --code "$T/code-a" | grep -q "^warning: the kit is in the home folder" \
  && ok "the kit in ~, the repository outside it: a warning" || ko "the kit in ~: no warning"

echo "local" >> "$S/assessment/sre/engagement-state.yml"
"$INIT" --repo "$S" --code "$T/code-a" --assessment sre >/dev/null
grep -qx "local" "$S/assessment/sre/engagement-state.yml" && ok "sre: re-run keeps the state file" || ko "sre: re-run replaced the state file"

refused() { set +e; "$INIT" "$@" >/dev/null 2>&1; local c=$?; set -e; [ $c -ne 0 ]; }
refused --code "$T/code-a" && ok "refused: no --repo" || ko "accepted: no --repo"
refused --repo "$R" && ok "refused: no --code" || ko "accepted: no --code"
refused --repo "$R" --code "$T/none" && ok "refused: missing code dir" || ko "accepted: missing code dir"
refused --repo "$R" --code "$T/code-a" --assessment other && ok "refused: unknown type" || ko "accepted: unknown type"
refused --repo "$R" --code "$T/code-a" --work ../out && ok "refused: path leaves the repo" || ko "accepted: path leaves the repo"
mkdir -p "$T/plain"
refused --repo "$T/plain" --code "$T/code-a" && ok "refused: not a git repository" || ko "accepted: not a git repository"
refused --repo "$KIT/tools" --code "$T/code-a" && ok "refused: repo inside the kit" || ko "accepted: repo inside the kit"

# Environment check. The happy path above is quiet: a miss exits 1 after the files are written.
E="$T/env"; mkdir -p "$E" "$T/code-e"; git -C "$E" init -q
rc=0; err="$(OA_GH="$T/gh-ok" "$INIT" --repo "$E" --code "$T/code-e" 2>&1 >/dev/null)" || rc=$?
[ "$rc" = 0 ] && [ -z "$err" ] && ok "environment check is quiet when it passes" \
  || ko "environment check spoke or failed (exit $rc): $err"
grep -qxF 'Allow: `github.com` `api.github.com` `codeload.github.com` `uploads.github.com` `objects.githubusercontent.com` `raw.githubusercontent.com` `gist.github.com`' "$E/AGENTS.md" \
  && ok "instructions allow the GitHub domains" || ko "Allow line missing from the instructions"

: > "$T/empty-gitconfig"
rc=0; out="$(GIT_CONFIG_GLOBAL="$T/empty-gitconfig" "$INIT" --repo "$E" --code "$T/code-e" 2>&1)" || rc=$?
[ "$rc" = 1 ] && grep -q "git has no user.name" <<<"$out" && grep -q "git has no user.email" <<<"$out" \
  && grep -q "does not set an identity" <<<"$out" && ok "git identity missing: exit 1, init does not set it" \
  || ko "git identity: exit $rc: $out"

cat > "$T/gh-tls" <<'EOF'
#!/bin/sh
echo "tls: failed to verify certificate: x509: certificate signed by unknown authority" >&2
exit 1
EOF
chmod +x "$T/gh-tls"
rc=0; out="$(OA_GH="$T/gh-tls" "$INIT" --repo "$E" --code "$T/code-e" 2>&1)" || rc=$?
[ "$rc" = 1 ] && grep -q "cannot verify TLS on this machine" <<<"$out" \
  && grep -q "SSL_CERT_FILE" <<<"$out" && grep -q "Do not run gh outside the sandbox" <<<"$out" \
  && grep -q "github.com" <<<"$out" && ok "gh TLS failure: CA bundle or the Allow line, not outside the sandbox" \
  || ko "gh TLS: exit $rc: $out"

gh_http() { # gh_http CODE: a stub that prints an HTTP status and exits 1
  local code="$1"
  cat > "$T/gh-http-$code" <<EOF
#!/bin/sh
echo "HTTP ${code}: response from https://api.github.com/zen" >&2
exit 1
EOF
  chmod +x "$T/gh-http-$code"
  OA_GH="$T/gh-http-$code" "$INIT" --repo "$E" --code "$T/code-e" >/dev/null \
    && ok "gh HTTP $code: a status is a handshake; auth and availability are separate" \
    || ko "gh HTTP $code failed the check"
}
for code in 401 403 429 503; do gh_http "$code"; done

cat > "$T/gh-local-auth" <<'EOF'
#!/bin/sh
echo "To get started with GitHub CLI, please run:  gh auth login" >&2
echo "Alternatively, populate the GH_TOKEN environment variable." >&2
exit 1
EOF
chmod +x "$T/gh-local-auth"
rc=0; out="$(OA_GH="$T/gh-local-auth" "$INIT" --repo "$E" --code "$T/code-e" 2>&1)" || rc=$?
[ "$rc" = 1 ] && grep -q "showed no HTTP response" <<<"$out" \
  && grep -q "not a TLS handshake" <<<"$out" \
  && ok "gh local credentials text, no HTTP status: not a handshake" \
  || ko "gh local auth: exit $rc: $out"

rc=0; out="$(OA_GH="$T/no-such-gh" "$INIT" --repo "$E" --code "$T/code-e" 2>&1)" || rc=$?
[ "$rc" = 1 ] && grep -q "gh is not installed" <<<"$out" && ok "gh missing: exit 1" || ko "gh missing: exit $rc: $out"

printf 'NotARealPkg>=1\n' > "$T/reqs.txt"
rc=0; out="$(OA_REQUIREMENTS="$T/reqs.txt" "$INIT" --repo "$E" --code "$T/code-e" 2>&1)" || rc=$?
[ "$rc" = 1 ] && grep -q "NotARealPkg has no import name" <<<"$out" \
  && grep -q "does not guess" <<<"$out" && ok "unmapped package: no guessed import name" \
  || ko "unmapped package: exit $rc: $out"
printf 'Foo[extra]>=1\n' > "$T/reqs-extra.txt"
rc=0; out="$(OA_REQUIREMENTS="$T/reqs-extra.txt" "$INIT" --repo "$E" --code "$T/code-e" 2>&1)" || rc=$?
[ "$rc" = 1 ] && grep -q "uses extras" <<<"$out" && ok "requirements extras are rejected" \
  || ko "extras: exit $rc: $out"
printf 'Foo>=1 ; python_version >= "3.10"\n' > "$T/reqs-marker.txt"
rc=0; out="$(OA_REQUIREMENTS="$T/reqs-marker.txt" "$INIT" --repo "$E" --code "$T/code-e" 2>&1)" || rc=$?
[ "$rc" = 1 ] && grep -q "outside the supported syntax" <<<"$out" && ok "requirements markers are rejected" \
  || ko "markers: exit $rc: $out"
printf 'PyYAML>=6.0.4>=7\n' > "$T/reqs-double.txt"
rc=0; out="$(OA_REQUIREMENTS="$T/reqs-double.txt" "$INIT" --repo "$E" --code "$T/code-e" 2>&1)" || rc=$?
[ "$rc" = 1 ] && grep -q "outside the supported syntax" <<<"$out" && grep -q "PyYAML>=6.0.4>=7" <<<"$out" \
  && ok "a second version comparator is rejected" || ko "double comparator: exit $rc: $out"
printf 'PyYAML>=6.0.4 junk\n' > "$T/reqs-junk.txt"
rc=0; out="$(OA_REQUIREMENTS="$T/reqs-junk.txt" "$INIT" --repo "$E" --code "$T/code-e" 2>&1)" || rc=$?
[ "$rc" = 1 ] && grep -q "outside the supported syntax" <<<"$out" && grep -q "PyYAML>=6.0.4 junk" <<<"$out" \
  && ok "a trailing junk token is rejected" || ko "trailing junk: exit $rc: $out"
rc=0; err="$(OA_REQUIREMENTS="$KIT/requirements.txt" "$INIT" --repo "$E" --code "$T/code-e" 2>&1 >/dev/null)" || rc=$?
[ "$rc" = 0 ] && [ -z "$err" ] && ok "the kit requirements.txt passes" \
  || ko "kit requirements: exit $rc: $err"

rc=0; out="$(SSL_CERT_FILE="$T/missing-ca.pem" "$INIT" --repo "$E" --code "$T/code-e" 2>&1)" || rc=$?
[ "$rc" = 1 ] && grep -q "SSL_CERT_FILE is set but not a readable CA bundle" <<<"$out" \
  && ok "unreadable CA bundle: exit 1" || ko "CA bundle: exit $rc: $out"

printf '# kept, no Allow line\n' > "$E/AGENTS.md"
rc=0; out="$("$INIT" --repo "$E" --code "$T/code-e" 2>&1)" || rc=$?
[ "$rc" = 1 ] && grep -q "missing the Allow line" <<<"$out" && grep -q "does not apply those permissions" <<<"$out" \
  && ok "instructions kept without the Allow line: exit 1" || ko "Allow line: exit $rc: $out"
grep -qx '# kept, no Allow line' "$E/AGENTS.md" && ok "a miss still keeps an instructions file that exists" \
  || ko "the kept instructions file was replaced"

# The schema line from a kit whose path has '&', '|' and a backslash, or a space: a filesystem test
# (the relative path reaches the schema file); the language server's own resolution is not run. A template
# without the line stops init before any state file is written.
kit_copy() {  # kit_copy DIR: the kit's files (tracked and new, not ignored) copied to DIR
  mkdir -p "$1"; (cd "$KIT" && git ls-files -co --exclude-standard -z | xargs -0 tar cf -) | (cd "$1" && tar xf -)
}
K1="$T/kit&|\\x"; kit_copy "$K1"
R1="$T/eng-odd"; mkdir -p "$R1"; git -C "$R1" init -q
"$K1/tools/agent/init-engagement.sh" --repo "$R1" --code "$T/code-a" --assessment observability --assessment sre >/dev/null 2>&1 \
  && schema_line "$R1/assessment/engagement-state.yml" "$K1" && schema_line "$R1/assessment/sre/engagement-state.yml" "$K1" \
  && ok "a kit path with &, | and a backslash: both schema lines hold a relative path that reaches the schema file" \
  || ko "kit path with &|\\: schema line"
K2="$T/kit with space"; kit_copy "$K2"
R2="$T/eng-space"; mkdir -p "$R2"; git -C "$R2" init -q
"$K2/tools/agent/init-engagement.sh" --repo "$R2" --code "$T/code-a" >/dev/null 2>&1 \
  && ! grep -qF '$schema=' "$R2/assessment/engagement-state.yml" \
  && head -1 "$R2/assessment/engagement-state.yml" | grep -q "^# Schema: the kit's schemas/engagement-state.schema.yml" \
  && cmp -s <(tail -n +3 "$R2/assessment/engagement-state.yml") <(tail -n +2 templates/engagement-state.yml) \
  && python3 tools/stagegate.py lint "$R2/assessment/engagement-state.yml" >/dev/null 2>&1 \
  && ok "a kit path with a space: no schema line the editor would misread, the rest as the template" \
  || ko "kit path with a space: $(head -2 "$R2/assessment/engagement-state.yml" 2>&1)"
K3="$T/kit-no-line"; kit_copy "$K3"; tail -n +2 templates/engagement-state.yml > "$K3/templates/engagement-state.yml"
R3="$T/eng-no-line"; mkdir -p "$R3"; git -C "$R3" init -q
rc=0; out="$("$K3/tools/agent/init-engagement.sh" --repo "$R3" --code "$T/code-a" 2>&1)" || rc=$?
[ "$rc" = 1 ] && grep -q "line 1 is not the schema line" <<<"$out" && [ ! -e "$R3/assessment/engagement-state.yml" ] \
  && [ -z "$(find "$R3" -name '.engagement-state.yml.*')" ] && ok "a template without the schema line: exit 1, no state file, nothing partial" \
  || ko "template without the schema line: exit $rc: $out"
rc=0; out="$("$K3/tools/agent/init-engagement.sh" --repo "$R3" --code "$T/code-a" 2>&1)" || rc=$?
[ "$rc" = 1 ] && [ ! -e "$R3/assessment/engagement-state.yml" ] && ok "a second run does not keep an empty state file" \
  || ko "second run: exit $rc"

exit $fail
