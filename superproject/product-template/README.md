# `<PRODUCT_NAME>`

`<One to three sentences: what this product is, what it does, and who it serves.>`

This repository is a **git submodule** of the [`<WORKSPACE_NAME>`](<ROOT_REMOTE_URL>) workspace
superproject, which holds the canonical cross-product contracts and the shared engineering rules.

See [`ARCHITECTURE.md`](ARCHITECTURE.md) for this product's structure and its side of the
contract, [`SETUP.md`](SETUP.md) to get running locally, [`CODE_STYLE.md`](CODE_STYLE.md) for
conventions, [`TODO.md`](TODO.md) for active tasks, and [`issues.md`](issues.md) for known open
defects. Agents start at [`AGENTS.md`](AGENTS.md) or [`CLAUDE.md`](CLAUDE.md).

## Stack

| Concern | Choice | Version |
|---------|--------|---------|
| Language | `<LANGUAGE>` | `<VERSION>` |
| Framework | `<FRAMEWORK>` | `<VERSION>` |
| Build / package manager | `<TOOL>` | `<VERSION>` |
| Test runner | `<TOOL>` | `<VERSION>` |
| Lint / format | `<TOOL>` | `<VERSION>` |
| Datastore | `<TOOL or none>` | `<VERSION>` |
| Packaging / deployment | `<TOOL>` | `<VERSION>` |

## Local setup

Full instructions are in [`SETUP.md`](SETUP.md). If you have not cloned the workspace yet, start
from the workspace `SETUP.md` - it clones with submodules and then sends you here.

From this directory:

```bash
<ENVIRONMENT_CREATE_COMMAND>
<ENVIRONMENT_ACTIVATION_COMMAND>
<INSTALL_COMMAND>
cp .env.example .env
<VERIFY_COMMAND>
```

### Run

```bash
<RUN_COMMAND>
```

### Test

```bash
<TEST_COMMAND>
```

```bash
<SINGLE_TEST_COMMAND>
```

### Quality gates

```bash
<FORMAT_COMMAND>
<LINT_COMMAND>
<TYPECHECK_COMMAND>
```

### Build

```bash
<BUILD_COMMAND>
```

## Layout

| Path | Holds |
|------|-------|
| `<src>/` | `<application source>` |
| `<src>/<entry>` | `<process entry point and wiring>` |
| `<src>/<domain>/` | `<entities, value objects, invariants - depends on nothing>` |
| `<src>/<services>/` | `<use-case orchestration>` |
| `<src>/<infrastructure>/` | `<storage, network clients, external systems>` |
| `<src>/<interface>/` | `<controllers, views, or command-line surface>` |
| `<tests>/` | `<test suite>` |
| `docs/adr/` | Decision records internal to this product |

Each significant folder carries its own `ARCHITECTURE.md` (§5).

## Implemented surface

`<A short summary of what this product exposes today, linking to the contract in the
workspace-root ARCHITECTURE.md. Never a second copy of the action or endpoint tables - one source
of truth (§17, §19).>`

## Workflow

| Task | Where |
|------|-------|
| Feature or fix here | Branch from `<DEFAULT_BRANCH>`, commit, push, open a pull request |
| Task and context tracking | [`TODO.md`](TODO.md) |
| Defect internal to this product | [`issues.md`](issues.md) |
| Defect in the contract with another product | The **workspace-root** `issues.md` |
| A decision internal to this product | A new ADR in [`docs/adr/`](docs/adr/) |
| A cross-product decision | An ADR in the **workspace-root** `docs/adr/` |

**Commit here first.** The workspace root records this repository's new commit SHA only after it
is pushed - see the submodule commit order in the workspace `README.md`.

**Agents commit each task by default, with no co-author; `git push` and history rewrites need explicit approval.**

## Status

| Area | State |
|------|-------|
| `<capability>` | `<implemented / in progress / planned>` |

Keep this role-neutral and current. Never write `## Phase N (current)` - it goes stale silently.
