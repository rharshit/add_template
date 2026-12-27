#!/usr/bin/env bash
#
# check-bridge-drift.test.sh - behavioural tests for tools/check-bridge-drift.sh.
#
# Builds a scratch superproject root with three rules and two products, then breaks the product
# bridges one way at a time. Then makes the check profile-aware: an always-on rule of an
# opt-in profile is required only of a product that declares that profile. Rules 23, 30 and 32,
# core but read on relevance, are required of every product.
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
    [ -z "${PROFILES_LINE:-}" ] || printf '%s\n\n' "$PROFILES_LINE"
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
# No products is a normal state: exit 0, but an explicit verdict that is never "verified".
[ "$(last)" = "VERDICT: nothing to check" ] && pass "no products: verdict nothing to check" \
  || fail "no products verdict ($(last))"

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

# --- profiles: an always-on rule of an opt-in profile binds only a product declaring it ---
# 09 is multi-session's and always on; 20 is interface's and optional. The workspace applied
# multi-session only (.template-version). No product declares a profile yet.
printf -- '---\ndescription: ms\nalwaysApply: true\n---\n# ms\n' >"$R/.cursor/rules/09-ms.mdc"
printf -- '---\ndescription: ui\nalwaysApply: false\n---\n# ui\n' >"$R/.cursor/rules/20-ui.mdc"
printf 'template_sha: abc\nvariant: superproject\nprofiles: multi-session\n' >"$R/.template-version"
run
[ "$RC" -eq 0 ] && [ "$(last)" = "VERDICT: verified" ] \
  && pass "profiles: an undeclared profile's always-on rule is not required" \
  || fail "profiles: an undeclared profile's always-on rule is not required (rc=$RC out=$OUT)"
PROFILES_LINE='Profiles: multi-session' both prod-two 00-a.mdc 01-b.mdc 02-c.mdc
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "prod-two" && contains "$OUT" "09-ms.mdc" \
  && contains "$OUT" "multi-session"; } \
  && pass "profiles: a declared profile's rule is required" \
  || fail "profiles: a declared profile's rule is required (rc=$RC out=$OUT)"
contains "$OUT" "prod-one: CLAUDE.md is missing 09" \
  && fail "profiles: a product not declaring it is not asked for it ($OUT)" \
  || pass "profiles: a product not declaring it is not asked for it"
PROFILES_LINE='Profiles: multi-session' both prod-two 00-a.mdc 01-b.mdc 02-c.mdc 09-ms.mdc
run
[ "$RC" -eq 0 ] && pass "profiles: a declared profile listed in full is verified" \
  || fail "profiles: a declared profile listed in full is verified (rc=$RC out=$OUT)"
# A product lists rules of a profile it does not declare: allowed, like any optional rule.
both prod-one 00-a.mdc 02-c.mdc 09-ms.mdc
run
[ "$RC" -eq 0 ] && pass "profiles: an undeclared profile's rule may still be listed" \
  || fail "profiles: an undeclared profile's rule may still be listed (rc=$RC out=$OUT)"
both prod-one 00-a.mdc 02-c.mdc
# The core still binds a product that declares profiles.
PROFILES_LINE='Profiles: multi-session' both prod-two 00-a.mdc 09-ms.mdc
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "prod-two: CLAUDE.md is missing 02-c.mdc"; } \
  && pass "profiles: a core always-on rule is still required" \
  || fail "profiles: a core always-on rule is still required (rc=$RC out=$OUT)"
# A declared profile requires its optional rules too, once the workspace applied it.
printf 'template_sha: abc\nprofiles: multi-session,interface\n' >"$R/.template-version"
PROFILES_LINE='Profiles: multi-session, interface' both prod-two 00-a.mdc 02-c.mdc 09-ms.mdc
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "20-ui.mdc" && contains "$OUT" "interface"; } \
  && pass "profiles: every rule of a declared profile is required" \
  || fail "profiles: every rule of a declared profile is required (rc=$RC out=$OUT)"
PROFILES_LINE='Profiles: multi-session, interface' both prod-two 00-a.mdc 02-c.mdc 09-ms.mdc \
  20-ui.mdc
run
[ "$RC" -eq 0 ] && pass "profiles: a comma-and-space list is read" \
  || fail "profiles: a comma-and-space list is read (rc=$RC out=$OUT)"
# A profile the workspace did not apply: its rules are not at root to link.
printf 'template_sha: abc\nprofiles: multi-session\n' >"$R/.template-version"
rm -f "$R/.cursor/rules/20-ui.mdc"
PROFILES_LINE='Profiles: multi-session interface' both prod-two 00-a.mdc 02-c.mdc 09-ms.mdc
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "interface" && contains "$OUT" "did not apply"; } \
  && pass "profiles: a profile the workspace did not apply is a finding" \
  || fail "profiles: a profile the workspace did not apply is a finding (rc=$RC out=$OUT)"
PROFILES_LINE='Profiles: multi-session, bogus' both prod-two 00-a.mdc 02-c.mdc 09-ms.mdc
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "unknown profile" && contains "$OUT" "bogus"; } \
  && pass "profiles: an unknown profile is a finding" \
  || fail "profiles: an unknown profile is a finding (rc=$RC out=$OUT)"
PROFILES_LINE='Profiles: multi-session' bridge prod-two CLAUDE.md 00-a.mdc 02-c.mdc 09-ms.mdc
PROFILES_LINE='Profiles: none' bridge prod-two AGENTS.md 00-a.mdc 02-c.mdc 09-ms.mdc
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "prod-two" && contains "$OUT" "declare different profiles"; } \
  && pass "profiles: the two files declaring different profiles is a finding" \
  || fail "profiles: the two files declaring different profiles is a finding (rc=$RC out=$OUT)"
PROFILES_LINE='Profiles: none' both prod-two 00-a.mdc 02-c.mdc
run
[ "$RC" -eq 0 ] && pass "profiles: 'none' declares nothing" \
  || fail "profiles: 'none' declares nothing (rc=$RC out=$OUT)"
# Without .template-version a declared profile is not compared with the workspace's.
rm -f "$R/.template-version"
PROFILES_LINE='Profiles: multi-session' both prod-two 00-a.mdc 02-c.mdc 09-ms.mdc
run
[ "$RC" -eq 0 ] && pass "profiles: no .template-version, the declaration alone counts" \
  || fail "profiles: no .template-version, the declaration alone counts (rc=$RC out=$OUT)"
both prod-two 00-a.mdc 01-b.mdc 02-c.mdc
rm -f "$R/.cursor/rules/09-ms.mdc"

# --- core rules read on relevance: 23, 30 and 32 bind every product ---
# They are in no profile and not always on, yet every product's bridge lists them, so a product
# that drops one from either file is a finding, whatever profiles it declares.
for r in 23-time 30-words 32-privacy; do
  printf -- '---\ndescription: %s\nalwaysApply: false\n---\n# %s\n' "$r" "$r" >"$R/.cursor/rules/$r.mdc"
done
CORE3=(23-time.mdc 30-words.mdc 32-privacy.mdc)
both prod-one 00-a.mdc 02-c.mdc "${CORE3[@]}"
both prod-two 00-a.mdc 01-b.mdc 02-c.mdc "${CORE3[@]}"
both product-template 00-a.mdc 02-c.mdc "${CORE3[@]}"
run
[ "$RC" -eq 0 ] && pass "core on relevance: products listing 23, 30 and 32 are verified" \
  || fail "core on relevance: products listing 23, 30 and 32 are verified (rc=$RC out=$OUT)"
for drop in 23-time.mdc 30-words.mdc 32-privacy.mdc; do
  keep=()
  for r in "${CORE3[@]}"; do [ "$r" = "$drop" ] || keep+=("$r"); done
  bridge prod-one AGENTS.md 00-a.mdc 02-c.mdc "${keep[@]}"
  bridge prod-one CLAUDE.md 00-a.mdc 02-c.mdc "${keep[@]}"
  run
  { [ "$RC" -eq 1 ] && contains "$OUT" "prod-one: CLAUDE.md is missing $drop" \
    && contains "$OUT" "prod-one: AGENTS.md is missing $drop"; } \
    && pass "core on relevance: a product that drops $drop is a finding" \
    || fail "core on relevance: a product that drops $drop is a finding (rc=$RC out=$OUT)"
done
both prod-one 00-a.mdc 02-c.mdc "${CORE3[@]}"
bridge prod-one AGENTS.md 00-a.mdc 02-c.mdc 23-time.mdc 30-words.mdc
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "prod-one: AGENTS.md is missing 32-privacy.mdc"; } \
  && pass "core on relevance: a rule dropped from one file only is a finding" \
  || fail "core on relevance: a rule dropped from one file only is a finding (rc=$RC out=$OUT)"
rm -f "$R/.cursor/rules/23-time.mdc" "$R/.cursor/rules/30-words.mdc" "$R/.cursor/rules/32-privacy.mdc"
both prod-one 00-a.mdc 02-c.mdc
both prod-two 00-a.mdc 01-b.mdc 02-c.mdc
both product-template 00-a.mdc 02-c.mdc

# The tool's profile-to-rule map is the template's profiles.manifest, where that is at hand.
MANIFEST="$HERE/../../profiles.manifest"
if [ -f "$MANIFEST" ]; then
  WANT="$(awk '!/^#/ && $2 ~ /^\.cursor\/rules\/[0-9][0-9]-/ {
    sub(/^\.cursor\/rules\//, "", $2); print $1, substr($2, 1, 2) }' "$MANIFEST" | LC_ALL=C sort)"
  GOT="$(bash "$TOOL" --profile-rules 2>&1 | LC_ALL=C sort)"
  [ -n "$WANT" ] && [ "$WANT" = "$GOT" ] && pass "--profile-rules matches profiles.manifest" \
    || fail "--profile-rules matches profiles.manifest (want: $WANT got: $GOT)"
else
  pass "--profile-rules: no profiles.manifest beside this copy, nothing to compare"
fi

# Usage and environment errors.
run --bogus
[ "$RC" -eq 2 ] && pass "unknown option: exit 2" || fail "unknown option (rc=$RC)"
mkdir "$W/plain"
OUT="$(cd "$W/plain" && bash "$TOOL" 2>&1)"
RC=$?
{ [ "$RC" -eq 2 ] && [ "$(last)" = "VERDICT: could not check" ]; } && pass "not a repo: exit 2" || fail "not a repo (rc=$RC out=$OUT)"
# A session's own worktree of a product may stand at the top level beside it. It is that product at
# another commit, half edited perhaps, and is not judged; the product's checkout is, and so is one that
# belongs to a linked worktree of the root, whose .git file also names a worktrees folder.
both seatprod 00-a.mdc 02-c.mdc
both seatprod-feature 99-gone.mdc
printf 'gitdir: %s/.git/modules/seatprod/worktrees/seatprod-feature\n' "$R" >"$R/seatprod-feature/.git"
run
if contains "$OUT" "checking seatprod-feature" || contains "$OUT" "99-gone"; then
  fail "a linked worktree of a product is not a product ($OUT)"
else pass "a linked worktree of a product is not a product"; fi
contains "$OUT" "checking seatprod" && pass "the product beside it still is" || fail "the product beside it still is ($OUT)"
printf 'gitdir: %s/.git/worktrees/docs/modules/seatprod\n' "$R" >"$R/seatprod-feature/.git"
run
contains "$OUT" "99-gone" && pass "a product checked out in a linked root worktree is judged" \
  || fail "a product checked out in a linked root worktree is judged ($OUT)"
rm -r "$R/seatprod" "$R/seatprod-feature"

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
