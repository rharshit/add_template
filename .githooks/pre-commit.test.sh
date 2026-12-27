#!/usr/bin/env bash
#
# pre-commit.test.sh - behavioural tests for the template repository's own pre-commit hook.
#
# The hook gates commits to the template itself. It always runs tools/check-variant-sync.sh, and
# runs only the self-tests the staged paths touch, on the STAGED content (an export of the index),
# never the working tree. Each case builds a scratch repository shaped like the template, whose
# checker and tests are stubs that log their name when they run, stages some paths, and reads which
# stubs ran and the hook's exit status.
#
# Run:  bash .githooks/pre-commit.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

# Run from inside a git hook, git exports GIT_DIR and GIT_INDEX_FILE; they would point every git
# command below at the outer repository instead of the scratch one.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_PREFIX GIT_OBJECT_DIRECTORY

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$HERE/pre-commit"
FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
W="$(mktemp -d "${TMPDIR:-/tmp}/tpl-pre-commit-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT

echo "pre-commit.test.sh (template repository)"

if [ ! -f "$HOOK" ]; then
  fail "the hook exists at .githooks/pre-commit"
  printf '\n%s failure(s)\n' "$FAILS"
  exit 1
fi

export STUB_LOG="$W/ran.log"
G() { git -c user.name=t -c user.email=t@example.com -c core.hooksPath=/dev/null "$@"; }

# stub <path> [rc]: a script that logs its own repository-relative path when run, then exits rc.
stub() {
  mkdir -p "$(dirname "$R/$1")"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s" >>"$STUB_LOG"\nprintf "%%s|%%s\\n" "${GIT_DIR-}" "${GIT_INDEX_FILE-}${GIT_AUTHOR_NAME-}" >>"$STUB_LOG.env"\necho "stub output of %s"\nexit %s\n' \
    "$1" "$1" "${2:-0}" >"$R/$1"
  chmod +x "$R/$1"
}

# fresh: a new scratch repository shaped like the template, everything committed.
fresh() {
  R="$W/repo.$RANDOM$RANDOM"
  mkdir -p "$R/.githooks"
  cp "$HOOK" "$R/.githooks/pre-commit"
  stub tools/check-variant-sync.sh
  # The checker stub's verdict is set per case through STUB_SYNC_RC.
  sed -i.bak 's/^exit 0$/exit "${STUB_SYNC_RC:-0}"/' "$R/tools/check-variant-sync.sh"
  rm -f "$R/tools/check-variant-sync.sh.bak"
  for t in apply hooks command_guard prompt_guard ledger_locks variant_sync workflow_examples \
    tools_index; do
    stub "tools/tests/test_$t.sh"
  done
  stub .githooks/commit-msg
  stub .githooks/commit-msg.test.sh
  for v in single-repo superproject; do
    stub "$v/tools/gate.sh"
    stub "$v/tools/gate.test.sh"
    printf 'tests: x\n' >"$R/$v/tools/gate.conf"
    stub "$v/tools/ledger-claims.sh"
    stub "$v/tools/ledger-claims.test.sh"
    stub "$v/tools/guard-faults.test.sh"
    stub "$v/tools/issue-register.sh"
    stub "$v/tools/issue-register.test.sh"
    printf 'x\n' >"$R/$v/issues.md"
    stub "$v/.githooks/commit-msg"
    stub "$v/.githooks/commit-msg.test.sh"
    mkdir -p "$R/$v/.claude/hooks" "$R/$v/.cursor/rules"
    printf 'x\n' >"$R/$v/.claude/hooks/command-guard.py"
    printf 'x\n' >"$R/$v/.claude/hooks/prompt-guard.sh"
    stub "$v/.claude/hooks/command-guard.test.sh"
    stub "$v/.claude/hooks/prompt-guard.test.sh"
    printf '{}\n' >"$R/$v/.claude/settings.json"
    printf 'x\n' >"$R/$v/.cursor/rules/02-ledger-tracking.mdc"
    printf 'x\n' >"$R/$v/.cursor/rules/09-multi-session-work.mdc"
    printf 'x\n' >"$R/$v/.cursor/rules/03-doc-style.mdc"
    mkdir -p "$R/$v/.github/workflows"
    printf 'x\n' >"$R/$v/.github/workflows/ci.yml.example"
  done
  stub apply.sh
  printf 'core: x\n' >"$R/profiles.manifest"
  printf '# readme\n' >"$R/README.md"
  printf 'license\n' >"$R/LICENSE"
  printf '# tools\n' >"$R/single-repo/tools/README.md"
  (cd "$R" && G init -q && G add -A && G commit -q -m "chore: seed")
  : >"$STUB_LOG"
  : >"$STUB_LOG.env"
}

# touch_and_stage <path>...: change each path and stage it.
touch_and_stage() {
  for p in "$@"; do
    printf '\n' >>"$R/$p"
    (cd "$R" && G add -- "$p")
  done
}

# run_hook: run the hook in the scratch repository; sets RC and OUT.
run_hook() {
  OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1)"
  RC=$?
}

# ran: the stubs that ran, sorted, one per line, the sync checker included.
ran() { LC_ALL=C sort "$STUB_LOG" | tr '\n' ' ' | sed 's/ $//'; }

# expect_ran <label> <expected sorted list>
expect_ran() {
  got="$(ran)"
  if [ "$RC" -eq 0 ] && [ "$got" = "$2" ]; then pass "$1"; else fail "$1 (rc=$RC ran='$got' want='$2' out=$OUT)"; fi
}

SYNC=tools/check-variant-sync.sh

fresh
touch_and_stage LICENSE
run_hook
expect_ran "a path no test covers runs the sync check only" "$SYNC"

# The template README's run-them-all loop and each copy's tools index are what
# test_tools_index reads, so staging either runs it.
fresh
touch_and_stage README.md
run_hook
expect_ran "the template README runs test_tools_index" "$SYNC tools/tests/test_tools_index.sh"
fresh
touch_and_stage single-repo/tools/README.md
run_hook
expect_ran "a copy's tools index runs test_tools_index" "$SYNC tools/tests/test_tools_index.sh"

fresh
touch_and_stage LICENSE
printf '#!/usr/bin/env bash\nprintf "%%s\\n" tools/check-variant-sync.sh >>"$STUB_LOG"\necho DRIFT-FOUND\nexit 1\n' >"$R/$SYNC"
(cd "$R" && G add -- "$SYNC")
run_hook
case "$RC:$OUT" in
  1:*DRIFT-FOUND*) pass "variant drift refuses the commit and shows the checker's output" ;;
  *) fail "variant drift refuses the commit and shows the checker's output (rc=$RC out=$OUT)" ;;
esac

fresh
touch_and_stage apply.sh
run_hook
expect_ran "apply.sh runs test_apply only" "$SYNC tools/tests/test_apply.sh"

fresh
touch_and_stage apply.sh profiles.manifest
run_hook
expect_ran "a test two paths touch runs once" "$SYNC tools/tests/test_apply.sh"

fresh
touch_and_stage single-repo/tools/gate.sh
run_hook
expect_ran "a tool runs the self-test beside it, and not the other variant's; the gate also test_apply" \
  "single-repo/tools/gate.test.sh single-repo/tools/guard-faults.test.sh $SYNC tools/tests/test_apply.sh tools/tests/test_tools_index.sh"

# A tool's test has no row of its own in the index, so staging one alone does not run it.
fresh
stub single-repo/tools/x.test.sh
(cd "$R" && G add -- single-repo/tools/x.test.sh)
run_hook
expect_ran "a staged tool test alone runs itself and its variant's guard faults, not the index" \
  "single-repo/tools/guard-faults.test.sh single-repo/tools/x.test.sh $SYNC"

fresh
touch_and_stage single-repo/tools/gate.conf
run_hook
# gate.sh and gate.conf name optional tools, which the dead-reference census in test_apply reads.
expect_ran "a tool's .conf runs the self-test beside it; the gate's also test_apply" \
  "single-repo/tools/gate.test.sh $SYNC tools/tests/test_apply.sh tools/tests/test_tools_index.sh"

fresh
touch_and_stage single-repo/.githooks/commit-msg
run_hook
expect_ran "a variant hook runs its own test, its variant's guard faults, test_hooks and test_apply" \
  "single-repo/.githooks/commit-msg.test.sh single-repo/tools/guard-faults.test.sh $SYNC tools/tests/test_apply.sh tools/tests/test_hooks.sh"

# A staged tool script or conf runs test_tools_index too (each tool and conf has a row in its tools
# index), in every case below that stages one.
# A variant's guard-fault test plants each guarded fault through that variant's hooks and tools,
# so a staged hook, gate or tool script runs it; a product's hook runs the workspace root's.
fresh
touch_and_stage superproject/tools/gate.sh
run_hook
expect_ran "the gate runs its variant's guard faults" \
  "superproject/tools/gate.test.sh superproject/tools/guard-faults.test.sh $SYNC tools/tests/test_apply.sh tools/tests/test_tools_index.sh"
fresh
stub superproject/product-template/tools/x.sh
(cd "$R" && G add -- superproject/product-template/tools/x.sh)
run_hook
expect_ran "a product's tool script runs the workspace root's guard faults" \
  "superproject/tools/guard-faults.test.sh $SYNC tools/tests/test_tools_index.sh"
fresh
stub superproject/.githooks/x
(cd "$R" && G add -- superproject/.githooks/x)
run_hook
expect_ran "a superproject hook runs its guard faults, test_hooks and test_apply" \
  "superproject/tools/guard-faults.test.sh $SYNC tools/tests/test_apply.sh tools/tests/test_hooks.sh"
fresh
stub superproject/product-template/.githooks/pre-commit
(cd "$R" && G add -- superproject/product-template/.githooks/pre-commit)
run_hook
expect_ran "a product's hook runs the workspace root's guard faults" \
  "superproject/tools/guard-faults.test.sh $SYNC tools/tests/test_apply.sh tools/tests/test_hooks.sh"

fresh
touch_and_stage superproject/.claude/hooks/command-guard.py
run_hook
# An agent hook written in another language than shell still runs the test that ships beside it.
expect_ran "the command guard runs its own test and test_command_guard" \
  "superproject/.claude/hooks/command-guard.test.sh $SYNC tools/tests/test_command_guard.sh"

fresh
touch_and_stage single-repo/.claude/hooks/prompt-guard.sh superproject/.claude/settings.json
run_hook
expect_ran "the prompt guard and agent settings run its own test and test_prompt_guard" \
  "single-repo/.claude/hooks/prompt-guard.test.sh $SYNC tools/tests/test_prompt_guard.sh"

fresh
touch_and_stage superproject/.cursor/rules/09-multi-session-work.mdc
run_hook
expect_ran "rule 09 runs test_ledger_locks" "$SYNC tools/tests/test_ledger_locks.sh"

fresh
touch_and_stage single-repo/tools/ledger-claims.sh
run_hook
expect_ran "the lock tool runs its own test, its variant's guard faults and test_ledger_locks" \
  "single-repo/tools/guard-faults.test.sh single-repo/tools/ledger-claims.test.sh $SYNC tools/tests/test_ledger_locks.sh tools/tests/test_tools_index.sh"

fresh
touch_and_stage superproject/tools/issue-register.sh
run_hook
expect_ran "the register tool runs its own test, its variant's guard faults and test_hooks" \
  "superproject/tools/guard-faults.test.sh superproject/tools/issue-register.test.sh $SYNC tools/tests/test_hooks.sh tools/tests/test_tools_index.sh"

fresh
touch_and_stage single-repo/issues.md
run_hook
expect_ran "a shipped register frame runs test_hooks" "$SYNC tools/tests/test_hooks.sh"

fresh
touch_and_stage single-repo/.cursor/rules/03-doc-style.mdc
run_hook
expect_ran "a rule no test reads runs the sync check only" "$SYNC"

# Every shipped path runs the audit-id scan, since any shipped file could carry one.
fresh
stub tools/tests/test_no_audit_ids.sh
(cd "$R" && G add -- tools/tests/test_no_audit_ids.sh && G commit -q -m "chore: the scan stub")
: >"$STUB_LOG"
touch_and_stage single-repo/.cursor/rules/03-doc-style.mdc
run_hook
expect_ran "a shipped path runs the audit-id scan" "$SYNC tools/tests/test_no_audit_ids.sh"

fresh
touch_and_stage superproject/.github/workflows/ci.yml.example
run_hook
expect_ran "a workflow example runs test_workflow_examples" "$SYNC tools/tests/test_workflow_examples.sh"

fresh
touch_and_stage "$SYNC"
run_hook
expect_ran "the sync checker runs test_variant_sync" "$SYNC tools/tests/test_variant_sync.sh"

fresh
touch_and_stage tools/tests/test_hooks.sh
run_hook
expect_ran "a staged test runs itself" "$SYNC tools/tests/test_hooks.sh"

fresh
touch_and_stage .githooks/commit-msg
run_hook
expect_ran "the template's own hook runs its own test" ".githooks/commit-msg.test.sh $SYNC"

fresh
touch_and_stage single-repo/tools/gate.sh
stub single-repo/tools/gate.test.sh 1
(cd "$R" && G add -- single-repo/tools/gate.test.sh)
run_hook
case "$RC:$OUT" in
  1:*single-repo/tools/gate.test.sh*"stub output of single-repo/tools/gate.test.sh"*) pass "a failing test refuses the commit, named, with its output" ;;
  *) fail "a failing test refuses the commit, named, with its output (rc=$RC out=$OUT)" ;;
esac

# The staged content is what is checked, never the working tree.
fresh
touch_and_stage single-repo/tools/gate.sh
stub single-repo/tools/gate.test.sh 1
run_hook
[ "$RC" -eq 0 ] && pass "an unstaged failing test does not refuse a commit" \
  || fail "an unstaged failing test does not refuse a commit (rc=$RC out=$OUT)"

fresh
touch_and_stage single-repo/tools/gate.sh
stub single-repo/tools/gate.test.sh 1
(cd "$R" && G add -- single-repo/tools/gate.test.sh)
stub single-repo/tools/gate.test.sh 0
run_hook
[ "$RC" -eq 1 ] && pass "a staged failing test refuses even when the working tree is fixed" \
  || fail "a staged failing test refuses even when the working tree is fixed (rc=$RC out=$OUT)"

fresh
stub "single-repo/tools/my tool.sh"
stub "single-repo/tools/my tool.test.sh"
(cd "$R" && G add -- "single-repo/tools/my tool.sh" "single-repo/tools/my tool.test.sh")
run_hook
expect_ran "a path with a space is mapped" \
  "single-repo/tools/guard-faults.test.sh single-repo/tools/my tool.test.sh $SYNC tools/tests/test_tools_index.sh"

fresh
(cd "$R" && G rm -q -- single-repo/tools/gate.sh single-repo/tools/gate.test.sh)
run_hook
# (gate.sh is mapped to test_apply's census, which a deletion can break, so that still runs.)
expect_ran "a deleted tool and its deleted test run no test beside it" \
  "single-repo/tools/guard-faults.test.sh $SYNC tools/tests/test_apply.sh tools/tests/test_tools_index.sh"

fresh
(cd "$R" && G rm -q -- single-repo/tools/gate.sh)
run_hook
expect_ran "a deleted tool still runs the test beside it" \
  "single-repo/tools/gate.test.sh single-repo/tools/guard-faults.test.sh $SYNC tools/tests/test_apply.sh tools/tests/test_tools_index.sh"

# Strict TDD commits the failing test first, alone. A commit that stages only tests is that red
# step: its failures are reported as expected and do not refuse it; drift still does.
fresh
stub single-repo/tools/gate.test.sh 1
(cd "$R" && G add -- single-repo/tools/gate.test.sh)
run_hook
case "$RC:$OUT" in
  0:*single-repo/tools/gate.test.sh*red*) pass "a commit staging only a failing test passes, reported as red" ;;
  *) fail "a commit staging only a failing test passes, reported as red (rc=$RC out=$OUT)" ;;
esac

fresh
stub tools/tests/test_hooks.sh 1
(cd "$R" && G add -- tools/tests/test_hooks.sh)
OUT="$(cd "$R" && STUB_SYNC_RC=1 bash .githooks/pre-commit 2>&1)"
RC=$?
[ "$RC" -eq 1 ] && pass "variant drift still refuses a commit staging only tests" \
  || fail "variant drift still refuses a commit staging only tests (rc=$RC out=$OUT)"

# A test that reads stdin must not swallow the list of tests still to run (review item 5).
fresh
printf '#!/usr/bin/env bash\nprintf "%%s\\n" tools/tests/test_apply.sh >>"$STUB_LOG"\ncat >/dev/null\nexit 0\n' \
  >"$R/tools/tests/test_apply.sh"
(cd "$R" && G add -- tools/tests/test_apply.sh && G commit -q -m "chore: a reading stub")
: >"$STUB_LOG"
touch_and_stage apply.sh single-repo/tools/gate.sh
run_hook
expect_ran "a test reading stdin does not swallow the tests after it" \
  "single-repo/tools/gate.test.sh single-repo/tools/guard-faults.test.sh $SYNC tools/tests/test_apply.sh tools/tests/test_tools_index.sh"

# The tests-only rule covers a tests/ folder at the root and inside any folder (review item 11).
fresh
stub tools/tests/test_hooks.sh 1
mkdir -p "$R/tools/tests/fixtures" "$R/tests"
printf 'fixture\n' >"$R/tools/tests/fixtures/f.txt"
printf 'data\n' >"$R/tests/data.txt"
(cd "$R" && G add -- tools/tests/test_hooks.sh tools/tests/fixtures/f.txt tests/data.txt)
run_hook
[ "$RC" -eq 0 ] && pass "a fixture under tests/ and */tests/ keeps a commit tests-only" \
  || fail "a fixture under tests/ and */tests/ keeps a commit tests-only (rc=$RC out=$OUT)"
fresh
stub tools/tests/test_hooks.sh 1
mkdir -p "$R/testsuite"
printf 'x\n' >"$R/testsuite/x.txt"
(cd "$R" && G add -- tools/tests/test_hooks.sh testsuite/x.txt)
run_hook
[ "$RC" -eq 1 ] && pass "a folder merely named like tests/ is not a test path" \
  || fail "a folder merely named like tests/ is not a test path (rc=$RC out=$OUT)"

# Through a real `git commit -- <path>`: git hands the hook a temporary index, and the hook must
# not leak git's environment into the tests it runs.
fresh
printf '\n' >>"$R/apply.sh"
printf '\n' >>"$R/README.md"
(cd "$R" && git config core.hooksPath .githooks)
# The scratch repository's commit-msg is a logging stub; git would run it too.
rm -f "$R/.githooks/commit-msg"
OUT="$(cd "$R" && git -c user.name=t -c user.email=t@example.com commit -q -m "fix: x" -- apply.sh 2>&1)"
RC=$?
expect_ran "git commit -- <path> checks that path" "$SYNC tools/tests/test_apply.sh"
if grep -qv '^|$' "$STUB_LOG.env"; then
  fail "tests run without git's hook environment (env: $(tr '\n' ' ' <"$STUB_LOG.env"))"
else
  pass "tests run without git's hook environment"
fi

# The red verdict (review item 6): a red-step run records the staged tree under the git directory;
# any other run removes a stale one. commit-msg reads it: through real commits, only a test:
# subject may carry a red step, an amend included.
fresh
stub single-repo/tools/gate.test.sh 1
(cd "$R" && G add -- single-repo/tools/gate.test.sh)
run_hook
TREE="$(cd "$R" && git write-tree)"
if [ "$RC" -eq 0 ] && grep -qx "tree: $TREE" "$R/.git/template-red-step" 2>/dev/null; then
  pass "a red-step run records the staged tree"
else
  fail "a red-step run records the staged tree (rc=$RC verdict=$(cat "$R/.git/template-red-step" 2>/dev/null))"
fi
stub single-repo/tools/gate.test.sh 0
(cd "$R" && G add -- single-repo/tools/gate.test.sh)
touch_and_stage single-repo/tools/gate.sh
run_hook
[ "$RC" -eq 0 ] && [ ! -e "$R/.git/template-red-step" ] && pass "a green run removes a stale verdict" \
  || fail "a green run removes a stale verdict (rc=$RC)"

fresh
cp "$HERE/commit-msg" "$R/.githooks/commit-msg"
(cd "$R" && git config core.hooksPath .githooks)
stub single-repo/tools/gate.test.sh 1
(cd "$R" && G add -- single-repo/tools/gate.test.sh)
OUT="$(cd "$R" && git -c user.name=t -c user.email=t@example.com commit -q -m "feat: add the gate tests" 2>&1)"
RC=$?
[ "$RC" -ne 0 ] && pass "real commit: a red step under feat: is refused" || fail "real commit: a red step under feat: is refused ($OUT)"
OUT="$(cd "$R" && git -c user.name=t -c user.email=t@example.com commit -q -m "test: a failing gate case" 2>&1)"
RC=$?
[ "$RC" -eq 0 ] && pass "real commit: a red step under test: is accepted" || fail "real commit: a red step under test: is accepted ($OUT)"
stub single-repo/tools/gate.test.sh 0
printf '\n' >>"$R/single-repo/tools/gate.sh"
(cd "$R" && G add -- single-repo/tools/gate.test.sh single-repo/tools/gate.sh)
OUT="$(cd "$R" && git -c user.name=t -c user.email=t@example.com commit -q -m "feat: make the gate case pass" 2>&1)"
RC=$?
[ "$RC" -eq 0 ] && pass "real commit: the green feat: commit is accepted" || fail "real commit: the green feat: commit is accepted ($OUT)"
stub single-repo/tools/gate.test.sh 1
(cd "$R" && G add -- single-repo/tools/gate.test.sh)
OUT="$(cd "$R" && git -c user.name=t -c user.email=t@example.com commit -q --amend --no-edit 2>&1)"
RC=$?
[ "$RC" -ne 0 ] && pass "real commit: amending a feat: commit with only a red test is refused" \
  || fail "real commit: amending a feat: commit with only a red test is refused ($OUT)"

# The template is held to its own rule by the tool it ships: nobody commits until somebody is
# recorded, and then only that person.
TOOLS="$HERE/../single-repo/tools"
if [ -f "$TOOLS/git-identity.sh" ]; then
  fresh
  cp "$TOOLS/git-identity.sh" "$TOOLS/workspace-root.sh" "$R/single-repo/tools/"
  G -C "$R" add -- single-repo/tools/git-identity.sh single-repo/tools/workspace-root.sh
  G -C "$R" commit -q -m "chore: the tool"
  as() { # as <email>: run the hook for a commit by that person
    printf '\n' >>"$R/README.md"
    G -C "$R" add -- README.md
    OUT="$(cd "$R" && GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL="$1" GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL="$1" \
      bash .githooks/pre-commit 2>&1)"
    RC=$?
  }
  as t@example.com
  l="identity: none recorded, refused before any test runs"
  case "$RC:$OUT" in 1:*"single-repo/tools/git-identity.sh --ask"*) pass "$l" ;; *) fail "$l (rc=$RC $OUT)" ;; esac
  (cd "$R" && bash single-repo/tools/git-identity.sh --set --name t --email t@example.com \
    --github-user t --ssh-key none) >/dev/null 2>&1
  as t@example.com
  [ "$RC" -eq 0 ] && pass "identity: the recorded person commits" || fail "identity: the recorded person commits ($OUT)"
  as else@example.com
  [ "$RC" -eq 1 ] && pass "identity: anybody else is refused" || fail "identity: anybody else is refused (rc=$RC $OUT)"
fi

# Outside a git repository the hook cannot check anything: usage error, never a pass.
mkdir -p "$W/nogit/.githooks"
cp "$HOOK" "$W/nogit/.githooks/pre-commit"
OUT="$(cd "$W/nogit" && GIT_CEILING_DIRECTORIES="$W" bash .githooks/pre-commit 2>&1)"
RC=$?
[ "$RC" -eq 2 ] && pass "outside a repository: exit 2, could not check" \
  || fail "outside a repository: exit 2, could not check (rc=$RC out=$OUT)"

printf '\n%s failure(s)\n' "$FAILS"
[ "$FAILS" -eq 0 ]
