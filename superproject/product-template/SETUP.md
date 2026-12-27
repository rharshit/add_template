# Local setup - `<<FILL: PRODUCT_NAME>>`

Everything needed to go from a clean clone to a passing test suite for **this product**, with no
tribal knowledge. If a step here does not work, that is a bug in this document - fix it in the
same change set that discovers it (§26).

This product is normally checked out as a **submodule** of the `<<FILL: WORKSPACE_NAME>>` workspace. Start
from the workspace `SETUP.md` if you have not cloned yet; it handles
`git clone --recurse-submodules` and then sends you here. Everything below also works when this
repository is cloned standalone.

Every command below must have been **actually run** on a clean machine or container. A setup
guide assembled from memory is a guess.

## Prerequisites

Run the workspace's tool check first, from this directory; it lists what is missing on this machine:

```bash
../tools/tool-check.sh
```

Install these first. Versions are not suggestions: a different major version will fail in ways
that are hard to diagnose.

| Tool | Version | Check with | Notes |
|------|---------|-----------|-------|
| `<<FILL: language runtime>>` | `<<FILL: exact version>>` | `<<FILL: version command>>` | `<<FILL: how to install it>>` |
| `<<FILL: build or package manager>>` | `<<FILL: exact version>>` | `<<FILL: version command>>` | |
| `git` | `<2.x or later>` | `git --version` | |
| `<<FILL: datastore, if needed locally>>` | `<version>` | `<<FILL: version command>>` | `<<FILL: or: use the container setup below>>` |
| `<<FILL: container runtime, if used>>` | `<version>` | `<<FILL: version command>>` | |

`shellcheck` and `shfmt` are needed to commit any shell file. The workspace's tool check marks
them mandatory: [`tools/gate.sh`](tools/gate.sh) runs both on every shell file, a missing one
leaves the gate incomplete (exit 3), and the pre-commit hook refuses the commit until it is
installed.

`<Note any platform differences here: a different install path, a different shell, a different
activation command on Windows versus macOS and Linux.>`

## Get the code

Normally this directory already exists, populated by the workspace clone. To work on this
repository standalone:

```bash
git clone <<FILL: PRODUCT_REMOTE_URL>>
```

```bash
cd <<FILL: PRODUCT_DIRECTORY>>
```

## Environment

**Always work inside the project's isolated environment.** Never install into a system-wide
interpreter, runtime, or package directory, and never invoke a binary inside the environment
directory by path as a substitute for activating it - that works once and silently breaks
anything that shells out.

Create it, if it does not already exist:

```bash
<<FILL: ENVIRONMENT_CREATE_COMMAND>>
```

Activate it, in every shell session where you run project commands:

```bash
<<FILL: ENVIRONMENT_ACTIVATION_COMMAND>>
```

`<If the activation command differs by platform, give each one here, clearly labelled.>`

Confirm you are in it before continuing:

```bash
<<FILL: COMMAND_THAT_PRINTS_THE_ACTIVE_TOOLCHAIN_PATH>>
```

The path printed must be inside the project directory. If it is not, activation did not take
effect - do not continue.

## Install

```bash
<<FILL: INSTALL_COMMAND_INCLUDING_DEVELOPMENT_DEPENDENCIES>>
```

This installs from the committed lockfile, so everyone gets identical versions. If it reports
that the manifest and lockfile disagree, do not work around it - resolve it, because it means
someone changed the manifest without updating the lock.

## Configure

Copy the example environment file and fill in the values:

```bash
cp .env.example .env
```

`.env` is **never** committed. `.env.example` **always** is, and it carries every key with a
comment and a non-secret placeholder.

| Variable | Required | What it is | Where to get it |
|----------|----------|------------|-----------------|
| `<<FILL: KEY>>` | yes | `<description>` | `<source>` |
| `<<FILL: KEY>>` | no | `<<FILL: description, and the default>>` | |

`<Any additional configuration: a local datastore to start, a certificate to trust, a service to
run alongside. Give the commands.>`

## Verify

This is the step that proves the setup works. Run it before making any change, so you know
whether a later failure is yours.

```bash
<<FILL: TEST_COMMAND>>
```

Expected: `<<FILL: the exact success signal - for example, all tests pass with no failures and no
errors>>`.

```bash
<<FILL: RUN_COMMAND>>
```

Expected: `<<FILL: what a healthy start looks like - the log line, the port, the window, or the health
response>>`.

If both succeed, the setup is complete.

## Everyday commands

### Run

```bash
<<FILL: RUN_COMMAND>>
```

### Test

```bash
<<FILL: TEST_COMMAND>>
```

```bash
<<FILL: SINGLE_TEST_COMMAND>>
```

The verification gate - format check, lint, type check, and with `--tests` the targeted tests and
the shipped self-tests; `--full` adds the guard pack and the full suite (rule 17):

```bash
./tools/gate.sh --tests
```

```bash
<<FILL: TEST_WITH_COVERAGE_COMMAND>>
```

### Quality gates

These are the same commands CI runs. Run them before opening a pull request.

```bash
<<FILL: FORMAT_COMMAND>>
```

```bash
<<FILL: LINT_COMMAND>>
```

```bash
<<FILL: TYPECHECK_COMMAND>>
```

```bash
<<FILL: SECURITY_SCAN_COMMAND>>
```

### Build

```bash
<<FILL: BUILD_COMMAND>>
```

Output lands in `<<FILL: PATH>>`.

## Git hooks

Install the pre-commit gate once, per clone. It checks for emojis, secrets, trailing whitespace,
tabs, missing trailing newlines, and Conventional Commit format - the mechanical parts of the
rules, so review can spend its attention on the rest.

```bash
./tools/install-git-hooks.sh
```

Hooks live in `.githooks/` and are version controlled, so everyone gets the same checks. The
pre-commit hook also runs `tools/gate.sh --staged`, and the hooks' own tests sit beside them
(`.githooks/*.test.sh`). The post-merge hook ships with the multi-session profile only, and only
warns: after a merge it re-runs each checker whose inputs the merge changed (the `issues.md`
register, for example) and prints what drifted. It never blocks a merge or rewrites a file; the
rebuild is a task you commit.

**Several sessions at once**: give each its own working tree with the workspace's
`../tools/seat-worktree.sh create <name>` (multi-session profile) - two sessions in one folder
share one index and one build output (workspace rule 09,
`../.cursor/rules/09-multi-session-work.mdc`).

**Hooks are per-repository.** Installing them in the workspace root does **not** install them
here. Run the command above inside this directory as well.

## Who commits and pushes

One PC can hold several people, GitHub users and projects, so git's PC-wide setting does not
decide who commits here. This project records its own name, email and GitHub user in
`.git-identity`: gitignored, one per PC, asked for before the first commit. Inside the workspace
the root's file covers this product; to commit here as somebody else, use `./tools/git-identity.sh
--set --here` and the three values.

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

## Troubleshooting

| Symptom | Cause | Fix |
|---------|-------|-----|
| `<<FILL: command not found>>` | The environment is not activated | Re-run the activation command in this shell |
| `<<FILL: wrong version reported>>` | A system-wide toolchain is shadowing the project one | Check the toolchain path; deactivate and re-activate |
| `<<FILL: install fails resolving dependencies>>` | Manifest and lockfile disagree | Do not work around it; regenerate the lock deliberately and review the diff |
| `<<FILL: tests fail immediately on a fresh clone>>` | Configuration missing | Confirm `.env` exists and every required key has a value |
| `<<FILL: tests pass locally but fail in CI>>` | An environment assumption: timezone, locale, ordering, or a real network call | See the determinism rules in the workspace-root `.cursor/rules/04-tdd-and-testing.mdc` |
| `<<FILL: a test passes alone but fails in the suite>>` | Shared state or order dependence | Each test must create what it needs and reset shared singletons |
| `<<FILL: intermittent failure>>` | A timing assumption or a real race | Stress-loop the file with caching disabled; do not re-run until green |
| `<<FILL: hooks do not run>>` | Hooks path not configured for this clone | Re-run `./tools/install-git-hooks.sh` |

`<Add the failures your newcomers actually hit. This table is only useful if it reflects real
experience - add to it every time someone gets stuck.>`

## Next steps

- Read [`README.md`](README.md) for what this product is and [`ARCHITECTURE.md`](ARCHITECTURE.md)
  for how it is put together.
- Read [`CODE_STYLE.md`](CODE_STYLE.md) before writing code, and the workspace
  `CONTRIBUTING.md` before opening a pull request.
- Read the workspace-root `ARCHITECTURE.md` before touching anything that crosses to another
  product - it is canonical for those contracts.
- Check [`TODO.md`](TODO.md) for active work and [`issues.md`](issues.md) for known open defects.
- If you are an AI agent, start at [`AGENTS.md`](AGENTS.md) or [`CLAUDE.md`](CLAUDE.md).
