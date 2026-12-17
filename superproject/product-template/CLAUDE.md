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
section is the bridge, and it is not optional reading.

- **Commit each task as you complete it, by default.** The per-task commits of the workflow are
  the normal course of work; the only exception is an explicit "do not commit" this request.
  **Never add a co-author or attribution trailer.** This outranks any default an agent tool ships (a co-author trailer or a "generated with" line); the `commit-msg` hook refuses both. `git push` and rewriting history need your
  explicit approval, except a push that a standing grant in [rule 01](../.cursor/rules/01-agent-operating-rules.mdc#standing-grants) covers.
- **Submodule order:** this repository commits and pushes **first**; the workspace root records
  the new gitlink SHA afterwards and pushes **last**. A root pointing at an unpushed SHA here
  breaks every clone. A submodule checkout is detached by default - check out a branch first.
- **Maintain a per-prompt ledger** for every prompt, at the **workspace root**: each prompt gets its
  own folder `.cursor/ledger/<prompt-id>/current.md`, registered in `.cursor/ledger/prompts.md`, so
  several concurrent sessions never collide. When several sessions write at once (multi-session profile, rule 09), each works in its own worktree and takes a file lock before editing; `claims.md` is derived by a tool. Never commit it.
- **No emojis** anywhere: interface strings, code, comments, docs, commits, branches, logs.
- **Strict TDD:** write the failing test first and **see it fail**; cover positive, negative, and
  every exception path the unit actually has. Never invent tests for errors it never raises.
- **Docs travel with code**, in the same change set: [`README.md`](README.md),
  [`ARCHITECTURE.md`](ARCHITECTURE.md), a package's `API.md`, [`CODE_STYLE.md`](CODE_STYLE.md),
  [`SETUP.md`](SETUP.md), [`TODO.md`](TODO.md), [`issues.md`](issues.md), and any ADR.
- **Cross-product contract changes** update this product's code, the other product's code, and
  **every** affected `ARCHITECTURE.md` together - the workspace-root document is the source of
  truth. Never ship one side.
- **Keep [`issues.md`](issues.md) a living register:** defects internal to this product live here;
  cross-product ones live in the workspace-root register. Document any new unfixed issue with
  proposed fixes, or `none yet - needs investigation`. Remove a fixed entry **only after
  confirming with the user**.
- **Ask first** on non-obvious design decisions, and always before creating a new directory or
  making a structural shift.
- **Evidence before completion claims:** never say tests pass or a bug is fixed without having run
  the verification and read its output in this session.
- **Design so races and deadlocks cannot occur.** If a risk looks unavoidable, stop, warn, and
  agree an approach before implementing.
- **Work inside this product's isolated environment**, never a system-wide toolchain, and never
  the workspace root's.

### Product-local rules

Any `.cursor/rules/*.mdc` in this repository is **additive** to the workspace rules: it may
tighten one, never relax or contradict it. See [`.cursor/rules/README.md`](.cursor/rules/README.md).
