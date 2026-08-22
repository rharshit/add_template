#!/usr/bin/env bash
#
# prompt-guard.sh - the single consolidated per-prompt guard.
#
# Registered as one Claude Code `UserPromptSubmit` hook (see .claude/settings.json), so the HARNESS
# runs it on EVERY prompt, before the model acts. Its stdout is injected into the model's context.
# It emits, in order, BOTH deterministic directives that must never be missed:
#
#   Part 1 - the per-prompt LEDGER directive (.cursor/rules/02-ledger-tracking.mdc). Unconditional:
#            a ledger applies to every prompt. Branches CREATE vs RESUME on whether a ledger exists.
#   Part 2 - the per-prompt TASK-EXECUTION-WORKFLOW directive
#            (.cursor/rules/07-task-execution-workflow.mdc). Conditional in wording: the per-task
#            loop governs code implementation; a question or docs-only prompt skips its code steps.
#
# Consolidating the two former guards (ledger-guard.sh + task-workflow-guard.sh) into one file keeps
# a single source of enforcement wired by a single settings entry.
#
# DETECTS + INSTRUCTS only; it never creates the ledger itself (an unpopulated stub would make the
# next prompt try to "resume" empty work). Fast, read-only, no dependencies beyond coreutils and a
# shell. Resolves the repo root from its own location so it works regardless of cwd or environment.
# Always exits 0: a hook failure must never block a prompt.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LEDGER="$ROOT/.cursor/ledger/current.md"
OUTPUTS_DIR="$ROOT/.cursor/ledger/outputs"

# ===========================================================================================
# Part 1 - LEDGER directive
# ===========================================================================================
printf '=== MANDATORY: PER-PROMPT LEDGER RULE (enforced by the UserPromptSubmit hook) ===\n'

if [ -f "$LEDGER" ]; then
  # ---- RESUME PATH: a ledger from a prior/interrupted prompt exists ----
  statuses="$(grep -nE '^\- \[[A-Za-z0-9-]+\]|status: (yet-to-start|started|completed|error)' "$LEDGER" 2>/dev/null || true)"
  pending="$(grep -cE 'status: (yet-to-start|started|error)' "$LEDGER" 2>/dev/null || echo 0)"
  outputs="$(ls -1 "$OUTPUTS_DIR" 2>/dev/null | sed 's/^/      - /' || true)"
  [ -z "$outputs" ] && outputs="      (none saved yet)"

  cat <<EOF
A LEDGER ALREADY EXISTS at .cursor/ledger/current.md ($pending task(s) not yet 'completed').
This is a RESUME situation. Before doing ANYTHING else you MUST:
  1. Read .cursor/ledger/current.md IN FULL and every file under .cursor/ledger/outputs/.
  2. For each task marked 'completed', VERIFY its saved output file actually exists and is correct.
     If a 'completed' task has no/incomplete output, treat it as NOT done and redo it.
  3. Do NOT re-run any genuinely-completed task - reuse its saved output.
  4. Resume from the first task that is 'started' (interrupted) or 'yet-to-start', in ledger order.
  5. Keep updating THIS SAME ledger in place (do not start a fresh one for a continuation).
  6. If - and only if - this new prompt is a DIFFERENT, unrelated task (not a continuation), the
     prior session's cleanup was missed: verify its work is truly complete, then REPLACE current.md
     with a fresh ledger for the new prompt (and clear stale outputs).
  7. The prompt is complete ONLY when every task is 'completed' with a verified saved output; only
     then delete .cursor/ledger/current.md and everything under outputs/, and print the
     confirmation line.
  8. Any new/updated task entries and output files must follow the one documented style (see the
     "Documentation style" section of .cursor/rules/02-ledger-tracking.mdc): output files use the
     "# <task-id> - <title>" / "## What was done" / "## Result / evidence" template; no emojis;
     ASCII glyphs.

Current ledger task statuses (source of truth - re-read the file, this is a hint):
$statuses

Saved outputs present:
$outputs
EOF
else
  # ---- CREATE PATH: no ledger -> this is a fresh prompt ----
  cat <<'EOF'
NO LEDGER EXISTS. This is a fresh prompt. Your FIRST action - before any exploration, tool call,
or answer - MUST be to create .cursor/ledger/current.md and populate it with the FULL task
breakdown for THIS prompt. Follow .cursor/rules/02-ledger-tracking.mdc exactly:
  1. Break the prompt into concrete, ordered tasks/workflow steps ([T1], [T2], ...). Write the plan
     BEFORE executing the first task. If new tasks emerge mid-run, append them immediately.
  2. Each task line leads with "status: <one of yet-to-start|started|completed|error>", adds
     "| result: <pass|fail|blocked>" once a verdict exists, then the task title; the fuller
     description and the "output:" line go on indented lines beneath. Flip status to 'started'
     right before working on a task; to 'completed'/'error' immediately after, adding the result
     once it is known.
  3. On 'completed': write the task's real, DETAILED output to .cursor/ledger/outputs/<task-id>.md
     (detailed enough that a fresh run could understand exactly what was done and reuse it), and
     record that output path next to the task in current.md. Then VERIFY the output file was
     written correctly.
  4. On 'error': record the actual error next to the task and stop rather than pushing past a
     failed dependency (unless it is genuinely isolated).
  5. Be DETAILED in every ledger entry and output - an interrupted run must be able to continue
     precisely from the saved state, knowing exactly what is done and what remains.
  6. The prompt is complete ONLY when every task is 'completed' with a verified saved output. Only
     then: confirm the ledger and task list agree, delete current.md and everything under outputs/,
     and print exactly: "Ledger cleared, outputs cleared, all tasks completed." as the LAST line.
  7. .cursor/ledger/ is gitignored - never stage or commit anything under it.

STYLE (one consistent style for the ledger, its tasks, and its outputs - full spec in the
"Documentation style" section of .cursor/rules/02-ledger-tracking.mdc):
  - Task IDs T1, T2, ... - monotonic, never reused; append new tasks as they arise. A task's tag
    line leads with "status: <state>", adds "| result: <verdict>" once a verdict exists, then the
    title; the fuller description sits indented beneath.
  - The output: line is "(none yet)" until done, then the outputs/<task-id>.md path plus a
    one-line result summary.
  - Each outputs/<task-id>.md uses the template: a "# <task-id> - <title>" heading, then a
    "## What was done" section, a "## Result / evidence" section, and an optional
    "## Notes / follow-ups".
  - No emojis; ASCII glyphs (use -> not unicode arrows); backticks for paths/ids/commands; plain
    and terse.

Even for a small or single-step prompt, create a minimal (e.g. one-task) ledger. This is not
optional.
EOF
fi

# ===========================================================================================
# Part 2 - TASK-EXECUTION-WORKFLOW directive
# ===========================================================================================
cat <<'EOF'

=== MANDATORY: PER-PROMPT TASK-EXECUTION WORKFLOW (enforced by the UserPromptSubmit hook) ===
If THIS prompt involves ANY code implementation - a new feature, an enhancement, a refactor, a
bugfix, or any change to code - you MUST follow the per-task loop in
.cursor/rules/07-task-execution-workflow.mdc. No exceptions, not even for a "small" or single-step
change. If the prompt is purely a question, a read-only investigation, or a docs/rules-only edit
with no code, the loop's code/test steps do not apply - but still apply the parts that do (ask when
a decision is non-obvious; keep docs conforming to 03-doc-style.mdc; record unresolved issues).

Before implementing:
  1. ASK when a decision is genuinely non-obvious - give concrete options plus a recommendation
     (master 1). Do the parts that do not depend on the answer first; block only when proceeding
     under any assumption would be unsafe or waste the work.
  2. DECOMPOSE the work into tasks and execute them with SUBAGENT-DRIVEN development - one isolated
     sub-agent per task - UNLESS the work is driven through a WORKFLOW (a single deterministic
     multi-agent orchestration). Those are the two modes. Never let independent tasks race on one file.
  3. STRICT TDD: for each unit write the tests FIRST - positive, negative, and every exception path
     the unit actually has - see them FAIL for the right reason, then implement the minimum that
     makes them pass (master 4). Do not invent tests for exceptions the unit never raises.

Per-task COMMIT SEQUENCE - each item is its OWN commit, in THIS order; skip one that does not apply;
NEVER fold two into one commit; NEVER let one commit span two tasks:
  1. `test:`  the failing tests, first. This commit is RED by design.
  2. impl     `feat:`/`fix:`/`refactor:`/`perf:` - the minimum to make the tests pass; suite green.
  3. `fix:`   each issue found AND resolved while doing the task - one concern per commit.
  4. `docs:`  each issue found but NOT resolved -> the correct-level `issues.md` (proposed fix, or
              "none yet - needs investigation").
  5. `docs:`  every other doc the task invalidated - ONE DOCUMENT PER `docs:` COMMIT (03-doc-style.mdc).

Invariants:
  - ONE task per commit; ONE concern per commit; ONE document per `docs:` commit.
  - The test suite is green at every TASK BOUNDARY (an intermediate `test:` commit may be red).
  - A task's tests, code, issue records, and docs travel together WITHIN that task's sequence -
    never deferred to a later task.
  - Move to the NEXT task only after the current task's full sequence has landed.
  - Committing during authorized execution of a plan/task list is covered by that authorization
    (master 10); a plain question or ad-hoc edit is NOT authorization. `git push` ALWAYS needs an
    explicit request, and the submodule commit/push order (master 14) is unchanged.

The authoritative, full text is .cursor/rules/07-task-execution-workflow.mdc - read it before any
non-trivial code work. This directive is a reminder of it, not a replacement.
EOF

exit 0
