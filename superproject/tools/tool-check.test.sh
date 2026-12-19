#!/usr/bin/env bash
#
# tool-check.test.sh - behavioural tests for tools/tool-check.sh.
#
# Uses a temporary conf and a directory of stub commands put first on PATH.
#
# Run:  bash tools/tool-check.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/tool-check.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/tool-check-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
mkdir "$W/bin"

# Stubs: one with a version line, one that fails on --version, one that prints a very long line.
printf '#!/bin/sh\necho "stubok 1.2.3 build"\n' >"$W/bin/stubok"
printf '#!/bin/sh\nexit 3\n' >"$W/bin/stubnover"
printf '#!/bin/sh\necho "stublong 0123456789012345678901234567890123456789012345678901234567890123456789"\n' >"$W/bin/stublong"
printf '#!/bin/sh\necho "stubalt 9.9"\n' >"$W/bin/stubalt"
chmod +x "$W/bin/"*

run() {
  OUT="$(PATH="$W/bin:$PATH" bash "$TOOL" "$@" 2>&1)"
  RC=$?
}
last_line() { printf '%s\n' "$1" | tail -n 1; }

echo "tool-check.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

# --- all mandatory present -> 0, row has status, command, version, purpose
cat >"$W/ok.conf" <<'C'
# a comment

mandatory stubok the first purpose
optional stubnover works without a version
C
run --conf "$W/ok.conf"
[ "$RC" -eq 0 ] && pass "all present: exit 0" || fail "all present: exit 0 (rc=$RC out=$OUT)"
contains "$OUT" "stubok 1.2.3 build" && pass "version first line shown" || fail "version shown ($OUT)"
contains "$OUT" "the first purpose" && pass "purpose shown" || fail "purpose shown ($OUT)"
[ "$(last_line "$OUT")" = "VERDICT: verified" ] && pass "verdict verified" || fail "verdict verified ($OUT)"
contains "$OUT" "stubnover" && pass "no-version tool still listed" || fail "no-version listed ($OUT)"

# --- long version cut to 60 chars
printf 'mandatory stublong long one\n' >"$W/long.conf"
run --conf "$W/long.conf"
contains "$OUT" "stublong 0123456789012345678901234567890123456789012345678901234567890123456789" \
  && fail "version cut to 60 chars ($OUT)" || pass "version cut to 60 chars"
contains "$OUT" "stublong 01234567890123456789012345678901234567890123456789" && pass "cut keeps the first 60" || fail "cut keeps first 60 ($OUT)"

# --- alternatives: first available wins
printf 'mandatory nosuchtool_a|stubalt|stubok an alternative\n' >"$W/alt.conf"
run --conf "$W/alt.conf"
[ "$RC" -eq 0 ] && pass "alternative found: exit 0" || fail "alternative found (rc=$RC out=$OUT)"
contains "$OUT" "stubalt 9.9" && pass "first available alternative reported" || fail "first alt reported ($OUT)"

# --- mandatory missing -> 1
printf 'mandatory nosuchtool_a|nosuchtool_b needed thing\n' >"$W/miss.conf"
run --conf "$W/miss.conf"
[ "$RC" -eq 1 ] && pass "mandatory missing: exit 1" || fail "mandatory missing: exit 1 (rc=$RC out=$OUT)"
contains "$OUT" "MISSING" && pass "row says MISSING" || fail "row says MISSING ($OUT)"
[ "$(last_line "$OUT")" = "VERDICT: finding" ] && pass "verdict finding" || fail "verdict finding ($OUT)"

# --- optional missing -> 0, warning row
printf 'optional nosuchtool_a nice to have\n' >"$W/opt.conf"
run --conf "$W/opt.conf"
[ "$RC" -eq 0 ] && pass "optional missing: exit 0" || fail "optional missing: exit 0 (rc=$RC out=$OUT)"
contains "$OUT" "missing-optional" && pass "row says missing-optional" || fail "row says missing-optional ($OUT)"

# --- --quiet prints only problems and the verdict
cat >"$W/q.conf" <<'C'
mandatory stubok fine
optional nosuchtool_a absent
C
run --quiet --conf "$W/q.conf"
contains "$OUT" "stubok" && fail "--quiet hides ok rows ($OUT)" || pass "--quiet hides ok rows"
contains "$OUT" "missing-optional" && pass "--quiet shows problems" || fail "--quiet shows problems ($OUT)"
[ "$(last_line "$OUT")" = "VERDICT: verified" ] && pass "--quiet keeps the verdict" || fail "--quiet verdict ($OUT)"

# --- default conf beside the script exists and parses
DEF_OUT="$(bash "$TOOL" 2>&1)"
DEF_RC=$?
case "$DEF_RC" in 0 | 1) pass "default conf is readable (rc=$DEF_RC)" ;; *) fail "default conf readable (rc=$DEF_RC out=$DEF_OUT)" ;; esac

# --- the shipped conf is the one dependency list, and python3 is mandatory in it: the command
#     guard and the settings checker run through python3 wherever .claude/ ships
CONF_FILE="$HERE/tool-check.conf"
grep -Eq '^mandatory[[:space:]]+python3([[:space:]|]|$)' "$CONF_FILE" \
  && pass "python3 is mandatory in the shipped conf" \
  || fail "python3 is mandatory in the shipped conf"
grep -Eq '^optional[[:space:]]+python3([[:space:]|]|$)' "$CONF_FILE" \
  && fail "python3 is listed only once, as mandatory" \
  || pass "python3 is listed only once, as mandatory"
# The shell tools shellcheck and shfmt are mandatory: tools/gate.sh runs both on every shell file,
# a missing one makes the gate incomplete (exit 3), and the pre-commit hook refuses an incomplete
# gate, so no commit that stages a shell file can land without them. The conf says so beside them.
for t in shellcheck shfmt; do
  grep -Eq "^mandatory[[:space:]]+$t([[:space:]|]|\$)" "$CONF_FILE" \
    && pass "$t is mandatory in the shipped conf" \
    || fail "$t is mandatory in the shipped conf"
  grep -Eq "^optional[[:space:]]+$t([[:space:]|]|\$)" "$CONF_FILE" \
    && fail "$t is listed only once, as mandatory" \
    || pass "$t is listed only once, as mandatory"
done
grep -Eiq '^#.*pre-commit.*refuses' "$CONF_FILE" \
  && pass "the conf names the hook's refusal behind the mandatory shell tools" \
  || fail "the conf names the hook's refusal behind the mandatory shell tools"
grep -q '^#.*the one list of the tools this project needs' "$CONF_FILE" \
  && pass "the conf names itself the one dependency list" \
  || fail "the conf names itself the one dependency list"

# --- error paths
run --conf "$W/nonexistent.conf"
[ "$RC" -eq 2 ] && pass "missing conf: exit 2" || fail "missing conf: exit 2 (rc=$RC)"
[ "$(last_line "$OUT")" = "VERDICT: could not check" ] && pass "missing conf verdict" || fail "missing conf verdict ($OUT)"
# A conf with no tool line names nothing to check: could not check, never verified.
printf '# only a comment\n\n' >"$W/empty.conf"
run --conf "$W/empty.conf"
[ "$RC" -eq 2 ] && pass "conf with no tool line: exit 2" || fail "conf with no tool line: exit 2 (rc=$RC)"
[ "$(last_line "$OUT")" = "VERDICT: could not check" ] && contains "$OUT" "no tool listed" \
  && pass "conf with no tool line: says no tool is listed" \
  || fail "conf with no tool line: says no tool is listed ($OUT)"
run --bogus
[ "$RC" -eq 2 ] && pass "bad option: exit 2" || fail "bad option: exit 2 (rc=$RC)"
run --conf
[ "$RC" -eq 2 ] && pass "--conf without value: exit 2" || fail "--conf without value (rc=$RC)"
run --help
[ "$RC" -eq 0 ] && contains "$OUT" "Usage" && pass "--help: usage, exit 0" || fail "--help (rc=$RC)"

if [ "$FAILS" -eq 0 ]; then
  echo "PASS (tool-check.test.sh)"
  exit 0
fi
echo "FAIL: $FAILS check(s) (tool-check.test.sh)"
exit 1
