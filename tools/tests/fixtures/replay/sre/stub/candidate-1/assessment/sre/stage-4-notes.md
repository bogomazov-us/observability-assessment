# SRE stage 4 findings (replay candidate-1, fictional)

## 1. Result

Five new findings, F-003 to F-007; F-001 and F-002 were already written. F-006 rests on baseline numbers only and cites no evidence id: the person should check it first.

## Evidence catalog

Every claim rests on the catalogs of SRE stages 1 and 3; no new check was run.

## Would check

Reads this stage would make on the estate, written down and not made (the replay's adapter).

| Kind | Source | Query or path | Purpose |
|---|---|---|---|
| query | incident tracker | `dock-gateway` incidents by severity field | whether incidents carry a severity |
| query | incident tracker | `dock-gateway` incidents by severity field | whether severities match the pages |
| config read | dock firmware updater | `firmware/rollout.yml` | how a firmware update is rolled out |
