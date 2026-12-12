#!/usr/bin/env bash
#
# test_hooks.sh - behavioural tests for the git hooks shipped in every variant.
#
# The three copies (single-repo, superproject, superproject/product-template) are byte-identical,
# so each case runs against all three: a copy that drifted would fail here before the sync check.
#
# Run:  bash tools/tests/test_hooks.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_ROOT="$(cd "$TESTS_DIR/../.." && pwd)"
COPIES="single-repo superproject superproject/product-template"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() { printf '  FAIL - %s\n' "$1"; FAILS=$((FAILS + 1)); }

SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/hooks-test.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT

# msg_rc <hook> <message>: run a commit-msg hook on a message; sets RC and ERR.
msg_rc() {
  printf '%s\n' "$2" > "$SCRATCH/msg"
  ERR="$(bash "$1" "$SCRATCH/msg" 2>&1 >/dev/null)"; RC=$?
}

echo "test_hooks.sh"

for c in $COPIES; do
  hook="$TEMPLATE_ROOT/$c/.githooks/commit-msg"

  msg_rc "$hook" "feat(auth): add token rotation"
  [ "$RC" -eq 0 ] && pass "$c commit-msg: plain subject accepted" || fail "$c commit-msg: plain subject accepted ($ERR)"

  msg_rc "$hook" "$(printf 'fix: a thing\n\nBody.\n\nCo-Authored-By: Some Tool <noreply@example.com>')"
  [ "$RC" -ne 0 ] && pass "$c commit-msg: co-author trailer refused" || fail "$c commit-msg: co-author trailer refused"

  msg_rc "$hook" "$(printf 'fix: a thing\n\nco-authored-by: x <x@example.com>')"
  [ "$RC" -ne 0 ] && pass "$c commit-msg: lower-case trailer refused" || fail "$c commit-msg: lower-case trailer refused"

  msg_rc "$hook" "$(printf 'docs: a thing\n\nGenerated with Some Tool')"
  [ "$RC" -ne 0 ] && pass "$c commit-msg: generated-with line refused" || fail "$c commit-msg: generated-with line refused"

  msg_rc "$hook" "$(printf 'docs: explain the co-author policy\n\nThe body may discuss attribution trailers in prose.')"
  [ "$RC" -eq 0 ] && pass "$c commit-msg: prose about attribution accepted" || fail "$c commit-msg: prose about attribution accepted ($ERR)"

  # With perl absent the emoji check cannot run; the hook must say so, not skip silently.
  mkdir -p "$SCRATCH/noperl"
  for t in bash grep sed head wc tr cat printf; do
    p="$(command -v "$t" 2>/dev/null)" && ln -sf "$p" "$SCRATCH/noperl/$t"
  done
  printf 'feat: add x\n' > "$SCRATCH/msg"
  ERR="$(PATH="$SCRATCH/noperl" "$SCRATCH/noperl/bash" "$hook" "$SCRATCH/msg" 2>&1 >/dev/null)"; RC=$?
  case "$ERR" in
    *perl*) pass "$c commit-msg: warns when perl is missing" ;;
    *) fail "$c commit-msg: warns when perl is missing (rc=$RC err=$ERR)" ;;
  esac
done

echo ""
if [ "$FAILS" -eq 0 ]; then echo "PASS (test_hooks.sh)"; exit 0
else echo "FAIL: $FAILS check(s) (test_hooks.sh)"; exit 1; fi
