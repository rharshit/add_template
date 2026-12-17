#!/usr/bin/env bash
#
# mailbox.sh - a file mailbox for the sessions of a multi-session project (rule 08).
#
# Each session has a mailbox folder with inbox/ and read/. A message is one file, written to a
# temporary name inside the recipient's folder and renamed into inbox/, so a reader never sees half
# a message. File names start with a sequence number taken under a lock, so sorting by name is send
# order. A session keeps `watch` running and acts on each line it prints, then moves the message to
# read/ with `handled`. Nothing here is committed: the default folder is under .cursor/ledger/.
#
# Usage:  tools/mailbox.sh init SLUG...                    create the mailboxes
#         tools/mailbox.sh send FROM TO TYPE RE BODY|-     TO is a slug, a comma list, or all
#         tools/mailbox.sh list SLUG                       unread messages, oldest first
#         tools/mailbox.sh watch SLUG [--tick S] [--once]  print each new message once
#         tools/mailbox.sh handled SLUG FILE...            inbox/ -> read/, after acting on it
#         tools/mailbox.sh hold WHO REASON...              stop every send
#         tools/mailbox.sh unhold                          resume
#
# Types:  DIRECTIVE ACK QUESTION ANSWER NOTE HANDOFF BLOCKED VERIFY REPORT CLOSE
# Env:    MAILBOX_DIR  the mailbox folder; default <workspace root>/.cursor/ledger/mailbox, the
#                      primary checkout's, shared by its worktrees and products (workspace-root.sh)
# Exit:   0 done | 1 nothing to act on (handled: not in the inbox) | 2 usage, unknown mailbox or
#         type | 3 sends are on hold | 5 I/O
# Portability: bash 3.2 (macOS default) and coreutils.

set -uo pipefail

TYPES="DIRECTIVE ACK QUESTION ANSWER NOTE HANDOFF BLOCKED VERIFY REPORT CLOSE"

die() { # <code> <message words...>
  local code="$1"
  shift
  printf 'mailbox: %s\n' "$*" >&2
  exit "$code"
}
usage() {
  sed -n '/^# Usage:/,/^# Portability:/p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
}

LEDGER=''
if [ -n "${MAILBOX_DIR:-}" ]; then
  DIR="$MAILBOX_DIR"
else
  # shellcheck source=/dev/null
  . "$(dirname "${BASH_SOURCE[0]}")/workspace-root.sh" || die 2 "cannot read tools/workspace-root.sh; set MAILBOX_DIR"
  root="$(workspace_root "$PWD")" || die 2 "not in a git repository; set MAILBOX_DIR"
  LEDGER="$root/.cursor/ledger"
  DIR="$LEDGER/mailbox"
fi

exists() { [ -d "$DIR/$1/inbox" ] && [ -d "$DIR/$1/read" ]; }
need_box() { exists "$1" || die 2 "no mailbox '$1' under $DIR (run: mailbox.sh init $1)"; }
slugs() { for d in "$DIR"/*/; do [ -d "$d/inbox" ] && basename "$d"; done; }

# next_seq: print the next sequence number, allocated under a mkdir lock.
next_seq() {
  local lock="$DIR/.seq.lock" n i=0
  until mkdir "$lock" 2>/dev/null; do
    i=$((i + 1))
    [ "$i" -le 100 ] || die 5 "the sequence lock $lock has been held for 10 s"
    sleep 0.1
  done
  n="$(cat "$DIR/.seq" 2>/dev/null || echo 0)"
  case "$n" in '' | *[!0-9]*) n=0 ;; esac
  n=$((n + 1))
  printf '%s\n' "$n" >"$DIR/.seq" || {
    rmdir "$lock"
    die 5 "cannot write $DIR/.seq"
  }
  rmdir "$lock"
  printf '%s\n' "$n"
}

# summary FILE: one line per message - its path, then type, sender and subject.
summary() {
  local f="$1"
  printf '%s  %s from %s re %s\n' "$f" \
    "$(sed -n 's/^type: //p' "$f" | head -n 1)" \
    "$(sed -n 's/^from: //p' "$f" | head -n 1)" \
    "$(sed -n 's/^re: //p' "$f" | head -n 1)"
}
unread() { find "$DIR/$1/inbox" -type f -name '*.msg' 2>/dev/null | sort; }

cmd="${1:-}"
[ -n "$cmd" ] || usage
shift
case "$cmd" in
  -h | --help) usage ;;
  init)
    [ $# -ge 1 ] || usage
    # The default folder lives in the ledger; init makes the mailbox, never the ledger itself.
    [ -z "$LEDGER" ] || [ -d "$LEDGER" ] || die 2 "no ledger at $LEDGER; create the ledger first, or set MAILBOX_DIR"
    for s in "$@"; do
      case "$s" in '' | all | *[!a-z0-9-]*) die 2 "a mailbox name is lower-case letters, digits and -: '$s'" ;; esac
      mkdir -p "$DIR/$s/inbox" "$DIR/$s/read" || die 5 "cannot create $DIR/$s"
    done
    ;;
  send)
    [ $# -eq 5 ] || die 2 "send FROM TO TYPE RE BODY, or - to read the body from stdin"
    from="$1" to="$2" type="$3" re="$4"
    [ -f "$DIR/HOLD" ] && die 3 "sends are on hold: $(cat "$DIR/HOLD")"
    need_box "$from"
    case " $TYPES " in *" $type "*) ;; *) die 2 "unknown type '$type' (one of: $TYPES)" ;; esac
    if [ "$to" = all ]; then
      recipients="$(slugs | grep -vx "$from")"
    else
      recipients="$(printf '%s\n' "$to" | tr ',' '\n')"
    fi
    for r in $recipients; do need_box "$r"; done
    [ -n "$recipients" ] || die 2 "no recipient"
    if [ "$5" = - ]; then body="$(cat)"; else body="$5"; fi
    sent="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    for r in $recipients; do
      seq="$(next_seq)" || exit $?
      tmp="$(mktemp "$DIR/$r/.tmp.XXXXXX")" || die 5 "cannot write to $DIR/$r"
      printf 'id: %s\nfrom: %s\nto: %s\ntype: %s\nre: %s\nsent: %s\n\n%s\n' \
        "$seq" "$from" "$r" "$type" "$re" "$sent" "$body" >"$tmp" || die 5 "cannot write $tmp"
      name="$(printf '%010d-%s-%s.msg' "$seq" "$from" "$type")"
      mv "$tmp" "$DIR/$r/inbox/$name" || die 5 "cannot deliver to $r"
      printf 'sent %s to %s\n' "$name" "$r"
    done
    ;;
  list)
    [ $# -eq 1 ] || usage
    need_box "$1"
    unread "$1" | while IFS= read -r f; do summary "$f"; done
    ;;
  watch)
    [ $# -ge 1 ] || usage
    slug="$1"
    shift
    tick=3 once=0
    while [ $# -gt 0 ]; do
      case "$1" in
        --tick)
          tick="${2:-}"
          shift
          ;;
        --once) once=1 ;;
        *) usage ;;
      esac
      shift
    done
    case "$tick" in '' | *[!0-9]*) die 2 "--tick takes whole seconds" ;; esac
    need_box "$slug"
    seen="$DIR/$slug/.seen"
    touch "$seen" || die 5 "cannot write $seen"
    while :; do
      unread "$slug" | while IFS= read -r f; do
        b="$(basename "$f")"
        grep -qxF "$b" "$seen" && continue
        summary "$f"
        printf '%s\n' "$b" >>"$seen"
      done
      [ "$once" -eq 1 ] && break
      sleep "$tick"
    done
    ;;
  handled)
    [ $# -ge 2 ] || usage
    slug="$1"
    shift
    need_box "$slug"
    rc=0
    for f in "$@"; do
      b="$(basename "$f")"
      if [ -f "$DIR/$slug/inbox/$b" ]; then
        mv "$DIR/$slug/inbox/$b" "$DIR/$slug/read/$b" || die 5 "cannot move $b"
      else
        printf 'mailbox: %s is not in the inbox of %s\n' "$b" "$slug" >&2
        rc=1
      fi
    done
    exit "$rc"
    ;;
  hold)
    [ $# -ge 2 ] || usage
    who="$1"
    shift
    [ -d "$DIR" ] || die 2 "no mailbox folder at $DIR (run: mailbox.sh init SLUG...)"
    printf 'held by %s at %s: %s\n' "$who" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >"$DIR/HOLD" \
      || die 5 "cannot write $DIR/HOLD"
    ;;
  unhold) rm -f "$DIR/HOLD" ;;
  *) usage ;;
esac
exit 0
