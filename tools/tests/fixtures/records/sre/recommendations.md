# Recommendations (fictional)

Stage 6 of the fictional grocer, SRE part.

### REC-01 · Restore the orders database on stage, on a schedule

| REC-01 | Linked findings | Effort S/M/L | Impact H/M/L |
|---|---|---|---|
| Scheduled restore test | F-011 | M, a pipeline and a stage database | H, a restore time known before it is needed |

- **Description.** A monthly restore of the orders database on stage, its time recorded.
- **Owner.** Ada Smith (head of platform)
- **Implementation steps.** Script the restore (platform engineer); schedule it (platform engineer).
