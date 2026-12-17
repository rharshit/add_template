#!/usr/bin/env bash
#
# test_variant_sync.sh - behavioural tests for tools/check-variant-sync.sh.
#
# Each case copies the template's variants and the checker into a scratch folder, plants one kind
# of drift, and checks the verdict.
#
# Run:  bash tools/tests/test_variant_sync.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_ROOT="$(cd "$TESTS_DIR/../.." && pwd)"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/sync-test.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT

fresh() {
  rm -rf "$SCRATCH/t"
  mkdir -p "$SCRATCH/t/tools"
  cp -R "$TEMPLATE_ROOT/single-repo" "$TEMPLATE_ROOT/superproject" "$SCRATCH/t/"
  cp "$TEMPLATE_ROOT/tools/check-variant-sync.sh" "$SCRATCH/t/tools/"
}
check() {
  OUT="$(bash "$SCRATCH/t/tools/check-variant-sync.sh" 2>&1)"
  RC=$?
}

echo "test_variant_sync.sh"

fresh
check
[ "$RC" -eq 0 ] && pass "clean copy: in sync" || fail "clean copy: in sync ($OUT)"

# Rule 09 is topology-sensitive (NT-3): a superproject copy identical to single-repo's was never
# patched for product worktrees and folded lock keys.
fresh
cp "$SCRATCH/t/single-repo/.cursor/rules/09-multi-session-work.mdc" "$SCRATCH/t/superproject/.cursor/rules/"
check
[ "$RC" -eq 1 ] && contains "$OUT" "09-multi-session-work.mdc" \
  && pass "rule 09 never patched for the superproject: caught" \
  || fail "rule 09 never patched for the superproject: caught (rc=$RC out=$OUT)"

fresh
printf '# drift\n' >>"$SCRATCH/t/superproject/product-template/.githooks/pre-commit"
check
[ "$RC" -eq 1 ] && pass "product-template hook drift: caught" || fail "product-template hook drift: caught"
contains "$OUT" "product-template/.githooks/pre-commit" && pass "product-template hook drift: named" || fail "product-template hook drift: named ($OUT)"

fresh
printf '# drift\n' >>"$SCRATCH/t/superproject/.githooks/commit-msg"
check
[ "$RC" -eq 1 ] && pass "superproject hook drift: caught" || fail "superproject hook drift: caught"

fresh
printf 'x = 1\n' >>"$SCRATCH/t/superproject/.editorconfig"
check
[ "$RC" -eq 1 ] && pass ".editorconfig drift: caught" || fail ".editorconfig drift: caught"

fresh
printf '*.x binary\n' >>"$SCRATCH/t/superproject/product-template/.gitattributes"
check
[ "$RC" -eq 1 ] && pass ".gitattributes drift: caught" || fail ".gitattributes drift: caught"

fresh
printf '# drift\n' >>"$SCRATCH/t/superproject/.claude/hooks/prompt-guard.sh"
check
[ "$RC" -eq 1 ] && pass "agent hook drift: caught" || fail "agent hook drift: caught"

fresh
cp "$SCRATCH/t/single-repo/tools/install-git-hooks.sh" "$SCRATCH/t/superproject/tools/install-git-hooks.sh"
check
[ "$RC" -eq 1 ] && pass "superproject installer never adapted: caught" || fail "superproject installer never adapted: caught"

fresh
printf '# drift\n' >>"$SCRATCH/t/superproject/product-template/tools/install-git-hooks.sh"
check
[ "$RC" -eq 1 ] && pass "product installer drift: caught" || fail "product installer drift: caught"

fresh
printf -- '---\nalwaysApply: false\n---\n' >"$SCRATCH/t/single-repo/.cursor/rules/99-only-here.mdc"
check
[ "$RC" -eq 1 ] && pass "rule in one variant: caught" || fail "rule in one variant: caught"

fresh
printf '# drift\n' >>"$SCRATCH/t/superproject/product-template/.shellcheckrc"
check
[ "$RC" -eq 1 ] && pass ".shellcheckrc drift: caught" || fail ".shellcheckrc drift: caught"

fresh
printf 'x\n' >"$SCRATCH/t/superproject/tools/only-superproject.sh"
check
[ "$RC" -eq 0 ] && pass "a tool only the superproject has: allowed" || fail "a tool only the superproject has: allowed ($OUT)"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (test_variant_sync.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (test_variant_sync.sh)"
  exit 1
fi
