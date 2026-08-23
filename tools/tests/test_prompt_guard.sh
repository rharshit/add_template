#!/usr/bin/env bash
#
# test_prompt_guard.sh - assert the consolidated per-prompt guard emits BOTH the ledger and the
# task-execution-workflow directives, on both the FIRST-prompt and EXISTING-prompts paths, and
# always exits 0.
#
# The ledger now supports several concurrent prompts, each in its own .cursor/ledger/<prompt-id>/
# folder. The guard branches on whether ANY such folder exists. Because it resolves its ledger root
# from its own location (../..), the test copies it into a throwaway project tree so it can toggle
# whether a prompt ledger exists at that root.
#
# Run:  bash template/tools/tests/test_prompt_guard.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_ROOT="$(cd "$TESTS_DIR/../.." && pwd)"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() { printf '  FAIL - %s\n' "$1"; FAILS=$((FAILS + 1)); }

LEDGER_HEADER='MANDATORY: PER-PROMPT LEDGER RULE'
WORKFLOW_HEADER='MANDATORY: PER-PROMPT TASK-EXECUTION WORKFLOW'

# Build a throwaway project with the guard installed at <root>/.claude/hooks/.
make_project() {
  local variant="$1" root
  root="$(mktemp -d "${TMPDIR:-/tmp}/pg-test.XXXXXX")"
  mkdir -p "$root/.claude/hooks"
  cp "$TEMPLATE_ROOT/$variant/.claude/hooks/prompt-guard.sh" "$root/.claude/hooks/prompt-guard.sh"
  printf '%s' "$root"
}

run_guard() { bash "$1/.claude/hooks/prompt-guard.sh" 2>/dev/null; }

assert_contains() { case "$2" in *"$3"*) pass "$1";; *) fail "$1 (missing: $3)";; esac; }

echo "test_prompt_guard.sh"

for variant in single-repo superproject; do
  src="$TEMPLATE_ROOT/$variant/.claude/hooks/prompt-guard.sh"
  if [ ! -f "$src" ]; then
    fail "$variant: prompt-guard.sh exists"
    continue
  fi
  pass "$variant: prompt-guard.sh exists"

  # Old scripts must be gone once consolidated.
  [ ! -f "$TEMPLATE_ROOT/$variant/.claude/hooks/ledger-guard.sh" ] \
    && pass "$variant: ledger-guard.sh removed" || fail "$variant: ledger-guard.sh removed"
  [ ! -f "$TEMPLATE_ROOT/$variant/.claude/hooks/task-workflow-guard.sh" ] \
    && pass "$variant: task-workflow-guard.sh removed" || fail "$variant: task-workflow-guard.sh removed"

  # FIRST path: no prompt ledgers present.
  root="$(make_project "$variant")"
  out="$(run_guard "$root")"; code=$?
  [ "$code" -eq 0 ] && pass "$variant/first: exit 0" || fail "$variant/first: exit 0 (got $code)"
  assert_contains "$variant/first: has ledger directive"   "$out" "$LEDGER_HEADER"
  assert_contains "$variant/first: has workflow directive" "$out" "$WORKFLOW_HEADER"
  assert_contains "$variant/first: shows FIRST path"       "$out" "NO PROMPT LEDGERS EXIST"
  assert_contains "$variant/first: names claim registry"   "$out" "claims.md"
  assert_contains "$variant/first: names atomic lock dir"  "$out" "locks/file"
  rm -rf "$root"

  # EXISTING path: a prompt ledger already exists in its own folder.
  root="$(make_project "$variant")"
  mkdir -p "$root/.cursor/ledger/implement-feature-a-q29b/outputs"
  printf -- '## Phases and tasks\n\n### [P1] status: started\n- [P1.T1] status: started\n    a task\n' \
    > "$root/.cursor/ledger/implement-feature-a-q29b/current.md"
  out="$(run_guard "$root")"; code=$?
  [ "$code" -eq 0 ] && pass "$variant/existing: exit 0" || fail "$variant/existing: exit 0 (got $code)"
  assert_contains "$variant/existing: has ledger directive"   "$out" "$LEDGER_HEADER"
  assert_contains "$variant/existing: has workflow directive" "$out" "$WORKFLOW_HEADER"
  assert_contains "$variant/existing: shows EXISTING path"    "$out" "PROMPT LEDGERS ALREADY EXIST"
  assert_contains "$variant/existing: lists the prompt id"    "$out" "implement-feature-a-q29b"
  assert_contains "$variant/existing: names claim registry"   "$out" "claims.md"
  assert_contains "$variant/existing: names atomic lock dir"  "$out" "locks/file"
  rm -rf "$root"
done

# Both variants must ship byte-identical guard + settings (parity).
if cmp -s "$TEMPLATE_ROOT/single-repo/.claude/hooks/prompt-guard.sh" \
          "$TEMPLATE_ROOT/superproject/.claude/hooks/prompt-guard.sh"; then
  pass "prompt-guard.sh identical across variants"
else
  fail "prompt-guard.sh identical across variants"
fi
if cmp -s "$TEMPLATE_ROOT/single-repo/.claude/settings.json" \
          "$TEMPLATE_ROOT/superproject/.claude/settings.json"; then
  pass "settings.json identical across variants"
else
  fail "settings.json identical across variants"
fi

# settings.json must wire exactly the consolidated guard and carry the declarative plugin block.
for variant in single-repo superproject; do
  s="$TEMPLATE_ROOT/$variant/.claude/settings.json"
  grep -q 'prompt-guard.sh' "$s" && pass "$variant/settings: wires prompt-guard.sh" \
    || fail "$variant/settings: wires prompt-guard.sh"
  ! grep -q 'ledger-guard.sh\|task-workflow-guard.sh' "$s" \
    && pass "$variant/settings: no stale guard references" \
    || fail "$variant/settings: no stale guard references"
  grep -q 'enabledPlugins' "$s" && pass "$variant/settings: declares enabledPlugins" \
    || fail "$variant/settings: declares enabledPlugins"
  grep -q 'superpowers' "$s" && pass "$variant/settings: enables superpowers" \
    || fail "$variant/settings: enables superpowers"
done

echo ""
if [ "$FAILS" -eq 0 ]; then echo "PASS (test_prompt_guard.sh)"; exit 0
else echo "FAIL: $FAILS check(s) (test_prompt_guard.sh)"; exit 1; fi
