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
# Exit status: 0 verified (or nothing to check), 1 a product's gate failed, 2 could not check.
# The verdict is printed last.

set -uo pipefail

for a in "$@"; do
  case "$a" in
    -h | --help)
      sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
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
BUMPED="$(git diff --cached --raw --no-renames 2>/dev/null | awk '$1 ~ /160000/ || $2 ~ /160000/ { print $NF }')"
if [ -z "$BUMPED" ]; then
  printf 'no product gitlink staged\nVERDICT: verified\n'
  exit 0
fi

STATUS=0
while IFS= read -r p; do
  [ -z "$p" ] && continue
  if [ ! -f "$p/tools/gate.sh" ]; then
    printf '%-24s no tools/gate.sh - not gated\n' "$p"
    continue
  fi
  if out="$(cd "$p" && bash tools/gate.sh 2>&1)"; then
    printf '%-24s gate passed\n' "$p"
    printf '%s\n' "$out" | sed 's/^/    /'
  else
    printf '%-24s gate FAILED\n' "$p"
    printf '%s\n' "$out" | sed 's/^/    /'
    STATUS=1
  fi
done <<EOF
$BUMPED
EOF

if [ "$STATUS" -eq 0 ]; then printf 'VERDICT: verified\n'; else printf 'VERDICT: finding\n'; fi
exit "$STATUS"
