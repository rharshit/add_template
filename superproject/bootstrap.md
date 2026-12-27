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
3. **Confirm who commits.** Run `./tools/git-identity.sh --show`. When none is recorded, show the
   user what `./tools/git-identity.sh --suggest` lists, ask for the name, email and GitHub user
   this workspace commits and pushes as, and save the answer with `--set`; it covers every
   product. Every commit below is stopped until then.

## Initialize, one task per commit

Each step is its own task and its own commit
([`.cursor/rules/07-task-execution-workflow.mdc`](.cursor/rules/07-task-execution-workflow.mdc)):

1. **Fill `.cursor/rules/00-master-guidelines.mdc` `## Repository shape`** - the repository table,
   one row per product, and the facts table under it.
2. **Fill [`README.md`](README.md)** and [`CLAUDE.md`](CLAUDE.md) / [`AGENTS.md`](AGENTS.md) - the
   product table and the one-line topology statement.
3. **Fill the workspace-root [`ARCHITECTURE.md`](ARCHITECTURE.md)** - `## System topology`, the
   cross-product `## Communication`, and the canonical contract.
4. **Fill [`SETUP.md`](SETUP.md)** - submodule bootstrap (path-scoped `git submodule update --init -- <product>`,
   checked with `./tools/check-gitlinks.sh`), the git-hooks install, and how to run the whole system locally (§26,
   [`.cursor/rules/15-dependencies-and-environment.mdc`](.cursor/rules/15-dependencies-and-environment.mdc)).
5. **Add each product as a submodule** (a `§1` decision each), then stamp it from the template with
   `./apply.sh product <path> --with <profiles>` (run from the template folder; it copies
   [`product-template/`](product-template/) filtered by the product's own profiles and writes the
   product's `.template-version`); initialize each product through its own `bootstrap.md`.
6. **Fill [`CODE_STYLE.md`](CODE_STYLE.md)** - the product table and the toolchain table of
   `## Toolchain and environment` first, since the next step reads its commands there, then every
   other marker in it.
7. **Fill `tools/gate.conf`** with the format, lint, type-check and test commands from
   `CODE_STYLE.md`, and run `./tools/gate.sh --tests` until it passes with nothing important
   `SKIPPED`.
8. **Ask the owner about CI**: turning it on is the owner's decision, taken once the secrets its
   workflows read exist - here the `SUBMODULE_TOKEN` secret, a read-only token the workflows use
   to check out the product submodules - and is recorded in `docs/decisions.md` either way. If it
   is on: rename `.github/workflows/ci.yml.example` to `ci.yml`, pin its actions to commit shas,
   and fill its placeholders; it runs the same gate. Do the same for
   `dependency-audit.yml.example` once `tools/audit.conf` names a scanner. If it stays off, leave
   the `.example` files as they are; `./tools/check-placeholders.sh` skips them. Either way, fill
   the "Current state" block of rule 16 to match.
   Fill `.github/CODEOWNERS` with the user or team that reviews each path.
9. **Prove bootstrapping is complete**: set the root register's used-ids footer in `issues.md` to
   `X-0`; then `./tools/check-placeholders.sh` passes - no `<<FILL: ...>>`
   marker remains outside the template files that keep them on purpose.
10. **Delete this file** (`bootstrap.md`) - the project is initialized.

## What stays

The rules, the empty root registers, and the agent indexes stay. [`product-template/`](product-template/)
stays - it is the seed for future products. Only `bootstrap.md` is removed.
