#!/usr/bin/env bash
#
# check-portable-paths.sh - executed configuration must not hold absolute home-directory paths.
#
# What:  scans configuration that is executed (hook configs, MCP configs, git hooks, CI workflows)
#        for /Users/<name>/, /home/<name>/ and C:\Users\ or C:/Users/ (any drive-letter case).
# Why:   a tool, or a person, that writes /Users/<name>/... into a committed hook config breaks
#        every other clone. Use a variable such as ${CLAUDE_PROJECT_DIR} or a relative path.
#
# Usage:
#   tools/check-portable-paths.sh [files...]
#     With no files, scans (relative to the git top level, skipping any that do not exist):
#       .claude/settings.json  .cursor/hooks.json  .cursor/mcp.json  .mcp.json
#       every file under .githooks/  and  .github/workflows/
#     -h, --help   print this usage and exit 0
#   A line containing the marker  portable-paths: allow  is exempt.
#   Findings print as  file:line: <line>.
#
# Exit codes: 0 verified, 1 a finding, 2 could not check: no default file exists (nothing was
#             scanned), bad usage, a file argument that does not exist, or no file arguments
#             outside a git repository.
# The last line is VERDICT: verified | finding | could not check.

set -uo pipefail

usage() {
  cat <<'U'
Usage: check-portable-paths.sh [files...]
  With no files, scans the executed config under the git top level (.claude/settings.json,
  .cursor/hooks.json, .cursor/mcp.json, .mcp.json, .githooks/*, .github/workflows/*).
  A line containing "portable-paths: allow" is exempt.
Exit: 0 verified, 1 finding, 2 could not check.
U
}

could_not_check() {
  echo "check-portable-paths: $1" >&2
  echo "VERDICT: could not check"
  exit 2
}

FILES=()
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --)
      shift
      while [ $# -gt 0 ]; do
        FILES+=("$1")
        shift
      done
      ;;
    -*) could_not_check "unknown option: $1" ;;
    *)
      FILES+=("$1")
      shift
      ;;
  esac
done

TOP=""
if [ "${#FILES[@]}" -eq 0 ]; then
  TOP="$(git rev-parse --show-toplevel 2>/dev/null)" || could_not_check "not inside a git repository and no files given"
  for f in .claude/settings.json .cursor/hooks.json .cursor/mcp.json .mcp.json; do
    [ -f "$TOP/$f" ] && FILES+=("$TOP/$f")
  done
  for d in .githooks .github/workflows; do
    [ -d "$TOP/$d" ] || continue
    while IFS= read -r f; do FILES+=("$f"); done < <(find "$TOP/$d" -type f | sort)
  done
  if [ "${#FILES[@]}" -eq 0 ]; then
    echo "no executed config found"
    echo "VERDICT: could not check"
    exit 2
  fi
else
  for f in "${FILES[@]}"; do
    [ -f "$f" ] || could_not_check "no such file: $f"
  done
fi

# One home-directory shape per alternative: /Users/<name>/, /home/<name>/, C:\Users\, C:/Users/.
PATTERN='/Users/[^/[:space:]"]+/|/home/[^/[:space:]"]+/|[Cc]:[\\/]+Users[\\/]'

FOUND=0
for f in "${FILES[@]}"; do
  # Show default-scan files relative to the top level so the output is the same from any directory.
  shown="$f"
  [ -n "$TOP" ] && shown="${f#"$TOP"/}"
  hits="$(grep -nE -- "$PATTERN" "$f" | grep -v 'portable-paths: allow' || true)"
  [ -n "$hits" ] || continue
  FOUND=1
  printf '%s\n' "$hits" | awk -v f="$shown" '{ i = index($0, ":"); print f ":" substr($0, 1, i - 1) ": " substr($0, i + 1) }'
done

if [ "$FOUND" -eq 1 ]; then
  echo "VERDICT: finding"
  exit 1
fi
echo "VERDICT: verified"
exit 0
