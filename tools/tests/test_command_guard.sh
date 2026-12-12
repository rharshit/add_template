#!/usr/bin/env bash
#
# test_command_guard.sh - behavioural tests for .claude/hooks/command-guard.py in each variant.
#
# The guard is an agent PreToolUse hook: it reads the tool call as JSON on stdin and exits 2 (block,
# reason on stderr) for a whole-tree git command that would discard or sweep up work that is not
# the caller's, and 0 for everything else. It fails open: input it cannot parse is allowed.
#
# Run:  bash tools/tests/test_command_guard.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_ROOT="$(cd "$TESTS_DIR/../.." && pwd)"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() { printf '  FAIL - %s\n' "$1"; FAILS=$((FAILS + 1)); }

echo "test_command_guard.sh"

if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 not installed - command-guard cannot be exercised here (SKIP)"
  exit 0
fi

# guard <variant> <command string>: sets RC and ERR.
guard() {
  local json
  json="$(python3 -c 'import json,sys; print(json.dumps({"tool_name":"Bash","tool_input":{"command":sys.argv[1]}}))' "$2")"
  ERR="$(printf '%s' "$json" | python3 "$TEMPLATE_ROOT/$1/.claude/hooks/command-guard.py" 2>&1 >/dev/null)"; RC=$?
}
blocks() { guard "$1" "$2"; [ "$RC" -eq 2 ] && pass "$1 blocks: $2" || fail "$1 blocks: $2 (rc=$RC)"; }
allows() { guard "$1" "$2"; [ "$RC" -eq 0 ] && pass "$1 allows: $2" || fail "$1 allows: $2 (rc=$RC err=$ERR)"; }

for v in single-repo superproject; do
  [ -f "$TEMPLATE_ROOT/$v/.claude/hooks/command-guard.py" ] && pass "$v: guard exists" || { fail "$v: guard exists"; continue; }
  blocks "$v" "git stash"
  blocks "$v" "git stash push -m wip"
  blocks "$v" "git reset --hard"
  blocks "$v" "git reset --hard HEAD~1"
  blocks "$v" "git checkout -- ."
  blocks "$v" "git checkout ."
  blocks "$v" "git restore ."
  blocks "$v" "git restore --staged --worktree -- ."
  blocks "$v" "git clean -fd"
  blocks "$v" "git add -A"
  blocks "$v" "git add ."
  blocks "$v" "git add --all"
  blocks "$v" "git commit -am 'fix: x'"
  blocks "$v" "git commit -a -m 'fix: x'"
  blocks "$v" "cd sub && git stash"
  blocks "$v" "git -C some/dir reset --hard"
  blocks "$v" "GIT_DIR=x git stash list"
  blocks "$v" "echo ok; git clean -n -x -f"
  blocks "$v" "git submodule update --init --recursive"
  allows "$v" "git status"
  allows "$v" "git add -- src/a.txt"
  allows "$v" "git add src/a.txt docs/b.md"
  allows "$v" "git commit -m 'docs: mention git stash in prose' -- README.md"
  allows "$v" "git restore -- src/a.txt"
  allows "$v" "git checkout -- src/a.txt"
  allows "$v" "git checkout main"
  allows "$v" "git reset -- src/a.txt"
  allows "$v" "git clean -n"
  allows "$v" "git submodule update --init -- productA"
  allows "$v" "grep -rn 'git stash' docs"
  allows "$v" "ls -la"
  # Fail open on input it cannot read.
  ERR="$(printf 'not json' | python3 "$TEMPLATE_ROOT/$v/.claude/hooks/command-guard.py" 2>&1)"; RC=$?
  [ "$RC" -eq 0 ] && pass "$v: fails open on bad input" || fail "$v: fails open on bad input (rc=$RC)"
  ERR="$(printf '{"tool_name":"Edit","tool_input":{}}' | python3 "$TEMPLATE_ROOT/$v/.claude/hooks/command-guard.py" 2>&1)"; RC=$?
  [ "$RC" -eq 0 ] && pass "$v: ignores other tools" || fail "$v: ignores other tools (rc=$RC)"
  # Registered in settings.json as a PreToolUse hook on Bash.
  grep -q 'command-guard.py' "$TEMPLATE_ROOT/$v/.claude/settings.json" && grep -q '"PreToolUse"' "$TEMPLATE_ROOT/$v/.claude/settings.json" \
    && pass "$v: registered in settings.json" || fail "$v: registered in settings.json"
done

echo ""
if [ "$FAILS" -eq 0 ]; then echo "PASS (test_command_guard.sh)"; exit 0
else echo "FAIL: $FAILS check(s) (test_command_guard.sh)"; exit 1; fi
