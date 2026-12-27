# Code Style - `<<FILL: WORKSPACE_NAME>>` (workspace)

Conventions for this workspace. The canonical rules live in [`.cursor/rules/`](.cursor/rules/);
this file records the **concrete choices** that make those language-agnostic rules executable
here, and it is the **authoritative copy of every shared section**.

Each product has its own `CODE_STYLE.md`. The shared sections below - no-emoji, git order, Strict
TDD, best practices and lifecycle, concurrency, errors and logging, documentation format, and the
`TODO.md` format - appear in **every** copy with **identical heading text**, in the **same order**.
Their text, the **kernel**, is the same too, except for links, filled-in values and what a
submodule changes. This file wins. Product-specific practice is appended **below** the kernel in
that product's copy, never woven into it. When a kernel changes, update every copy in the same
change set.

Read this before writing or changing code (§3). Update it in the same change set whenever you
introduce a new convention, pattern, or dependency practice, or when a section has drifted from
reality. Never tighten it in a way that leaves existing code non-compliant without updating that
code and its tests in the same change.

## Communication (no emojis)

Emojis are strictly prohibited in this project: interface strings, code, comments, Markdown
documentation, commit messages, branch names, pull request titles and bodies, and log output.
Plain text only (§13). The pre-commit gate enforces this; the gate is a safety net, not a licence
to rely on it.

## Toolchain and environment

**Per product.** The root repository has no build toolchain of its own - it holds documentation,
rules, and pointers. Each product records its own toolchain in its own `CODE_STYLE.md`, and the
table below indexes them.

| Product | Language | Manifest | Test command | Details |
|---------|----------|----------|--------------|---------|
| `<<FILL: PRODUCT_A>>` | `<language>` | `<file>` | `<command>` | [`<product_a>/CODE_STYLE.md`](<product_a>/CODE_STYLE.md) |
| `<<FILL: PRODUCT_B>>` | `<language>` | `<file>` | `<command>` | [`<product_b>/CODE_STYLE.md`](<product_b>/CODE_STYLE.md) |

The shared requirement, which every product's copy must satisfy: this is what makes [`15-dependencies-and-environment.mdc`](.cursor/rules/15-dependencies-and-environment.mdc)
concrete. **Always work inside the isolated environment**, activated in the same shell session.
Never a system-wide interpreter, runtime, or package directory, and never by invoking a binary
inside the environment directory by path.

| Concern | Tool | Version | Pinned in |
|---------|------|---------|-----------|
| Language runtime | `<<FILL: TOOL>>` | `<<FILL: VERSION>>` | `<<FILL: toolchain version file>>` |
| Environment isolation | `<<FILL: TOOL>>` | - | `<SETUP.md>` |
| Dependency manifest | `<<FILL: FILE>>` | - | `<<FILL: FILE>>` |
| Lockfile | `<<FILL: FILE>>` | - | committed |
| Test runner | `<<FILL: TOOL>>` | `<<FILL: VERSION>>` | manifest |
| Linter | `<<FILL: TOOL>>` | `<<FILL: VERSION>>` | manifest |
| Formatter | `<<FILL: TOOL>>` | `<<FILL: VERSION>>` | manifest |
| Type checker | `<<FILL: TOOL>>` | `<<FILL: VERSION>>` | manifest |
| Hostile time zone (rule 23) | `<<FILL: ZONE, a non-UTC zone with a non-whole-hour offset and daylight saving, for example America/St_Johns>>` | - | `<<FILL: where the hostile-zone test run sets TZ>>` |

```bash
<<FILL: ENVIRONMENT_ACTIVATION_COMMAND>>
```

**Dependency groups.** Declare every direct dependency in the correct group; never rely on a
transitive one; never list the standard library; remove one the moment nothing needs it.

| Group | Use for |
|-------|---------|
| `<<FILL: runtime group name>>` | Imported by shipped code |
| `<<FILL: development group name>>` | Tests, linters, formatters, type checkers |
| `<<FILL: build group name>>` | Producing an artifact, not running it |

**Version constraints.** `<State the convention - for example, allow patch updates for
well-behaved dependencies and pin exactly for the rest - and apply it consistently.>`

## Git commits and pushes (submodules)

Aligns with §10 and §14, full text in
[`06-git-and-version-control.mdc`](.cursor/rules/06-git-and-version-control.mdc).

- **Commit each task as you complete it, by default** - the only exception is an explicit "do not
  commit" this request. Never add a co-author or attribution trailer; `git push` and history
  rewrites need explicit approval, except a push that a standing grant in rule 01 covers.
- **Children first, root last.** Commit inside each changed product, push those product remotes,
  then `git add <product>` at root to record the new gitlink, commit root, and push root last -
  so no published parent points at an unpublished child SHA. See
  [`README.md`](README.md#submodule-commit-order).
- Root-meta-only changes: root alone. One product only: skip the other.
- Commit each task separately (a commit never spans two tasks); the suite is green at the end of each change set (phase), and the style gate passes on every commit.
- Code, tests, issue records, and each invalidated doc are **separate tasks and separate commits** within the same change set (phase) - never combined; one document per commit.
- [Conventional Commits](https://www.conventionalcommits.org/), imperative subject, no emojis.
- The default branch is protected; changes land through a reviewed pull request that passes CI.

## Strict TDD

All work follows §4, full text in
[`04-tdd-and-testing.mdc`](.cursor/rules/04-tdd-and-testing.mdc): tests first, **seen failing**,
with required **positive**, **negative**, and **exception** coverage for every raise and handle
path the unit actually has - and no invented tests for errors it never raises.

Project specifics:

- Test layout: `<<FILL: where tests live and how they mirror the source tree>>`.
- Naming: `<<FILL: the convention for test names>>`.
- Fixtures and doubles: `<<FILL: the approach - builders, factories, fakes over mocks>>`.
- Determinism: clock injected via `<mechanism>`; randomness seeded via `<mechanism>`; no test
  touches the network or the real filesystem outside a temporary directory.
- Coverage floor: `<N>` percent, ratcheted upward only.
- Any command tests need beyond the default: `<<FILL: for example a headless or offscreen flag>>`.

**The three test scopes** ([`04-tdd-and-testing.mdc`](.cursor/rules/04-tdd-and-testing.mdc), "Test
scope"), each a command `tools/gate.conf` also names:

| Scope | When | Command |
|-------|------|---------|
| Targeted tests | every task: its own, mirrored, callers', the touched guards, a data subset | `<<FILL: targeted test command, for example by file or by name>>` |
| Guard pack | once per batch, at the phase boundary, before any push | `<<FILL: guard pack command>>` |
| Full suite | with the guard pack, on exactly what merges | `<<FILL: full suite command>>` |
| Subset of data | inside targeted runs | `<<FILL: how to run against a few representative inputs or records>>` |

**Linting.** Type checker `<<FILL: tool and config file>>`; linter `<<FILL: tool and config file>>`.
Suppressions in the code: `<<FILL: count>>`, each one line with its reason (rule 17).

## Best practices and `CODE_STYLE.md` lifecycle

Aligns with §3. Anyone writing code here must:

1. **Use best practices** appropriate to the language and stack - clarity, small single-purpose
   modules, explicit APIs, deliberate error handling, no dead code.
2. **Read** this file before writing or changing code.
3. **Update** it whenever a new pattern is introduced or a convention changes.
4. **Keep the tree valid:** never change a style rule in a way that leaves existing code
   non-compliant without updating that code and its tests in the same change set.

## Naming and formatting

| Element | Convention | Example |
|---------|-----------|---------|
| Files and modules | `<convention>` | `<example>` |
| Types and classes | `<convention>` | `<example>` |
| Functions and methods | `<convention>` | `<example>` |
| Variables | `<convention>` | `<example>` |
| Constants | `<convention>` | `<example>` |
| Test names | `<convention>` | `<example>` |
| Branches | `<type>/<kebab-description>` | `feat/device-presence-sweep` |

Formatting is not a matter of opinion here: the formatter decides, it runs in the pre-commit gate
and in CI, and its configuration lives in `<<FILL: FILE>>`. Do not hand-format around it.

Names carry units where a bare value would be ambiguous (`timeout_ms`, `size_bytes`,
`amount_minor`), and the project uses **one word per concept** - see
[`17-code-quality-and-correctness.mdc`](.cursor/rules/17-code-quality-and-correctness.mdc).

## Concurrency, races, and deadlocks

Aligns with §15, full text in
[`11-concurrency-and-resources.mdc`](.cursor/rules/11-concurrency-and-resources.mdc).

1. Design so **race conditions and deadlocks cannot occur**; prefer single-writer ownership,
   queues, immutable snapshots, or serial processing over ad-hoc locks.
2. If locks are used: a fixed global lock order, documented in
   [`ARCHITECTURE.md`](ARCHITECTURE.md); never held across blocking I/O or `await`.
3. If a race or deadlock risk looks unavoidable: **warn the user before implementing**,
   brainstorm alternatives, and proceed only after agreement.
4. Document new concurrency models in `ARCHITECTURE.md` and here when introduced.

Project specifics:

- Concurrency primitives in use: `<<FILL: threads / async runtime / worker pool / actor queue>>`.
- Shared state owner: `<<FILL: the singleton or service through which all shared state is reached>>`.
- Per-entity serialization: `<<FILL: mechanism, if used>>`.
- `<For interface projects: the mechanism for moving work off the interface thread and marshalling
  results back.>`

## Errors and logging

Aligns with §9 and §18, full text in
[`12-errors-logging-observability.mdc`](.cursor/rules/12-errors-logging-observability.mdc).

1. **Single catch-all per boundary.** Never scatter ad-hoc handlers that return raw errors, and
   never let an unhandled error reach a user.
2. **One application error type** with a **required, user-safe, operation-specific message**,
   format `"Error in <operation>"`. The raise site sets it; the boundary handler returns it
   **verbatim**. Anything else is logged in full and surfaced as generic `"Error in operation"`.
3. **Never leak internals** - stack traces, class names, query text, identifiers, internal state.
4. **Log internally, return externally.** Full stack trace to the log, user-safe message to the
   user.

Project specifics:

| Concern | Choice |
|---------|--------|
| Logging facility | `<library>` |
| Configuration | `<<FILL: where the shared setup lives>>` |
| Logger acquisition | `<<FILL: how each module or class obtains its logger, by name>>` |
| Format or pattern | `<<FILL: the exact pattern, including the mandatory origin field>>` |
| Levels in use | `<<FILL: what each level means here>>` |
| Application error type | `<<FILL: type name and where it lives>>` |
| Boundary handler | `<<FILL: the interceptor, middleware, or wrapper and where it lives>>` |
| Correlation identifier | `<<FILL: how it is generated and propagated>>` |

Never write application logs to raw standard output. Never log secrets, tokens, or personal data.

## Documentation format

Aligns with §2, §5, and §13, full text in
[`03-doc-style.mdc`](.cursor/rules/03-doc-style.mdc). Every load-bearing Markdown doc -
`README.md`, `ARCHITECTURE.md` including nested copies, `CODE_STYLE.md`, `SETUP.md`, `TODO.md`,
`issues.md`, `CONTRIBUTING.md`, `CHANGELOG.md`, `SECURITY.md`, ADRs, and the agent indexes -
follows one set format:

- **Structure:** exactly one H1 (the first line) with a one-to-three-line purpose statement under
  it (`TODO.md` is exempt); `##` and `###` only, no skipped levels, each heading on a single line;
  each doc type keeps its canonical shape.
- **Markdown:** pipe tables with a `|---|` separator; backticks for paths, identifiers, commands,
  and wire fields; **bold** for key terms; relative Markdown links for sibling docs, never a bare
  backticked filename; `path:line` for code references; `-` bullets with `*` sub-bullets; ASCII
  arrows (`->`, `<->`), straight quotes, `...` ellipsis - the em-dash and `§` are the allowed
  exceptions; no emojis; spaces not tabs; a single trailing newline.
- **Embedded code:** every fenced block is language-tagged - the language's own tag for real code,
  `markdown` for doc samples, `text` for ASCII diagrams, directory trees, log formats, environment
  samples, and plain output. Never a bare fence. Shell blocks carry no `$` prompt and no output.
- **In sync:** docs update in the **same change set** as the code.

## `TODO.md` format (canonical)

[`TODO.md`](TODO.md) uses **exactly** these three sections, in this order, with this structure.

### Rules

1. Append a task when it is given, as `[ ]` open; mark it `[x]` completed the moment it genuinely
   lands and passes. A completed task is **kept, not deleted**, until the **end-of-run** review,
   where you ask the user which completed tasks (and `fixed` issues) to remove (§12). Never remove
   an incomplete, blocked, or unverified task.
2. Categories: **Contexts**, **Current**, **Later** only - no extra top-level sections.
3. Prefer detail over brevity, so a later reader can act without re-asking.
4. Clear a Context only when every task tagged with it is done, and only after **explicit user
   confirmation**.
5. Assign unique tags `[C1]`, `[C2]`, ... to each Context, and append `*(Context: [Cn])*` to
   related `Current` and `Later` items.
6. Expand with sub-bullets, notes, or paragraphs under any item as needed.
7. No emojis anywhere in `TODO.md`.

### Baseline template

```markdown
# Project Tasks & Context

## Contexts
- **[C1]**: Setting up active-active replication for the caching layer.
  * Details: Must handle connection drops gracefully. Using streams to sync primary and
    secondary. Avoid hardcoding cluster addresses; rely on service discovery.
- **[C2]**: Refactoring the reporting endpoints toward a service architecture.
  * Details: Moving from monolithic handlers to services so the reporting logic can be unit
    tested independently of transport.

## Current
- [ ] Fix the multi-node networking issue. *(Context: [C1])*
  * *Note: the secondary cannot resolve the primary's alias. Check the network definition.*
- [ ] Write integration tests for the new report execution endpoint. *(Context: [C2])*

## Later
- [ ] Remove the mocked payload in the reporting handler once the deployment target is ready. *(Context: [C2])*
- [ ] Optimize the container image by moving to a smaller base image. *(Context: [C1])*
```

### Section meanings

| Section | Heading | Purpose |
|---------|---------|---------|
| **Contexts** | `## Contexts` | Overarching goals or prompts; clear only after linked tasks finish **and** the user confirms |
| **Current** | `## Current` | Work actively in progress |
| **Later** | `## Later` | Deferred tasks, debt, cleanup |

## Interface conventions

Delete this section for projects without a user interface. Full rules in
[`20-ui-design.mdc`](.cursor/rules/20-ui-design.mdc),
[`21-ui-layout.mdc`](.cursor/rules/21-ui-layout.mdc), and
[`22-ui-accessibility-and-i18n.mdc`](.cursor/rules/22-ui-accessibility-and-i18n.mdc).

| Concern | Source of truth | Bridge to the view layer |
|---------|-----------------|--------------------------|
| Style tokens (color, radius, stroke, typography, motion) | `<module>` | `<bridge>` |
| Dimensions (size, margin, spacing) | `<module>` | `<bridge>` |
| Localizable strings | `<catalog>` | `<<FILL: lookup mechanism>>` |

Never hardcode a style or layout literal in a view, template, or stylesheet. Documented in
[`DESIGN.md`](DESIGN.md) and [`LAYOUT.md`](LAYOUT.md), updated in the same change set as the code.

## Workspace-specific conventions

Everything above is the **shared kernel**, authoritative for every product copy. Conventions
particular to a product go in **that product's** `CODE_STYLE.md`, appended below its copy of the
kernel - never here, and never woven into the kernel.

Conventions that belong here are ones about the workspace itself:

### Cross-product contracts

- The root [`ARCHITECTURE.md`](ARCHITECTURE.md) is the single source of truth. A contract change
  updates producer code, consumer code, and every affected `ARCHITECTURE.md` in one change set.
- Products that release independently will always run mismatched versions during a rollout, so
  every contract change must tolerate skew in both directions (§17).

### Rule inheritance

- A product may add its own `.cursor/rules/*.mdc`. Those are **additive**: they may tighten a root
  rule, never relax or contradict it.
- When a root rule changes in a way that affects a product, update that product's `CLAUDE.md` and
  `AGENTS.md` `## Workspace rules` section in the same change set.
