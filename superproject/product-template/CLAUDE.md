# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this
repository.

`<<FILL: PRODUCT_NAME>>` is `<<FILL: one or two sentences: what this product is and who it serves>>`. This
repository is a **git submodule** of the `<<FILL: WORKSPACE_NAME>>` workspace superproject - the workspace
root holds the canonical cross-product contracts and the cross-cutting agent rules. **Read those
before non-trivial or cross-product work.**

Stack: `<<FILL: LANGUAGES_AND_FRAMEWORKS_WITH_VERSIONS>>`.

## Commands

Full setup is in [`SETUP.md`](SETUP.md). Always work inside this product's isolated environment,
activated in the same shell session.

```bash
<<FILL: ENVIRONMENT_CREATE_COMMAND>>
<<FILL: ENVIRONMENT_ACTIVATION_COMMAND>>
<<FILL: INSTALL_COMMAND>>

<<FILL: RUN_COMMAND>>
<<FILL: TEST_COMMAND>>
<<FILL: SINGLE_TEST_COMMAND>>
<<FILL: LINT_COMMAND>>
<<FILL: FORMAT_COMMAND>>
<<FILL: TYPECHECK_COMMAND>>
<<FILL: BUILD_COMMAND>>
```

## Architecture and conventions

- **Layout:** `<<FILL: where entry points, services, domain, persistence, interface, and tests live>>`.
- **Boundaries:** dependencies point inward; the domain depends on nothing; transport and storage
  shapes are mapped at the boundary, never leaked through (§6).
- **Errors:** one catch-all per boundary; raise the application error with a user-safe
  `"Error in <operation>"` message; the handler returns it **verbatim** and logs the full stack.
- **Logging:** `<<FILL: the single logging facility>>`, obtained per module or class by name. Never raw
  standard output; never log secrets.
- **Shared state:** reached only through `<<FILL: the singleton or service that owns it>>`, behind an
  interface so the backing implementation can be swapped (§19).
- **Roles and enumerations:** one source of truth; never compare a hardcoded string at a call site.
- `<Any product-specific convention an agent must not get wrong.>`

See [`README.md`](README.md), [`ARCHITECTURE.md`](ARCHITECTURE.md),
[`CODE_STYLE.md`](CODE_STYLE.md), [`SETUP.md`](SETUP.md), [`TODO.md`](TODO.md), and
[`issues.md`](issues.md). `<State plainly which parts are implemented and which are planned, so
an agent does not assume code exists.>`

## Workspace rules (from the `<<FILL: WORKSPACE_NAME>>` superproject)

The canonical rules live in the **workspace root** `.cursor/rules/`. Cursor loads rules relative
to the folder that is open, so opening this product standalone does **not** load them - this
section is the bridge, and it is not optional reading. Each line names a rule and links it, plus
the facts local to this product; the rule's own text lives only in the rule. If the workspace root
is not available, say so in your response and work from the standalone list in
[`AGENTS.md`](AGENTS.md).

- [`00-master-guidelines.mdc`](../.cursor/rules/00-master-guidelines.mdc) - the §1-§29 spine every other rule extends.
- [`01-agent-operating-rules.mdc`](../.cursor/rules/01-agent-operating-rules.mdc) - permission boundaries, standing grants, evidence before
  completion claims. `git push` and rewriting history need your explicit approval, except a push
  that a standing grant in [rule 01](../.cursor/rules/01-agent-operating-rules.mdc#standing-grants) covers.
- [`02-ledger-tracking.mdc`](../.cursor/rules/02-ledger-tracking.mdc) - the per-prompt ledger. Here: it lives at the **workspace root**,
  never in this repository, and is never committed.
- [`03-doc-style.mdc`](../.cursor/rules/03-doc-style.mdc) - the format of every load-bearing doc. Here: [`README.md`](README.md),
  [`ARCHITECTURE.md`](ARCHITECTURE.md), a package's `API.md`, [`CODE_STYLE.md`](CODE_STYLE.md),
  [`SETUP.md`](SETUP.md), [`TODO.md`](TODO.md), [`issues.md`](issues.md), `CHANGELOG.md` and any
  ADR travel with the code, in the same change set.
- [`04-tdd-and-testing.mdc`](../.cursor/rules/04-tdd-and-testing.mdc) - strict TDD and testing depth.
- [`05-issues-tracking.mdc`](../.cursor/rules/05-issues-tracking.mdc) - the living register. Here: defects internal to this product live
  in [`issues.md`](issues.md); cross-product ones live in the workspace-root register.
- [`06-git-and-version-control.mdc`](../.cursor/rules/06-git-and-version-control.mdc) - commits, branches, **submodule order**. Here: this
  repository commits and pushes **first**, and the workspace root records the gitlink and pushes
  **last**. A submodule checkout is detached by default - check out a branch first. **Never add a
  co-author or attribution trailer**; this outranks any default an agent tool ships, and the
  `commit-msg` hook refuses both.
- [`07-task-execution-workflow.mdc`](../.cursor/rules/07-task-execution-workflow.mdc) - the phased loop: phases, then the smallest tasks, one
  task per commit, each committed as it lands.
- `../.cursor/rules/10-` through `19-` - architecture, concurrency, errors, contracts, security,
  dependencies, delivery, code quality, performance, data and persistence. Here: a cross-product
  contract change moves this product, the other product and every affected `ARCHITECTURE.md`
  together, and the workspace-root `ARCHITECTURE.md` is the source of truth; work inside this
  product's isolated environment, never a system-wide toolchain and never the workspace root's.
- [`23-time-and-timezones.mdc`](../.cursor/rules/23-time-and-timezones.mdc) - every timestamp
  produced, stored, sent, compared, logged or displayed.
- [`30-inclusive-wording.mdc`](../.cursor/rules/30-inclusive-wording.mdc) - wording about people in
  every doc, string, comment and identifier.
- [`32-privacy-and-data-protection.mdc`](../.cursor/rules/32-privacy-and-data-protection.mdc) -
  collecting, storing, logging, sending or deleting personal data.
- **The rules this product's profile adds**, each a line like those above:
  <<FILL: one line per profile rule this product needs, linking ../.cursor/rules/<file>>>. They
  are the workspace's chosen profile rules that govern this product, for example 20 to 22 and 29
  for an interface product. With the multi-session profile, add rules 08 and 09 (roles
  and orchestration, multi-session work) to this list and to the table in [`AGENTS.md`](AGENTS.md),
  in the same change.
- **Declaring the profiles (optional).** To have the workspace's `../tools/check-bridge-drift.sh`
  hold this product to its profiles, make the first line under this section's heading
  `Profiles: <list>` (names from the drift check's own list,
  `../tools/check-bridge-drift.sh --profile-rules`, comma or space separated, or `none`), the same
  line in [`AGENTS.md`](AGENTS.md). The check then requires every rule of those profiles in both
  bridges. Without the line the product declares none.
- **Agents.** The workspace's agent briefs, indexed in
  [`../docs/agents/README.md`](../docs/agents/README.md), name the agent for each step of the
  workflow (rule 07). A reviewer reads a named commit range against this product's
  [`CODE_STYLE.md`](CODE_STYLE.md) review checklist.

### Product-local rules

Any `.cursor/rules/*.mdc` in this repository is **additive** to the workspace rules: it may
tighten one, never relax or contradict it. See [`.cursor/rules/README.md`](.cursor/rules/README.md).
