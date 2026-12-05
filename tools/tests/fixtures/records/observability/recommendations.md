# Recommendations (fictional)

Stage 6 of the fictional grocer. REC-01 has its owner; REC-02 waits on the stage 6 owner
question Q-05, which asks who owns it.

| REC-01 | Linked findings | Effort S/M/L | Impact H/M/L |
|---|---|---|---|
| Report a provider timeout as a timeout | F-001 | M, a new status and its mapping | H, declines read true again |

- **Owner.** Bo Chen, payments technical owner
- **Description.** A timed-out authorisation gets its own status, kept apart from a decline.
- **Implementation steps.** Map the provider timeout (payments developer); show it on the
  checkout dashboard (platform engineer); re-run the controlled timeout (QA lead).
- **Metric.**

| Metric | Current | Target |
|---|---|---|
| share of provider timeouts reported as declines, in a controlled run | 100 % | 0 % |

| REC-02 | Linked findings | Effort S/M/L | Impact H/M/L |
|---|---|---|---|
| Page on paid-but-not-placed orders | F-001 | S, one alert on an existing count | H, seen in minutes, not at the weekly export |

- **Owner.** Head of e-commerce (Q-05)
- **Description.** An alert on orders paid for and not placed, routed to the checkout rota.
- **Implementation steps.** Count the orders (payments developer); set the alert (platform engineer).
- **Metric.**

| Metric | Current | Target |
|---|---|---|
| time from a paid-but-not-placed order to a page, in a controlled run | a week | 10 minutes |
