#!/usr/bin/env bash
#
# gate-freshness.test.sh - behavioural tests for tools/gate-freshness.sh.
#
# Run:  bash tools/gate-freshness.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/gate-freshness.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/gate-freshness-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT

run() {
  OUT="$(bash "$TOOL" "$@" 2>&1)"
  RC=$?
}

echo "gate-freshness.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

R="$W/reports"
mkdir -p "$R"
# Two reports left by an earlier run, dated well before the stamp.
touch -t 202001010000 "$R/TEST-old1.xml" "$R/TEST-old2.xml"

# 1. --begin writes the stamp (creating its folder) and prints its path.
run --begin "$W/.gate/stamp"
[ "$RC" -eq 0 ] && [ -f "$W/.gate/stamp" ] && pass "begin: stamp written" || fail "begin: stamp written (rc=$RC $OUT)"
contains "$OUT" "$W/.gate/stamp" && pass "begin: prints the stamp" || fail "begin: prints the stamp ($OUT)"

# 2. A run that writes one report: fresh 1, stale 2, total 3, exit 0.
sleep 1
echo '<testsuite/>' >"$R/TEST-new.xml"
run --count "$W/.gate/stamp" "$R" 'TEST-*.xml'
[ "$RC" -eq 0 ] && pass "count: exit 0" || fail "count: exit 0 (rc=$RC $OUT)"
contains "$OUT" "fresh=1 stale=2 total=3" && pass "count: fresh, stale and total" || fail "count: fresh, stale and total ($OUT)"

# 3. A run that wrote nothing is a real zero: fresh 0 beside a non-zero total, exit 0.
run --begin "$W/.gate/stamp2"
sleep 1
run --count "$W/.gate/stamp2" "$R" 'TEST-*.xml'
[ "$RC" -eq 0 ] && contains "$OUT" "fresh=0 stale=3 total=3" && pass "nothing new: fresh 0 beside total 3" \
  || fail "nothing new: fresh 0 beside total 3 (rc=$RC $OUT)"

# 4. A pattern that matches no file at all is a broken instrument: REFUSED with 4...
run --count "$W/.gate/stamp" "$R" 'NOPE-*.xml'
[ "$RC" -eq 4 ] && pass "no match: exit 4" || fail "no match: exit 4 (rc=$RC $OUT)"

# 5. ...unless the caller expects an empty result and says so.
run --count "$W/.gate/stamp" "$R" 'NOPE-*.xml' --allow-empty
[ "$RC" -eq 0 ] && contains "$OUT" "total=0" && pass "allow-empty: exit 0" || fail "allow-empty: exit 0 (rc=$RC $OUT)"

# 6. A file dated in the future makes every comparison suspect: the control REFUSES with 3.
future="$(($(date +%s) + 7200))"
ts="$(date -r "$future" +%Y%m%d%H%M.%S 2>/dev/null || date -d "@$future" +%Y%m%d%H%M.%S)"
touch -t "$ts" "$R/TEST-future.xml"
run --count "$W/.gate/stamp" "$R" 'TEST-*.xml'
[ "$RC" -eq 3 ] && pass "future file: exit 3" || fail "future file: exit 3 (rc=$RC $OUT)"
rm -f "$R/TEST-future.xml"

# 7. A missing stamp, a missing folder and bad usage are 2.
run --count "$W/no-stamp" "$R" 'TEST-*.xml'
[ "$RC" -eq 2 ] && pass "missing stamp: exit 2" || fail "missing stamp: exit 2 (rc=$RC)"
run --count "$W/.gate/stamp" "$W/no-dir" 'TEST-*.xml'
[ "$RC" -eq 2 ] && pass "missing folder: exit 2" || fail "missing folder: exit 2 (rc=$RC)"
run --count "$W/.gate/stamp"
[ "$RC" -eq 2 ] && pass "usage: exit 2" || fail "usage: exit 2 (rc=$RC)"

# 8. The documented exit codes in the header are exactly the codes the tool returns.
doc="$(sed -n '1,/^set -uo/p' "$TOOL" | grep -oE '^#   rc [0-9]+' | awk '{print $3}' | sort -n | tr '\n' ' ')"
[ "$doc" = "0 2 3 4 " ] && pass "header documents 0 2 3 4" || fail "header documents 0 2 3 4 (got '$doc')"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (gate-freshness.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (gate-freshness.test.sh)"
  exit 1
fi
