# `<PROJECT_NAME>`

`<One to three sentences: what this project is, what it does, and who it serves.>`

See [`ARCHITECTURE.md`](ARCHITECTURE.md) for topology and contracts, [`SETUP.md`](SETUP.md) to get
running locally, [`CODE_STYLE.md`](CODE_STYLE.md) for conventions,
[`CONTRIBUTING.md`](CONTRIBUTING.md) for the workflow, [`TODO.md`](TODO.md) for active tasks, and
[`issues.md`](issues.md) for known open defects. Agents start at
[`AGENTS.md`](AGENTS.md) or [`CLAUDE.md`](CLAUDE.md).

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

Full instructions, including prerequisites and troubleshooting, are in [`SETUP.md`](SETUP.md).
The short version, from a clean clone:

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
| `docs/adr/` | Architecture Decision Records |
| `.cursor/rules/` | The canonical agent and engineering rules |

Each significant folder carries its own `ARCHITECTURE.md` (§5).

## Workflow

| Task | Where |
|------|-------|
| Feature or fix | Branch from `<DEFAULT_BRANCH>`, commit, open a pull request |
| Task and context tracking | [`TODO.md`](TODO.md) |
| Known open defects and risks | [`issues.md`](issues.md) |
| A decision worth recording | A new ADR in [`docs/adr/`](docs/adr/) |
| User-visible change | [`CHANGELOG.md`](CHANGELOG.md), under `## [Unreleased]` |

The default branch is protected: changes land through a reviewed pull request that passes CI.
The merge bar is the Definition of Done in [`CONTRIBUTING.md`](CONTRIBUTING.md).

**Agents commit each task by default, with no co-author; `git push` and history rewrites need explicit approval.**

## Status

| Area | State |
|------|-------|
| `<capability>` | `<implemented / in progress / planned>` |
| `<capability>` | `<implemented / in progress / planned>` |

Keep this section role-neutral and current. Never write `## Phase N (current)` - it goes stale
silently. Update this table in the same change set as the code.

## License

`<LICENSE>` - see [`LICENSE`](LICENSE).
