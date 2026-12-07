# Rule: claims stay within what was checked

*Applies to every stage. A reviewer reads a generalisation as a finding: before handing over,
tick each item against every claim.*

1. A claim says what was looked at, and no more.
2. A claim names where and over what window it was checked; for a point-in-time read (a
   configuration, an alarm's state) the window is the time of the check.
   Bad: "traces are not delivered". Good: "0 traces in the trace store in the checked 24 h".
3. Evaluation is not detection: a rule evaluating without error shows only that its
   expression runs; whether it fires on a failure needs a scenario test.
4. Absence of data is not a defect by itself (a missing error series may mean no such error);
   say what would tell the two apart.
   Bad: "no alert exists". Good: "no alert shown in the folder read".
5. A state says how it was reached.
   Bad: "OK". Good: "no data, OK by the missing-data setting".
6. A cost or volume read at account or service level is labelled so; attributing it to the
   scope is a separate step, stated as done or not.
7. A difference is not a cause: a cause is "not established" until shown, then bounded to the
   window read.
   Good: "counter above the expected number of scheduled runs; cause not established".
8. A metric, label or alert defined in code is "defined in code"; live only once the series or
   rule was seen in the estate.
9. A document's statement is quoted with its date, never carried into the current state
   without live evidence.
10. A claim about a mechanism covers each way it runs (full, partial or filtered, stop or
    continue on error, dry run, offline, killed): list the modes from its options and error
    branches, say what each writes, and name each mode not read.
    Bad: "each run writes a record", with only the full run read.
11. A measurement names the tool and the settings that change its number (sampling, a default
    depth, a window).
12. An explanation beyond what was measured is a hypothesis until something shows it.
    Bad: "only a restart would help", stated as found.
13. When no layer's counters show an event, say so; never place its source in a layer not
    read, or exclude a layer whose counters could miss it.
14. A missing header or field alone does not show where a response came from; only the full
    request record, correlated in each layer, does.
15. A remedy, proposed or decided, names the case it does not cover and the test that would
    show it; it is not stated as closing the gap.
16. A health signal vouches for its own stream only; check each other input on its own.
17. Not built is not impossible: "cannot be computed" only when the inputs do not exist.
    Bad: "cannot be computed". Good: "continuous computation not implemented; computed once
    by hand".
18. A passing check covers only the paths it exercised; a green pipeline or suite says which.
19. What a pipeline runs is read from its steps, not from a job name.
