#!/usr/bin/env bash
#
# check-hook-timeouts.test.sh - behavioural tests for tools/check-hook-timeouts.sh.
#
# Each case writes a settings file into a scratch project under mktemp -d, never the real tree. The
# last case runs the checker on this project's own shipped settings, which must pass.
#
# Run:  bash tools/check-hook-timeouts.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/check-hook-timeouts.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }
last_line() { printf '%s\n' "$1" | tail -n 1; }

W="$(mktemp -d "${TMPDIR:-/tmp}/hook-timeouts-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT

echo "check-hook-timeouts.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}
if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 not installed - the checker cannot be exercised here (SKIP)"
  exit 0
fi

# fresh: a new scratch project with two hook files, at $P.
N=0
fresh() {
  N=$((N + 1))
  P="$W/p$N"
  mkdir -p "$P/.claude/hooks"
  : >"$P/.claude/hooks/guard.py"
  : >"$P/.claude/hooks/prompt.sh"
}
# hook_json <command> <timeout-json>: one PreToolUse hook as a settings document.
hook_json() {
  python3 -c '
import json, sys
hook = {"type": "command", "command": sys.argv[1]}
if sys.argv[2] != "absent":
    hook["timeout"] = json.loads(sys.argv[2])
print(json.dumps({"hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [hook]}]}}))
' "$1" "$2"
}
GOOD_CMD='python3 "${CLAUDE_PROJECT_DIR:-$PWD}/.claude/hooks/guard.py"'
# settings <command> <timeout-json> [file]: write the settings file (default settings.json).
settings() { hook_json "$1" "$2" >"$P/.claude/${3:-settings.json}"; }
run() {
  OUT="$(bash "$TOOL" "$@" 2>&1)"
  RC=$?
}
expect() {
  local want="$1" verdict="$2" desc="$3"
  if [ "$RC" -eq "$want" ] && [ "$(last_line "$OUT")" = "VERDICT: $verdict" ]; then
    pass "$desc"
  else
    fail "$desc (want rc=$want $verdict, got rc=$RC: $(printf '%s' "$OUT" | tr '\n' ' '))"
  fi
}

# --- a hook in seconds, rooted at the project directory, naming a file that exists
fresh
settings "$GOOD_CMD" 10
run "$P"
expect 0 verified "a 10-second timeout and a rooted, present hook file pass"
contains "$OUT" "1 hook(s)" && pass "says how many hooks it read" || fail "hook count ($OUT)"

# --- timeouts: milliseconds in a seconds field, the boundary, and values that are not seconds
fresh
settings "$GOOD_CMD" 15000
run "$P"
expect 1 finding "a 15000 timeout (milliseconds in a seconds field) is a finding"
contains "$OUT" ".claude/settings.json" && contains "$OUT" "15000" \
  && pass "the finding names the file and the value" || fail "names file and value ($OUT)"
fresh
settings "$GOOD_CMD" 600
run "$P"
expect 0 verified "600 seconds is accepted"
fresh
settings "$GOOD_CMD" 601
run "$P"
expect 1 finding "601 seconds is a finding"
fresh
settings "$GOOD_CMD" 2.5
run "$P"
expect 0 verified "a fractional number of seconds is accepted"
for bad in 0 -5 '"10"' true null; do
  fresh
  settings "$GOOD_CMD" "$bad"
  run "$P"
  expect 1 finding "a timeout of $bad is a finding"
done
fresh
settings "$GOOD_CMD" absent
run "$P"
expect 0 verified "a hook with no timeout keeps the default and passes"

# --- every command that names a project file is rooted at the project directory
for cmd in 'bash "$CLAUDE_PROJECT_DIR/.claude/hooks/prompt.sh"' \
  'bash "$CLAUDE_PROJECT_DIR"/.claude/hooks/prompt.sh' \
  '${CLAUDE_PROJECT_DIR}/.claude/hooks/guard.py --strict 2>/dev/null' \
  'true' 'echo hello' '/usr/bin/env true'; do
  fresh
  settings "$cmd" 10
  run "$P"
  expect 0 verified "allowed command: $cmd"
done
for cmd in 'bash .claude/hooks/prompt.sh' 'python3 ./.claude/hooks/guard.py' \
  'bash "$PWD/.claude/hooks/prompt.sh"' 'cd .claude && bash hooks/prompt.sh'; do
  fresh
  settings "$cmd" 10
  run "$P"
  expect 1 finding "a path that depends on the working directory: $cmd"
done
fresh
settings 'bash .claude/hooks/prompt.sh' 10
run "$P"
contains "$OUT" "CLAUDE_PROJECT_DIR" && pass "the finding says how to root the path" \
  || fail "says how to root the path ($OUT)"

# --- every hook file a command names exists
fresh
settings 'python3 "${CLAUDE_PROJECT_DIR}/.claude/hooks/gone.py"' 10
run "$P"
expect 1 finding "a hook file that does not exist is a finding"
contains "$OUT" ".claude/hooks/gone.py" && pass "the finding names the missing file" \
  || fail "names the missing file ($OUT)"

# --- a hook that is not a command is read for its timeout only
fresh
printf '%s\n' '{"hooks":{"Stop":[{"hooks":[{"type":"prompt","prompt":"x","timeout":30}]}]}}' \
  >"$P/.claude/settings.json"
run "$P"
expect 0 verified "a prompt hook with a timeout in seconds passes"

# --- the local settings file is read when present
fresh
settings "$GOOD_CMD" 10
settings "$GOOD_CMD" 8000 settings.local.json
run "$P"
expect 1 finding "a finding in settings.local.json is reported"
contains "$OUT" "settings.local.json" && pass "the finding names settings.local.json" \
  || fail "names settings.local.json ($OUT)"
fresh
settings "$GOOD_CMD" 10 settings.local.json
run "$P"
expect 0 verified "settings.local.json alone is checked"

# --- several findings in one run, each named
fresh
python3 -c '
import json, sys
h = [{"type": "command", "command": "bash .claude/hooks/prompt.sh", "timeout": 10000}]
print(json.dumps({"hooks": {"UserPromptSubmit": [{"hooks": h}]}}))' >"$P/.claude/settings.json"
run "$P"
expect 1 finding "two problems in one hook are both findings"
contains "$OUT" "2 finding(s)" && pass "counts every finding" || fail "counts findings ($OUT)"

# --- nothing to check, or nothing it can read: could not check
fresh
run "$P"
expect 2 "could not check" "no settings file: could not check"
fresh
printf '{ not json\n' >"$P/.claude/settings.json"
run "$P"
expect 2 "could not check" "a settings file that is not JSON: could not check"
fresh
printf '{"permissions":{}}\n' >"$P/.claude/settings.json"
run "$P"
expect 2 "could not check" "a settings file with no hooks: could not check"
fresh
printf '{"hooks":[]}\n' >"$P/.claude/settings.json"
run "$P"
expect 1 finding "a hooks value that is not an object is a finding"

# --- without python3 it says it could not check
fresh
settings "$GOOD_CMD" 10
mkdir -p "$W/nopy"
ln -s "$(command -v dirname)" "$W/nopy/dirname"
OUT="$(PATH="$W/nopy" "$BASH" "$TOOL" "$P" 2>&1)"
RC=$?
expect 2 "could not check" "no python3 on PATH: could not check"
contains "$OUT" "python3" && pass "names the missing python3" || fail "names python3 ($OUT)"

# --- usage
run "$W/no-such-dir"
expect 2 "could not check" "a root that is not a directory: could not check"
run "$P" extra
expect 2 "could not check" "two arguments: could not check"
run --help
[ "$RC" -eq 0 ] && contains "$OUT" "Usage" && pass "--help: usage, exit 0" || fail "--help (rc=$RC)"

# --- this project's own shipped settings pass
run "$HERE/.."
expect 0 verified "the shipped .claude/settings.json passes"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (check-hook-timeouts.test.sh)"
  exit 0
fi
echo "FAIL: $FAILS check(s) (check-hook-timeouts.test.sh)"
exit 1
