#!/usr/bin/env bash
#
# resource-lock.sh - a fair mutex for a shared resource (a test database, a device, a port).
#
# Why: several sessions working in separate git worktrees of one clone share things that cannot be
# used twice at once. A bare mkdir lock is unfair (a late arrival can jump the queue) and goes
# stale when its holder dies. This tool queues waiters first come first served and reclaims the
# lock of an owner that is gone.
#
# Usage:
#   resource-lock.sh acquire <name> --for <owner> [--wait <seconds>] [--pid <pid>]
#   resource-lock.sh release <name> --for <owner>
#   resource-lock.sh status  <name>
#
#   <name>   [A-Za-z0-9._-]+
#   --for    a label for the owner (a session or task name)
#   --wait   seconds to keep waiting for the lock (default 0 = try once)
#   --pid    the pid whose death means the owner is gone. Default: $PPID, the shell that ran this
#            tool (not the tool's own short-lived process). Tests override it.
#
# Fairness: a caller takes a numbered ticket in <state>/resource-locks/<name>/queue/ and is served
# only when it holds the lowest live ticket and nobody holds the lock. A try-once caller that is
# not served at once removes its ticket and fails, so it never blocks the queue.
#
# Liveness: the holder's <name>/held/meta records owner, pid, host and a heartbeat (epoch
# seconds; refreshed when the same owner acquires again). An owner is dead when it is on THIS host
# and `kill -0 <pid>` fails. The next acquirer reclaims a dead holder's lock and drops dead
# waiters' tickets, and prints a line saying so. An owner on another host is assumed alive.
#
# State: <state>/resource-locks/<name>, where <state> is $TOOL_STATE_DIR if set, else
# "<the workspace root's git directory>/tool-state" (workspace-root.sh): shared by the root, its
# products and every worktree of one workspace, not by separate clones. All changes happen inside an
# atomic mkdir mutex (<name>/mutex).
#
# Exit codes:
#   acquire  0 held (also when this owner already held it)   1 still held by a live owner   2 usage
#   release  0 released   1 not held by that owner (another owner's lock is never deleted)   2 usage
#   status   0 free   1 held   2 usage

set -uo pipefail

die() {
  printf 'resource-lock: %s\n' "$1" >&2
  exit 2
}
help() { sed -n '3,/^set /p' "$0" | sed '$d; s/^# \{0,1\}//; s/^#$//'; }

CMD="" NAME="" OWNER="" WAIT=0 PID="$PPID"
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      help
      exit 0
      ;;
    --for | --wait | --pid)
      [ $# -ge 2 ] || die "$1 needs a value"
      case "$1" in --for) OWNER="$2" ;; --wait) WAIT="$2" ;; --pid) PID="$2" ;; esac
      shift 2
      ;;
    -*) die "unknown option: $1" ;;
    *)
      if [ -z "$CMD" ]; then
        CMD="$1"
      elif [ -z "$NAME" ]; then
        NAME="$1"
      else die "unexpected argument: $1"; fi
      shift
      ;;
  esac
done

case "$CMD" in acquire | release | status) ;; '') die "missing command (see --help)" ;; *) die "unknown command: $CMD" ;; esac
[ -n "$NAME" ] || die "missing <name>"
case "$NAME" in *[!A-Za-z0-9._-]*) die "bad name: $NAME" ;; esac
case "$WAIT" in '' | *[!0-9]*) die "--wait must be a whole number of seconds" ;; esac
case "$PID" in '' | *[!0-9]*) die "--pid must be a number" ;; esac
if [ "$CMD" != status ]; then [ -n "$OWNER" ] || die "$CMD needs --for <owner>"; fi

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
R="$STATE/resource-locks/$NAME"
HAVE_MUTEX=0
MUTEX="$R/mutex" HELD="$R/held" QUEUE="$R/queue"
HOST="$(hostname)"
mkdir -p "$QUEUE" || die "cannot create $QUEUE"

# --- the mutex: atomic mkdir, owner pid inside so a dead owner's mutex can be broken ------------
mutex_take() {
  local tries=0 owner
  while ! mkdir "$MUTEX" 2>/dev/null; do
    tries=$((tries + 1))
    if [ $((tries % 50)) -eq 0 ]; then
      owner="$(cat "$MUTEX/pid" 2>/dev/null || true)"
      if [ -n "$owner" ] && ! kill -0 "$owner" 2>/dev/null; then
        rm -rf "$MUTEX"
        continue
      fi
    fi
    [ "$tries" -lt 3000 ] || die "could not take mutex $MUTEX"
    sleep 0.02 2>/dev/null || sleep 1
  done
  printf '%s\n' "$$" >"$MUTEX/pid"
  HAVE_MUTEX=1
}
# Only remove a mutex this process took: status and usage errors must never delete a peer's.
mutex_release() {
  [ "$HAVE_MUTEX" -eq 1 ] && rm -rf "$MUTEX"
  HAVE_MUTEX=0
}
# Told to stop, a waiter exits and takes its ticket out of the queue. A trap that only cleaned up would
# let the loop go on, and take the lock later for somebody who had gone.
TICKET=""
on_exit() {
  [ -z "$TICKET" ] || rm -f "$QUEUE/$TICKET"
  mutex_release
}
trap on_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# --- helpers (call with the mutex held, except status which only reads) ------------------------
field() { sed -n "s/^$2=//p" "$1" 2>/dev/null | head -n 1; } # field <file> <key>

# is_dead <pid> <host>: dead only when it is this host and the process is gone.
is_dead() { [ "$2" = "$HOST" ] && ! kill -0 "$1" 2>/dev/null; }

write_meta() { # write_meta <file> <owner> <pid> <host> [heartbeat]
  printf 'owner=%s\npid=%s\nhost=%s\nheartbeat=%s\n' "$2" "$3" "$4" "$(date +%s)" >"$1.tmp.$$" \
    && mv "$1.tmp.$$" "$1"
}

reap() { # drop a dead holder and dead waiters
  local t
  if [ -d "$HELD" ] && is_dead "$(field "$HELD/meta" pid)" "$(field "$HELD/meta" host)"; then
    printf 'resource-lock: reclaimed %s from dead owner %s (pid %s)\n' \
      "$NAME" "$(field "$HELD/meta" owner)" "$(field "$HELD/meta" pid)"
    rm -rf "$HELD"
  fi
  for t in "$QUEUE"/*.ticket; do
    [ -f "$t" ] || continue
    if is_dead "$(field "$t" pid)" "$(field "$t" host)"; then
      printf 'resource-lock: dropped ticket of dead waiter %s (pid %s)\n' "$(field "$t" owner)" "$(field "$t" pid)"
      rm -f "$t"
    fi
  done
}

lowest_ticket() {
  local t
  for t in "$QUEUE"/*.ticket; do [ -f "$t" ] && {
    basename "$t"
    return
  }; done
} # glob sorts; zero-padded

case "$CMD" in
  status)
    # Read-only, so no mutex: a torn read at worst shows a state that existed a moment ago.
    if [ -d "$HELD" ]; then
      printf 'held: owner=%s pid=%s host=%s heartbeat=%s\n' "$(field "$HELD/meta" owner)" \
        "$(field "$HELD/meta" pid)" "$(field "$HELD/meta" host)" "$(field "$HELD/meta" heartbeat)"
      RC=1
    else
      echo "free"
      RC=0
    fi
    for t in "$QUEUE"/*.ticket; do
      [ -f "$t" ] && printf 'waiting: ticket=%s owner=%s pid=%s\n' "$(basename "$t" .ticket)" "$(field "$t" owner)" "$(field "$t" pid)"
    done
    exit "$RC"
    ;;

  release)
    mutex_take
    if [ -d "$HELD" ] && [ "$(field "$HELD/meta" owner)" = "$OWNER" ]; then
      rm -rf "$HELD"
      echo "released $NAME"
      exit 0
    fi
    echo "resource-lock: $NAME is not held by $OWNER" >&2
    exit 1
    ;;

  acquire)
    END=$((SECONDS + WAIT))
    while :; do
      mutex_take
      reap
      if [ -d "$HELD" ] && [ "$(field "$HELD/meta" owner)" = "$OWNER" ]; then
        write_meta "$HELD/meta" "$OWNER" "$PID" "$HOST" # same owner again: refresh, keep
        [ -z "$TICKET" ] || rm -f "$QUEUE/$TICKET"
        echo "acquired $NAME (already held by $OWNER)"
        exit 0
      fi
      if [ -z "$TICKET" ]; then
        N="$(cat "$R/counter" 2>/dev/null || echo 0)"
        N=$((10#$N + 1))
        printf '%s\n' "$N" >"$R/counter"
        TICKET="$(printf '%08d' "$N").ticket"
        write_meta "$QUEUE/$TICKET" "$OWNER" "$PID" "$HOST"
      fi
      if [ ! -d "$HELD" ] && [ "$(lowest_ticket)" = "$TICKET" ]; then
        mkdir "$HELD" && write_meta "$HELD/meta" "$OWNER" "$PID" "$HOST"
        rm -f "$QUEUE/$TICKET"
        echo "acquired $NAME"
        exit 0
      fi
      if [ "$SECONDS" -ge "$END" ]; then
        rm -f "$QUEUE/$TICKET"
        echo "resource-lock: $NAME is held by $(field "$HELD/meta" owner)" >&2
        exit 1
      fi
      mutex_release
      sleep 0.2 2>/dev/null || sleep 1
    done
    ;;
esac
