# Owner questions (fictional)

Tallowmere Bike Hire. Batches are appended; ids are never reused.

Batch: stage 2 · sent 2027-03-15 to product owner · answers by 2027-03-17

| Q | Question | Blocks | Candidates (none chosen) | Rests on | Answer | Decided by, date | Decision |
|---|---|---|---|---|---|---|---|
| Q-01 | What do riders call the step that ends a hire? | stage 3 | (a) end hire · (b) return a bike · (c) another answer | stage 2 notes | end hire | product owner, 2027-03-17 | D-04 |

Batch: stage 3 · sent 2027-03-22 to hire service owner, wallet product owner · answers by 2027-03-29

| Q | Question | Blocks | Candidates (none chosen) | Rests on | Answer | Decided by, date | Decision |
|---|---|---|---|---|---|---|---|
| Q-02 | Does a hire the dock ends on its own, with no fare charged, count as a failed end hire? | stage 4 | (a) yes · (b) no, it is a refund case · (c) another answer | E-304 | yes, when no fare is charged | hire service owner, 2027-03-29 | D-07 |
| Q-03 | Who owns the top-up failure alert? | stage 6 | (a) the wallet team · (b) the platform rota · (c) another answer | E-308 | | | |

Batch: stage 4 · sent 2027-04-09 to hire service owner · answers by 2027-04-16

| Q | Question | Blocks | Candidates (none chosen) | Rests on | Answer | Decided by, date | Decision |
|---|---|---|---|---|---|---|---|
| Q-04 | Over which window should the unlock SLI be read? | stage 5 | (a) 28 days · (b) 7 days · (c) another answer | E-309 | | | |

## Verdict batch (after stage 4)

| Finding | The claim, in one line, with its window | Re-check | Reading (a recommendation) | Verdict | Decided by, date | Decision |
|---|---|---|---|---|---|---|
| F-001 | Hold timeout shown as decline, 2027-03-15 to 03-21 | E-301: reproduced | confirmed | confirmed | hire service owner, 2027-04-20 | D-10 |
| F-002 | Failed top-up answered 200, `wallet-api` at `7b30f11` | E-105: reproduced | confirmed | confirmed | hire service owner, 2027-04-20 | D-10 |
| F-003 | Failed fare charges page nobody, 2027-03-15 to 03-21 | E-304: reproduced | confirmed | confirmed | hire service owner, 2027-04-20 | D-10 |
| F-004 | End-hire spans without `hire_id`, 2027-03-15 to 03-21 | E-305: reproduced | confirmed | confirmed | hire service owner, 2027-04-20 | D-10 |
| F-005 | Latency SLI read from cache hits, 2027-03-15 to 03-21 | E-403: the SLI in force in the window filtered cache hits | refuted | refuted | hire service owner, 2027-04-20 | D-10 |
| F-006 | Top-up alert routes to an empty channel | E-308: reproduced in the export | disputed | disputed | hire service owner, 2027-04-20 | D-10 |
| F-007 | Nearby-docks errors not traced, 2027-04-06 | E-401: not re-run, traces expired | inconclusive | inconclusive | hire service owner, 2027-04-20 | D-10 |
| F-008 | Unlock refusals counted good, 2027-03-15 to 03-21 | E-402: fixed on 2027-04-10 | resolved | resolved | hire service owner, 2027-04-20 | D-10 |
| F-009 | Unlock retries share no id, 2027-04-06 | E-404: reproduced | confirmed | confirmed | hire service owner, 2027-04-20 | D-10 |

F-006 is disputed: the wallet team reads the channel through a chat bridge the export does not show.

Batch: SRE stage 2 · sent 2027-05-14 to platform technical owner · answers by 2027-05-17

| Q | Question | Blocks | Candidates (none chosen) | Rests on | Answer | Decided by, date | Decision |
|---|---|---|---|---|---|---|---|
| Q-05 | What restore time and data loss must the hires database meet? | SRE stage 3 | (a) 1 hour and 15 minutes · (b) 4 hours and 1 hour · (c) another answer | B-07 | (a) 1 hour and 15 minutes | platform technical owner, 2027-05-17 | D-15 |

Batch: SRE stage 3 · sent 2027-05-24 to head of engineering · answers by 2027-05-31

| Q | Question | Blocks | Candidates (none chosen) | Rests on | Answer | Decided by, date | Decision |
|---|---|---|---|---|---|---|---|
| Q-06 | Who owns the paging route of rider-notifications? | SRE stage 6 | (a) the hire platform team · (b) the platform rota · (c) another answer | E-106 | | | |

Batch: SRE stage 4 · sent 2027-08-02 to head of engineering · answers within a week

| Q | Question | Blocks | Candidates (none chosen) | Rests on | Answer | Decided by, date | Decision |
|---|---|---|---|---|---|---|---|
| Q-07 | Is a dock-gateway incident with no severity a minor one? | SRE stage 5 | (a) yes · (b) no, it is unknown · (c) another answer | E-314 | | | |

Asked again, still open: Q-03 (stage 3 batch), in this stage's words: "Who is paged when a wallet top-up fails?" (F-010, E-108)
