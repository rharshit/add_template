#!/usr/bin/env bash
#
# slot.sh - a memory-gated semaphore for builds and test runs.
#
# Why: several sessions on one machine each start a build or a test suite, and together they run
# the machine out of memory. This tool lets only SLOTS runs go at once, and holds a run back until
# enough memory is free. A --heavy run (a full suite, an image build) takes every slot, so it runs
# alone.
#
# Usage:
#   slot.sh run [--heavy] [--wait <seconds>] [--conf <file>] [--usage <file>] -- <command> [args...]
#   slot.sh status [--conf <file>] [--usage <file>]
#
#   --heavy   take ALL slots and require HEAVY_MIN_FREE_MEM_PCT free memory
#   --wait    seconds to wait for free memory and slots (default 0 = try once)
#   --conf    slot settings file (default: slot.conf beside this script)
#   --usage   usage thresholds file (default: usage.conf beside this script; absent is fine)
#
# Settings (KEY=value lines, read with grep/sed and never sourced):
#   slot.conf   SLOTS=2                   concurrent normal runs
#   usage.conf  MIN_FREE_MEM_PCT=30       percent of memory free to start a normal run
#               HEAVY_MIN_FREE_MEM_PCT=50  the same for a heavy run
# usage.conf is the one home of the memory floors (rule 11); a missing file or key means the
# default shown. An old slot.conf that still sets a floor wins over usage.conf, with a warning to
# move it: an upgrade that ships usage.conf at the defaults must never lower a floor a project
# raised in slot.conf.
#
# Free memory: Linux /proc/meminfo (MemAvailable / MemTotal); macOS vm_stat (free + inactive +
# speculative pages) over `sysctl hw.memsize`. One reading is noisy, so the gate reads three times
# a second apart and takes the LOWEST. If none can be read a warning is printed and the run
# proceeds. Env SLOT_FREE_MEM_PCT replaces the readings with a comma list of whole numbers (one or
# more; tests use it), and the lowest of those counts the same way.
#
# Heavy-waiting marker: a heavy run that has passed its memory floor and waits for slots writes
# <state>/slots/heavy-wait.<pid>. While a marker is fresh (its pid alive), a normal run takes no
# free slot, so a stream of normal runs cannot keep a heavy run waiting for ever. The marker goes
# when the heavy run has every slot, gives up, or exits; a marker whose pid is gone is reclaimed.
# A heavy run below its memory floor writes none: holding normal runs back then would idle the
# slots without letting it start. Heavy runs do not defer to each other's markers.
#
# Slots: <state>/slots/slot-<i> directories taken with atomic mkdir (under a short mkdir mutex),
# <state> being $TOOL_STATE_DIR if set, else "<the workspace root's git directory>/tool-state"
# (workspace-root.sh). The slot's meta file records the pid of this tool; a slot whose pid is gone
# is reclaimed. A heavy run takes slots in index order and gives back what it took if it cannot get
# all of them in time. Every slot is released on every exit path (exit, INT, TERM). The root, its
# products and every worktree of one workspace share slots; separate clones and machines do not.
#
# Exit codes: the command's own status; 2 usage or config error; 3 the wait expired without a
# slot or enough free memory.

set -uo pipefail

die() {
  printf 'slot: %s\n' "$1" >&2
  exit 2
}
help() { sed -n '3,/^set /p' "$0" | sed '$d; s/^# \{0,1\}//; s/^#$//'; }

CMD="" HEAVY=0 WAIT=0 CONF="" USAGE="" ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      help
      exit 0
      ;;
    --heavy)
      HEAVY=1
      shift
      ;;
    --wait | --conf | --usage)
      [ $# -ge 2 ] || die "$1 needs a value"
      case "$1" in --wait) WAIT="$2" ;; --conf) CONF="$2" ;; *) USAGE="$2" ;; esac
      shift 2
      ;;
    --)
      shift
      ARGS=("$@")
      break
      ;;
    -*) die "unknown option: $1" ;;
    *)
      [ -z "$CMD" ] || die "unexpected argument: $1"
      CMD="$1"
      shift
      ;;
  esac
done

case "$CMD" in run | status) ;; '') die "missing command (see --help)" ;; *) die "unknown command: $CMD" ;; esac
case "$WAIT" in '' | *[!0-9]*) die "--wait must be a whole number of seconds" ;; esac
if [ "$CMD" = run ] && [ "${#ARGS[@]}" -eq 0 ]; then die "run needs -- <command> [args...]"; fi

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ -n "$CONF" ] || CONF="$TOOLS_DIR/slot.conf"
[ -f "$CONF" ] || die "config file not found: $CONF"
if [ -n "$USAGE" ]; then
  [ -f "$USAGE" ] || die "usage file not found: $USAGE"
else
  USAGE="$TOOLS_DIR/usage.conf"
fi

# conf_get <file> <KEY> <default>: last KEY=value line, spaces, quotes and a trailing comment
# stripped; the default when the file or the key is absent.
STRIP='s/^[^=]*=//; s/[[:space:]]*#.*$//; s/^[[:space:]]+//; s/[[:space:]]+$//'
STRIP="$STRIP; s/^[\"']//; s/[\"']$//"
conf_get() {
  local v=""
  [ -f "$1" ] && v="$(grep -E "^[[:space:]]*$2[[:space:]]*=" "$1" | tail -n 1 | sed -E "$STRIP")"
  [ -n "$v" ] || v="$3"
  case "$v" in *[!0-9]*) die "$2 in $1 must be a whole number (got: $v)" ;; esac
  printf '%s\n' "$v"
}
# floor_get <KEY> <default>: a floor from usage.conf, unless an old slot.conf still sets it.
floor_get() {
  if grep -qE "^[[:space:]]*$1[[:space:]]*=" "$CONF"; then
    printf 'slot: warning: %s in %s overrides usage.conf; move it to %s\n' "$1" "$CONF" "$USAGE" >&2
    conf_get "$CONF" "$1" "$2"
  else
    conf_get "$USAGE" "$1" "$2"
  fi
}
SLOTS="$(conf_get "$CONF" SLOTS 2)" || exit 2
MIN_PCT="$(floor_get MIN_FREE_MEM_PCT 30)" || exit 2
HEAVY_PCT="$(floor_get HEAVY_MIN_FREE_MEM_PCT 50)" || exit 2
[ "$SLOTS" -ge 1 ] || die "SLOTS must be at least 1"

STATE="${TOOL_STATE_DIR:-}"
if [ -z "$STATE" ]; then
  # The workspace root's git directory, so the root, its products and their worktrees share one
  # state (workspace-root.sh).
  # shellcheck source=/dev/null
  . "$(dirname "${BASH_SOURCE[0]}")/workspace-root.sh" \
    || die "cannot read tools/workspace-root.sh; set TOOL_STATE_DIR"
  WS_ROOT="$(workspace_root "$PWD")" \
    || die "not in a git repository and TOOL_STATE_DIR is unset"
  COMMON="$(env -u GIT_DIR -u GIT_WORK_TREE \
    git -C "$WS_ROOT" rev-parse --path-format=absolute --git-common-dir)" \
    || die "cannot read the git directory of $WS_ROOT; set TOOL_STATE_DIR"
  STATE="$COMMON/tool-state"
fi
SD="$STATE/slots"
mkdir -p "$SD" || die "cannot create $SD"

if [ -n "${SLOT_FREE_MEM_PCT:-}" ]; then
  case ",$SLOT_FREE_MEM_PCT," in
    *,,* | *[!0-9,]*) die "SLOT_FREE_MEM_PCT must be whole numbers, comma separated" ;;
  esac
fi

# read_mem_pct: one reading as an integer percent, or nothing when it cannot be read.
read_mem_pct() {
  local total avail ps free inact spec mem
  if [ -r /proc/meminfo ]; then
    total="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)"
    avail="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)"
    if [ -n "$total" ] && [ -n "$avail" ] && [ "$total" -gt 0 ]; then
      echo $((avail * 100 / total))
      return
    fi
  fi
  if command -v vm_stat >/dev/null 2>&1 && command -v sysctl >/dev/null 2>&1; then
    mem="$(sysctl -n hw.memsize 2>/dev/null)"
    ps="$(vm_stat | sed -n 's/.*page size of \([0-9]*\) bytes.*/\1/p' | head -n 1)"
    free="$(vm_stat | awk '/^Pages free:/ {gsub(/\./,"",$3); print $3}')"
    inact="$(vm_stat | awk '/^Pages inactive:/ {gsub(/\./,"",$3); print $3}')"
    spec="$(vm_stat | awk '/^Pages speculative:/ {gsub(/\./,"",$3); print $3}')"
    if [ -n "$mem" ] && [ -n "$ps" ] && [ "$mem" -gt 0 ]; then
      echo $(((${free:-0} + ${inact:-0} + ${spec:-0}) * ps * 100 / mem))
      return
    fi
  fi
}

# free_mem_pct: the lowest of three readings a second apart (or of the SLOT_FREE_MEM_PCT list),
# or nothing when no reading could be taken.
free_mem_pct() {
  local list="" r low="" n
  if [ -n "${SLOT_FREE_MEM_PCT:-}" ]; then
    list="$(tr ',' ' ' <<<"$SLOT_FREE_MEM_PCT")"
  else
    for n in 1 2 3; do
      [ "$n" -eq 1 ] || sleep 1
      list="$list $(read_mem_pct)"
    done
  fi
  for r in $list; do
    if [ -z "$low" ] || [ "$r" -lt "$low" ]; then low="$r"; fi
  done
  [ -z "$low" ] || printf '%s\n' "$low"
}

# --- slot bookkeeping, all under a short mkdir mutex -------------------------------------------
HAVE_MUTEX=0
mutex_take() {
  local tries=0 owner
  while ! mkdir "$SD/.mutex" 2>/dev/null; do
    tries=$((tries + 1))
    if [ $((tries % 50)) -eq 0 ]; then
      owner="$(cat "$SD/.mutex/pid" 2>/dev/null || true)"
      if [ -n "$owner" ] && ! kill -0 "$owner" 2>/dev/null; then
        rm -rf "$SD/.mutex"
        continue
      fi
    fi
    [ "$tries" -lt 3000 ] || die "could not take mutex $SD/.mutex"
    sleep 0.02 2>/dev/null || sleep 1
  done
  printf '%s\n' "$$" >"$SD/.mutex/pid"
  HAVE_MUTEX=1
}
mutex_release() {
  if [ "$HAVE_MUTEX" -eq 1 ]; then
    rm -rf "$SD/.mutex"
    HAVE_MUTEX=0
  fi
  return 0
}

holder_pid() { sed -n 's/^pid=//p' "$SD/slot-$1/meta" 2>/dev/null | head -n 1; }

MINE="" # indexes this process holds, space separated
MARKER="$SD/heavy-wait.$$"
HAVE_MARKER=0
marker_drop() {
  if [ "$HAVE_MARKER" -eq 1 ]; then
    rm -f "$MARKER"
    HAVE_MARKER=0
  fi
  return 0
}

# heavy_waiting: 0, with HEAVY_AHEAD set to its pid, when another live heavy run waits for every
# slot. A marker whose pid is gone is removed. Called under the mutex.
HEAVY_AHEAD=""
heavy_waiting() {
  local f pid
  HEAVY_AHEAD=""
  for f in "$SD"/heavy-wait.*; do
    [ -f "$f" ] || continue
    pid="$(sed -n 's/^pid=//p' "$f" | head -n 1)"
    [ "$pid" = "$$" ] && continue
    if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then
      printf 'slot: reclaimed %s from dead pid %s\n' "${f##*/}" "${pid:-unknown}" >&2
      rm -f "$f"
      continue
    fi
    HEAVY_AHEAD="$pid"
    return 0
  done
  return 1
}
release_all() {
  local i
  for i in $MINE; do
    [ "$(holder_pid "$i")" = "$$" ] && rm -rf "${SD:?}/slot-$i"
  done
  MINE=""
}

# try_take <i>: take slot i if free or held by a dead pid. 0 taken, 1 busy. A normal run takes
# nothing while a heavy run waits (checked under the same mutex the heavy run writes under).
try_take() {
  local i="$1" pid
  mutex_take
  if [ "$HEAVY" -eq 0 ] && heavy_waiting; then
    mutex_release
    return 1
  fi
  if [ -d "$SD/slot-$i" ]; then
    pid="$(holder_pid "$i")"
    if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then
      printf 'slot: reclaimed slot-%s from dead pid %s\n' "$i" "$pid" >&2
      rm -rf "${SD:?}/slot-$i"
    fi
  fi
  if mkdir "$SD/slot-$i" 2>/dev/null; then
    printf 'pid=%s\n' "$$" >"$SD/slot-$i/meta"
    MINE="$MINE $i"
    mutex_release
    return 0
  fi
  mutex_release
  return 1
}

nap() { sleep 0.2 2>/dev/null || sleep 1; }

if [ "$CMD" = status ]; then
  i=1
  while [ "$i" -le "$SLOTS" ]; do
    if [ -d "$SD/slot-$i" ]; then
      pid="$(holder_pid "$i")"
      if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then
        echo "slot-$i: held by dead pid=$pid (reclaimable)"
      else echo "slot-$i: held pid=$pid"; fi
    else echo "slot-$i: free"; fi
    i=$((i + 1))
  done
  for f in "$SD"/heavy-wait.*; do
    [ -f "$f" ] || continue
    pid="$(sed -n 's/^pid=//p' "$f" | head -n 1)"
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      echo "heavy waiting: pid=$pid"
    else echo "heavy waiting: dead pid=${pid:-unknown} (reclaimable)"; fi
  done
  m="$(free_mem_pct)"
  echo "memory: ${m:-unknown}% free (normal needs $MIN_PCT, heavy needs $HEAVY_PCT)"
  exit 0
fi

# --- run ---------------------------------------------------------------------------------------
CHILD=""
on_signal() { # $1 = exit code
  [ -z "$CHILD" ] || kill "$CHILD" 2>/dev/null
  release_all
  marker_drop
  mutex_release
  exit "$1"
}
trap 'release_all; marker_drop; mutex_release' EXIT
trap 'on_signal 130' INT
trap 'on_signal 143' TERM

NEED="$MIN_PCT"
[ "$HEAVY" -eq 1 ] && NEED="$HEAVY_PCT"
END=$((SECONDS + WAIT))

# 1. Memory gate (waiting here holds no slot).
WARNED=0
while :; do
  m="$(free_mem_pct)"
  if [ -z "$m" ]; then
    [ "$WARNED" -eq 1 ] || echo "slot: warning: cannot read free memory; proceeding without the memory gate" >&2
    break
  fi
  [ "$m" -ge "$NEED" ] && break
  if [ "$SECONDS" -ge "$END" ]; then
    echo "slot: only $m% memory free, need $NEED%" >&2
    exit 3
  fi
  nap
done

# 2. Slots: one for a normal run; every one, in index order, for a heavy run.
if [ "$HEAVY" -eq 1 ]; then
  mutex_take
  printf 'pid=%s\n' "$$" >"$MARKER"
  HAVE_MARKER=1
  mutex_release
  i=1
  while [ "$i" -le "$SLOTS" ]; do
    if try_take "$i"; then
      i=$((i + 1))
      continue
    fi
    if [ "$SECONDS" -ge "$END" ]; then
      release_all
      marker_drop
      echo "slot: could not get every slot in time" >&2
      exit 3
    fi
    nap
  done
  marker_drop
else
  GOT=0
  while [ "$GOT" -eq 0 ]; do
    i=1
    while [ "$i" -le "$SLOTS" ]; do
      if try_take "$i"; then
        GOT=1
        break
      fi
      i=$((i + 1))
    done
    [ "$GOT" -eq 1 ] && break
    if [ "$SECONDS" -ge "$END" ]; then
      if [ -n "$HEAVY_AHEAD" ]; then
        echo "slot: a heavy run (pid $HEAVY_AHEAD) is waiting for every slot; it goes first" >&2
      else echo "slot: no free slot" >&2; fi
      exit 3
    fi
    nap
  done
fi

# 3. Run the command in the background and wait, so a signal reaches the trap promptly.
"${ARGS[@]}" <&0 &
CHILD=$!
wait "$CHILD"
RC=$?
CHILD=""
exit "$RC"
