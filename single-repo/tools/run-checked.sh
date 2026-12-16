#!/usr/bin/env bash
#
# run-checked.sh - run a command and state its exit code only when the reading is safe.
#
# A sentence like "the tests passed" is often written from an exit code read the wrong way: the
# code of the last command in a pipeline, a code nobody decided to expect before the run, a zero
# from a tool that also printed an error, or a "code" that was really a signal or a timeout. This
# wrapper takes the expectation BEFORE the run and prints the only sentence it allows afterwards.
#
# Usage:  tools/run-checked.sh --expect <code> [--timeout <s>] [--stderr-ok] -- <cmd> [args...]
#
# The command runs directly from its argv, with no shell, so a pipeline cannot hide a code. To
# check a pipeline, run `bash -o pipefail -c '<pipeline>'` as the command and expect its code.
# The command's stdout passes through; its stderr is shown after it finishes.
#
# Exit codes:
#   rc 0  MATCHED  - the code is the one expected, and nothing was written to stderr
#   rc 2  REFUSED  - could not run: bad usage, or the command was not found
#   rc 4  REFUSED  - the code differs from the expectation
#   rc 5  REFUSED  - the code matched but the command wrote to stderr (waive with --stderr-ok)
#   rc 7  REFUSED  - a code above 128: killed by a signal (or it exited 128+n itself)
#   rc 8  REFUSED  - still running at --timeout (default 600 s), so it was stopped

set -uo pipefail

usage() { sed -n '10,14p' "$0" | sed 's/^# \{0,1\}//'; }
refuse() { # <code> <message words...>
  local code="$1"
  shift
  printf 'REFUSED (rc %s): %s\n' "$code" "$*"
  exit "$code"
}

EXPECT=""
TIMEOUT=600
STDERR_OK=0
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --expect)
      [ $# -ge 2 ] || refuse 2 "--expect needs a code"
      EXPECT="$2"
      shift
      ;;
    --timeout)
      [ $# -ge 2 ] || refuse 2 "--timeout needs seconds"
      TIMEOUT="$2"
      shift
      ;;
    --stderr-ok) STDERR_OK=1 ;;
    --)
      shift
      break
      ;;
    *) refuse 2 "unknown argument: $1 (the command goes after --)" ;;
  esac
  shift
done

case "$EXPECT" in '' | *[!0-9]*) refuse 2 "--expect <code> is required, stated before the run" ;; esac
case "$TIMEOUT" in '' | *[!0-9]*) refuse 2 "--timeout takes whole seconds" ;; esac
[ $# -gt 0 ] || refuse 2 "no command given after --"
command -v "$1" >/dev/null 2>&1 \
  || refuse 2 "could not run '$1': command not found (this is not an exit code)"

W="$(mktemp -d "${TMPDIR:-/tmp}/run-checked.XXXXXX")" || refuse 2 "cannot create a scratch directory"
trap 'rm -rf "$W"' EXIT
ERR="$W/stderr"
FIRED="$W/timeout-fired"
CMDLINE="$*"

# A background job would read /dev/null; keep the caller's stdin on fd 3 and hand it over.
exec 3<&0
"$@" <&3 2>"$ERR" 3<&- &
pid=$!
(
  sleep "$TIMEOUT"
  : >"$FIRED"
  kill -TERM "$pid" 2>/dev/null
  sleep 2
  kill -KILL "$pid" 2>/dev/null
) >/dev/null 2>&1 3<&- &
watcher=$!
wait "$pid"
rc=$?
kill "$watcher" 2>/dev/null
wait "$watcher" 2>/dev/null

[ -s "$ERR" ] && cat "$ERR" >&2

if [ -f "$FIRED" ]; then
  refuse 8 "'$CMDLINE' was still running after ${TIMEOUT}s and was stopped; it has no exit code"
fi
if [ "$rc" -ne "$EXPECT" ] && [ "$rc" -gt 128 ]; then
  sig=$((rc - 128))
  name="$(kill -l "$sig" 2>/dev/null || echo unknown)"
  refuse 7 "'$CMDLINE' was killed by signal $sig ($name), or exited $rc itself; there is no code to state"
fi
if [ "$rc" -ne "$EXPECT" ]; then
  refuse 4 "'$CMDLINE' expected $EXPECT, got $rc"
fi
if [ -s "$ERR" ] && [ "$STDERR_OK" -eq 0 ]; then
  refuse 5 "'$CMDLINE' exited $rc as expected but wrote to stderr (above);" \
    "pass --stderr-ok if that is its normal output"
fi
printf "MATCHED: '%s' exited %s, as expected before the run.\n" "$CMDLINE" "$rc"
exit 0
