#!/usr/bin/env bash
#
# check-gitlinks.sh - is each product's gitlink current, and (with --published) is it on a remote?
#
# Use this, not `git submodule status`. That command prints the sha the superproject RECORDS, and
# in a workspace whose products run ahead of their gitlinks for a whole phase by design, a product
# five commits ahead and one exactly in sync look the same. This tool compares the recorded gitlink
# with what each product's checkout actually holds.
#
# Usage:  ./tools/check-gitlinks.sh [--index] [--published]
#   (default)    compare HEAD's recorded gitlink with each product's checked-out commit
#   --index      compare only the gitlinks the next root commit would change, as staged (the
#                pre-commit hook): a product ahead of its recorded gitlink is normal in the middle
#                of a phase, and never holds back the recording of another
#   --published  also require every recorded commit to be on one of the product's remotes; run it
#                immediately before pushing the root, because a root pointing at a commit that
#                exists on no remote breaks every fresh clone
#
# Exit status (the checker contract): 0 verified, or with --index nothing to check (no gitlink is
# staged), 1 a finding, 2 could not check (also when no gitlink is recorded: nothing was compared).
# The verdict is printed last.

set -uo pipefail

MODE="head"
PUBLISHED=0
for a in "$@"; do
  case "$a" in
    --index) MODE="index" ;;
    --published) PUBLISHED=1 ;;
    -h | --help)
      sed -n '2,/^# The verdict is printed last/p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      printf 'check-gitlinks: unknown option: %s\n' "$a" >&2
      exit 2
      ;;
  esac
done

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  printf 'check-gitlinks: not inside a git repository\nVERDICT: could not check\n' >&2
  exit 2
}
cd "$ROOT" || exit 2
# git exports GIT_DIR to a hook, as an absolute path in a linked worktree, and it overrides `git -C`:
# every product would answer with the root's own commit. GIT_INDEX_FILE stays: --index reads it.
unset GIT_DIR GIT_WORK_TREE

# Recorded gitlinks: "<sha> <path>" per line, mode 160000 only.
if [ "$MODE" = index ]; then
  STAGED="$(git -c core.quotePath=false diff --cached --raw --no-renames --no-abbrev 2>/dev/null)" || {
    printf 'check-gitlinks: the index could not be read\nVERDICT: could not check\n' >&2
    exit 2
  }
  # The path follows the tab, and may hold a space.
  LINKS="$(awk -F'\t' '{ split($1, f, " ") } f[2] == "160000" { print f[4], $2 }' <<<"$STAGED")"
  if [ -z "$LINKS" ]; then
    printf 'no gitlink staged\nVERDICT: nothing to check\n'
    exit 0
  fi
else
  LINKS="$(git -c core.quotePath=false ls-tree -r HEAD 2>/dev/null \
    | awk -F'\t' '{ split($1, f, " ") } f[1] == "160000" { print f[3], $2 }')"
fi

# Nothing to compare is not a pass: a checker that looked at nothing cannot say "verified".
if [ -z "$LINKS" ]; then
  printf 'no gitlinks recorded (%s)\nVERDICT: could not check\n' "$MODE"
  exit 2
fi

STATUS=0
while read -r sha path; do
  [ -z "$path" ] && continue
  short="$(printf '%s' "$sha" | cut -c1-9)"
  if ! git -C "$path" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || [ "$(git -C "$path" rev-parse --show-toplevel 2>/dev/null)" != "$ROOT/$path" ]; then
    printf '%-24s not checked out (recorded %s)\n' "$path" "$short"
    STATUS=1
    continue
  fi
  have="$(git -C "$path" rev-parse HEAD 2>/dev/null)"
  if [ "$have" = "$sha" ]; then
    state="current"
  elif git -C "$path" merge-base --is-ancestor "$sha" "$have" 2>/dev/null; then
    state="ahead of the recorded gitlink by $(git -C "$path" rev-list --count "$sha..$have")"
    STATUS=1
  elif git -C "$path" merge-base --is-ancestor "$have" "$sha" 2>/dev/null; then
    state="behind the recorded gitlink by $(git -C "$path" rev-list --count "$have..$sha")"
    STATUS=1
  else
    state="diverged from the recorded gitlink (or the recorded commit is not in this clone)"
    STATUS=1
  fi
  printf '%-24s %s (recorded %s)\n' "$path" "$state" "$short"

  if [ "$PUBLISHED" -eq 1 ]; then
    if [ -z "$(git -C "$path" remote)" ]; then
      printf '%-24s   recorded %s: product has no remote configured\n' "$path" "$short"
      STATUS=1
    elif [ -z "$(git -C "$path" branch -r --contains "$sha" 2>/dev/null)" ]; then
      printf '%-24s   recorded %s is not on any remote - push the product before the root\n' "$path" "$short"
      STATUS=1
    fi
  fi
done <<EOF
$LINKS
EOF

if [ "$STATUS" -eq 0 ]; then
  printf 'VERDICT: verified\n'
else
  printf 'VERDICT: finding\n'
fi
exit "$STATUS"
