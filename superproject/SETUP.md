# Local setup (workspace)

Everything needed to go from nothing to a working checkout of this superproject and every product
in it. Each product's own toolchain is covered in **its** `SETUP.md`; this document gets you to
the point where you can follow those, and covers what is specific to working across submodules.

If a step here does not work, that is a bug in this document - fix it in the same change set that
discovers it (§26).

## Prerequisites

| Tool | Version | Check with | Notes |
|------|---------|-----------|-------|
| `git` | `<2.13 or later>` | `git --version` | The submodule commands below assume a modern git |
| `bash` | `<3.2 or later>` | `bash --version` | For the hooks in `.githooks/` |
| `perl` | any | `perl -v` | Used by the pre-commit gate for Unicode checks; ships with macOS and most Linux distributions |

Per-product prerequisites - language runtimes, build tools, datastores - are listed in each
product's `SETUP.md`. Install them after cloning, not before: the product docs are the
authoritative list, and they change.

## Get the code

Clone with submodules in one step:

```bash
git clone --recurse-submodules <ROOT_REMOTE_URL>
```

```bash
cd <WORKSPACE_DIRECTORY>
```

If you already cloned without `--recurse-submodules`, the product directories will be empty.
Populate them:

```bash
git submodule update --init --recursive
```

Verify every submodule is present and at the recorded commit:

```bash
git submodule status
```

Each line should show a SHA and a path with **no** leading marker. A leading `-` means the
submodule is not initialized; a leading `+` means the checked-out commit differs from the one the
root records.

## Per-product setup

Each product is an independent project with its own toolchain and its own isolated environment.
**Never** install a product's dependencies from the workspace root, and never share one
environment across products.

```bash
cd <product_a>
```

Follow [`<product_a>/SETUP.md`](<product_a>/SETUP.md), then return with `cd ..`.

```bash
cd <product_b>
```

Follow [`<product_b>/SETUP.md`](<product_b>/SETUP.md), then return with `cd ..`.

## Git hooks

Install the pre-commit gate once per clone. It checks for emojis, secrets, trailing whitespace,
tabs, missing trailing newlines, untagged code fences, and Conventional Commit format.

```bash
./tools/install-git-hooks.sh
```

**Hooks are per-repository.** Installing them at the root does **not** install them in the
submodules. Install them in each product too:

```bash
cd <product_a> && ./tools/install-git-hooks.sh && cd ..
```

```bash
cd <product_b> && ./tools/install-git-hooks.sh && cd ..
```

## Verify

The workspace is set up correctly when each product's own verification step passes. Run each
product's test suite from inside that product, in its activated environment:

```bash
cd <product_a> && <ACTIVATION_COMMAND> && <TEST_COMMAND>
```

```bash
cd <product_b> && <ACTIVATION_COMMAND> && <TEST_COMMAND>
```

`<If the products must run together to be meaningfully verified - a client against a service -
give that end-to-end check here: what to start, in what order, and what a healthy result looks
like.>`

## Working across submodules

| Task | Command |
|------|---------|
| See which submodules have local changes | `git submodule foreach --recursive 'git status --short'` |
| Update every submodule to the commit root records | `git submodule update --init --recursive` |
| Pull the latest root and sync submodules | `git pull && git submodule update --init --recursive` |
| See which submodules moved since the last root commit | `git submodule status` |
| Run a command in every submodule | `git submodule foreach '<command>'` |

**A submodule is a full repository.** Inside one, git behaves normally: it has its own branches,
its own remote, and its own history. Commit inside it, push it, and only then record the new
pointer at root - see the submodule commit order in [`README.md`](README.md).

**A submodule checkout is detached by default.** After `git submodule update`, you are on a
specific commit rather than a branch. Check out a branch before making changes, or the commit will
be hard to find afterwards:

```bash
cd <product_a> && git checkout <DEFAULT_BRANCH>
```

## Troubleshooting

| Symptom | Cause | Fix |
|---------|-------|-----|
| Product directory is empty after clone | Cloned without `--recurse-submodules` | `git submodule update --init --recursive` |
| `git submodule status` shows a leading `-` | Submodule not initialized | `git submodule update --init --recursive` |
| `git submodule status` shows a leading `+` | Checked-out commit differs from the recorded gitlink | Intentional while working there; otherwise `git submodule update` |
| Root shows a submodule as modified with no changes inside | The submodule is on a different commit than root records | `git submodule status`; commit the pointer deliberately, or `git submodule update` to discard |
| Commits inside a product seem to disappear | The submodule was in detached HEAD | `git reflog` inside the submodule; check out a branch before working |
| A collaborator's clone fails resolving a submodule commit | Root was pushed before the child | Push the child now; never push root first (§14) |
| Hooks do not run inside a product | Hooks are per-repository | Run `./tools/install-git-hooks.sh` inside that product too |
| `<product-specific failure>` | | See that product's `SETUP.md` troubleshooting table |

## Next steps

- Read [`README.md`](README.md) for the workspace layout and [`ARCHITECTURE.md`](ARCHITECTURE.md)
  for the cross-product contracts.
- Read [`CODE_STYLE.md`](CODE_STYLE.md) and the rules in [`.cursor/rules/`](.cursor/rules/) before
  writing code, and [`CONTRIBUTING.md`](CONTRIBUTING.md) before opening a pull request.
- Check [`TODO.md`](TODO.md) for active work and [`issues.md`](issues.md) for known cross-product
  defects. Each product has its own of both.
- If you are an AI agent, start at [`AGENTS.md`](AGENTS.md) or [`CLAUDE.md`](CLAUDE.md).
