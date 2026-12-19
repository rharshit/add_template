# Decisions

The owner's decisions - scope, priorities, policies, standing grants and standing instructions -
recorded verbatim, dated, and committed in the same sitting they are made. A decision that is not
committed gets asked again. Architecture decisions keep their own records in [`adr/`](adr/); this
log is for rulings that are not architecture.

## Conventions

- **One id space**: `D-<n>`, never reused. Take the next number from the highest below. Where
  several sessions write at once, reserve it with
  `tools/allocate-name.sh decisions --prefix D- --floor <highest n>` (multi-session profile), so
  the first reservation in an existing log does not start again at 1.
- **The latest entry wins, and names what it supersedes**; a superseded entry stays, marked.
- **The answer is quoted verbatim**; anything else in the entry is the recorder's words. Where
  only the option the owner picked was kept, not their words, the **Answer** line reads
  "Recorded as" followed by the option and the recorder's reading of it, with no quotation marks:
  it is not a quotation.
- Every time is an instant in UTC (rule 23). Where no instant was kept for a question or an answer,
  write "instant not recorded" rather than a guessed time.

## Entry format

```markdown
### D-<n> - <one-line question>

**Asked:** <instant, UTC> **Answered:** <instant, UTC> **Supersedes:** <D-n, or none>

**Question.** What is being decided and why now. A concrete example of what each answer changes.

**Options.**
1. <Option> (Recommended) - its consequence; reversible or not.
2. <Option> - its consequence; reversible or not.

**Answer.** "<the owner's words, verbatim>"

**Scope.** What this covers, and what it does not.
```

## Standing grants

Recorded in [`01-agent-operating-rules.mdc`](../.cursor/rules/01-agent-operating-rules.mdc), "Standing
grants", which is the one place every rule points to; each grant there cites its `D-<n>` here.

## Standing instructions

Owner rules that outlive a task (for example "prefer the path that cannot break the tree"). One
line each, with its `D-<n>`.

- none yet

## Log

- none yet
