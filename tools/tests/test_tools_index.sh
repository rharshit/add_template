#!/usr/bin/env bash
#
# test_tools_index.sh - every shipped tool and conf file has a row in its variant's tools index.
#
# tools/README.md is the one place a person looks for what a tool does and when to run it. A tool
# added without its row is invisible there, so this reads each variant's tools/ folder and asks
# that every <tool>.sh (a *.test.sh is a tool's test, not a tool) and every *.conf is the first
# cell of a table row, written "| `<name>` |", in that variant's tools/README.md. A row that names
# a file no variant ships is stale and fails too: the index describes the template, not its past.
#
# Run:  bash tools/tests/test_tools_index.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_ROOT="$(cd "$TESTS_DIR/../.." && pwd)"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}

echo "test_tools_index.sh"

VARIANTS="single-repo superproject superproject/product-template"

# shipped <variant dir>: the tool and conf file names its tools/ folder ships, one per line.
shipped() {
  local f name
  for f in "$1"/tools/*.sh "$1"/tools/*.conf; do
    [ -f "$f" ] || continue
    name="${f##*/}"
    case "$name" in *.test.sh) continue ;; esac
    printf '%s\n' "$name"
  done
}

# rows <readme>: the first cell of each table row that is a single code span, one per line.
BT='`'
rows() {
  sed -n "s/^| $BT\([^$BT]*\)$BT |.*/\1/p" "$1"
}

ALL_SHIPPED=""
for v in $VARIANTS; do
  dir="$TEMPLATE_ROOT/$v"
  readme="$dir/tools/README.md"
  if [ ! -f "$readme" ]; then
    fail "$v: tools/README.md exists"
    continue
  fi
  names="$(shipped "$dir")"
  if [ -z "$names" ]; then
    fail "$v: ships at least one tool (found none, so nothing was checked)"
    continue
  fi
  ALL_SHIPPED="$ALL_SHIPPED$names
"
  listed="$(rows "$readme")"
  missing=""
  while IFS= read -r n; do
    [ -n "$n" ] || continue
    grep -qxF -- "$n" <<<"$listed" || missing="$missing $n"
  done <<<"$names"
  if [ -z "$missing" ]; then
    pass "$v: every shipped tool and conf has a row in tools/README.md"
  else
    fail "$v: no row in tools/README.md for:$missing"
  fi
done

# A row whose file no variant ships: stale. Only rows naming a .sh or .conf file are judged.
for v in $VARIANTS; do
  readme="$TEMPLATE_ROOT/$v/tools/README.md"
  [ -f "$readme" ] || continue
  stale=""
  while IFS= read -r n; do
    case "$n" in *.sh | *.conf) ;; *) continue ;; esac
    grep -qxF -- "$n" <<<"$ALL_SHIPPED" || stale="$stale $n"
  done <<<"$(rows "$readme")"
  if [ -z "$stale" ]; then
    pass "$v: every row names a file some variant ships"
  else
    fail "$v: rows naming a file no variant ships:$stale"
  fi
done

# The contract names the scoped-checker case: exit 0 with "VERDICT: nothing to check" when the
# checker's scope is empty on this commit, so an empty run is never read as "verified".
for v in $VARIANTS; do
  readme="$TEMPLATE_ROOT/$v/tools/README.md"
  if grep -q 'VERDICT: nothing to check' "$readme" && grep -q 'scoped' "$readme"; then
    pass "$v: the contract names the scoped-checker nothing-to-check case"
  else
    fail "$v: the contract names the scoped-checker nothing-to-check case"
  fi
done

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (test_tools_index.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (test_tools_index.sh)"
  exit 1
fi
