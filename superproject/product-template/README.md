# `<<FILL: PRODUCT_NAME>>`

`<One to three sentences: what this product is, what it does, and who it serves.>`

This repository is a **git submodule** of the [`<<FILL: WORKSPACE_NAME>>`](<<FILL: ROOT_REMOTE_URL>>) workspace
superproject, which holds the canonical cross-product contracts and the shared engineering rules.

See [`ARCHITECTURE.md`](ARCHITECTURE.md) for this product's structure and its side of the
contract, [`SETUP.md`](SETUP.md) to get running locally, [`CODE_STYLE.md`](CODE_STYLE.md) for
conventions, [`TODO.md`](TODO.md) for active tasks, and [`issues.md`](issues.md) for known open
defects. Agents start at [`AGENTS.md`](AGENTS.md) or [`CLAUDE.md`](CLAUDE.md).

## Stack

| Concern | Choice | Version |
|---------|--------|---------|
| Language | `<<FILL: LANGUAGE>>` | `<<FILL: VERSION>>` |
| Framework | `<<FILL: FRAMEWORK>>` | `<<FILL: VERSION>>` |
| Build / package manager | `<<FILL: TOOL>>` | `<<FILL: VERSION>>` |
| Test runner | `<<FILL: TOOL>>` | `<<FILL: VERSION>>` |
| Lint / format | `<<FILL: TOOL>>` | `<<FILL: VERSION>>` |
| Datastore | `<TOOL or none>` | `<<FILL: VERSION>>` |
| Packaging / deployment | `<<FILL: TOOL>>` | `<<FILL: VERSION>>` |

## Local setup

Full instructions are in [`SETUP.md`](SETUP.md). If you have not cloned the workspace yet, start
from the workspace `SETUP.md` - it clones with submodules and then sends you here.

From this directory:

```bash
<<FILL: ENVIRONMENT_CREATE_COMMAND>>
<<FILL: ENVIRONMENT_ACTIVATION_COMMAND>>
<<FILL: INSTALL_COMMAND>>
cp .env.example .env
<<FILL: VERIFY_COMMAND>>
```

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

### Quality gates

```bash
<<FILL: FORMAT_COMMAND>>
<<FILL: LINT_COMMAND>>
<<FILL: TYPECHECK_COMMAND>>
```

### Build

```bash
<<FILL: BUILD_COMMAND>>
```

## Layout

| Path | Holds |
|------|-------|
| `<src>/` | `<<FILL: application source>>` |
| `<src>/<entry>` | `<<FILL: process entry point and wiring>>` |
| `<src>/<domain>/` | `<<FILL: entities, value objects, invariants - depends on nothing>>` |
| `<src>/<services>/` | `<<FILL: use-case orchestration>>` |
| `<src>/<infrastructure>/` | `<<FILL: storage, network clients, external systems>>` |
| `<src>/<interface>/` | `<<FILL: controllers, views, or command-line surface>>` |
| `<tests>/` | `<<FILL: test suite>>` |
| `docs/adr/` | Decision records internal to this product |

Each significant folder carries its own `ARCHITECTURE.md` (§5).

## Implemented surface

`<A short summary of what this product exposes today, linking to the contract in the
workspace-root ARCHITECTURE.md. Never a second copy of the action or endpoint tables - one source
of truth (§17, §19).>`

## Workflow

| Task | Where |
|------|-------|
| Feature or fix here | Branch from `<<FILL: DEFAULT_BRANCH>>`, commit, push, open a pull request |
| Task and context tracking | [`TODO.md`](TODO.md) |
| Defect internal to this product | [`issues.md`](issues.md) |
| Defect in the contract with another product | The **workspace-root** `issues.md` |
| A decision internal to this product | A new ADR in [`docs/adr/`](docs/adr/) |
| A cross-product decision | An ADR in the **workspace-root** `docs/adr/` |
| After a merge (multi-session profile) | `.githooks/post-merge` re-runs each checker whose inputs the merge changed and warns; it never blocks or rewrites |

**Commit here first.** The workspace root records this repository's new commit SHA only after it
is pushed - see the submodule commit order in the workspace `README.md`.

**Agents commit each task by default, with no co-author; `git push` and history rewrites need
explicit approval, except a push that a standing grant in
[rule 01](../.cursor/rules/01-agent-operating-rules.mdc#standing-grants) covers.**

## Status

| Area | State |
|------|-------|
| `<capability>` | `<<FILL: implemented / in progress / planned>>` |

Keep this role-neutral and current. Never write `## Phase N (current)` - it goes stale silently.
