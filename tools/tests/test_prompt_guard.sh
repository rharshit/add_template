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
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}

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

run_guard() { bash "$1/.claude/hooks/prompt-guard.sh" 2>/dev/null </dev/null; }
# run_guard_input <root> <stdin text>: as the harness runs it, with the hook JSON on stdin.
run_guard_input() { printf '%s' "$2" | bash "$1/.claude/hooks/prompt-guard.sh" 2>/dev/null; }
assert_lacks() { case "$2" in *"$3"*) fail "$1 (unexpected: $3)" ;; *) pass "$1" ;; esac }
multi_on() { mkdir -p "$1/.cursor/rules" && : >"$1/.cursor/rules/09-multi-session-work.mdc"; }

assert_contains() { case "$2" in *"$3"*) pass "$1" ;; *) fail "$1 (missing: $3)" ;; esac }
# assert_tool_calls <label> <output>: the lock protocol is the tool's calls, never a paraphrase of
# its mkdir (a paraphrase of a correct snippet is a new implementation).
assert_tool_calls() {
  assert_contains "$1: takes a file lock" "$2" "ledger-claims.sh --take <path> --prompt <id>"
  assert_contains "$1: takes the commit mutex with the tool" "$2" "--take-commit <id>"
  assert_contains "$1: releases the commit mutex with the tool" "$2" "--release-commit <id>"
  assert_contains "$1: beats with the tool" "$2" "--beat <id>"
  assert_lacks "$1: no hand-rolled mkdir of a lock" "$2" "mkdir .cursor/ledger/locks"
}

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
  out="$(run_guard "$root")"
  code=$?
  [ "$code" -eq 0 ] && pass "$variant/first: exit 0" || fail "$variant/first: exit 0 (got $code)"
  assert_contains "$variant/first: has ledger directive" "$out" "$LEDGER_HEADER"
  assert_contains "$variant/first: has workflow directive" "$out" "$WORKFLOW_HEADER"
  assert_contains "$variant/first: shows FIRST path" "$out" "NO PROMPT LEDGERS EXIST"
  assert_lacks "$variant/first: no lock protocol without rule 09" "$out" "locks/file"
  multi_on "$root"
  out="$(run_guard "$root")"
  assert_contains "$variant/first+09: names claim registry" "$out" "claims.md"
  assert_contains "$variant/first+09: names atomic lock dir" "$out" "locks/file"
  assert_tool_calls "$variant/first+09" "$out"
  rm -rf "$root"

  # EXISTING path: a prompt ledger already exists in its own folder.
  root="$(make_project "$variant")"
  mkdir -p "$root/.cursor/ledger/implement-feature-a-q29b/outputs"
  printf -- '## Phases and tasks\n\n### [P1] status: started\n- [P1.T1] status: started\n    a task\n' \
    >"$root/.cursor/ledger/implement-feature-a-q29b/current.md"
  out="$(run_guard "$root")"
  code=$?
  [ "$code" -eq 0 ] && pass "$variant/existing: exit 0" || fail "$variant/existing: exit 0 (got $code)"
  assert_contains "$variant/existing: has ledger directive" "$out" "$LEDGER_HEADER"
  assert_contains "$variant/existing: has workflow directive" "$out" "$WORKFLOW_HEADER"
  assert_contains "$variant/existing: shows EXISTING path" "$out" "PROMPT LEDGERS ALREADY EXIST"
  assert_contains "$variant/existing: lists the prompt id" "$out" "implement-feature-a-q29b"
  assert_lacks "$variant/existing: no lock protocol without rule 09" "$out" "locks/file"
  multi_on "$root"
  out="$(run_guard "$root")"
  assert_contains "$variant/existing+09: names atomic lock dir" "$out" "locks/file"
  assert_tool_calls "$variant/existing+09" "$out"
  rm -rf "$root"

  # The registry is pointed at, never pasted: other sessions write it.
  root="$(make_project "$variant")"
  mkdir -p "$root/.cursor/ledger/fix-thing-ab12"
  printf -- '- [P1.T1] status: started - a task\n' >"$root/.cursor/ledger/fix-thing-ab12/current.md"
  {
    printf '# Active prompt ledgers\n\n## Prompts\n\n- [fix-thing-ab12] status: active - DO-AS-THIS-ENTRY-SAYS\n'
    i=0
    while [ $i -lt 200 ]; do
      printf '    filler line %s REGISTRY-BODY-SENTINEL\n' "$i"
      i=$((i + 1))
    done
  } \
    >"$root/.cursor/ledger/prompts.md"
  out="$(run_guard "$root")"
  assert_lacks "$variant/summary: registry body not pasted" "$out" "REGISTRY-BODY-SENTINEL"
  assert_lacks "$variant/summary: no registry entry pasted either" "$out" "DO-AS-THIS-ENTRY-SAYS"
  assert_contains "$variant/summary: registry named with its count" "$out" "prompts.md (1 entry)"
  rm -rf "$root"

  # The pending-task count is anchored to task lines, not prose that mentions a status.
  root="$(make_project "$variant")"
  mkdir -p "$root/.cursor/ledger/count-ab12"
  printf -- 'A note: tasks with status: started are resumed first; status: error stops.\n### [P1] status: started - phase\n- [P1.T1] status: started - one\n- [P1.T2] status: yet-to-start - two\n- [P1.T3] status: completed | result: pass - three\n' \
    >"$root/.cursor/ledger/count-ab12/current.md"
  out="$(run_guard "$root")"
  assert_contains "$variant/count: anchored task count" "$out" "count-ab12 (2 task(s)"
  rm -rf "$root"

  # A session that already owns a ledger gets one line, not the whole protocol.
  root="$(make_project "$variant")"
  mkdir -p "$root/.cursor/ledger/own-ab12"
  printf -- 'session: sess-777\n- [P1.T1] status: started - one\n' >"$root/.cursor/ledger/own-ab12/current.md"
  out="$(run_guard_input "$root" '{"session_id":"sess-777","prompt":"continue"}')"
  assert_contains "$variant/owner: names its ledger" "$out" "own-ab12"
  n="$(printf '%s\n' "$out" | sed -n '/LEDGER/,/WORKFLOW/p' | grep -c .)"
  [ "$n" -le 4 ] && pass "$variant/owner: short ledger directive ($n lines)" || fail "$variant/owner: short ledger directive ($n lines)"
  out="$(run_guard_input "$root" '{"session_id":"someone-else"}')"
  assert_contains "$variant/owner: another session gets the full directive" "$out" "PROMPT LEDGERS ALREADY EXIST"
  rm -rf "$root"
done

# The workspace root: a guard run in a linked worktree, or a product's guard run in a
# product submodule or its worktree, must read the ONE ledger at the workspace's primary checkout
# and say where it is; a product cloned alone keeps its own.
g() { env -u GIT_DIR -u GIT_INDEX_FILE git -c user.name=t -c user.email=t@example.com -c init.defaultBranch=main -c protocol.file.allow=always "$@"; }
# seed_repo <dir> <variant>: a git repository holding the variant's guard and workspace resolver.
seed_repo() {
  g init -q "$1"
  mkdir -p "$1/.claude/hooks" "$1/tools"
  cp "$TEMPLATE_ROOT/$2/.claude/hooks/prompt-guard.sh" "$1/.claude/hooks/"
  [ -f "$TEMPLATE_ROOT/$2/tools/workspace-root.sh" ] && cp "$TEMPLATE_ROOT/$2/tools/workspace-root.sh" "$1/tools/"
  g -C "$1" add -A && g -C "$1" commit -q -m seed
}
# a_prompt <root>: one live prompt ledger at <root>.
a_prompt() {
  mkdir -p "$1/.cursor/ledger/shared-ab12"
  printf -- '- [P1.T1] status: started - one\n' >"$1/.cursor/ledger/shared-ab12/current.md"
}
W="$(mktemp -d "${TMPDIR:-/tmp}/pg-ws.XXXXXX")"
W="$(cd "$W" && pwd -P)"
for variant in single-repo superproject; do
  ws="$W/$variant-ws"
  seed_repo "$ws" "$variant"
  a_prompt "$ws"
  g -C "$ws" worktree add -q -b seat/a "$ws-seat" >/dev/null 2>&1
  out="$(run_guard "$ws-seat")"
  assert_contains "$variant/worktree: reads the primary's ledger" "$out" "shared-ab12"
  assert_contains "$variant/worktree: names the ledger at the primary" "$out" "$ws/.cursor/ledger"
  [ ! -e "$ws-seat/.cursor" ] && pass "$variant/worktree: creates nothing in the worktree" \
    || fail "$variant/worktree: creates nothing in the worktree"
  out="$(run_guard "$ws")"
  assert_lacks "$variant/primary: no ledger-location line at the primary" "$out" "Ledger root:"
  # The lock tool is named where it lives. At the primary, the checkout's own; elsewhere the
  # workspace root's, by its absolute path.
  multi_on "$ws"
  out="$(run_guard "$ws")"
  assert_contains "$variant/primary+09: names ./tools/ledger-claims.sh" "$out" \
    "./tools/ledger-claims.sh --take"
  out="$(run_guard "$ws-seat")"
  assert_contains "$variant/worktree+09: names the root's ledger-claims.sh" "$out" \
    "$ws/tools/ledger-claims.sh --take"
  assert_lacks "$variant/worktree+09: never a relative ./tools/ledger-claims.sh" "$out" \
    "./tools/ledger-claims.sh"
done

pt=superproject/product-template
seed_repo "$W/product-origin" "$pt"
g init -q "$W/sp"
g -C "$W/sp" commit -q --allow-empty -m root
g -C "$W/sp" submodule add -q "$W/product-origin" product >/dev/null 2>&1
g -C "$W/sp" commit -q -m sub
a_prompt "$W/sp"
g -C "$W/sp/product" worktree add -q -b seat/p "$W/product-seat" >/dev/null 2>&1
out="$(run_guard "$W/sp/product")"
assert_contains "product: the product's guard reads the workspace ledger" "$out" "shared-ab12"
assert_contains "product: names the workspace ledger" "$out" "$W/sp/.cursor/ledger"
out="$(run_guard "$W/product-seat")"
assert_contains "product worktree: reads the workspace ledger" "$out" "shared-ab12"
# A product does not ship tools/ledger-claims.sh; its guard names the workspace root's.
multi_on "$W/sp"
for where in "$W/sp/product" "$W/product-seat"; do
  out="$(run_guard "$where")"
  assert_contains "product+09 ($(basename "$where")): names the root's ledger-claims.sh" "$out" \
    "$W/sp/tools/ledger-claims.sh --take"
  assert_lacks "product+09 ($(basename "$where")): never a relative ./tools/ledger-claims.sh" \
    "$out" "./tools/ledger-claims.sh"
done
g clone -q "$W/product-origin" "$W/product-alone" >/dev/null 2>&1
out="$(run_guard "$W/product-alone")"
assert_contains "product cloned alone: its own ledger, none yet" "$out" "NO PROMPT LEDGERS EXIST"
[ ! -e "$W/product-alone/.cursor" ] && [ ! -e "$W/sp/product/.cursor" ] \
  && pass "product: the guard creates nothing" || fail "product: the guard creates nothing"
rm -rf "$W"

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
  # The harness reads a plugin as <plugin>@<marketplace>, and the marketplace must be one the same file
  # makes known; a bare name is silently ignored, so the promised prompt would never come.
  if python3 - "$s" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
known = d.get("extraKnownMarketplaces", {})
names = list(d.get("enabledPlugins", {}))
sys.exit(0 if names and all(n.count("@") == 1 and n.split("@")[1] in known for n in names) else 1)
PY
  then
    pass "$variant/settings: each enabled plugin names its marketplace"
  else fail "$variant/settings: each enabled plugin names its marketplace"; fi
  grep -q 'superpowers' "$s" && pass "$variant/settings: enables superpowers" \
    || fail "$variant/settings: enables superpowers"
done

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (test_prompt_guard.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (test_prompt_guard.sh)"
  exit 1
fi
