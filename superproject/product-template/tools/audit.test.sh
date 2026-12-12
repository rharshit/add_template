#!/usr/bin/env bash
#
# audit.test.sh - behavioural tests for tools/audit.sh.
#
# Run:  bash tools/audit.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/audit.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() { printf '  FAIL - %s\n' "$1"; FAILS=$((FAILS + 1)); }
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }

W="$(mktemp -d "${TMPDIR:-/tmp}/audit-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT

# Fake commands on a private bin dir that comes first on PATH.
BIN="$W/bin"; mkdir -p "$BIN"
printf '#!/bin/sh\necho clean\nexit 0\n' > "$BIN/fake-good"
printf '#!/bin/sh\ni=1; while [ $i -le 30 ]; do echo "line $i"; i=$((i+1)); done\nexit 3\n' > "$BIN/fake-bad"
chmod +x "$BIN/fake-good" "$BIN/fake-bad"

CONF="$W/audit.conf"
run() { OUT="$(PATH="$BIN:$PATH" bash "$TOOL" --conf "$CONF" "$@" 2>&1)"; RC=$?; }
last() { printf '%s\n' "$OUT" | tail -1; }

echo "audit.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || { fail "tool exists"; echo "FAIL: 1"; exit 1; }

# All ok.
printf '# a comment\n\nvuln-x: fake-good --scan\n' > "$CONF"
run
{ [ "$RC" -eq 0 ] && contains "$OUT" "ok vuln-x"; } && pass "ok command: exit 0, reports ok" || fail "ok command (rc=$RC out=$OUT)"
[ "$(last)" = "VERDICT: verified" ] && pass "ok: verdict verified" || fail "ok verdict ($(last))"

# A finding, with the last 20 output lines only.
printf 'vuln-x: fake-good\nlic-y: fake-bad --all\n' > "$CONF"
run
[ "$RC" -eq 1 ] && pass "failing command: exit 1" || fail "failing command (rc=$RC out=$OUT)"
contains "$OUT" "FINDING lic-y (exit 3)" && pass "finding: name and exit code" || fail "finding line ($OUT)"
contains "$OUT" "line 30" && ! contains "$OUT" "line 10" && contains "$OUT" "line 11" \
  && pass "finding: last 20 lines of output" || fail "last 20 lines ($OUT)"
contains "$OUT" "ok vuln-x" && pass "finding: other checks still run" || fail "other checks still run ($OUT)"
[ "$(last)" = "VERDICT: finding" ] && pass "finding: verdict line" || fail "finding verdict ($(last))"

# Skipped command, mixed with one that ran.
printf 'vuln-x: fake-good\nvuln-z: not-installed-tool --go\n' > "$CONF"
run
{ [ "$RC" -eq 0 ] && contains "$OUT" "skipped vuln-z (not-installed-tool not installed)"; } \
  && pass "missing command: skipped, others decide" || fail "skipped (rc=$RC out=$OUT)"

# Finding plus skipped still exits 1.
printf 'lic-y: fake-bad\nvuln-z: not-installed-tool\n' > "$CONF"
run
[ "$RC" -eq 1 ] && pass "finding with a skip: exit 1" || fail "finding with a skip (rc=$RC)"

# Nothing could run.
printf 'vuln-z: not-installed-tool\n' > "$CONF"
run
{ [ "$RC" -eq 2 ] && [ "$(last)" = "VERDICT: could not check" ]; } && pass "all skipped: exit 2, could not check" || fail "all skipped (rc=$RC out=$OUT)"
printf '# only comments\n' > "$CONF"
run
[ "$RC" -eq 2 ] && pass "no active lines: exit 2" || fail "no active lines (rc=$RC)"

# A command line with a colon and a pipeline runs through sh -c.
printf 'pipe: fake-good | cat\n' > "$CONF"
run
[ "$RC" -eq 0 ] && pass "command with a pipeline runs via sh -c" || fail "pipeline (rc=$RC out=$OUT)"

# Usage errors.
OUT="$(bash "$TOOL" --conf "$W/none.conf" 2>&1)"; RC=$?
[ "$RC" -eq 2 ] && pass "missing conf: exit 2" || fail "missing conf (rc=$RC)"
run --bogus
[ "$RC" -eq 2 ] && pass "unknown option: exit 2" || fail "unknown option (rc=$RC)"
OUT="$(bash "$TOOL" --help 2>&1)"; RC=$?
{ [ "$RC" -eq 0 ] && contains "$OUT" "Usage"; } && pass "--help: exit 0" || fail "--help (rc=$RC)"

# The shipped conf has only comments, so it cannot run anything.
OUT="$(bash "$TOOL" --conf "$HERE/audit.conf" 2>&1)"; RC=$?
[ "$RC" -eq 2 ] && pass "shipped audit.conf: examples only (exit 2)" || fail "shipped conf (rc=$RC out=$OUT)"

echo ""
if [ "$FAILS" -eq 0 ]; then echo "PASS (audit.test.sh)"; exit 0
else echo "FAIL: $FAILS check(s) (audit.test.sh)"; exit 1; fi
