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
The git hooks are agent-agnostic too. The two guards under `.claude/` (the prompt guard and the
command guard) are Claude Code hooks: another agent gets the rules and the git hooks, but not those
two guards.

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
`06-git-and-version-control.mdc`, `09-multi-session-work.mdc` (multi-session profile),
`10-architecture-and-modularity.mdc`, and `13-api-and-contracts.mdc` all change meaning.

## Start a new project

`apply.sh` does the whole copy-and-wire step for you. Make the project a git repository (`git init`
changes nothing in one that already is), copy this entire `template/` folder into it, then run it
from inside:

```bash
git init /path/to/new-project
```

```bash
cp -R template /path/to/new-project/template
```

```bash
cd /path/to/new-project/template && ./apply.sh single-repo
```

Pass `superproject` instead of `single-repo` for a multi-product workspace, and name the opt-in
profiles the project needs with `--with` (see "Profiles" below), for example
`./apply.sh single-repo --with interface,service`. `apply.sh`:

- copies the chosen variant's core files plus the chosen profiles' files (dotfiles included),
- adds its own folder name (`template/` here) to the project's `.gitignore`, so the template itself
  never enters the project's history,
- writes `.template-version` (template sha, variant, profiles, time applied),
- installs the git hooks (without a git repository it tells you to `git init` and re-run with
  `--force` and the same `--with`),
- asks who commits and pushes from this project on this PC - name, email and GitHub user - before
  its first commit, and keeps the answer in the gitignored `.git-identity`; run by an agent it
  prints the suggestions instead, and the agent asks you (see "Who commits and pushes" below),
- optionally installs the Superpowers plugin, falling back to the declarative `enabledPlugins`
  prompt in `.claude/settings.json`; nothing in the rules depends on it,
- stages exactly the applied files by path and prints the `git commit` command - it **never
  commits for you**.

A project that already has files the template also ships, such as its own `README.md`, `LICENSE` or
`.gitignore`, is safe: `apply.sh` lists them, changes nothing and stops. Commit them, or move them
aside, then run it again with `--force`, which replaces them, and copy back what you want to keep. A
link is replaced by the file, and what it points at is left alone. A link or a file where a folder
goes, or a folder where a file goes, stops it even with `--force`. `--dry-run` marks all of these.

Re-running against a project that already has a rule set requires `--force` too, and `--force`
re-records `.template-version`: the profiles recorded become the `--with` given now, none when it
is left out, so pass the profiles again to keep them. `--dry-run` prints what would happen and
changes nothing. Later, `./template/apply.sh --diff` compares the project with the template three
ways, against the template at the sha `.template-version` records: an update to a file the project
left untouched, a file the template added or removed, and a file both sides changed (a merge), with
the template commits since. It exits 1 when there is something to take - the way to bring a
project forward.
The recorded base is rendered (links to left-out files written as text, index rows dropped) by
today's `apply.sh`, not the one that applied it, so a change to that rendering between versions
shows as drift: on a file the template left alone the line reads `changed`, counted as the
project's own edit, and on a file the template also changed it reads `merge`.

For a superproject, after `apply.sh superproject`, add each product directly under the workspace
root, never in a nested folder such as `apps/web`: its links to the root's rules, and the root's
checks of its products, reach one level down only:

```bash
git submodule add <PRODUCT_REMOTE_URL> <product_path>
```

```bash
cd /path/to/workspace/template && ./apply.sh product <product_path> --with <profiles>
```

That copies the product's files, installs its hooks and writes the product's own
`.template-version`, so that `--diff` can bring it forward later. `product-template/` stays in the
workspace as the scaffold for every later product; keep it. It is also what `bootstrap.md` and the
variant sync check read.

### Manual alternative

If you would rather not run the script, copy a variant's contents in by hand, install the hooks,
and add `template/` to the new project's `.gitignore` yourself. **This is for an empty project only:
`cp` replaces files of the same name without a word**, and it copies every profile's files:

```bash
cp -R template/single-repo/. /path/to/new-project/
```

```bash
cd /path/to/new-project && git init && ./tools/install-git-hooks.sh && ./tools/git-identity.sh --ask
```

`cp -R <dir>/. <target>/` copies dotfiles too. Plain `cp -R <dir> <target>` does not, and would
silently omit `.cursor/`, `.claude/`, `.githooks/`, and `.gitignore` - the parts that do the work.

### Who commits and pushes

One PC can hold several people, GitHub users and projects, while git's own setting is PC-wide. So
each project records who it commits and pushes as, in a gitignored `.git-identity` at its root that
never leaves the PC. `tools/git-identity.sh` asks for it once, with suggestions from past commits,
this PC's git setting and the GitHub users its SSH keys log in as, and the hooks hold every commit
and push to it: a wrong author is corrected and that commit stopped once, and a push over SSH that
would log in as another GitHub user is stopped. In a superproject the root's file covers every product, and a
product can have its own. To change it, tell your agent session, or run
`./tools/git-identity.sh --ask`. Each variant's `SETUP.md` has the commands.

## Then fill in the placeholders

Every placeholder is written as `<<FILL: NAME>>` or `<<FILL: descriptive phrase>>`, a marker no
real prose uses (an older `<UPPER_SNAKE>` form also matched ordinary text such as `<PEM>` or
`<METHOD>`). Find them all with the checker, which reads every tracked file, `.env.example` and
the `.conf` files included. It skips `.github/workflows/*.example`: those workflows are off, and
keep their markers until CI is turned on:

```bash
./tools/check-placeholders.sh
```

A few short examples in tables (`<path>`, `<shape>`) are left as plain angle brackets; replace them
as you fill the row they sit in. Prose that only mentions the convention writes it as
`<<FILL: ...>>`, with a literal `...`; the checker ignores that exact form and counts every other
marker.

Work through them in this order:

1. **`.cursor/rules/00-master-guidelines.mdc`** - the `## Repository shape` table. This declares
   what kind of project this is; which rules apply was already chosen by `apply.sh --with`.
2. **`README.md`** - what the project is, its stack, its layout, its status.
3. **`CODE_STYLE.md`** - the `## Toolchain and environment` table, naming conventions, the log
   format, and the error type. This is what makes the agnostic rules concrete.
4. **`SETUP.md`** - every command, actually run on a clean machine. A setup guide written from
   memory is a guess.
5. **`ARCHITECTURE.md`** - topology, module layout, and any contract that crosses a boundary.
6. **`.env.example`** - every variable, with a comment and a non-secret placeholder. In a
   superproject each product carries its own; the root reads no variables and has none.
7. **`.gitignore`** - the dependency directory and build output for your ecosystem.
8. **`.github/workflows/ci.yml.example`** - fill it in when CI is turned on, and leave it as it is
   until then. Renaming it to `ci.yml` turns CI on, which is the owner's decision once the secrets
   its workflows read exist, recorded in `docs/decisions.md` either way (`bootstrap.md`, rule 16).
9. **`SECURITY.md`** - the reporting contact and supported versions.
10. Nothing to delete: a profile you did not choose was never copied (`apply.sh --with`). To add
    one later, re-run `apply.sh --force` with the full profile list. **It overwrites the files you
    have already filled in**, so review the diff it leaves and restore those files before
    committing. It also re-creates files you had deleted: delete `bootstrap.md` again, and any
    frame file it brought back (an `issues.md` frame you had replaced, for example). Never copy a
    rule file in by hand.

## What is in a variant

```text
.cursor/rules/          the canonical, agent-agnostic rule set: the core plus chosen profiles
.claude/                agent harness settings, the per-prompt guard, the command guard, and
                        the agent wrappers generated from docs/agents/
.githooks/              the gates git runs on a commit and a push, with their tests beside them
tools/                  the gate, the checkers and helpers, each with a sibling test; see
                        tools/README.md for the index and the exit-code contract
docs/adr/               Architecture Decision Records: README, TEMPLATE, and ADR 0001
docs/agents/            harness-neutral agent briefs, the model table, and stack packs
docs/decisions.md       the owner's decisions in one id space
docs/release-readiness.md   what must be demonstrable for the next release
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
.env.example            Every variable, with placeholders (each product's, in a superproject)
```

### The rule set

| Rule | Tier | Governs |
|------|------|---------|
| `00-master-guidelines.mdc` | always | The §1-§29 spine every other rule extends |
| `01-agent-operating-rules.mdc` | always | Agent permission boundaries, when to ask, evidence before completion claims |
| `02-ledger-tracking.mdc` | always | Per-prompt task ledgers - one folder per prompt, the registry, the resume protocol, and commits by pathspec |
| `03-doc-style.mdc` | always | Markdown format and the document map |
| `04-tdd-and-testing.mdc` | always | Strict TDD, determinism, the pyramid, flaky-test policy |
| `05-issues-tracking.mdc` | always | The `issues.md` living register |
| `06-git-and-version-control.mdc` | always | Commits, branches, pull requests, submodule order |
| `07-task-execution-workflow.mdc` | always | The phased execution loop: ask, strict TDD, subagent/workflow, work split into phases then the smallest tasks, and the ordered per-phase task sequence (one task per commit) |
| `08-roles-and-orchestration.mdc` | profile: multi-session | Roles, invariants, messages, liveness, handoff and capacity for concurrent workers |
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
| `20-ui-design.mdc` | profile: interface | `DESIGN.md` and the style-token source of truth |
| `21-ui-layout.mdc` | profile: interface | `LAYOUT.md` and the dimension source of truth |
| `22-ui-accessibility-and-i18n.mdc` | profile: interface | Keyboard operability, assistive technology, localization |
| `09-multi-session-work.mdc` | profile: multi-session | One worktree per concurrent session, banned tree-scope git commands, file locks, derived claims |
| `23-time-and-timezones.mdc` | on relevance | Instants, durations and calendar dates; clocks; UTC everywhere but the presentation edge |
| `24-service-health-and-version.mdc` | profile: service | Liveness, readiness and build identity on every service; a dependency outage never restarts it |
| `25-behaviour-spec.mdc` | profile: spec | The behaviour specification under docs/spec/ and its bindings to code |
| `26-multi-arch-and-multi-platform-builds.mdc` | profile: artifacts | Every artifact for every target architecture and platform in one matrix |
| `29-ui-spacing.mdc` | profile: interface | Padding in every container and gaps between elements, guarded and measured |
| `30-inclusive-wording.mdc` | on relevance | Neutral wording for people and idioms, a per-project keep list, history left as it stands |
| `31-operations-and-reliability.mdc` | profile: service | Service levels, symptom alerts with runbooks, incidents, recovery targets |
| `32-privacy-and-data-protection.mdc` | on relevance | Personal data: minimise, keep out of URLs, logs and client storage, retention, access and deletion, audit |
| `33-multi-tenancy-isolation.mdc` | profile: multi-tenant | Tenant from the principal, every query and key scoped by tenant, per-tenant limits, cross-tenant tests |
| `34-offline-and-edge-sync.mdc` | profile: offline-sync | One writer per fact, an append-only change log with idempotent replay, named conflict rules, bounded offline authority, tested reconnect |
| `35-ai-and-llm-features.mdc` | profile: ai | Pinned model and prompt versions, versioned evaluation with baseline and regression delta, fail-closed promotion, grounding fallback, cost budgets, data handling |

Always-on rules carry `alwaysApply: true`, so Cursor injects them on every request. On-relevance
rules carry `alwaysApply: false` with a description, so they attach by relevance - which keeps the
context budget sane while still making every rule discoverable through the index. A profile rule
is copied only when its profile is chosen; once present it applies like any other rule.

### Profiles

Opt-in tier, chosen at apply time with `--with`. [`profiles.manifest`](profiles.manifest) lists
every file each profile adds; anything not listed there is core and always applied.

| Profile | Choose it when | Adds |
|---------|----------------|------|
| `interface` | The project has a user interface | UI design, layout, accessibility and spacing rules; `DESIGN.md`, `LAYOUT.md` |
| `service` | The project runs a long-lived service | Service health and version; operations and reliability |
| `artifacts` | It ships binaries, images or installers other machines run | Multi-architecture build rule and its check |
| `spec` | It keeps a behaviour specification | The behaviour-spec rule and a `docs/spec/` skeleton |
| `multi-session` | Several sessions or people write to it at once | Roles and orchestration, multi-session work, the lock, slot and worktree tools, a work register, a post-merge hook |
| `multi-tenant` | Several tenants share one deployment and must never see each other's data | The multi-tenancy isolation rule |
| `offline-sync` | A node, device or client keeps working offline and syncs later | The offline and edge sync rule |
| `ai` | It has a feature backed by a trained model or a language model | The AI and LLM features rule |

### Enforcement

Several layers, deliberately, because a rule nobody reads is not a rule.

| Layer | Mechanism | Catches |
|-------|-----------|---------|
| Every prompt | `.claude/hooks/prompt-guard.sh`, a single `UserPromptSubmit` hook | Both directives in one guard: a skipped or abandoned per-prompt ledger (each concurrent prompt in its own folder, with file claims), and a code change that skips the phased loop (strict TDD, subagent/workflow, phases then smallest tasks, one task per commit, docs and issues as their own tasks). While no git identity is recorded it also says to ask for one |
| Every commit | `.githooks/pre-commit`, `prepare-commit-msg` and `commit-msg` | A commit, merge, revert, cherry-pick or rebase by anybody but the recorded git identity, emojis, secrets, staged `.env` or ledger, trailing whitespace, missing final newline, tabs and bad glyphs in Markdown, untagged code fences, conflict markers, non-Conventional commit messages |
| Every push | `.githooks/pre-push` | A push to GitHub that would log in as somebody other than the recorded user |
| Every merge, locally | `.githooks/post-merge` (multi-session profile) | A merge that changed a derived file's inputs (the register, the agent briefs) re-runs its checker and warns; a merged rule change is named for re-reading |
| Every merge | `.github/workflows/ci.yml` | Format, lint, types, tests, coverage, security scan, build |

The hooks are portable bash with no dependencies beyond `git`, `awk`, and `perl` - all present on
macOS and typical Linux. [`tools/tool-check.conf`](single-repo/tools/tool-check.conf) is the one
list of what a machine needs, and `./tools/tool-check.sh` reads it; `python3` is mandatory
wherever `.claude/` ships, because the command guard runs on it. They degrade with a warning rather than failing when `perl` is missing,
and always exit 0 from the prompt hook so a hook problem can never block work.

Install them per clone, and **per submodule** - git hooks are not inherited:

```bash
./tools/install-git-hooks.sh
```

### Agents

[`docs/agents/`](single-repo/docs/agents/README.md) holds one **harness-neutral brief** per role -
planner, tdd-builder, gate-fixer, code-reviewer, test-reviewer, error-handling-reviewer,
security-reviewer, doc-sync, commit-reviewer, verifier, integrator, and an optional explorer - and the stack
**packs** (java, go, typescript, react, rust, python, postgres, interface, spec, publish) the
generic reviewer and gate-fixer read when a project names them in `CODE_STYLE.md`. Rule 07 names
the brief for each step. `tools/gen-agents.sh --write` generates each harness's wrapper files
from the briefs, with model and effort from `docs/agents/models.md`; the pre-commit hook refuses a
wrapper that drifted from its brief. No brief commits, pushes, or reviews its own work.

The briefs and packs are adapted from the ECC agent catalogue (MIT licence). Each was rewritten to
this template's rules: reviews of a named commit range, test-first building with scoped tests,
findings that cite a line and a failing input, no model names, no self-triggering, and no agent
that acts on the repository on its own.

## Keeping the two variants in sync

The variants are self-contained by design, so most rule files, every git hook, the agent hooks and
the shared tools exist two or three times, byte for byte. That duplication will drift unless
something checks it:

```bash
./template/tools/check-variant-sync.sh
```

It asserts that the topology-neutral rules are byte-identical, that no rule exists in only one
variant, and - in the other direction - that each topology-sensitive rule actually *does* differ,
since an identical one means the superproject copy was never adapted. It also compares every
shared file - everything under `.githooks/`, `.claude/`, `tools/`, `.github/` and `docs/`, and
every file at the variant root (root docs and dotfiles) - of `single-repo/` with the superproject
root and with `superproject/product-template/`, and the superproject root with the product
template for a file `single-repo/` lacks. A file only one of a pair carries is allowed. A file
both carry must be byte-identical unless the checker's `EXPECTED_DIFFER` list names it with its
reason; a listed copy that is identical, or no longer exists, is a finding.

**Run it after editing any rule.** When you change a shared rule, change it in both variants in
the same edit.

These differ by design:

| File | Why |
|------|-----|
| `00-master-guidelines.mdc` | Repository shape, rule scope and inheritance, and §14 commit order |
| `03-doc-style.mdc` | The document map: one level versus root-and-product levels |
| `05-issues-tracking.mdc` | Which register an issue belongs in |
| `06-git-and-version-control.mdc` | Submodule commit and push order |
| `09-multi-session-work.mdc` | Product worktrees made from inside the product, and lock keys folded onto the product a worktree belongs to |
| `10-architecture-and-modularity.mdc` | Product boundaries and ADR level |
| `13-api-and-contracts.mdc` | Root as canonical contract source, and deployment skew |
| `tools/install-git-hooks.sh` (superproject root only) | Also sets `push.recurseSubmodules=check` and `submodule.recurse=false`; product-template keeps the single-repo copy |

## Template tooling

The template root (not the variants) holds the machinery that applies and maintains it:

```text
apply.sh                  Copies a variant and its chosen profiles into a project and wires it up;
                          product <path> stamps one product; --diff is three-way against the
                          recorded sha; --force re-records the profiles
profiles.manifest         Which files each opt-in profile adds
tools/check-variant-sync.sh   Asserts rule and enforcement-file parity across the variants
tools/tests/              Self-tests, portable bash, no dependencies
.githooks/                The template repository's own gate for commits and pushes; not shipped
```

**The template repository is gated by its own `.githooks/`**, separate from the hooks each variant
ships. Set it up once per clone with `git config core.hooksPath .githooks`, then record who
commits and pushes with `./single-repo/tools/git-identity.sh --ask`: every commit is held to it.
`commit-msg` refuses any attribution line on every subject, merges and reverts included, then
checks Conventional Commits. `pre-commit` runs `tools/check-variant-sync.sh`, where drift between
the variants always blocks, and the self-tests the staged paths touch. A commit that stages only
tests is treated as the failing-test step of strict TDD: its red tests are reported, not refused.

The self-tests in `tools/tests/` guard the enforcement machinery, beside each shipped tool's own
`<tool>.test.sh`. Run them all after editing `apply.sh`, a hook, `.claude/settings.json`, or the
lock protocol in the multi-session rules:

```bash
for t in template/tools/tests/*.sh template/*/tools/*.test.sh template/superproject/product-template/tools/*.test.sh template/.githooks/*.test.sh template/*/.githooks/*.test.sh template/*/.claude/hooks/*.test.sh template/superproject/product-template/.githooks/*.test.sh template/superproject/product-template/.claude/hooks/*.test.sh; do bash "$t" || echo "FAILED: $t"; done
```

`test_command_guard.sh` drives the command guard with commands it must block and commands it
must allow. `test_hooks.sh` drives each copy of the git hooks and installers; `test_variant_sync.sh` plants
drift and checks the sync check catches it; each shipped tool has a sibling `<tool>.test.sh`.

`test_prompt_guard.sh` asserts the single consolidated guard emits both the ledger and
task-execution-workflow directives on the first-prompt and existing-prompts paths and always exits
0, and that both variants ship an identical guard and settings. `test_apply.sh` drives `apply.sh` against throwaway
projects to check the copy, the `template/` ignore entry, hook installation, the best-effort plugin
step, staging without committing, and the refuse-without-`--force` guard. `test_ledger_locks.sh`
exercises the atomic file-edit lock lifecycle rule 09 documents, runs that rule's own snippets - key derivation, atomic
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
