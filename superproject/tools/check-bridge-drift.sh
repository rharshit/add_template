#!/usr/bin/env bash
#
# check-bridge-drift.sh - check that each product's rule bridge matches the root rules.
#
# Why: in a superproject every product's CLAUDE.md and AGENTS.md carry a "## Workspace rules"
# section of one-line links to the root rules, because a product opened on its own does not see
# the root .cursor/rules/. Those lists drift: one file gains a rule, the other does not, a rule is
# renamed, or a new always-on rule never reaches the products. This checks them against the root.
#
# Usage:  check-bridge-drift.sh        (from anywhere inside the superproject)
#   -h, --help   this text
#
# Products: the directories at depth 1 of the git top level (product-template/ included) that
# contain BOTH CLAUDE.md and AGENTS.md; hidden directories are skipped. For each product and each
# of the two files, the rule names matching NN-name.mdc are read from the "## Workspace rules"
# section (up to the next "## " heading). Findings:
#   - CLAUDE.md and AGENTS.md list different sets
#   - a listed rule does not exist in the root .cursor/rules/
#   - a root rule with "alwaysApply: true" in its frontmatter is missing from either list
#
# Exit codes: 0 no findings (also when there are no products), 1 a finding, 2 could not check
# (bad usage, not a git repository, no root .cursor/rules/). Last line: VERDICT: verified |
# finding | could not check.

set -uo pipefail

usage() { sed -n '2,/^# finding | could not check/p' "$0" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "unknown option: $1" >&2
      echo "VERDICT: could not check"
      exit 2
      ;;
  esac
done

cant() {
  echo "$1" >&2
  echo "VERDICT: could not check"
  exit 2
}

TOP="$(git rev-parse --show-toplevel 2>/dev/null)" || cant "not in a git repository"
RULES="$TOP/.cursor/rules"
[ -d "$RULES" ] || cant "no root rules directory at $RULES"

# Rule names listed in the Workspace rules section of one file, one per line, sorted, unique.
listed() {
  awk '
    /^## Workspace rules/ { on = 1; next }
    /^## / { on = 0 }
    on { print }
  ' "$1" | grep -oE '[0-9][0-9]-[a-z0-9-]+\.mdc' | LC_ALL=C sort -u
}

# Root rules whose frontmatter says alwaysApply: true.
always_rules() {
  local f
  for f in "$RULES"/*.mdc; do
    [ -f "$f" ] || continue
    if awk '
      NR == 1 && $0 != "---" { exit 1 }
      NR > 1 && $0 == "---" { exit found ? 0 : 1 }
      /^alwaysApply:[ \t]*true[ \t]*$/ { found = 1 }
    ' "$f"; then basename "$f"; fi
  done
}

ALWAYS="$(always_rules)"
FINDINGS=0 PRODUCTS=0
finding() {
  echo "FINDING: $1"
  FINDINGS=$((FINDINGS + 1))
}

for dir in "$TOP"/*/; do
  p="$(basename "$dir")"
  case "$p" in .*) continue ;; esac
  [ -f "$dir/CLAUDE.md" ] && [ -f "$dir/AGENTS.md" ] || continue
  PRODUCTS=$((PRODUCTS + 1))
  C="$(listed "$dir/CLAUDE.md")"
  A="$(listed "$dir/AGENTS.md")"
  echo "checking $p"

  # Differences between the two files.
  only_c="$(LC_ALL=C comm -23 <(printf '%s\n' "$C") <(printf '%s\n' "$A") | grep -v '^$')"
  only_a="$(LC_ALL=C comm -13 <(printf '%s\n' "$C") <(printf '%s\n' "$A") | grep -v '^$')"
  for r in $only_c; do finding "$p: $r is listed in CLAUDE.md but not in AGENTS.md"; done
  for r in $only_a; do finding "$p: $r is listed in AGENTS.md but not in CLAUDE.md"; done

  # Every listed rule exists at root.
  for r in $(printf '%s\n%s\n' "$C" "$A" | grep -v '^$' | LC_ALL=C sort -u); do
    [ -f "$RULES/$r" ] || finding "$p: $r does not exist in the root .cursor/rules/"
  done

  # Every always-on root rule is listed in both.
  for r in $ALWAYS; do
    printf '%s\n' "$C" | grep -qx "$r" || finding "$p: CLAUDE.md is missing $r (alwaysApply: true at root)"
    printf '%s\n' "$A" | grep -qx "$r" || finding "$p: AGENTS.md is missing $r (alwaysApply: true at root)"
  done
done

if [ "$PRODUCTS" -eq 0 ]; then
  echo "no products found (no depth-1 directory has both CLAUDE.md and AGENTS.md)"
  echo "VERDICT: verified"
  exit 0
fi
if [ "$FINDINGS" -gt 0 ]; then
  echo "$FINDINGS finding(s) across $PRODUCTS product(s)"
  echo "VERDICT: finding"
  exit 1
fi
echo "$PRODUCTS product(s) match the root rules"
echo "VERDICT: verified"
exit 0
