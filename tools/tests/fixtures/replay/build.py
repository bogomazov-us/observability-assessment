#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build the fictional engagement repository the replay tests read.

    python3 build.py DEST

DEST is created (or must be empty) and becomes a git repository whose history tells one
engagement, Tallowmere Bike Hire (fictional): stages 1 to 3 confirmed, stage 3 re-opened and
confirmed again, findings a person wrote before stage 4, stage 4 drafted, returned, reworked and
confirmed, then re-opened and confirmed again, then the leave for a replay; the withdrawal of
that leave is on a side branch. What each commit and tag is for: README.md beside this file.

Deterministic: fixed author, committer and dates, no user or system git configuration, so the
commit hashes are the same wherever the same PyYAML version dumps the state file (its output is
part of every commit). Objects are SHA-1, the template directory empty, line ends LF.
Standard library and PyYAML; no network.
"""
import datetime as dt
import os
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
    save_state()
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


def stage(n):
    return STATE["stages"][n - 1]


def review(n, rnd, date, hours):
    stage(n)["reviews"].append({"date": D(date), "by": LEAD, "file": f"reviews/stage-{n}-round-{rnd}.md",
                                "review_hours": hours, "prepared": "person"})


def draft(n, status="draft"):
    s = stage(n)
    s["status"] = status
    s.setdefault("harness", HARNESS)
    s.setdefault("agent", AGENT)


def confirm(n, date, ref, rework):
    s = stage(n)
    reviews = s.pop("reviews")
    harness, agent = s.pop("harness"), s.pop("agent")
    s.clear()
    s.update({"number": n, "status": "confirmed", "confirmed_by": LEAD, "confirmed_on": D(date),
              "decision_ref": ref, "rework_hours": rework, "harness": harness, "agent": agent,
              "reviews": reviews})


def reopen(n):
    s = stage(n)
    for k in ("confirmed_by", "confirmed_on", "decision_ref", "rework_hours"):
        s.pop(k)
    s["status"] = "returned"


def answer(qid, ref, name):
    q = next(q for q in STATE["questions"] if q["id"] == qid)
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

**What follows.** {follows} **Model:** {model}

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


def main():
    global ROOT
    if len(sys.argv) != 2:
        print("usage: build.py DEST", file=sys.stderr)
        return 2
    ROOT = os.path.abspath(sys.argv[1])
    os.makedirs(ROOT, exist_ok=True)
    if os.listdir(ROOT):
        print(f"build.py: {ROOT} is not empty", file=sys.stderr)
        return 2
    os.makedirs(os.path.join(ROOT, ".git-template"))
    git("init", "-q", "-b", "main", "--object-format=sha1", "--template=" + os.path.join(ROOT, ".git-template"))
    os.rmdir(os.path.join(ROOT, ".git-template"))
    for step in (c01_start, c02_stage1_draft, c03_stage1_confirmed, c04_stage2_draft, c05_stage2_confirmed,
                 c06_stage3_draft, c07_stage3_confirmed, c08_stage3_reopened, c09_stage3_reconfirmed, c10_input,
                 c11_stage4_draft, c12_stage4_handed_over, c13_stage4_returned, c14_stage4_reworked, c15_verdicts,
                 c16_reference, c17_stage4_reopened, c18_stage4_reconfirmed, c19_leave, c20_withdrawal):
        step()
    return 0


if __name__ == "__main__":
    sys.exit(main())
