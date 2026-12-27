# `<<FILL: WORKSPACE_NAME>>` (workspace)

This repository is the home for shared context, agent rules, and system documentation that govern
how `<<FILL: PRODUCT_A>>` and `<<FILL: PRODUCT_B>>` are built. It is also a git **superproject**: product source
lives in separate repositories tracked here as **submodules**, so this repository stores only
commit pointers, never product code.

See [`ARCHITECTURE.md`](ARCHITECTURE.md) for topology and the canonical cross-product contracts,
[`SETUP.md`](SETUP.md) to get everything running locally, [`CODE_STYLE.md`](CODE_STYLE.md) for
conventions, [`CONTRIBUTING.md`](CONTRIBUTING.md) for the workflow, [`TODO.md`](TODO.md) for
active tasks, and [`issues.md`](issues.md) for known cross-product defects. Agents start at
[`AGENTS.md`](AGENTS.md) or [`CLAUDE.md`](CLAUDE.md).

## Repositories

| Repository | Path | Remote | Role |
|------------|------|--------|------|
| **This workspace** | `.` | `<<FILL: ROOT_REMOTE_URL>>` | Rules, cross-product docs, submodule pointers |
| **`<<FILL: PRODUCT_A>>`** | [`<product_a>/`](<product_a>/) | `<<FILL: PRODUCT_A_REMOTE_URL>>` | `<<FILL: what it is and does>>` |
| **`<<FILL: PRODUCT_B>>`** | [`<product_b>/`](<product_b>/) | `<<FILL: PRODUCT_B_REMOTE_URL>>` | `<<FILL: what it is and does>>` |

Each product is its own project root: its own `README.md`, `ARCHITECTURE.md`, `CODE_STYLE.md`,
`SETUP.md`, `TODO.md`, `issues.md`, tests, dependency manifest, and commit stream.

## Clone

```bash
git clone --recurse-submodules <<FILL: ROOT_REMOTE_URL>>
```

If you already cloned without submodules, initialise each product path-scoped:

```bash
git submodule update --init -- <product_a>
```

Then follow [`SETUP.md`](SETUP.md), which covers each product's toolchain.

## Daily workflow

| Task | Where |
|------|-------|
| Feature or fix in a product | `cd <product>` -> branch -> commit -> push -> pull request |
| Rules, cross-product docs, or pinning newer child commits | root -> `git add` -> commit -> push |
| Recording new submodule SHAs after children advance | from root: `git add <product_a> <product_b>` then commit |
| Cross-product contract change | Both products **and** root, in one change set, children first |

## Submodule commit order

**Order matters.** The root stores gitlinks - commit SHAs only. Commit and push children
**before** committing and pushing the parent, or clones break looking up SHAs that do not exist
on the child's remote.

1. **Commit** inside each changed product.
2. **Push** those product remotes, so the new SHAs exist on their origin.
3. From the root, **`git add`** the changed submodule paths - this records the new SHAs - plus any
   root meta files.
4. **Commit** on root.
5. **Push** root.

Skip unused steps: one product only means skipping the other; a root-meta-only change means a
root commit and push alone, with no child push and no submodule `git add`.

**Habits.** Keep product commits and pointer bumps as separate commits. Compare gitlinks with
`./tools/check-gitlinks.sh`, never `git submodule status` (it prints the recorded sha, so a product
ahead of its gitlink looks current), and never run a whole-tree `git submodule update`, which
detaches every product at its recorded commit. Run `./tools/check-gitlinks.sh --published` right
before pushing root.

**Agents commit each task by default, with no co-author; `git push` and history rewrites need explicit approval, except a push a standing grant in rule 01 covers.**

## Rules

The canonical rules live in [`.cursor/rules/`](.cursor/rules/) and apply to **every** repository
in this workspace, not just the root. Because Cursor loads rules relative to the folder that is
open, each product also carries a `CLAUDE.md` and `AGENTS.md` whose `## Workspace rules` section
names and links the load-bearing ones, one line each. A product may add its own
`.cursor/rules/*.mdc` for stack-specific conventions; those are **additive** and may tighten a
root rule, never relax it.

## Adding a product

1. Ask first - a new product is a structural decision (§1), and usually deserves an ADR.
2. Create the product's own repository and push an initial commit.
3. From the root: `git submodule add <<FILL: REMOTE_URL>> <path>`, with `<path>` directly under the
   root, never in a nested folder.
4. Stamp it from the template folder: `./apply.sh product <path> --with <profiles>`. It copies
   [`product-template/`](product-template/) filtered by the product's own profiles, installs its
   hooks and writes its `.template-version`. Then fill in every placeholder.
5. Add the product to the tables in this file and in [`ARCHITECTURE.md`](ARCHITECTURE.md).
6. Commit the child first, then the root pointer - per the order above.

## Status

| Area | State |
|------|-------|
| `<capability>` | `<<FILL: implemented / in progress / planned>>` |

Keep this role-neutral and current. Never write `## Phase N (current)` - it goes stale silently.
