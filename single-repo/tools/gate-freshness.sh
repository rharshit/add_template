#!/usr/bin/env bash
#
# gate-freshness.sh - count the artefacts a gate run actually wrote, or refuse to give a number.
#
# "The run produced 42 reports" is often read from a folder that still holds the last run's files.
# This tool counts only files newer than a stamp written before the run, and prints the stale and
# total counts beside it, because fresh=0 means two opposite things: total=0 is a broken
# instrument (wrong folder, wrong pattern, the run never started), total>0 is a run that wrote
# nothing. Two refusals keep the number honest:
#
#   - no file matches the pattern at all: refused unless --allow-empty says that is expected;
#   - a control stamp one hour in the FUTURE must select nothing. If it selects anything, a clock
#     or a file date is wrong and every comparison is suspect in the flattering direction.
#
# The reference is a stamp FILE compared with `find -newer`, never `date +%s` or `-newermt @epoch`:
# an integer stamp truncates toward counting older files as new, and BSD find rejects @epoch.
#
# Usage:  tools/gate-freshness.sh --begin <stamp-file>              # before the run
#         tools/gate-freshness.sh --count <stamp-file> <dir> <name-pattern> [--allow-empty]
#
# Exit codes:
#   rc 0  counted  - prints "fresh=<n> stale=<n> total=<n>"
#   rc 2  REFUSED  - bad usage, or the stamp or the folder does not exist
#   rc 3  REFUSED  - the future-stamp control selected a file: dates cannot be trusted
#   rc 4  REFUSED  - the pattern matched no file at all (pass --allow-empty if that is expected)

set -uo pipefail

refuse() { # <code> <message words...>
  local code="$1"
  shift
  printf 'REFUSED (rc %s): %s\n' "$code" "$*"
  exit "$code"
}

# future_stamp <file>: set <file>'s modification time one hour ahead (BSD or GNU date).
future_stamp() {
  local t ts
  t=$(($(date +%s) + 3600))
  ts="$(date -r "$t" +%Y%m%d%H%M.%S 2>/dev/null || date -d "@$t" +%Y%m%d%H%M.%S 2>/dev/null)" \
    || return 1
  touch -t "$ts" "$1"
}

count() { find "$1" -type f -name "$2" "${@:3}" 2>/dev/null | wc -l | tr -d ' '; }

case "${1:-}" in
  -h | --help)
    sed -n '18,19p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
    ;;
  --begin)
    [ $# -eq 2 ] || refuse 2 "usage: --begin <stamp-file>"
    mkdir -p "$(dirname "$2")" || refuse 2 "cannot create the folder for $2"
    : >"$2" || refuse 2 "cannot write $2"
    printf '%s\n' "$2"
    exit 0
    ;;
  --count) ;;
  *) refuse 2 "say --begin <stamp-file> or --count <stamp-file> <dir> <name-pattern>" ;;
esac

shift
ALLOW_EMPTY=0
ARGS=()
for a in "$@"; do
  if [ "$a" = --allow-empty ]; then ALLOW_EMPTY=1; else ARGS+=("$a"); fi
done
[ "${#ARGS[@]}" -eq 3 ] || refuse 2 "usage: --count <stamp-file> <dir> <name-pattern> [--allow-empty]"
STAMP="${ARGS[0]}"
DIR="${ARGS[1]}"
PATTERN="${ARGS[2]}"
[ -f "$STAMP" ] || refuse 2 "stamp $STAMP does not exist; write it with --begin before the run"
[ -d "$DIR" ] || refuse 2 "folder $DIR does not exist"

W="$(mktemp -d "${TMPDIR:-/tmp}/gate-freshness.XXXXXX")" || refuse 2 "cannot create a scratch directory"
trap 'rm -rf "$W"' EXIT
future_stamp "$W/future" || refuse 2 "cannot date a control stamp with this system's date"
ahead="$(count "$DIR" "$PATTERN" -newer "$W/future")"
[ "$ahead" -eq 0 ] \
  || refuse 3 "$ahead file(s) under $DIR are dated more than an hour ahead; a clock or a file date is wrong"

total="$(count "$DIR" "$PATTERN")"
fresh="$(count "$DIR" "$PATTERN" -newer "$STAMP")"
if [ "$total" -eq 0 ] && [ "$ALLOW_EMPTY" -eq 0 ]; then
  refuse 4 "no file under $DIR matches '$PATTERN': the wrong folder, the wrong pattern, or the run never started"
fi
printf 'fresh=%s stale=%s total=%s\n' "$fresh" "$((total - fresh))" "$total"
exit 0
