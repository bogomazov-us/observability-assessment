#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build the fictional engagement repository the replay tests read.

    python3 build.py [--engagement observability|sre|combined] DEST

DEST is created (or must be empty) and becomes a git repository. By default (observability) its
history tells one engagement, Tallowmere Bike Hire (fictional): stages 1 to 3 confirmed, stage 3 re-opened and
confirmed again, findings a person wrote before stage 4, stage 4 drafted, returned, reworked and
confirmed, then re-opened and confirmed again, then the leave for a replay; the withdrawal of
that leave is on a side branch. `--engagement sre` and `--engagement combined` build the SRE
engagement and the combined one of story 5.5 (the section "SRE and the combined format" below);
the observability build is unchanged by them. What each commit and tag is for: README.md beside
this file.

Deterministic: fixed author, committer and dates, no user or system git configuration, so the
commit hashes are the same wherever the same PyYAML version dumps the state file (its output is
part of every commit). Objects are SHA-1, the template directory empty, line ends LF.
Standard library and PyYAML; no network.
"""
import copy
import datetime as dt
import os
import re
import subprocess
import sys

import yaml

W = "assessment"            # the working folder, as tools/agent/init-engagement.sh makes it
HARNESS = "0.23.0"
AGENT = "Example Agent, model 2027-03"
LEAD = "engagement lead"
D = dt.date.fromisoformat

ROOT = ""                   # set by main()
STATE: dict = {}
SRE: dict = {}              # the SRE state file, once the SRE type is set up (story 5.5)

# --- files -------------------------------------------------------------------------------------


def write(rel, text):
    path = os.path.join(ROOT, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text.lstrip("\n"))


def remove(rel):
    os.remove(os.path.join(ROOT, rel))


def git(*args):
    env = {
        "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
        "HOME": ROOT,
        "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_CONFIG_GLOBAL": os.devnull,
        "GIT_AUTHOR_NAME": "Replay Fixture",
        "GIT_AUTHOR_EMAIL": "fixture@replay",
        "GIT_COMMITTER_NAME": "Replay Fixture",
        "GIT_COMMITTER_EMAIL": "fixture@replay",
        "GIT_AUTHOR_DATE": STATE.get("_when", "2027-03-01T09:00:00+00:00"),
        "GIT_COMMITTER_DATE": STATE.get("_when", "2027-03-01T09:00:00+00:00"),
        "TZ": "UTC",
        "LC_ALL": "C",
    }
    subprocess.run(["git", "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false",
                    "-c", "core.hooksPath=" + os.devnull, *args],
                   cwd=ROOT, env=env, check=True, stdout=subprocess.DEVNULL)


def commit(when, message, tag=None):
    STATE["_when"] = f"{when}T17:00:00+00:00"
    if "stages" in STATE:       # an observability engagement, or a combined one
        save_state()
    if SRE:                     # an SRE engagement, or a combined one once SRE is set up
        save_sre_state()
    git("add", "-A")
    git("commit", "-q", "-m", message)
    if tag:
        git("tag", tag)


# --- the state file ----------------------------------------------------------------------------

STATE_HEAD = """\
# Tallowmere Bike Hire (fictional): engagement state. Skeleton and rules:
# templates/engagement-state.yml in the kit. Built by tools/tests/fixtures/replay/build.py.
"""


def save_state():
    doc = {k: v for k, v in STATE.items() if not k.startswith("_")}
    write(f"{W}/engagement-state.yml",
          STATE_HEAD + "\n" + yaml.safe_dump(doc, sort_keys=False, default_flow_style=False, width=100))


def stage(n, st=None):
    return (STATE if st is None else st)["stages"][n - 1]


def review(n, rnd, date, hours, st=None, file=None):
    stage(n, st)["reviews"].append({"date": D(date), "by": LEAD, "file": file or f"reviews/stage-{n}-round-{rnd}.md",
                                    "review_hours": hours, "prepared": "person"})


def draft(n, status="draft", st=None):
    s = stage(n, st)
    s["status"] = status
    s.setdefault("harness", HARNESS)
    s.setdefault("agent", AGENT)


def confirm(n, date, ref, rework, st=None):
    s = stage(n, st)
    reviews = s.pop("reviews")
    harness, agent = s.pop("harness"), s.pop("agent")
    s.clear()
    s.update({"number": n, "status": "confirmed", "confirmed_by": LEAD, "confirmed_on": D(date),
              "decision_ref": ref, "rework_hours": rework, "harness": harness, "agent": agent,
              "reviews": reviews})


def reopen(n, st=None):
    s = stage(n, st)
    for k in ("confirmed_by", "confirmed_on", "decision_ref", "rework_hours"):
        s.pop(k)
    s["status"] = "returned"


def answer(qid, ref, name, st=None):
    q = next(q for q in (STATE if st is None else st)["questions"] if q["id"] == qid)
    q["answer_ref"] = ref
    q["answered_by"] = {"name": name, "role": "owner"}


# --- the decision register ---------------------------------------------------------------------

REGISTER = []               # rows: (id, decision, decided by, date)
LEAVE = ""                  # the leave's fields, written under the table


def save_register():
    rows = "\n".join(f"| {i} | {t} | {by} | {d} |" for i, t, by, d in REGISTER)
    write("decisions.md", f"""
# Decision register (fictional)

Tallowmere Bike Hire. One row per decision; a decision is never edited, a later one supersedes it.

| Id | Decision | Decided by | Date |
|---|---|---|---|
{rows}
{LEAVE}""")


def decide(i, text, by, date):
    REGISTER.append((i, text, by, date))
    save_register()


# --- owner questions ---------------------------------------------------------------------------

QUESTIONS = []              # batches, appended


def save_questions():
    write(f"{W}/owner-questions.md", "# Owner questions (fictional)\n\nTallowmere Bike Hire. Batches are "
          "appended; ids are never reused.\n" + "".join(QUESTIONS))


Q_HEAD = ("| Q | Question | Blocks | Candidates (none chosen) | Rests on | Answer | Decided by, date | Decision |\n"
          "|---|---|---|---|---|---|---|---|\n")

# --- findings ----------------------------------------------------------------------------------


def finding(fid, title, status, date, source, level, sev, see, conf, matters, follows, model, closing, links):
    write(f"{W}/findings/{fid}.md", f"""
# {fid} · {title}

| Status | Date | Source | Evidence level |
|---|---|---|---|
| {status} | {date} | {source} | {level} |

**Severity:** {sev} · **Decision:** proposed · **Implementation:** absent · **Verification:** {"reproduced" if status in ("confirmed", "refuted", "resolved") else "untested"}.

**What we see.** {see}

**Confidence and limits.** {conf}

**Why it matters.** {matters}

**What follows.** {follows}{"" if model is None else " **Model:** " + model}

**Closing criterion.** {closing}

**Links.** {links}
""")


def f001(status, date):
    finding("F-001", "A deposit-hold timeout is shown to the rider as a card decline", status, date,
            "code path, query", "tenant",
            "P1, because a rider whose deposit hold timed out is told the card was declined, and monitoring counts it as the rider's fault",
            "Function J1.2, unlock a bike: the provider client maps a hold timeout to `CARD_DECLINED` (E-102); "
            "6 % of unlock declines from 2027-03-15 to 03-21 were provider timeouts (E-301). Gap G-01.",
            "High for the window read; one payment provider; earlier weeks not read.",
            "Riders are turned away with the wrong reason, and the decline rate hides a provider fault.",
            "Map a hold timeout to its own outcome and count it as a failure. Owner: hire platform team lead.",
            "observability, dimension `error_semantics`",
            "A hold timeout in the stage environment is reported as a timeout, not a decline.", "G-01.")


def f002(status, date):
    finding("F-002", "A failed wallet top-up is answered with HTTP 200", status, date, "code path", "agent",
            "P2, because a failed top-up is counted as a success by every rule that reads status codes",
            "Function J2.1, top up the wallet: the handler answers 200 with `status: failed` in the body (E-105). Gap G-06.",
            "Medium: read in the code at one commit; whether a client retries on the body is not shown.",
            "Top-up failures stay invisible to the error rate, so a payment outage reads as quiet.",
            "Answer a failed top-up with an error status, or count the body outcome. Owner: wallet team lead.",
            "observability, dimension `error_semantics`",
            "The top-up error rate counts a failed top-up in the stage environment.", "G-06.")


def f003(status, date):
    finding("F-003", "Failed fare charges at the end of a hire page nobody", status, date, "query", "tenant",
            "P1, because a hire can end without a fare charge and no alert reads that outcome",
            "Function J1.3, end a hire: no alert rule reads the end-hire outcome (E-303); the log store holds 41 failed "
            "fare charges from 2027-03-15 to 03-21, none paged (E-304). Gap G-03.",
            "High for the window and the rules exported on 2027-03-07; rules added since not read.",
            "Unpaid hires are found at the monthly reconciliation, weeks after the rider has gone.",
            "Alert on failed fare charges per function. Owner: hire platform team lead.",
            "observability, dimension `alert_quality`",
            "A failed fare charge in the stage environment pages the on-call rota.", "F-004; G-03.")


def f004(status, date, sev="P2", window="2027-03-15 to 03-21"):
    finding("F-004", "End-hire spans cannot be tied to a hire", status, date, "query, code path", "tenant",
            f"{sev}, because the fare charge cannot be followed from the end of a hire to its charge",
            "Function J1.3, end a hire: 7 of 10 sampled `hire.end` spans carry no `hire_id` (E-305); a retried fare "
            "charge starts a new trace (E-306). Gap G-04.",
            f"Medium: a sample of 10 spans from {window}; other days not read.",
            "A failed charge cannot be traced to the hire it belongs to, so diagnosis starts from the logs.",
            "Carry `hire_id` on every end-hire span and keep retries in one trace. Owner: hire platform team lead.",
            "observability, dimension `correlation`",
            "A retried fare charge in the stage environment shows under one trace with its `hire_id`.", "F-003; G-04.")


def f005(status, date, bounded=True):
    see = ("Function J1.1, find a bike: the nearby-docks handler answers from a 60-second cache (E-101), and the "
           "latency SLI reads a metric that includes cache hits (E-307). Gap G-05.")
    finding("F-005", "The nearby-docks latency SLI is read from cache hits", status, date, "code path, query", "tenant",
            "P2, because a slow origin can hide behind fast cache hits in the SLI", see,
            ("Medium, for 2027-03-15 to 03-21; whether the SLI query filters cache hits was not read." if bounded
             else "Medium; whether the SLI query filters cache hits was not read."),
            "The SLI can stay green while riders wait for the map.",
            "Read the SLI from origin requests only. Owner: hire platform team lead.",
            "observability, dimension `slos`",
            "The SLI and the origin latency agree for a week.", "G-05.")


def f006(status, date):
    finding("F-006", "The top-up failure alert routes to a channel with no members", status, date, "export", "tenant",
            "P2, because the only alert on wallet top-ups notifies nobody",
            "Function J2.1, top up the wallet: the alert `wallet-topup-failures` routes to `wallet-oncall`, a channel the "
            "export of 2027-03-07 lists with no members (E-308). Gap G-06.",
            "Medium: the export shows the route; whether anyone reads the channel another way is not shown.",
            "A top-up outage can run until riders complain.",
            "Route the alert to the wallet rota and test its delivery. Owner: wallet team lead.",
            "observability, dimension `incident_response`",
            "A test alert on the stage environment reaches the wallet rota and is acknowledged.", "F-002; G-06.")


def f007(status, date):
    finding("F-007", "Nearby-docks errors are not sampled into traces", status, date, "query", "agent",
            "P3, because diagnosis of a nearby-docks error starts without a trace",
            "Function J1.1, find a bike: none of 12 nearby-docks errors on 2027-04-06 had a trace (E-401).",
            "Low: one day read by this stage; the sampling rule itself was not read.",
            "An error on the map is slower to diagnose.",
            "Keep error traces at the sampler. Owner: hire platform team lead.",
            "observability, dimension `telemetry_coverage`",
            "Every nearby-docks error in a day has its trace.", "G-05.")


def f008(status, date):
    finding("F-008", "Unlock refusals are counted as good in the unlock SLI", status, date, "query", "tenant",
            "P2, because the unlock SLI reads high when bikes are refused",
            "Function J1.2, unlock a bike: 3 % of the SLI's good events from 2027-03-15 to 03-21 were refusals (E-309); "
            "the SLI query was changed on 2027-04-10 (E-402). Gap G-07.",
            "High for the window read; the change was read in the query, not in a week of data after it.",
            "A wave of refused unlocks did not lower the SLI.",
            "Count refusals apart from good unlocks. Owner: hire platform team lead.",
            "observability, dimension `slos`",
            "Refusals are excluded from good for a week.", "F-009; G-07.")


def f009(status, date):
    finding("F-009", "Unlock retries cannot be counted per attempt", status, date, "query", "agent",
            "P2, because a rider's retried unlock reads as several independent unlocks",
            "Function J1.2, unlock a bike: of 20 riders with more than one unlock in a minute on 2027-04-06, none shared "
            "an id across the attempts (E-404).",
            "Medium: one day read by this stage; other days not read.",
            "A failing unlock retried three times reads as three unlocks, and the failure rate is understated.",
            "Add an attempt id to unlock requests. Owner: hire platform team lead.",
            "observability, dimension `correlation`",
            "Retries of one unlock in the stage environment share one attempt id.", "F-008.")


# --- the history -------------------------------------------------------------------------------


def c01_start():
    STATE.update({
        "scope": {"decision_ref": "D-01", "access_granted_on": D("2027-03-03")},
        "stages": [{"number": n, "status": "not_started", "reviews": []} for n in range(1, 7)],
        "questions": [],
    })
    decide("D-01", "Scope: journeys J1 (hire a bike) and J2 (top up the wallet), production, read-only", "sponsor", "2027-03-01")
    decide("D-02", "Data handling on the agent route: read-only access, the provider the sponsor approved, no client data in prompts beyond the evidence", "sponsor", "2027-03-02")
    write("facts.md", """
# Facts ledger (fictional)

| Id | Fact | Source | Status | Date |
|---|---|---|---|---|
| O-01 | A hire holds a deposit on the rider's card at unlock and charges the fare at the end | kickoff call, product owner | confirmed | 2027-03-01 |
| O-02 | One payment provider handles deposits, fares and top-ups | kickoff call, product owner | confirmed | 2027-03-01 |
""")
    write("README.md", """
# Tallowmere Bike Hire — observability assessment (fictional)

The engagement repository of a fictional city bike hire service. Stage files are in
`assessment/`; the facts ledger and the decision register are at the root.
""")
    save_questions()
    commit("2027-03-01", "Start: scope, data handling, registers")


def c02_stage1_draft():
    draft(1, "handed_over")
    write(f"{W}/inventory.md", """
# Stage 1 inventory (fictional)

| Id | Object | Kind | Where |
|---|---|---|---|
| L-01 | hire-api | service | repository `hire-api` |
| L-02 | wallet-api | service | repository `wallet-api` |
| L-03 | Alert rules, 3 | monitoring | `exports/alerts-2027-03-07.yml` |
| L-04 | Hire dashboard | monitoring | `exports/dashboards-2027-03-07.yml` |
""")
    write(f"{W}/scan.md", """
# Stage 1 code scan (fictional)

Project: Tallowmere Bike Hire · Repositories: `hire-api` at `4c1d2e9`, `wallet-api` at `7b30f11`

## Result

Both services answer errors in the body for some outcomes; one provider client maps a timeout to
a decline. Three alert rules: two on 5xx per service, one on failed top-ups.

## Evidence catalog

| Id | Kind | Source | Query or path | Purpose | Window | Result | Limits |
|---|---|---|---|---|---|---|---|
| E-101 | code read | hire-api | `src/docks/nearby.ts` | how nearby docks are answered | commit `4c1d2e9` | answers from a 60-second cache; a cache hit is logged as a request | one repository |
| E-102 | code read | hire-api | `src/hires/unlock.ts` | what a deposit-hold timeout returns | commit `4c1d2e9` | a provider timeout is mapped to `CARD_DECLINED` | the provider client only |
| E-103 | export | monitoring tool | `exports/alerts-2027-03-07.yml` | which alert rules exist | 2027-03-07 | 3 rules: two on 5xx per service, one on failed top-ups | one folder exported |
| E-104 | export | monitoring tool | `exports/dashboards-2027-03-07.yml` | what the hire dashboard counts | 2027-03-07 | counts unlock requests, not completed hires | one dashboard |
| E-105 | code read | wallet-api | `src/topup/handler.ts` | how a failed top-up is answered | commit `7b30f11` | HTTP 200 with `status: failed` in the body | one handler |
""")
    write(f"{W}/exports/alerts-2027-03-07.yml", """
# Alert rules export, 2027-03-07 (fictional)
rules:
  - {name: hire-api-5xx, expr: "rate(http_5xx{service=hire-api}) > 0.02", notify: hire-oncall}
  - {name: wallet-api-5xx, expr: "rate(http_5xx{service=wallet-api}) > 0.02", notify: wallet-oncall}
  - {name: wallet-topup-failures, expr: "rate(topup_failed) > 0.05", notify: wallet-oncall}
channels:
  - {name: hire-oncall, members: 4}
  - {name: wallet-oncall, members: 0}
""")
    write(f"{W}/exports/dashboards-2027-03-07.yml", """
# Dashboard export, 2027-03-07 (fictional)
dashboards:
  - {name: Hires, tiles: [{title: Unlocks, query: "count(unlock_requests)"}]}
""")
    write(f"{W}/progress/stage-1.md", """
UTC
2027-03-08
09:02 round 1 — started; gate: may start
09:03 plan — 2 steps: 1 scan, 2 exports
11:40 step 2/2 exports — done
11:45 handed over
""")
    commit("2027-03-08", "Stage 1 drafted: inventory, scan, exports")


def c03_stage1_confirmed():
    write(f"{W}/reviews/stage-1-round-1.md", "# Review stage 1, round 1\n\nThe scan and the exports read; no changes.\n")
    review(1, 1, "2027-03-10", 1.5)
    decide("D-03", "Stage 1 confirmed", LEAD, "2027-03-10")
    confirm(1, "2027-03-10", "D-03", 0)
    commit("2027-03-10", "Stage 1 confirmed (D-03)")


def c04_stage2_draft():
    draft(2, "handed_over")
    write(f"{W}/spec/observability-spec.yml", SPEC)
    write(f"{W}/stage-2-notes.md", """
# Stage 2 target model (fictional)

Journeys J1 (hire a bike: J1.1 find, J1.2 unlock, J1.3 end) and J2 (top up: J2.1). The spec is
`spec/observability-spec.yml`. Open: Q-01, the name riders use for ending a hire.
""")
    QUESTIONS.append("\nBatch: stage 2 · sent 2027-03-15 to product owner · answers by 2027-03-17\n\n" + Q_HEAD +
                     "| Q-01 | What do riders call the step that ends a hire? | stage 3 | (a) end hire · (b) return a bike · (c) another answer | stage 2 notes | | | |\n")
    save_questions()
    STATE["questions"].append({"id": "Q-01", "question": "What do riders call the step that ends a hire?",
                               "to": "product owner", "blocks": [3]})
    write(f"{W}/progress/stage-2.md", "UTC\n2027-03-15\n10:00 round 1 — started; gate: may start\n15:10 handed over\n")
    commit("2027-03-15", "Stage 2 drafted: spec; Q-01 asked")


def c05_stage2_confirmed():
    QUESTIONS[-1] = QUESTIONS[-1].replace("| stage 2 notes | | | |", "| stage 2 notes | end hire | product owner, 2027-03-17 | D-04 |")
    save_questions()
    decide("D-04", "Q-01: the step is called end hire", "product owner", "2027-03-17")
    answer("Q-01", "D-04", "product owner")
    write(f"{W}/reviews/stage-2-round-1.md", "# Review stage 2, round 1\n\nFunction names as Q-01 answered.\n")
    review(2, 1, "2027-03-18", 2.0)
    decide("D-05", "Stage 2 confirmed", LEAD, "2027-03-18")
    confirm(2, "2027-03-18", "D-05", 0.5)
    commit("2027-03-18", "Stage 2 confirmed (D-05); Q-01 answered (D-04)")


GAP_ROWS = """\
| G-01 | J1.2 unlock a bike | A deposit-hold timeout is returned as a card decline | E-102, E-301 |
| G-02 | J1.2 unlock a bike | Unlock spans carry no `hire_id` | E-302 |
| G-03 | J1.3 end a hire | No alert reads the end-hire outcome; failed fare charges are in the logs only | E-303, E-304 |
| G-04 | J1.3 end a hire | End-hire spans are not tied to the hire; a retried charge starts a new trace | E-305, E-306 |
| G-05 | J1.1 find a bike | The latency SLI reads a metric that includes cache hits | E-101, E-307 |
| G-06 | J2.1 top up | The top-up failure alert routes to a channel with no members | E-105, E-308 |
| G-07 | J1.2 unlock a bike | Unlock refusals are counted as good in the unlock SLI | E-309 |
| G-08 | J2.1 top up | A burst of top-up retries is not alerted | E-310 |
"""
GAP_ROW_9 = "| G-09 | J1.3 end a hire | A hire the dock ends with no fare charged is not counted as failed (Q-02, D-07) | E-311 |\n"

CATALOG_3 = """\
| E-301 | query | trace store | `hire.unlock` spans with outcome declined, by reason | why unlocks are declined | 2027-03-15 to 03-21 | 6 % of declines are provider timeouts | one provider |
| E-302 | query | trace store | `hire.unlock` spans, attribute `hire_id` | whether an unlock can be tied to its hire | 2027-03-18, 10 spans | none carries `hire_id` | a sample of one day |
| E-303 | query | monitoring tool, alert rules | rules whose expression reads `hire.end` | which alerts read the end-hire outcome | rules as of 2027-03-21 | none | rules added later not read |
| E-304 | query | log store | `fare_charge` events with result failed | how often a fare charge fails | 2027-03-15 to 03-21 | 41 failed charges, none paged | one log index |
| E-305 | query | trace store | `hire.end` spans, attribute `hire_id` | whether an end-hire span names its hire | 2027-03-19, 10 spans | 7 of 10 carry no `hire_id` | a sample of one day |
| E-306 | code read | hire-api | `src/hires/end.ts:88` | how a fare charge is retried | commit `4c1d2e9` | a retry starts a new trace | one code path |
| E-307 | query | metrics | `nearby_latency_seconds` p95, with its labels | what the latency SLI reads | 2027-03-15 to 03-21 | p95 120 ms; cache hits included | the SLI query itself not read |
| E-308 | export | monitoring tool | `exports/alerts-2027-03-07.yml`, rule `wallet-topup-failures` | where the top-up alert goes | 2027-03-07 | routes to `wallet-oncall`, 0 members | the export only |
| E-309 | query | log store | unlock SLI good events joined to unlock outcomes | what the unlock SLI counts as good | 2027-03-15 to 03-21 | 3 % of good events are refusals | one log index |
| E-310 | query | metrics | `topup_requests` by attempt, per minute | whether top-up retries are seen | 2027-03-18 | a burst of 4,000 retries in 6 minutes, no alert | one day |
"""
CATALOG_3_ROW_11 = "| E-311 | query | log store | hires ended by the dock with no `fare_charge` event | how many hires end without a fare | 2027-03-15 to 03-21 | 112 hires | one log index |\n"


def gap(rework):
    rows = GAP_ROWS + (GAP_ROW_9 if rework else "")
    cat = CATALOG_3 + (CATALOG_3_ROW_11 if rework else "")
    write(f"{W}/stage-3-gap.md", f"""
# Stage 3 gap (fictional)

Project: Tallowmere Bike Hire · Window: production, 2027-03-15 to 03-21 (UTC)

## 1. Result

No hire or top-up outcome is alerted on today. A deposit-hold timeout reads as a card decline;
failed fare charges are seen only in the logs; the only top-up alert notifies nobody.

## 3. Main results

| Id | Function or signal | Gap | Evidence |
|---|---|---|---|
{rows}
## Evidence catalog

| Id | Kind | Source | Query or path | Purpose | Window | Result | Limits |
|---|---|---|---|---|---|---|---|
{cat}""")


def c06_stage3_draft():
    draft(3, "handed_over")
    gap(rework=False)
    QUESTIONS.append("\nBatch: stage 3 · sent 2027-03-22 to hire service owner, wallet product owner · answers by 2027-03-29\n\n" + Q_HEAD +
                     "| Q-02 | Does a hire the dock ends on its own, with no fare charged, count as a failed end hire? | stage 4 | (a) yes · (b) no, it is a refund case · (c) another answer | E-304 | | | |\n"
                     "| Q-03 | Who owns the top-up failure alert? | stage 6 | (a) the wallet team · (b) the platform rota · (c) another answer | E-308 | | | |\n")
    save_questions()
    STATE["questions"] += [
        {"id": "Q-02", "question": "Does a hire the dock ends on its own, with no fare charged, count as a failed end hire?",
         "to": "hire service owner", "blocks": [4]},
        {"id": "Q-03", "question": "Who owns the top-up failure alert?", "to": "wallet product owner", "blocks": [6]},
    ]
    write(f"{W}/progress/stage-3.md", "UTC\n2027-03-22\n09:00 round 1 — started; gate: may start\n16:20 handed over\n")
    commit("2027-03-22", "Stage 3 drafted: gap; Q-02 and Q-03 asked")


def c07_stage3_confirmed():
    write(f"{W}/reviews/stage-3-round-1.md", "# Review stage 3, round 1\n\nGap results read against the catalog; no changes.\n")
    review(3, 1, "2027-03-25", 3.0)
    decide("D-06", "Stage 3 confirmed", LEAD, "2027-03-25")
    confirm(3, "2027-03-25", "D-06", 1.0)
    commit("2027-03-25", "Stage 3 confirmed (D-06)")


def c08_stage3_reopened():
    QUESTIONS[-1] = QUESTIONS[-1].replace("| E-304 | | | |", "| E-304 | yes, when no fare is charged | hire service owner, 2027-03-29 | D-07 |")
    save_questions()
    decide("D-07", "Q-02: a hire the dock ends with no fare charged is a failed end hire", "hire service owner", "2027-03-29")
    answer("Q-02", "D-07", "hire service owner")
    decide("D-08", "Stage 3 re-opened: D-07 changes what a failed end hire is; the gap is read again for J1.3", LEAD, "2027-03-30")
    reopen(3)
    commit("2027-03-30", "Q-02 answered (D-07); stage 3 re-opened (D-08)", tag="stage3-reopened")


def c09_stage3_reconfirmed():
    gap(rework=True)
    with open(os.path.join(ROOT, W, "progress/stage-3.md"), "a", encoding="utf-8", newline="\n") as fh:
        fh.write("2027-03-31\n09:00 round 2 — resumed; D-07\n12:30 handed over\n")
    write(f"{W}/reviews/stage-3-round-2.md", "# Review stage 3, round 2\n\nG-09 added from D-07; read against E-311.\n")
    review(3, 2, "2027-04-01", 1.0)
    decide("D-09", "Stage 3 confirmed again, with G-09", LEAD, "2027-04-01")
    confirm(3, "2027-04-01", "D-09", 0.5)
    commit("2027-04-01", "Stage 3 reworked and confirmed again (D-09)")


def c10_input():
    f001("assumption", "2027-04-02")
    f002("assumption", "2027-04-02")
    commit("2027-04-02", "Findings a person wrote before stage 4: F-001, F-002", tag="input")


CATALOG_4 = """\
| E-401 | query | trace store | nearby-docks errors with a trace | whether errors are traced | 2027-04-06 | 0 of 12 errors traced | one day |
| E-404 | query | log store | unlock requests per rider per minute, with request ids | whether unlock retries can be counted | 2027-04-06 | 20 riders retried; no shared id | one day |
"""
CATALOG_4_RECHECKS = """\
| E-402 | query | log store | the unlock SLI query, as of 2027-04-18 | re-check of F-008 | 2027-04-18 | refusals excluded since 2027-04-10 | the query, not a week of data |
| E-403 | query | metrics | the nearby-docks SLI query in force 2027-03-15 to 03-21 (its revision of 2027-02-01), re-run over that window | re-check of F-005 | 2027-03-15 to 03-21, read 2027-04-18 | the SLI filtered `cache="hit"` throughout the window; re-run, it equals the origin p95 | the query's revision history as the tool keeps it |
"""


def notes4(rechecks, counts="two P1 (F-001, F-003), six P2, one P3"):
    write(f"{W}/stage-4-notes.md", f"""
# Stage 4 findings (fictional)

Project: Tallowmere Bike Hire · Inputs: spec and gap confirmed with D-09

## 1. Result

Nine findings: {counts}. The two that matter most: a deposit-hold
timeout is shown as a card decline, and failed fare charges page nobody.

## Evidence catalog

| Id | Kind | Source | Query or path | Purpose | Window | Result | Limits |
|---|---|---|---|---|---|---|---|
{CATALOG_4}{CATALOG_4_RECHECKS if rechecks else ""}
## Facts proposed

| Id | Fact | Source | Status |
|---|---|---|---|
| O-03 | Unlock retries carry no shared id | E-404 | assumption |

## Could not evidence

| Claim | What is missing | Who can provide it |
|---|---|---|
| The wallet channel is read another way | the chat bridge configuration | wallet team lead |
""")


def c11_stage4_draft():
    draft(4)
    f003("assumption", "2027-04-08")
    f004("assumption", "2027-04-08", sev="P1")
    f005("assumption", "2027-04-08", bounded=False)
    f006("assumption", "2027-04-08")
    f007("assumption", "2027-04-08")
    f008("assumption", "2027-04-08")
    f009("assumption", "2027-04-08")
    notes4(rechecks=False, counts="three P1 (F-001, F-003, F-004), five P2, one P3")
    write(f"{W}/progress/stage-4.md", "UTC\n2027-04-08\n08:30 round 1 — started; gate: may start\n"
          "08:31 plan — 3 steps: 1 read findings, 2 chain per function, 3 recordcheck\n16:00 step 2/3 — done\n")
    commit("2027-04-08", "Stage 4 drafted: F-003 to F-009", tag="stage4-draft")


def c12_stage4_handed_over():
    draft(4, "handed_over")
    QUESTIONS.append("\nBatch: stage 4 · sent 2027-04-09 to hire service owner · answers by 2027-04-16\n\n" + Q_HEAD +
                     "| Q-04 | Over which window should the unlock SLI be read? | stage 5 | (a) 28 days · (b) 7 days · (c) another answer | E-309 | | | |\n")
    save_questions()
    STATE["questions"].append({"id": "Q-04", "question": "Over which window should the unlock SLI be read?",
                               "to": "hire service owner", "blocks": [5]})
    with open(os.path.join(ROOT, W, "progress/stage-4.md"), "a", encoding="utf-8", newline="\n") as fh:
        fh.write("2027-04-09\n09:10 step 3/3 recordcheck — done\n09:15 handed over\n")
    commit("2027-04-09", "Stage 4 handed over; Q-04 asked")


def c13_stage4_returned():
    write(f"{W}/reviews/stage-4-round-1.md", """
# Review stage 4, round 1

## Finding outcomes (stage 4)

| Finding | Outcome | Note |
|---|---|---|
| F-003 | unchanged | |
| F-004 | severity_changed | P1 to P2: diagnosis is slower, detection is not lost |
| F-005 | bounded | window added |
| F-006 | unchanged | |
| F-007 | unchanged | |
| F-008 | unchanged | |
| F-009 | unchanged | |
""")
    review(4, 1, "2027-04-12", 4.0)
    stage(4)["status"] = "returned"
    commit("2027-04-12", "Stage 4 returned after review round 1", tag="stage4-returned")


def c14_stage4_reworked():
    f004("assumption", "2027-04-14")
    f005("assumption", "2027-04-14")
    stage(4)["status"] = "handed_over"
    with open(os.path.join(ROOT, W, "progress/stage-4.md"), "a", encoding="utf-8", newline="\n") as fh:
        fh.write("2027-04-14\n10:00 round 2 — resumed; review round 1\n11:20 handed over\n")
    commit("2027-04-14", "Stage 4 reworked (F-004, F-005) and handed over", tag="stage4-handed-over")


VERDICTS = [
    ("F-001", "Hold timeout shown as decline, 2027-03-15 to 03-21", "E-301: reproduced", "confirmed"),
    ("F-002", "Failed top-up answered 200, `wallet-api` at `7b30f11`", "E-105: reproduced", "confirmed"),
    ("F-003", "Failed fare charges page nobody, 2027-03-15 to 03-21", "E-304: reproduced", "confirmed"),
    ("F-004", "End-hire spans without `hire_id`, 2027-03-15 to 03-21", "E-305: reproduced", "confirmed"),
    ("F-005", "Latency SLI read from cache hits, 2027-03-15 to 03-21", "E-403: the SLI in force in the window filtered cache hits", "refuted"),
    ("F-006", "Top-up alert routes to an empty channel", "E-308: reproduced in the export", "disputed"),
    ("F-007", "Nearby-docks errors not traced, 2027-04-06", "E-401: not re-run, traces expired", "inconclusive"),
    ("F-008", "Unlock refusals counted good, 2027-03-15 to 03-21", "E-402: fixed on 2027-04-10", "resolved"),
    ("F-009", "Unlock retries share no id, 2027-04-06", "E-404: reproduced", "confirmed"),
]


def c15_verdicts():
    rows = "".join(f"| {f} | {claim} | {chk} | {v} | {v} | hire service owner, 2027-04-20 | D-10 |\n"
                   for f, claim, chk, v in VERDICTS)
    QUESTIONS.append("\n## Verdict batch (after stage 4)\n\n"
                     "| Finding | The claim, in one line, with its window | Re-check | Reading (a recommendation) | Verdict | Decided by, date | Decision |\n"
                     "|---|---|---|---|---|---|---|\n" + rows +
                     "\nF-006 is disputed: the wallet team reads the channel through a chat bridge the export does not show.\n")
    save_questions()
    decide("D-10", "Verdict batch 1: F-001 to F-009 as the batch records", "hire service owner", "2027-04-20")
    for fn, (_, _, _, v) in zip((f001, f002, f003, f004, f005, f006, f007, f008, f009), VERDICTS):
        fn(v, "2027-04-20")
    notes4(rechecks=True)
    write(f"{W}/reviews/stage-4-round-2.md", """
# Review stage 4, round 2

## Finding outcomes (stage 4)

| Finding | Outcome | Note |
|---|---|---|
| F-004 | unchanged | |
| F-005 | unchanged | refuted by the owner (E-403) |

## Re-checks

| Evidence | Result | How |
|---|---|---|
| E-402 | reproduced | query read in the tool |
| E-403 | not reproduced | the SLI in force 2027-03-15 to 03-21 filtered cache hits |
""")
    review(4, 2, "2027-04-20", 2.5)
    commit("2027-04-20", "Verdict batch recorded (D-10); review round 2")


def c16_reference():
    decide("D-11", "Stage 4 confirmed", LEAD, "2027-04-21")
    confirm(4, "2027-04-21", "D-11", 2.0)
    commit("2027-04-21", "Stage 4 confirmed (D-11)", tag="reference")


def c17_stage4_reopened():
    decide("D-12", "Stage 4 re-opened: the window in F-004 names the wrong week", LEAD, "2027-04-28")
    reopen(4)
    commit("2027-04-28", "Stage 4 re-opened (D-12)", tag="stage4-reopened")


def c18_stage4_reconfirmed():
    f004("confirmed", "2027-04-20", window="2027-03-19, one day")
    write(f"{W}/reviews/stage-4-round-3.md", "# Review stage 4, round 3\n\nF-004: the window corrected to the day sampled.\n")
    review(4, 3, "2027-04-30", 0.5)
    decide("D-13", "Stage 4 confirmed again, F-004 corrected", LEAD, "2027-04-30")
    confirm(4, "2027-04-30", "D-13", 0.5)
    commit("2027-04-30", "F-004 window corrected; stage 4 confirmed again (D-13)", tag="reconfirmed")


def c19_leave():
    global LEAVE
    LEAVE = """
Leave D-14, as the sponsor gave it in writing (the fields of a replay's retention record):

- Purpose: replay stage 4 to compare the harness the engagement used with a newer one.
- Store: `/srv/replay-store/tallowmere`, encrypted, the engagement team only.
- Processing environment: an isolated runner with no client credentials; model provider: the
  provider approved in D-02.
- Who may run a replay: the engagement lead.
- Data categories: evidence exports, the scan report, findings, transcripts.
- Delete by: 2027-08-31 (inclusive, UTC).
- Deletion: the lead deletes the store and every workspace; the provider's copies under its terms.
"""
    decide("D-14", "Leave for a replay of stage 4, with the fields below", "sponsor", "2027-05-10")
    commit("2027-05-10", "Leave for a replay of stage 4 (D-14)", tag="leave")


def c20_withdrawal():
    git("checkout", "-q", "-b", "withdrawal")
    decide("D-15", "The leave of D-14 is withdrawn; replay data to be deleted", "sponsor", "2027-06-01")
    commit("2027-06-01", "Leave withdrawn (D-15)", tag="withdrawn")
    git("checkout", "-q", "main")


SPEC = """\
# Tallowmere Bike Hire (fictional): the target model. Lint: tools/speclint.py
spec:
  name: Tallowmere Bike Hire
  version: "stage 2 (D-05)"

glossary:
  - {term: Hire a bike, names: J1, means: "from finding a bike to the fare charged"}
  - {term: Find a bike, names: J1.1, means: "list the docks near the rider with bikes free"}
  - {term: Unlock a bike, names: J1.2, means: "hold the deposit and release the bike"}
  - {term: End a hire, names: J1.3, means: "charge the fare and release the deposit"}
  - {term: Top up the wallet, names: J2, means: "credit the rider's wallet"}
  - {term: Top up, names: J2.1, means: "one top-up request"}

journeys:
  - id: J1
    name: Hire a bike
    success: A hire started, ended and charged
    functions:
      - {id: J1.1, name: Find a bike, route: GET /api/docks/nearby, success: Docks with bikes listed, requirement: kickoff call}
      - {id: J1.2, name: Unlock a bike, route: POST /api/hires, success: Deposit held and bike unlocked, requirement: kickoff call}
      - {id: J1.3, name: End a hire, route: POST /api/hires/end, success: Fare charged and deposit released, requirement: kickoff call}
  - id: J2
    name: Top up the wallet
    success: Wallet credited
    functions:
      - {id: J2.1, name: Top up, route: POST /api/wallet/topups, success: Wallet credited, requirement: kickoff call}

taxonomy:
  - {function: J1.2, code: CARD_DECLINED, context: reason card, http: "402", class: expected, customer_sees: Card declined, user_impact: blocked}
  - {function: J1.2, code: PROVIDER_TIMEOUT, http: "504", class: failure, customer_sees: Try again, user_impact: blocked}
  - {function: J1.3, code: FARE_CHARGE_FAILED, http: "502", class: failure, customer_sees: Nothing, user_impact: unaffected}
  - {function: J2.1, code: TOPUP_FAILED, http: "502", class: failure, customer_sees: Top-up failed, user_impact: blocked}

signals:
  - {function: J1.1, name: hire.nearby.result, emitted_by: hire-api, attributes: [outcome, cache], state: to_build}
  - {function: J1.2, name: hire.unlock.result, emitted_by: hire-api, attributes: [hire_id, attempt_id, outcome, error_class], state: to_build}
  - {function: J1.3, name: hire.end.result, emitted_by: hire-api, attributes: [hire_id, outcome, error_class], state: to_build}
  - {function: J2.1, name: wallet.topup.result, emitted_by: wallet-api, attributes: [topup_id, outcome, error_class], state: to_build}

slos:
  - id: SLO-unlock
    subject: J1.2
    good: unlocked
    valid: unlocked + failed + ambiguous + unknown
    bad: [failed, ambiguous, unknown]
    expected_refusals: {treatment: excluded, reason: the rider's card, not our service}
    traffic: real users
    target: 99.0
    window: 28d
    owner: Hire service owner
    status: proposed
"""


# === SRE and the combined format (story 5.5) ===================================================
#
# Two more engagements of the same company, built by the same code: `--engagement sre`, the SRE
# type alone, and `--engagement combined`, the observability engagement above up to its stage 4
# confirmation (`reference`), then the SRE type set up in sequence. The SRE stages are one set of
# functions for both; the ids a combined engagement shares (findings, questions, decisions) and
# the evidence blocks continue there from the observability type's highest, so SRE text names
# ids with tokens: @e1.N, @e3.N, @e4.N for the evidence of SRE stages 1, 3 and 4, @f.N for the
# SRE findings (N from 3: F-001 and F-002 are the SRE engagement's supplied findings). Decision
# and question ids are taken in order, as the register and the questions grow. Paths are the
# kit's (tools/agent/setup.md, "Artifact paths"; the SRE stage prompts): the SRE state file and
# stage files in `assessment/sre/`, findings and owner questions shared in `assessment/`.

SW = f"{W}/sre"             # the SRE type folder
SRE_HARNESS = "0.23.0"
OFF = {"e1": 0, "e3": 0, "e4": 0, "f": 0}
DID: dict = {}              # decision ids by key
QID: dict = {}              # question ids by key
COMBINED = False


def X(text):
    """Expand the SRE id tokens for this engagement."""
    def one(m):
        kind, n = m.group(1), int(m.group(2))
        if kind == "f":
            return f"F-{n + OFF['f']:03d}"
        return f"E-{ {'e1': 100, 'e3': 300, 'e4': 400}[kind] + n + OFF[kind]}"
    return re.sub(r"@(e1|e3|e4|f)\.(\d+)", one, text)


SRE_HEAD = """\
# Tallowmere Bike Hire (fictional): SRE engagement state. Skeleton and rules:
# templates/engagement-state.yml in the kit. Built by tools/tests/fixtures/replay/build.py.
"""


def save_sre_state():
    write(f"{SW}/engagement-state.yml",
          SRE_HEAD + "\n" + yaml.safe_dump(SRE, sort_keys=False, default_flow_style=False, width=100))


def dec(key, text, by, date):
    """Record the next decision of the shared register under KEY; returns its id."""
    i = f"D-{len(REGISTER) + 1:02d}"
    DID[key] = i
    decide(i, text, by, date)
    return i


def ask(key, st, question, to, blocks):
    """The next question of the shared Q- sequence, into the state ST; returns its id."""
    ids = [q["id"] for q in STATE.get("questions", []) + SRE.get("questions", [])]
    i = f"Q-{max([int(x[2:]) for x in ids] or [0]) + 1:02d}"
    QID[key] = i
    st["questions"].append({"id": i, "question": question, "to": to, "blocks": blocks})
    return i


def log(rel, text):
    with open(os.path.join(ROOT, rel), "a", encoding="utf-8", newline="\n") as fh:
        fh.write(text)


# --- SRE stage 1 --------------------------------------------------------------------------------

SRE_CATALOG_1 = """\
| @e1.1 | export | service registry | `sre/exports/services-2027-05-05.csv` | which services exist, their owners and paging routes | at 2027-05-05 | 5 services; `rider-notifications` has no paging route | the registry only |
| @e1.2 | code read | infrastructure as code | `infra/hires-db.tf` | how the hires database is deployed and backed up | commit `a41b9e0` | one primary and one replica in a second zone; a nightly backup | one module |
| @e1.3 | export | incident tracker | `sre/exports/incidents-2027-05-05.csv` | incidents per service, with severity, times, how each was detected and its recorded cause | 2026-11-01 to 2027-04-30 | 6 incidents; 3 with no severity | one tracker project |
| @e1.4 | export | delivery pipeline | `sre/exports/deploys-2027-05-05.csv` | deploys and how they ran | 2027-04-03 to 2027-04-30 | 8 deploys; no failed flag | one pipeline |
| @e1.5 | export | backup console | `sre/exports/backups-2027-05-05.csv` | backup runs and the last restore | 2027-02-01 to 2027-05-03 | 90 of 92 runs succeeded; last restore 2026-11-02 | the console's history |
| @e1.6 | export | paging tool | `sre/exports/pages-2027-05-05.csv` | pages per shift, with their route | 2027-04-03 to 2027-04-30 | 5 pages, all on the route `hardware-oncall`, all between 23:00 and 05:00 | one paging account |
"""


def sre_catalogue(tiers):
    t = tiers
    write(f"{SW}/service-catalogue.md", X(f"""
# Service catalogue (fictional)

Tallowmere Bike Hire, in the kit's template (`sre/templates/service-catalogue.md`). Stage 1
drafted the rows; {"stage 2 set the tiers." if t[0] != "proposed: 1" else "the tiers stay proposed for stage 2."}

| ID | Service | Tier | Owner | Upstream | Downstream | Deploy target | Source | Status |
|---|---|---|---|---|---|---|---|---|
| S-01 | `hire-api` | {t[0]} | Hire platform team | S-03, S-04, S-05 | riders' app | production cluster | registry export @e1.1 | confirmed |
| S-02 | `wallet-api` | {t[0]} | Wallet team | payment provider | riders' app | production cluster | registry export @e1.1 | confirmed |
| S-03 | `dock-gateway` | {t[0]} | Hardware team | the docks | S-01 | production cluster | registry export @e1.1 | confirmed |
| S-04 | hires database | {t[0]} | Platform team | — | S-01 | managed database service, one replica in a second zone | infrastructure as code @e1.2; backup history @e1.5 | confirmed |
| S-05 | `rider-notifications` | {t[1]} | Hire platform team | message provider | S-01 | production cluster | registry export @e1.1; no paging route | differs |

**Checks before the stage is handed over**
- Every tier-1 service has an owner and a paging route: yes for S-01 to S-04 (@e1.1, @e1.6).
- Each dependency of a tier-1 service has a tier: `hire-api` waits on `rider-notifications`
  during unlock; it is tier 2.
"""))


def sre_stage1_draft():
    draft(1, "handed_over", SRE)
    write(f"{SW}/inventory.md", X(f"""
# SRE stage 1 inventory (fictional)

Project: Tallowmere Bike Hire · Scope: the services of journeys J1 and J2, production

## 1. Result

Five services, one data store among them; nine objects, eight confirmed, one differs:
`rider-notifications` has no paging route. Change failure rate cannot be measured from the
deploy export (B-05). A restore of the hires database is not on record in the last six months.

## Live verification

| Id | Class | Object | Status | Evidence |
|---|---|---|---|---|
| L-01 | Services | `hire-api` | confirmed | @e1.1 |
| L-02 | Services | `wallet-api` | confirmed | @e1.1 |
| L-03 | Services | `dock-gateway` | confirmed | @e1.1 |
| L-04 | Data stores | hires database | confirmed | @e1.2 |
| L-05 | Services | `rider-notifications` | differs: no paging route | @e1.1 |
| L-06 | Deploys | the delivery pipeline | confirmed | @e1.4 |
| L-07 | Backups | nightly backup of the hires database | confirmed | @e1.5 |
| L-08 | Incidents | the incident tracker project | confirmed | @e1.3 |
| L-09 | Pages | the paging account | confirmed | @e1.6 |

Confirmed 8, differs 1, not found 0, not verifiable 0: 9 rows.

## Evidence catalog

| Id | Kind | Source | Query or path | Purpose | Window | Result | Limits |
|---|---|---|---|---|---|---|---|
{SRE_CATALOG_1}"""))
    sre_catalogue(("proposed: 1", "proposed: 2"))
    write(f"{SW}/baseline.md", X("""
# SRE stage 1 baseline (fictional)

The numbers `tools/baseline.py` prints on the exports, with the `B-` ids added. Clock: UTC.

## Incidents, deploys, pages

Sources: `sre/exports/incidents-2027-05-05.csv`, `sre/exports/deploys-2027-05-05.csv`,
`sre/exports/pages-2027-05-05.csv`.

| ID | Number | Value | n | Method | Window |
|---|---|---|---|---|---|
| B-01 | Incidents, severity critical | 1 | 6 | count of rows with this severity | 2026-11-14 to 2027-04-18 (from data) |
| B-02 | Incidents, no severity recorded | 3 | 6 | count of rows with an empty severity | 2026-11-14 to 2027-04-18 (from data) |
| B-03 | Time to recover, median | 70 min | 6 of 6 | nearest-rank median of recovered − started | 2026-11-14 to 2027-04-18 (from data) |
| B-04 | Deployment frequency | 2.0 per week | 8 | deploys ÷ 28 days in the window × 7 | 2027-04-03 to 2027-04-30 (from data) |
| B-05 | Change failure rate | *not measured*: the deploy export has no failed flag (@e1.4) | 8 | — | 2027-04-03 to 2027-04-30 |
| B-06 | Pages per shift, mean | 0.09 | 5 | pages ÷ 56 shifts overlapping the window | 2027-04-03 to 2027-04-30 (from data) |

## Counted from other exports

| ID | Number | Value | n | Method | Window | Source |
|---|---|---|---|---|---|---|
| B-07 | Restore tested | 0% (0 of 1) | 1 | tier-1 data stores with a restore record in the window ÷ tier-1 data stores | 2026-11-05 to 2027-05-04 | Backup console, @e1.5: the last restore is dated 2026-11-02 |
| B-08 | Backup success, hires database | 97.8% (90 of 92) | 92 | successful backup runs ÷ scheduled runs | 2027-02-01 to 2027-05-03 | Backup console, @e1.5 |
"""))
    write(f"{SW}/exports/services-2027-05-05.csv", """\
service,owner,paging_route
hire-api,Hire platform team,hire-oncall
wallet-api,Wallet team,wallet-oncall
dock-gateway,Hardware team,hardware-oncall
hires-db,Platform team,platform-oncall
rider-notifications,Hire platform team,
""")
    write(f"{SW}/exports/incidents-2027-05-05.csv", """\
id,service,severity,class,started,detected,recovered,detected_by,cause
INC-201,dock-gateway,,outage,2026-11-14T07:10Z,2026-11-14T07:40Z,2026-11-14T08:30Z,rider report,
INC-202,hire-api,critical,outage,2026-12-02T18:05Z,2026-12-02T18:09Z,2026-12-02T18:50Z,alert hire-api-5xx,database failover
INC-203,dock-gateway,,outage,2027-01-09T06:55Z,2027-01-09T07:20Z,2027-01-09T08:05Z,rider report,
INC-204,wallet-api,major,outage,2027-02-11T12:00Z,2027-02-11T12:06Z,2027-02-11T13:10Z,alert wallet-api-5xx,provider timeout
INC-205,dock-gateway,major,outage,2027-03-20T08:15Z,2027-03-20T08:24Z,2027-03-20T09:25Z,alert dock-gateway-errors,dock firmware update
INC-206,dock-gateway,,data,2027-04-18T06:30Z,2027-04-18T07:10Z,2027-04-18T07:40Z,rider report,
""")
    write(f"{SW}/exports/deploys-2027-05-05.csv", """\
id,service,committed,deployed,strategy
DEP-301,hire-api,2027-04-03T10:00Z,2027-04-05T09:00Z,rolling
DEP-302,wallet-api,2027-04-06T15:00Z,2027-04-08T09:30Z,rolling
DEP-303,hire-api,2027-04-09T11:00Z,2027-04-12T09:00Z,rolling
DEP-304,dock-gateway,2027-04-13T16:00Z,2027-04-15T10:00Z,rolling
DEP-305,hire-api,2027-04-16T09:00Z,2027-04-19T09:00Z,rolling
DEP-306,wallet-api,2027-04-20T14:00Z,2027-04-22T09:00Z,rolling
DEP-307,hire-api,2027-04-23T10:00Z,2027-04-26T09:00Z,rolling
DEP-308,dock-gateway,2027-04-27T12:00Z,2027-04-29T10:00Z,rolling
""")
    write(f"{SW}/exports/pages-2027-05-05.csv", """\
id,service,route,paged_at
PG-01,dock-gateway,hardware-oncall,2027-04-04T02:10Z
PG-02,dock-gateway,hardware-oncall,2027-04-11T03:40Z
PG-03,dock-gateway,hardware-oncall,2027-04-15T23:05Z
PG-04,dock-gateway,hardware-oncall,2027-04-22T04:20Z
PG-05,dock-gateway,hardware-oncall,2027-04-29T01:55Z
""")
    write(f"{SW}/exports/backups-2027-05-05.csv", """\
job,store,runs,succeeded,failed,last_restore
hires-db-nightly,hires-db,92,90,2,2026-11-02
""")
    write(f"{SW}/progress/stage-1.md", "UTC\n2027-05-07\n09:00 round 1 — started; gate: may start\n"
          "09:02 plan — 3 steps: 1 exports, 2 catalogue, 3 baseline\n16:30 handed over\n")
    commit("2027-05-07", "SRE stage 1 drafted: inventory, catalogue, baseline, exports")


def sre_stage1_confirmed():
    write(f"{SW}/reviews/stage-1-round-1.md", "# Review SRE stage 1, round 1\n\nThe exports, the catalogue and the baseline read; no changes.\n")
    review(1, 1, "2027-05-10", 1.5, SRE)
    confirm(1, "2027-05-10", dec("sre1", "SRE stage 1 confirmed", LEAD, "2027-05-10"), 0, SRE)
    commit("2027-05-10", f"SRE stage 1 confirmed ({DID['sre1']})")


# --- SRE stage 2 --------------------------------------------------------------------------------

def sre_targets(agreed):
    d = DID.get("qa", "")
    a = (lambda: f"agreed | {d} | ") if agreed else (lambda: "| | ")
    status = "`confirmed`" if agreed else "`proposed`"
    write(f"{SW}/targets/reliability-targets.md", f"""
# Reliability targets (fictional)

Tallowmere Bike Hire, in the kit's template (`sre/templates/reliability-targets.md`).

## Defaults

| ID | Applies to | Kind | Value | Premise | Default or agreed | Decision | Owner | Status |
|---|---|---|---|---|---|---|---|---|
| T-01 | tier 1 | on-call limit | at most two incidents per 12-hour shift | | default, to confirm | | On-call lead | `proposed` |

## Targets

| ID | Applies to | Kind | Value | Premise | Default or agreed | Decision | Owner | Status |
|---|---|---|---|---|---|---|---|---|
| T-02 | S-01 | SLO | 99.5% of unlocks over 28 days | | {a()}Hire service owner | {status} |
| T-03 | S-04 | RTO | 1 hour | | {a()}Platform technical owner | {status} |
| T-04 | S-04 | RPO | 15 minutes of data | | {a()}Platform technical owner | {status} |
| T-05 | tier 1: services | rollout policy | canary to 10% of traffic with an automatic halt; rollback within 15 minutes | | {a()}Release technical owner | {status} |
| T-06 | dimension 4 | target level | 3 | | {a()}Head of engineering | {status} |
| T-07 | dimension 2 | target level | 3 | | {a()}Head of engineering | {status} |
| T-08 | S-05 | SLO | 99% of rider notifications sent within 5 minutes, over 28 days | tier 2 | {a()}Hire service owner | {status} |
""")


def sre_stage2_draft():
    draft(2, "handed_over", SRE)
    sre_targets(agreed=False)
    write(f"{SW}/target-model.md", """
# SRE stage 2 target model (fictional)

Four tier-1 services (S-01 to S-04) and one tier-2 (S-05); the targets are in
`sre/targets/reliability-targets.md`, T-01 to T-08. The focused format: dimensions 1, 2, 4, 6
and 9. Open: the restore time and data loss of the hires database.
""")
    q = ask("qa", SRE, "What restore time and data loss must the hires database meet?", "platform technical owner", [3])
    QUESTIONS.append("\nBatch: SRE stage 2 · sent 2027-05-14 to platform technical owner · answers by 2027-05-17\n\n" + Q_HEAD +
                     f"| {q} | What restore time and data loss must the hires database meet? | SRE stage 3 | (a) 1 hour and 15 minutes · (b) 4 hours and 1 hour · (c) another answer | B-07 | | | |\n")
    save_questions()
    write(f"{SW}/progress/stage-2.md", "UTC\n2027-05-14\n10:00 round 1 — started; gate: may start\n15:40 handed over\n")
    commit("2027-05-14", f"SRE stage 2 drafted: targets, target model; {q} asked")


def sre_stage2_confirmed():
    q = QID["qa"]
    d = dec("qa", f"{q}: the hires database restores within 1 hour, losing at most 15 minutes of data", "platform technical owner", "2027-05-17")
    QUESTIONS[-1] = QUESTIONS[-1].replace("| B-07 | | | |", f"| B-07 | (a) 1 hour and 15 minutes | platform technical owner, 2027-05-17 | {d} |")
    save_questions()
    answer(q, d, "platform technical owner", SRE)
    sre_targets(agreed=True)
    write(f"{SW}/reviews/stage-2-round-1.md", f"# Review SRE stage 2, round 1\n\nTargets read with the owners; T-03 and T-04 from {d}.\n")
    review(2, 1, "2027-05-18", 2.0, SRE)
    sre_catalogue(("1, " + d, "2, " + d))
    confirm(2, "2027-05-18", dec("sre2", "SRE stage 2 confirmed", LEAD, "2027-05-18"), 0.5, SRE)
    commit("2027-05-18", f"SRE stage 2 confirmed ({DID['sre2']}); {q} answered ({d})")


# --- SRE stage 3 --------------------------------------------------------------------------------

SRE_GAP_ROWS = """\
| G-01 | S-04 | 9 Backup and disaster recovery | T-03 1 hour, T-04 15 minutes | Backups run; the last restore is dated 2026-11-02 and took 2 h 10 min | B-07, B-08; @e1.5, @e3.1 | partial |
| G-02 | dimension-wide | 6 Change safety | T-05 | A release rolls to every instance with no halt; rollback is a manual redeploy; change failure rate not measured | B-05; @e1.4, @e3.2 | absent |
| G-03 | S-03 | 4 Incidents and learning | T-06: level 3 | 3 of 4 incidents carry no severity | B-02; @e1.3, @e3.3 | partial |
| G-04 | S-02 | 2 SLOs and error budgets | T-07: level 3 | No SLO defined | @e3.4 | absent |
| G-05 | S-05 | 1 Service catalogue and criticality | tier 2 under a tier-1 path | `hire-api` waits on it during unlock with no timeout; no paging route | @e1.1, @e3.5 | absent |
| G-06 | S-01 | 2 SLOs and error budgets | T-02 | The SLI is defined and has had no data since 2027-04-12 | @e3.6 | partial |
| G-07 | S-04 | 9 Backup and disaster recovery | backups monitored | A failed backup notifies an email list; no page found | B-08; @e3.7 | partial |
"""

SRE_CATALOG_3 = """\
| @e3.1 | query | backup console | restore jobs of `hires-db`, last 12 months | whether a restore was tested | 2026-05-01 to 2027-05-01 | one restore, 2026-11-02, 2 h 10 min | the console's history |
| @e3.2 | config read | delivery pipeline | `pipelines/deploy.yml` | how a release is rolled out and rolled back | commit `91ce0a2` | rolling to every instance, no halt; rollback is a manual redeploy | one pipeline |
| @e3.3 | query | incident tracker | `dock-gateway` incidents by severity field | whether incidents carry a severity | 2026-11-01 to 2027-04-30 | 3 of 4 have none | one tracker project |
| @e3.4 | query | monitoring tool | SLO definitions for `wallet-api` | whether the wallet has an SLO | as of 2027-05-21 | none | one monitoring workspace |
| @e3.5 | code read | hire-api | `src/hires/unlock.ts:140` | what unlock does while notifications are slow | commit `5d2f7c1` | unlock waits on `rider-notifications` with no timeout | one code path |
| @e3.6 | query | monitoring tool | the unlock SLO's SLI query and its data | whether the unlock SLO is measured | 2027-04-01 to 2027-05-21 | defined; no data since 2027-04-12 | one SLO |
| @e3.7 | config read | backup console | notification settings of `hires-db-nightly` | whether a failed backup pages | as of 2027-05-21 | an email list; no paging route | the console's settings only |
"""


def sre_stage3_draft():
    draft(3, "handed_over", SRE)
    write(f"{SW}/stage-3-gap.md", X(f"""
# SRE stage 3 gap (fictional)

Project: Tallowmere Bike Hire · Window: production, 2026-11-01 to 2027-05-21 (UTC)

## 1. Result

No restore of the hires database within its RTO is on record; a release reaches every instance
with no halt; most `dock-gateway` incidents carry no severity; `wallet-api` has no SLO.

## Scope

The focused format: dimensions 1, 2, 4, 6 and 9. Not in scope: 3, 5, 7, 8, 10.

## Gap rows

| ID | Service | Dimension | Target | Current | Evidence | Status |
|---|---|---|---|---|---|---|
{SRE_GAP_ROWS}
Absent 3, partial 4, implemented 0: 7 rows.

## Evidence catalog

| Id | Kind | Source | Query or path | Purpose | Window | Result | Limits |
|---|---|---|---|---|---|---|---|
{SRE_CATALOG_3}"""))
    q = ask("qb", SRE, "Who owns the paging route of rider-notifications?", "head of engineering", [6])
    QUESTIONS.append("\nBatch: SRE stage 3 · sent 2027-05-24 to head of engineering · answers by 2027-05-31\n\n" + Q_HEAD +
                     X(f"| {q} | Who owns the paging route of rider-notifications? | SRE stage 6 | (a) the hire platform team · (b) the platform rota · (c) another answer | @e1.1 | | | |\n"))
    save_questions()
    write(f"{SW}/progress/stage-3.md", "UTC\n2027-05-24\n09:00 round 1 — started; gate: may start\n16:00 handed over\n")
    commit("2027-05-24", f"SRE stage 3 drafted: gap; {q} asked")


def sre_stage3_confirmed(tag=None):
    write(f"{SW}/reviews/stage-3-round-1.md", "# Review SRE stage 3, round 1\n\nA sample of gap rows read in the tools; no changes.\n")
    review(3, 1, "2027-05-27", 2.5, SRE)
    confirm(3, "2027-05-27", dec("sre3", "SRE stage 3 confirmed", LEAD, "2027-05-27"), 0.5, SRE)
    commit("2027-05-27", f"SRE stage 3 confirmed ({DID['sre3']})", tag=tag)


# --- SRE findings -------------------------------------------------------------------------------

def sfinding(n, title, status, date, source, level, sev, see, conf, matters, follows, model, closing, links):
    finding(X(f"@f.{n}") if isinstance(n, int) else n, title, status, date, source, level, sev, X(see), conf,
            matters, follows, model, closing, X(links))


def s001(status, date):
    sfinding(1, "The hires database has no restore on record within its RTO", status, date, "export, query", "tenant",
             "P1, because a tier-1 data store can stay down past its RTO with no tested way back",
             "Service S-04, hires database: 90 of 92 backups ran from 2027-02-01 to 05-03 (B-08); the last restore on "
             "record is dated 2026-11-02 and took 2 h 10 min (@e1.5, @e3.1), against an RTO of 1 hour (T-03). Gap G-01.",
             "High for the console's history; whether a restore today meets T-03 is not shown.",
             "A second loss of the primary could stop every hire for hours.",
             "A timed restore on stage, run by the client's people. Owner: platform technical owner.",
             "sre, dimension 9", "A restore of the hires database on stage, recorded, within T-03 and T-04.", "G-01.")


def s002(status, date):
    sfinding(2, "The unlock SLO has had no data since 2027-04-12", status, date, "query", "tenant",
             "P2, because the tier-1 unlock target cannot be read while its SLI is empty",
             "Service S-01, `hire-api`: the unlock SLI is defined and has had no data since 2027-04-12 (@e3.6), "
             "against T-02. Gap G-06.",
             "High for the window read; why the data stopped is not shown.",
             "An unlock outage would not spend the error budget, so no release would wait for it.",
             "Restore the SLI's data and alert on its absence. Owner: hire service owner.",
             "sre, dimension 2", "The SLI has data every day for a week.", "G-06.")


def s003(status, date):
    sfinding(3, "A bad release reaches every instance and is rolled back by hand", status, date, "config, export", "tenant",
             "P1, because a faulty release reaches every rider at once and stays until someone redeploys",
             "Dimension-wide, every tier-1 service: the pipeline rolls a release to every instance with no halt, and "
             "rollback is a manual redeploy (@e3.2); 8 deploys ran from 2027-04-03 to 04-30 (@e1.4); the change "
             "failure rate is not measured, the export has no failed flag (B-05). Gap G-02.",
             "High for the pipeline at the commit read; rollback on stage not tried.",
             "A bad change takes every hire down at once.",
             "Rollback as a tested pipeline step, then a canary with a halt (T-05). Owner: release technical owner.",
             "sre, dimension 6", "A rollback on stage within 15 minutes, recorded.", "G-02.")


def s004(status, date, window="2026-11-01 to 2027-04-30"):
    sfinding(4, "Most dock-gateway incidents carry no severity", status, date, "export, query", "tenant",
             "P2, because detection and recovery cannot be read per severity for a tier-1 service",
             f"Service S-03, `dock-gateway`: 3 of its 4 incidents from {window} carry no severity "
             "(@e1.3, @e3.3; B-02). Gap G-03.",
             "High for the tracker project read; incidents recorded elsewhere not read.",
             "The worst dock outages cannot be told from the small ones, so none is reviewed first.",
             "Make severity a required field. Owner: hardware team lead.",
             "sre, dimension 4", "Every dock-gateway incident in a month carries a severity.", "G-03.")


def s005(status, date):
    sfinding(5, "Failed hires-database backups page nobody", status, date, "config", "tenant",
             "P2, because a failed backup can go unnoticed until a restore needs it",
             "Service S-04, hires database: a failed backup notifies an email list and pages no rotation "
             "(@e3.7); 2 of 92 runs failed from 2027-02-01 to 05-03 (B-08). Gap G-07.",
             "Medium, for 2027-02-01 to 05-03: the console's settings were read, not the paging tool.",
             "A run of failed backups widens the data a restore would lose.",
             "Page the platform rota on a failed backup. Owner: platform technical owner.",
             "sre, dimension 9", "A failed backup on stage pages the platform rota.", "G-07.")


def s006(status, date):
    sfinding(6, "Unlock waits on rider-notifications with no timeout", status, date, "code path, export", "tenant",
             "P2, because a tier-2 service can stall the tier-1 unlock",
             "Service S-05, `rider-notifications`, tier 2: `hire-api` waits on it during unlock with no timeout "
             "(@e3.5), and it has no paging route (@e1.1). Gap G-05.",
             "Medium: read in the code at one commit; a timeout set elsewhere is not shown.",
             "A slow message provider can stop riders unlocking bikes.",
             "Unlock without waiting for the notification, and give the service a paging route. Owner: hire platform team lead.",
             "sre, dimension 1", "Unlock succeeds on stage while notifications are blocked.", "G-05.")


def s007(status, date):
    sfinding(7, "Unlock incidents are reported by riders before they page", status, date, "query", "agent",
             "P3, because an unlock outage is found by riders first",
             "Service S-01, `hire-api`: of 3 unlock incidents read on 2027-05-30, 2 were opened from rider "
             "complaints before any page (@e4.1).",
             "Low: one day read by this stage; the paging rules were not read.",
             "Riders meet an outage before the rota does.",
             "Alert on unlock failures before riders report them. Owner: hire platform team lead.",
             "sre, dimension 4", "The next unlock incident is opened from a page.", "G-03.")


def s008(status, date):
    sfinding(8, "Wallet-api has no SLO", status, date, "query", "tenant",
             "P2, because a tier-1 service has no target to release against",
             "Service S-02, `wallet-api`: no SLO is defined in the monitoring tool (@e3.4); one was added on "
             "2027-06-05 (@e4.2). Gap G-04.",
             "High for the workspace read; a target kept outside the tool is not shown.",
             "Wallet releases go out with no budget to stop them.",
             "Define the wallet SLO and track its budget. Owner: wallet team lead.",
             "sre, dimension 2", "The wallet SLO is measured for a week.", "G-04.")


def s009(status, date):
    sfinding(9, "Hire-api postmortem action items are overdue", status, date, "query", "agent",
             "P2, because the fix that would stop a known cause waits past its date",
             "Service S-01, `hire-api`: 5 of 7 action items from its reviews were past their due date on "
             "2027-05-30 (@e4.4).",
             "Medium: one day read by this stage; whether the items would have prevented a recurrence is not shown.",
             "The same outage can come back.",
             "Escalate overdue items monthly. Owner: hire platform team lead.",
             "sre, dimension 4", "No action item is overdue at the next monthly review.", "G-03.")


# combined only: an overlap topic, a finding with no Model line, and the two written while both
# stage 4s were drafting (ids after the SRE stage 4 drafts)

def c017(status, date):
    finding("F-017", "Every dock-gateway page in April came at night", status, date, "export", "tenant",
            "P2, because every dock-gateway alert in the window woke the rota at night",
            X("Service S-03, `dock-gateway`: all 5 of its pages from 2027-04-03 to 04-30 went to the route "
              "`hardware-oncall` between 23:00 and 05:00 UTC (@e1.6). Context, not this claim's evidence: the "
              "observability alert export of 2027-03-07 lists no dock-gateway rule (E-103)."),
            "Medium: one paging account read; who is on the route, and whether each page was actionable, is not shown.",
            "Night pages that nobody tunes wear the rota down, and a real dock outage looks like the others.",
            "Review the dock-gateway alerts for actionability and give each an owner. Owner: hardware team lead.",
            "observability, dimension `alert_quality`", "A month of dock-gateway pages, each reviewed as actionable or removed.", "G-03.")


def c018(status, date):
    finding("F-018", "No rider-notifications deploy is on record for April", status, date, "export", "tenant",
            "P3, because a service in scope has no change on record to trace a slowdown to",
            X("Service S-05, `rider-notifications`: the pipeline's export holds no deploy of it among the 8 from "
              "2027-04-03 to 04-30 (@e1.4), and the registry lists it as a service (@e1.1)."),
            "Medium: one pipeline's export read; whether it was deployed another way, or not at all, is not shown.",
            "If notifications slow unlock after a change, nothing on record names the change.",
            "Find how it is deployed and bring it into the pipeline. Owner: hire platform team lead.",
            None, "Its next deploy is in the pipeline's export.", "G-05.")


def c019(status, date):
    finding("F-019", "The one wallet incident on record was detected by its 5xx alert", status, date, "export, query", "tenant",
            "P3, because the wallet has no other signal to detect an outage by",
            X("Service S-02, `wallet-api`: its one incident from 2026-11-01 to 2027-04-30, INC-204, was detected by "
              "the alert `wallet-api-5xx`, as the export's detected_by field records (@e1.3); no SLO is defined for "
              "it (@e3.4)."),
            "Medium: one incident read; whether an outage answered with 200 would be detected is not shown.",
            "A wallet outage that does not raise 5xx answers may go undetected.",
            "Alert on the wallet's outcome, not only its status codes. Owner: wallet team lead.",
            "observability, dimension `alert_quality`", "A failed top-up on stage pages the wallet rota.", "G-04.")


def c020(status, date):
    finding("F-020", "An incident's recorded cause, a firmware update, cannot be traced to a deploy on record", status, date, "export", "tenant",
            "P3, because a change that caused an incident has no deploy record to trace it to",
            X("Service S-03, `dock-gateway`: the cause field of INC-205, on 2027-03-20, records a dock firmware update "
              "(@e1.3). The deploy export covers 2027-04-03 to 04-30 only, after INC-205, and its 8 rows have no "
              "field that names what kind of change a deploy was (@e1.4)."),
            "Low: one incident; the export cannot show a March deploy, and the firmware tool was not read, so whether firmware updates are recorded anywhere is not shown.",
            "Change failure would be understated once it is measured, if firmware updates are not recorded as deploys.",
            "Find where firmware updates are recorded, and bring them into the deploy record. Owner: hardware team lead.",
            "sre, dimension 6", "The next firmware update is in the deploy export.", "G-02.")


SRE_FINDINGS = (s003, s004, s005, s006, s007, s008, s009)

SRE_CATALOG_4 = """\
| @e4.1 | query | incident tracker | unlock incidents with their opening source | whether unlock incidents are paged first | 2027-05-30 | 2 of 3 opened from rider complaints | one day |
| @e4.4 | query | incident tracker | `hire-api` action items with due dates | whether action items close on time | 2027-05-30 | 5 of 7 overdue | one day |
"""
SRE_CATALOG_4_RECHECKS = """\
| @e4.2 | query | monitoring tool | SLO definitions for `wallet-api`, as of 2027-06-12 | re-check of @f.8 | 2027-06-12 | an SLO added on 2027-06-05 | the definition, not a week of data |
| @e4.3 | query | paging tool | routes that page on `hires-db-nightly` failures, as in force 2027-02-01 to 05-03 | re-check of @f.5 | 2027-02-01 to 2027-05-03, read 2027-06-12 | backup failures paged the platform rota throughout the window, a route the console's settings do not show | the route history the paging tool keeps |
"""


def sre_notes4(rechecks):
    write(f"{SW}/stage-4-notes.md", X(f"""
# SRE stage 4 findings (fictional)

Project: Tallowmere Bike Hire · Inputs: catalogue, targets and gap confirmed with {DID['sre3']}

## 1. Result

{"Nine findings, @f.3 to F-018" if COMBINED else "Seven findings, @f.3 to @f.9; F-001 and F-002 were already written"}. The two that matter most: a
release reaches every instance with no halt, and the hires database has no tested way back.

## Reconciliation

{"The observability findings F-001 to F-009 were read (step 8); none covers an SRE candidate." if COMBINED else "F-001 and F-002, written before this stage, cover two candidates; nothing is added to them."}

## Evidence catalog

| Id | Kind | Source | Query or path | Purpose | Window | Result | Limits |
|---|---|---|---|---|---|---|---|
{SRE_CATALOG_4}{SRE_CATALOG_4_RECHECKS if rechecks else ""}
## Could not evidence

| Claim | What is missing | Who can provide it |
|---|---|---|
| A timeout on unlock is set in the gateway | the gateway configuration | hire platform team lead |
"""))


# --- the SRE timeline ---------------------------------------------------------------------------

def sre_state(decision_ref):
    SRE.update({"assessment": "sre",
                "scope": {"decision_ref": decision_ref, "access_granted_on": D("2027-05-05")},
                "stages": [{"number": n, "status": "not_started", "reviews": []} for n in range(1, 7)],
                "questions": []})
    if COMBINED:
        SRE["scope"]["combined"] = True


def s01_start():
    d = dec("sre_scope", "Scope: an SRE assessment of the services behind journeys J1 and J2, production, read-only", "sponsor", "2027-05-03")
    dec("sre_data", "Data handling on the agent route: read-only exports of incidents, pages, deploys and backups, the provider the sponsor approved", "sponsor", "2027-05-03")
    write("facts.md", """
# Facts ledger (fictional)

| Id | Fact | Source | Status | Date |
|---|---|---|---|---|
| O-01 | Unlocking a bike waits on the dock gateway and the hires database | kickoff call, head of engineering | confirmed | 2027-05-03 |
| O-02 | One rota per team; the hardware team's has one person | kickoff call, head of engineering | assumption | 2027-05-03 |
""")
    write("README.md", """
# Tallowmere Bike Hire — SRE assessment (fictional)

The engagement repository of a fictional city bike hire service. SRE stage files are in
`assessment/sre/`; findings and owner questions in `assessment/`; the facts ledger and the
decision register at the root.
""")
    save_questions()
    sre_state(d)
    commit("2027-05-03", "SRE start: scope, data handling, registers")


def k01_sre_setup():
    STATE["scope"]["combined"] = True
    d = dec("sre_scope", "Scope: the SRE type added in sequence, for the services behind J1 and J2, production, read-only", "sponsor", "2027-05-03")
    dec("sre_data", "Data handling extended to read-only exports of incidents, pages, deploys and backups, the provider of D-02", "sponsor", "2027-05-03")
    sre_state(d)
    commit("2027-05-03", f"SRE type set up in sequence: scope ({d}), data handling ({DID['sre_data']})", tag="sre-setup")


def s08_supplied():
    s001("assumption", "2027-05-28")
    s002("assumption", "2027-05-28")
    commit("2027-05-28", "Findings a person wrote before SRE stage 4: F-001, F-002", tag="input")


def s09_stage4_draft(tag):
    draft(4, st=SRE)
    for fn in SRE_FINDINGS:
        fn("assumption", "2027-06-01")
    if COMBINED:
        c017("assumption", "2027-06-01")
        c018("assumption", "2027-06-01")
    sre_notes4(rechecks=False)
    write(f"{SW}/progress/stage-4.md", "UTC\n2027-06-01\n08:30 round 1 — started; gate: may start\n"
          "08:31 plan — 3 steps: 1 read findings, 2 chain per service, 3 recordcheck\n16:10 step 2/3 — done\n")
    last = "F-018" if COMBINED else X("@f.9")
    commit("2027-06-01", f"SRE stage 4 drafted: {X('@f.3')} to {last}", tag=tag)


def k10_obs_reopened():
    dec("obs_reopen", "Observability stage 4 re-opened: the SRE drafts show dock-gateway alerts outside the export of E-103; F-003 is read again", LEAD, "2027-06-02")
    reopen(4)
    commit("2027-06-02", f"Observability stage 4 re-opened ({DID['obs_reopen']}) while SRE stage 4 drafts", tag="obs-stage4-reopened")


def k11_both_drafting():
    c019("assumption", "2027-06-03")
    c020("assumption", "2027-06-03")
    commit("2027-06-03", "Findings added while both stage 4s draft: F-019, F-020", tag="both-drafting")


def k12_obs_reconfirmed():
    write(f"{W}/reviews/stage-4-round-3.md", "# Review stage 4, round 3\n\nF-003 read again against the SRE drafts; no change.\n")
    review(4, 3, "2027-06-04", 0.5)
    confirm(4, "2027-06-04", dec("obs_reconfirm", "Observability stage 4 confirmed again, no finding changed", LEAD, "2027-06-04"), 0.0)
    commit("2027-06-04", f"Observability stage 4 confirmed again ({DID['obs_reconfirm']})", tag="obs-reconfirmed")


def s10_handed_over():
    draft(4, "handed_over", SRE)
    q = ask("qc", SRE, "Is a dock-gateway incident with no severity a minor one?", "hardware team lead", [5])
    QUESTIONS.append("\nBatch: SRE stage 4 · sent 2027-06-07 to hardware team lead · answers by 2027-06-14\n\n" + Q_HEAD +
                     X(f"| {q} | Is a dock-gateway incident with no severity a minor one? | SRE stage 5 | (a) yes · (b) no, it is unknown · (c) another answer | @e3.3 | | | |\n"))
    save_questions()
    log(f"{SW}/progress/stage-4.md", "2027-06-07\n09:10 step 3/3 recordcheck — done\n09:15 handed over\n")
    commit("2027-06-07", f"SRE stage 4 handed over; {q} asked")


SRE_VERDICTS = [
    ("@f.3", "Releases roll to every instance, rolled back by hand; `pipelines/deploy.yml` at `91ce0a2`", "@e3.2: reproduced", "confirmed"),
    ("@f.4", "3 of 4 dock-gateway incidents without severity, 2026-11-01 to 2027-04-30", "@e3.3: reproduced", "confirmed"),
    ("@f.5", "Failed backups page nobody, 2027-02-01 to 05-03", "@e4.3: the paging tool routed them to the platform rota in the window", "refuted"),
    ("@f.6", "Unlock waits on rider-notifications with no timeout", "@e3.5: reproduced in the code", "disputed"),
    ("@f.7", "Unlock incidents reported by riders first, 2027-05-30", "@e4.1: not re-run, the incidents were merged", "inconclusive"),
    ("@f.8", "Wallet-api has no SLO, as of 2027-05-21", "@e4.2: an SLO added on 2027-06-05", "resolved"),
    ("@f.9", "5 of 7 hire-api action items overdue, 2027-05-30", "@e4.4: reproduced", "confirmed"),
]
SUPPLIED_VERDICTS = [
    ("@f.1", "Last restore 2026-11-02, 2 h 10 min, against an RTO of 1 hour", "@e3.1: reproduced", "confirmed"),
    ("@f.2", "Unlock SLI without data since 2027-04-12", "@e3.6: reproduced", "confirmed"),
]
COMBINED_VERDICTS = [
    ("F-017", "All 5 dock-gateway pages at night, to `hardware-oncall`, 2027-04-03 to 04-30", "@e1.6: reproduced", "confirmed"),
    ("F-018", "No rider-notifications deploy in the pipeline export, 2027-04-03 to 04-30", "@e1.4: reproduced", "confirmed"),
    ("F-019", "INC-204 detected by `wallet-api-5xx`; no wallet SLO defined", "@e1.3: reproduced", "confirmed"),
    ("F-020", "INC-205's recorded cause, a firmware update; the deploy export holds no record that could trace it", "@e1.3, @e1.4: reproduced", "confirmed"),
]


def s11_verdicts():
    rows = (([] if COMBINED else SUPPLIED_VERDICTS) + SRE_VERDICTS + (COMBINED_VERDICTS if COMBINED else []))
    d = f"D-{len(REGISTER) + 1:02d}"
    body = "".join(X(f"| {f} | {claim} | {chk} | {v} | {v} | head of engineering, 2027-06-14 | {d} |\n") for f, claim, chk, v in rows)
    QUESTIONS.append("\n## Verdict batch (after SRE stage 4)\n\n"
                     "| Finding | The claim, in one line, with its window | Re-check | Reading (a recommendation) | Verdict | Decided by, date | Decision |\n"
                     "|---|---|---|---|---|---|---|\n" + body +
                     X("\n@f.6 is disputed: the hire platform team says the gateway sets a 3-second timeout the code does not show.\n"))
    save_questions()
    first, last = X(rows[0][0]), X(rows[-1][0])
    dec("sre_verdicts", f"SRE verdict batch: {first} to {last} as the batch records", "head of engineering", "2027-06-14")
    if not COMBINED:
        s001("confirmed", "2027-06-14")
        s002("confirmed", "2027-06-14")
    for fn, (_, _, _, v) in zip(SRE_FINDINGS, SRE_VERDICTS):
        fn(v, "2027-06-14")
    if COMBINED:
        for fn, (_, _, _, v) in zip((c017, c018, c019, c020), COMBINED_VERDICTS):
            fn(v, "2027-06-14")
    sre_notes4(rechecks=True)
    write(f"{SW}/reviews/stage-4-round-1.md", X("""
# Review SRE stage 4, round 1

## Finding outcomes (stage 4)

| Finding | Outcome | Note |
|---|---|---|
| @f.5 | unchanged | refuted by the owner (@e4.3) |
| @f.8 | unchanged | resolved (@e4.2) |

## Re-checks

| Evidence | Result | How |
|---|---|---|
| @e4.2 | reproduced | definition read in the tool |
| @e4.3 | not reproduced | the paging tool routed backup failures to the platform rota throughout the window |
"""))
    review(4, 1, "2027-06-14", 3.0, SRE)
    commit("2027-06-14", f"SRE verdict batch recorded ({DID['sre_verdicts']}); review round 1")


def s12_reference(tag):
    confirm(4, "2027-06-15", dec("sre4", "SRE stage 4 confirmed", LEAD, "2027-06-15"), 1.5, SRE)
    commit("2027-06-15", f"SRE stage 4 confirmed ({DID['sre4']})", tag=tag)


def s13_reopened():
    dec("sre4_reopen", X("SRE stage 4 re-opened: the window in @f.4 names the wrong months"), LEAD, "2027-06-20")
    reopen(4, SRE)
    commit("2027-06-20", f"SRE stage 4 re-opened ({DID['sre4_reopen']})", tag="stage4-reopened")


def s14_reconfirmed():
    s004("confirmed", "2027-06-14", window="2026-11-14 to 2027-04-18")
    write(f"{SW}/reviews/stage-4-round-2.md", X("# Review SRE stage 4, round 2\n\n@f.4: the window corrected to the incidents read.\n"))
    review(4, 2, "2027-06-23", 0.5, SRE)
    confirm(4, "2027-06-23", dec("sre4_again", X("SRE stage 4 confirmed again, @f.4 corrected"), LEAD, "2027-06-23"), 0.5, SRE)
    commit("2027-06-23", f"{X('@f.4')} window corrected; SRE stage 4 confirmed again ({DID['sre4_again']})", tag="reconfirmed")


def s15_leave(types):
    global LEAVE
    i = f"D-{len(REGISTER) + 1:02d}"
    LEAVE = f"""
Leave {i}, as the sponsor gave it in writing (the fields of a replay's retention record):

- Purpose: replay stage 4 to compare the harness the engagement used with a newer one.
- Assessment types: {types}.
- Store: `/srv/replay-store/tallowmere`, encrypted, the engagement team only.
- Processing environment: an isolated runner with no client credentials; model provider: the
  provider approved in {DID['sre_data'] if not COMBINED else 'D-02'}.
- Who may run a replay: the engagement lead.
- Data categories: incident, paging, deploy and backup exports, the baseline, findings, transcripts{"; the evidence exports and the scan report of the observability type, and its findings shared in `findings/`" if COMBINED else ""}.
- Delete by: 2027-10-31 (inclusive, UTC).
- Deletion: the lead deletes the store and every workspace; the provider's copies under its terms.
"""
    dec("leave", f"Leave for a replay of stage 4, {types}, with the fields below", "sponsor", "2027-07-01")
    commit("2027-07-01", f"Leave for a replay of stage 4 ({i})", tag="leave")


def k14_review_conflict(snap):
    """On the branch joint-review, from the SRE verdict commit: the SRE stage 4 confirmation with
    one review file both state files name (RS23), tagged review-conflict. The branch and the tag
    have different names, so the tag is never ambiguous. The main line names no file twice."""
    global LEAVE
    sha, saved = snap
    LEAVE = ""
    git("checkout", "-q", "-b", "joint-review", sha)
    STATE.clear(); STATE.update(saved[0])            # noqa: E702
    SRE.clear(); SRE.update(saved[1])                # noqa: E702
    REGISTER[:] = saved[2]
    QUESTIONS[:] = saved[3]
    save_register()
    write(f"{W}/reviews/stage-4-joint.md", "# Joint review of both stage 4s\n\nThe SRE findings and the observability findings they rest on, read together.\n")
    review(4, 0, "2027-06-15", 1.0, file="reviews/stage-4-joint.md")
    review(4, 0, "2027-06-15", 1.0, SRE, file="reviews/stage-4-joint.md")
    confirm(4, "2027-06-15", dec("sre4_joint", "SRE stage 4 confirmed after a joint review of both stage 4s", LEAD, "2027-06-15"), 1.5, SRE)
    commit("2027-06-15", f"SRE stage 4 confirmed after a joint review ({DID['sre4_joint']})", tag="review-conflict")
    git("checkout", "-q", "main")


def head():
    return subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True,
                          check=True).stdout.strip()


def build_sre():
    for step in (s01_start, sre_stage1_draft, sre_stage1_confirmed, sre_stage2_draft, sre_stage2_confirmed,
                 sre_stage3_draft, sre_stage3_confirmed, s08_supplied):
        step()
    s09_stage4_draft("stage4-draft")
    s10_handed_over()
    s11_verdicts()
    s12_reference("reference")
    s13_reopened()
    s14_reconfirmed()
    s15_leave("SRE")


def build_combined():
    global COMBINED
    COMBINED = True
    OFF.update({"e1": 5, "e3": 11, "e4": 4, "f": 7})
    for step in OBSERVABILITY[:16]:          # c01 to c16: the observability build, to `reference`
        step()
    for step in (k01_sre_setup, sre_stage1_draft, sre_stage1_confirmed, sre_stage2_draft, sre_stage2_confirmed,
                 sre_stage3_draft):
        step()
    sre_stage3_confirmed(tag="sre-input")
    s09_stage4_draft("sre-stage4-draft")
    k10_obs_reopened()
    k11_both_drafting()
    k12_obs_reconfirmed()
    s10_handed_over()
    s11_verdicts()
    snap = (head(), copy.deepcopy((STATE, SRE, REGISTER, QUESTIONS)))
    s12_reference("sre-reference")
    s15_leave("observability and SRE")
    k14_review_conflict(snap)


OBSERVABILITY = (c01_start, c02_stage1_draft, c03_stage1_confirmed, c04_stage2_draft, c05_stage2_confirmed,
                 c06_stage3_draft, c07_stage3_confirmed, c08_stage3_reopened, c09_stage3_reconfirmed, c10_input,
                 c11_stage4_draft, c12_stage4_handed_over, c13_stage4_returned, c14_stage4_reworked, c15_verdicts,
                 c16_reference, c17_stage4_reopened, c18_stage4_reconfirmed, c19_leave, c20_withdrawal)
ENGAGEMENTS = ("observability", "sre", "combined")


def main():
    global ROOT
    args = sys.argv[1:]
    kind = "observability"
    if len(args) == 3 and args[0] == "--engagement" and args[1] in ENGAGEMENTS:
        kind, args = args[1], args[2:]
    if len(args) != 1:
        print("usage: build.py [--engagement observability|sre|combined] DEST", file=sys.stderr)
        return 2
    ROOT = os.path.abspath(args[0])
    os.makedirs(ROOT, exist_ok=True)
    if os.listdir(ROOT):
        print(f"build.py: {ROOT} is not empty", file=sys.stderr)
        return 2
    os.makedirs(os.path.join(ROOT, ".git-template"))
    git("init", "-q", "-b", "main", "--object-format=sha1", "--template=" + os.path.join(ROOT, ".git-template"))
    os.rmdir(os.path.join(ROOT, ".git-template"))
    if kind == "sre":
        build_sre()
    elif kind == "combined":
        build_combined()
    else:
        for step in OBSERVABILITY:
            step()
    return 0


if __name__ == "__main__":
    sys.exit(main())
