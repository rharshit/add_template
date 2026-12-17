# Models

Which model and effort each agent role runs at, in one table, so the briefs stay free of model
names and a change is one edit. `tools/gen-agents.sh` reads the `Model` and `Effort` columns into
each generated wrapper; `inherit` and `default` write nothing, so the role runs at the session's
own setting.

Right-size each role: a model too small for the work produces confident errors that cost a rerun;
one too large spends budget the work did not need. Write the harness's own model name or alias in
the `Model` column.

| Role | Model | Effort | Suggested class, and why |
|------|-------|--------|--------------------------|
| planner | inherit | default | large: decomposition errors multiply through every later task |
| tdd-builder | inherit | default | medium: well-specified work against a failing test |
| gate-fixer | inherit | default | small to medium: mechanical fixes with a tight stop condition |
| code-reviewer | inherit | default | large: finds what the builder missed; needs judgement |
| test-reviewer | inherit | default | medium: checks test scope and controls against rule 04 |
| error-handling-reviewer | inherit | default | medium: a focused pattern hunt |
| security-reviewer | inherit | default | large: a missed finding is the costly direction |
| doc-sync | inherit | default | small: keeps named documents in step with a diff |
| commit-reviewer | inherit | default | small: one task per commit, paths match the task |
| verifier | inherit | default | medium: runs scenarios and reports what it saw |
| integrator | inherit | default | large: a wrong merge or a missed red reaches the shared branch |
| explorer | inherit | default | small: read-only orientation |
