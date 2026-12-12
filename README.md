# Project template

A complete, reusable starting point for a new software project: the engineering rules, the
document set, and the enforcement that keeps both honest. Copy one of the two variants into a new
repository and fill in the placeholders.

The rules are **language-, framework-, and application-agnostic** by construction. They state the
requirement; the concrete toolchain that satisfies it is recorded in each project's
`CODE_STYLE.md` and `SETUP.md`. The same rule set governs a backend service, a desktop
application, a mobile app, a frontend, a command-line tool, or a library.

They are also **agent-agnostic**. The canonical rules live once in `.cursor/rules/*.mdc`, which
Cursor loads natively; `CLAUDE.md` and `AGENTS.md` are thin indexes that point Claude Code, Codex,
Copilot, Gemini, Aider, and anything else at the same files. There is one copy of every rule.

## Choose a variant

| Variant | Use when | Shape |
|---------|----------|-------|
| [`single-repo/`](single-repo/) | One repository, one project | The repository root **is** the project root: one of every document, one test suite, one manifest, one commit stream |
| [`superproject/`](superproject/) | One repository tracking several projects as git submodules | Root holds rules, cross-product contracts, and gitlink pointers; each product is its own repository with its own full document set |

Pick by **how many independently-released things** the repository contains, not by size. Two
products that ship on the same cadence and always deploy together are one project. Two products
with separate release cycles are a superproject, even if they are small.

If a single-repo project later grows into a superproject, switch variants rather than patching
rules by hand - `00-master-guidelines.mdc`, `03-doc-style.mdc`, `05-issues-tracking.mdc`,
`06-git-and-version-control.mdc`, `10-architecture-and-modularity.mdc`, and
`13-api-and-contracts.mdc` all change meaning.

## Start a new project

`apply.sh` does the whole copy-and-wire step for you. Copy this entire `template/` folder into your
project, then run it from inside:

```bash
cp -R template /path/to/new-project/template
```

```bash
cd /path/to/new-project/template && ./apply.sh single-repo
```

Pass `superproject` instead of `single-repo` for a multi-product workspace. `apply.sh`:

- copies the chosen variant's files into the project (dotfiles included),
- adds `template/` to the project's `.gitignore`, so the template itself never enters the project's
  history,
- installs the git hooks (or tells you to `git init` first and re-run with `--force`),
- best-effort installs the Superpowers plugin, falling back to the declarative `enabledPlugins`
  prompt baked into `.claude/settings.json`,
- stages the applied files and prints the exact `git commit` command - it **never commits for you**.

Re-running against a project that already has a rule set requires `--force`.

For a superproject, after `apply.sh superproject`, add each product:

```bash
git submodule add <PRODUCT_REMOTE_URL> <product_path>
```

```bash
cp -R product-template/. <product_path>/ && ( cd <product_path> && ./tools/install-git-hooks.sh )
```

`product-template/` stays in the workspace as the scaffold for every later product; keep it. It is
also what `bootstrap.md` and the variant sync check read.

### Manual alternative

If you would rather not run the script, copy a variant's contents in by hand, install the hooks,
and add `template/` to the new project's `.gitignore` yourself:

```bash
cp -R template/single-repo/. /path/to/new-project/
```

```bash
cd /path/to/new-project && git init && ./tools/install-git-hooks.sh
```

`cp -R <dir>/. <target>/` copies dotfiles too. Plain `cp -R <dir> <target>` does not, and would
silently omit `.cursor/`, `.claude/`, `.githooks/`, and `.gitignore` - the parts that do the work.

## Then fill in the placeholders

Every placeholder is written as `<<FILL: NAME>>` or `<<FILL: descriptive phrase>>`, a marker no
real prose uses (an older `<UPPER_SNAKE>` form also matched ordinary text such as `<PEM>` or
`<METHOD>`). Find them all:

```bash
grep -rn '<<FILL:' . --include='*.md' --include='*.mdc' --include='*.json' --include='*.yml'
```

A few short examples in tables (`<path>`, `<shape>`) are left as plain angle brackets; replace them
as you fill the row they sit in.

Work through them in this order:

1. **`.cursor/rules/00-master-guidelines.mdc`** - the `## Repository shape` table. This declares
   what kind of project this is, and gates which rules apply.
2. **`README.md`** - what the project is, its stack, its layout, its status.
3. **`CODE_STYLE.md`** - the `## Toolchain and environment` table, naming conventions, the log
   format, and the error type. This is what makes the agnostic rules concrete.
4. **`SETUP.md`** - every command, actually run on a clean machine. A setup guide written from
   memory is a guess.
5. **`ARCHITECTURE.md`** - topology, module layout, and any contract that crosses a boundary.
6. **`.env.example`** - every variable, with a comment and a non-secret placeholder.
7. **`.gitignore`** - the dependency directory and build output for your ecosystem.
8. **`.github/workflows/ci.yml.example`** - fill in and rename to `ci.yml`.
9. **`SECURITY.md`** - the reporting contact and supported versions.
10. Delete what does not apply: the interface rules (`20-`, `21-`, `22-`) and `LAYOUT.md` /
    `DESIGN.md` for a project with no user interface.

## What is in a variant

```text
.cursor/rules/          21 rule files - the canonical, agent-agnostic rule set
.claude/                Claude Code settings, the single per-prompt guard hook, and the
                        enabled-plugins declaration
.githooks/              pre-commit and commit-msg gates (portable bash, no dependencies)
tools/                  install-git-hooks.sh
docs/adr/               Architecture Decision Records: README, TEMPLATE, and ADR 0001
.github/                Pull request template and a CI workflow to fill in
README.md               What the project is
ARCHITECTURE.md         How it is built, and every cross-boundary contract
CODE_STYLE.md           Conventions, toolchain, canonical TODO.md format
SETUP.md                Clean clone to passing tests, with troubleshooting
CONTRIBUTING.md         Workflow and the Definition of Done
TODO.md                 Contexts / Current / Later
issues.md               Living register of open defects
CHANGELOG.md            Keep a Changelog format
SECURITY.md             Vulnerability reporting
CLAUDE.md, AGENTS.md    Thin agent indexes into .cursor/rules/
.editorconfig           Whitespace baseline
.gitattributes          Line-ending normalization
.env.example            Every variable, with placeholders
```

### The rule set

| Rule | Tier | Governs |
|------|------|---------|
| `00-master-guidelines.mdc` | always | The §1-§29 spine every other rule extends |
| `01-agent-operating-rules.mdc` | always | Agent permission boundaries, when to ask, evidence before completion claims |
| `02-ledger-tracking.mdc` | always | Per-prompt task ledgers - one folder per concurrent prompt, the file-claim registry, and the resume protocol |
| `03-doc-style.mdc` | always | Markdown format and the document map |
| `04-tdd-and-testing.mdc` | always | Strict TDD, determinism, the pyramid, flaky-test policy |
| `05-issues-tracking.mdc` | always | The `issues.md` living register |
| `06-git-and-version-control.mdc` | always | Commits, branches, pull requests, submodule order |
| `07-task-execution-workflow.mdc` | always | The phased execution loop: ask, strict TDD, subagent/workflow, work split into phases then the smallest tasks, and the ordered per-phase task sequence (one task per commit) |
| `10-architecture-and-modularity.mdc` | on relevance | Boundaries, layering, DRY, singletons, ADRs |
| `11-concurrency-and-resources.mdc` | on relevance | Races, deadlocks, cancellation, resource lifecycle |
| `12-errors-logging-observability.mdc` | on relevance | Error taxonomy, the boundary pattern, logs, metrics, traces |
| `13-api-and-contracts.mdc` | on relevance | Contracts, versioning, compatibility, outbound calls |
| `14-security-and-secrets.mdc` | on relevance | Secrets, trust boundaries, authorization, supply chain |
| `15-dependencies-and-environment.mdc` | on relevance | Manifests, pinning, environment isolation, onboarding |
| `16-delivery-and-ci.mdc` | on relevance | CI gates, SemVer, changelog, releases, migrations |
| `17-code-quality-and-correctness.mdc` | on relevance | Naming, immutability, and the time, money, text, and number traps |
| `18-performance-and-efficiency.mdc` | on relevance | Measure-first performance, complexity, caching, and budgets |
| `19-data-and-persistence.mdc` | on relevance | Transactions, database deadlocks, query and index discipline, and the outbox |
| `20-ui-design.mdc` | interface only | `DESIGN.md` and the style-token source of truth |
| `21-ui-layout.mdc` | interface only | `LAYOUT.md` and the dimension source of truth |
| `22-ui-accessibility-and-i18n.mdc` | interface only | Keyboard operability, assistive technology, localization |

Tier 1 rules carry `alwaysApply: true`, so Cursor injects them on every request. Tier 2 and 3
carry `alwaysApply: false` with a description, so they attach by relevance - which keeps the
context budget sane while still making every rule discoverable through the index.

### Enforcement

Three layers, deliberately, because a rule nobody reads is not a rule.

| Layer | Mechanism | Catches |
|-------|-----------|---------|
| Every prompt | `.claude/hooks/prompt-guard.sh`, a single `UserPromptSubmit` hook | Both directives in one guard: a skipped or abandoned per-prompt ledger (each concurrent prompt in its own folder, with file claims), and a code change that skips the phased loop (strict TDD, subagent/workflow, phases then smallest tasks, one task per commit, docs and issues as their own tasks) |
| Every commit | `.githooks/pre-commit` and `commit-msg` | Emojis, secrets, staged `.env` or ledger, trailing whitespace, missing final newline, tabs and bad glyphs in Markdown, untagged code fences, conflict markers, non-Conventional commit messages |
| Every merge | `.github/workflows/ci.yml` | Format, lint, types, tests, coverage, security scan, build |

The hooks are portable bash with no dependencies beyond `git`, `awk`, and `perl` - all present on
macOS and typical Linux. They degrade with a warning rather than failing when `perl` is missing,
and always exit 0 from the prompt hook so a hook problem can never block work.

Install them per clone, and **per submodule** - git hooks are not inherited:

```bash
./tools/install-git-hooks.sh
```

## Keeping the two variants in sync

The variants are self-contained by design, so 15 of the 21 rule files exist twice, byte for byte.
That duplication will drift unless something checks it:

```bash
./template/tools/check-variant-sync.sh
```

It asserts that the 15 topology-neutral rules are byte-identical, that no rule exists in only one
variant, and - in the other direction - that each of the 6 topology-sensitive rules actually
*does* differ, since an identical one means the superproject copy was never adapted.

**Run it after editing any rule.** When you change a shared rule, change it in both variants in
the same edit.

These six differ by design:

| File | Why |
|------|-----|
| `00-master-guidelines.mdc` | Repository shape, rule scope and inheritance, and §14 commit order |
| `03-doc-style.mdc` | The document map: one level versus root-and-product levels |
| `05-issues-tracking.mdc` | Which register an issue belongs in |
| `06-git-and-version-control.mdc` | Submodule commit and push order |
| `10-architecture-and-modularity.mdc` | Product boundaries and ADR level |
| `13-api-and-contracts.mdc` | Root as canonical contract source, and deployment skew |

## Template tooling

The template root (not the variants) holds the machinery that applies and maintains it:

```text
apply.sh                  Copies a variant into a project and wires it up (see "Start a new project")
tools/check-variant-sync.sh   Asserts rule parity across the two variants
tools/tests/              Self-tests, portable bash, no dependencies
```

Three self-tests guard the enforcement machinery. Run them after editing `apply.sh`, either
variant's `.claude/hooks/prompt-guard.sh` or `.claude/settings.json`, or the lock protocol in
`.cursor/rules/02-ledger-tracking.mdc`:

```bash
bash template/tools/tests/test_prompt_guard.sh && bash template/tools/tests/test_apply.sh && bash template/tools/tests/test_ledger_locks.sh
```

`test_prompt_guard.sh` asserts the single consolidated guard emits both the ledger and
task-execution-workflow directives on the first-prompt and existing-prompts paths and always exits
0, and that both variants ship an identical guard and settings. `test_apply.sh` drives `apply.sh` against throwaway
projects to check the copy, the `template/` ignore entry, hook installation, the best-effort plugin
step, staging without committing, and the refuse-without-`--force` guard. `test_ledger_locks.sh`
exercises the atomic file-edit lock lifecycle the ledger rule documents - key derivation, atomic
acquire, mutual exclusion including a concurrent race, heartbeat and TTL staleness, reclaim,
release, and the registry and commit mutexes - and asserts the rule still documents that mechanism.

## Conventions worth knowing before you edit

- **`§N` refers to a section of `00-master-guidelines.mdc`.** The numbering is stable; new
  material is appended rather than renumbered, so existing references keep resolving.
- **No emojis anywhere.** Enforced by the pre-commit gate.
- **ASCII glyphs:** `->` and `<->`, straight quotes, `...`. The em-dash and `§` are the only
  permitted exceptions, because they are prose punctuation rather than substitutes for ASCII.
- **Every code fence is language-tagged**, with `text` for diagrams, trees, and output.
- **Docs travel with code** in the same change set. This is the single most load-bearing habit in
  the whole set, and the one that decays first.
