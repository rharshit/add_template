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
8. **Delete this file** (`bootstrap.md`).

Commit and push order across the submodule and the workspace root follows the rules
([`../.cursor/rules/06-git-and-version-control.mdc`](../.cursor/rules/06-git-and-version-control.mdc)):
this repository commits and pushes **first**, the workspace root records the new gitlink **after**.

## What stays

Any product-local `.cursor/rules/*.mdc`, the empty registers, and the agent indexes stay. Only
`bootstrap.md` is removed once this product is initialized.
