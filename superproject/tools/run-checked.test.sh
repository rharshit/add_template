#!/usr/bin/env bash
#
# run-checked.test.sh - behavioural tests for tools/run-checked.sh.
#
# Run:  bash tools/run-checked.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/run-checked.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

run() {
  OUT="$(bash "$TOOL" "$@" 2>&1)"
  RC=$?
}

echo "run-checked.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

# 1. A zero exit that was expected is MATCHED, and the sentence names the code and the command.
run --expect 0 -- true
[ "$RC" -eq 0 ] && pass "match 0: exit 0" || fail "match 0: exit 0 (rc=$RC out=$OUT)"
contains "$OUT" "MATCHED" && contains "$OUT" "exited 0" && pass "match 0: states the code" \
  || fail "match 0: states the code ($OUT)"

# 2. A non-zero exit that was expected is MATCHED too: the expectation is stated, not assumed.
run --expect 1 -- false
[ "$RC" -eq 0 ] && pass "match 1: exit 0" || fail "match 1: exit 0 (rc=$RC out=$OUT)"

# 3. A code that differs from the expectation is REFUSED with 4, and both codes are named.
run --expect 0 -- sh -c 'exit 3'
[ "$RC" -eq 4 ] && pass "mismatch: exit 4" || fail "mismatch: exit 4 (rc=$RC)"
contains "$OUT" "expected 0" && contains "$OUT" "got 3" && pass "mismatch: names both codes" \
  || fail "mismatch: names both codes ($OUT)"

# 4. A matched code with stderr output is REFUSED with 5: success is not established while it errored.
run --expect 0 -- sh -c 'echo oops >&2; exit 0'
[ "$RC" -eq 5 ] && pass "stderr: exit 5" || fail "stderr: exit 5 (rc=$RC)"
contains "$OUT" "oops" && pass "stderr: the stderr is shown" || fail "stderr: the stderr is shown ($OUT)"

# 5. --stderr-ok waives check 4 for a command known to write progress to stderr.
run --expect 0 --stderr-ok -- sh -c 'echo progress >&2; exit 0'
[ "$RC" -eq 0 ] && pass "stderr-ok: exit 0" || fail "stderr-ok: exit 0 (rc=$RC)"

# 6. A command that cannot run at all is REFUSED with 2, never reported as a code.
run --expect 0 -- no-such-command-xyz
[ "$RC" -eq 2 ] && pass "not found: exit 2" || fail "not found: exit 2 (rc=$RC)"

# 7. A command killed by a signal is REFUSED with 7: there is no exit code to state.
run --expect 0 -- sh -c 'kill -TERM $$'
[ "$RC" -eq 7 ] && pass "signal: exit 7" || fail "signal: exit 7 (rc=$RC out=$OUT)"
contains "$OUT" "signal 15" && pass "signal: names the signal" || fail "signal: names the signal ($OUT)"

# 8. A command that outlives --timeout is REFUSED with 8, distinct from "could not run".
start=$(date +%s)
run --expect 0 --timeout 1 -- sleep 20
took=$(($(date +%s) - start))
[ "$RC" -eq 8 ] && pass "timeout: exit 8" || fail "timeout: exit 8 (rc=$RC out=$OUT)"
[ "$took" -lt 10 ] && pass "timeout: the command was stopped" || fail "timeout: took ${took}s"

# 9. Usage errors exit 2: no --expect, a non-numeric --expect, no command.
run -- true
[ "$RC" -eq 2 ] && pass "usage: no --expect is 2" || fail "usage: no --expect is 2 (rc=$RC)"
run --expect zero -- true
[ "$RC" -eq 2 ] && pass "usage: non-numeric --expect is 2" || fail "usage: non-numeric --expect is 2 (rc=$RC)"
run --expect 0 --
[ "$RC" -eq 2 ] && pass "usage: no command is 2" || fail "usage: no command is 2 (rc=$RC)"

# 10. The command's stdout passes through unchanged.
run --expect 0 -- echo hello-out
contains "$OUT" "hello-out" && pass "stdout passes through" || fail "stdout passes through ($OUT)"

# 11. The documented exit codes in the header are exactly the codes the tool returns.
doc="$(sed -n '1,/^set -uo/p' "$TOOL" | grep -oE '^#   rc [0-9]+' | awk '{print $3}' | sort -n | tr '\n' ' ')"
[ "$doc" = "0 2 4 5 7 8 " ] && pass "header documents 0 2 4 5 7 8" || fail "header documents 0 2 4 5 7 8 (got '$doc')"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (run-checked.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (run-checked.test.sh)"
  exit 1
fi
