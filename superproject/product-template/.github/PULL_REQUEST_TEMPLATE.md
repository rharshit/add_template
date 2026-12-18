# Pull request

Fill in every section. Delete none of them.

## What changed

`<One or two sentences. What does this do, from the perspective of someone using the software?>`

## Why

`<The problem this solves, or the task it completes. Link the TODO.md item, issues.md entry, or
ADR if there is one. The diff already shows what changed; this is where the reason lives.>`

## How it was verified

`<The commands you ran and what they showed. "Tests pass" is not verification unless you say
which tests and read the output. Include manual verification steps for anything the suite cannot
cover.>`

```text
<paste the relevant output>
```

## What could break

`<Blast radius. What depends on this? Is it backward compatible? What would you look at first if
something went wrong after merge? If the answer is genuinely "nothing", say so.>`

## Definition of Done

- [ ] Tests were written first, seen failing, and now pass - positive, negative, and exception cases for every path the unit actually has
- [ ] The task's targeted tests pass (`./tools/gate.sh --tests`); the guard pack and the full suite passed in the batch run on exactly what merges, and in CI where it runs; the output was read
- [ ] Format, lint, type check, and security scan are clean
- [ ] Every doc the change invalidated is updated in this change set: `README.md`, root and nested `ARCHITECTURE.md`, `CODE_STYLE.md`, `SETUP.md`, `TODO.md`, `issues.md`, `CHANGELOG.md`, `LAYOUT.md`, `DESIGN.md`
- [ ] `issues.md` reflects any issue introduced, changed, or - with explicit confirmation - fixed
- [ ] `CHANGELOG.md` records any user-visible change, under `## [Unreleased]`
- [ ] An ADR exists if this made a decision that is expensive to reverse, constrains future work, or was contested
- [ ] No secret, debug output, dead code, commented-out block, or unused import introduced
- [ ] Backward compatibility assessed; a breaking change follows expand-migrate-contract and the deprecation policy
- [ ] Concurrency considered: shared state has an owner, no lock held across I/O, no async work outlives its test
- [ ] Rollback is possible, or the irreversibility is called out above
- [ ] No emojis anywhere
- [ ] This pull request is small and single-purpose; mechanical changes are split from behavioral ones
