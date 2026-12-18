#!/usr/bin/env bash
#
# tool-check.sh - check that this machine has the tools the project needs.
#
# What:  reads tool-check.conf (one tool per line) and prints one row per tool: status, the command
#        found, its first --version line (cut to 60 characters) and the purpose.
# Why:   run it at the start of a session so a missing tool shows up before a script fails halfway.
#
# Conf line:  <mandatory|optional> <command>[|<alt-command>...] <purpose words...>
#             '#' comments and blank lines are ignored. The first alternative on PATH is used.
#
# Usage:
#   tools/tool-check.sh [--conf <file>] [--quiet]
#     --conf <file>  use this conf instead of tool-check.conf beside the script
#     --quiet        print only problem rows and the verdict
#     -h, --help     print this usage and exit 0
#
# Exit codes: 0 every mandatory tool found (a missing optional tool is only a warning row),
#             1 a mandatory tool is missing, 2 bad usage, the conf is missing or unreadable, or
#             it lists no tool (a check that looked at nothing has verified nothing).
# The last line is VERDICT: verified | finding | could not check.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF="$HERE/tool-check.conf"
QUIET=0

usage() {
  cat <<'U'
Usage: tool-check.sh [--conf <file>] [--quiet]
  --conf <file>  conf file (default: tool-check.conf beside the script)
  --quiet        print only problem rows and the verdict
  -h, --help     this help
Conf line: <mandatory|optional> <command>[|<alt-command>...] <purpose words...>
Exit: 0 verified, 1 a mandatory tool missing, 2 could not check.
U
}

could_not_check() {
  echo "tool-check: $1" >&2
  echo "VERDICT: could not check"
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --quiet)
      QUIET=1
      shift
      ;;
    --conf)
      [ $# -ge 2 ] || {
        echo "tool-check: --conf needs a file" >&2
        echo "VERDICT: could not check"
        exit 2
      }
      CONF="$2"
      shift 2
      ;;
    *)
      echo "tool-check: unknown option: $1" >&2
      echo "VERDICT: could not check"
      exit 2
      ;;
  esac
done

[ -f "$CONF" ] && [ -r "$CONF" ] || could_not_check "conf not found or not readable: $CONF"

MISSING_MANDATORY=0
LISTED=0

# row <status> <command> <version> <purpose> <is-problem 0|1>
row() {
  if [ "$QUIET" -eq 1 ] && [ "$5" -eq 0 ]; then return 0; fi
  printf '%-17s %-14s %-60s %s\n' "$1" "$2" "$3" "$4"
}

while read -r level cmds purpose || [ -n "$level" ]; do
  case "$level" in '' | '#'*) continue ;; esac
  case "$level" in
    mandatory | optional) ;;
    *) could_not_check "unknown level '$level' in $CONF (use mandatory or optional)" ;;
  esac
  [ -n "${cmds:-}" ] || could_not_check "no command after '$level' in $CONF"
  LISTED=$((LISTED + 1))

  found=""
  alts="${cmds//|/ }"
  for c in $alts; do
    if command -v "$c" >/dev/null 2>&1; then
      found="$c"
      break
    fi
  done

  if [ -n "$found" ]; then
    # Never fail on --version: some tools lack it, some exit non-zero.
    ver="$("$found" --version </dev/null 2>&1 | head -n 1 | cut -c1-60)" || true
    row "ok" "$found" "${ver:-}" "${purpose:-}" 0
  elif [ "$level" = "mandatory" ]; then
    MISSING_MANDATORY=$((MISSING_MANDATORY + 1))
    row "MISSING" "${cmds}" "" "${purpose:-}" 1
  else
    row "missing-optional" "${cmds}" "" "${purpose:-}" 1
  fi
done <"$CONF"

[ "$LISTED" -gt 0 ] || could_not_check "no tool listed in $CONF"
if [ "$MISSING_MANDATORY" -gt 0 ]; then
  echo "$MISSING_MANDATORY mandatory tool(s) missing"
  echo "VERDICT: finding"
  exit 1
fi
echo "VERDICT: verified"
exit 0
