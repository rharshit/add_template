#!/usr/bin/env bash
#
# test_ledger_locks.sh - exercise the atomic file-edit lock lifecycle that
# .cursor/rules/02-ledger-tracking.mdc documents, and assert the rule still documents it.
#
# The ledger lets several prompts share one working tree. Its collision-freedom rests on ONE
# primitive: an atomic `mkdir` of a lock directory under .cursor/ledger/locks/ . This test proves
# that primitive behaves on the host exactly as the rule describes - deterministic key derivation,
# atomic acquire, mutual exclusion (including a real concurrent race), heartbeat + TTL staleness,
# reclaim of a stale lock, release, independent locks for distinct paths, and the short
# registry/commit mutexes - so the documented protocol is executable rather than aspirational.
#
# It tests the MECHANISM, not a repo script (the protocol is steps an agent runs, like the guard
# directive in test_prompt_guard.sh). A final block greps both variants' rule so the test and the
# spec cannot drift apart silently.
#
# Portability: bash 3.2 (macOS default), no bash 4 features. Hashing uses shasum or sha1sum,
# whichever is present (the rule names both); the key-derivation checks skip with a note if neither
# is available, and the lock behaviour is still tested with a fixed key.
#
# Run:  bash template/tools/tests/test_ledger_locks.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_ROOT="$(cd "$TESTS_DIR/../.." && pwd)"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}

# TTLs mirror the rule: file-edit locks 30 minutes, short mutexes 5 minutes.
FILE_LOCK_TTL=$((30 * 60))

# Pick a hasher the way the rule instructs (shasum on macOS/BSD, sha1sum on Linux).
HASH=""
if command -v shasum >/dev/null 2>&1; then
  HASH="shasum"
elif command -v sha1sum >/dev/null 2>&1; then HASH="sha1sum"; fi

# key = first 16 hex of the SHA-1 of the ledger-root-relative path.
lock_key() { printf '%s' "$1" | $HASH | cut -c1-16; }

# Does a held lock's heartbeat make it stale? Echoes STALE or FRESH.
staleness() { # <heartbeat-epoch> <ttl> <now-epoch>
  local hb="$1" ttl="$2" now="$3" age=$(($3 - $1))
  [ "$age" -gt "$ttl" ] && echo STALE || echo FRESH
}

write_meta() { # <lock-dir> <path> <prompt> <state> <heartbeat>
  printf 'path: %s\nprompt: %s\nstate: %s\nheartbeat: %s\n' "$2" "$3" "$4" "$5" >"$1/meta"
}

echo "test_ledger_locks.sh"

ROOT="$(mktemp -d "${TMPDIR:-/tmp}/lock-test.XXXXXX")"
LOCKS="$ROOT/.cursor/ledger/locks"
mkdir -p "$LOCKS"
trap 'rm -rf "$ROOT"' EXIT

# --- Key derivation ------------------------------------------------------------------------
if [ -n "$HASH" ]; then
  k1="$(lock_key "src/auth/session.ts")"
  k2="$(lock_key "src/auth/session.ts")"
  k3="$(lock_key "src/api/limiter.ts")"
  [ "$k1" = "$k2" ] && pass "key: same path -> same key ($k1)" || fail "key: deterministic (got $k1 vs $k2)"
  [ "$k1" != "$k3" ] && pass "key: different path -> different key" || fail "key: path-sensitive (both $k1)"
  case "$k1" in [0-9a-f]*) [ "${#k1}" -eq 16 ] && pass "key: 16 hex chars" || fail "key: length ${#k1}" ;; *) fail "key: not hex ($k1)" ;; esac
  KEY="$k1"
else
  printf '  note - no shasum/sha1sum; skipping key-derivation checks, using a fixed key\n'
  KEY="fixedkey00000000"
fi
LOCK="$LOCKS/file-$KEY"

# --- Atomic acquire ------------------------------------------------------------------------
if mkdir "$LOCK" 2>/dev/null; then pass "acquire: mkdir a free lock succeeds"; else fail "acquire: mkdir a free lock succeeds"; fi
[ -d "$LOCK" ] && pass "acquire: lock directory exists" || fail "acquire: lock directory exists"

# --- Meta + heartbeat ----------------------------------------------------------------------
now="$(date +%s)"
write_meta "$LOCK" "src/auth/session.ts" "demo-prompt-7f3k" "editing" "$now"
hb="$(grep '^heartbeat:' "$LOCK/meta" | awk '{print $2}')"
[ "$hb" = "$now" ] && pass "meta: heartbeat written and read back" || fail "meta: heartbeat round-trip (got '$hb')"
grep -q '^prompt: demo-prompt-7f3k$' "$LOCK/meta" && pass "meta: records owning prompt" || fail "meta: records owning prompt"

# --- Mutual exclusion ----------------------------------------------------------------------
if mkdir "$LOCK" 2>/dev/null; then fail "exclude: second acquire of a held lock must fail"; else pass "exclude: second acquire of a held lock fails"; fi

# --- Staleness math ------------------------------------------------------------------------
now="$(date +%s)"
[ "$(staleness "$now" "$FILE_LOCK_TTL" "$now")" = "FRESH" ] && pass "ttl: a just-beat lock is FRESH" || fail "ttl: fresh lock classified FRESH"
old=$((now - FILE_LOCK_TTL - 100))
[ "$(staleness "$old" "$FILE_LOCK_TTL" "$now")" = "STALE" ] && pass "ttl: a lock past TTL is STALE" || fail "ttl: expired lock classified STALE"
edge=$((now - FILE_LOCK_TTL + 5))
[ "$(staleness "$edge" "$FILE_LOCK_TTL" "$now")" = "FRESH" ] && pass "ttl: just inside TTL is FRESH" || fail "ttl: boundary just inside is FRESH"

# --- Do NOT reclaim a fresh lock -----------------------------------------------------------
now="$(date +%s)"
write_meta "$LOCK" "src/auth/session.ts" "demo-prompt-7f3k" "editing" "$now"
hb="$(grep '^heartbeat:' "$LOCK/meta" | awk '{print $2}')"
if [ "$(staleness "$hb" "$FILE_LOCK_TTL" "$(date +%s)")" = "FRESH" ]; then
  pass "reclaim: a fresh lock is left alone (not reclaimed)"
else
  fail "reclaim: a fresh lock must not be reclaimable"
fi
[ -d "$LOCK" ] && pass "reclaim: fresh lock still held" || fail "reclaim: fresh lock still held"

# --- Reclaim a stale lock ------------------------------------------------------------------
stale=$(($(date +%s) - FILE_LOCK_TTL - 500))
write_meta "$LOCK" "src/auth/session.ts" "dead-session-0000" "editing" "$stale"
if [ "$(staleness "$stale" "$FILE_LOCK_TTL" "$(date +%s)")" = "STALE" ]; then
  rm -rf "$LOCK"
  if mkdir "$LOCK" 2>/dev/null; then pass "reclaim: a stale lock is reclaimed then re-acquired"; else fail "reclaim: re-acquire after reclaim"; fi
else
  fail "reclaim: stale lock not detected as stale"
fi

# --- Release then re-acquire ---------------------------------------------------------------
rm -rf "$LOCK"
[ ! -d "$LOCK" ] && pass "release: lock directory removed" || fail "release: lock directory removed"
if mkdir "$LOCK" 2>/dev/null; then pass "release: re-acquire after release succeeds"; else fail "release: re-acquire after release"; fi
rm -rf "$LOCK"

# --- Distinct paths get independent locks --------------------------------------------------
if [ -n "$HASH" ]; then
  A="$LOCKS/file-$(lock_key a/one.ts)"
  B="$LOCKS/file-$(lock_key b/two.ts)"
else
  A="$LOCKS/file-aaaa"
  B="$LOCKS/file-bbbb"
fi
if mkdir "$A" 2>/dev/null && mkdir "$B" 2>/dev/null; then pass "independent: two distinct paths lock without blocking"; else fail "independent: distinct paths should not block"; fi
rm -rf "$A" "$B"

# --- Concurrent race: exactly one winner ---------------------------------------------------
RACE="$LOCKS/file-racekey00000000"
winlog="$ROOT/winners.log"
: >"$winlog"
(mkdir "$RACE" 2>/dev/null && printf 'A\n' >>"$winlog") &
(mkdir "$RACE" 2>/dev/null && printf 'B\n' >>"$winlog") &
wait
winners="$(grep -c . "$winlog" 2>/dev/null || echo 0)"
winners="${winners:-0}"
[ "$winners" -eq 1 ] && pass "race: exactly one of two concurrent acquirers wins" || fail "race: expected 1 winner, got $winners"
[ -d "$RACE" ] && pass "race: the lock directory exists after the race" || fail "race: lock directory exists"
rm -rf "$RACE"

# --- Short mutexes: registry and commit ----------------------------------------------------
for m in registry commit; do
  M="$LOCKS/$m"
  if mkdir "$M" 2>/dev/null; then pass "mutex: acquire locks/$m"; else fail "mutex: acquire locks/$m"; fi
  if mkdir "$M" 2>/dev/null; then fail "mutex: locks/$m must exclude a second holder"; else pass "mutex: locks/$m excludes a second holder"; fi
  rm -rf "$M"
  [ ! -d "$M" ] && pass "mutex: release locks/$m" || fail "mutex: release locks/$m"
done

# --- Spec coupling: the rule still documents this mechanism ---------------------------------
for variant in single-repo superproject; do
  rule="$TEMPLATE_ROOT/$variant/.cursor/rules/09-multi-session-work.mdc"
  core="$TEMPLATE_ROOT/$variant/.cursor/rules/02-ledger-tracking.mdc"
  if [ ! -f "$rule" ]; then
    fail "$variant: 09-multi-session-work.mdc exists"
    continue
  fi
  for token in 'locks/file-' 'mkdir' 'shasum' 'heartbeat' 'FILE_LOCK_TTL' 'git worktree add' 'ledger-claims.sh'; do
    if grep -qF "$token" "$rule"; then pass "$variant: rule 09 documents '$token'"; else fail "$variant: rule 09 missing '$token'"; fi
  done
  # Reclaim judges the owner and asks the user when it cannot; release waits for the landing (NT-4).
  for stale in 'reliably means "gone"' 'an expired one is genuinely gone' 'its ledger updated'; do
    if grep -qF "$stale" "$rule"; then fail "$variant: rule 09 still says '$stale'"; else pass "$variant: rule 09 drops '$stale'"; fi
  done
  for token in 'not a liveness check' 'could not have fired' 'differs from HEAD' 'git diff --quiet HEAD'; do
    if grep -qF "$token" "$rule"; then pass "$variant: rule 09 says '$token'"; else fail "$variant: rule 09 missing '$token'"; fi
  done
  # The light core keeps path-scoped commits and leaves the lock protocol to 09.
  grep -qF 'git commit -- ' "$core" && pass "$variant: core 02 documents pathspec commits" || fail "$variant: core 02 documents pathspec commits"
  if grep -qE 'acquire_mutex|FILE_LOCK_TTL|locks/file-' "$core"; then
    fail "$variant: core 02 carries no lock protocol"
  else pass "$variant: core 02 carries no lock protocol"; fi
  grep -q 'alwaysApply: true' "$core" && pass "$variant: core 02 is always on" || fail "$variant: core 02 is always on"
done

# --- Executable snippets: the rule's own helpers, run against a scratch ledger --------------
# extract_fn <rule> <name>: print the shell function <name>() { ... } as the rule documents it.
extract_fn() { awk -v n="$2" '$0 ~ "^[ ]*"n"\\(\\) \\{" {f=1} f {print} f && /^[ ]*}[ ]*$/ {exit}' "$1"; }

for variant in single-repo superproject; do
  rule="$TEMPLATE_ROOT/$variant/.cursor/rules/09-multi-session-work.mdc"
  for fn in acquire_mutex refresh_heartbeats; do
    body="$(extract_fn "$rule" "$fn")"
    [ -n "$body" ] && pass "$variant: rule defines $fn()" || fail "$variant: rule defines $fn()"
  done
  W="$(mktemp -d "${TMPDIR:-/tmp}/ledger-snip.XXXXXX")"
  mkdir -p "$W/.cursor/ledger/locks"
  (
    cd "$W" || exit 1
    eval "$(extract_fn "$rule" acquire_mutex)"
    eval "$(extract_fn "$rule" refresh_heartbeats)"
    M=.cursor/ledger/locks/commit
    command -v acquire_mutex >/dev/null 2>&1 || {
      echo "FAILCASE acquire_mutex missing"
      exit 0
    }
    # free -> acquired
    MUTEX_TRIES=2 acquire_mutex commit p1 && echo "OKCASE free mutex acquired" || echo "FAILCASE free mutex acquired"
    # held, fresh heartbeat -> returns non-zero, lock untouched
    if MUTEX_TRIES=2 acquire_mutex commit p2; then echo "FAILCASE held mutex refused"; else echo "OKCASE held mutex refused"; fi
    grep -q 'prompt: p1' "$M/meta" && echo "OKCASE held mutex keeps its owner" || echo "FAILCASE held mutex keeps its owner"
    # held, no meta yet -> not stale, refused
    rm -rf "$M"
    mkdir "$M"
    if MUTEX_TRIES=2 acquire_mutex commit p2; then echo "FAILCASE no-meta mutex refused"; else echo "OKCASE no-meta mutex refused"; fi
    # malformed meta (no heartbeat) -> not stale, refused
    printf 'lock: commit\nprompt: p1\n' >"$M/meta"
    if MUTEX_TRIES=2 acquire_mutex commit p2; then echo "FAILCASE malformed mutex refused"; else echo "OKCASE malformed mutex refused"; fi
    # expired heartbeat -> reclaimed
    printf 'lock: commit\nprompt: p1\nheartbeat: %s\n' "$(($(date +%s) - 3600))" >"$M/meta"
    MUTEX_TRIES=2 acquire_mutex commit p2 && grep -q 'prompt: p2' "$M/meta" && echo "OKCASE expired mutex reclaimed" || echo "FAILCASE expired mutex reclaimed"
    # refresh walks every lock of the prompt, leaves others alone, repairs a missing heartbeat line
    L=.cursor/ledger/locks
    mkdir -p "$L/file-a" "$L/file-b" "$L/file-c"
    printf 'path: a\nprompt: me\nheartbeat: 1\n' >"$L/file-a/meta"
    printf 'path: b\nprompt: me\n' >"$L/file-b/meta"
    printf 'path: c\nprompt: other\nheartbeat: 1\n' >"$L/file-c/meta"
    command -v refresh_heartbeats >/dev/null 2>&1 || {
      echo "FAILCASE refresh_heartbeats missing"
      exit 0
    }
    refresh_heartbeats me
    a="$(awk '/^heartbeat:/{print $2}' "$L/file-a/meta")"
    b="$(awk '/^heartbeat:/{print $2}' "$L/file-b/meta")"
    c="$(awk '/^heartbeat:/{print $2}' "$L/file-c/meta")"
    [ "${a:-1}" -gt 1 ] && echo "OKCASE refresh: own lock a beaten" || echo "FAILCASE refresh: own lock a beaten"
    [ -n "$b" ] && [ "$b" -gt 1 ] && echo "OKCASE refresh: missing heartbeat line added" || echo "FAILCASE refresh: missing heartbeat line added"
    [ "$c" = 1 ] && echo "OKCASE refresh: another prompt's lock untouched" || echo "FAILCASE refresh: another prompt's lock untouched"
    grep -q '^path: a' "$L/file-a/meta" && echo "OKCASE refresh: other meta fields kept" || echo "FAILCASE refresh: other meta fields kept"
  ) >"$W/out" 2>&1
  while IFS= read -r line; do
    case "$line" in
      OKCASE*) pass "$variant snippet: ${line#OKCASE }" ;;
      FAILCASE*) fail "$variant snippet: ${line#FAILCASE }" ;;
    esac
  done <"$W/out"
  # The held branch of the file-lock acquire stops instead of falling through to the edit.
  if awk '/^# Acquire the file-edit lock/{f=1} f&&/^else/{e=1} e&&/exit 1|return 1/{ok=1} f&&/^fi/{exit} END{exit !ok}' "$rule"; then
    pass "$variant: held file lock stops (exit 1 in the held branch)"
  else fail "$variant: held file lock stops (exit 1 in the held branch)"; fi
  if grep -q 'mkdir ".cursor/ledger/locks/commit" 2>/dev/null || :' "$rule"; then
    fail "$variant: commit lock no longer falls through with '|| :'"
  else pass "$variant: commit lock no longer falls through with '|| :'"; fi
  rm -rf "$W"
done

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (test_ledger_locks.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (test_ledger_locks.sh)"
  exit 1
fi
