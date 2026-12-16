#!/usr/bin/env bash
#
# absence-guard.sh - refuse an absence claim measured on a tree that cannot support it.
#
# Run it BEFORE writing "X does not exist", "0 occurrences" or "nothing calls it". A search that
# finds nothing proves nothing about a tree that is behind the base branch: a single commit there
# can add the very thing claimed absent. Any distance above zero refuses - a threshold ("only a few
# commits behind") is the reasoning that produces the wrong claim. A count that matches in another
# tree does not help either: it certifies the search, not which tree it ran in.
#
# Usage:  tools/absence-guard.sh <repo-root> [--base <ref>] [--dirty-ok] ["the claim"]
#
# The base defaults to origin/HEAD when it resolves, else main. On success it prints the
# provenance sentence the claim must carry, so the sentence comes from the check.
#
# Exit codes:
#   rc 0  safe     - the tree is level with or ahead of the base, and clean (or --dirty-ok)
#   rc 2  REFUSED  - cannot measure: not a repository root, no commit yet, or an unknown base
#   rc 4  REFUSED  - the tree is behind the base by one commit or more
#   rc 6  REFUSED  - level with the base but with uncommitted changes (waive with --dirty-ok)

set -uo pipefail

refuse() { # <code> <message words...>
  local code="$1"
  shift
  printf 'REFUSED (rc %s): %s\n' "$code" "$*"
  exit "$code"
}

REPO=""
BASE=""
DIRTY_OK=0
CLAIM=""
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      sed -n '11,14p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    --base)
      [ $# -ge 2 ] || refuse 2 "--base needs a ref"
      BASE="$2"
      shift
      ;;
    --dirty-ok) DIRTY_OK=1 ;;
    -*) refuse 2 "unknown option: $1" ;;
    *)
      if [ -z "$REPO" ]; then REPO="$1"; else CLAIM="$1"; fi
      ;;
  esac
  shift
done
[ -n "$REPO" ] || refuse 2 "name the repository root to measure"
[ -d "$REPO" ] || refuse 2 "$REPO is not a directory"

# `git -C <dir>` walks UP to the nearest repository, so a subdirectory or an empty submodule
# directory would silently answer with its parent's history. Insist on the root itself.
top="$(git -C "$REPO" rev-parse --show-toplevel 2>/dev/null)" \
  || refuse 2 "$REPO is not inside a git repository"
real_top="$(cd "$top" && pwd -P)"
real_repo="$(cd "$REPO" && pwd -P)"
[ "$real_top" = "$real_repo" ] \
  || refuse 2 "$REPO is not a repository root (git resolved it to $top); that would measure the wrong repository"

head="$(git -C "$REPO" rev-parse --verify --quiet HEAD)" || refuse 2 "$REPO has no commit yet"
if [ -z "$BASE" ]; then
  if git -C "$REPO" rev-parse --verify --quiet origin/HEAD >/dev/null; then BASE=origin/HEAD; else BASE=main; fi
fi
git -C "$REPO" rev-parse --verify --quiet "$BASE^{commit}" >/dev/null \
  || refuse 2 "base '$BASE' does not resolve in $REPO"

behind="$(git -C "$REPO" rev-list --count "HEAD..$BASE" 2>/dev/null)" \
  || refuse 2 "cannot read the distance from HEAD to $BASE"
case "$behind" in '' | *[!0-9]*) refuse 2 "unreadable distance '$behind'" ;; esac
if [ "$behind" -gt 0 ]; then
  word=commits
  [ "$behind" -eq 1 ] && word=commit
  refuse 4 "$REPO is $behind $word behind $BASE; update it, then search again"
fi

state="clean"
if [ -n "$(git -C "$REPO" status --porcelain 2>/dev/null)" ]; then
  [ "$DIRTY_OK" -eq 1 ] || refuse 6 "$REPO is level with $BASE but has uncommitted changes; commit them, or pass --dirty-ok"
  state="with uncommitted changes"
fi

short="$(git -C "$REPO" rev-parse --short "$head")"
printf 'Measured at %s in %s, 0 commits behind %s, %s' "$short" "$REPO" "$BASE" "$state"
if [ -n "$CLAIM" ]; then printf ': %s\n' "$CLAIM"; else printf '.\n'; fi
exit 0
