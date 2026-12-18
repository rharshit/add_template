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

# Attribution is refused on every subject, the exempt ones included: an exempt subject must not
# carry an attribution line past the check.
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

# git commit --verbose appends a scissors line and the diff; only what is above it is the message.
SCISSORS='# ------------------------ >8 ------------------------'
expect ok "verbose: everything below git's scissors line is ignored" \
  "$(printf 'feat: add x\n\n# Please enter the commit message for your changes.\n%s\n# Do not modify or remove the line above.\ndiff --git a/x b/x\n+Co-Authored-By: y <y@example.com>\n+Generated with z\n' "$SCISSORS")"
# git cuts at the scissors line only when it edits the message (or with --verbose); a message given
# with -F keeps everything below it in history, so a trailer there at column 0 is refused too.
# The diff --verbose appends never matches: each of its lines starts with +, -, a space, @, diff
# or index.
expect refused "a trailer below the scissors line of a -F message is refused" \
  "$(printf 'fixup! fix: a thing\n\n%s\nCo-authored-by: X <x@example.com>\n' "$SCISSORS")"
expect refused "a generated-with line below the scissors line is refused" \
  "$(printf 'fix: a thing\n\n%s\nGenerated with a tool\n' "$SCISSORS")"

# Review of Phase 0 (each reproduced through a real git commit).
# A body line starting "diff --git " is not git's cut, so a trailer after it is still refused.
expect refused "a diff --git line in the body does not hide a trailer" \
  "$(printf 'fix: x\n\ndiff --git a/x b/x\n\nCo-Authored-By: Bot <b@example.com>')"
# A trailer early in a large body is found: no early-exit pipe under pipefail (SIGPIPE).
BIG="$(
  printf 'fix: x\n\nCo-Authored-By: Bot <b@example.com>\n'
  for _ in $(seq 1 4000); do printf '%s\n' 'filler line of fifty characters, repeated many times'; done
)"
expect refused "a trailer early in a 200 KB body is refused" "$BIG"
# -m, -F and --cleanup=verbatim keep '#' lines in history, so attribution is read before they go.
expect refused "a commented co-author trailer is refused" "$(printf 'fix: x\n\n# Co-Authored-By: Bot <b@example.com>')"
expect refused "a commented generated-with line is refused" "$(printf 'fix: x\n\n# Generated with a tool')"
expect ok "a comment line naming the agent tool is stripped before the name check" \
  "$(printf 'fix: x\n\n# the claude hook ran')"
expect refused "generated and with apart by two spaces refused" "$(printf 'docs: a thing\n\nGenerated  with a tool')"
expect refused "generated and with apart by a tab refused" "$(printf 'docs: a thing\n\nGenerated\twith a tool')"
expect ok "reapply subject exempt" "$(printf 'Reapply "feat: add a hook"\n\nThis reverts commit 0123456789abcdef.')"
expect ok "amend! subject exempt" "amend! feat: add a hook"
expect refused "a co-author trailer on a reapply refused" \
  "$(printf 'Reapply "feat: x"\n\nCo-Authored-By: Bot <b@example.com>')"
expect refused "a CRLF message still has its trailing period found" "$(printf 'feat: add a hook.\r\n')"
expect ok "a 90-character subject of multibyte characters is accepted" \
  "feat: $(printf '\303\251%.0s' $(seq 1 84))"
expect refused "a 91-character subject of multibyte characters is refused" \
  "feat: $(printf '\303\251%.0s' $(seq 1 85))"

# The red step (review item 6): pre-commit records a red verdict for the staged tree in the git
# directory; only a test: commit may carry it, which also catches --amend and a feat: commit
# that stages only tests. A verdict for another tree is stale and ignored; reading consumes it.
RR="$W/red-repo"
env -u GIT_DIR -u GIT_INDEX_FILE git init -q "$RR"
printf 'x\n' >"$RR/a.test.sh"
env -u GIT_DIR -u GIT_INDEX_FILE git -C "$RR" add a.test.sh
# red_msg <ok|refused> <label> <message> <verdict tree, or "current">
red_msg() {
  local tree="$4"
  [ "$tree" = current ] && tree="$(env -u GIT_DIR -u GIT_INDEX_FILE git -C "$RR" write-tree)"
  printf 'tree: %s\ntests: a.test.sh\n' "$tree" >"$RR/.git/template-red-step"
  printf '%s\n' "$3" >"$W/msg"
  ERR="$(cd "$RR" && env -u GIT_DIR -u GIT_INDEX_FILE bash "$HOOK" "$W/msg" 2>&1 >/dev/null)"
  rc=$?
  if { [ "$1" = ok ] && [ "$rc" -eq 0 ]; } || { [ "$1" = refused ] && [ "$rc" -eq 1 ]; }; then pass "$2"; else fail "$2 (rc=$rc err=$ERR)"; fi
}
red_msg refused "a red verdict refuses a feat: subject" "feat: add the tests" current
case "$ERR" in *red*) pass "the refusal names the red step" ;; *) fail "the refusal names the red step ($ERR)" ;; esac
[ ! -e "$RR/.git/template-red-step" ] && pass "the verdict is consumed when read" || fail "the verdict is consumed when read"
red_msg ok "a red verdict is carried by a test: subject" "test(hooks): a failing case" current
red_msg ok "a scoped breaking test! subject carries it too" "$(printf 'test(x)!: a failing case\n\nBREAKING CHANGE: none')" current
red_msg refused "a red verdict refuses a merge subject" "Merge branch 'x'" current
red_msg ok "a verdict for another tree is stale and ignored" "feat: add a thing" 0000000000000000000000000000000000000000

printf '\n%s failure(s)\n' "$FAILS"
[ "$FAILS" -eq 0 ]
