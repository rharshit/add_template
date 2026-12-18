#!/usr/bin/env bash
#
# ledger-claims.sh - take and release file-edit locks and the commit mutex, and derive claims.md.
#
# Why: several sessions write to one project (rule 09-multi-session-work). The lock directories under
# .cursor/ledger/locks/ are authoritative; claims.md is a human-readable mirror that this tool
# regenerates, so no one writes a row by hand and the mirror cannot drift unnoticed.
#
# Usage (run from the ledger root, or pass --root):
#   ledger-claims.sh [--root <dir>] [--take <path> --prompt <id>] [--release <path> --prompt <id>]
#                    [--take-commit <prompt> | --release-commit <prompt>] [--for <worktree>]
#                    [--beat <prompt>] [--write] [--check]
#   ledger-claims.sh [--root <dir>] (--take-registry <prompt> | --release-registry <prompt>)
#   Several subcommands may combine in one call; they run in the order
#   take, take-commit, release-commit, release, beat, write, check.
#
#   --take <path>     mkdir locks/file-<key>/ and write its meta (state: editing). <path> is relative
#                     to the ledger root. Held by another prompt: print the holder, exit 1. Already
#                     yours: refresh the heartbeat, exit 0.
#   --release <path>  remove the lock; only its owner may (else exit 1; not held is also exit 1),
#                     and only once the path has LANDED: while git still reports it differing from
#                     HEAD (untracked, staged or modified), the lock is kept and the exit is 1; when
#                     git cannot answer, the lock is kept and the exit is 2. Git is asked in the
#                     caller's own checkout (a linked worktree edits its own copy), and for a path
#                     folded onto a product, in the product worktree it was spelled through.
#   --take-commit <prompt>
#                     take the commit mutex of one worktree: locks/commit-<key>/, keyed on the
#                     worktree's absolute git directory, because each worktree has its own index
#                     and a commit in one never waits for a commit in another. Same rules as the
#                     registry mutex: LEDGER_MUTEX_TRIES tries 1 s apart, and only a readable
#                     heartbeat older than 300 s is stale and reclaimed. Already yours: refresh
#                     it, exit 0. Still held by a live peer: name it, exit 3. A reclaim is atomic:
#                     the stale directory is renamed to a dot-named tombstone, so of several
#                     reclaimers only one rename wins, and a mutex retaken after the staleness
#                     check is put back, never taken.
#   --release-commit <prompt>
#                     remove the commit mutex, whatever the commit did; only its holder may. Not
#                     held, or held by another prompt: say "not held", keep it, exit 1.
#   --for <worktree>  the worktree whose index the commit mutex guards (default: the current
#                     directory).
#   --take-registry <prompt>, --release-registry <prompt>
#                     the same pair for locks/registry/, held around a hand edit of prompts.md.
#                     They stand alone: --write takes the registry mutex itself, so never hold it
#                     around --write.
#   --beat <prompt>   refresh the heartbeat of every LIVE lock whose meta names the prompt, and
#                     add the line where it is missing. A lock already past its TTL (FILE_LOCK_TTL
#                     1800 s for a file lock, MUTEX_TTL 300 s for a mutex) is named and left as it
#                     was, exit 1: a peer may already be entitled to reclaim it, so a beat never
#                     revives it. Re-take it, or release it. A later --write or --check still runs.
#   --write           regenerate .cursor/ledger/claims.md from every locks/file-*/meta. It takes the
#                     registry mutex itself (LEDGER_MUTEX_TRIES tries, default 30, 1 s apart), so a
#                     caller never holds that mutex around it.
#   --check           exit 1 and print a diff if claims.md differs from what --write would produce.
#                     Also lists, without deleting or failing on them, the locks needing attention:
#                     stale (past the TTL), no meta, no heartbeat line, a heartbeat not a number.
#   --root <dir>      the ledger root (default: the workspace root of the current directory -
#                     the primary checkout, shared by its worktrees and products; workspace-root.sh).
#   -h, --help        this text.
#
# The key is the first 16 hex characters of the SHA-1 of the ledger-root-relative path, with a path
# spelled through a product's linked worktree folded onto the product's own path first.
# Rows carry no age: a relative "since" would make --check drift with the clock.
#
# Test only: LEDGER_TEST_RECLAIM_GATE=<file> pauses a mutex reclaim between its staleness check and
# its rename: the tool creates <file>.waiting, then waits up to 10 s for <file> to exist, so a
# test can order a second reclaimer inside that window. Never set it outside a test.
#
# Exit codes: 0 done / equal, 1 held, not owner, not held, not landed, an expired lock not
#             beaten, or claims.md differs,
#             2 bad usage, no ledger, --for not in a git repository, or git could not say whether
#             a released path landed, 3 a mutex (registry or commit) could not be taken, or no
#             SHA-1 hasher gave a key (nothing is taken or removed with an empty key).
# --check ends with a VERDICT line: verified | finding | could not check.

set -uo pipefail

usage() { sed -n '2,/^# --check ends/p' "$0" | sed 's/^# \{0,1\}//'; }

ROOT="" TAKE="" RELEASE="" BEAT="" PROMPT="" DO_WRITE=0 DO_CHECK=0
TAKE_COMMIT="" RELEASE_COMMIT="" COMMIT_FOR="" TAKE_REGISTRY="" RELEASE_REGISTRY=""
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --root)
      [ $# -ge 2 ] || {
        echo "--root needs a directory" >&2
        exit 2
      }
      ROOT="$2"
      shift 2
      ;;
    --take)
      [ $# -ge 2 ] || {
        echo "--take needs a path" >&2
        exit 2
      }
      TAKE="$2"
      shift 2
      ;;
    --release)
      [ $# -ge 2 ] || {
        echo "--release needs a path" >&2
        exit 2
      }
      RELEASE="$2"
      shift 2
      ;;
    --take-commit | --release-commit)
      [ $# -ge 2 ] && [ -n "$2" ] || {
        echo "$1 needs a prompt id" >&2
        exit 2
      }
      if [ "$1" = --take-commit ]; then TAKE_COMMIT="$2"; else RELEASE_COMMIT="$2"; fi
      shift 2
      ;;
    --take-registry | --release-registry)
      [ $# -ge 2 ] && [ -n "$2" ] || {
        echo "$1 needs a prompt id" >&2
        exit 2
      }
      if [ "$1" = --take-registry ]; then TAKE_REGISTRY="$2"; else RELEASE_REGISTRY="$2"; fi
      shift 2
      ;;
    --for)
      [ $# -ge 2 ] && [ -n "$2" ] || {
        echo "--for needs a worktree directory" >&2
        exit 2
      }
      COMMIT_FOR="$2"
      shift 2
      ;;
    --beat)
      [ $# -ge 2 ] || {
        echo "--beat needs a prompt id" >&2
        exit 2
      }
      BEAT="$2"
      shift 2
      ;;
    --prompt)
      [ $# -ge 2 ] || {
        echo "--prompt needs an id" >&2
        exit 2
      }
      PROMPT="$2"
      shift 2
      ;;
    --write)
      DO_WRITE=1
      shift
      ;;
    --check)
      DO_CHECK=1
      shift
      ;;
    *)
      echo "unknown option: $1" >&2
      exit 2
      ;;
  esac
done

if [ -z "$TAKE$RELEASE$BEAT$TAKE_COMMIT$RELEASE_COMMIT$TAKE_REGISTRY$RELEASE_REGISTRY" ] \
  && [ "$DO_WRITE" -eq 0 ] && [ "$DO_CHECK" -eq 0 ]; then
  echo "no subcommand given (see --help)" >&2
  exit 2
fi
if [ -n "$TAKE_COMMIT" ] && [ -n "$RELEASE_COMMIT" ]; then
  echo "--take-commit and --release-commit cannot combine" >&2
  exit 2
fi
# The registry verbs stand alone: --write takes the registry mutex itself, so a call holding it
# around --write would wait for itself.
if [ -n "$TAKE_REGISTRY$RELEASE_REGISTRY" ]; then
  n="$DO_WRITE$DO_CHECK"
  for v in "$TAKE" "$RELEASE" "$BEAT" "$TAKE_COMMIT" "$RELEASE_COMMIT" "$TAKE_REGISTRY" \
    "$RELEASE_REGISTRY"; do
    [ -z "$v" ] || n="${n}1"
  done
  if [ "$n" != 001 ]; then
    echo "--take-registry and --release-registry stand alone (--write takes it itself)" >&2
    exit 2
  fi
fi
if [ -n "$COMMIT_FOR" ] && [ -z "$TAKE_COMMIT$RELEASE_COMMIT" ]; then
  echo "--for goes with --take-commit or --release-commit" >&2
  exit 2
fi
if { [ -n "$TAKE" ] || [ -n "$RELEASE" ]; } && [ -z "$PROMPT" ]; then
  echo "--take and --release need --prompt <id>" >&2
  exit 2
fi

if [ -z "$ROOT" ]; then
  # The workspace root, not this worktree's top level: every worktree and product of one workspace
  # shares the one ledger at the primary checkout (workspace-root.sh).
  # shellcheck source=/dev/null
  . "$(dirname "${BASH_SOURCE[0]}")/workspace-root.sh" || {
    echo "cannot read tools/workspace-root.sh; pass --root" >&2
    exit 2
  }
  ROOT="$(workspace_root "$PWD")" || {
    echo "not in a git repository; pass --root" >&2
    exit 2
  }
fi
LEDGER="$ROOT/.cursor/ledger"
[ -d "$LEDGER" ] || {
  echo "no ledger at $LEDGER" >&2
  exit 2
}
LOCKS="$LEDGER/locks"
CLAIMS="$LEDGER/claims.md"
mkdir -p "$LOCKS"

FILE_LOCK_TTL=1800
MUTEX_TTL=300
now() { date +%s; }
is_epoch() { case "$1" in '' | *[!0-9]*) return 1 ;; *) return 0 ;; esac }
sha1() { if command -v shasum >/dev/null 2>&1; then shasum; else sha1sum; fi; }
# key_of <text>: the 16-hex key. With no SHA-1 hasher the key would be empty, `mkdir locks/file-`
# would succeed, and no release could ever find that lock again: refuse instead (exit 3).
key_of() {
  local key
  key="$(printf '%s' "$1" | sha1 2>/dev/null | cut -c1-16)"
  case "$key" in
    *[!0-9a-f]* | '') ;;
    *) [ "${#key}" -eq 16 ] && printf '%s\n' "$key" && return 0 ;;
  esac
  echo "no SHA-1 hasher (shasum or sha1sum) gave a key; no lock taken or removed" >&2
  return 3
}
meta_field() { awk -v k="$1:" '$1 == k { sub(/^[^ ]+ /, ""); print; exit }' "$2" 2>/dev/null; }

# canon_path <ledger-root-relative path>: the CANONICAL path a lock is keyed on. A path spelled
# through a product's linked worktree (product-seat/src/x) is folded onto the product's own
# checkout (product/src/x), so two sessions editing one logical file collide at the claim and not at
# the merge. The submodule names itself through its git common directory, never by a name prefix.
# The file need not exist (a key is an identity); any other path, or one git cannot place, is kept.
canon_path() {
  local rel="${1#./}" abs dir dirp absp top common wt primary rootp rest
  abs="$ROOT/$rel"
  dir="$(dirname "$abs")"
  while [ ! -d "$dir" ] && [ "$dir" != / ] && [ "$dir" != . ]; do dir="$(dirname "$dir")"; done
  dirp="$(cd "$dir" 2>/dev/null && pwd -P)" || {
    printf '%s\n' "$rel"
    return
  }
  absp="$dirp${abs#"$dir"}"
  top="$(env -u GIT_DIR -u GIT_WORK_TREE git -C "$dirp" rev-parse --show-toplevel 2>/dev/null)"
  common="$(env -u GIT_DIR -u GIT_WORK_TREE \
    git -C "$dirp" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
  case "$common" in */.git/modules/*) ;; *) common='' ;; esac
  wt="$([ -n "$common" ] && git --git-dir="$common" config core.worktree 2>/dev/null)"
  primary="$([ -n "$wt" ] && cd "$common" && cd "$wt" 2>/dev/null && pwd -P)"
  rootp="$(cd "$ROOT" && pwd -P)"
  rest="${absp#"$top"/}"
  if [ -z "$top" ] || [ -z "$primary" ] || [ "$top" = "$primary" ] || [ "$rest" = "$absp" ]; then
    printf '%s\n' "$rel"
    return
  fi
  case "$primary/" in
    "$rootp"/*) printf '%s/%s\n' "${primary#"$rootp"/}" "$rest" ;;
    *) printf '%s\n' "$rel" ;;
  esac
}

# Rewrite (or append) the heartbeat line of one meta file, keeping every other field.
set_heartbeat() {
  local meta="$1" t
  t="$(now)"
  if grep -q '^heartbeat:' "$meta" 2>/dev/null; then
    sed "s/^heartbeat:.*/heartbeat: $t/" "$meta" >"$meta.tmp" && mv "$meta.tmp" "$meta"
  else
    printf 'heartbeat: %s\n' "$t" >>"$meta"
  fi
}

do_take() {
  local path dir holder key
  path="$(canon_path "$TAKE")"
  key="$(key_of "$path")" || return 3
  dir="$LOCKS/file-$key"
  if mkdir "$dir" 2>/dev/null; then
    printf 'path: %s\nprompt: %s\nstate: editing\nheartbeat: %s\n' "$path" "$PROMPT" "$(now)" >"$dir/meta"
    echo "took $path ($PROMPT)"
    return 0
  fi
  holder="$(meta_field prompt "$dir/meta")"
  if [ "$holder" = "$PROMPT" ]; then
    set_heartbeat "$dir/meta"
    echo "refreshed $path ($PROMPT)"
    return 0
  fi
  echo "held: $path by prompt '${holder:-unknown}' (heartbeat $(meta_field heartbeat "$dir/meta"))" >&2
  return 1
}

# caller_checkout: print the caller's own top-level checkout - the worktree of the outermost
# repository that holds the current directory, climbing out of any product submodule - when it is
# a worktree of the ledger root's repository; else print the ledger root. A session in a linked
# worktree edits its own copy of a path, and the primary's copy says nothing about it.
caller_checkout() {
  local top sp mine theirs
  top="$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE \
    git -C "$PWD" rev-parse --show-toplevel 2>/dev/null)"
  while [ -n "$top" ]; do
    sp="$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE \
      git -C "$top" rev-parse --show-superproject-working-tree 2>/dev/null)"
    [ -n "$sp" ] || break
    top="$sp"
  done
  mine="$([ -n "$top" ] && env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE \
    git -C "$top" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
  theirs="$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE \
    git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
  if [ -n "$mine" ] && [ "$mine" = "$theirs" ]; then
    printf '%s\n' "$top"
  else
    printf '%s\n' "$ROOT"
  fi
}

# landed_status <path as spelled> <canonical path>: print git's porcelain status of the path,
# asked of the checkout that owns it (the nearest existing folder, so a deleted folder or a file
# never created still gets an answer). The path resolves under the caller's own checkout
# (caller_checkout); one canon_path folded onto a product resolves where it was spelled, under the
# ledger root, which is the product worktree it names. Empty output: the path does not differ from
# HEAD. Returns 2 when git cannot answer. Not `git diff --quiet HEAD`, which passes an untracked,
# never-committed file and a dirty file inside a product asked from the root.
landed_status() {
  local base="$ROOT" abs dir
  [ "${1#./}" != "$2" ] || base="$(caller_checkout)"
  abs="$base/${1#./}"
  dir="$(dirname "$abs")"
  while [ ! -d "$dir" ] && [ "$dir" != / ] && [ "$dir" != . ]; do dir="$(dirname "$dir")"; done
  env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE \
    git -C "$dir" status --porcelain -- "${abs#"$dir"/}" 2>/dev/null || return 2
}

do_release() {
  local path dir holder st key
  path="$(canon_path "$RELEASE")"
  key="$(key_of "$path")" || return 3
  dir="$LOCKS/file-$key"
  [ -d "$dir" ] || {
    echo "not held: $path" >&2
    return 1
  }
  holder="$(meta_field prompt "$dir/meta")"
  if [ "$holder" != "$PROMPT" ]; then
    echo "not yours: $path is held by '${holder:-unknown}'" >&2
    return 1
  fi
  # Release on what LANDED, never on the attempt: a refused commit leaves the edit in the tree.
  st="$(landed_status "$RELEASE" "$path")" || {
    echo "could not check: git cannot say whether $RELEASE has landed; the lock is kept" >&2
    return 2
  }
  if [ -n "$st" ]; then
    echo "not landed: $RELEASE still differs from HEAD ($st); commit or discard it, then release" >&2
    return 1
  fi
  rm -rf "$dir"
  echo "released $path ($PROMPT)"
}

# ttl_of <lock directory name>: the TTL in seconds of that lock class (rule 09's table).
ttl_of() { case "$1" in registry | commit-*) echo "$MUTEX_TTL" ;; *) echo "$FILE_LOCK_TTL" ;; esac }

# lock_label <lock dir>: the path a lock claims, or the lock's own name for a mutex.
lock_label() {
  local p
  p="$(meta_field path "$1/meta")"
  printf '%s (locks/%s)\n' "${p:-$(basename "$1")}" "$(basename "$1")"
}

do_beat() {
  local meta dir hb ttl n=0 expired=0
  for meta in "$LOCKS"/*/meta; do
    [ -f "$meta" ] || continue
    grep -qxF -- "prompt: $BEAT" "$meta" || continue
    dir="$(dirname "$meta")"
    hb="$(meta_field heartbeat "$meta")"
    ttl="$(ttl_of "$(basename "$dir")")"
    if is_epoch "$hb" && [ "$(($(now) - hb))" -gt "$ttl" ]; then
      echo "not beaten: $(lock_label "$dir") is past its ${ttl} s TTL, so a peer may have" \
        "reclaimed it; a beat does not revive a lock - re-take it, or release it" >&2
      expired=$((expired + 1))
      continue
    fi
    set_heartbeat "$meta"
    n=$((n + 1))
  done
  echo "beat $n lock(s) for $BEAT"
  [ "$expired" -eq 0 ]
}

# lock_notes: one line per lock needing attention. Reported, never deleted: an expired heartbeat
# is evidence a session died, not proof, and a lock with no meta or no heartbeat may belong to a
# live session (rule 09, "Staleness and reclaim"). They do not change --check's verdict, which is
# about the mirror: a gate that failed on the passage of time would close on a clock.
lock_notes() {
  local dir name hb ttl holder
  for dir in "$LOCKS"/*/; do
    [ -d "$dir" ] || continue
    dir="${dir%/}"
    name="$(basename "$dir")"
    if [ ! -f "$dir/meta" ]; then
      echo "  locks/$name: no meta - an acquire caught mid-way or a crashed one; not deleted"
      continue
    fi
    holder="$(meta_field prompt "$dir/meta")"
    hb="$(meta_field heartbeat "$dir/meta")"
    ttl="$(ttl_of "$name")"
    if ! grep -q '^heartbeat:' "$dir/meta"; then
      echo "  $(lock_label "$dir") held by '${holder:-unknown}': no heartbeat line - malformed," \
        "its age cannot be judged; not deleted, its owner rewrites the meta"
    elif ! is_epoch "$hb"; then
      echo "  $(lock_label "$dir") held by '${holder:-unknown}': heartbeat '$hb' is not a number" \
        "- malformed, its age cannot be judged; not deleted, its owner rewrites the meta"
    elif [ "$(($(now) - hb))" -gt "$ttl" ]; then
      echo "  $(lock_label "$dir") held by '${holder:-unknown}': stale - heartbeat" \
        "$((($(now) - hb) / 60)) min old, past its $((ttl / 60)) min TTL; reclaim only after" \
        "rule 09's owner checks"
    fi
  done
}

# Print the claims.md this tool would write, from the lock directories.
generate() {
  cat <<'HDR'
# File edit locks

Human-readable mirror of the file-edit locks under `locks/`. Each row corresponds to a held
`locks/file-<key>/` lock. Authoritative state is the lock directory; this file is updated under the
registry lock by `tools/ledger-claims.sh --write`. Ledger-root-relative paths. See
`.cursor/rules/09-multi-session-work.mdc`.

## Claims

HDR
  local meta rows
  rows="$(
    for meta in "$LOCKS"/file-*/meta; do
      [ -f "$meta" ] || continue
      printf '%s\t%s\t%s\n' "$(meta_field path "$meta")" "$(meta_field prompt "$meta")" "$(meta_field state "$meta")"
    done | LC_ALL=C sort
  )"
  if [ -z "$rows" ]; then
    echo "- none held"
  else
    printf '%s\n' "$rows" | awk -F '\t' '{ printf "- `%s` -> [%s] state: %s\n", $1, $2, $3 }'
  fi
}

# test_pause: the test-only pause point between a reclaim's staleness check and its rename
# (LEDGER_TEST_RECLAIM_GATE, in the header). Unset, it does nothing.
test_pause() {
  local gate="${LEDGER_TEST_RECLAIM_GATE:-}" n=0
  [ -n "$gate" ] || return 0
  : >"$gate.waiting"
  while [ ! -e "$gate" ] && [ "$n" -lt 100 ]; do
    sleep 0.1
    n=$((n + 1))
  done
}

# reclaim_stale <dir> <heartbeat judged stale>: remove a stale lock so the next mkdir can take it.
# Removing it in place is check-then-act: a reclaimer that judged it stale could remove the lock
# another reclaimer had just taken, and both would hold it. So the directory is renamed to a
# tombstone first - one rename succeeds, and a caller whose rename failed takes nothing on this
# pass - and the tombstone is then judged, not the path: a caller delayed between its check and its
# rename may have renamed a lock retaken meanwhile. Its heartbeat is the one judged stale: removed.
# It holds a newer meta: a live lock, put back. It holds no meta: an acquire caught mid-way,
# removed, because that acquirer's own meta write then fails and it tries again (acquire_mutex).
# The tombstone's name starts with a dot, so no lock glob (*/, */meta, file-*/meta) walks it, and
# it carries this process id, so no live peer shares it.
# Returns 0 when the stale lock is gone, 1 when a peer moved first (re-check at once), 2 when the
# stale lock could not be renamed (a failed try).
reclaim_stale() {
  local dir="$1" hb="$2" tomb name
  name=".reclaim-$(basename "$dir").$$"
  tomb="$(dirname "$dir")/$name"
  rm -rf "$tomb" # left by a dead process that had this id; renaming onto it would nest the lock
  if ! mv "$dir" "$tomb" 2>/dev/null; then
    [ "$(meta_field heartbeat "$dir/meta")" != "$hb" ] || return 2
    return 1
  fi
  if [ "$(meta_field heartbeat "$tomb/meta")" = "$hb" ] || [ ! -f "$tomb/meta" ]; then
    rm -rf "$tomb"
    return 0
  fi
  if [ ! -e "$dir" ] && mv "$tomb" "$dir" 2>/dev/null; then
    [ -e "$dir/$name" ] || return 1
    mv "$dir/$name" "$tomb" # a lock taken in between: mv nested the tombstone inside it
  fi
  echo "the lock $(basename "$dir") was retaken by '$(meta_field prompt "$tomb/meta")' after it" \
    "was judged stale, and was taken again before it could be put back; that holder has lost it" >&2
  rm -rf "$tomb"
  return 1
}

# acquire_mutex <dir> <meta lines>: a bounded mkdir mutex (LEDGER_MUTEX_TRIES tries, default 30,
# 1 s apart). Stale only on a readable heartbeat older than MUTEX_TTL: a directory with no meta is
# an acquire caught mid-way, and a meta with no heartbeat is malformed; both are waited on, never
# deleted, because deleting a live lock costs the work behind it. A stale one is reclaimed by
# reclaim_stale. The meta is created exclusively (noclobber) and read back: a write into a
# directory a reclaimer renamed away, or into one a peer made at the same path, is not a take.
acquire_mutex() {
  local dir="$1" meta="$2" i=0 tries="${LEDGER_MUTEX_TRIES:-30}" hb body="" rc
  while [ "$i" -lt "$tries" ]; do
    if mkdir "$dir" 2>/dev/null; then
      body="$(printf '%s\nheartbeat: %s' "$meta" "$(now)")"
      if (set -C && printf '%s\n' "$body" >"$dir/meta") 2>/dev/null \
        && [ "$(cat "$dir/meta" 2>/dev/null)" = "$body" ]; then
        return 0
      fi
      continue
    fi
    # Our own meta, put back by a reclaimer that renamed it before the read-back: held.
    [ -z "$body" ] || [ "$(cat "$dir/meta" 2>/dev/null)" != "$body" ] || return 0
    hb="$(meta_field heartbeat "$dir/meta")"
    if is_epoch "$hb" && [ "$(($(now) - hb))" -gt "$MUTEX_TTL" ]; then
      test_pause
      reclaim_stale "$dir" "$hb"
      rc=$?
      [ "$rc" -eq 2 ] || continue
    fi
    sleep 1
    i=$((i + 1))
  done
  return 1
}

acquire_registry() {
  acquire_mutex "$LOCKS/registry" "$(printf 'lock: registry\nprompt: ledger-claims')"
}

# commit_target: print the git directory and the top level of the worktree the commit mutex
# guards, one per line. Each worktree has its own git directory and its own index.
commit_target() {
  local for="${COMMIT_FOR:-$PWD}" gd top
  gd="$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE \
    git -C "$for" rev-parse --absolute-git-dir 2>/dev/null)"
  top="$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE \
    git -C "$for" rev-parse --show-toplevel 2>/dev/null)"
  [ -n "$gd" ] || {
    echo "not a git repository: $for (pass --for <worktree>)" >&2
    return 2
  }
  printf '%s\n%s\n' "$gd" "${top:-$for}"
}

# take_mutex <dir> <prompt> <what> <meta lines>: take a named mutex for a prompt. Already the
# prompt's: refresh it. Else acquire_mutex; still held by a live peer: name it, return 3.
take_mutex() {
  local dir="$1" prompt="$2" what="$3" holder
  holder="$(meta_field prompt "$dir/meta")"
  if [ -d "$dir" ] && [ "$holder" = "$prompt" ]; then
    set_heartbeat "$dir/meta"
    echo "refreshed $what ($prompt)"
    return 0
  fi
  if acquire_mutex "$dir" "$4"; then
    echo "took $what ($prompt)"
    return 0
  fi
  holder="$(meta_field prompt "$dir/meta")"
  echo "held: $what is still held by prompt '${holder:-unknown}' (heartbeat" \
    "$(meta_field heartbeat "$dir/meta")); not taken" >&2
  return 3
}

# release_mutex <dir> <prompt> <what>: remove a named mutex, only for its holder. Not held, or
# held by another prompt: say "not held", keep it, return 1.
release_mutex() {
  local dir="$1" prompt="$2" what="$3" holder
  [ -d "$dir" ] || {
    echo "not held: no $what; nothing released" >&2
    return 1
  }
  holder="$(meta_field prompt "$dir/meta")"
  if [ "$holder" != "$prompt" ]; then
    echo "not held by $prompt: $what is held by '${holder:-unknown}'; the lock is kept" >&2
    return 1
  fi
  rm -rf "$dir"
  echo "released $what ($prompt)"
}

# commit_dir: print the commit mutex directory and the worktree it guards, one per line.
commit_dir() {
  local t gd key
  t="$(commit_target)" || return 2
  gd="$(sed -n 1p <<<"$t")"
  key="$(key_of "$gd")" || return 3
  printf '%s/commit-%s\n%s\n%s\n' "$LOCKS" "$key" "$(sed -n 2p <<<"$t")" "$gd"
}

do_take_commit() {
  local c
  c="$(commit_dir)" || return $?
  take_mutex "$(sed -n 1p <<<"$c")" "$TAKE_COMMIT" "the commit mutex for $(sed -n 2p <<<"$c")" \
    "$(printf 'lock: commit\nprompt: %s\nfor: %s\ngitdir: %s' "$TAKE_COMMIT" \
      "$(sed -n 2p <<<"$c")" "$(sed -n 3p <<<"$c")")"
}

do_release_commit() {
  local c
  c="$(commit_dir)" || return $?
  release_mutex "$(sed -n 1p <<<"$c")" "$RELEASE_COMMIT" \
    "the commit mutex for $(sed -n 2p <<<"$c")"
}

do_take_registry() {
  take_mutex "$LOCKS/registry" "$TAKE_REGISTRY" "the registry mutex" \
    "$(printf 'lock: registry\nprompt: %s' "$TAKE_REGISTRY")"
}

do_release_registry() { release_mutex "$LOCKS/registry" "$RELEASE_REGISTRY" "the registry mutex"; }

do_write() {
  local tmp="$CLAIMS.tmp.$$"
  if ! acquire_registry; then
    echo "registry mutex still held by a live peer; not writing claims.md" >&2
    return 3
  fi
  if generate >"$tmp" && mv "$tmp" "$CLAIMS"; then
    rm -rf "$LOCKS/registry"
    echo "wrote $CLAIMS"
    return 0
  fi
  rm -f "$tmp"
  rm -rf "$LOCKS/registry"
  echo "could not write claims.md" >&2
  return 2
}

do_check() {
  local tmp cur rc=0 notes
  tmp="$(mktemp "${TMPDIR:-/tmp}/claims.XXXXXX")" || {
    echo "VERDICT: could not check"
    return 2
  }
  generate >"$tmp"
  cur="$CLAIMS"
  [ -f "$cur" ] || cur=/dev/null
  if diff -u "$cur" "$tmp" >&2; then
    echo "claims.md matches the locks"
  else
    echo "claims.md differs from the locks; run --write"
    rc=1
  fi
  rm -f "$tmp"
  notes="$(lock_notes)"
  [ -z "$notes" ] || printf 'locks needing attention:\n%s\n' "$notes"
  if [ "$rc" -eq 0 ]; then echo "VERDICT: verified"; else echo "VERDICT: finding"; fi
  return "$rc"
}

rc=0
if [ -n "$TAKE" ]; then do_take || rc=$?; fi
if [ -n "$TAKE_REGISTRY" ]; then do_take_registry || rc=$?; fi
if [ -n "$RELEASE_REGISTRY" ]; then do_release_registry || rc=$?; fi
if [ "$rc" -eq 0 ] && [ -n "$TAKE_COMMIT" ]; then do_take_commit || rc=$?; fi
if [ "$rc" -eq 0 ] && [ -n "$RELEASE_COMMIT" ]; then do_release_commit || rc=$?; fi
if [ "$rc" -eq 0 ] && [ -n "$RELEASE" ]; then do_release || rc=$?; fi
# A beat that left an expired lock alone (exit 1) still lets --write and --check derive the mirror.
brc=0
if [ "$rc" -eq 0 ] && [ -n "$BEAT" ]; then do_beat || brc=$?; fi
if [ "$rc" -eq 0 ] && [ "$DO_WRITE" -eq 1 ]; then do_write || rc=$?; fi
if [ "$rc" -eq 0 ] && [ "$DO_CHECK" -eq 1 ]; then do_check || rc=$?; fi
[ "$rc" -ne 0 ] || rc="$brc"
exit "$rc"
