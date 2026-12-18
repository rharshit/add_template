# Bootstrap

This file guides the **first prompt** on a freshly-seeded, not-yet-initialized **workspace
superproject** - the state where the workspace docs still contain `<<FILL: ...>>` values. Work
through it once, then delete it: a bootstrapped workspace has no `bootstrap.md`.

The workspace root holds shared rules, cross-product contracts, and submodule pointers - **no
product source**. Adding a product, choosing the cross-product transport, or setting the topology is
a `§1` decision - **ask the user before choosing**.

## Before touching code

1. **Confirm the workspace identity**: name, purpose, remote URL, default branch.
2. **Confirm the products** it will track: for each, its name, purpose, stack, remote URL, and role;
   and the **communication topology** between them (who talks to whom, over what transport).

## Initialize, one task per commit

Each step is its own task and its own commit
([`.cursor/rules/07-task-execution-workflow.mdc`](.cursor/rules/07-task-execution-workflow.mdc)):

1. **Fill [`README.md`](README.md)** and [`CLAUDE.md`](CLAUDE.md) / [`AGENTS.md`](AGENTS.md) - the
   product table and the one-line topology statement.
2. **Fill the workspace-root [`ARCHITECTURE.md`](ARCHITECTURE.md)** - `## System topology`, the
   cross-product `## Communication`, and the canonical contract.
3. **Fill [`SETUP.md`](SETUP.md)** - submodule bootstrap (path-scoped `git submodule update --init -- <product>`,
   checked with `./tools/check-gitlinks.sh`), the git-hooks install, and how to run the whole system locally (§26,
   [`.cursor/rules/15-dependencies-and-environment.mdc`](.cursor/rules/15-dependencies-and-environment.mdc)).
4. **Add each product as a submodule** (a `§1` decision each), starting each from
   [`product-template/`](product-template/); initialize each product through its own `bootstrap.md`.
5. **Fill `tools/gate.conf`** with the format, lint, type-check and test commands from
   `CODE_STYLE.md`, and run `./tools/gate.sh --tests` until it passes with nothing important
   `SKIPPED`.
6. **Activate CI**: rename `.github/workflows/ci.yml.example` to `ci.yml`, pin its actions to
   commit shas, and fill its placeholders; it runs the same gate. Do the same for
   `dependency-audit.yml.example` once `tools/audit.conf` names a scanner. If the owner decides to
   keep CI off for now, record that in `docs/decisions.md` and leave the `.example` files as they
   are. Either way, fill the "Current state" block of rule 16 to match.
   Fill `.github/CODEOWNERS` with the user or team that reviews each path.
7. **Prove bootstrapping is complete**: set the root register's used-ids footer in `issues.md` to
   `X-0`; then `./tools/check-placeholders.sh` passes - no `<<FILL: ...>>`
   marker remains outside the template files that keep them on purpose.
8. **Delete this file** (`bootstrap.md`) - the project is initialized.

## What stays

The rules, the empty root registers, and the agent indexes stay. [`product-template/`](product-template/)
stays - it is the seed for future products. Only `bootstrap.md` is removed.
