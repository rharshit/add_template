#!/usr/bin/env bash
#
# mailbox.test.sh - behavioural tests for tools/mailbox.sh.
#
# Run:  bash tools/mailbox.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/mailbox.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/mailbox-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export MAILBOX_DIR="$W/mail"

mb() {
  OUT="$(bash "$TOOL" "$@" 2>&1)"
  RC=$?
}
inbox_count() { find "$MAILBOX_DIR/$1/inbox" -type f -name '*.msg' 2>/dev/null | wc -l | tr -d ' '; }

echo "mailbox.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

# 1. init creates one inbox and one read folder per mailbox.
mb init lead builder reviewer
[ "$RC" -eq 0 ] && [ -d "$MAILBOX_DIR/builder/inbox" ] && [ -d "$MAILBOX_DIR/builder/read" ] \
  && pass "init: mailboxes created" || fail "init: mailboxes created (rc=$RC $OUT)"

# 2. send drops one message file, with its header, into the recipient's inbox only.
mb send lead builder DIRECTIVE task-3 "Build task 3 test-first."
[ "$RC" -eq 0 ] && pass "send: exit 0" || fail "send: exit 0 (rc=$RC $OUT)"
[ "$(inbox_count builder)" -eq 1 ] && pass "send: one message in the inbox" || fail "send: one message in the inbox"
[ "$(inbox_count reviewer)" -eq 0 ] && pass "send: nobody else got it" || fail "send: nobody else got it"
msg="$(find "$MAILBOX_DIR/builder/inbox" -name '*.msg' | head -n 1)"
body="$(cat "$msg" 2>/dev/null)"
contains "$body" "from: lead" && contains "$body" "type: DIRECTIVE" && contains "$body" "re: task-3" \
  && pass "send: header lines" || fail "send: header lines ($body)"
grep -qE '^sent: [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' "$msg" \
  && pass "send: sent is an ISO-8601 UTC instant" || fail "send: sent is an ISO-8601 UTC instant"
contains "$body" "Build task 3 test-first." && pass "send: body" || fail "send: body"
[ -z "$(find "$MAILBOX_DIR" -name '.tmp*')" ] && pass "send: no temporary file left" || fail "send: no temporary file left"

# 3. A body can come from stdin with '-'.
OUT="$(printf 'line one\nline two\n' | bash "$TOOL" send builder lead REPORT task-3 - 2>&1)"
grep -rq 'line two' "$MAILBOX_DIR/lead/inbox" && pass "send: body from stdin" || fail "send: body from stdin ($OUT)"

# 4. 'all' reaches every mailbox but the sender's; a comma list reaches each named one.
mb send lead all NOTE standup "Gate at noon."
[ "$(inbox_count builder)" -eq 2 ] && [ "$(inbox_count reviewer)" -eq 1 ] && [ "$(inbox_count lead)" -eq 1 ] \
  && pass "send all: every other mailbox" || fail "send all: every other mailbox"
mb send lead builder,reviewer QUESTION scope "Which files?"
[ "$(inbox_count builder)" -eq 3 ] && [ "$(inbox_count reviewer)" -eq 2 ] \
  && pass "send list: each named mailbox" || fail "send list: each named mailbox"

# 5. An unknown mailbox, an unknown type, or missing fields are refused with 2, and nothing is sent.
before="$(inbox_count builder)"
mb send lead nobody NOTE x "hi"
[ "$RC" -eq 2 ] && pass "unknown recipient: exit 2" || fail "unknown recipient: exit 2 (rc=$RC)"
mb send ghost builder NOTE x "hi"
[ "$RC" -eq 2 ] && pass "unknown sender: exit 2" || fail "unknown sender: exit 2 (rc=$RC)"
mb send lead builder SHOUT x "hi"
[ "$RC" -eq 2 ] && pass "unknown type: exit 2" || fail "unknown type: exit 2 (rc=$RC)"
mb send lead builder NOTE
[ "$RC" -eq 2 ] && pass "missing fields: exit 2" || fail "missing fields: exit 2 (rc=$RC)"
[ "$(inbox_count builder)" -eq "$before" ] && pass "refusals: nothing sent" || fail "refusals: nothing sent"

# 6. list shows the unread messages oldest first, one line each.
mb list builder
[ "$RC" -eq 0 ] && pass "list: exit 0" || fail "list: exit 0 (rc=$RC)"
first="$(printf '%s\n' "$OUT" | head -n 1)"
contains "$first" "DIRECTIVE" && contains "$first" "task-3" && pass "list: oldest first" || fail "list: oldest first ($OUT)"
[ "$(printf '%s\n' "$OUT" | grep -c '\.msg')" -eq 3 ] && pass "list: one line per message" || fail "list: one line per message ($OUT)"

# 7. handled moves a message from inbox/ to read/; a second time it is not in the inbox (1).
mb handled builder "$msg"
[ "$RC" -eq 0 ] && [ "$(inbox_count builder)" -eq 2 ] && [ -f "$MAILBOX_DIR/builder/read/$(basename "$msg")" ] \
  && pass "handled: moved to read/" || fail "handled: moved to read/ (rc=$RC $OUT)"
mb handled builder "$msg"
[ "$RC" -eq 1 ] && pass "handled twice: exit 1" || fail "handled twice: exit 1 (rc=$RC)"

# 8. watch --once prints each unread message once, then a later watch prints only new ones.
mb watch builder --once
[ "$RC" -eq 0 ] && [ "$(printf '%s\n' "$OUT" | grep -c '\.msg')" -eq 2 ] && pass "watch: unread shown" \
  || fail "watch: unread shown (rc=$RC $OUT)"
mb watch builder --once
[ -z "$OUT" ] && pass "watch: nothing new is silent" || fail "watch: nothing new is silent ($OUT)"
mb send reviewer builder ANSWER scope "Only tools/."
mb watch builder --once
[ "$(printf '%s\n' "$OUT" | grep -c '\.msg')" -eq 1 ] && contains "$OUT" "ANSWER" && pass "watch: only the new message" \
  || fail "watch: only the new message ($OUT)"

# 9. hold stops every send with 3 until unhold.
mb hold lead "runaway loop"
mb send lead builder NOTE x "hi"
[ "$RC" -eq 3 ] && pass "hold: send refused with 3" || fail "hold: send refused with 3 (rc=$RC)"
contains "$OUT" "runaway loop" && pass "hold: names the reason" || fail "hold: names the reason ($OUT)"
mb unhold
mb send lead builder NOTE x "hi"
[ "$RC" -eq 0 ] && pass "unhold: send works again" || fail "unhold: send works again (rc=$RC)"

# 10. A mailbox folder that was never initialised is a usage error, not an empty inbox.
MAILBOX_DIR="$W/none" bash "$TOOL" list builder >/dev/null 2>&1
[ "$?" -eq 2 ] && pass "no mailbox folder: exit 2" || fail "no mailbox folder: exit 2"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (mailbox.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (mailbox.test.sh)"
  exit 1
fi
