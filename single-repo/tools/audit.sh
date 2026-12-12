#!/usr/bin/env bash
#
# audit.sh - run the project's scheduled dependency audit commands and summarise them.
#
# Why: a dependency that was clean when it was added can become vulnerable or change licence
# later, so a scheduled job re-runs the scanners (rule 14-security-and-secrets, rule 15). This is
# the skeleton: the checks themselves live in audit.conf, one line each, so the script never
# changes per ecosystem.
#
# Usage:  audit.sh [--conf <file>]        (default conf: audit.conf beside this script)
#   -h, --help   this text
#
# Conf lines:  <name>: <command line>      (# comments and blank lines ignored)
#
# For each active line: when the command's first word is not on PATH, print
# "skipped <name> (<cmd> not installed)"; otherwise run it through sh -c and print "ok <name>" or
# "FINDING <name> (exit <rc>)" followed by the last 20 lines of its output.
#
# Exit codes: 0 every check that ran was clean, 1 at least one FINDING, 2 nothing could run (no
# active line, or every command missing) or bad usage. Last line: VERDICT: verified | finding |
# could not check.

set -uo pipefail

usage() { sed -n '2,/^# could not check/p' "$0" | sed 's/^# \{0,1\}//'; }

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF="$HERE/audit.conf"
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --conf)
      [ $# -ge 2 ] || {
        echo "--conf needs a file" >&2
        echo "VERDICT: could not check"
        exit 2
      }
      CONF="$2"
      shift 2
      ;;
    *)
      echo "unknown option: $1" >&2
      echo "VERDICT: could not check"
      exit 2
      ;;
  esac
done

if [ ! -f "$CONF" ]; then
  echo "conf not found: $CONF" >&2
  echo "VERDICT: could not check"
  exit 2
fi

RAN=0 FINDINGS=0 SKIPPED=0
OUTF="$(mktemp "${TMPDIR:-/tmp}/audit.XXXXXX")" || {
  echo "cannot create a temp file" >&2
  echo "VERDICT: could not check"
  exit 2
}
trap 'rm -f "$OUTF"' EXIT

while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in "" | "#"*) continue ;; esac
  case "$line" in *:*) ;; *) continue ;; esac
  name="${line%%:*}"
  cmd="${line#*:}"
  cmd="${cmd# }"
  [ -n "$name" ] && [ -n "$cmd" ] || continue
  # First word of the command, ignoring leading VAR=value assignments.
  first=""
  for w in $cmd; do
    case "$w" in *=*) continue ;; esac
    first="$w"
    break
  done
  if [ -z "$first" ] || ! command -v "$first" >/dev/null 2>&1; then
    echo "skipped $name (${first:-?} not installed)"
    SKIPPED=$((SKIPPED + 1))
    continue
  fi
  RAN=$((RAN + 1))
  sh -c "$cmd" >"$OUTF" 2>&1
  rc=$?
  if [ "$rc" -eq 0 ]; then
    echo "ok $name"
  else
    echo "FINDING $name (exit $rc)"
    tail -n 20 "$OUTF" | sed 's/^/    /'
    FINDINGS=$((FINDINGS + 1))
  fi
done <"$CONF"

echo "ran $RAN, skipped $SKIPPED, findings $FINDINGS"
if [ "$FINDINGS" -gt 0 ]; then
  echo "VERDICT: finding"
  exit 1
fi
if [ "$RAN" -eq 0 ]; then
  echo "VERDICT: could not check"
  exit 2
fi
echo "VERDICT: verified"
exit 0
