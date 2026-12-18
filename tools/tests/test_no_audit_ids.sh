#!/usr/bin/env bash
#
# test_no_audit_ids.sh - no shipped file carries an id from the template's own audit or from the
# project the template was distilled from.
#
# Every applied project receives the files under single-repo/, superproject/ and
# superproject/product-template/. An id such as an audit finding number or a register id of another
# project means nothing to the reader of that project, so a comment states the reason itself.
# Each case greps every text file of the three variants (binary files are skipped) for the audit
# id forms (a decision id D-n included) and one retired register id, and names file:line for each
# hit. A self-check plants an id in a scratch copy and proves the scan sees it, and a clean copy
# proves it does not cry wolf.
# Synthetic fixture ids (X-01 in a register fixture) are not matched.
#
# Run:  bash tools/tests/test_no_audit_ids.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_ROOT="$(cd "$TESTS_DIR/../.." && pwd)"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}

SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/audit-ids-test.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT

# Word edges are spelled out so the pattern runs the same on BSD and GNU grep.
L='(^|[^A-Za-z0-9_])'
R='([^A-Za-z0-9_]|$)'
PATTERN="${L}((N[MARST]|A-T|NQ|NP|D)-[0-9]+|B [0-9]-[0-9]+|X-240)${R}"

# scan <root>: print file:line for each hit in the three variants under <root>.
scan() {
  local root="$1" v
  for v in single-repo superproject; do
    [ -d "$root/$v" ] || continue
    grep -rIEn -e "$PATTERN" "$root/$v" | sed "s|^$root/||" | cut -d: -f1,2
  done
}

echo "test_no_audit_ids.sh"

# Self-check first: the scan must see a planted id, one of each form, and ignore a clean copy.
mkdir -p "$SCRATCH/s/single-repo/tools" "$SCRATCH/s/superproject/product-template/tools"
printf '# a reason (NM-1)\n# per B 3-1 and NA-23\n# per X-240\n# a decision (D-27)\n%s\n' \
  '# X-01 stays' \
  >"$SCRATCH/s/single-repo/tools/x.sh"
printf '# clean line, a fixture id X-01 and NMX-1 and XNM-1\n' \
  >"$SCRATCH/s/superproject/product-template/tools/y.sh"
HITS="$(scan "$SCRATCH/s")"
COUNT="$(grep -c . <<<"$HITS")"
if [ "$COUNT" = 4 ] && grep -q "single-repo/tools/x.sh:1\$" <<<"$HITS" \
  && grep -q "x.sh:2\$" <<<"$HITS" && grep -q "x.sh:3\$" <<<"$HITS" \
  && grep -q "x.sh:4\$" <<<"$HITS"; then
  pass "self-check: the scan finds a planted id of each form and only those"
else
  fail "self-check: expected the 4 planted lines, got $COUNT: $HITS"
fi
if ! grep -q 'y.sh' <<<"$HITS"; then
  pass "self-check: a fixture id and a longer word are not matched"
else
  fail "self-check: a clean file was flagged: $HITS"
fi

# The shipped tree.
if [ ! -d "$TEMPLATE_ROOT/single-repo/tools" ] || [ ! -d "$TEMPLATE_ROOT/superproject/tools" ]; then
  fail "the template variants were not found under $TEMPLATE_ROOT"
else
  REAL="$(scan "$TEMPLATE_ROOT")"
  if [ -z "$REAL" ]; then
    pass "no shipped file carries an audit id or a retired register id"
  else
    fail "shipped files carry $(grep -c . <<<"$REAL") audit ids:"
    printf '%s\n' "$REAL" | sed 's/^/    /'
  fi
fi

echo
if [ "$FAILS" -eq 0 ]; then
  echo "test_no_audit_ids.sh: all passed"
  exit 0
fi
echo "test_no_audit_ids.sh: $FAILS failed"
exit 1
