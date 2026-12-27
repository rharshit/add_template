#!/usr/bin/env bash
#
# resource-lock.test.sh - behavioural tests for tools/resource-lock.sh.
#
# Run:  bash tools/resource-lock.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/resource-lock.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/resource-lock-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test
export TOOL_STATE_DIR="$W/state"

# The tool records its parent shell's pid; a command substitution's subshell may be gone by the
# time the next call looks, so pin acquire to this (live) script unless a test passes its own --pid.
run() {
  local extra=()
  if [ "${1:-}" = acquire ]; then case " $* " in *" --pid "*) ;; *) extra=(--pid "$$") ;; esac fi
  OUT="$(bash "$TOOL" "$@" ${extra[@]+"${extra[@]}"} 2>&1)"
  RC=$?
}
rc_is() { # rc_is <label> <expected-rc>
  if [ "$RC" -eq "$2" ]; then pass "$1"; else fail "$1 (rc=$RC out=$OUT)"; fi
}

echo "resource-lock.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1 check(s)"
  exit 1
}

run -h
rc_is "-h exits 0" 0
run
rc_is "no command: exit 2" 2
run frobnicate db --for a
rc_is "unknown command: exit 2" 2
run acquire db
rc_is "acquire without --for: exit 2" 2
run acquire --for a
rc_is "acquire without name: exit 2" 2
run acquire 'bad name' --for a
rc_is "bad name: exit 2" 2
run acquire db --for a --bogus
rc_is "unknown option: exit 2" 2
run acquire db --for a --wait x
rc_is "non-numeric wait: exit 2" 2
run release db
rc_is "release without --for: exit 2" 2
run status
rc_is "status without name: exit 2" 2

mkdir "$W/plain"
OUT="$(cd "$W/plain" && env -u TOOL_STATE_DIR GIT_CEILING_DIRECTORIES="$W" bash "$TOOL" status db 2>&1)"
RC=$?
rc_is "outside git repo: exit 2" 2

# From the root and from a product: one lock, stored at the workspace root.
# The workspace for the shared-state cases: a superproject with one product submodule and a linked
# worktree (root and products share one state, under the workspace root's git directory).
g() { env -u GIT_DIR -u GIT_INDEX_FILE git -c user.name=t -c user.email=t@example.com -c init.defaultBranch=main -c protocol.file.allow=always -c core.hooksPath=/dev/null "$@"; }
WS="$W/ws"
g init -q "$W/product-origin" && g -C "$W/product-origin" commit -q --allow-empty -m p
g init -q "$WS" && g -C "$WS" commit -q --allow-empty -m root
g -C "$WS" submodule add -q "$W/product-origin" product >/dev/null 2>&1 && g -C "$WS" commit -q -m sub
g -C "$WS" worktree add -q -b seat/a "$W/ws-seat" >/dev/null 2>&1
OUT="$(cd "$WS" && env -u TOOL_STATE_DIR bash "$TOOL" acquire shareddb --for alice --pid $$ 2>&1)"
RC=$?
rc_is "workspace: acquire from the root" 0
OUT="$(cd "$WS/product" && env -u TOOL_STATE_DIR bash "$TOOL" status shareddb 2>&1)"
RC=$?
rc_is "workspace: the product sees the root's lock as held" 1
[ -d "$WS/.git/tool-state/resource-locks/shareddb" ] && [ ! -e "$WS/.git/modules/product/tool-state" ] \
  && pass "workspace: the lock lives at the workspace root" || fail "workspace: the lock lives at the workspace root"
OUT="$(cd "$W/ws-seat" && env -u TOOL_STATE_DIR bash "$TOOL" release shareddb --for alice 2>&1)"
RC=$?
rc_is "workspace: a linked worktree releases the root's lock" 0

# Free, then held.
run status db
rc_is "status of a free lock: exit 0" 0
run acquire db --for alice
rc_is "acquire a free lock: exit 0" 0
run status db
rc_is "status of a held lock: exit 1" 1
contains "$OUT" "alice" && pass "status names the holder" || fail "status names the holder ($OUT)"
contains "$OUT" "host=" && pass "status shows the host" || fail "status shows the host ($OUT)"
contains "$(cat "$TOOL_STATE_DIR"/resource-locks/db/held/meta)" "heartbeat=" \
  && pass "meta records a heartbeat" || fail "meta records a heartbeat"

run acquire db --for bob
rc_is "second owner refused: exit 1" 1
run release db --for bob
rc_is "release by wrong owner: exit 1" 1
run status db
rc_is "wrong-owner release left it held" 1
run release db --for alice
rc_is "release by holder: exit 0" 0
run status db
rc_is "status after release: exit 0" 0
run release db --for alice
rc_is "release when not held: exit 1" 1
run acquire db --for bob
rc_is "acquire after release: exit 0" 0
run release db --for bob

# A failed try leaves no ticket behind.
run acquire db --for alice
run acquire db --for bob
n="$(find "$TOOL_STATE_DIR/resource-locks/db/queue" -type f 2>/dev/null | wc -l | tr -d " ")"
[ "$n" = "0" ] && pass "refused try leaves no ticket" || fail "refused try leaves no ticket ($n)"
run release db --for alice

# A dead holder is reclaimed by the next acquirer.
sleep 0 &
DEAD=$!
wait "$DEAD" 2>/dev/null
run acquire db --for ghost --pid "$DEAD"
rc_is "acquire recording a dead pid: exit 0" 0
run acquire db --for bob
rc_is "dead holder reclaimed: exit 0" 0
contains "$OUT" "reclaimed" && pass "reclaim is announced" || fail "reclaim is announced ($OUT)"
run status db
contains "$OUT" "bob" && pass "new holder recorded" || fail "new holder recorded ($OUT)"
run release db --for bob

# Wait timeout.
run acquire db --for alice
S=$(date +%s)
run acquire db --for bob --wait 1
E=$(date +%s)
rc_is "wait timeout: exit 1" 1
[ $((E - S)) -ge 1 ] && pass "wait really waited" || fail "wait really waited"
run release db --for alice

# FIFO: alice holds; bob then carol queue (in that order); on release bob is served first.
run acquire db --for alice
(
  bash "$TOOL" acquire db --for bob --pid "$$" --wait 20 >"$W/bob.out" 2>&1
  echo "$?" >"$W/bob.rc"
  date +%s.%N >"$W/bob.t" 2>/dev/null
  bash "$TOOL" status db >"$W/bob.status" 2>&1
  sleep 1
  bash "$TOOL" release db --for bob >/dev/null 2>&1
) &
BOBPID=$!
sleep 1
(
  bash "$TOOL" acquire db --for carol --pid "$$" --wait 20 >"$W/carol.out" 2>&1
  echo "$?" >"$W/carol.rc"
  bash "$TOOL" status db >"$W/carol.status" 2>&1
  bash "$TOOL" release db --for carol >/dev/null 2>&1
) &
CAROLPID=$!
sleep 1
run status db
contains "$OUT" "bob" && contains "$OUT" "carol" && pass "status lists the queue" || fail "status lists the queue ($OUT)"
run release db --for alice
wait "$BOBPID" "$CAROLPID"
[ "$(cat "$W/bob.rc")" = "0" ] && [ "$(cat "$W/carol.rc")" = "0" ] \
  && pass "both waiters eventually acquired" || fail "both waiters acquired (bob=$(cat "$W/bob.rc") carol=$(cat "$W/carol.rc"))"
contains "$(cat "$W/bob.status")" "owner=bob" && pass "first ticket (bob) served first" \
  || fail "first ticket served first ($(cat "$W/bob.status"))"
contains "$(cat "$W/carol.status")" "owner=carol" && pass "second ticket (carol) served second" \
  || fail "second ticket served second ($(cat "$W/carol.status"))"
run status db
rc_is "free after the queue drained" 0

# A dead waiter's ticket is skipped.
run acquire db --for alice
mkdir -p "$TOOL_STATE_DIR/resource-locks/db/queue"
printf 'owner=zed\npid=%s\nhost=%s\n' "$DEAD" "$(hostname)" >"$TOOL_STATE_DIR/resource-locks/db/queue/00000001.ticket"
(
  bash "$TOOL" acquire db --for bob --pid "$$" --wait 20 >"$W/bob2.out" 2>&1
  echo "$?" >"$W/bob2.rc"
) &
B2=$!
sleep 1
run release db --for alice
wait "$B2"
[ "$(cat "$W/bob2.rc")" = "0" ] && pass "dead waiter's ticket does not block" || fail "dead waiter blocks ($(cat "$W/bob2.out"))"
run release db --for bob

# A waiter that is told to stop stops: it leaves the queue and never takes the lock later.
run acquire stopdb --for alice
bash "$TOOL" acquire stopdb --for bob --pid "$$" --wait 30 >"$W/stop.out" 2>&1 &
WAITER=$!
until ls "$TOOL_STATE_DIR/resource-locks/stopdb/queue/"*.ticket >/dev/null 2>&1; do sleep 0.1; done
kill -TERM "$WAITER"
STARTED=$SECONDS
wait "$WAITER"
RC=$?
if [ "$RC" -eq 143 ] && [ $((SECONDS - STARTED)) -lt 5 ]; then
  pass "a waiter told to stop exits at once, 143"
else fail "a waiter told to stop exits at once, 143 (rc=$RC after $((SECONDS - STARTED))s)"; fi
if ls "$TOOL_STATE_DIR/resource-locks/stopdb/queue/"*.ticket >/dev/null 2>&1; then
  fail "and leaves the queue"
else pass "and leaves the queue"; fi
run release stopdb --for alice
sleep 0.5
run status stopdb
rc_is "and does not take the lock when it comes free" 0

# Race: many owners try once; exactly one wins.
mkdir "$W/race"
i=0
while [ "$i" -lt 8 ]; do
  (
    bash "$TOOL" acquire racedb --for "o$i" --pid "$$" >/dev/null 2>&1
    echo "$?" >"$W/race/$i"
  ) &
  i=$((i + 1))
done
wait
WINS="$(cat "$W"/race/* | grep -c '^0$')"
[ "$WINS" = "1" ] && pass "8 racing tries: exactly one winner" || fail "8 racing tries: $WINS winners"
[ ! -d "$TOOL_STATE_DIR/resource-locks/racedb/mutex" ] && pass "mutex released" || fail "mutex released"

if [ "$FAILS" -eq 0 ]; then
  echo "PASS (resource-lock.test.sh)"
  exit 0
fi
echo "FAIL: $FAILS check(s) (resource-lock.test.sh)"
exit 1
