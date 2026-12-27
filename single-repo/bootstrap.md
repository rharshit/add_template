# Bootstrap

This file guides the **first prompt** on a freshly-seeded, not-yet-initialized project - the state
where the rules and docs still contain `<<FILL: ...>>` values. Work through it once, then delete it:
a bootstrapped project has no `bootstrap.md`.

An agent that opens a project and finds unreplaced `<<FILL: ...>>` markers is in the **bootstrapping
state**. Choosing the stack is a `§1` decision - it is architectural and expensive to reverse - so
**ask the user before choosing one**, then initialize.

## Before touching code

1. **Confirm the stack.** Ask the user for the language(s), framework(s), and versions; the
   application kind (backend, frontend, desktop, mobile, CLI, library, service); and whether it has
   a user interface. `apply.sh` already chose the profile rules (`.template-version` names them);
   if an answer here contradicts that choice, stop and ask. Re-applying with `--force` overwrites
   every file filled in so far, so it is done before the fill-in steps, or its diff is reviewed and
   the filled files restored. A later re-apply also re-creates this `bootstrap.md` and any frame
   file already replaced or removed: delete them again before committing. Do not guess.
2. **Confirm the project identity.** Name, one-line purpose and who it serves, remote URL, and
   default branch.
3. **Confirm who commits.** Run `./tools/git-identity.sh --show`. When none is recorded, show the
   user what `./tools/git-identity.sh --suggest` lists, ask for the name, email and GitHub user
   this project commits and pushes as, and save the answer with `--set`. Every commit below is
   stopped until then.

## Initialize, one task per commit

Each step below is its own task and its own commit - the task-execution workflow still applies
([`.cursor/rules/07-task-execution-workflow.mdc`](.cursor/rules/07-task-execution-workflow.mdc)):

1. **Fill `.cursor/rules/00-master-guidelines.mdc` `## Repository shape`** - replace every
   `<<FILL: ...>>` with the confirmed facts, and delete the repository-shape note that does not
   apply.
2. **Fill [`README.md`](README.md)** - what the project is, the stack with versions, the sibling-doc
   links directly under the purpose statement, and a role-neutral `## Status` section.
3. **Fill [`CODE_STYLE.md`](CODE_STYLE.md) `## Toolchain and environment`** - the concrete language,
   manifest, and the run / test / lint / format / type-check commands, plus the strict-mode
   type-checker tool and flags.
4. **Fill [`SETUP.md`](SETUP.md)** - prerequisites with versions, environment creation, install,
   configure from `.env.example`, the **verify** command, everyday commands, and troubleshooting -
   and actually run each command on a clean checkout before writing it down.
5. **Fill the root [`ARCHITECTURE.md`](ARCHITECTURE.md)** - the intended module layout, and, if the
   system talks to anything, its `## System topology` and `## Communication`.
6. **Create the isolated environment** and install dependencies the way `SETUP.md` now says; pin the
   toolchain and commit the lockfile.
7. **Prove it runs** - the `SETUP.md` verification command passes, and its output was read (§26,
   evidence before completion claims).
8. **Fill `tools/gate.conf`** with the format, lint, type-check and test commands from
   `CODE_STYLE.md`, and run `./tools/gate.sh --tests` until it passes with nothing important
   `SKIPPED`.
9. **Ask the owner about CI**: turning it on is the owner's decision, taken once any secret its
   workflows read exists, and is recorded in `docs/decisions.md` either way. If it is on: rename
   `.github/workflows/ci.yml.example` to `ci.yml`, pin its actions to commit shas, and fill its
   placeholders; it runs the same gate. Do the same for `dependency-audit.yml.example` once
   `tools/audit.conf` names a scanner. If it stays off, leave the `.example` files as they are.
   Either way, fill the "Current state" block of rule 16 to match.
   Fill `.github/CODEOWNERS` with the user or team that reviews each path.
10. **Prove bootstrapping is complete**: choose the register prefix in `issues.md` (replace its
   PREFIX placeholder, capitals and digits) and set its used-ids footer to `<PREFIX>-0`; then
   `./tools/check-placeholders.sh` passes - no `<<FILL: ...>>`
   marker remains outside the template files that keep them on purpose.
11. **Delete this file** (`bootstrap.md`) - the project is initialized.

## What stays

The rules in [`.cursor/rules/`](.cursor/rules/), the empty registers ([`TODO.md`](TODO.md),
[`issues.md`](issues.md), [`CHANGELOG.md`](CHANGELOG.md)), and the agent indexes
([`CLAUDE.md`](CLAUDE.md), [`AGENTS.md`](AGENTS.md)) all stay - they are how the project runs from
here. Only `bootstrap.md` is removed once bootstrapping is done.
