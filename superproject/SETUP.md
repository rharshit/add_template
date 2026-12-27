# Local setup (workspace)

Everything needed to go from nothing to a working checkout of this superproject and every product
in it. Each product's own toolchain is covered in **its** `SETUP.md`; this document gets you to
the point where you can follow those, and covers what is specific to working across submodules.

If a step here does not work, that is a bug in this document - fix it in the same change set that
discovers it (§26).

## Prerequisites

Run the tool check first; it lists what is missing on this machine:

```bash
./tools/tool-check.sh
```

| Tool | Version | Check with | Notes |
|------|---------|-----------|-------|
| `git` | 2.31 or later | `git --version` | For `--path-format`, which `tools/workspace-root.sh` uses |
| `bash` | `<3.2 or later>` | `bash --version` | For the hooks in `.githooks/` |
| `perl` | any | `perl -v` | Used by the pre-commit gate for Unicode checks; ships with macOS and most Linux distributions |

Per-product prerequisites - language runtimes, build tools, datastores - are listed in each
product's `SETUP.md`. Install them after cloning, not before: the product docs are the
authoritative list, and they change.

## Get the code

Clone with submodules in one step:

```bash
git clone --recurse-submodules <<FILL: ROOT_REMOTE_URL>>
```

```bash
cd <<FILL: WORKSPACE_DIRECTORY>>
```

If you already cloned without `--recurse-submodules`, the product directories will be empty.
Populate each one, path-scoped:

```bash
git submodule update --init -- <product_a>
git submodule update --init -- <product_b>
```

Verify every product is checked out and at the recorded commit:

```bash
./tools/check-gitlinks.sh
```

Each product should read `current`. `ahead` is normal while you work in a product during a phase;
`not checked out` means the path-scoped init above was skipped.

**Never run `git submodule update --init --recursive` or rely on `git submodule status` in a
working superproject.** Products run ahead of their recorded gitlinks for a whole phase by design.
The first command checks every product out at its recorded commit, detached, so the checkout loses
the commits made since; the second prints the sha the root *records*, so a product five commits
ahead and one in sync look alike. Compare with `./tools/check-gitlinks.sh`, and initialise a missing
product path-scoped: `git submodule update --init -- <product>`.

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

The root pre-commit hook also runs `tools/gate.sh --staged` and, for a staged gitlink bump, each
bumped product's own gate (`tools/check-gate.sh`). The hooks' own tests sit beside them
(`.githooks/*.test.sh`).

**Several sessions at once**: give each its own working tree with
`./tools/seat-worktree.sh create <name>` (multi-session profile), and commit product work in the
product's own checkout or worktree - a root worktree keeps a private copy of each product's objects
([`06-git-and-version-control.mdc`](.cursor/rules/06-git-and-version-control.mdc)).

## Who commits and pushes

One PC can hold several people, GitHub users and projects, so git's PC-wide setting does not
decide who commits here. This project records its own name, email and GitHub user in
`.git-identity`: gitignored, one per PC, asked for before the first commit. The root's file covers
every product; one that commits as somebody else records its own, from inside it, with
`./tools/git-identity.sh --set --here` and the three values.

In a terminal, with suggestions from past commits and the GitHub users this PC logs in as:

```bash
./tools/git-identity.sh --ask
```

In an agent session, just say who it should be, now or whenever it changes: the agent shows the
suggestions, asks, and saves the answer. What is recorded now:

```bash
./tools/git-identity.sh --show
```

The hooks hold every commit and push to it. A commit by another author is stopped once: the
setting is corrected, and the same `git commit` then works. A merge, revert or cherry-pick stopped
that way is finished with `git commit`, and a rebase with `git rebase --continue`: only when that
says you have staged changes does `git commit` come first. An author that came with an existing
commit stays, as in an amend or a cherry-pick. `git am` and `git rebase --apply` run none of these
hooks, so they are not checked.

A push to GitHub over SSH uses the key that logs in as the recorded user, unless this clone or
this PC already sets an ssh command of its own (`--set --ssh-key PATH` replaces it), and a push
that would log in as somebody else is stopped. Over HTTPS git is only told the user name, and the
credential helper decides.

If git stops and asks who you are before any hook has run, `./tools/git-identity.sh --apply`
writes the recorded values into this clone.

A product whose `.git` is a folder rather than a file is a project of its own here, not covered by
the root's file; `git submodule absorbgitdirs <product>` joins it to the workspace.

## Verify

The workspace is set up correctly when each product's own verification step passes. Run each
product's test suite from inside that product, in its activated environment:

```bash
cd <product_a> && <<FILL: ACTIVATION_COMMAND>> && <<FILL: TEST_COMMAND>>
```

```bash
cd <product_b> && <<FILL: ACTIVATION_COMMAND>> && <<FILL: TEST_COMMAND>>
```

Or run each product's verification gate, which reads its commands from `tools/gate.conf`:

```bash
cd <product_a> && ./tools/gate.sh --tests && cd ..
```

`<If the products must run together to be meaningfully verified - a client against a service -
give that end-to-end check here: what to start, in what order, and what a healthy result looks
like.>`

## Working across submodules

| Task | Command |
|------|---------|
| See which submodules have local changes | `git submodule foreach --recursive 'git status --short'` |
| Compare every gitlink with its product's checkout | `./tools/check-gitlinks.sh` |
| Before pushing root: is every recorded commit on a remote? | `./tools/check-gitlinks.sh --published` |
| Initialise one missing product | `git submodule update --init -- <product>` |
| Move one product to the commit root records, deliberately | `git -C <product> checkout <sha>` after checking `check-gitlinks.sh` |
| Run a command in every submodule | `git submodule foreach '<command>'` |

**A submodule is a full repository.** Inside one, git behaves normally: it has its own branches,
its own remote, and its own history. Commit inside it, push it, and only then record the new
pointer at root - see the submodule commit order in [`README.md`](README.md).

**A submodule checkout is detached by default.** After a path-scoped init, you are on a
specific commit rather than a branch. Check out a branch before making changes, or the commit will
be hard to find afterwards:

```bash
cd <product_a> && git checkout <<FILL: DEFAULT_BRANCH>>
```

## Troubleshooting

| Symptom | Cause | Fix |
|---------|-------|-----|
| Product directory is empty after clone | Cloned without `--recurse-submodules` | `git submodule update --init -- <product>` |
| `check-gitlinks.sh` reports `not checked out` | Product not initialised | `git submodule update --init -- <product>` |
| `check-gitlinks.sh` reports `ahead` | Product has commits the root has not recorded | Normal during a phase; bump the gitlink once at the phase boundary |
| Root shows a submodule as modified with no changes inside | The product is on a different commit than root records | `./tools/check-gitlinks.sh`; commit the pointer deliberately |
| A product is suddenly detached and its recent commits seem gone | A whole-tree `git submodule update` moved it to the recorded gitlink | `git -C <product> checkout <branch>`; the branch still holds the commits |
| Commits inside a product seem to disappear | The submodule was in detached HEAD | `git reflog` inside the submodule; check out a branch before working |
| A collaborator's clone fails resolving a submodule commit | Root was pushed before the child | Push the child now; never push root first (§14) |
| Hooks do not run inside a product | Hooks are per-repository | Run `./tools/install-git-hooks.sh` inside that product too |
| `<<FILL: product-specific failure>>` | | See that product's `SETUP.md` troubleshooting table |

## Next steps

- Read [`README.md`](README.md) for the workspace layout and [`ARCHITECTURE.md`](ARCHITECTURE.md)
  for the cross-product contracts.
- Read [`CODE_STYLE.md`](CODE_STYLE.md) and the rules in [`.cursor/rules/`](.cursor/rules/) before
  writing code, and [`CONTRIBUTING.md`](CONTRIBUTING.md) before opening a pull request.
- Check [`TODO.md`](TODO.md) for active work and [`issues.md`](issues.md) for known cross-product
  defects. Each product has its own of both.
- If you are an AI agent, start at [`AGENTS.md`](AGENTS.md) or [`CLAUDE.md`](CLAUDE.md).
