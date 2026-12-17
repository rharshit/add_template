#!/usr/bin/env bash
#
# commit-msg.test.sh - behavioural tests for the template repository's own commit-msg hook.
#
# This hook gates commits to the template itself, not a project made from it (the variants ship
# their own hooks). Its first job is the attribution refusal on EVERY subject: a merge, a revert, a
# fixup or a squash subject is exempt from the format rules but never from the attribution rule.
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
W="$(mktemp -d "${TMPDIR:-/tmp}/tpl-commit-msg-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT

# expect <ok|refused> <label> <message>: run the hook on a message and check the verdict.
expect() {
  printf '%s\n' "$3" >"$W/msg"
  ERR="$(bash "$HOOK" "$W/msg" 2>&1 >/dev/null)"
  rc=$?
  if [ "$1" = ok ] && [ "$rc" -eq 0 ]; then
    pass "$2"
  elif [ "$1" = refused ] && [ "$rc" -eq 1 ]; then
    pass "$2"
  else
    fail "$2 (rc=$rc err=$ERR)"
  fi
}

echo "commit-msg.test.sh (template repository)"

if [ ! -f "$HOOK" ]; then
  fail "the hook exists at .githooks/commit-msg"
  printf '\n%s failure(s)\n' "$FAILS"
  exit 1
fi

# Conventional Commits.
expect ok "plain subject accepted" "feat: add a template-root hook"
expect ok "scoped subject accepted" "fix(hooks): refuse a spaced trailer"
expect ok "body accepted" "$(printf 'docs(readme): say how the template is gated\n\nA body line.')"
expect refused "unknown type refused" "feature: add a hook"
expect refused "missing colon refused" "feat add a hook"
expect refused "capitalised description refused" "feat: Add a hook"
expect refused "trailing period refused" "feat: add a hook."
expect ok "90-character subject accepted" "feat: $(printf 'a%.0s' $(seq 1 84))"
expect refused "91-character subject refused" "feat: $(printf 'a%.0s' $(seq 1 85))"
expect refused "breaking marker without footer refused" "feat(apply)!: drop the old flag"
expect ok "breaking marker with footer accepted" \
  "$(printf 'feat(apply)!: drop the old flag\n\nBREAKING CHANGE: pass --profiles instead.')"
expect refused "empty message refused" ""
expect refused "comment-only message refused" "# only a comment"
expect refused "emoji refused" "$(printf 'feat: add a hook \xe2\x9c\xa8')"

# Subjects git writes itself are exempt from the format rules.
expect ok "merge subject accepted" "Merge branch 'seat/tpl-tools'"
expect ok "revert subject accepted" "$(printf 'Revert "feat: add a hook"\n\nThis reverts commit 0123456789abcdef.')"
expect ok "fixup subject accepted" "fixup! feat: add a hook"
expect ok "squash subject accepted" "squash! feat: add a hook"

# Attribution is refused on every subject, the exempt ones included (NT-5, NS-1).
expect refused "co-author trailer refused" \
  "$(printf 'fix: a thing\n\nCo-Authored-By: Some Tool <noreply@example.com>')"
expect refused "lower-case co-author trailer refused" "$(printf 'fix: a thing\n\nco-authored-by: x <x@example.com>')"
expect refused "spaced co-author trailer refused" "$(printf 'fix: a thing\n\nCo-Authored-By : x <x@example.com>')"
expect refused "generated-with line refused" "$(printf 'docs: a thing\n\nGenerated with Some Tool')"
expect refused "generated-with link refused" "$(printf 'docs: a thing\n\nGenerated with[Some Tool](https://example.com)')"
expect refused "bulleted generated-with line refused" "$(printf 'docs: a thing\n\n- Generated with Some Tool')"
expect refused "co-author trailer on a merge refused" \
  "$(printf "Merge branch 'seat/x'\n\nCo-Authored-By: Some Tool <noreply@example.com>")"
expect refused "co-author trailer on a revert refused" \
  "$(printf 'Revert "feat: x"\n\nCo-Authored-By: Some Tool <noreply@example.com>')"
expect refused "generated-with line on a fixup refused" "$(printf 'fixup! feat: x\n\nGenerated with Some Tool')"
expect refused "generated-with line on a squash refused" "$(printf 'squash! feat: x\n\nGenerated with Some Tool')"
expect refused "agent tool named in the subject refused" "docs: mention claude in a subject"
expect refused "agent tool named in the body refused" "$(printf 'docs: a thing\n\nWritten in Claude Code.')"
expect refused "agent tool named on a merge refused" "Merge branch 'claude/seat'"
expect ok "prose about attribution accepted" \
  "$(printf 'docs: explain the co-author policy\n\nThe body may discuss attribution trailers in prose.')"

# The refusal names the attribution rule, so the author knows what to remove.
printf 'fix: a thing\n\nCo-Authored-By: x <x@example.com>\n' >"$W/msg"
ERR="$(bash "$HOOK" "$W/msg" 2>&1 >/dev/null)"
case "$ERR" in
  *attribution*) pass "refusal names the attribution rule" ;;
  *) fail "refusal names the attribution rule (err=$ERR)" ;;
esac

# Comment lines and the diff git appends under --verbose are not part of the message.
expect ok "verbose diff ignored" \
  "$(printf 'feat: add x\n# Co-Authored-By: commented out\ndiff --git a/x b/x\nGenerated with y')"

printf '\n%s failure(s)\n' "$FAILS"
[ "$FAILS" -eq 0 ]
