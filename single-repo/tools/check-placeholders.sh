#!/usr/bin/env bash
#
# check-placeholders.sh - list every <<FILL: ...>> marker still left in the project.
#
# What:  the template marks each value a project must fill in as  <<FILL: ...>>.  This tool lists
#        every remaining marker, so "bootstrapped" is a check, not a feeling.
# Files: tracked files (git ls-files) when inside a git repository, otherwise every file under the
#        current directory except .git/. Binary files (grep -I) are skipped.
# Excluded by default (path globs): */TEMPLATE*.md  TEMPLATE*.md  tools/check-placeholders.sh
#        tools/check-placeholders.test.sh. Paths are relative to the current directory.
#
# Usage:
#   tools/check-placeholders.sh [--count] [--exclude <glob>]...
#     --exclude <glob>  also skip paths matching this glob (repeatable; * matches any characters)
#     --count           print only the count line and the verdict
#     -h, --help        print this usage and exit 0
# Output: file:line: <line> per marker, then  N placeholder(s) in M file(s).
#
# Exit codes: 0 no marker remains, 1 at least one remains, 2 bad usage.
# The last line is VERDICT: verified | finding | could not check.

set -uo pipefail

MARKER='<<FILL:'
COUNT_ONLY=0
# Newline-separated exclude globs (a plain string keeps this portable to bash 3.2).
EXCLUDES='*/TEMPLATE*.md
TEMPLATE*.md
tools/check-placeholders.sh
tools/check-placeholders.test.sh'

usage() {
  cat <<'U'
Usage: check-placeholders.sh [--count] [--exclude <glob>]...
  --exclude <glob>  also skip paths matching this glob (repeatable)
  --count           print only the count line and the verdict
  -h, --help        this help
Exit: 0 none remain, 1 some remain, 2 bad usage.
U
}

bad_usage() {
  echo "check-placeholders: $1" >&2
  echo "VERDICT: could not check"
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --count)
      COUNT_ONLY=1
      shift
      ;;
    --exclude)
      [ $# -ge 2 ] || bad_usage "--exclude needs a glob"
      EXCLUDES="$EXCLUDES
$2"
      shift 2
      ;;
    *) bad_usage "unknown option: $1" ;;
  esac
done

# is_excluded <path>: true when the path matches any exclude glob.
is_excluded() {
  local p="$1" glob
  while IFS= read -r glob; do
    [ -n "$glob" ] || continue
    # shellcheck disable=SC2254  # the glob is meant to be a pattern, not a literal
    case "$p" in $glob) return 0 ;; esac
  done <<EOF_GLOBS
$EXCLUDES
EOF_GLOBS
  return 1
}

# list_files: one path per line, relative to the current directory.
list_files() {
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git ls-files
  else
    find . -type f -not -path './.git/*' | sed 's|^\./||' | sort
  fi
}

TOTAL=0
NFILES=0
while IFS= read -r f; do
  [ -n "$f" ] && [ -f "$f" ] || continue
  is_excluded "$f" && continue
  grep -Iq . "$f" 2>/dev/null || continue # skip binary (and empty) files
  hits="$(grep -nF -- "$MARKER" "$f" || true)"
  [ -n "$hits" ] || continue
  n="$(printf '%s\n' "$hits" | wc -l | tr -d ' ')"
  TOTAL=$((TOTAL + n))
  NFILES=$((NFILES + 1))
  if [ "$COUNT_ONLY" -eq 0 ]; then
    printf '%s\n' "$hits" | awk -v f="$f" '{ i = index($0, ":"); print f ":" substr($0, 1, i - 1) ": " substr($0, i + 1) }'
  fi
done < <(list_files)

echo "$TOTAL placeholder(s) in $NFILES file(s)"
if [ "$TOTAL" -gt 0 ]; then
  echo "VERDICT: finding"
  exit 1
fi
echo "VERDICT: verified"
exit 0
