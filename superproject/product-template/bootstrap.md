# Bootstrap

This file guides the **first prompt** on a freshly-added, not-yet-initialized **product** in the
`<<FILL: WORKSPACE_NAME>>` workspace - the state where this product's docs still contain `<<FILL: ...>>`
values. Work through it once, then delete it: a bootstrapped product has no `bootstrap.md`.

This repository is a **git submodule**. A fresh checkout is in detached HEAD - **check out a branch
first**, or your commits will be hard to find. The canonical rules live in the **workspace root**
`.cursor/rules/`; read the `## Workspace rules` section of [`CLAUDE.md`](CLAUDE.md) /
[`AGENTS.md`](AGENTS.md) before starting. Choosing this product's stack is a `§1` decision - **ask
the user before choosing one**.

## Before touching code

1. **Confirm the stack** for this product: language(s), framework(s), versions, application kind,
   and whether it has a user interface. Products in one workspace may use different stacks.
2. **Confirm the product identity**: name, one-line purpose, the remote URL for this submodule, and
   the cross-product contracts it will expose or consume (workspace-root `ARCHITECTURE.md`).
3. **Confirm who commits.** Run `./tools/git-identity.sh --show`. The workspace root's answer
   covers this product. When none is recorded, show the user what `./tools/git-identity.sh
   --suggest` lists, ask for the name, email and GitHub user this project commits and pushes as,
   and save the answer with `--set`. Every commit below is stopped until then.

## Initialize, one task per commit

Each step is its own task and its own commit
([`../.cursor/rules/07-task-execution-workflow.mdc`](../.cursor/rules/07-task-execution-workflow.mdc)):

1. **Check out a branch** in this submodule.
2. **Fill [`README.md`](README.md)** - what this product is, its stack, and its `## Status`.
3. **Fill [`CODE_STYLE.md`](CODE_STYLE.md) `## Toolchain and environment`** - this product's
   concrete toolchain and commands.
4. **Fill [`SETUP.md`](SETUP.md)** - and run each command on a clean checkout, including the
   **verify** step.
5. **Fill [`ARCHITECTURE.md`](ARCHITECTURE.md)** - this product's module layout, and its side of any
   cross-product contract (mirroring the workspace-root `ARCHITECTURE.md`, never diverging).
6. **Create the isolated environment**, install dependencies, pin the toolchain, commit the
   lockfile.
7. **Prove it runs** - the verify command passes and its output was read.
8. **Fill `tools/gate.conf`** with the format, lint, type-check and test commands from
   `CODE_STYLE.md`, and run `./tools/gate.sh --tests` until it passes with nothing important
   `SKIPPED`.
9. **Ask the owner about CI**: turning it on is the owner's decision, taken once any secret its
   workflows read exists, and is recorded in the workspace-root `docs/decisions.md` either way. If
   it is on: rename `.github/workflows/ci.yml.example` to `ci.yml`, pin its actions to commit shas,
   and fill its placeholders; it runs the same gate. Do the same for
   `dependency-audit.yml.example` once `tools/audit.conf` names a scanner. If it stays off, leave
   the `.example` files as they are; `./tools/check-placeholders.sh` skips them.
   Fill `.github/CODEOWNERS` with the user or team that reviews each path.
10. **Prove bootstrapping is complete**: choose the register prefix in `issues.md` (replace its
   PREFIX placeholder, capitals and digits) and set its used-ids footer to `<PREFIX>-0`; then
   `./tools/check-placeholders.sh` passes - no `<<FILL: ...>>`
   marker remains outside the template files that keep them on purpose.
11. **Delete this file** (`bootstrap.md`) - the project is initialized.

Commit and push order across the submodule and the workspace root follows the rules
([`../.cursor/rules/06-git-and-version-control.mdc`](../.cursor/rules/06-git-and-version-control.mdc)):
this repository commits and pushes **first**, the workspace root records the new gitlink **after**.

## What stays

Any product-local `.cursor/rules/*.mdc`, the empty registers, and the agent indexes stay. Only
`bootstrap.md` is removed once this product is initialized.
