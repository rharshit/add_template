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
# It tests the MECHANISM, not a repo script. The protocol itself has ONE implementation,
# tools/ledger-claims.sh, tested by tools/ledger-claims.test.sh; rule 09 shows that tool's calls and
# no hand snippet of its own (a paraphrase of a correct snippet is a new implementation). The
# final blocks grep both variants' rule so the test and the spec cannot drift apart silently.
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

# --- Short mutexes: registry and a commit mutex (one per worktree, commit-<key>) -----------
for m in registry commit-0123456789abcdef; do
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
  for token in 'locks/file-' 'mkdir' 'shasum' 'heartbeat' 'FILE_LOCK_TTL' 'git worktree add' \
    'ledger-claims.sh' 'ledger-claims.sh --take ' 'ledger-claims.sh --beat ' \
    '--take-commit' '--release-commit' 'locks/commit-<key>/'; do
    if grep -qF -- "$token" "$rule"; then pass "$variant: rule 09 documents '$token'"; else fail "$variant: rule 09 missing '$token'"; fi
  done
  # Reclaim judges the owner and asks the user when it cannot; release waits for the landing.
  for stale in 'reliably means "gone"' 'an expired one is genuinely gone' 'its ledger updated'; do
    if grep -qF "$stale" "$rule"; then fail "$variant: rule 09 still says '$stale'"; else pass "$variant: rule 09 drops '$stale'"; fi
  done
  # What keeps a session's work safe: clean -x deletes the ledger; a control uses a scratch
  # worktree; a tool is built aside and landed in one write; the ledger's session line.
  for token in 'not a liveness check' 'could not have fired' 'differs from HEAD' \
    'git diff --quiet HEAD' 'git clean -x' 'scratch worktree' 'in one write' 'session: <id>'; do
    if grep -qF "$token" "$rule"; then pass "$variant: rule 09 says '$token'"; else fail "$variant: rule 09 missing '$token'"; fi
  done
  # The coordinator may remove a stopped session's worktree once it holds no unlanded work.
  # Who may remove one is rule 07's to say; 09 keeps the coordinator's conditions.
  for token in 'stopped session' 'coordinator' 'no unlanded work' 'merge-base --is-ancestor' \
    'its tree is clean' 'Who may remove a worktree is set by'; do
    if grep -qF -- "$token" "$rule"; then
      pass "$variant: rule 09 says '$token'"
    else fail "$variant: rule 09 missing '$token'"; fi
  done
  # Each session exports LEDGER_PROMPT, which the pre-commit reads to refuse a staged path another
  # prompt's lock covers; unset, it only warns. A hand reclaim renames the stale lock aside first,
  # so of two reclaimers one wins, as the tool's own reclaim does.
  for token in 'LEDGER_PROMPT' 'only warns' 'rename the stale lock directory' \
    'through a dot-named tombstone'; do
    if grep -qF -- "$token" "$rule"; then
      pass "$variant: rule 09 says '$token'"
    else fail "$variant: rule 09 missing '$token'"; fi
  done
  # A product checked out inside a root linked worktree keeps the key of the path as spelled
  # (ledger-claims.test.sh pins it), so the superproject's rule sends a session to a product
  # worktree instead. A single repository has no products, so its rule does not say it.
  for token in 'inside a linked worktree of the root' 'not folded onto' \
    '../tools/seat-worktree.sh create <session-name>'; do
    if [ "$variant" = superproject ]; then
      if grep -qF -- "$token" "$rule"; then
        pass "$variant: rule 09 says '$token'"
      else fail "$variant: rule 09 missing '$token'"; fi
    elif grep -qF -- "$token" "$rule"; then
      fail "$variant: rule 09 has no products, yet says '$token'"
    else pass "$variant: rule 09 has no products and does not say '$token'"; fi
  done
  # The light core keeps path-scoped commits and leaves the lock protocol to 09.
  grep -qF 'git commit -- ' "$core" && pass "$variant: core 02 documents pathspec commits" || fail "$variant: core 02 documents pathspec commits"
  if grep -qE 'acquire_mutex|FILE_LOCK_TTL|locks/file-' "$core"; then
    fail "$variant: core 02 carries no lock protocol"
  else pass "$variant: core 02 carries no lock protocol"; fi
  grep -q 'alwaysApply: true' "$core" && pass "$variant: core 02 is always on" || fail "$variant: core 02 is always on"
done

# --- One implementation: the rule shows the tool's calls, never a hand snippet -------------
for variant in single-repo superproject; do
  rule="$TEMPLATE_ROOT/$variant/.cursor/rules/09-multi-session-work.mdc"
  for fn in acquire_mutex refresh_heartbeats; do
    if grep -qE "^[ ]*$fn\(\) \{" "$rule"; then
      fail "$variant: rule 09 hand-rolls $fn() beside the tool"
    else pass "$variant: rule 09 hand-rolls no $fn()"; fi
  done
  if grep -qE 'mkdir "?\.cursor/ledger/locks|rm -rf "?\.cursor/ledger/locks' "$rule"; then
    fail "$variant: rule 09 takes or removes a lock by hand"
  else pass "$variant: rule 09 takes and removes locks only through the tool"; fi
  # The held branch of the file-lock take stops instead of falling through to the edit.
  if grep -qE 'ledger-claims\.sh --take [^|]*\|\| (exit|return) 1' "$rule"; then
    pass "$variant: held file lock stops (|| exit 1 on the take)"
  else fail "$variant: held file lock stops (|| exit 1 on the take)"; fi
  # The commit mutex is bound with `if`, so a refused take never commits.
  if grep -qE '^[ ]*if \./tools/ledger-claims\.sh --take-commit ' "$rule"; then
    pass "$variant: the commit mutex take is bound with if"
  else fail "$variant: the commit mutex take is bound with if"; fi
  # --write takes the registry lock itself: a caller holding it would wait 30 s for exit 3 (A-T8).
  if grep -qiE 'under the (\*\*)?registry lock(\*\*)?,? re-derive' "$rule"; then
    fail "$variant: rule 09 still says to run --write under the registry lock"
  else pass "$variant: rule 09 never runs --write under the registry lock"; fi
  grep -qF 'takes the registry lock itself' "$rule" \
    && pass "$variant: rule 09 says --write takes the registry lock itself" \
    || fail "$variant: rule 09 says --write takes the registry lock itself"
  if grep -qF 'mkdir ".cursor/ledger/locks/commit" 2>/dev/null || :' "$rule"; then
    fail "$variant: commit lock no longer falls through with '|| :'"
  else pass "$variant: commit lock no longer falls through with '|| :'"; fi
done

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (test_ledger_locks.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (test_ledger_locks.sh)"
  exit 1
fi
