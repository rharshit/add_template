#!/usr/bin/env bash
#
# check-bridge-drift.test.sh - behavioural tests for tools/check-bridge-drift.sh.
#
# Builds a scratch superproject root with three rules and two products, then breaks the product
# bridges one way at a time.
#
# Run:  bash tools/check-bridge-drift.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/check-bridge-drift.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/bridge-drift-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test

R="$W/root"
run() {
  OUT="$(cd "$R" && bash "$TOOL" "$@" 2>&1)"
  RC=$?
}
last() { printf '%s\n' "$OUT" | tail -1; }

# bridge <product> <file> <rule names...>: write a file with a Workspace rules section.
bridge() {
  local p="$1" f="$2"
  shift 2
  mkdir -p "$R/$p"
  {
    printf '# %s\n\nIntro.\n\n## Workspace rules\n\n' "$f"
    for r in "$@"; do printf -- '- [`%s`](../.cursor/rules/%s) - one line\n' "$r" "$r"; done
    printf '\n## Commands\n\nSee 99-after-section.mdc is not in the section.\n'
  } >"$R/$p/$f"
}
both() {
  local p="$1"
  shift
  bridge "$p" CLAUDE.md "$@"
  bridge "$p" AGENTS.md "$@"
}

echo "check-bridge-drift.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

mkdir -p "$R/.cursor/rules"
git -c core.hooksPath=/dev/null init -q -b main "$R"
printf -- '---\ndescription: a\nalwaysApply: true\n---\n# a\n' >"$R/.cursor/rules/00-a.mdc"
printf -- '---\ndescription: b\nalwaysApply: false\n---\n# b\n' >"$R/.cursor/rules/01-b.mdc"
printf -- '---\ndescription: c\nalwaysApply: true\n---\n# c\n' >"$R/.cursor/rules/02-c.mdc"

# No products.
run
{ [ "$RC" -eq 0 ] && contains "$OUT" "no products"; } && pass "no products: says so, exit 0" || fail "no products (rc=$RC out=$OUT)"
[ "$(last)" = "VERDICT: verified" ] && pass "no products: verdict verified" || fail "no products verdict ($(last))"

# A directory with only one of the two files is not a product.
mkdir -p "$R/half"
printf '# x\n' >"$R/half/CLAUDE.md"
run
contains "$OUT" "no products" && pass "dir with only CLAUDE.md is not a product" || fail "half product ($OUT)"

# Consistent products (01-b is optional: alwaysApply false).
both prod-one 00-a.mdc 02-c.mdc
both prod-two 00-a.mdc 01-b.mdc 02-c.mdc
run
[ "$RC" -eq 0 ] && pass "consistent products: exit 0" || fail "consistent (rc=$RC out=$OUT)"
[ "$(last)" = "VERDICT: verified" ] && pass "consistent: verdict verified" || fail "consistent verdict ($(last))"

# The text after the section is not read (99-after-section.mdc does not exist but is outside).
contains "$OUT" "99-after-section" && fail "text after the section is ignored" || pass "text after the section is ignored"

# product-template/ counts as a product.
both product-template 00-a.mdc 02-c.mdc
run
{ [ "$RC" -eq 0 ] && contains "$OUT" "product-template"; } && pass "product-template checked" || fail "product-template (rc=$RC out=$OUT)"

# CLAUDE.md and AGENTS.md differ.
bridge prod-one AGENTS.md 00-a.mdc 02-c.mdc 01-b.mdc
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "prod-one" && contains "$OUT" "01-b.mdc"; } && pass "differing sets: finding" || fail "differing sets (rc=$RC out=$OUT)"
[ "$(last)" = "VERDICT: finding" ] && pass "finding: verdict line" || fail "finding verdict ($(last))"
bridge prod-one AGENTS.md 00-a.mdc 02-c.mdc

# A listed rule that does not exist at root.
both prod-one 00-a.mdc 02-c.mdc 07-ghost.mdc
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "07-ghost.mdc" && contains "$OUT" "does not exist"; } && pass "listed rule missing at root: finding" || fail "ghost rule (rc=$RC out=$OUT)"
both prod-one 00-a.mdc 02-c.mdc

# An alwaysApply rule missing from both / from one.
both prod-one 00-a.mdc
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "02-c.mdc" && contains "$OUT" "alwaysApply"; } && pass "always-apply rule missing: finding" || fail "always missing (rc=$RC out=$OUT)"
both prod-one 00-a.mdc 02-c.mdc

# A file with no Workspace rules section lists nothing.
printf '# no section\n' >"$R/prod-one/AGENTS.md"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "prod-one"; } && pass "missing section: finding" || fail "missing section (rc=$RC out=$OUT)"
both prod-one 00-a.mdc 02-c.mdc

# Back to clean.
run
[ "$RC" -eq 0 ] && pass "repaired: exit 0" || fail "repaired (rc=$RC out=$OUT)"

# Usage and environment errors.
run --bogus
[ "$RC" -eq 2 ] && pass "unknown option: exit 2" || fail "unknown option (rc=$RC)"
mkdir "$W/plain"
OUT="$(cd "$W/plain" && bash "$TOOL" 2>&1)"
RC=$?
{ [ "$RC" -eq 2 ] && [ "$(last)" = "VERDICT: could not check" ]; } && pass "not a repo: exit 2" || fail "not a repo (rc=$RC out=$OUT)"
OUT="$(bash "$TOOL" --help 2>&1)"
RC=$?
{ [ "$RC" -eq 0 ] && contains "$OUT" "Usage"; } && pass "--help: exit 0" || fail "--help (rc=$RC)"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (check-bridge-drift.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (check-bridge-drift.test.sh)"
  exit 1
fi
