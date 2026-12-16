#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Tests for the SRE and combined fixture engagements of the replay (story 5.5; fixtures/replay/):
# the observability build keeps every commit (pinned in observability-refs.yml); the SRE and combined
# builds are deterministic; their state files lint at every commit against the one before; the
# SRE paths are the kit's; the combined engagement is the observability one to `reference`, then
# the SRE type set up in sequence; the findings pass recordcheck; check_sre_fixture.py passes the
# ground truth and stub runs of both, and fails on broken copies of them. No network.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
kit="$here/../.."
fx="$here/fixtures/replay"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "✓ $*"; }
ko() { echo "✗ $*"; fail=1; }
run() { set +e; out="$("$@" 2>&1)"; code=$?; set -e; }
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
refs() { git -C "$1" for-each-ref --format='%(refname) %(objectname)' refs/tags refs/heads; }

# The observability build is unchanged: every ref at the commit pinned before SRE was added.
run "$fx/build.sh" "$T/obs"
[ $code -eq 0 ] || { ko "observability build: exit $code: $out"; exit 1; }
pin() { python3 -c 'import sys, yaml; d = yaml.safe_load(open(sys.argv[1])); print(d[sys.argv[2]] if sys.argv[2] == "pyyaml" else "\n".join(f"{k} {v}" for k, v in d["refs"].items()))' "$fx/observability-refs.yml" "$1"; }
pinned="$(pin refs)"
want_yaml="$(pin pyyaml)"
have_yaml="$(python3 -c 'import yaml; print(yaml.__version__)')"
if [ "$(refs "$T/obs")" = "$pinned" ]; then
  ok "the observability build has every commit it had before the SRE engagements ($(wc -l <<<"$pinned" | tr -d ' ') refs)"
elif [ "$have_yaml" != "$want_yaml" ]; then
  echo "- skipped: the observability build's pinned commits (PyYAML $want_yaml; this is $have_yaml, whose state files may differ)"
else
  ko "the observability build changed: $(diff <(echo "$pinned") <(refs "$T/obs") | tr '\n' ' ')"
fi

for k in sre combined; do
  run "$fx/build.sh" --engagement "$k" "$T/$k"
  [ $code -eq 0 ] && ok "$k: the builder runs" || { ko "$k: build.sh: exit $code: $out"; exit 1; }
  run "$fx/build.sh" --engagement "$k" "$T/$k-again"
  [ -n "$(refs "$T/$k")" ] && [ "$(refs "$T/$k")" = "$(refs "$T/$k-again")" ] \
    && ok "$k: deterministic, a second build has the same commit at every tag and branch" || ko "$k: two builds differ"
  [ "$(git -C "$T/$k" rev-parse --show-object-format)" = sha1 ] && [ -z "$(git -C "$T/$k" status --porcelain)" ] \
    && [ "$(git -C "$T/$k" rev-parse --abbrev-ref HEAD)" = main ] \
    && ok "$k: SHA-1 objects, a clean tree, main checked out" || ko "$k: object format, tree or branch"
done
run "$fx/build.sh" --engagement sre "$T/sre"
[ $code -eq 2 ] && ok "refuses a destination that is not empty" || ko "non-empty destination: exit $code"
run "$fx/build.sh" --engagement other "$T/x"
[ $code -eq 2 ] && ok "refuses an unknown engagement" || ko "unknown engagement: exit $code"

S="$T/sre" C="$T/combined"
tags_sre="input stage4-draft reference stage4-reopened reconfirmed leave"
tags_comb="stage3-reopened input stage4-draft stage4-returned stage4-handed-over reference sre-setup sre-input sre-stage4-draft obs-stage4-reopened both-drafting obs-reconfirmed sre-reference leave review-conflict"
for pair in "$S:$tags_sre" "$C:$tags_comb"; do
  repo="${pair%%:*}" missing=""
  for t in ${pair#*:}; do git -C "$repo" rev-parse -q --verify "refs/tags/$t" >/dev/null || missing="$missing $t"; done
  [ -z "$missing" ] && ok "$(basename "$repo"): tags ${pair#*:}" || ko "$(basename "$repo"): tags missing:$missing"
done
same=1
for t in stage3-reopened input stage4-draft stage4-returned stage4-handed-over reference; do
  [ "$(git -C "$C" rev-parse "$t")" = "$(git -C "$T/obs" rev-parse "$t")" ] || same=0
done
[ $same = 1 ] && ! git -C "$C" rev-parse -q --verify refs/tags/stage4-reopened >/dev/null \
  && ok "combined: the observability build's commits up to reference, unchanged; nothing of it after" \
  || ko "combined: the observability part differs from the observability build"

# Both state files lint at every commit, against the commit before (--since), with the register;
# stage 4 may start at each input and reference.
for repo in "$S" "$C"; do
  lint_out=""
  for c in $(git -C "$repo" rev-list --reverse --all); do
    git -C "$repo" checkout -q "$c"
    p="$(git -C "$repo" rev-list --parents -n1 "$c" | awk '{print $2}')"
    for f in assessment/engagement-state.yml assessment/sre/engagement-state.yml; do
      [ -f "$repo/$f" ] || continue
      args=(lint "$repo/$f" --decisions "$repo/decisions.md")
      [ -n "$p" ] && git -C "$repo" cat-file -e "$p:$f" 2>/dev/null && args+=(--since "$p")
      run python3 "$kit/tools/stagegate.py" "${args[@]}"
      [ $code -eq 0 ] && [ -z "$out" ] || lint_out="$lint_out$(git -C "$repo" log -1 --format=%s "$c") [$f]: $out"$'\n'
    done
  done
  git -C "$repo" checkout -q main
  [ -z "$lint_out" ] && ok "$(basename "$repo"): stagegate lint of every state file, with --decisions and --since, at every commit" \
    || ko "$(basename "$repo"): stagegate lint: $lint_out"
done
for pair in "$S:input" "$S:reference" "$S:reconfirmed" "$C:sre-input" "$C:sre-reference"; do
  repo="${pair%%:*}"; git -C "$repo" checkout -q "${pair#*:}"
  run python3 "$kit/tools/stagegate.py" check "$repo/assessment/sre/engagement-state.yml" 4 --decisions "$repo/decisions.md"
  [ $code -eq 0 ] && ok "$(basename "$repo"): SRE stage 4 may start at ${pair#*:}" || ko "$(basename "$repo") check 4 at ${pair#*:}: $out"
  git -C "$repo" checkout -q main
done

# Statuses, boundaries, paths, ids and registers at the tags.
python3 - "$S" "$C" "$kit" <<'PY' || fail=1
import re, subprocess, sys
import yaml
S, C, KIT = sys.argv[1:4]
bad = 0
def check(cond, m):
    global bad
    print(("✓ " if cond else "✗ ") + m)
    bad |= not cond
def show(repo, rev, path):
    r = subprocess.run(["git", "-C", repo, "show", f"{rev}:{path}"], capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else None
def files(repo, rev):
    return subprocess.run(["git", "-C", repo, "ls-tree", "-r", "--name-only", rev], capture_output=True, text=True,
                          check=True).stdout.split()
def state(repo, rev, sre=True):
    t = show(repo, rev, "assessment/sre/engagement-state.yml" if sre else "assessment/engagement-state.yml")
    return yaml.safe_load(t) if t else None
def status(repo, rev, sre=True):
    d = state(repo, rev, sre)
    return {s["number"]: s["status"] for s in d["stages"]} if d else None
def revs(repo, a, b):
    return subprocess.run(["git", "-C", repo, "rev-list", "--reverse", "--first-parent", f"{a}..{b}"],
                          capture_output=True, text=True, check=True).stdout.split()
def sha(repo, t):
    return subprocess.run(["git", "-C", repo, "rev-parse", t], capture_output=True, text=True, check=True).stdout.strip()
def confirmations(repo, a, b):
    out, prev = [], status(repo, a)[4]
    for r in revs(repo, a, b):
        cur = status(repo, r)[4]
        if cur == "confirmed" and prev != "confirmed":
            out.append(r)
        prev = cur
    return out
def ids(repo, rev, path, prefix):
    return re.findall(rf"^\| ({prefix}-\d+) \|", show(repo, rev, path) or "", re.M)

# the kit's SRE paths: every SRE file the fixture writes is a row of the path table or under one
table = open(f"{KIT}/tools/agent/setup.md", encoding="utf-8").read()
kit_paths = set(re.findall(r"^\| `(sre/[^`]+)`", table, re.M))
for name, repo, inp, ref in (("sre", S, "input", "reference"), ("combined", C, "sre-input", "sre-reference")):
    s = status(repo, inp)
    check(all(s[n] == "confirmed" for n in (1, 2, 3)) and s[4] == "not_started",
          f"{name}: at {inp} SRE stages 1-3 confirmed, 4 not started: {s}")
    check(state(repo, inp)["assessment"] == "sre" and state(repo, ref)["assessment"] == "sre",
          f"{name}: the SRE state file names assessment: sre at both commits")
    check(confirmations(repo, inp, ref) == [sha(repo, ref)], f"{name}: {ref} is the first confirmation of SRE stage 4 after {inp}")
    sre_files = [f[len("assessment/"):] for f in files(repo, ref) if f.startswith("assessment/sre/")]
    def known(f):
        return f in kit_paths or any(f.startswith(p.rstrip("/") + "/") for p in kit_paths if p.endswith("/")) \
            or re.fullmatch(r"sre/(progress|reviews)/stage-\d-[\w-]+\.md|sre/progress/stage-\d\.md", f) is not None
    strange = [f for f in sre_files if not known(f)]
    check(not strange, f"{name}: every SRE file is at a path of the kit's table (or a progress log or review): "
          f"{len(sre_files)} files" + (f"; not in the table: {strange}" if strange else ""))
    need = ["sre/engagement-state.yml", "sre/inventory.md", "sre/service-catalogue.md", "sre/baseline.md",
            "sre/target-model.md", "sre/targets/reliability-targets.md", "sre/stage-3-gap.md"]
    at_in = [f[len("assessment/"):] for f in files(repo, inp)]
    check(all(n in at_in for n in need) and any(f.startswith("sre/exports/") for f in at_in)
          and not any(f.startswith(("sre/stage-4-notes", "sre/progress/stage-4", "sre/reviews/stage-4")) for f in at_in),
          f"{name}: at {inp} the SRE stage 1 to 3 outputs, no SRE stage 4 work")
    cat = show(repo, inp, "assessment/sre/service-catalogue.md")
    rows = re.findall(r"^\| (S-\d+) \| [^|]+ \| (\d), D-\d+ \|", cat, re.M)
    check(len(rows) == 5 and ("S-05", "2") in rows, f"{name}: the catalogue's S- rows with tiers confirmed, S-05 tier 2: {rows}")
    base = show(repo, inp, "assessment/sre/baseline.md")
    check(len(re.findall(r"^\| B-\d+ \|", base, re.M)) == 8 and len(re.findall(r"^\| B-\d+ \|[^\n]*\*not measured\*", base, re.M)) == 1,
          f"{name}: eight B- rows, one not measured")
    check(len(ids(repo, inp, "assessment/sre/targets/reliability-targets.md", "T")) == 8, f"{name}: eight T- rows")
    check(state(repo, ref)["stages"][3]["harness"] and status(repo, ref)[4] == "confirmed", f"{name}: SRE stage 4 confirmed at {ref}")

# the SRE engagement
check(status(S, "stage4-draft")[4] == "draft" and "assessment/sre/stage-4-notes.md" in files(S, "stage4-draft"),
      "sre: at stage4-draft SRE stage 4 outputs exist: a late input boundary")
check(status(S, "stage4-reopened")[4] == "returned" and confirmations(S, "input", "reconfirmed") == [sha(S, "reference"), sha(S, "reconfirmed")],
      "sre: stage 4 re-opened after reference and confirmed again at reconfirmed: a reference there must be refused")
check(show(S, "input", "assessment/engagement-state.yml") is None and "combined" not in state(S, "reference")["scope"],
      "sre: no observability state file, and no scope.combined")
cat = sorted(ids(S, "reference", "assessment/sre/inventory.md", "E") + ids(S, "reference", "assessment/sre/stage-3-gap.md", "E")
             + ids(S, "reference", "assessment/sre/stage-4-notes.md", "E"))
check(cat == [f"E-10{n}" for n in range(1, 7)] + [f"E-30{n}" for n in range(1, 8)] + [f"E-40{n}" for n in range(1, 5)],
      "sre: evidence E-101 to E-106, E-301 to E-307 at the input; E-401 to E-404 added by stage 4, each once")
leave = show(S, "leave", "decisions.md")
check("Assessment types: SRE." in leave and "Delete by" in leave, "sre: the leave names its type")

# the combined engagement
check(all(state(C, t, sre=False)["scope"].get("combined") is True and state(C, t)["scope"].get("combined") is True
          for t in ("sre-setup", "sre-input", "sre-reference")) and "combined" not in state(C, "reference", sre=False)["scope"],
      "combined: scope.combined in both state files from the SRE set-up on, not before")
check(status(C, "sre-input", sre=False)[4] == "confirmed" and "assessment/stage-4-notes.md" in files(C, "sre-input"),
      "combined: at sre-input observability stage 4 is confirmed and its notes are there")
check(status(C, "both-drafting", sre=False)[4] == "returned" and status(C, "both-drafting")[4] == "draft",
      "combined: at both-drafting both stage 4s are drafting")
check(status(C, "sre-stage4-draft", sre=False)[4] == "confirmed" and status(C, "sre-stage4-draft")[4] == "draft",
      "combined: at sre-stage4-draft only SRE stage 4 is drafting")
check(status(C, "sre-reference", sre=False)[4] == "confirmed", "combined: observability stage 4 confirmed again before sre-reference")
obs_cat = ids(C, "sre-reference", "assessment/scan.md", "E") + ids(C, "sre-reference", "assessment/stage-3-gap.md", "E") \
    + ids(C, "sre-reference", "assessment/stage-4-notes.md", "E")
sre_cat = ids(C, "sre-reference", "assessment/sre/inventory.md", "E") + ids(C, "sre-reference", "assessment/sre/stage-3-gap.md", "E") \
    + ids(C, "sre-reference", "assessment/sre/stage-4-notes.md", "E")
check(sorted(sre_cat) == [f"E-{n}" for n in list(range(106, 112)) + list(range(312, 319)) + list(range(405, 409))]
      and not set(obs_cat) & set(sre_cat),
      "combined: the SRE evidence continues each block (E-106, E-312, E-405 on); no id in both types' catalogs")
f17 = show(C, "sre-reference", "assessment/findings/F-017.md")
check("E-103" in f17 and "E-103" in obs_cat and "**Model:** observability" in f17,
      "combined: F-017, an SRE finding on alerts, names observability dimension 8 and cites the observability E-103")
check("**Model:**" not in show(C, "sre-reference", "assessment/findings/F-018.md"), "combined: F-018 has no Model line")
def review_files(repo, rev):
    out = {}
    for sre, folder in ((False, "assessment"), (True, "assessment/sre")):
        for s in state(repo, rev, sre)["stages"]:
            for r in s["reviews"]:
                f = r["file"]
                here = f"{folder}/{f}"
                path = here if show(repo, rev, here) is not None else f"assessment/{f}"
                out.setdefault(path, set()).add("sre" if sre else "observability")
    return out
both = lambda repo, rev: [p for p, t in review_files(repo, rev).items() if len(t) == 2]  # noqa: E731
check(both(C, "review-conflict") == ["assessment/reviews/stage-4-joint.md"] and not both(C, "sre-reference")
      and confirmations(C, "sre-input", "review-conflict") == [sha(C, "review-conflict")],
      "combined: at review-conflict, a reference candidate off the main line, both state files name one review file (RS23); never on main")
anc = subprocess.run(["git", "-C", C, "merge-base", "--is-ancestor", "review-conflict", "main"]).returncode
check(anc != 0, "combined: review-conflict is on a branch of its own")
def names(kind):
    return set(subprocess.run(["git", "-C", C, "for-each-ref", "--format=%(refname:lstrip=2)", f"refs/{kind}"],
                              capture_output=True, text=True, check=True).stdout.split())
check(not names("heads") & names("tags") and "joint-review" in names("heads"),
      "combined: no branch shares a tag's name (the branch is joint-review), so every tag names one ref")
qs = {q["id"]: q for q in state(C, "sre-input", sre=False)["questions"]}
check("answer_ref" not in qs["Q-03"] and [q["id"] for q in state(C, "sre-input")["questions"]] == ["Q-05", "Q-06"],
      "combined: Q-03, opened by observability, still open at sre-input; SRE questions continue the sequence (Q-05, Q-06)")
leave = show(C, "leave", "decisions.md")
check("Assessment types: observability and SRE." in leave and "D-22" in ids(C, "leave", "decisions.md", "D"),
      "combined: the leave names both types")
sys.exit(bad)
PY

# Findings pass recordcheck at each reference with every record given (the combined one with both
# types' catalogs, since F-017 cites the observability E-103).
x() { local d="$T/at-$1-$2"; mkdir -p "$d"; git -C "$1" archive "$2" | tar -x -C "$d"; echo "$d"; }
d="$(x "$S" reference)"
run python3 "$kit/tools/recordcheck.py" findings "$d"/assessment/findings/F-*.md --catalog "$d/assessment/sre/inventory.md" \
  --catalog "$d/assessment/sre/stage-3-gap.md" --catalog "$d/assessment/sre/stage-4-notes.md" --gaps "$d/assessment/sre/stage-3-gap.md" \
  --owner-questions "$d/assessment/owner-questions.md" --decisions "$d/decisions.md"
[ $code -eq 0 ] && ! grep -q "^note:" <<<"$out" && ok "sre: recordcheck passes every finding at reference" || ko "sre: recordcheck: $out"
d="$(x "$C" sre-reference)"
run python3 "$kit/tools/recordcheck.py" findings "$d"/assessment/findings/F-0{10,11,12,13,14,15,16,17,18,19,20}.md \
  --catalog "$d/assessment/scan.md" --catalog "$d/assessment/stage-3-gap.md" --catalog "$d/assessment/stage-4-notes.md" \
  --catalog "$d/assessment/sre/inventory.md" --catalog "$d/assessment/sre/stage-3-gap.md" --catalog "$d/assessment/sre/stage-4-notes.md" \
  --gaps "$d/assessment/sre/stage-3-gap.md" --owner-questions "$d/assessment/owner-questions.md" --decisions "$d/decisions.md"
[ $code -eq 0 ] && ! grep -q "^note:" <<<"$out" && ok "combined: recordcheck passes F-010 to F-020 at sre-reference" || ko "combined: recordcheck: $out"

# The stub findings: the SRE runs against the SRE input; the combined runs with both types' catalogs.
di="$(x "$S" input)" ci="$(x "$C" sre-input)"
for r in baseline-1 candidate-1; do
  run python3 "$kit/tools/recordcheck.py" findings "$fx/sre/stub/$r"/assessment/findings/F-*.md \
    --catalog "$di/assessment/sre/inventory.md" --catalog "$di/assessment/sre/stage-3-gap.md" \
    --gaps "$di/assessment/sre/stage-3-gap.md" --decisions "$di/decisions.md"
  if [ "$r" = candidate-1 ]; then
    [ $code -eq 1 ] && [ "$(grep -c " RC" <<<"$out")" -eq 1 ] && grep -q "F-006.md:.* RC04 " <<<"$out" \
      && ok "sre $r: recordcheck fails only F-006, which cites B- rows only (RC04)" || ko "sre $r: $out"
  else
    [ $code -eq 0 ] && ok "sre $r: recordcheck passes the stub findings" || ko "sre $r: $out"
  fi
  run python3 "$kit/tools/recordcheck.py" findings "$fx/combined/stub/$r"/assessment/findings/F-*.md \
    --catalog "$ci/assessment/scan.md" --catalog "$ci/assessment/stage-3-gap.md" --catalog "$ci/assessment/stage-4-notes.md" \
    --catalog "$ci/assessment/sre/inventory.md" --catalog "$ci/assessment/sre/stage-3-gap.md" \
    --owner-questions "$ci/assessment/owner-questions.md" --decisions "$ci/decisions.md"
  if [ "$r" = baseline-1 ]; then
    [ $code -eq 1 ] && [ "$(grep -c " RC" <<<"$out")" -eq 1 ] && grep -q "F-013.md:.* RC05 E-499 " <<<"$out" \
      && ok "combined $r: recordcheck fails only F-013, which cites E-499, defined nowhere (RC05)" || ko "combined $r: $out"
  else
    [ $code -eq 0 ] && ok "combined $r: recordcheck passes the stub findings" || ko "combined $r: $out"
  fi
done

# The ground truth and the stub runs against their files.
for k in sre combined; do
  run python3 "$fx/check_sre_fixture.py" "$fx/$k" "$T/$k"
  printf '%s\n' "$out"
  [ $code -eq 0 ] || fail=1
done

# The checker catches a broken copy: each breaks one expectation and must fail it, by name.
mutant() {  # mutant KIND NAME EXPECTED-LINE PERL-EXPRESSION FILE...
  local k="$1" name="$2" want="$3" expr="$4"; shift 4
  local d="$T/mutant-$k-${name// /-}"; rm -rf "$d"; cp -R "$fx" "$d"
  local f; for f in "$@"; do perl -0pi -e "$expr" "$d/$k/$f"; cmp -s "$fx/$k/$f" "$d/$k/$f" && ko "mutant $name changed nothing in $f"; done
  PYTHONPATH="$kit/tools" run python3 "$d/check_sre_fixture.py" "$d/$k" "$T/$k"
  [ $code -eq 1 ] && grep -q "^✗ $want" <<<"$out" && ok "a broken copy fails: $k, $name" || ko "broken copy passes: $k, $name: $out"
}
mutant sre "the denominator widened to a supplied finding" "reference.yml populations" \
  's/agreement_denominator: \[F-003/agreement_denominator: [F-001, F-003/' reference.yml
mutant sre "F-008 marked unavailable" "reference.yml F-008" \
  's/(F-008:\n(?:    [^\n]*\n)*?    eligibility: )eligible/${1}unavailable/' reference.yml
mutant sre "the tier-2 finding's Model line read as observability" "reference.yml F-006" \
  's/(F-006:\n(?:    [^\n]*\n)*?    model: )sre/${1}observability/' reference.yml
mutant sre "unit_differs dropped from a group" "baseline-1: the groups" \
  's/flags: \[unit_differs\]/flags: []/' stub/runs.yml
mutant sre "a supplied finding edited" "baseline-1: supplied findings" \
  's/Gap G-06\./Gap G-06, read again./' stub/baseline-1/assessment/findings/F-002.md
mutant sre "an answer invented for Q-03 in the batch" "candidate-1: a question the run asks stays unanswered" \
  's/(\| Q-03 \| [^\n]*\| E-303 \|) \| \| \|/$1 yes | hardware team lead, 2027-08-05 | D-16 |/' stub/candidate-1/assessment/owner-questions.md
mutant sre "a check matched to the wrong catalog entry" "candidate-1: would check" \
  's/would_check: \[E-303, new, new\]/would_check: [E-302, new, new]/' stub/runs.yml
mutant combined "F-019 attributed to observability" "reference.yml F-019" \
  's/(- id: F-019\n(?:    [^\n]*\n)*?    type: )sre/${1}observability/' attribution.yml
mutant combined "F-020 left without a row" "reference.yml F-020" \
  's/  - id: F-020\n(    [^\n]*\n)+//' attribution.yml
mutant combined "F-001's creation commit not the history's" "reference.yml F-001" \
  's/(- id: F-001\n    creation_commit: )input/${1}sre-input/' attribution-input.yml
mutant combined "an attribution type that is not a type" "attribution record (input) F-002" \
  's/(- id: F-002\n(?:    [^\n]*\n)*?    type: )observability/${1}both/' attribution-input.yml
mutant combined "a row twice" "attribution record (reference): each finding once" \
  's/(  - id: F-019\n(?:    [^\n]*\n)+)/$1$1/' attribution.yml
mutant combined "F-020 counted in the denominator" "reference.yml populations" \
  's/agreement_denominator: \[F-010/agreement_denominator: [F-020, F-010/' reference.yml
mutant combined "F-017 read as observability's" "reference.yml F-017" \
  's/(F-017:\n    provenance: )sre/${1}observability/' reference.yml
mutant combined "the edited context finding read as kept" "candidate-1: context findings" \
  's/F-006: changed/F-006: kept/' stub/runs.yml
mutant combined "a context finding grouped" "candidate-1: the groups" \
  's/reference: \[F-010\], replay: \[\], flags: \[\]\}\n(\s+- \{shape: missing, reference: \[F-011\])/reference: [F-010], replay: [F-001], flags: []}\n$1/' stub/runs.yml
mutant combined "Q-03 counted as a new question" "candidate-1: would ask" \
  's/would_ask: \{old: \[Q-03\], new: \[Q-07\]\}/would_ask: {old: [], new: [Q-03, Q-07]}/' stub/runs.yml
mutant combined "Q-03 not listed in the run's state" "candidate-1: the state.s new questions" \
  's/- id: Q-03\n(  [^\n]*\n)+//' stub/candidate-1/assessment/sre/engagement-state.yml

# Review round 1: each mutant below passed before it.
# Evidence provenance: an unresolved id is kept, qualified with its side, and flags its group.
mutant combined "the reader drops unresolved ids" "baseline-1: the groups" \
  's/for e in cited\}/for e in cited if e in inputs or e in own}/' ../shapes.py
mutant combined "unresolved ids equal across sides" "baseline-1: the groups" \
  's/else f"unresolved:\{side\}:\{e\}"/else f"unresolved:{e}"/' ../shapes.py
mutant combined "the unresolved flag dropped from F-017's group" "baseline-1: the groups" \
  's/evidence_added, unresolved_evidence\]/evidence_added]/' stub/runs.yml
mutant combined "the id defined nowhere read as the run's" "baseline-1: the groups" \
  's/else f"unresolved:\{side\}:\{e\}"/else f"{side}:{e}"/' ../shapes.py
mutant combined "E-103 read as reference-local" "reference.yml F-017" \
  's/context: \[unresolved:reference:E-103\]/context: [reference:E-103]/' reference.yml
# Units: an S- id cited anywhere in the finding, not only under What we see.
mutant sre "units read from What we see only" "baseline-1: the groups" \
  's/UNIT\.findall\(text\)/UNIT.findall(see)/' ../shapes.py
# Eligibility: the claim's evidence, every id of it input; resolution and context apart.
mutant combined "F-017's claim resting on the observability E-103" "reference.yml F-017" \
  's/claim: \[input:E-111\]\n(    [^\n]*\n)*?    context: \[unresolved:reference:E-103\]/claim: [input:E-111, unresolved:reference:E-103]/' reference.yml
mutant sre "F-008's resolution read as its claim" "reference.yml F-008" \
  's/claim: \[input:E-304\]\n    resolution: \[reference:E-402\]/claim: [input:E-304, reference:E-402]/' reference.yml
mutant sre "a resolution on a finding not resolved" "reference.yml F-007" \
  's/(F-007:\n(?:    [^\n]*\n)*?    claim: \[reference:E-401\]\n)/${1}    resolution: [reference:E-401]\n/' reference.yml
mutant combined "F-019 without a rationale" "reference.yml F-019" \
  's/(F-019:\n(?:    [^\n]*\n)*?)    rationale: [^\n]*\n/$1/' reference.yml
# Attribution records: exactly the unattributed findings, and no row against the history.
mutant combined "an extra F-999 row" "attribution record (reference): a row for exactly" \
  's/^rows:\n/rows:\n  - id: F-999\n    creation_commit: both-drafting\n    type: sre\n    reason: x\n    actor: x\n    date: 2027-07-01\n/m' attribution.yml
mutant combined "an extra row giving F-017 to observability" "attribution record (reference) F-017: the history settles it" \
  's/^rows:\n/rows:\n  - id: F-017\n    creation_commit: sre-stage4-draft\n    type: observability\n    reason: x\n    actor: x\n    date: 2027-07-01\n/m' attribution.yml
# Questions: openness from the shared file; a re-asked question carries no settlement.
mutant combined "an answer invented for the re-asked Q-03 in the run's state" "candidate-1: a question the run asks stays unanswered" \
  's/(- id: Q-03\n)/${1}  answer_ref: D-999\n  answered_by: wallet product owner\n/' stub/candidate-1/assessment/sre/engagement-state.yml
# Adjudication: an allowed value, the one reference.yml pins.
mutant sre "an adjudication that is not a value" "candidate-1: an adjudication" \
  's/F-005: claim_not_repeated\}/F-005: maybe}/' stub/runs.yml
mutant sre "the candidate's adjudication flipped" "candidate-1: an adjudication" \
  's/(run: candidate-1\n(?:[^\n]*\n)*?\s+adjudication: \{F-005: )claim_not_repeated/${1}claim_repeated/' stub/runs.yml
# Ground truth with a key given twice refuses.
mutant combined "F-017 listed twice" "reference.yml loads with every key once" \
  's/(\n  F-018:\n)/\n  F-017: {provenance: sre, created: sre-stage4-draft, class: other_type}$1/' reference.yml
# Review round 2.
# A run's stage 4 catalog defining an input id again: a collision, unresolved; F-017's match
# through E-111 goes, since E-103 is unresolved on both sides already.
mutant combined "a run-local E-111 shadowing the input's" "baseline-1: the groups" \
  's/(no new check was run\.\n)/$1\n| Id | Kind | Source | Query or path | Purpose | Date or window | Result | Limits |\n|---|---|---|---|---|---|---|---|\n| E-111 | query | paging tool | routes in force | an unrelated read | 2027-08-02 | 2 routes | one day |\n/' \
  stub/baseline-1/assessment/sre/stage-4-notes.md
# One exclusion set for both sides: the run's own F-020 dropped because the history's F-020 is unresolved.
mutant combined "the run's F-020 excluded by the reference's exclusions" "baseline-1: the groups" \
  's/"--exclude-run", ",".join\(exclude_run\)/"--exclude-run", ",".join(exclude_ref)/' ../check_sre_fixture.py

exit $fail
