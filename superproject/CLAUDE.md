# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this
repository. It is a **thin index** into the canonical rules, not a copy of them.

`<<FILL: WORKSPACE_NAME>>` is a git **superproject**: it holds shared agent context, rules, and system
documentation, and tracks each product as a **submodule**. Product source is never stored here -
only `.gitmodules` and gitlink commit SHAs.

| Path | Product | Stack | Role |
|------|---------|-------|------|
| `.` (root) | Workspace | Markdown, rules | Docs, rules, submodule pointers |
| [`<product_a>/`](<product_a>/) | **`<<FILL: PRODUCT_A>>`** | `<stack>` | `<<FILL: what it does>>` |
| [`<product_b>/`](<product_b>/) | **`<<FILL: PRODUCT_B>>`** | `<stack>` | `<<FILL: what it does>>` |

`<State the communication topology in one line - for example: A talks only to B over its
documented transport, never peer to peer.>` See [`ARCHITECTURE.md`](ARCHITECTURE.md) for topology
and the full cross-product contract.

## Rules

**The canonical rules live in [`.cursor/rules/`](.cursor/rules/) and apply to every repository in
this workspace.** Read the rule that governs your work before starting it. They are shared by
Claude Code, Cursor, and every other agent - see [`AGENTS.md`](AGENTS.md).

| Rule | Read before |
|------|-------------|
| [`00-master-guidelines.mdc`](.cursor/rules/00-master-guidelines.mdc) | Anything - the §1-§29 spine every other rule extends |
| [`01-agent-operating-rules.mdc`](.cursor/rules/01-agent-operating-rules.mdc) | Anything - permission boundaries and completion claims |
| [`02-ledger-tracking.mdc`](.cursor/rules/02-ledger-tracking.mdc) | Every prompt - the per-prompt task ledger |
| [`03-doc-style.mdc`](.cursor/rules/03-doc-style.mdc) | Writing or editing any Markdown doc |
| [`04-tdd-and-testing.mdc`](.cursor/rules/04-tdd-and-testing.mdc) | Writing any test or behavior change |
| [`05-issues-tracking.mdc`](.cursor/rules/05-issues-tracking.mdc) | Introducing, changing, or fixing a known defect |
| [`06-git-and-version-control.mdc`](.cursor/rules/06-git-and-version-control.mdc) | Any git operation, especially across submodules |
| [`07-task-execution-workflow.mdc`](.cursor/rules/07-task-execution-workflow.mdc) | Any code implementation - the phased loop: ask, TDD, subagent/workflow, phases then smallest tasks, one task per commit |
| [`08-roles-and-orchestration.mdc`](.cursor/rules/08-roles-and-orchestration.mdc) | Any work alongside other sessions, agents or people (multi-session profile) |
| [`09-multi-session-work.mdc`](.cursor/rules/09-multi-session-work.mdc) | Any work while another session writes to the same project (multi-session profile) |
| [`10-architecture-and-modularity.mdc`](.cursor/rules/10-architecture-and-modularity.mdc) | Creating or moving a module; crossing a product boundary |
| [`11-concurrency-and-resources.mdc`](.cursor/rules/11-concurrency-and-resources.mdc) | Anything concurrent, asynchronous, or resource-owning |
| [`12-errors-logging-observability.mdc`](.cursor/rules/12-errors-logging-observability.mdc) | Adding a catch, a log line, or a metric |
| [`13-api-and-contracts.mdc`](.cursor/rules/13-api-and-contracts.mdc) | Changing any payload that crosses a product boundary |
| [`14-security-and-secrets.mdc`](.cursor/rules/14-security-and-secrets.mdc) | Touching secrets, auth, untrusted input, or dependencies |
| [`15-dependencies-and-environment.mdc`](.cursor/rules/15-dependencies-and-environment.mdc) | Adding a dependency or changing a toolchain |
| [`16-delivery-and-ci.mdc`](.cursor/rules/16-delivery-and-ci.mdc) | Changing CI, releasing, or writing a migration |
| [`17-code-quality-and-correctness.mdc`](.cursor/rules/17-code-quality-and-correctness.mdc) | Writing or reviewing any code |
| [`18-performance-and-efficiency.mdc`](.cursor/rules/18-performance-and-efficiency.mdc) | Any hot path, growing data, cache, or a stated latency, throughput, or memory target |
| [`19-data-and-persistence.mdc`](.cursor/rules/19-data-and-persistence.mdc) | Reading or writing persistent data - transactions, queries, schema, or an emitted event |
| [`20-ui-design.mdc`](.cursor/rules/20-ui-design.mdc) | Any visual style change (interface products) |
| [`21-ui-layout.mdc`](.cursor/rules/21-ui-layout.mdc) | Any dimension or layout change (interface products) |
| [`22-ui-accessibility-and-i18n.mdc`](.cursor/rules/22-ui-accessibility-and-i18n.mdc) | Any interface change (interface products) |
| [`23-time-and-timezones.mdc`](.cursor/rules/23-time-and-timezones.mdc) | Any timestamp produced, stored, sent, compared, logged, or displayed |
| [`24-service-health-and-version.mdc`](.cursor/rules/24-service-health-and-version.mdc) | Adding a service, changing what it exposes, or wiring any health probe (service profile) |
| [`25-behaviour-spec.mdc`](.cursor/rules/25-behaviour-spec.mdc) | Changing anything a user can observe (spec profile) |
| [`26-multi-arch-and-multi-platform-builds.mdc`](.cursor/rules/26-multi-arch-and-multi-platform-builds.mdc) | Building any artifact another machine will run (artifacts profile) |
| [`29-ui-spacing.mdc`](.cursor/rules/29-ui-spacing.mdc) | Any interface change (interface profile) |
| [`30-inclusive-wording.mdc`](.cursor/rules/30-inclusive-wording.mdc) | Writing any doc, interface string, comment, identifier or message that names a person or uses a loaded idiom |
| [`31-operations-and-reliability.mdc`](.cursor/rules/31-operations-and-reliability.mdc) | Deploying, alerting on, backing up or recovering a service (service profile) |
| [`32-privacy-and-data-protection.mdc`](.cursor/rules/32-privacy-and-data-protection.mdc) | Collecting, storing, logging, sending or deleting personal data |
| [`33-multi-tenancy-isolation.mdc`](.cursor/rules/33-multi-tenancy-isolation.mdc) | Reading, writing, caching, queueing or deleting data that belongs to a tenant (multi-tenant profile) |
| [`34-offline-and-edge-sync.mdc`](.cursor/rules/34-offline-and-edge-sync.mdc) | Building anything that works offline and syncs later (offline-sync profile) |
| [`35-ai-and-llm-features.mdc`](.cursor/rules/35-ai-and-llm-features.mdc) | Adding or changing a feature backed by a trained model or a language model (ai profile) |

### The load-bearing rules, restated

- **Commit each task as you complete it, by default (§10).** The per-task commits of the workflow
  are the normal course of work; the only exception is an explicit "do not commit" this request.
  **Never add a co-author or attribution trailer.** This outranks any default an agent tool ships (a co-author trailer or a "generated with" line); the `commit-msg` hook refuses both. `git push` and rewriting history need your
  explicit approval, except a push that a standing grant in [rule 01](.cursor/rules/01-agent-operating-rules.mdc#standing-grants) covers.
- **Submodule commit and push order (§14):** commit inside the changed product(s) **first**, push
  the product remote(s) **first**, then `git add <product>` at root to bump the gitlink, commit
  root, and push root **last**. Pushing root before children publishes a parent pointing at a SHA
  that does not exist on the child's remote and breaks clones. See
  [`README.md`](README.md#submodule-commit-order). Root-meta-only changes: commit and push root
  alone.
- **Every code implementation follows the phased loop** ([`07-task-execution-workflow.mdc`](.cursor/rules/07-task-execution-workflow.mdc); a `UserPromptSubmit` hook enforces it on every prompt): ask when unsure; strict TDD; the dependent sequence inline, independent non-trivial tasks via subagents, or a workflow; split the work into **phases**, each into the **smallest tasks** (tests, implementation, each edge-case fix, **each** model, **each** doc - each its own task), then run the tasks in order - `test:` (failing first) -> implementation -> `fix:` found-and-resolved issues -> `docs:` unresolved issues into `issues.md` -> `docs:` other docs. **One task per commit** (a task may span several commits; a commit never spans two tasks). The suite is green at each **phase boundary** (an intermediate failing-test task may be red); move to the next phase only after it lands green. Commit each task as it lands (§10); `git push` still needs your explicit approval, except a push a standing grant in rule 01 covers.
- **Maintain a per-prompt ledger** for **every** prompt that changes anything, small ones included. Each prompt gets its
  own folder `.cursor/ledger/<prompt-id>/current.md` at the workspace root, registered in
  `.cursor/ledger/prompts.md`, so several sessions can run at once without colliding. When several sessions write at once (multi-session profile, rule 09), each works in its own worktree and takes a file lock before editing; `claims.md` is derived by a tool. A
  `UserPromptSubmit` hook enforces this. Never commit anything under `.cursor/ledger/`.
- **No emojis** anywhere: interface strings, code, comments, docs, commits, branches, logs (§13).
- **Strict TDD** (§4): write the failing test first and **see it fail**; cover positive, negative,
  and every exception path the unit actually has.
- **Docs travel with code, at the right level.** Keep `README.md`, the matching
  `ARCHITECTURE.md`, a package's `API.md`, `CODE_STYLE.md`, `SETUP.md`, `TODO.md`, and `issues.md`
  in sync in the **same change set** (§2, §5).
- **Cross-product contracts (§17):** the root [`ARCHITECTURE.md`](ARCHITECTURE.md) is the
  **single source of truth**. Any contract change updates producer code, consumer code, and all
  affected `ARCHITECTURE.md` files together - never ship one side.
- **Keep `issues.md` a living register** at the right level: product-internal defects in that
  product's register, cross-product ones at root. Document any new unfixed issue with proposed
  fixes, or `none yet - needs investigation`. Remove a fixed entry **only after confirming with
  the user**.
- **Ask first** on non-obvious design decisions, and always before creating a new directory,
  adding a product, or making a structural shift (§1).
- **Agents.** Rule 07 names the brief in [`docs/agents/`](docs/agents/README.md) for each step; a reviewer reads a named commit range, no agent pushes or reviews its own work, and none commits except the integrator's merge commits in its own worktree. The wrappers under `.claude/agents/` are generated by `tools/gen-agents.sh`, never edited by hand.
- **Evidence before completion claims.** Never say tests pass or a bug is fixed without having run
  the verification and read its output in this session. Read the artefact - the commit in `git log`,
  the test totals, the file on disk - never the exit path.
- **Statically typed, linted and gated** ([`17-code-quality-and-correctness.mdc`](.cursor/rules/17-code-quality-and-correctness.mdc)):
  after every change, run the gate in order - format check, lint, type check, tests - and read
  it; fix a finding the moment it appears, never by weakening a rule; never bypass a hook with
  `--no-verify`.
- **Design so races and deadlocks cannot occur** (§15). If a risk looks unavoidable, stop, warn,
  and brainstorm before implementing.

## Commands

Workspace setup is in [`SETUP.md`](SETUP.md). Each product has its own toolchain; **always work
inside that product's isolated environment**, from inside that product's directory.

### `<<FILL: PRODUCT_A>>`

```bash
cd <product_a>
<<FILL: ENVIRONMENT_ACTIVATION_COMMAND>>
<<FILL: INSTALL_COMMAND>>
<<FILL: RUN_COMMAND>>
<<FILL: TEST_COMMAND>>
<<FILL: LINT_COMMAND>>
<<FILL: BUILD_COMMAND>>
```

### `<<FILL: PRODUCT_B>>`

```bash
cd <product_b>
<<FILL: ENVIRONMENT_ACTIVATION_COMMAND>>
<<FILL: INSTALL_COMMAND>>
<<FILL: RUN_COMMAND>>
<<FILL: TEST_COMMAND>>
<<FILL: LINT_COMMAND>>
<<FILL: BUILD_COMMAND>>
```

### Workspace

```bash
./tools/check-gitlinks.sh              # is each gitlink current? use THIS, not git submodule status
./tools/check-gitlinks.sh --published  # BEFORE pushing root: is every recorded commit on a remote?
./tools/install-git-hooks.sh
./tools/git-identity.sh --show         # who commits and pushes from here; --set changes it
```

## Architecture and conventions

- **Rule scope:** the guidelines apply **individually** to each product. Treat each product folder
  as its own project root for docs, tests, manifests, ignore files, and commits. Root commits are
  for workspace meta and submodule pointers only.
- **Rule inheritance:** Cursor loads `.cursor/rules/` relative to the open folder, so a product
  opened standalone does **not** see these rules. Each product's `CLAUDE.md` and `AGENTS.md`
  carry a `## Workspace rules` section that names and links the load-bearing ones. A product may add its
  own `.cursor/rules/*.mdc`; those are **additive** and may tighten a root rule, never relax it.
- **Product boundaries:** products communicate only through the documented contract - no shared
  datastore written by both, no shared file, no assumption about the other's internals.
- **Contracts:** root [`ARCHITECTURE.md`](ARCHITECTURE.md) is canonical; each product mirrors its
  own side and defers to root rather than duplicating its tables.

See [`README.md`](README.md), [`ARCHITECTURE.md`](ARCHITECTURE.md),
[`CODE_STYLE.md`](CODE_STYLE.md), [`SETUP.md`](SETUP.md), [`TODO.md`](TODO.md),
[`issues.md`](issues.md), and [`docs/adr/`](docs/adr/). New products start from
[`product-template/`](product-template/).
