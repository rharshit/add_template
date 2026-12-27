#!/usr/bin/env bash
#
# allocate-name.sh - reserve the next number in a named sequence.
#
# Why: two branches that each pick "the next issue id" or "the next migration number" by reading
# the highest one in their own tree pick the same one. This tool hands each caller a number that
# no other caller of the same sequence has been given.
#
# Scope: it serialises every checkout of ONE workspace (the counter lives under the workspace
# root's git directory, shared by the root, its products and all their worktrees). It does NOT
# coordinate separate clones, nor separate machines. Two clones still need a register footer or a
# review to catch a collision.
#
# Usage:
#   allocate-name.sh <sequence> [--prefix <text>] [--width <n>] [--floor <n>]
#                    [--floor-from <register>] [--peek]
#
#   <sequence>      name of the counter, [A-Za-z0-9._-]+
#   --prefix <text> text put before the number (for example "R-")
#   --width <n>     zero-pad the number to n digits (default: no padding)
#   --floor <n>     numbers at or below n are already used (for example a register footer);
#                   the next number is max(counter, n) + 1. n may carry a prefix as the footer
#                   writes it (`R-42`); with --prefix, the two must agree
#   --floor-from <register>
#                   take the floor from a register's used-ids footer, the first line outside a
#                   ``` fence reading "Ids at or below `R-42`" (an issues.md); refused while that
#                   value is a placeholder. With --floor too, the higher of the two counts
#   --peek          print the next name without reserving it
#
# State: <state>/allocations/<sequence>, where <state> is $TOOL_STATE_DIR if set, else
# "<the workspace root's git directory>/tool-state" (workspace-root.sh). Never committed.
#
# Concurrency: read-increment-write runs inside an atomic mkdir lock directory
# (<counter>.lock). A lock whose owner process is gone is broken after a short wait.
#
# Exit codes: 0 printed a name; 2 usage error, a --floor-from register without a usable footer,
# or not in a git repo with TOOL_STATE_DIR unset.

set -uo pipefail

die() {
  printf 'allocate-name: %s\n' "$1" >&2
  exit 2
}

SEQ="" PREFIX="" WIDTH="" FLOOR="" FLOOR_FROM="" PEEK=0
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      sed -n '3,/^set /p' "$0" | sed '$d; s/^# \{0,1\}//; s/^#$//'
      exit 0
      ;;
    --prefix | --width | --floor | --floor-from)
      [ $# -ge 2 ] || die "$1 needs a value"
      case "$1" in
        --prefix) PREFIX="$2" ;;
        --width) WIDTH="$2" ;;
        --floor) FLOOR="$2" ;;
        --floor-from) FLOOR_FROM="$2" ;;
      esac
      shift 2
      ;;
    --peek)
      PEEK=1
      shift
      ;;
    -*) die "unknown option: $1" ;;
    *)
      [ -z "$SEQ" ] || die "unexpected argument: $1"
      SEQ="$1"
      shift
      ;;
  esac
done

[ -n "$SEQ" ] || die "missing <sequence> (see --help)"
case "$SEQ" in *[!A-Za-z0-9._-]*) die "bad sequence name: $SEQ" ;; esac
case "$WIDTH" in *[!0-9]*) die "--width must be a number" ;; esac

# floor_number <source> <value>: print the number of a floor written as <n> or <PREFIX>-<n>; die
# when it is neither, or when its prefix is not the --prefix given.
floor_number() {
  case "$2" in
    '' | *[!0-9]*)
      [[ "$2" =~ ^([A-Z][A-Z0-9]*-)([0-9]+)$ ]] \
        || die "$1 must be a number or <PREFIX>-<n>, not: $2"
      if [ -n "$PREFIX" ] && [ "${BASH_REMATCH[1]}" != "$PREFIX" ]; then
        die "$1 $2 has the prefix ${BASH_REMATCH[1]}, not --prefix $PREFIX"
      fi
      printf '%s\n' "${BASH_REMATCH[2]}"
      ;;
    *) printf '%s\n' "$2" ;;
  esac
}
if [ -n "$FLOOR" ]; then FLOOR="$(floor_number --floor "$FLOOR")" || exit 2; fi
if [ -n "$FLOOR_FROM" ]; then
  [ -f "$FLOOR_FROM" ] || die "--floor-from: no such file: $FLOOR_FROM"
  FOOT="$(awk '
    /^```/ { fence = !fence; next }
    !fence && match($0, /Ids at or below `[^`]*`/) {
      print substr($0, RSTART + 17, RLENGTH - 18); exit
    }
  ' "$FLOOR_FROM")"
  [ -n "$FOOT" ] || die "--floor-from: $FLOOR_FROM has no \"Ids at or below \`N\`\" footer"
  case "$FOOT" in
    *FILL*) die "--floor-from: the footer of $FLOOR_FROM is still a placeholder: $FOOT" ;;
  esac
  N="$(floor_number "the footer of $FLOOR_FROM," "$FOOT")" || exit 2
  if [ -z "$FLOOR" ] || [ $((10#$N)) -gt $((10#$FLOOR)) ]; then FLOOR="$N"; fi
fi

# Resolve the state directory.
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
DIR="$STATE/allocations"
mkdir -p "$DIR" || die "cannot create $DIR"
COUNTER="$DIR/$SEQ"
LOCK="$COUNTER.lock"

# format <number> -> prefix + (optionally zero-padded) number.
format() {
  if [ -n "$WIDTH" ]; then
    printf '%s%0*d\n' "$PREFIX" "$WIDTH" "$1"
  else printf '%s%d\n' "$PREFIX" "$1"; fi
}

# take_lock: atomic mkdir; the owner records its pid so a dead owner's lock can be broken.
take_lock() {
  local tries=0 owner
  while ! mkdir "$LOCK" 2>/dev/null; do
    tries=$((tries + 1))
    if [ $((tries % 50)) -eq 0 ]; then
      owner="$(cat "$LOCK/pid" 2>/dev/null || true)"
      if [ -n "$owner" ] && ! kill -0 "$owner" 2>/dev/null; then
        rm -rf "$LOCK"
        continue
      fi
    fi
    [ "$tries" -lt 3000 ] || die "could not take lock $LOCK"
    sleep 0.02 2>/dev/null || sleep 1
  done
  printf '%s\n' "$$" >"$LOCK/pid"
}
release_lock() { rm -rf "$LOCK"; }

take_lock
trap release_lock EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

CUR=0
if [ -f "$COUNTER" ]; then
  CUR="$(cat "$COUNTER" 2>/dev/null)"
  case "$CUR" in '' | *[!0-9]*) CUR=0 ;; esac
fi
BASE=$((10#$CUR))
if [ -n "$FLOOR" ] && [ $((10#$FLOOR)) -gt "$BASE" ]; then BASE=$((10#$FLOOR)); fi
NEXT=$((BASE + 1))

if [ "$PEEK" -eq 0 ]; then
  printf '%s\n' "$NEXT" >"$COUNTER.tmp.$$" && mv "$COUNTER.tmp.$$" "$COUNTER" \
    || die "cannot write $COUNTER"
fi
format "$NEXT"
exit 0
