#!/usr/bin/env bash
#
# seat-worktree.sh - one git worktree per concurrent session.
#
# Why: two sessions in one folder share one git index, build output and stash, so one session's
# add, build or discard acts on the other's work. A worktree per session removes that class
# (rule 09-multi-session-work). This tool creates and removes them consistently and never forces.
#
# Usage:
#   seat-worktree.sh create <name> [--base <ref>]   add <parent>/<repo>-<name> on branch work/<name>
#                                                    (base default HEAD); prints the path
#   seat-worktree.sh remove <name> [--abandon]      remove the worktree; delete its branch when merged
#   seat-worktree.sh list                            git worktree list
#   -h, --help                                       this text
#
# A product's worktree stands beside the product, inside the superproject's checkout, so create adds it to
# the superproject's own .git/info/exclude, and remove takes that line out again.
#
# <name> is [a-z0-9-]+. <parent> and <repo> come from the main checkout, so the result is the same
# whichever worktree the tool is run from.
#
# remove refuses (exit 1) when the worktree has uncommitted or untracked changes (--abandon does not
# lift that: commit or discard by path first), or when work/<name> has commits not contained in the
# main checkout's current HEAD. --abandon lifts only the second refusal and keeps the branch.
# Nothing here uses --force.
#
# Exit codes: 0 done, 1 refused, 2 bad usage or not a git repository.

set -uo pipefail

usage() { sed -n '2,/^# Exit codes/p' "$0" | sed 's/^# \{0,1\}//'; }

die_usage() {
  echo "$1" >&2
  exit 2
}

CMD="${1:-}"
case "$CMD" in
  -h | --help)
    usage
    exit 0
    ;;
  "") die_usage "no subcommand (create | remove | list); see --help" ;;
  create | remove | list) shift ;;
  *) die_usage "unknown subcommand: $CMD" ;;
esac

git rev-parse --show-toplevel >/dev/null 2>&1 || die_usage "not in a git repository"

# The main checkout, from the git common directory: <main>/.git for an ordinary repository, and
# for a submodule <root>/.git/modules/<name>, whose core.worktree names the product's checkout. The
# first entry of `git worktree list` is that directory itself inside a submodule, not a checkout.
COMMON="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" \
  || die_usage "cannot read the git directory"
WT="$(git --git-dir="$COMMON" config core.worktree 2>/dev/null)"
if [ -n "$WT" ]; then
  MAIN="$(cd "$COMMON" && cd "$WT" 2>/dev/null && pwd -P)"
else
  case "$COMMON" in */.git) MAIN="${COMMON%/.git}" ;; *) MAIN="" ;; esac
fi
[ -n "$MAIN" ] || die_usage "cannot find the main checkout"

if [ "$CMD" = "list" ]; then
  [ $# -eq 0 ] || die_usage "list takes no arguments"
  git worktree list
  exit 0
fi

NAME="${1:-}"
[ -n "$NAME" ] || die_usage "$CMD needs a name"
shift
case "$NAME" in
  -*) die_usage "unknown option: $NAME" ;;
esac
if ! printf '%s' "$NAME" | grep -Eq '^[a-z0-9-]+$'; then
  die_usage "bad name '$NAME': use only a-z, 0-9 and -"
fi

BASE="HEAD" ABANDON=0
while [ $# -gt 0 ]; do
  case "$1" in
    --base)
      [ "$CMD" = "create" ] || die_usage "--base only applies to create"
      [ $# -ge 2 ] || die_usage "--base needs a ref"
      BASE="$2"
      shift 2
      ;;
    --abandon)
      [ "$CMD" = "remove" ] || die_usage "--abandon only applies to remove"
      ABANDON=1
      shift
      ;;
    *) die_usage "unknown option: $1" ;;
  esac
done

BRANCH="work/$NAME"
TREE="$(dirname "$MAIN")/$(basename "$MAIN")-$NAME"

# For a product: the superproject's exclude file and the line that names this worktree there.
EXCLUDE="" LINE=""
SUPER="$(git -C "$MAIN" rev-parse --show-superproject-working-tree 2>/dev/null)"
if [ -n "$SUPER" ]; then
  EXCLUDE="$(git -C "$SUPER" rev-parse --path-format=absolute --git-common-dir)/info/exclude"
  LINE="/${TREE#"$SUPER"/}/"
fi

if [ "$CMD" = "create" ]; then
  if git -C "$MAIN" show-ref --verify --quiet "refs/heads/$BRANCH"; then
    echo "refused: branch $BRANCH already exists" >&2
    exit 1
  fi
  if [ -e "$TREE" ]; then
    echo "refused: $TREE already exists" >&2
    exit 1
  fi
  if ! git -C "$MAIN" worktree add "$TREE" -b "$BRANCH" "$BASE" >/dev/null 2>&1; then
    echo "git worktree add failed (is '$BASE' a valid ref?)" >&2
    exit 1
  fi
  if [ -n "$EXCLUDE" ] && ! grep -qxF -- "$LINE" "$EXCLUDE" 2>/dev/null; then
    mkdir -p "$(dirname "$EXCLUDE")"
    # A last line with no newline of its own must not be joined to this one.
    [ -z "$(tail -c 1 "$EXCLUDE" 2>/dev/null)" ] || printf '\n' >>"$EXCLUDE"
    printf '%s\n' "$LINE" >>"$EXCLUDE"
  fi
  echo "$TREE"
  exit 0
fi

# --- remove ---
if ! git -C "$MAIN" worktree list --porcelain | grep -Fxq "worktree $TREE"; then
  echo "refused: no worktree at $TREE" >&2
  exit 1
fi
if [ -n "$(git -C "$TREE" status --porcelain 2>/dev/null)" ]; then
  echo "refused: $TREE has uncommitted or untracked changes; commit or discard them by path first" >&2
  exit 1
fi

MERGED=1
if ! git -C "$MAIN" merge-base --is-ancestor "$BRANCH" HEAD 2>/dev/null; then MERGED=0; fi
if [ "$MERGED" -eq 0 ] && [ "$ABANDON" -eq 0 ]; then
  echo "refused: $BRANCH has commits not in the main checkout's current branch; merge it, or use --abandon" >&2
  exit 1
fi

if ! git -C "$MAIN" worktree remove "$TREE"; then
  echo "git worktree remove failed; nothing forced" >&2
  exit 1
fi
if [ -n "$EXCLUDE" ] && grep -qxF -- "$LINE" "$EXCLUDE" 2>/dev/null; then
  grep -vxF -- "$LINE" "$EXCLUDE" >"$EXCLUDE.tmp.$$"
  mv "$EXCLUDE.tmp.$$" "$EXCLUDE"
fi
echo "removed worktree $TREE"
if [ "$MERGED" -eq 1 ]; then
  git -C "$MAIN" branch -d "$BRANCH" >/dev/null 2>&1 && echo "deleted branch $BRANCH (merged)"
else
  echo "kept branch $BRANCH (unmerged; abandoned worktree only)"
fi
exit 0
