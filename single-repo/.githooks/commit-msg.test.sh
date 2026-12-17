#!/usr/bin/env bash
#
# commit-msg.test.sh - behavioural tests for the commit-msg hook beside it. Shipped with the hook
# so a project keeps them; tools/gate.sh --tests runs every *.test.sh here.
#
# Run:  bash .githooks/commit-msg.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$HERE/commit-msg"
FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
W="$(mktemp -d "${TMPDIR:-/tmp}/commit-msg-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT

# expect <rc-kind: ok|refused> <label> <message>
expect() {
  printf '%s\n' "$3" >"$W/msg"
  bash "$HOOK" "$W/msg" >/dev/null 2>&1
  rc=$?
  if { [ "$1" = ok ] && [ "$rc" -eq 0 ]; } || { [ "$1" = refused ] && [ "$rc" -ne 0 ]; }; then pass "$2"; else fail "$2 (rc=$rc)"; fi
}

echo "commit-msg.test.sh"
expect ok "conventional subject accepted" "feat(auth): add token rotation"
expect refused "missing type refused" "add token rotation"
expect refused "unknown type refused" "feature: add token rotation"
expect refused "capitalised summary refused" "fix: Add a thing"
expect refused "trailing period refused" "fix: add a thing."
expect refused "over-long subject refused" "fix: $(printf 'x%.0s' $(seq 1 95))"
expect refused "emoji refused" "fix: add a thing $(printf '\360\237\230\200')"
expect refused "breaking marker needs a footer" "feat!: drop the old endpoint"
expect ok "breaking marker with footer" "$(printf 'feat!: drop the old endpoint\n\nBREAKING CHANGE: use the new one')"
expect refused "co-author trailer refused" "$(printf 'fix: a thing\n\nCo-Authored-By: Someone <x@example.com>')"
expect refused "generated-with line refused" "$(printf 'fix: a thing\n\nGenerated with a tool')"
expect ok "prose about attribution accepted" "$(printf 'docs: explain the policy\n\nThe body may discuss attribution trailers.')"
expect ok "merge subject exempt" "Merge branch 'x'"
expect ok "revert subject exempt" "$(printf 'Revert "fix: a thing"\n\nThis reverts commit 0123456789abcdef.')"
# Attribution is refused on every subject: the format exemption never carries it through (NT-5).
expect refused "co-author trailer on a merge refused" \
  "$(printf "Merge branch 'x'\n\nCo-Authored-By: Someone <x@example.com>")"
expect refused "co-author trailer on a revert refused" \
  "$(printf 'Revert "fix: a thing"\n\nCo-Authored-By: Someone <x@example.com>')"
expect refused "generated-with line on a fixup refused" "$(printf 'fixup! fix: a thing\n\nGenerated with a tool')"
expect refused "spaced co-author trailer refused" "$(printf 'fix: a thing\n\nCo-Authored-By : Someone <x@example.com>')"
expect refused "generated-with link refused" "$(printf 'fix: a thing\n\nGenerated with[a tool](https://example.com)')"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (commit-msg.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (commit-msg.test.sh)"
  exit 1
fi
