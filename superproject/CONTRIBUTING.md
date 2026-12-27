# Contributing

How work gets from an idea to the default branch in this workspace, and the bar it must clear to
get there. Applies to humans and AI agents alike; agents have additional constraints in
[`AGENTS.md`](AGENTS.md).

This is a **superproject**: each product is an independent repository with its own branches,
remote, tests, and pull requests. Work happens **inside a product**; the root only records which
commit of each product the workspace pins.

## Before you start

1. Complete [`SETUP.md`](SETUP.md) and run its verification step, so you know the tree was green
   before you touched it.
2. Read [`CODE_STYLE.md`](CODE_STYLE.md) and the rule in [`.cursor/rules/`](.cursor/rules/) that
   governs the work.
3. Check [`TODO.md`](TODO.md) and [`issues.md`](issues.md) - the thing you are about to do may
   already be tracked, or already known to be broken for a reason.
4. **If the design choice is not obvious, ask before implementing** (§1). Always ask before
   creating a new top-level directory, adding a dependency, or changing a contract.

## Definition of Ready

Work starts when:

- [ ] The outcome is stated as something a user or a test can observe
- [ ] Each acceptance criterion names its sufficient condition and the observable that settles it
- [ ] Open design questions are answered, or explicitly parked with what proceeds meanwhile
- [ ] It is split into phases and smallest tasks, each with its test named
- [ ] Who builds, who reviews (never the builder) and who verifies are known

## Roles

A role is a hat, not a person; one person may wear several, except that **a builder never reviews
their own work and a verifier never fixes what they measure**. Builder: one task at a time,
test-first. Reviewer: reads a named commit range against the rules. Verifier: proves the merged
result in the running product. Where several people or sessions work at once, the coordinator and
integrator roles in [`08-roles-and-orchestration.mdc`](.cursor/rules/08-roles-and-orchestration.mdc)
apply too.

The roles map onto the ones a team already knows, so a person can find their place without
learning new names:

| Role here | The usual name for it | What carries over |
|-----------|----------------------|-------------------|
| Owner | Product owner, or the lead with the final say | Decides scope and priorities, answers questions, approves reserved actions, accepts a release |
| Coordinator | Tech lead, or the engineering manager running the iteration | Plans the phases, assigns tasks, routes questions, owns the integration order |
| Builder | The developer on a ticket | One task at a time, test-first, on their own branch |
| Reviewer | The pull-request reviewer | Reads a named range against the rules; never their own work |
| Verifier | QA, or whoever runs acceptance on a staging build | Proves the merged result in the running product; never fixes it |
| Integrator | The merge queue, or the release manager | Merges reviewed shas in order, runs the batch, pushes, cuts the release |
| Rollcall (rule 08 liveness) | The stand-up | Who is idle, who is blocked, who has gone quiet |

A person new to this workflow keeps their job; only the names and the evidence each role owes
change.

## The loop

1. **Work inside the product**, not at the root. Check out a branch there first - a submodule
   checkout is in detached HEAD by default, and commits made detached are easy to lose.
2. **Branch** from that product's default branch: `<type>/<short-kebab-description>`.
3. **Write the failing test first** and see it fail for the right reason (§4).
4. **Implement** the minimum that makes it pass.
5. **Run the task's targeted tests** in that product - its own, the mirrored tests, callers' tests when a contract changed, the guards over the touched surface, a subset of data - and read the output. The guard pack and the full suite run once per batch, at the phase boundary and before any push (rule 04).
6. **Update every doc the change invalidated**, in the same change set, **at the right level** -
   product docs for product changes, root docs for anything cross-product.
7. **Run the quality gates** - format, lint, type check, security scan.
8. **Review your own diff** before asking anyone else to.
9. **Open a pull request in that product's repository**, using the template.
10. **Once it is merged and pushed**, bump the root gitlink: from the root,
    `git add <product>`, commit, and push - **root last, always** (§14).

## Definition of Done

A change is done when **all** of this is true. This is the merge bar.

- [ ] Tests were written first, seen failing, and now pass - positive, negative, and exception cases for every path the unit actually has
- [ ] The task's targeted tests pass, and the guard pack and full suite passed on exactly what merges - locally once per batch and in CI - with the output read (a non-zero test count)
- [ ] `./tools/gate.sh` is clean: format check, lint, type check; security scan clean
- [ ] Reviewed by someone other than the builder, over the named commit range
- [ ] Every doc the change invalidated is updated in the **same change set**, **at the right level**: `README.md`, root and nested `ARCHITECTURE.md`, `CODE_STYLE.md`, `SETUP.md`, `TODO.md`, `issues.md`, `CHANGELOG.md`, `LAYOUT.md`, `DESIGN.md`
- [ ] A cross-product contract change updated **both** products and the root document together
- [ ] The correct-level `issues.md` reflects any issue this change introduced, changed, or - with explicit user confirmation - fixed
- [ ] `CHANGELOG.md` records any user-visible change, under `## [Unreleased]`
- [ ] An ADR exists if the change made a decision that is expensive to reverse, constrains future work, or was contested
- [ ] No secret, debug output, dead code, commented-out block, or unused import was introduced
- [ ] Backward compatibility was assessed; a breaking change follows expand-migrate-contract and the deprecation policy
- [ ] Concurrency was considered: shared state has an owner, no lock is held across I/O, and no asynchronous work outlives the test that started it
- [ ] Rollback is possible, or the irreversibility was raised explicitly
- [ ] No emojis anywhere

## Cross-product changes

A change to the contract between products (§17) spans **three repositories** and cannot be atomic.
Handle it deliberately:

1. **Design the change to tolerate skew in both directions.** During any rollout, a new version of
   one product will talk to an old version of the other. Prefer additive changes; use
   expand-migrate-contract for anything breaking.
2. **Update producer code, consumer code, the root `ARCHITECTURE.md`, and both product
   `ARCHITECTURE.md` files in one change set.** Never ship one side.
3. **Commit and push children first, root last** (§14).
4. **State the required deployment order** in the pull request descriptions when one product must
   ship before the other.

## Commits

[Conventional Commits](https://www.conventionalcommits.org/):

```text
<type>(<optional scope>): <imperative summary, lower case, no trailing period>

<optional body: what changed and why, wrapped at 72 columns>
<optional footer: BREAKING CHANGE: ..., or a reference to an issue or ADR>
```

Types: `feat`, `fix`, `refactor`, `perf`, `test`, `docs`, `build`, `ci`, `chore`, `revert`.

- **One concern per commit.** Do not mix a refactor with a behavior change, or a formatting sweep
  with a fix.
- **Product commits and root pointer bumps are separate commits, in separate repositories.** A
  root commit that only bumps a gitlink is normal and expected; do not try to fold product changes
  into it.
- **The tree passes at every phase boundary.** The phase, not each commit, is the bisectable green
  unit; within a phase an intermediate failing-test task may be red. Bisect depends on the phase
  boundaries being green.
- **Code, tests, and docs travel together within a phase.** They are separate tasks and separate
  commits (one task per commit), but a phase's docs are never deferred to a later phase.
- **Explain why** in the body when the reason is not obvious from the diff.
- **A breaking change** is marked with `!` after the type and carries a `BREAKING CHANGE:` footer
  describing the migration.
- **No emojis**, and no transcript or tool attribution noise.

## Pull requests

- **Small and single-purpose.** Reviewer attention is finite: a large diff gets a shallower
  review, not a longer one. Split mechanical changes - formatting, renames, file moves - into
  their own pull request so the behavioral diff is readable.
- Fill in every section of the template: what changed, why, how it was verified, what could break.
- CI must be green. A red pipeline is never merged as "unrelated" - either it is related, or the
  pipeline is broken and fixing it is the priority.
- Address every review comment: fix it, or say why not. Do not silently resolve a thread.

## Reviewing

Review for correctness, boundaries, tests, security, and documentation. **Do not review for
style** - the formatter and linter already settled it, and style debate in review crowds out the
things a human is actually needed for.

Ask of every change:

1. Does it do what it says, and only that?
2. Would the tests fail if the behavior regressed? Are the error paths covered, not just the
   happy path?
3. Are the boundaries right - is logic in the layer that should own it?
4. What happens under concurrency, failure, timeout, and shutdown?
5. What does an attacker gain? Is every new input validated at the boundary?
6. Are the docs and contracts updated in this change set?
7. Could this be simpler?

Every finding names the line and a concrete input that fails; a high or critical finding carries
its proof. Report what you are confident of; a review with no findings is a valid result. Work
outside the change's scope is handed back as a follow-up, not done in the review.

Be specific and kind. Distinguish "this is wrong" from "I would have done it differently" - the
second is not a blocker.

## Reporting a defect

A defect that is **not being fixed now** goes in the `issues.md` of the level it lives at:
**this** register for cross-product issues - the contract, the shared trust model, the transport -
and the **product's** register when the cause and remedy live entirely inside one product, even if
the impact is felt across the wire. Each entry is full:
stable ID, severity, status, what it is, `file:line` evidence, and solution options - or the
explicit `none yet - needs investigation` marker. See
[`05-issues-tracking.mdc`](.cursor/rules/05-issues-tracking.mdc).

A fixed entry is removed **only after explicit confirmation**, except where a standing grant in
rule 01 covers it, with the resolving change and the test that now covers it shown as evidence.

Planned work, rather than a defect, goes in [`TODO.md`](TODO.md).

Security vulnerabilities are **not** reported here - see [`SECURITY.md`](SECURITY.md).

## For AI agents

Read [`AGENTS.md`](AGENTS.md) first. The constraints that most often get missed:

- **Commit each task as you complete it, by default** - the only exception is an explicit "do not
  commit" this request. Never add a co-author or attribution trailer. `git push` and history
  rewrites need explicit approval, except a push that a standing grant in rule 01 covers.
- **Submodule order:** children commit and push first, root last. Never leave the root pointing at
  an unpushed child SHA.
- **Maintain a per-prompt ledger** for every prompt that changes anything - each prompt in its own
  folder under `.cursor/ledger/` - and never commit it. Commit by pathspec (`git commit -- <paths>`).
- **Use the agent briefs** in [`docs/agents/`](docs/agents/README.md) for the steps rule 07 names.
- **Evidence before completion claims** - never say tests pass without having run them and read
  the output in this session.
- **Never weaken a test or add a suppression** to make a failure disappear.
