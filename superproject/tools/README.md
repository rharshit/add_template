# Tools

The repository's own scripts. Each `<tool>.sh` has a sibling `<tool>.test.sh`. One test stands
alone, at the repository root (a product of a superproject ships none: its hooks and tools are the
workspace's, so the workspace root's test covers them): `guard-faults.test.sh` plants each guarded
fault - an attribution line on a merge, revert or fixup commit, a checker given nothing to read, a
gate step whose tool is missing, an oversized or non-executable staged file - in scratch
repositories built from the project's own hooks and tools, and fails when a guard lets one through;
CI runs it weekly once the schedule trigger in `ci.yml.example` is on (CI ships off). A new guard
gets its case there. `./tools/gate.sh --tests` runs every test. Some tools exist only where their
variant or profile ships them - the table says which.

## The checker contract

Every checker follows one contract, so a script, a hook or CI can read any of them the same way:

| Exit | Meaning |
|------|---------|
| `0` | verified - the property holds |
| `0` | nothing to check - a scoped checker (`check-gate.sh`, `check-gitlinks.sh --index`, `check-bridge-drift.sh`) whose scope is empty on this commit, which is normal; it prints `VERDICT: nothing to check`, never `verified` |
| `1` | a finding - the property does not hold; the lines above the verdict say where |
| `2` | could not check - bad usage, missing input, not a git repository, or nothing to read |
| `3` | incomplete: refused by the hook, failed by CI - nothing failed, but a step was skipped for a missing tool (`gate.sh`, `check-gate.sh`, `audit.sh`) |

The last line printed is the verdict: `VERDICT: verified`, `VERDICT: finding`,
`VERDICT: could not check`, `VERDICT: incomplete`, or for a scoped checker with an empty scope
`VERDICT: nothing to check`. A checker that looked at nothing says
`could not check`, never `verified`. The pre-commit hook warns on 2 and refuses on 3; CI fails on
both. A tool that acts (takes a lock, runs a command) documents its own
exit codes in its header. `-h` prints the usage of any tool.

## Index

A checker's exit codes are the contract above unless its row says otherwise; a tool that acts
names its own codes in its header.

| Tool | What it does | Where |
|------|--------------|-------|
| `install-git-hooks.sh` | Points `core.hooksPath` at `.githooks/`; in a superproject root also sets `push.recurseSubmodules=check` and `submodule.recurse=false`. Run once per clone. Exit 0 installed, 1 not a git repository or no `.githooks/` | every repository |
| `git-identity.sh` | Keeps who commits and who pushes from this project on this PC - name, email and GitHub user - in the gitignored `.git-identity`, and applies it to the clone's git configuration. `--ask` in a terminal or `--set` from an agent records it, `--suggest` lists candidates from past commits and this PC's GitHub logins, `--show` prints it; the hooks call its `--check-` forms. The workspace root's file covers every product; `--set --here` gives one its own. Exit 0 done or right, 1 none recorded or a commit or push refused, 2 could not run | every repository |
| `gate.sh` | The verification gate. The shell step reads every `*.sh` file and git hook, tracked or untracked but not ignored (`--staged`: the staged ones), with `bash -n`, then `shellcheck` and `shfmt -d`, and prints how many files it read; then format, lint, types and multiarch from `gate.conf`; `--tests` adds targeted tests and every tracked `*.test.sh`, the agent hooks' own included; `--full` the guard pack and full suite. A step skipped for a missing tool makes the run incomplete. Run before every commit (the pre-commit hook runs `--staged`) and in CI. Exit 0/1/2, 3 incomplete | every repository |
| `gate.conf` | The commands `gate.sh` runs, one `<step>: <command>` line each (format, lint, types, multiarch, tests, guard-pack, full-suite), and the forward-only migrations settings the pre-commit hook reads (`migrations-dir:`, `default-branch:`, `migrations-exempt:`). Fill it at bootstrap | every repository |
| `tool-check.sh` | Checks the machine has the tools `tool-check.conf` lists. Run at session start. Exit 0/1 (a mandatory tool missing)/2 | repository root |
| `tool-check.conf` | The one list of the tools the project needs on a machine, each mandatory or optional | repository root |
| `check-placeholders.sh` | Lists every remaining `<<FILL: ...>>` marker; bootstrap is done when it passes. It skips `.github/workflows/*.example`, which keep theirs until CI is turned on. Exit 0/1/2 (2 also when no tracked text file was read) | every repository |
| `check-portable-paths.sh` | Refuses home-directory paths in executed configuration (agent harness settings, MCP configs, git hooks, CI workflows). The pre-commit hook runs it on staged config. Exit 0/1/2 (2 also when no file was scanned) | every repository |
| `check-hook-timeouts.sh` | Checks the agent harness settings: every hook timeout is in seconds (at most 600), every hook command is rooted at the project folder, and every hook file it names exists. Needs `python3`. The pre-commit hook runs it when a settings file is staged. Exit 0/1/2 (2 also when there is no settings file or no hook) | every repository |
| `check-current-state.sh` | Checks each rule's dated "Current state" block: it carries a date, every workflow it names exists, and every workflow present, the running ones of a superproject's products included, is named by some block. Run after adding, renaming or removing a workflow. Exit 0/1/2 (2 also while a block still holds a fill marker) | repository root |
| `check-rule-refs.sh` | Checks the rules' references to each other: `rule NN` names a rule file, a relative link and its `#anchor` resolve, a cited topic appears in the rule cited, and a "defers here" claim is returned. A missing rule of a profile the project did not apply (read from `.template-version`) is a NOTE, not a finding. Run after editing a rule. Exit 0/1/2 (2 also with no rule file to read) | repository root |
| `check-rule-budget.sh` | Sums the bytes of the always-on rules (`alwaysApply: true`) and reports a finding above the budget in `check-rule-budget.conf`. Run after adding to an always-on rule. Exit 0/1/2 (2 also with no rule file) | repository root |
| `check-rule-budget.conf` | `BUDGET_BYTES`, the most bytes the always-on rules may total | repository root |
| `check-patch.sh` | Names what a patch does before it is applied (`git apply --stat --summary`) and refuses a delete, rename, copy or mode change without `--allow-ops`, a path change with no rename header, an absolute or `..` path, a path outside `--only`, and a patch that does not apply. Run before applying a patch someone handed over. Exit 0/1/2 | repository root |
| `compare-test-counts.sh` | Compares a baseline test run with a later one, suite by suite (JUnit XML folders or counts files), and reports a suite that ran fewer tests or is gone. Run after a rename or refactor that moves tests. Exit 0/1/2 | repository root |
| `gen-agents.sh` | Generates each agent wrapper file from its harness-neutral brief in `docs/agents/`, never edited by hand; `--check` (the default) reports a missing, out-of-date or stale wrapper, `--write` regenerates. The pre-commit hook runs `--check` when a brief or wrapper is staged. Exit 0/1/2 | repository root |
| `issue-register.sh` | Checks, and with `--write` regenerates, the derived parts of `issues.md`: the summary table, the Contents list of a banded register, the optional count line and the used-ids footer. The check wants one summary row per entry carrying its severity; the row order and titles are left to `--write`, which renders them from the entries. It also reports a duplicate id, a field above Severity (Status, State and Products follow it in any order), an entry out of order, and one under a band heading its Severity does not name. Reads the id prefix the register declares; while that is missing or a placeholder it cannot check. The pre-commit hook runs it on each staged `issues.md`. Exit 0/1/2 | every repository |
| `audit.sh` | Runs the vulnerability and licence scans in `audit.conf`; a scanner that is not installed is a skip that makes the run incomplete, or a finding with `--require-tools` (what CI passes). Scheduled weekly. Exit 0/1/2, 3 incomplete | every repository |
| `audit.conf` | The audit's scanners, one `<name>: <command>` line each; ships with commented examples per ecosystem | every repository |
| `run-checked.sh` | Runs a command against an exit code stated before the run; refuses a stderr write, a signal or a timeout read as a code | every repository |
| `absence-guard.sh` | Refuses an absence claim measured on a tree behind its base or dirty; prints the provenance sentence. Run before writing "X does not exist" | every repository |
| `gate-freshness.sh` | Counts the files a gate run wrote, against a stamp taken before it; refuses an empty match or a future-dated file | every repository |
| `workspace-root.sh` | Prints the workspace root - the primary checkout, shared by every worktree and product - that the ledger, mailbox, tool state and prompt guard all use | every repository |
| `check-gitlinks.sh` | Compares each recorded gitlink with its product's checkout; `--index` only the staged ones (the pre-commit hook), so a product ahead in the middle of a phase holds back no other, `--published` also requires every recorded commit on a remote, before a root push. Exit 0 (also when `--index` finds none staged)/1/2 (2 also when no gitlink is recorded) | superproject root |
| `check-gate.sh` | Runs the gate of each product whose gitlink a root commit bumps; the root pre-commit hook runs it. Exit 0 (also when nothing is bumped)/1/2, 3 a product gate incomplete | superproject root |
| `check-gate-contract.sh` | Checks every product's `tools/gate.sh` still honours the gate's contract with only bash and git on PATH: exit 3 or 0 with the matching verdict, the same answer from any directory, and exit 2 on an unknown option. Run after replacing or editing a product gate. Exit 0/1/2 (2 also when no product holds a gate) | superproject root |
| `check-bridge-drift.sh` | Checks each product's agent index files (`## Workspace rules`) list the same, existing root rules, every always-on core rule, and every rule of a profile the product declares on its `Profiles:` line; `--profile-rules` prints the rule numbers each profile carries. The root pre-commit hook runs it when an agent index file or a gitlink is staged. Exit 0/1/2 | superproject root |
| `ledger-claims.sh` | Takes and releases file locks and derives `claims.md` (rule 09); `--take-commit`/`--release-commit` hold one worktree's commit mutex, `--take-registry`/`--release-registry` the registry mutex around a hand edit of `prompts.md`, `--beat` refreshes a prompt's live locks. A file lock is released only once its path has landed, asked in the caller's own checkout. `--check` follows the contract | multi-session profile |
| `seat-worktree.sh` | Creates and removes one git worktree per concurrent session; in a superproject, a product's is kept out of the root's `git status` | multi-session profile |
| `work-status.sh` | Prints, read-only, the ledger's prompts, every lock with its heartbeat, each local branch's last commit and the newest report. Run any time, by any session or person. Exit 0 printed, 2 bad usage or not in a git repository | multi-session profile |
| `allocate-name.sh` | Reserves the next issue id or migration number across worktrees; `--floor <n>` (or `R-42`, as a register footer writes it) and `--floor-from <register>` start above the ids already used | multi-session profile |
| `mailbox.sh` | A file mailbox between sessions: send, list, watch, handled, and a hold on every send | multi-session profile |
| `resource-lock.sh` | A fair mutex with owner liveness for a shared resource | multi-session profile |
| `slot.sh` | A memory-gated semaphore every build or test run goes through: at most `SLOTS` runs at once, each held back until the free-memory floor in `usage.conf` is met (read three times, the lowest taken, and again after a wait for a slot) and, where one is set, the ceiling on memory plus swap in use; a waiting `--heavy` run leaves a marker that holds back new normal runs, so it cannot wait for ever | multi-session profile |
| `slot.conf` | `SLOTS`, how many build or test runs may go at once. A memory floor still set here wins over `usage.conf`, with a warning to move it | multi-session profile |
| `usage.conf` | The one home of the usage and capacity thresholds - wrap-up and hard-stop percentages, rollcall minutes, batch size and the memory floors and ceiling; `slot.sh` reads those, and a rule or brief names a key, never a copy of its number | multi-session profile |
| `multiarch-check.sh` | Checks build files against the target matrix in `multiarch.conf`: a pinned compose platform, a plain `docker build`, a `buildx` build with no `--platform`, a target named nowhere. A local image never pushed is exempt on a build line carrying `# multi-arch-exempt: <reason>`. The gate's multiarch step. Exit 0/1/2 | artifacts profile |
| `multiarch.conf` | The target matrix itself: every `target <os>/<arch>` each build must produce, and each `gap` with its reason. The rule, CI and docs link it rather than copy it | artifacts profile |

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
