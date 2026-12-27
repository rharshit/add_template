#!/usr/bin/env bash
#
# audit.sh - run the project's scheduled dependency audit commands and summarise them.
#
# Why: a dependency that was clean when it was added can become vulnerable or change licence
# later, so a scheduled job re-runs the scanners (rule 14-security-and-secrets, rule 15). This is
# the skeleton: the checks themselves live in audit.conf, one line each, so the script never
# changes per ecosystem.
#
# Usage:  audit.sh [--conf <file>] [--require-tools]   (default conf: audit.conf beside this script)
#   --require-tools  a scanner that is not installed is a FINDING, not a skip (what CI passes)
#   -h, --help       this text
#
# Conf lines:  <name>: <command line>      (# comments and blank lines ignored)
#
# For each active line: when the command's first word is not on PATH, print
# "skipped <name> (<cmd> not installed)", or with --require-tools
# "FINDING <name> (<cmd> not installed, --require-tools)"; otherwise run it through sh -c and print
# "ok <name>" or "FINDING <name> (exit <rc>)" followed by the last 20 lines of its output.
#
# A scanner that did not run did not scan: a security check that reports nothing because it never
# ran looks exactly like a clean tree. So a skip is never a pass (the gate's contract).
#
# Exit codes: 0 every check ran and was clean, 1 at least one FINDING, 2 bad usage or nothing to
# check (no conf, no active line), 3 incomplete - no FINDING, but a scanner was skipped because it
# is not installed. A finding outranks incomplete. Last line: VERDICT: verified | finding |
# could not check | incomplete.

set -uo pipefail

usage() { sed -n '2,/^# could not check | incomplete/p' "$0" | sed 's/^# \{0,1\}//'; }

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF="$HERE/audit.conf"
REQUIRE_TOOLS=0
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --require-tools)
      REQUIRE_TOOLS=1
      shift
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

# first_word <command line>: its own word, past any VAR=value settings, read as sh reads it: quotes, an
# escape, and a $( ) or a group hold their spaces.
first_word() {
  local s="$1" word="" quote="" depth=0 c i
  for ((i = 0; i < ${#s}; i++)); do
    c="${s:i:1}"
    if [ "$c" = "\\" ] && [ "$quote" != "'" ]; then
      word="$word${s:i:2}"
      i=$((i + 1))
      continue
    fi
    case "$quote$c" in
      "''" | '""') quote="" ;;
      [\'\"]?) ;;
      \' | \") quote="$c" ;;
      "(") depth=$((depth + 1)) ;;
      ")") depth=$((depth - 1)) ;;
      [[:blank:]])
        if [ "$depth" -eq 0 ]; then
          case "$word" in "" | [A-Za-z_]*=*) word="" && continue ;; *) break ;; esac
        fi
        ;;
    esac
    word="$word$c"
  done
  case "$word" in [A-Za-z_]*=*) ;; *) printf '%s\n' "$word" ;; esac
}

while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in "" | "#"*) continue ;; esac
  case "$line" in *:*) ;; *) continue ;; esac
  name="${line%%:*}"
  cmd="${line#*:}"
  cmd="${cmd# }"
  [ -n "$name" ] && [ -n "$cmd" ] || continue
  first="$(first_word "$cmd")"
  if [ -z "$first" ] || ! command -v "$first" >/dev/null 2>&1; then
    if [ "$REQUIRE_TOOLS" -eq 1 ]; then
      echo "FINDING $name (${first:-?} not installed, --require-tools)"
      FINDINGS=$((FINDINGS + 1))
    else
      echo "skipped $name (${first:-?} not installed)"
      SKIPPED=$((SKIPPED + 1))
    fi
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
if [ "$SKIPPED" -gt 0 ]; then
  echo "VERDICT: incomplete"
  exit 3
fi
if [ "$RAN" -eq 0 ]; then
  echo "VERDICT: could not check"
  exit 2
fi
echo "VERDICT: verified"
exit 0
