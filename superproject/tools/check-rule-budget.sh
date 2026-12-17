#!/usr/bin/env bash
#
# check-rule-budget.sh - measure the always-on rules and warn when they outgrow their budget.
#
# What:  sums the bytes of every .cursor/rules/*.mdc whose frontmatter (the block between the
#        first line '---' and the next '---') holds  alwaysApply: true , prints each such file
#        and the total, and reports a finding when the total is above BUDGET_BYTES.
# Why:   an always-on rule is read at the start of every session, so every byte of it is paid on
#        every task, and rules only ever grow. Nothing else measures them; this makes the size a
#        number that is checked, so trimming happens before the rules crowd out the work.
#
# Usage:
#   tools/check-rule-budget.sh [--conf <file>] [--rules <dir>]
#     --conf <file>  settings file (default: check-rule-budget.conf beside this script; when that
#                    file is absent the default budget is used)
#     --rules <dir>  rules folder (default: .cursor/rules in the folder above this script)
#     -h, --help     print this usage and exit 0
#
# Settings (KEY=value lines, read with grep/sed and never sourced):
#   BUDGET_BYTES   the most bytes the always-on rules may total (default 200000)
#
# Exit codes: 0 at or under the budget, 1 above it, 2 could not check (bad usage, a named conf
#             that does not exist, a budget that is not a whole number, or no .mdc file to read).
# The last line is VERDICT: verified | finding | could not check.

set -uo pipefail

DEFAULT_BUDGET=200000

could_not_check() {
  printf 'check-rule-budget: %s\n' "$1" >&2
  echo "VERDICT: could not check"
  exit 2
}

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF=""
RULES="$HERE/../.cursor/rules"
while [ $# -gt 0 ]; do
  case "$1" in
    --conf | --rules)
      [ $# -ge 2 ] && [ -n "$2" ] || could_not_check "$1 needs a value"
      if [ "$1" = --conf ]; then CONF="$2"; else RULES="$2"; fi
      shift 2
      ;;
    -h | --help)
      sed -n '3,/^# The last line/p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) could_not_check "unknown argument: $1" ;;
  esac
done

if [ -n "$CONF" ]; then
  [ -f "$CONF" ] || could_not_check "config file not found: $CONF"
else
  CONF="$HERE/check-rule-budget.conf"
fi

# The last BUDGET_BYTES= line, with spaces, quotes and a trailing comment stripped.
BUDGET="$DEFAULT_BUDGET"
if [ -f "$CONF" ]; then
  line="$(grep -E '^[[:space:]]*BUDGET_BYTES[[:space:]]*=' "$CONF" | tail -n 1)"
  if [ -n "$line" ]; then
    BUDGET="$(sed -E 's/^[^=]*=//; s/[[:space:]]*#.*$//; s/^[[:space:]]+//; s/[[:space:]]+$//;
      s/^["'"'"']//; s/["'"'"']$//' <<<"$line")"
  fi
fi
case "$BUDGET" in
  '' | *[!0-9]*) could_not_check "BUDGET_BYTES in $CONF must be a whole number (got: $BUDGET)" ;;
esac

[ -d "$RULES" ] || could_not_check "no rules folder: $RULES"
FILES=()
while IFS= read -r f; do FILES+=("$f"); done < <(find "$RULES" -maxdepth 1 -type f -name '*.mdc' \
  | LC_ALL=C sort)
[ "${#FILES[@]}" -gt 0 ] || could_not_check "no .mdc file in $RULES: nothing to measure"

# always_on <file>: true when the frontmatter holds alwaysApply: true. A file whose frontmatter
# never closes has none. (An exit in a rule still runs END, hence the closed flag.)
always_on() {
  awk '
    NR == 1 { if ($0 != "---") { closed = 1; exit 1 } next }
    $0 == "---" { closed = 1; exit found ? 0 : 1 }
    /^alwaysApply:[[:space:]]*true[[:space:]]*$/ { found = 1 }
    END { if (!closed) exit 1 }
  ' "$1"
}

TOTAL=0
COUNT=0
echo "check-rule-budget: always-on rules in $RULES"
for f in "${FILES[@]}"; do
  always_on "$f" || continue
  bytes="$(wc -c <"$f" | tr -d ' ')"
  printf '%8d  %s\n' "$bytes" "$(basename "$f")"
  TOTAL=$((TOTAL + bytes))
  COUNT=$((COUNT + 1))
done
noun="rules"
[ "$COUNT" -eq 1 ] && noun="rule"
echo "total: $TOTAL bytes in $COUNT always-on $noun; budget $BUDGET bytes"

if [ "$TOTAL" -gt "$BUDGET" ]; then
  echo "check-rule-budget: over by $((TOTAL - BUDGET)) bytes - trim or scope an always-on rule" >&2
  echo "VERDICT: finding"
  exit 1
fi
echo "VERDICT: verified"
exit 0
