# Tools

The repository's own scripts. Each `<tool>.sh` has a sibling `<tool>.test.sh`;
`./tools/gate.sh --tests` runs them all. Some tools exist only where their variant or profile
ships them - the table says which.

## The checker contract

Every checker follows one contract, so a script, a hook or CI can read any of them the same way:

| Exit | Meaning |
|------|---------|
| `0` | verified - the property holds |
| `1` | a finding - the property does not hold; the lines above the verdict say where |
| `2` | could not check - bad usage, missing input, not a git repository, or nothing to check |
| `3` | incomplete: refused by the hook, failed by CI - nothing failed, but a step was skipped for a missing tool (`gate.sh`, `check-gate.sh`) |

The last line printed is the verdict: `VERDICT: verified`, `VERDICT: finding`,
`VERDICT: could not check` or `VERDICT: incomplete`. A checker that looked at nothing says
`could not check`, never `verified`. The pre-commit hook warns on 2 and refuses on 3; CI fails on
both. A tool that acts (takes a lock, runs a command) documents its own
exit codes in its header. `-h` prints the usage of any tool.

## Index

| Tool | What it does | Where |
|------|--------------|-------|
| `install-git-hooks.sh` | Points `core.hooksPath` at `.githooks/`; in a superproject root also sets `push.recurseSubmodules=check` and `submodule.recurse=false` | every repository |
| `gate.sh` | The verification gate: shell checks, then format, lint, types from `gate.conf`; `--tests` adds targeted tests and self-tests; `--full` the guard pack and full suite | every repository |
| `tool-check.sh` | Checks the machine has the tools `tool-check.conf` lists; run at session start | repository root |
| `check-placeholders.sh` | Lists every remaining `<<FILL: ...>>` marker; bootstrap is done when it passes | every repository |
| `check-portable-paths.sh` | Refuses home-directory paths in executed configuration | every repository |
| `issue-register.sh` | Checks, and with `--write` regenerates, the derived parts of `issues.md` | every repository |
| `audit.sh` | Runs the vulnerability and licence scans in `audit.conf`; scheduled weekly | every repository |
| `run-checked.sh` | Runs a command against an exit code stated before the run; refuses a stderr write, a signal or a timeout read as a code | every repository |
| `absence-guard.sh` | Refuses an absence claim measured on a tree behind its base or dirty; prints the provenance sentence | every repository |
| `gate-freshness.sh` | Counts the files a gate run wrote, against a stamp taken before it; refuses an empty match or a future-dated file | every repository |
| `workspace-root.sh` | Prints the workspace root - the primary checkout, shared by every worktree and product - that the ledger, mailbox, tool state and prompt guard all use | every repository |
| `check-gitlinks.sh` | Compares each recorded gitlink with its product's checkout; `--published` before a root push | superproject root |
| `check-gate.sh` | Runs the gate of each product whose gitlink a root commit bumps | superproject root |
| `check-bridge-drift.sh` | Checks each product's agent index files list the same, existing root rules | superproject root |
| `ledger-claims.sh` | Takes and releases file locks and derives `claims.md` (rule 09) | multi-session profile |
| `seat-worktree.sh` | Creates and removes one git worktree per concurrent session | multi-session profile |
| `allocate-name.sh` | Reserves the next issue id or migration number across worktrees | multi-session profile |
| `mailbox.sh` | A file mailbox between sessions: send, list, watch, handled, and a hold on every send | multi-session profile |
| `resource-lock.sh` | A fair mutex with owner liveness for a shared resource | multi-session profile |
| `slot.sh` | A memory-gated semaphore every build or test run goes through | multi-session profile |
| `multiarch-check.sh` | Checks build files against the target matrix in `multiarch.conf` | artifacts profile |

## Shared stores

The ledger (`.cursor/ledger/`), the mailbox and the tool state (`tool-state/` in the git directory)
live once per workspace, at its root, which `workspace-root.sh` names. A session in a linked
worktree, in a product submodule or in a product's worktree reaches the same stores as one in the
primary checkout. No tool creates the ledger as a side effect: one that needs it and finds none
stops with exit 2.

## Writing a new tool

Write `<tool>.test.sh` first and see it fail; keep the tool portable (bash 3.2, no
dependencies beyond git and coreutils), under about 300 lines, ASCII only, on the contract above;
add it to the table in the same commit.
