#!/usr/bin/env bash
#
# work-status.sh - who holds what, where each branch stands, and the newest report, read-only.
#
# Why: every worker's state must be readable from outside (rule 08), and reading it by hand - the
# registry, then each lock, then each branch - is a habit that lapses. This prints the lot in one
# go and never writes anything, so any session, or a person, may run it at any time.
#
# Usage:  tools/work-status.sh [-h|--help]
#
# Prints, from the workspace root (tools/workspace-root.sh, so a linked worktree or a product sees
# the one shared ledger):
#   prompts  each entry of .cursor/ledger/prompts.md with its status line and owner
#   locks    each lock under .cursor/ledger/locks/ with its prompt, path and heartbeat
#   branches the last commit of each local branch of the current repository, newest first:
#            short sha, committer date as an ISO-8601 UTC instant, branch, subject
#   report   the newest file under any .cursor/ledger/<prompt>/outputs/, with its modified time
# A section with nothing in it says "none".
#
# Exit codes: 0 printed; 2 bad usage, not in a git repository, or tools/workspace-root.sh missing.
# The last line is a VERDICT: verified (printed) or could not check.

set -uo pipefail

verdict_fail() {
  printf 'work-status: %s\n' "$1" >&2
  echo "VERDICT: could not check"
  exit 2
}

case "$#:${1:-}" in
  0:) ;;
  1:-h | 1:--help)
    sed -n '3,/^# The last line/p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
    ;;
  *) verdict_fail "unknown argument: $1 (see --help)" ;;
esac

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ -f "$HERE/workspace-root.sh" ] || verdict_fail "tools/workspace-root.sh is missing"
# shellcheck source=/dev/null
. "$HERE/workspace-root.sh"
ROOT="$(workspace_root "$PWD")" || verdict_fail "not in a git repository"
L="$ROOT/.cursor/ledger"

# iso_epoch <seconds>: the instant as ISO-8601 UTC (GNU date, then BSD date), or the input as is.
iso_epoch() {
  case "$1" in '' | *[!0-9]*)
    printf '%s\n' "${1:-unknown}"
    return
    ;;
  esac
  date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ
}
# meta_field <key> <file>: the value of the first "key: value" line.
meta_field() { awk -v k="$1:" '$1 == k { sub(/^[^ ]+ /, ""); print; exit }' "$2" 2>/dev/null; }

echo "work-status: workspace root $ROOT"

# Prompts: each "- [id] ..." entry line, then its indented owner line.
if [ -f "$L/prompts.md" ]; then
  P="$(awk '
    function flush() { if (e != "") print "  " e "  owner: " (o == "" ? "unknown" : o) }
    /^- \[[^]]+\]/ { flush(); e = substr($0, 3); o = ""; next }
    e != "" && /^[[:space:]]+owner:/ { sub(/^[[:space:]]+owner:[[:space:]]*/, ""); o = $0 }
    END { flush() }' "$L/prompts.md")"
else
  P=""
fi
if [ -n "$P" ]; then
  echo "prompts (.cursor/ledger/prompts.md):"
  printf '%s\n' "$P"
else echo "prompts: none"; fi

# Locks: one line per lock directory with a meta file.
K=""
for meta in "$L"/locks/*/meta; do
  [ -f "$meta" ] || continue
  line="  $(basename "$(dirname "$meta")") prompt: $(meta_field prompt "$meta")"
  path="$(meta_field path "$meta")"
  [ -z "$path" ] || line="$line path: $path"
  line="$line heartbeat: $(iso_epoch "$(meta_field heartbeat "$meta")")"
  K="$K$line
"
done
if [ -n "$K" ]; then
  echo "locks (.cursor/ledger/locks/):"
  printf '%s' "$K"
else echo "locks: none"; fi

# Branches of the repository this was run in (a product's own, inside a product).
TOP="$(env -u GIT_DIR -u GIT_WORK_TREE git rev-parse --show-toplevel 2>/dev/null)" \
  || verdict_fail "cannot read the repository at $PWD"
FMT='  %(objectname:short) %(committerdate:format-local:%Y-%m-%dT%H:%M:%SZ)'
FMT="$FMT %(refname:short) %(subject)"
B="$(env -u GIT_DIR -u GIT_WORK_TREE TZ=UTC git -C "$TOP" for-each-ref refs/heads \
  --sort=-committerdate --format="$FMT")"
if [ -n "$B" ]; then
  echo "branches in $TOP (newest first):"
  printf '%s\n' "$B"
else echo "branches: none"; fi

# The newest report under any prompt's outputs/.
NEWEST=""
if [ -d "$L" ]; then
  while IFS= read -r f; do
    if [ -z "$NEWEST" ] || [ "$f" -nt "$NEWEST" ]; then NEWEST="$f"; fi
  done <<<"$(find "$L" -path '*/outputs/*' -type f 2>/dev/null)"
fi
if [ -n "$NEWEST" ]; then
  echo "report: ${NEWEST#"$ROOT"/} modified $(date -u -r "$NEWEST" +%Y-%m-%dT%H:%M:%SZ)"
else echo "report: none"; fi

echo "VERDICT: verified"
exit 0
