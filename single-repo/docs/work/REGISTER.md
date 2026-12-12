# Work register

Cross-session work: phases, their tasks, and who holds each, for a project where several sessions
or people work at once ([`08-roles-and-orchestration.mdc`](../../.cursor/rules/08-roles-and-orchestration.mdc),
"Handoff"). `TODO.md` stays each repository's own backlog; this register is the shared plan.

## Conventions

- **Status** is exactly one of: `next`, `later`, `pending` (waiting on someone - name them),
  `in progress` (name the holder), `done - awaiting approval`. A row is removed only on the owner's
  approval, and only when every item in its text matches a commit.
- **Ids** are `W-<n>`, never reused or renumbered.
- A phase's detail lives in its own file under [`phases/`](phases/), copied from
  [`phases/TEMPLATE.md`](phases/TEMPLATE.md); this register holds one line per phase and per task.
- The **one current handoff** is [`HANDOFF.md`](HANDOFF.md). It indexes rows here and never
  restates them; its history stays in git.

## Phases

| Id | Phase | Status | Holder | Detail |
|----|-------|--------|--------|--------|
| - | - | - | - | - |

## Tasks

| Id | Phase | Task | Status | Holder | Commit |
|----|-------|------|--------|--------|--------|
| - | - | - | - | - | - |
