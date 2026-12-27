# Runbook — [function]

*Spec-set skeleton for `runbooks/<function>.md`. One runbook per function with a P1 alert. Six sections, in this order.*

**Alert:** [function and alert ID] · **Last exercised:** YYYY-MM-DD

Match the [response record](../slo-alerts.md#response-by-function-and-alert).

- `business_owner` — [who decides customer impact and approves trade-offs]
- `technical_owner` — [who owns the signal and the fix]
- `on_call_owner` — [primary and backup responders, rota and coverage hours]
- `route` — [notification destination and independent delivery fallback]
- `runbook` — [stable reference the responder can open from this alert]

## 1. What the customer sees

[The symptom in the customer's words.]

## 2. First five minutes

1. Acknowledgement — [where to accept the incident, deadline from firing, evidence of receipt and acceptance].
2. Escalation — [who contacts the backup when overdue, how, next deadline and who accepts the handoff].
3. [Open the firing function. Verify signal freshness, SLI counts, window and threshold against the alert.]
4. [Find the `failure_code` and context. Check the suspected `dependency` against an independent source. What rules it out?]
5. [Incident declaration criteria and who informs the business owner.]

## 3. Mitigate

[Steps that reduce customer impact without a fix: failover, feature flag, queue.]

## 4. Risky switches

[Actions that can make it worse, and who may approve them.]

## 5. Customers left in an unknown state

[How to find attempts with an unknown outcome and reconcile them (refund, retry, contact).]

## 6. Close

[When to resolve; what goes into the firing review; follow-ups with owners.]
