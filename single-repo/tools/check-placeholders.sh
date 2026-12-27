#!/usr/bin/env bash
#
# check-placeholders.sh - list every <<FILL: ...>> marker still left in the project.
#
# What:  the template marks each value a project must fill in as  <<FILL: ...>>.  This tool lists
#        every remaining marker, so "bootstrapped" is a check, not a feeling.
# Files: tracked files (git ls-files) when inside a git repository, otherwise every file under the
#        current directory except .git/. Binary files (grep -I) are skipped.
# Excluded by default (path globs): */TEMPLATE*.md  TEMPLATE*.md  tools/check-placeholders.sh
#        tools/check-placeholders.test.sh  product-template/* (a superproject's seed for new
#        products, which keeps its markers by design)  .github/workflows/*.example (a pipeline that
#        is staged: its markers are filled when it is turned on, and it is renamed then, so under
#        its real name it is scanned). Paths are relative to the current directory.
# Not a placeholder: the marker FORM mentioned in inline code, `<<FILL: ...>>` with a literal
#        "...", as the rules and docs do when they explain the convention. A named value in inline
#        code, `<<FILL: PROJECT_NAME>>`, is still a placeholder.
#
# Usage:
#   tools/check-placeholders.sh [--count] [--exclude <glob>]...
#     --exclude <glob>  also skip paths matching this glob (repeatable; * matches any characters)
#     --count           print only the count line and the verdict
#     -h, --help        print this usage and exit 0
# Output: file:line: <line> per marker, then  N placeholder(s) in M file(s).
#
# Exit codes: 0 no marker remains, 1 at least one remains, 2 bad usage or nothing to scan (no
#             tracked text file: "0 placeholders" would claim a check that never ran).
# The last line is VERDICT: verified | finding | could not check.

set -uo pipefail

MARKER='<<FILL:'
MENTION='`<<FILL: ...>>`'
COUNT_ONLY=0
# Newline-separated exclude globs (a plain string keeps this portable to bash 3.2).
EXCLUDES='*/TEMPLATE*.md
TEMPLATE*.md
tools/check-placeholders.sh
tools/check-placeholders.test.sh
product-template/*
.github/workflows/*.example'

usage() {
  cat <<'U'
Usage: check-placeholders.sh [--count] [--exclude <glob>]...
  --exclude <glob>  also skip paths matching this glob (repeatable)
  --count           print only the count line and the verdict
  -h, --help        this help
Exit: 0 none remain, 1 some remain, 2 bad usage or nothing to scan.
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

# real_hits <file>: "<line>:<text>" for each line holding a marker once the inline-code mentions
# of the marker form are removed.
real_hits() {
  local line
  grep -nF -- "$MARKER" "$1" | while IFS= read -r line; do
    case "${line//"$MENTION"/}" in *"$MARKER"*) printf '%s\n' "$line" ;; esac
  done
}

TOTAL=0
NFILES=0
SCANNED=0
while IFS= read -r f; do
  [ -n "$f" ] && [ -f "$f" ] || continue
  is_excluded "$f" && continue
  grep -Iq . "$f" 2>/dev/null || continue # skip binary (and empty) files
  SCANNED=$((SCANNED + 1))
  hits="$(real_hits "$f")"
  [ -n "$hits" ] || continue
  n="$(printf '%s\n' "$hits" | wc -l | tr -d ' ')"
  TOTAL=$((TOTAL + n))
  NFILES=$((NFILES + 1))
  if [ "$COUNT_ONLY" -eq 0 ]; then
    printf '%s\n' "$hits" | awk -v f="$f" '{ i = index($0, ":"); print f ":" substr($0, 1, i - 1) ": " substr($0, i + 1) }'
  fi
done < <(list_files)

if [ "$SCANNED" -eq 0 ]; then
  echo "no tracked text file to scan"
  echo "VERDICT: could not check"
  exit 2
fi
echo "$TOTAL placeholder(s) in $NFILES file(s)"
if [ "$TOTAL" -gt 0 ]; then
  echo "VERDICT: finding"
  exit 1
fi
echo "VERDICT: verified"
exit 0
