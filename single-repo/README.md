# `<<FILL: PROJECT_NAME>>`

`<One to three sentences: what this project is, what it does, and who it serves.>`

See [`ARCHITECTURE.md`](ARCHITECTURE.md) for topology and contracts, [`SETUP.md`](SETUP.md) to get
running locally, [`CODE_STYLE.md`](CODE_STYLE.md) for conventions,
[`CONTRIBUTING.md`](CONTRIBUTING.md) for the workflow, [`TODO.md`](TODO.md) for active tasks, and
[`issues.md`](issues.md) for known open defects. Agents start at
[`AGENTS.md`](AGENTS.md) or [`CLAUDE.md`](CLAUDE.md).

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

Full instructions, including prerequisites and troubleshooting, are in [`SETUP.md`](SETUP.md).
The short version, from a clean clone:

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
| `docs/adr/` | Architecture Decision Records |
| `.cursor/rules/` | The canonical agent and engineering rules |

Each significant folder carries its own `ARCHITECTURE.md` (§5).

## Workflow

| Task | Where |
|------|-------|
| Feature or fix | Branch from `<<FILL: DEFAULT_BRANCH>>`, commit, open a pull request |
| Task and context tracking | [`TODO.md`](TODO.md) |
| Known open defects and risks | [`issues.md`](issues.md) |
| A decision worth recording | A new ADR in [`docs/adr/`](docs/adr/) |
| User-visible change | [`CHANGELOG.md`](CHANGELOG.md), under `## [Unreleased]` |

The default branch is protected: changes land through a reviewed pull request that passes CI.
The merge bar is the Definition of Done in [`CONTRIBUTING.md`](CONTRIBUTING.md).

**Agents commit each task by default, with no co-author; `git push` and history rewrites need explicit approval, except a push a standing grant in rule 01 covers.**

## Status

| Area | State |
|------|-------|
| `<capability>` | `<<FILL: implemented / in progress / planned>>` |
| `<capability>` | `<<FILL: implemented / in progress / planned>>` |

Keep this section role-neutral and current. Never write `## Phase N (current)` - it goes stale
silently. Update this table in the same change set as the code.

## License

`<<FILL: LICENSE>>` - see [`LICENSE`](LICENSE).
