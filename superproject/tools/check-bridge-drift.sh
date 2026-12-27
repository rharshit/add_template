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
#   --profile-rules  print the rule numbers each opt-in profile carries, "<profile> <NN>" per line
#   -h, --help       this text
#
# Products: the directories at depth 1 of the git top level (product-template/ included) that
# contain BOTH CLAUDE.md and AGENTS.md; hidden directories, and a session's own linked worktree of a
# product (the multi-session profile), are skipped. For each product and each
# of the two files, the rule names matching NN-name.mdc are read from the "## Workspace rules"
# section (up to the next "## " heading).
#
# Profiles: a rule whose number belongs to an opt-in profile (profiles.manifest; --profile-rules)
# binds only a product that declares that profile. A product declares its profiles on the first
# non-blank line under its "## Workspace rules" heading, as "Profiles: <list>" (comma or space
# separated, or "none"); with no such line it declares none, as product-template/ does. The
# workspace's own profiles are the "profiles:" line of the root .template-version, when present.
#
# Findings:
#   - CLAUDE.md and AGENTS.md list different sets, or declare different profiles
#   - a listed rule does not exist in the root .cursor/rules/
#   - a core root rule (in no profile) with "alwaysApply: true" in its frontmatter is missing from
#     either list
#   - a core rule read on relevance that every product lists (23 time, 30 wording, 32 privacy;
#     core_rules below) is missing from either list
#   - a root rule of a profile the product declares is missing from either list
#   - a declared profile is unknown, or is not one the workspace applied (.template-version)
#
# Exit codes: 0 no findings, or no products (VERDICT: nothing to check), 1 a finding, 2 could not
# check (bad usage, not a git repository, no root .cursor/rules/). Last line: VERDICT: verified |
# nothing to check | finding | could not check.

set -uo pipefail

usage() { sed -n '2,/^# finding | could not check/p' "$0" | sed 's/^# \{0,1\}//'; }

# profile_rules: the rule numbers of each opt-in profile, as the template's profiles.manifest
# lists them. An applied project does not carry the manifest, so the map lives here; the test
# compares it with the manifest wherever the template is at hand.
profile_rules() {
  cat <<'MAP'
interface 20
interface 21
interface 22
interface 29
service 24
service 31
artifacts 26
spec 25
multi-session 08
multi-session 09
multi-tenant 33
offline-sync 34
ai 35
MAP
}

# core_rules: core rules that are not always on, being read when their subject comes up, yet bind
# every product: any product stamps a time, words about people, or handles personal data. The
# product bridge lists them, so a product that drops one loses the rule when opened on its own.
core_rules() { printf '%s\n' 23 30 32; }

while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --profile-rules)
      profile_rules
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

# names: split a "Profiles" list (comma or space separated) into names, one per line, sorted,
# unique, "none" dropped.
names() { awk '{ gsub(/[, \t]+/, "\n"); print }' | grep -v -e '^$' -e '^none$' | LC_ALL=C sort -u; }

# Profiles declared in one file: the first non-blank line of its Workspace rules section, when it
# reads "Profiles: <list>" (names).
declared() {
  awk '
    /^## Workspace rules/ { on = 1; next }
    on && /^[ \t]*$/ { next }
    on {
      if (sub(/^Profiles:[ \t]*/, "")) print
      exit
    }
  ' "$1" | names
}

# joined <names>: the names on one line, comma separated, or "none".
joined() { if [ -n "$1" ]; then tr '\n' ',' <<<"$1" | sed 's/,$//'; else echo none; fi; }

# profile_of <rule file name>: the opt-in profile its number belongs to; empty for a core rule.
profile_of() { profile_rules | awk -v n="${1%%-*}" '$2 == n { print $1; exit }'; }

ALWAYS="$(always_rules)"
ROOT_RULES="$(for f in "$RULES"/*.mdc; do [ -f "$f" ] && basename "$f"; done)"
KNOWN="$(profile_rules | awk '{ print $1 }' | LC_ALL=C sort -u)"
# The workspace's applied profiles, from .template-version; HAVE_WS=0 when it records none.
HAVE_WS=0 WS_PROFILES=""
if [ -f "$TOP/.template-version" ] && grep -q '^profiles:' "$TOP/.template-version"; then
  HAVE_WS=1
  WS_PROFILES="$(awk -F': *' '$1 == "profiles" { print $2; exit }' "$TOP/.template-version" \
    | names)"
fi
FINDINGS=0 PRODUCTS=0
finding() {
  echo "FINDING: $*"
  FINDINGS=$((FINDINGS + 1))
}

# linked_worktree <dir>: a session's own worktree of a product, which stands beside the products and is
# not one. Its .git file ends in worktrees/<name>; that of a product checked out inside a linked worktree
# of the root goes on to modules/<product>.
linked_worktree() {
  local gd
  [ -f "$1/.git" ] || return 1
  gd="$(sed -n 's/^gitdir: //p' "$1/.git")"
  case "${gd##*/worktrees/}" in "$gd" | */*) return 1 ;; esac
}

for dir in "$TOP"/*/; do
  p="$(basename "$dir")"
  case "$p" in .*) continue ;; esac
  linked_worktree "${dir%/}" && continue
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

  # The profiles the product declares: both files must agree, each must be known and applied.
  DC="$(declared "$dir/CLAUDE.md")"
  DA="$(declared "$dir/AGENTS.md")"
  [ "$DC" = "$DA" ] || finding "$p: CLAUDE.md and AGENTS.md declare different profiles" \
    "($(joined "$DC") vs $(joined "$DA"))"
  DECL="$(printf '%s\n%s\n' "$DC" "$DA" | grep -v '^$' | LC_ALL=C sort -u)"
  for d in $DECL; do
    if ! grep -qx -- "$d" <<<"$KNOWN"; then
      finding "$p: declares unknown profile '$d' (known: $(printf '%s' "$KNOWN" | tr '\n' ' '))"
    elif [ "$HAVE_WS" -eq 1 ] && ! grep -qx -- "$d" <<<"$WS_PROFILES"; then
      finding "$p: declares profile '$d', which the workspace did not apply (.template-version)"
    fi
  done

  # Every core always-on root rule, every core rule read on relevance, and every root rule of a
  # declared profile, is listed in both.
  for r in $ROOT_RULES; do
    prof="$(profile_of "$r")"
    if [ -z "$prof" ] && core_rules | grep -qx -- "${r%%-*}"; then
      why="a core rule every product lists"
    elif [ -z "$prof" ]; then
      grep -qx -- "$r" <<<"$ALWAYS" || continue
      why="alwaysApply: true at root"
    else
      grep -qx -- "$prof" <<<"$DECL" || continue
      why="the product declares profile $prof"
    fi
    grep -qx -- "$r" <<<"$C" || finding "$p: CLAUDE.md is missing $r ($why)"
    grep -qx -- "$r" <<<"$A" || finding "$p: AGENTS.md is missing $r ($why)"
  done
done

if [ "$PRODUCTS" -eq 0 ]; then
  echo "no products found (no depth-1 directory has both CLAUDE.md and AGENTS.md)"
  echo "VERDICT: nothing to check"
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
