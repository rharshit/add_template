#!/usr/bin/env bash
#
# check-portable-paths.test.sh - behavioural tests for tools/check-portable-paths.sh.
#
# Run:  bash tools/check-portable-paths.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/check-portable-paths.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/portable-paths-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test
# A scratch directory that is certainly not inside a git repository is not guaranteed under TMPDIR,
# so the outside-repo test sets GIT_CEILING_DIRECTORIES to stop git walking upward.
export GIT_CEILING_DIRECTORIES="$W"

run_in() {
  local d="$1"
  shift
  OUT="$(cd "$d" && bash "$TOOL" "$@" 2>&1)"
  RC=$?
}
last_line() { printf '%s\n' "$1" | tail -n 1; }

echo "check-portable-paths.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

mkdir "$W/files"

# --- clean files
printf '{"command": "${CLAUDE_PROJECT_DIR}/x"}\n' >"$W/files/clean.json"
run_in "$W/files" clean.json
[ "$RC" -eq 0 ] && pass "variable-based path is clean" || fail "variable-based path (rc=$RC out=$OUT)"
[ "$(last_line "$OUT")" = "VERDICT: verified" ] && pass "clean verdict verified" || fail "clean verdict ($OUT)"

# --- each path shape
printf '{"command": "/Users/alice/bin/x"}\n' >"$W/files/mac.json"
run_in "$W/files" mac.json
[ "$RC" -eq 1 ] && pass "/Users/<name>/ is a finding" || fail "/Users/ finding (rc=$RC out=$OUT)"
contains "$OUT" "mac.json:1: " && pass "finding printed as file:line: text" || fail "finding format ($OUT)"
[ "$(last_line "$OUT")" = "VERDICT: finding" ] && pass "finding verdict" || fail "finding verdict ($OUT)"

printf 'ok line\n{"command": "/home/bob/bin/x"}\n' >"$W/files/linux.json"
run_in "$W/files" linux.json
[ "$RC" -eq 1 ] && contains "$OUT" "linux.json:2: " && pass "/home/<name>/ is a finding, line 2" || fail "/home/ finding (rc=$RC out=$OUT)"

printf 'C:\\Users\\carol\\x\n' >"$W/files/win1.txt"
run_in "$W/files" win1.txt
[ "$RC" -eq 1 ] && pass "C:\\Users\\ is a finding" || fail "C:\\Users\\ (rc=$RC out=$OUT)"

printf 'c:/Users/carol/x\n' >"$W/files/win2.txt"
run_in "$W/files" win2.txt
[ "$RC" -eq 1 ] && pass "lowercase c:/Users/ is a finding" || fail "c:/Users/ (rc=$RC out=$OUT)"

# --- allow marker
printf '/Users/alice/x  portable-paths: allow\n' >"$W/files/allow.txt"
run_in "$W/files" allow.txt
[ "$RC" -eq 0 ] && pass "allow marker exempts the line" || fail "allow marker (rc=$RC out=$OUT)"

# --- a bare /Users/ or /home/ with no name after it is not a finding
printf 'see the /Users/ directory and /home/ too\n' >"$W/files/bare.txt"
run_in "$W/files" bare.txt
[ "$RC" -eq 0 ] && pass "bare /Users/ without a name is clean" || fail "bare /Users/ (rc=$RC out=$OUT)"

# --- missing file argument -> 2
run_in "$W/files" nope.json
[ "$RC" -eq 2 ] && pass "missing file argument: exit 2" || fail "missing file arg (rc=$RC out=$OUT)"

# --- bad option -> 2
run_in "$W/files" --bogus
[ "$RC" -eq 2 ] && pass "bad option: exit 2" || fail "bad option (rc=$RC)"
run_in "$W/files" --help
[ "$RC" -eq 0 ] && contains "$OUT" "Usage" && pass "--help: usage, exit 0" || fail "--help (rc=$RC)"

# --- outside a repository with no arguments -> 2
run_in "$W/files"
[ "$RC" -eq 2 ] && pass "outside a repo, no args: exit 2" || fail "outside repo (rc=$RC out=$OUT)"
[ "$(last_line "$OUT")" = "VERDICT: could not check" ] && pass "outside repo verdict" || fail "outside repo verdict ($OUT)"

# --- default file set inside a repository
mkdir "$W/repo"
git -c core.hooksPath=/dev/null init -q "$W/repo"
run_in "$W/repo"
# Nothing scanned is not a pass: exit 2, could not check (NT-8).
[ "$RC" -eq 2 ] && contains "$OUT" "no executed config found" && contains "$OUT" "VERDICT: could not check" \
  && pass "repo with no config: could not check, exit 2, says so" || fail "no config (rc=$RC out=$OUT)"

mkdir -p "$W/repo/.githooks" "$W/repo/.github/workflows" "$W/repo/.cursor" "$W/repo/sub"
printf '{"a": "${CLAUDE_PROJECT_DIR}/x"}\n' >"$W/repo/.cursor/hooks.json"
printf '#!/bin/sh\nexec ./x\n' >"$W/repo/.githooks/pre-commit"
printf 'run: echo hi\n' >"$W/repo/.github/workflows/ci.yml"
run_in "$W/repo"
[ "$RC" -eq 0 ] && pass "repo with clean config: exit 0" || fail "clean config (rc=$RC out=$OUT)"

printf 'exec /home/dave/x\n' >>"$W/repo/.githooks/pre-commit"
run_in "$W/repo"
[ "$RC" -eq 1 ] && contains "$OUT" ".githooks/pre-commit:3: " && pass "default set scans .githooks" || fail ".githooks scan (rc=$RC out=$OUT)"
run_in "$W/repo/sub"
[ "$RC" -eq 1 ] && pass "default set is relative to the git top level" || fail "from a subdirectory (rc=$RC out=$OUT)"

printf 'x: /Users/erin/y\n' >"$W/repo/.github/workflows/ci.yml"
run_in "$W/repo"
contains "$OUT" ".github/workflows/ci.yml:1: " && pass "default set scans workflows" || fail "workflow scan ($OUT)"

printf '{"c": "/Users/frank/z"}\n' >"$W/repo/.mcp.json"
run_in "$W/repo"
contains "$OUT" ".mcp.json:1: " && pass "default set scans .mcp.json" || fail ".mcp.json scan ($OUT)"

if [ "$FAILS" -eq 0 ]; then
  echo "PASS (check-portable-paths.test.sh)"
  exit 0
fi
echo "FAIL: $FAILS check(s) (check-portable-paths.test.sh)"
exit 1
