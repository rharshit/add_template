#!/usr/bin/env bash
#
# slot.test.sh - behavioural tests for tools/slot.sh.
#
# Run:  bash tools/slot.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/slot.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/slot-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test
export TOOL_STATE_DIR="$W/state"
# Pin the memory reading: a real one near the threshold makes every timing case flaky.
export SLOT_FREE_MEM_PCT=99
export SLOT_FREE_MEM_PCT=90 # plenty of memory unless a test lowers it

printf 'SLOTS=2\n' >"$W/slot.conf"
CONF="$W/slot.conf"
# The memory floors live in usage.conf; the cases below name this one with --usage.
printf 'WRAP_UP_PCT=90\nMIN_FREE_MEM_PCT=30\nHEAVY_MIN_FREE_MEM_PCT=50\n' >"$W/usage.conf"
USAGE="$W/usage.conf"

run() {
  OUT="$(bash "$TOOL" "$@" 2>&1)"
  RC=$?
}
rc_is() { if [ "$RC" -eq "$2" ]; then pass "$1"; else fail "$1 (rc=$RC out=$OUT)"; fi; }

echo "slot.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1 check(s)"
  exit 1
}
[ -f "$HERE/slot.conf" ] && pass "slot.conf ships beside the tool" || fail "slot.conf ships beside the tool"

# usage.conf is the one home of the usage thresholds: every key once, a whole number, and a
# comment line directly above it saying what it means.
U="$HERE/usage.conf"
[ -f "$U" ] && pass "usage.conf ships beside the tool" || fail "usage.conf ships beside the tool"
UKEYS="WRAP_UP_PCT WRAP_UP_SHORT_PCT HARD_STOP_PCT ROLLCALL_MIN BATCH_SIZE MIN_FREE_MEM_PCT"
UKEYS="$UKEYS HEAVY_MIN_FREE_MEM_PCT MAX_RAM_SWAP_USED_GB"
for k in $UKEYS; do
  n="$(grep -cE "^$k=[0-9]+$" "$U" 2>/dev/null)"
  [ "${n:-0}" -eq 1 ] && pass "usage.conf sets $k once to a whole number" \
    || fail "usage.conf sets $k once to a whole number (found ${n:-0})"
  above="$(grep -B 1 -E "^$k=" "$U" 2>/dev/null | head -n 1)"
  case "$above" in "# "?*) pass "usage.conf comments $k" ;; *) fail "usage.conf comments $k" ;; esac
done
uval() { sed -n "s/^$1=//p" "$U" 2>/dev/null | head -n 1; }
WRAP="$(uval WRAP_UP_PCT)" STOP="$(uval HARD_STOP_PCT)"
if [ -n "$WRAP" ] && [ -n "$STOP" ] && [ "$WRAP" -lt "$STOP" ] && [ "$STOP" -le 100 ]; then
  pass "usage.conf wraps up before the hard stop, and the hard stop is at most 100"
else fail "usage.conf wraps up before the hard stop, and the hard stop is at most 100"; fi
if [ -n "$(uval MIN_FREE_MEM_PCT)" ] && [ -n "$(uval HEAVY_MIN_FREE_MEM_PCT)" ] \
  && [ "$(uval MIN_FREE_MEM_PCT)" -le "$(uval HEAVY_MIN_FREE_MEM_PCT)" ]; then
  pass "usage.conf: a heavy run needs at least the light floor"
else fail "usage.conf: a heavy run needs at least the light floor"; fi

run -h
rc_is "-h exits 0" 0
run
rc_is "no command: exit 2" 2
run bogus
rc_is "unknown command: exit 2" 2
run run --bogus -- true
rc_is "unknown option: exit 2" 2
run run --conf "$CONF"
rc_is "run without a command: exit 2" 2
run run --conf "$CONF" --wait x -- true
rc_is "non-numeric wait: exit 2" 2
run run --conf "$W/missing.conf" -- true
rc_is "missing conf: exit 2" 2
mkdir "$W/plain"
OUT="$(cd "$W/plain" && env -u TOOL_STATE_DIR GIT_CEILING_DIRECTORIES="$W" bash "$TOOL" run --conf "$CONF" -- true 2>&1)"
RC=$?
rc_is "outside git repo: exit 2" 2

# From a product: the slot is taken at the workspace root, not inside the product's git directory.
# The workspace for the shared-state cases: a superproject with one product submodule and a linked
# worktree (root and products share one state, under the workspace root's git directory).
g() { env -u GIT_DIR -u GIT_INDEX_FILE git -c user.name=t -c user.email=t@example.com -c init.defaultBranch=main -c protocol.file.allow=always -c core.hooksPath=/dev/null "$@"; }
WS="$W/ws"
g init -q "$W/product-origin" && g -C "$W/product-origin" commit -q --allow-empty -m p
g init -q "$WS" && g -C "$WS" commit -q --allow-empty -m root
g -C "$WS" submodule add -q "$W/product-origin" product >/dev/null 2>&1 && g -C "$WS" commit -q -m sub
g -C "$WS" worktree add -q -b seat/a "$W/ws-seat" >/dev/null 2>&1
OUT="$(cd "$WS/product" && env -u TOOL_STATE_DIR bash "$TOOL" run --conf "$CONF" -- true 2>&1)"
RC=$?
rc_is "workspace: a run from a product: exit 0" 0
[ -d "$WS/.git/tool-state/slots" ] && [ ! -e "$WS/.git/modules/product/tool-state" ] \
  && pass "workspace: the slot lives at the workspace root" || fail "workspace: the slot lives at the workspace root ($OUT)"

# Exit status of the command is passed through.
run run --conf "$CONF" -- sh -c 'exit 7'
rc_is "command exit status 7 returned" 7
run run --conf "$CONF" -- sh -c 'echo hi'
rc_is "command success: exit 0" 0
contains "$OUT" "hi" && pass "command output passes through" || fail "command output passes through ($OUT)"

# Status: everything free after the runs; slots released.
run status --conf "$CONF"
rc_is "status exits 0" 0
contains "$OUT" "slot-1: free" && contains "$OUT" "slot-2: free" && pass "slots released after the command" \
  || fail "slots released after the command ($OUT)"

# held_count <n>: wait (up to 10 s) until n slots are held, so a case never races its setup.
held_count() {
  local i=0
  while [ "$i" -lt 100 ]; do
    [ "$(bash "$TOOL" status --conf "$CONF" 2>/dev/null | grep -c ': held')" -ge "$1" ] && return 0
    sleep 0.1
    i=$((i + 1))
  done
  return 1
}

# Two normal runs fit SLOTS=2 at once.
(bash "$TOOL" run --conf "$CONF" -- sleep 4) &
(bash "$TOOL" run --conf "$CONF" -- sleep 4) &
held_count 2
run status --conf "$CONF"
if contains "$OUT" "slot-1: held" && contains "$OUT" "slot-2: held"; then pass "two normal runs hold both slots"; else fail "two normal runs hold both slots ($OUT)"; fi
run run --conf "$CONF" --wait 0 -- true
rc_is "third run with no free slot and no wait: exit 3" 3
wait
run status --conf "$CONF"
contains "$OUT" "slot-1: free" && contains "$OUT" "slot-2: free" && pass "slots free after both finished" || fail "slots free after both finished ($OUT)"

# Heavy waits while a normal run holds a slot, then runs.
(bash "$TOOL" run --conf "$CONF" -- sleep 4) &
held_count 1
run run --conf "$CONF" --heavy --wait 1 -- true
rc_is "heavy gives up while a slot is held: exit 3" 3
run status --conf "$CONF"
contains "$OUT" "slot-2: free" && pass "heavy released what it took" || fail "heavy released what it took ($OUT)"
contains "$OUT" "heavy waiting" && fail "a heavy run that gives up drops its marker ($OUT)" \
  || pass "a heavy run that gives up drops its marker"
run run --conf "$CONF" --heavy --wait 10 -- sh -c 'exit 5'
rc_is "heavy runs once the slot frees, returns command status" 5
wait

# Heavy holds every slot.
(bash "$TOOL" run --conf "$CONF" --heavy -- sleep 4) &
held_count 2
run status --conf "$CONF"
contains "$OUT" "slot-1: held" && contains "$OUT" "slot-2: held" && pass "heavy holds all slots" || fail "heavy holds all slots ($OUT)"
run run --conf "$CONF" --wait 0 -- true
rc_is "normal run refused while heavy runs: exit 3" 3
wait

# Memory gate, its floors read from usage.conf.
SLOT_FREE_MEM_PCT=10 run run --conf "$CONF" --usage "$USAGE" --wait 1 -- true
rc_is "low memory blocks a normal run: exit 3" 3
SLOT_FREE_MEM_PCT=40 run run --conf "$CONF" --usage "$USAGE" --wait 1 -- true
rc_is "40 percent free passes the normal threshold" 0
SLOT_FREE_MEM_PCT=40 run run --conf "$CONF" --usage "$USAGE" --heavy --wait 1 -- true
rc_is "40 percent free blocks heavy (needs 50): exit 3" 3
SLOT_FREE_MEM_PCT=60 run run --conf "$CONF" --usage "$USAGE" --heavy --wait 1 -- true
rc_is "60 percent free passes heavy" 0
printf 'MIN_FREE_MEM_PCT=95\n' >"$W/hi-usage.conf"
run run --conf "$CONF" --usage "$W/hi-usage.conf" --wait 1 -- true
rc_is "usage.conf floor is honoured: exit 3" 3
contains "$OUT" "need 95%" && pass "the refusal names the usage.conf floor" \
  || fail "the refusal names the usage.conf floor ($OUT)"
run run --conf "$CONF" --usage "$W/missing-usage.conf" -- true
rc_is "a named usage file that is missing: exit 2" 2
printf 'MIN_FREE_MEM_PCT=lots\n' >"$W/bad-usage.conf"
run run --conf "$CONF" --usage "$W/bad-usage.conf" -- true
rc_is "non-numeric usage.conf floor: exit 2" 2
# A usage.conf without the floor keys falls back to today's defaults (30 light, 50 heavy).
printf 'WRAP_UP_PCT=90\n' >"$W/nokey-usage.conf"
SLOT_FREE_MEM_PCT=40 run run --conf "$CONF" --usage "$W/nokey-usage.conf" --wait 1 -- true
rc_is "key absent: light floor defaults to 30" 0
SLOT_FREE_MEM_PCT=40 run run --conf "$CONF" --usage "$W/nokey-usage.conf" --heavy --wait 1 -- true
rc_is "key absent: heavy floor defaults to 50" 3
# No usage.conf beside the tool at all: the same defaults, and no error.
mkdir "$W/bare"
cp "$TOOL" "$HERE/workspace-root.sh" "$W/bare/"
printf 'SLOTS=1\n' >"$W/bare/slot.conf"
OUT="$(SLOT_FREE_MEM_PCT=40 bash "$W/bare/slot.sh" run --wait 1 -- true 2>&1)"
RC=$?
rc_is "file absent: light floor defaults to 30" 0
OUT="$(SLOT_FREE_MEM_PCT=40 bash "$W/bare/slot.sh" run --heavy --wait 1 -- true 2>&1)"
RC=$?
rc_is "file absent: heavy floor defaults to 50" 3
# The shipped slot.conf keeps only what is not a usage threshold.
if grep -qE '^[[:space:]]*(HEAVY_)?MIN_FREE_MEM_PCT[[:space:]]*=' "$HERE/slot.conf"; then
  fail "the shipped slot.conf sets no memory floor"
else pass "the shipped slot.conf sets no memory floor"; fi
# Backward compatible: an old slot.conf that still sets a floor wins over usage.conf, with a warning
# that names the move, so an upgrade never lowers a floor a project raised.
printf 'SLOTS=1\nMIN_FREE_MEM_PCT=95\n' >"$W/hi.conf"
run run --conf "$W/hi.conf" --usage "$USAGE" --wait 1 -- true
rc_is "an old slot.conf floor still wins: exit 3" 3
contains "$OUT" "MIN_FREE_MEM_PCT" && contains "$OUT" "usage.conf" \
  && pass "an old slot.conf floor warns to move it to usage.conf" \
  || fail "an old slot.conf floor warns to move it to usage.conf ($OUT)"
run run --conf "$CONF" --usage "$USAGE" --wait 1 -- true
contains "$OUT" "warning" && fail "no warning when slot.conf sets no floor ($OUT)" \
  || pass "no warning when slot.conf sets no floor"
printf 'SLOTS=abc\n' >"$W/bad.conf"
run run --conf "$W/bad.conf" -- true
rc_is "non-numeric conf value: exit 2" 2

# Memory: the LOWEST of three readings counts; the seam takes a comma list of readings.
SLOT_FREE_MEM_PCT=60,20,70 run run --conf "$CONF" --usage "$USAGE" --wait 0 -- true
rc_is "one low reading of three blocks a normal run: exit 3" 3
contains "$OUT" "only 20% memory free" && pass "the refusal names the lowest reading" \
  || fail "the refusal names the lowest reading ($OUT)"
SLOT_FREE_MEM_PCT=70,40,60 run run --conf "$CONF" --usage "$USAGE" --wait 0 -- true
rc_is "lowest reading 40 passes the normal floor" 0
SLOT_FREE_MEM_PCT=70,40,60 run run --conf "$CONF" --usage "$USAGE" --heavy --wait 0 -- true
rc_is "lowest reading 40 blocks heavy (needs 50): exit 3" 3
SLOT_FREE_MEM_PCT=80,90,35 run status --conf "$CONF" --usage "$USAGE"
contains "$OUT" "memory: 35% free" && pass "status shows the lowest reading" \
  || fail "status shows the lowest reading ($OUT)"
# Memory is read again once a run that had to queue has its slot: what was free when it joined the
# queue may be gone. It gives the slot back and waits on.
printf '90\n' >"$W/free"
rm -f "$W/ran"
bash "$TOOL" run --conf "$CONF" --usage "$USAGE" --heavy -- sleep 2 >/dev/null 2>&1 &
HOLDER=$!
until [ -d "$W/state/slots/slot-2" ]; do sleep 0.1; done
(sleep 1 && printf '10\n' >"$W/free") &
SLOT_FREE_MEM_PCT="@$W/free" run run --conf "$CONF" --usage "$USAGE" --wait 4 -- touch "$W/ran"
wait "$HOLDER"
if [ "$RC" -eq 3 ] && [ ! -e "$W/ran" ]; then
  pass "memory gone while queued: the run does not start"
else fail "memory gone while queued: the run does not start (rc=$RC out=$OUT)"; fi
case "$OUT" in *"only 10% memory free"*) pass "memory gone while queued: says so" ;; *) fail "memory gone while queued: says so ($OUT)" ;; esac
if ls -d "$W"/state/slots/slot-* >/dev/null 2>&1; then
  fail "memory gone while queued: the slot is given back"
else pass "memory gone while queued: the slot is given back"; fi
bash "$TOOL" run --conf "$CONF" --usage "$USAGE" --heavy -- sleep 2 >/dev/null 2>&1 &
HOLDER=$!
until [ -d "$W/state/slots/slot-2" ]; do sleep 0.1; done
printf '90\n' >"$W/free"
(sleep 1 && printf '10\n' >"$W/free" && sleep 3 && printf '90\n' >"$W/free") &
SLOT_FREE_MEM_PCT="@$W/free" run run --conf "$CONF" --usage "$USAGE" --wait 20 -- touch "$W/ran"
wait "$HOLDER"
if [ "$RC" -eq 0 ] && [ -e "$W/ran" ]; then
  pass "memory back again: the run starts"
else fail "memory back again: the run starts (rc=$RC out=$OUT)"; fi

# The ceiling on memory plus swap in use: off at 0, and beside the floors, never in their place.
printf 'MAX_RAM_SWAP_USED_GB=35\n' >"$W/ceiling.conf"
SLOT_USED_GB=36 run run --conf "$CONF" --usage "$W/ceiling.conf" -- true
rc_is "memory plus swap in use above the ceiling: exit 3" 3
case "$OUT" in *"36 GB of memory and swap in use"*35*) pass "the ceiling: names both figures" ;; *) fail "the ceiling: names both figures ($OUT)" ;; esac
SLOT_USED_GB=35 run run --conf "$CONF" --usage "$W/ceiling.conf" -- true
rc_is "at the ceiling: runs" 0
SLOT_FREE_MEM_PCT=10 SLOT_USED_GB=1 run run --conf "$CONF" --usage "$W/ceiling.conf" -- true
rc_is "under the ceiling, below the floor: exit 3 all the same" 3
SLOT_USED_GB=99 run run --conf "$CONF" --usage "$USAGE" -- true
rc_is "no ceiling set: not gated on it" 0
SLOT_USED_GB=12 run status --conf "$CONF" --usage "$W/ceiling.conf"
case "$OUT" in *"in use: 12 GB of memory and swap (ceiling 35)"*) pass "status: prints the ceiling" ;; *) fail "status: prints the ceiling ($OUT)" ;; esac
OUT="$(env -u SLOT_USED_GB bash "$TOOL" status --conf "$CONF" --usage "$W/ceiling.conf" 2>&1)"
if grep -qE 'in use: [0-9]+ GB of memory and swap' <<<"$OUT"; then
  pass "status: reads this machine's own figure"
else fail "status: reads this machine's own figure ($OUT)"; fi
if [ ! -r /proc/meminfo ]; then
  # A Mac set to a decimal comma prints its swap with one, and only the C locale prints a point.
  FAKE="$W/mac-bin"
  mkdir -p "$FAKE"
  printf '#!/bin/sh\necho "Mach Virtual Memory Statistics: (page size of 16384 bytes)"\necho "Pages active: 61036."\n' >"$FAKE/vm_stat"
  # shellcheck disable=SC2016 # written for the stub, expanded when it runs
  printf '#!/bin/sh\nif [ "$LC_ALL" = C ]; then u=9000.00M; else u=9000,00M; fi\necho "total = 9216.00M  used = $u  free = 1.00M"\n' >"$FAKE/sysctl"
  printf '#!/bin/sh\necho Darwin\n' >"$FAKE/uname"
  chmod +x "$FAKE"/*
  OUT="$(env -u SLOT_USED_GB LC_ALL=de_DE.UTF-8 PATH="$FAKE:$PATH" bash "$TOOL" status --conf "$CONF" --usage "$W/ceiling.conf" 2>&1)"
  case "$OUT" in *"in use: 10 GB of memory and swap"*) pass "a decimal comma in the locale: swap still counts" ;; *) fail "a decimal comma in the locale: swap still counts ($OUT)" ;; esac
fi
SLOT_USED_GB=none run run --conf "$CONF" --usage "$W/ceiling.conf" -- true
rc_is "a ceiling with no reading: runs" 0
case "$OUT" in *"cannot read the memory and swap in use"*) pass "a ceiling with no reading: said" ;; *) fail "a ceiling with no reading: said ($OUT)" ;; esac

SLOT_FREE_MEM_PCT=60,x,70 run run --conf "$CONF" --usage "$USAGE" -- true
rc_is "a non-numeric reading in the seam: exit 2" 2

# The heavy-waiting marker: while a live heavy run waits for every slot, a light run takes
# no free slot, so a stream of light runs cannot starve it. The marker is
# <state>/slots/heavy-wait.<pid>; it is fresh while its pid is alive.
SD="$TOOL_STATE_DIR/slots"
# has_marker: 0 when any heavy-wait marker exists (a glob, never `ls | grep` under pipefail).
has_marker() {
  local f
  for f in "$SD"/heavy-wait.*; do [ -e "$f" ] && return 0; done
  return 1
}
sleep 30 &
LIVE=$!
printf 'pid=%s\n' "$LIVE" >"$SD/heavy-wait.$LIVE"
run run --conf "$CONF" --usage "$USAGE" --wait 1 -- true
rc_is "a fresh heavy marker holds a light run back: exit 3" 3
contains "$OUT" "heavy run (pid $LIVE)" && pass "the refusal names the waiting heavy run" \
  || fail "the refusal names the waiting heavy run ($OUT)"
run status --conf "$CONF" --usage "$USAGE"
contains "$OUT" "heavy waiting: pid=$LIVE" && pass "status shows the waiting heavy run" \
  || fail "status shows the waiting heavy run ($OUT)"
run run --conf "$CONF" --usage "$USAGE" --heavy --wait 1 -- true
rc_is "another heavy run is not held back by the marker" 0
kill "$LIVE" 2>/dev/null
wait "$LIVE" 2>/dev/null
run run --conf "$CONF" --usage "$USAGE" --wait 1 -- true
rc_is "a marker whose pid is gone does not hold a light run back" 0
[ ! -e "$SD/heavy-wait.$LIVE" ] && pass "a dead heavy marker is reclaimed" \
  || fail "a dead heavy marker is reclaimed"

# End to end: with 3 slots, a light run holds slot-1 and a heavy run waits for it. Slots 2 and 3
# are free, yet a new light run waits; once the heavy run has every slot its marker is gone.
printf 'SLOTS=3\n' >"$W/three.conf"
three_status() { bash "$TOOL" status --conf "$W/three.conf" --usage "$USAGE" 2>/dev/null; }
(bash "$TOOL" run --conf "$W/three.conf" --usage "$USAGE" -- sleep 3) &
LP=$!
i=0
until grep -q 'slot-1: held' <<<"$(three_status)"; do
  i=$((i + 1))
  [ "$i" -lt 100 ] || break
  sleep 0.1
done
(
  bash "$TOOL" run --conf "$W/three.conf" --usage "$USAGE" --heavy --wait 30 \
    -- sh -c "ls '$SD' >'$W/heavy-saw'" >/dev/null 2>&1
  echo "$?" >"$W/heavy-rc"
) &
HP=$!
i=0
until has_marker; do
  i=$((i + 1))
  [ "$i" -lt 100 ] || break
  sleep 0.1
done
run run --conf "$W/three.conf" --usage "$USAGE" --wait 0 -- true
rc_is "a light run waits behind a waiting heavy run though slots are free: exit 3" 3
wait "$LP" "$HP"
[ "$(cat "$W/heavy-rc" 2>/dev/null)" = 0 ] && pass "the waiting heavy run then ran" \
  || fail "the waiting heavy run then ran (rc $(cat "$W/heavy-rc" 2>/dev/null))"
grep -q '^heavy-wait\.' "$W/heavy-saw" 2>/dev/null \
  && fail "the marker is gone once the heavy run holds every slot ($(tr '\n' ' ' <"$W/heavy-saw"))" \
  || pass "the marker is gone once the heavy run holds every slot"

# A heavy run stopped while it waits drops its marker.
(bash "$TOOL" run --conf "$W/three.conf" --usage "$USAGE" -- sleep 5) &
LP=$!
i=0
until grep -q 'slot-1: held' <<<"$(three_status)"; do
  i=$((i + 1))
  [ "$i" -lt 100 ] || break
  sleep 0.1
done
(bash "$TOOL" run --conf "$W/three.conf" --usage "$USAGE" --heavy --wait 30 -- true) &
HP=$!
i=0
until has_marker; do
  i=$((i + 1))
  [ "$i" -lt 100 ] || break
  sleep 0.1
done
kill -TERM "$HP" 2>/dev/null
wait "$HP" 2>/dev/null
has_marker && fail "SIGTERM drops the heavy marker" \
  || pass "SIGTERM drops the heavy marker"
wait "$LP"

# A slot held by a dead pid is reclaimed.
sleep 0 &
DEAD=$!
wait "$DEAD" 2>/dev/null
printf 'SLOTS=1\n' >"$W/one.conf"
mkdir -p "$TOOL_STATE_DIR/slots/slot-1"
printf 'pid=%s\n' "$DEAD" >"$TOOL_STATE_DIR/slots/slot-1/meta"
run status --conf "$W/one.conf"
contains "$OUT" "dead" && pass "status flags a dead holder" || fail "status flags a dead holder ($OUT)"
run run --conf "$W/one.conf" --wait 0 -- sh -c 'exit 0'
rc_is "dead holder's slot reclaimed" 0

# A signal releases the slot.
(bash "$TOOL" run --conf "$W/one.conf" -- sleep 30) &
SP=$!
sleep 1
kill -TERM "$SP" 2>/dev/null
wait "$SP" 2>/dev/null
run status --conf "$W/one.conf"
contains "$OUT" "slot-1: free" && pass "SIGTERM releases the slot" || fail "SIGTERM releases the slot ($OUT)"

# Race: with one slot, 6 racers each do a read-modify-write that must never overlap.
: >"$W/trace"
i=0
while [ "$i" -lt 6 ]; do
  (bash "$TOOL" run --conf "$W/one.conf" --wait 60 -- sh -c "echo in >> '$W/trace'; sleep 0.2; echo out >> '$W/trace'") &
  i=$((i + 1))
done
wait
if [ "$(tr -d '\n' <"$W/trace")" = "inoutinoutinoutinoutinoutinout" ]; then pass "one slot serialises 6 racers"; else fail "one slot serialises 6 racers ($(tr '\n' ' ' <"$W/trace"))"; fi

if [ "$FAILS" -eq 0 ]; then
  echo "PASS (slot.test.sh)"
  exit 0
fi
echo "FAIL: $FAILS check(s) (slot.test.sh)"
exit 1
