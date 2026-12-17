#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Sets up an engagement repository for running the agent stages.
#
#   tools/agent/init-engagement.sh --repo DIR --code DIR [--code DIR ...]
#       [--work PATH] [--facts PATH] [--decisions PATH] [--risks PATH] [--scratch DIR]
#       [--instructions NAME] [--skills PATH] [--assessment TYPE ...] [--force]
#
# --repo          the engagement repository (exists; a git repository)
# --code          a client code checkout the agent reads; repeat for several
# --work          working folder for the stages, relative to --repo (default: assessment)
# --facts         facts ledger, relative to --repo (default: facts.md, created if absent)
# --decisions     decision register, or a folder of decision records (ADRs), relative to --repo
#                 (default: decisions.md, created if absent)
# --risks         risk register, relative to --repo (default: risks.md, created if absent).
#                 A register named by its flag is the host's: never created or written to; a
#                 missing one is reported and init exits 1 after writing the rest
# --scratch       scratch directory (default: --repo/.scratch, added to .gitignore)
# --instructions  file the agent tool reads for instructions, relative to --repo; a subpath such
#                 as .claude/CLAUDE.md works (default: AGENTS.md)
# --skills        also install the rule skills and each type's stage skills into this folder,
#                 relative to --repo
# --assessment    observability or sre; repeat for both (default: observability). SRE files go
#                 to WORK/sre/; owner questions and findings stay shared in WORK
# --force         replace the instructions file and the skills
#
# Writes only inside --repo and the scratch directory, commits nothing, and never overwrites the
# state file, a facts ledger, decision or risk register, owner-questions file or progress log: they are
# records, and --force is for refreshing the instructions and skills after a kit upgrade. This
# holds for the files of each type. Paths in the files it writes are relative to --repo, so no
# machine-local path is committed. With the kit in the home folder and the repository outside
# it, the relative path names the home folder: init warns; keep the repository beside the kit.
# Environment, a preflight on the machine running init, after the files are written. A miss is
# reported and init exits 1; the files stay. It does not configure the agent tool and it does
# not run inside the runtime that runs the stages. Checks: requirements.txt lines in the
# supported syntax, with an explicit import map (PyYAML for stagegate.py); git user.name and
# user.email, which init does not set; that gh shows an HTTP response from GitHub. Any HTTP
# status counts. A local credentials message with no status does not. A certificate error does
# not: set SSL_CERT_FILE or GIT_SSL_CAINFO, and allow the GitHub domains in the agent tool.
# The Allow line is the list to copy there. Do not run gh outside the sandbox to get past TLS.
# OA_REQUIREMENTS  path of the requirements file (default: the kit's requirements.txt)
# OA_GH            the gh command (default: gh on PATH)
set -euo pipefail
KIT="$(cd "$(dirname "$0")/../.." && pwd)"
REPO="" WORK="assessment" FACTS="facts.md" DECISIONS="decisions.md" RISKS="risks.md" SCRATCH=""
NAME="AGENTS.md" SKILLS="" FORCE=0 GIVEN="" MISSING=0 ENV_FAIL=0
CODE=() TYPES=()
usage() { sed -n '3,42p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO="${2:-}"; shift 2 ;;
    --code) CODE+=("${2:-}"); shift 2 ;;
    --work) WORK="${2:-}"; shift 2 ;;
    --facts) FACTS="${2:-}"; GIVEN="$GIVEN facts"; shift 2 ;;
    --decisions) DECISIONS="${2:-}"; GIVEN="$GIVEN decisions"; shift 2 ;;
    --risks) RISKS="${2:-}"; GIVEN="$GIVEN risks"; shift 2 ;;
    --scratch) SCRATCH="${2:-}"; shift 2 ;;
    --instructions) NAME="${2:-}"; shift 2 ;;
    --skills) SKILLS="${2:-}"; shift 2 ;;
    --assessment) case "${2:-}" in observability|sre) ;; *) echo "--assessment: observability or sre" >&2; exit 2 ;; esac
                  case " ${TYPES[*]-} " in *" $2 "*) ;; *) TYPES+=("$2") ;; esac; shift 2 ;;
    --force) FORCE=1; shift ;;
    -h|--help) usage ;;
    *) echo "unknown argument: $1" >&2; usage ;;
  esac
done
[ -n "$REPO" ] && [ -d "$REPO" ] || { echo "--repo: an existing engagement repository is required" >&2; exit 2; }
[ ${#CODE[@]} -gt 0 ] || { echo "--code: at least one client code checkout is required" >&2; exit 2; }
for p in "$WORK" "$FACTS" "$DECISIONS" "$RISKS" "$NAME" ${SKILLS:+"$SKILLS"}; do
  case "$p" in /*|*..*) echo "paths under --repo are relative and stay inside it: $p" >&2; exit 2 ;; esac
done
abs() { (cd "$1" && pwd); }
REPO="$(abs "$REPO")"
git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1 || { echo "--repo is not a git repository: $REPO" >&2; exit 2; }
case "$REPO/" in "$KIT"/*) echo "--repo is inside the kit; use a separate engagement repository" >&2; exit 2 ;; esac
for i in "${!CODE[@]}"; do
  [ -d "${CODE[$i]}" ] || { echo "--code: no such directory: ${CODE[$i]}" >&2; exit 2; }
  CODE[$i]="$(abs "${CODE[$i]}")"
done
SCRATCH="${SCRATCH:-$REPO/.scratch}"
# The project can already have a replay. Keep explicit destinations and
# aliases of them away from its control files, even when refreshing skills.
python3 -I - "$REPO" "$SCRATCH" "$WORK" "$FACTS" "$DECISIONS" "$RISKS" "$NAME" "$SKILLS" <<'PYTHON'
from pathlib import Path
import sys
repo, scratch = map(Path, sys.argv[1:3])
protected = (repo / "replay").resolve()
for dest in [scratch, *(repo / p for p in sys.argv[3:] if p)]:
    if dest.resolve().is_relative_to(protected) or dest.is_relative_to(repo / "replay"):
        sys.exit("init: replay/ is reserved for replay")
PYTHON
mkdir -p "$SCRATCH"; SCRATCH="$(abs "$SCRATCH")"
# Without --assessment: observability, and instructions without the "Types" block, as in 0.14.
has() { case " ${TYPES[*]-} " in *" $1 "*) return 0 ;; esac; return 1; }
OBS=1; [ ${#TYPES[@]} -gt 0 ] && ! has observability && OBS=0
STATES="$WORK/engagement-state.yml"
if has sre; then
  if [ "$OBS" = 1 ]; then STATES="$STATES and $WORK/sre/engagement-state.yml"; else STATES="$WORK/sre/engagement-state.yml"; fi
fi

say() { echo "$*"; }
env_fail() { echo "environment: $*" >&2; ENV_FAIL=1; }

# Import names this preflight knows. Anything else is reported, not guessed.
import_module() {
  case "$1" in
    PyYAML|pyyaml) printf '%s\n' yaml ;;
    *) return 1 ;;
  esac
}
check_python() {
  local req="${OA_REQUIREMENTS:-$KIT/requirements.txt}" line spec name mod
  local supported="Supported syntax: a distribution name, optionally one version comparator and a version (PyYAML>=6.0.4), and a comment. A version is digits and dots, with an optional pre, post or dev suffix. No extras, environment markers, URLs, or direct references."
  if [ ! -f "$req" ]; then env_fail "requirements file not found: $req"; return; fi
  while IFS= read -r line || [ -n "$line" ]; do
    spec="${line%%#*}"
    spec="${spec#"${spec%%[![:space:]]*}"}"
    spec="${spec%"${spec##*[![:space:]]}"}"
    [ -n "$spec" ] || continue
    case "$spec" in
      *'['*|*']'*)
        env_fail "requirements line uses extras, which this check does not support: $spec. $supported"; continue ;;
      *';'*|*'@'*|*','*|http:*|https:*|-e\ *|-r\ *)
        env_fail "requirements line is outside the supported syntax: $spec. $supported"; continue ;;
    esac
    # One comparator, then a version: digits and dots, then an optional PEP 440 pre, post and dev suffix.
    if ! printf '%s\n' "$spec" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9._-]*([[:space:]]*([<=>!~]=|[<>])[[:space:]]*[0-9]+(\.[0-9]+)*(\.?(a|b|rc)[0-9]+)?(\.post[0-9]+)?(\.dev[0-9]+)?)?$'; then
      env_fail "requirements line is outside the supported syntax: $spec. $supported"
      continue
    fi
    name="${spec%%[<>=!~[:space:]]*}"
    if ! mod="$(import_module "$name")"; then
      env_fail "Python package $name has no import name in the check's map (known: PyYAML). The check does not guess an import name."
      continue
    fi
    if ! python3 -c 'import importlib,sys; importlib.import_module(sys.argv[1])' "$mod" >/dev/null 2>&1; then
      env_fail "Python package $name is not installed (import $mod). Install with: python3 -m pip install -r requirements.txt"
    fi
  done < "$req"
}
check_git_identity() {
  local key val
  for key in user.name user.email; do
    val="$(git -C "$REPO" config --get "$key" 2>/dev/null || true)"
    case "$val" in
      *[![:space:]]*) ;;
      *) env_fail "git has no $key; set it before the first commit (git config $key). Init does not set an identity." ;;
    esac
  done
}
allow_line() { sed -n '/^Allow: /{p;q;}' "$KIT/templates/agent-instructions.md"; }
check_gh() {
  local gh="${OA_GH:-gh}" line instructions="$REPO/$NAME" bundle="" err rc runner=()
  line="$(allow_line)"
  if [ -z "$line" ]; then
    env_fail "the instructions template has no Allow line of GitHub domains"
  elif [ ! -f "$instructions" ] || ! grep -qxF "$line" "$instructions"; then
    env_fail "the instructions ($NAME) are missing the Allow line, the list of GitHub domains to copy into the agent tool. Keep this line: $line — re-run with --force after reviewing the file, or add it. Init does not apply those permissions. Do not run gh outside the sandbox to get past a TLS check."
  fi
  if ! command -v "$gh" >/dev/null 2>&1; then
    env_fail "gh is not installed ($gh). The init preflight cannot probe it. This is not the runtime that runs the stages."
    return
  fi
  if [ -n "${SSL_CERT_FILE:-}" ]; then
    if [ -r "$SSL_CERT_FILE" ]; then bundle="$SSL_CERT_FILE"
    else env_fail "SSL_CERT_FILE is set but not a readable CA bundle: $SSL_CERT_FILE"; fi
  elif [ -n "${GIT_SSL_CAINFO:-}" ]; then
    if [ -r "$GIT_SSL_CAINFO" ]; then bundle="$GIT_SSL_CAINFO"
    else env_fail "GIT_SSL_CAINFO is set but not a readable CA bundle: $GIT_SSL_CAINFO"; fi
  fi
  # macOS has no timeout(1); an empty runner is expanded with [@]+ (bash 3.2 and set -u)
  command -v timeout >/dev/null 2>&1 && runner=(timeout 20)
  set +e
  if [ -n "$bundle" ]; then
    err="$(SSL_CERT_FILE="$bundle" GIT_SSL_CAINFO="$bundle" GH_PROMPT_DISABLED=1 GH_NO_UPDATE_NOTIFIER=1 \
      ${runner[@]+"${runner[@]}"} "$gh" api zen --hostname github.com 2>&1)"
  else
    err="$(GH_PROMPT_DISABLED=1 GH_NO_UPDATE_NOTIFIER=1 ${runner[@]+"${runner[@]}"} "$gh" api zen --hostname github.com 2>&1)"
  fi
  rc=$?
  set -e
  # Exit 0 is gh's own report of an HTTP success. Any other result counts only when the
  # output shows an HTTP status from the endpoint. A credentials message printed locally,
  # with no status, is not a handshake. Any status (401, 403, 429, 503, ...) means the
  # handshake worked; availability and signing in are separate.
  [ "$rc" -eq 0 ] && return
  if printf '%s\n' "$err" | grep -qiE 'certificate verify|certificate signed|x509|unknown authority|tls:'; then
    env_fail "gh cannot verify TLS on this machine (the init preflight, not the agent runtime). Set SSL_CERT_FILE or GIT_SSL_CAINFO to the sandbox CA bundle, and allow the GitHub domains in the agent tool (the Allow line of $NAME${line:+: $line}). Do not run gh outside the sandbox to get past the TLS check."
  elif printf '%s\n' "$err" | grep -qE 'HTTP/[0-9.]+ [0-9]{3}|HTTP [0-9]{3}'; then
    return
  elif printf '%s\n' "$err" | grep -qiE 'gh auth login|GH_TOKEN|Requires authentication|Bad credentials|to authenticate'; then
    env_fail "gh asked for credentials on this machine and showed no HTTP response. That is not a TLS handshake. The init preflight needs an HTTP status from the endpoint."
  else
    env_fail "gh showed no HTTP response from GitHub on this machine (the init preflight, exit $rc). This does not check the runtime that runs the stages. When TLS is intercepted, set SSL_CERT_FILE or GIT_SSL_CAINFO, and allow the GitHub domains in the agent tool (the Allow line of $NAME${line:+: $line}). Do not run gh outside the sandbox."
  fi
}
check_environment() { check_python; check_git_identity; check_gh; }
register() {  # register FLAG PATH COMMAND...: the kit's file when absent, unless its flag named it
  case " $GIVEN " in
    *" $1 "*) [ -e "$REPO/$2" ] || { say "missing $2 (given by --$1): not created; check the path"; MISSING=1; return; } ;;
  esac
  local path="$2"; shift 2; put "$REPO/$path" keep "$@"
}
PART=""  # the temporary file put() is writing; the traps remove it if init stops first (not on SIGKILL)
trap 'if [ -n "${PART:-}" ]; then rm -f "$PART"; fi' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
put() {  # put TARGET keep|force COMMAND...: a "keep" file is never replaced, a "force" one with --force
  local target="$1" mode="$2"; shift 2
  if [ -e "$target" ]; then
    if [ "$mode" = keep ]; then say "kept ${target#$REPO/} (exists)"; return; fi
    if [ "$FORCE" = 0 ]; then say "kept ${target#$REPO/} (exists; --force replaces it)"; return; fi
  fi
  # The whole file is prepared in a temporary file beside the target (mktemp: a new name, not
  # guessed) and renamed into place, so an incomplete file is never published at the target for
  # "keep" to preserve on the next run. The temporary file is removed on a handled failure and on
  # EXIT, INT and TERM, where the filesystem allows; SIGKILL or a crash can leave it behind, as a
  # hidden sibling, never as the target. One process at a time: two runs of init on the same
  # repository are not coordinated.
  mkdir -p "$(dirname "$target")"
  PART="$(mktemp "$(dirname "$target")/.$(basename "$target").XXXXXX")" || { echo "could not write ${target#$REPO/}" >&2; exit 1; }
  chmod "$(printf '%o' $(( 0666 & ~0$(umask) )))" "$PART"  # mktemp makes 0600; keep the umask's mode
  if ! "$@" > "$PART" || ! mv -f "$PART" "$target"; then
    rm -f "$PART"; PART=""; echo "could not write ${target#$REPO/}" >&2; exit 1
  fi
  PART=""; say "wrote ${target#$REPO/}"
}

instructions() {
  python3 - "$KIT/templates/agent-instructions.md" "$REPO" "$KIT" "$WORK" "$FACTS" "$DECISIONS" "$RISKS" "$SCRATCH" "${TYPES[*]-}" "${CODE[@]}" <<'PY'
import os, re, sys
src, repo, kit, work, facts, decisions, risks, scratch, types, *code = sys.argv[1:]
def place(p, base):  # relative to base, symbolic links resolved: nothing machine-local
    return os.path.relpath(os.path.realpath(p), os.path.realpath(base))
kit, scratch, *code = (place(p, repo) for p in (kit, scratch, *code))
t = open(src).read()
title = {"observability": "Observability", "sre": "SRE"}
row = {"observability": ("__WORK__", "__WORK__/engagement-state.yml", "bash __KIT__/tools/agent/prompt.sh N"),
       "sre": ("__WORK__/sre", "__WORK__/sre/engagement-state.yml",
               "bash __KIT__/tools/agent/prompt.sh --assessment sre N")}
types = [k for k in title if k in types.split()]  # observability first, whatever the order given
if types:
    t = t.replace("__TYPES__", "\n".join(f"| {k} | `{w}` | `{s}` | `{c}` |" for k in types for w, s, c in [row[k]]))
    t = t.replace("# Observability assessment", "# " + " and ".join(title[k] for k in types) + " assessment", 1)
    if types == ["sre"]:  # SRE alone: the steps name the SRE paths, not observability's
        for a, b in (("__WORK__/engagement-state.yml", "__WORK__/sre/engagement-state.yml"),
                     ("__WORK__/progress/", "__WORK__/sre/progress/"),
                     ("prompt.sh N`", "prompt.sh --assessment sre N`"), ("`oa-stage-N-", "`oa-sre-stage-N-")):
            t = t.replace(a, b)
else:  # no --assessment: observability alone, without the block
    t = re.sub(r"## Types in this engagement\n.*?(?=## )", "", t, count=1, flags=re.S)
for k, v in (("__KIT__", kit), ("__WORK__", work), ("__FACTS__", facts),
             ("__DECISIONS__", decisions), ("__RISKS__", risks), ("__SCRATCH__", scratch),
             ("__CODE__", ", ".join(f"`{c}`" for c in code))):
    t = t.replace(k, v)
sys.stdout.write(t)
PY
}
facts() {
  printf '# Facts ledger\n\nWhat is known about the estate, with a status and a source. Ids are `O-01`, `O-02` …, never\nrenumbered. Agent output enters as *assumption* until a person confirms it.\n\n| ID | Fact | Status | Source | Date |\n|---|---|---|---|---|\n'
}
decisions() {
  printf '# Decision register\n\nOwner answers, scope and stage confirmations, each with who decided and when. Ids are `D-01`,\n`D-02` …; documents cite them, never "the owner said". An architecture decision also gets an\nADR file, cited under Evidence.\n\n| ID | Decision | Decided by | Date | Evidence |\n|---|---|---|---|---|\n'
}

questions() {  # the template, its links rewritten to the kit relative to the copy
  python3 - "$KIT/templates" "$REPO/$WORK" <<'PY'
import os, re, sys
src, dest = sys.argv[1:]
def place(p, base):  # relative to base, symbolic links resolved: nothing machine-local
    return os.path.relpath(os.path.realpath(p), os.path.realpath(base))
link = lambda m: "](" + place(os.path.join(src, m[1]), dest) + ")"
sys.stdout.write(re.sub(r"\]\((?![a-z]+:|#)([^)]+)\)", link, open(os.path.join(src, "owner-questions.md")).read()))
PY
}
state() {  # state DIR [sre]: the state template, its line 1 naming the kit's schema from DIR
  python3 - "$KIT" "$1" "${2:-}" <<'PY'
import os, re, sys
kit, dest, kind = sys.argv[1:]
src = os.path.join(kit, "templates", "engagement-state.yml")
lines = open(src, encoding="utf-8").read().splitlines(True)
prefix = "# yaml-language-server: $schema="
if not lines or not lines[0].startswith(prefix):
    sys.exit(f"{src}: line 1 is not the schema line ({prefix}...)")
schema = os.path.join(kit, "schemas", "engagement-state.schema.yml")
rel = os.path.relpath(os.path.realpath(schema), os.path.realpath(dest))  # relative: nothing machine-local
# The YAML language server reads the path up to the first space and does not decode %20 in a
# relative path, so a path with a space cannot be written: the line then only names the schema.
lines[0] = ("# Schema: the kit's schemas/engagement-state.schema.yml; its path from here has a space,\n"
            "# so no yaml-language-server line (tools/stagegate.md, \"Schema\").\n"
            if any(c.isspace() for c in rel) else prefix + rel + "\n")
text = "".join(lines)
if kind == "sre":
    text, n = re.subn(r"(?m)^# assessment: observability .*$", "assessment: sre", text, count=1)
    if n != 1:
        sys.exit(f"{src}: no '# assessment: observability' line to set to sre")
sys.stdout.write(text)
PY
}
folders() {  # folders DIR NAME...: each folder with a .gitkeep, made only when absent
  local dir="$1" d; shift
  for d in "$@"; do
    [ -d "$REPO/$dir/$d" ] || { mkdir -p "$REPO/$dir/$d"; : > "$REPO/$dir/$d/.gitkeep"; say "wrote $dir/$d/"; }
  done
}

put "$REPO/$NAME" force instructions
if [ "$OBS" = 1 ]; then put "$REPO/$WORK/engagement-state.yml" keep state "$REPO/$WORK"; fi
put "$REPO/$WORK/owner-questions.md" keep questions
# The folders of the path table in tools/agent/setup.md, "Artifact paths". Owner questions and
# findings are shared by the types; the other root folders are observability's.
if [ "$OBS" = 1 ]; then folders "$WORK" progress captures exports spec findings
else folders "$WORK" findings; fi
if has sre; then
  put "$REPO/$WORK/sre/engagement-state.yml" keep state "$REPO/$WORK/sre" sre
  folders "$WORK/sre" progress exports targets
fi
register facts "$FACTS" facts
register decisions "$DECISIONS" decisions
register risks "$RISKS" cat "$KIT/templates/risk-register.md"

if [ -n "$SKILLS" ]; then
  F=(); [ "$FORCE" = 1 ] && F=(--force)
  R=(); [ "$OBS" = 1 ] || R=(--rules)  # the rule skills are shared; the stage skills here are observability's
  "$KIT/tools/agent/skills/install.sh" ${F[@]+"${F[@]}"} ${R[@]+"${R[@]}"} --base "$REPO" "$REPO/$SKILLS"
  if has sre; then "$KIT/tools/agent/skills/install.sh" ${F[@]+"${F[@]}"} --from "$KIT/sre/agent/skills" --base "$REPO" "$REPO/$SKILLS"; fi
fi

case "$SCRATCH/" in
  "$REPO"/*) rel="${SCRATCH#$REPO/}/"
    grep -qxF "$rel" "$REPO/.gitignore" 2>/dev/null || { echo "$rel" >> "$REPO/.gitignore"; say "added $rel to .gitignore"; } ;;
esac

cat <<EOF

Next, by hand:
  1. Fill in the rows of $NAME still in square brackets: the client and the client's tools.
  2. Give the agent read-only access to the code and the tool, and write access to this
     repository only, in the agent tool's own permissions.
  3. Record the agreed scope in $DECISIONS and set scope in $STATES.
  4. Review and commit these files on the assessment branch; then start stage 1.
EOF
python3 -c 'import os,sys; R=os.path.realpath; h=R(os.path.expanduser("~"))+os.sep
sys.exit(1 if R(sys.argv[1]).startswith(h) and not R(sys.argv[2]).startswith(h) else 0)' "$KIT" "$REPO" \
  || say "warning: the kit is in the home folder and --repo is not, so the paths written name the home folder; keep the repository beside the kit"
check_environment
if [ "$MISSING" != 0 ]; then
  echo "A register given by flag is missing (above): fix the path and run init again." >&2
fi
if [ "$ENV_FAIL" != 0 ] || [ "$MISSING" != 0 ]; then exit 1; fi
