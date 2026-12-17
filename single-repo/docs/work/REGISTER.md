# Work register

Cross-session work: phases, their tasks, and who holds each, for a project where several sessions
or people work at once ([`08-roles-and-orchestration.mdc`](../../.cursor/rules/08-roles-and-orchestration.mdc),
"Handoff"). `TODO.md` stays each repository's own backlog; this register is the shared plan.

## Conventions

- **Status** is exactly one of: `next`, `later`, `pending` (waiting on someone - name them),
  `in progress` (name the holder), `done - awaiting approval`. A row is removed only on the owner's
  approval, and only when every item in its text matches a commit.
- **A phase moves to `in progress` only on the owner's go**, cited in its row as the `D-n` in
  [`docs/decisions.md`](../decisions.md) that gave it.
- **Estimate** is `low / likely / high` in hours, given for the planned parallel run and for one
  worker alone, so the owner can see what parallel work buys.
- **Ids** are `W-<n>`, never reused or renumbered.
- A phase's detail lives in its own file under [`phases/`](phases/), copied from
  [`phases/TEMPLATE.md`](phases/TEMPLATE.md); this register holds one line per phase and per task.
- The **one current handoff** is [`HANDOFF.md`](HANDOFF.md). It indexes rows here and never
  restates them; its history stays in git.

## Who holds what

| Hat | Holder | Since |
|-----|--------|-------|
| Lead coordinator | - | - |
| Integrator, per target branch | - | - |
| Holder, per destructive environment | - | - |

## Phases

| Id | Phase | Status | Go | Estimate | Holder | Detail |
|----|-------|--------|----|----------|--------|--------|
| - | - | - | - | - | - | - |

## Tasks

| Id | Phase | Task | Status | Holder | Commit |
|----|-------|------|--------|--------|--------|
| - | - | - | - | - | - |
