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

last_line() { printf '%s\n' "$1" | tail -n 1; }

fresh
check
[ "$RC" -eq 0 ] && pass "clean copy: in sync" || fail "clean copy: in sync ($OUT)"
[ "$(last_line "$OUT")" = "VERDICT: verified" ] \
  && pass "clean copy: verdict verified, printed last" \
  || fail "clean copy: verdict verified, printed last ($(last_line "$OUT"))"

# Rule 09 is topology-sensitive: a superproject copy identical to single-repo's was never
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

# .github/, docs/ (agents included) and the variants' root files are compared too: they ship to
# every project just as the tools do.
fresh
printf '# drift\n' >>"$SCRATCH/t/superproject/docs/agents/planner.md"
check
[ "$RC" -eq 1 ] && contains "$OUT" "superproject/docs/agents/planner.md" \
  && pass "docs/agents drift: caught and named" \
  || fail "docs/agents drift: caught and named (rc=$RC $OUT)"
[ "$(last_line "$OUT")" = "VERDICT: finding" ] && pass "drift: verdict finding, printed last" \
  || fail "drift: verdict finding, printed last ($(last_line "$OUT"))"

fresh
printf '# drift\n' >>"$SCRATCH/t/superproject/product-template/.github/PULL_REQUEST_TEMPLATE.md"
check
[ "$RC" -eq 1 ] && contains "$OUT" "product-template/.github/PULL_REQUEST_TEMPLATE.md" \
  && pass ".github drift: caught and named" || fail ".github drift: caught and named (rc=$RC $OUT)"

fresh
printf '# drift\n' >>"$SCRATCH/t/superproject/docs/adr/TEMPLATE.md"
check
[ "$RC" -eq 1 ] && contains "$OUT" "superproject/docs/adr/TEMPLATE.md" \
  && pass "docs/adr drift: caught and named" \
  || fail "docs/adr drift: caught and named (rc=$RC $OUT)"

fresh
printf '# drift\n' >>"$SCRATCH/t/superproject/SECURITY.md"
check
[ "$RC" -eq 1 ] && contains "$OUT" "superproject/SECURITY.md" \
  && pass "root doc drift: caught and named" \
  || fail "root doc drift: caught and named (rc=$RC $OUT)"

fresh
printf '# drift\n' >>"$SCRATCH/t/superproject/product-template/TODO.md"
check
[ "$RC" -eq 1 ] && contains "$OUT" "superproject/product-template/TODO.md" \
  && pass "product root doc drift: caught and named" \
  || fail "product root doc drift: caught and named (rc=$RC $OUT)"

# A root doc that must differ (it describes the topology) but is a verbatim single-repo copy.
fresh
cp "$SCRATCH/t/single-repo/CLAUDE.md" "$SCRATCH/t/superproject/product-template/CLAUDE.md"
check
[ "$RC" -eq 1 ] && contains "$OUT" "UNPATCHED" && contains "$OUT" "product-template/CLAUDE.md" \
  && pass "product CLAUDE.md never adapted: caught" \
  || fail "product CLAUDE.md never adapted: caught (rc=$RC $OUT)"

fresh
cp "$SCRATCH/t/single-repo/.github/workflows/ci.yml.example" \
  "$SCRATCH/t/superproject/.github/workflows/ci.yml.example"
check
[ "$RC" -eq 1 ] && contains "$OUT" "superproject/.github/workflows/ci.yml.example" \
  && pass "superproject root CI never adapted: caught" \
  || fail "superproject root CI never adapted: caught (rc=$RC $OUT)"

# A file the superproject root and product-template share, but single-repo lacks.
fresh
printf 'a\n' >"$SCRATCH/t/superproject/tools/both-super.sh"
printf 'b\n' >"$SCRATCH/t/superproject/product-template/tools/both-super.sh"
check
[ "$RC" -eq 1 ] && contains "$OUT" "product-template/tools/both-super.sh" \
  && pass "superproject-only shared file drift: caught and named" \
  || fail "superproject-only shared file drift: caught and named (rc=$RC $OUT)"

fresh
printf 'a\n' >"$SCRATCH/t/superproject/docs/both-super.md"
printf 'a\n' >"$SCRATCH/t/superproject/product-template/docs/both-super.md"
check
[ "$RC" -eq 0 ] && pass "superproject-only shared file, identical: in sync" \
  || fail "superproject-only shared file, identical: in sync (rc=$RC $OUT)"

# An expected-differ entry whose copy no longer exists is reported, so the list stays honest.
fresh
rm "$SCRATCH/t/superproject/product-template/LAYOUT.md"
check
[ "$RC" -eq 1 ] && contains "$OUT" "STALE" && contains "$OUT" "product-template/LAYOUT.md" \
  && pass "stale expected-differ entry: caught and named" \
  || fail "stale expected-differ entry: caught and named (rc=$RC $OUT)"

# Nothing to compare is "could not check", never "verified".
rm -rf "$SCRATCH/t"
mkdir -p "$SCRATCH/t/tools" "$SCRATCH/t/single-repo/.cursor/rules" \
  "$SCRATCH/t/superproject/.cursor/rules"
cp "$TEMPLATE_ROOT/tools/check-variant-sync.sh" "$SCRATCH/t/tools/"
check
[ "$RC" -eq 2 ] && [ "$(last_line "$OUT")" = "VERDICT: could not check" ] \
  && pass "empty variants: could not check, rc 2" \
  || fail "empty variants: could not check, rc 2 (rc=$RC $OUT)"

rm -rf "$SCRATCH/t/superproject"
check
[ "$RC" -eq 2 ] && [ "$(last_line "$OUT")" = "VERDICT: could not check" ] \
  && pass "a variant missing: could not check, rc 2" \
  || fail "a variant missing: could not check, rc 2 (rc=$RC $OUT)"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (test_variant_sync.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (test_variant_sync.sh)"
  exit 1
fi
