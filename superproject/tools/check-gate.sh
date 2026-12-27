#!/usr/bin/env bash
#
# check-gate.sh - run the gate of every product whose gitlink the root commit is about to bump.
#
# A superproject root records product commits. Each product gates its own commits, but a root
# commit that bumps a gitlink should not record a product tree that fails its own gate - for
# example one committed with the hook bypassed. The root pre-commit hook runs this.
#
# For each staged gitlink that differs from HEAD's, it runs `<product>/tools/gate.sh` inside the
# product's checkout. A product with no gate is reported, not failed.
#
# Usage:  ./tools/check-gate.sh
# Exit status: 0 verified, or nothing to check (VERDICT: nothing to check - no product gitlink
# staged, normal on most root commits), 1 a product's gate failed, 2 could not check,
# 3 incomplete - no product gate failed, but one skipped a step for a missing tool (its own exit 3).
# The verdict is printed last.

set -uo pipefail

for a in "$@"; do
  case "$a" in
    -h | --help)
      sed -n '2,/^# The verdict/p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      printf 'check-gate: unknown option: %s\nVERDICT: could not check\n' "$a" >&2
      exit 2
      ;;
  esac
done

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  printf 'check-gate: not inside a git repository\nVERDICT: could not check\n' >&2
  exit 2
}
cd "$ROOT" || exit 2

# Staged gitlinks whose recorded commit differs from HEAD's (mode 160000 on either side).
# The path follows the tab, and may hold a space.
BUMPED="$(git -c core.quotePath=false diff --cached --raw --no-renames 2>/dev/null \
  | awk -F'\t' '$1 ~ /160000/ { print $2 }')"
if [ -z "$BUMPED" ]; then
  printf 'no product gitlink staged\nVERDICT: nothing to check\n'
  exit 0
fi

STATUS=0
INCOMPLETE=0
while IFS= read -r p; do
  [ -z "$p" ] && continue
  if [ ! -f "$p/tools/gate.sh" ]; then
    printf '%-24s no tools/gate.sh - not gated\n' "$p"
    continue
  fi
  # git exports its own variables to a hook. A product is another repository: with them its gate
  # would list the root's files, or none, and pass what it never read.
  out="$(cd "$p" && env -u GIT_DIR -u GIT_INDEX_FILE -u GIT_WORK_TREE -u GIT_PREFIX \
    -u GIT_OBJECT_DIRECTORY -u GIT_COMMON_DIR bash tools/gate.sh 2>&1)"
  rc=$?
  case "$rc" in
    0) printf '%-24s gate passed\n' "$p" ;;
    3)
      printf '%-24s gate INCOMPLETE (a step was skipped for a missing tool)\n' "$p"
      INCOMPLETE=1
      ;;
    *)
      printf '%-24s gate FAILED (exit %s)\n' "$p" "$rc"
      STATUS=1
      ;;
  esac
  printf '%s\n' "$out" | sed 's/^/    /'
done <<EOF
$BUMPED
EOF

if [ "$STATUS" -ne 0 ]; then
  printf 'VERDICT: finding\n'
elif [ "$INCOMPLETE" -eq 1 ]; then
  printf 'VERDICT: incomplete\n'
  STATUS=3
else
  printf 'VERDICT: verified\n'
fi
exit "$STATUS"
