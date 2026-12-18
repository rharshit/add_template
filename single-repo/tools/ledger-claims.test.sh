#!/usr/bin/env bash
#
# ledger-claims.test.sh - behavioural tests for tools/ledger-claims.sh.
#
# Run:  bash tools/ledger-claims.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/ledger-claims.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/ledger-claims-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT

# The ledger root is a git repository: --release asks git whether a path has landed.
R="$W/root"
mkdir -p "$R/.cursor/ledger" "$R/src"
env -u GIT_DIR -u GIT_INDEX_FILE git init -q "$R"
run() {
  OUT="$(bash "$TOOL" --root "$R" "$@" 2>&1)"
  RC=$?
}
sha() { if command -v shasum >/dev/null 2>&1; then shasum; else sha1sum; fi; }
lockdir() { printf '%s/.cursor/ledger/locks/file-%s' "$R" "$(printf '%s' "$1" | sha | cut -c1-16)"; }
CLAIMS="$R/.cursor/ledger/claims.md"

echo "ledger-claims.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

# --- take ---
run --take src/a.ts --prompt p1
[ "$RC" -eq 0 ] && pass "take: exit 0" || fail "take: exit 0 (rc=$RC out=$OUT)"
L="$(lockdir src/a.ts)"
[ -d "$L" ] && pass "take: lock dir at the sha1 key" || fail "take: lock dir at the sha1 key"
M="$(cat "$L/meta" 2>/dev/null)"
contains "$M" "path: src/a.ts" && contains "$M" "prompt: p1" && contains "$M" "state: editing" \
  && contains "$M" "heartbeat: " && pass "take: meta fields" || fail "take: meta fields ($M)"

run --take src/a.ts --prompt p2
[ "$RC" -eq 1 ] && pass "take: held by another -> 1" || fail "take: held by another -> 1 (rc=$RC)"
contains "$OUT" "p1" && pass "take: prints the holder" || fail "take: prints the holder ($OUT)"

# Age the heartbeat, then a re-take by the owner refreshes it.
sed 's/^heartbeat:.*/heartbeat: 1/' "$L/meta" >"$L/meta.tmp" && mv "$L/meta.tmp" "$L/meta"
run --take src/a.ts --prompt p1
HB="$(awk '/^heartbeat:/{print $2}' "$L/meta")"
{ [ "$RC" -eq 0 ] && [ "$HB" -gt 1000 ]; } && pass "take: own lock refreshed, exit 0" || fail "take: own lock refreshed (rc=$RC hb=$HB)"

# --- release ---
run --release src/a.ts --prompt p2
{ [ "$RC" -eq 1 ] && [ -d "$L" ]; } && pass "release: wrong owner refused" || fail "release: wrong owner refused (rc=$RC)"
run --release src/a.ts --prompt p1
{ [ "$RC" -eq 0 ] && [ ! -d "$L" ]; } && pass "release: owner removes lock" || fail "release: owner removes lock (rc=$RC)"
run --release src/a.ts --prompt p1
[ "$RC" -eq 1 ] && pass "release: not held -> 1" || fail "release: not held -> 1 (rc=$RC)"

# --- beat ---
run --take src/b.ts --prompt p1
run --take src/c.ts --prompt p1
run --take src/d.ts --prompt p2
run --take src/old.ts --prompt p1
# b is live but ageing (a minute old); old is past the 30-minute FILE_LOCK_TTL; d is another's.
T60=$(($(date +%s) - 60))
for f in src/b.ts src/c.ts src/d.ts src/old.ts; do
  sed 's/^heartbeat:.*/heartbeat: 1/' "$(lockdir "$f")/meta" >"$W/m" && mv "$W/m" "$(lockdir "$f")/meta"
done
sed "s/^heartbeat:.*/heartbeat: $T60/" "$(lockdir src/b.ts)/meta" >"$W/m" \
  && mv "$W/m" "$(lockdir src/b.ts)/meta"
# Break c: remove its heartbeat line entirely.
grep -v '^heartbeat:' "$(lockdir src/c.ts)/meta" >"$W/m" && mv "$W/m" "$(lockdir src/c.ts)/meta"
run --beat p1
hb() { awk '/^heartbeat:/{print $2}' "$(lockdir "$1")/meta"; }
[ "$(hb src/b.ts)" -gt "$T60" ] && pass "beat: own live lock refreshed" || fail "beat: live refresh"
# A lock past its TTL may already be reclaimable by a peer: a beat must not bring it back to life.
[ "$RC" -eq 1 ] && [ "$(hb src/old.ts)" = "1" ] && contains "$OUT" "src/old.ts" \
  && pass "beat: an expired lock is reported, not revived (exit 1)" \
  || fail "beat: an expired lock is reported, not revived (rc=$RC hb=$(hb src/old.ts) out=$OUT)"
[ "$(hb src/c.ts)" -gt 1000 ] && pass "beat: missing heartbeat repaired" || fail "beat: missing heartbeat repaired"
[ "$(hb src/d.ts)" = "1" ] && pass "beat: other prompt untouched" || fail "beat: other prompt untouched"
contains "$(cat "$(lockdir src/b.ts)/meta")" "state: editing" && pass "beat: other fields kept" || fail "beat: other fields kept"

# --- write / check ---
run --write
[ "$RC" -eq 0 ] && [ -f "$CLAIMS" ] && pass "write: creates claims.md" || fail "write: creates claims.md (rc=$RC out=$OUT)"
C="$(cat "$CLAIMS")"
contains "$C" "# File edit locks" && contains "$C" "## Claims" && pass "write: header text" || fail "write: header text"
contains "$C" '`src/b.ts` -> [p1] state: editing' && contains "$C" '`src/d.ts` -> [p2] state: editing' \
  && pass "write: one row per lock" || fail "write: one row per lock ($C)"
LN_B="$(grep -n 'src/b.ts' "$CLAIMS" | cut -d: -f1)"
LN_D="$(grep -n 'src/d.ts' "$CLAIMS" | cut -d: -f1)"
[ "$LN_B" -lt "$LN_D" ] && pass "write: sorted by path" || fail "write: sorted by path"
[ ! -d "$R/.cursor/ledger/locks/registry" ] && pass "write: registry mutex released" || fail "write: registry mutex released"
run --check
[ "$RC" -eq 0 ] && pass "check: matches after write" || fail "check: matches after write (rc=$RC out=$OUT)"

printf '%s\n' '- `hand/edit.ts` -> [x] state: editing' >>"$CLAIMS"
run --check
[ "$RC" -eq 1 ] && pass "check: hand edit detected" || fail "check: hand edit detected (rc=$RC)"
contains "$OUT" "hand/edit.ts" && pass "check: prints the diff" || fail "check: prints the diff ($OUT)"

# Combined: take + write in one call, then release + write.
run --take src/e.ts --prompt p3 --write
contains "$(cat "$CLAIMS")" "src/e.ts" && pass "combined: take then write" || fail "combined: take then write ($OUT)"
run --release src/e.ts --prompt p3 --write
contains "$(cat "$CLAIMS")" "src/e.ts" && fail "combined: release then write" || pass "combined: release then write"

# Empty claims.
for f in src/b.ts src/c.ts src/old.ts; do run --release "$f" --prompt p1; done
run --release src/d.ts --prompt p2
run --write
contains "$(cat "$CLAIMS")" "none held" && pass "write: empty shows none held" || fail "write: empty shows none held"

# Registry mutex cannot be taken -> 3 (a fresh heartbeat held by a live peer).
mkdir -p "$R/.cursor/ledger/locks/registry"
printf 'lock: registry\nprompt: peer\nheartbeat: %s\n' "$(date +%s)" >"$R/.cursor/ledger/locks/registry/meta"
OUT="$(LEDGER_MUTEX_TRIES=2 bash "$TOOL" --root "$R" --write 2>&1)"
RC=$?
[ "$RC" -eq 3 ] && pass "write: registry held -> 3" || fail "write: registry held -> 3 (rc=$RC)"
# A stale registry (heartbeat far in the past) is reclaimed.
printf 'lock: registry\nprompt: peer\nheartbeat: 1\n' >"$R/.cursor/ledger/locks/registry/meta"
run --write
[ "$RC" -eq 0 ] && pass "write: stale registry reclaimed" || fail "write: stale registry reclaimed (rc=$RC out=$OUT)"

# Two concurrent takes of one path: exactly one wins.
WINS=0
for round in 1 2 3; do
  P="race/$round.ts"
  (
    bash "$TOOL" --root "$R" --take "$P" --prompt pa >/dev/null 2>&1
    echo $? >"$W/ra"
  ) &
  (
    bash "$TOOL" --root "$R" --take "$P" --prompt pb >/dev/null 2>&1
    echo $? >"$W/rb"
  ) &
  wait
  ZEROS=0
  [ "$(cat "$W/ra")" = "0" ] && ZEROS=$((ZEROS + 1))
  [ "$(cat "$W/rb")" = "0" ] && ZEROS=$((ZEROS + 1))
  [ "$ZEROS" -eq 1 ] && WINS=$((WINS + 1))
done
[ "$WINS" -eq 3 ] && pass "race: exactly one concurrent take wins (3 rounds)" || fail "race: exactly one winner ($WINS/3)"

# Several sessions reclaiming one stale mutex at once: exactly one may win. A check-then-act
# reclaim (remove the directory, then mkdir) lets a reclaimer that judged the lock stale remove the
# lock another reclaimer has just taken, so two of them report the mutex as theirs. The reclaimers
# start at once, round after round, so the lost update shows; the paused-reclaimer case below
# makes the same window deterministic.
# entries <dir>: the names directly in <dir>, dot names included, sorted, space-separated.
entries() { find "$1" -mindepth 1 -maxdepth 1 | sed 's|.*/||' | LC_ALL=C sort | tr '\n' ' '; }
SR="$W/stale-race"
SRL="$SR/.cursor/ledger/locks"
mkdir -p "$SRL"
NREC=10
GOOD=0
SEEN=""
for round in 1 2 3 4 5; do
  rm -rf "$SRL/registry" "$W"/rr.*
  mkdir -p "$SRL/registry"
  printf 'lock: registry\nprompt: dead\nheartbeat: 1\n' >"$SRL/registry/meta"
  for i in $(seq 1 "$NREC"); do
    (
      LEDGER_MUTEX_TRIES=1 bash "$TOOL" --root "$SR" --take-registry "r$i" >/dev/null 2>&1
      echo $? >"$W/rr.$i"
    ) &
  done
  wait
  ZEROS=0 REFUSED=0 WINNER=""
  for i in $(seq 1 "$NREC"); do
    case "$(cat "$W/rr.$i" 2>/dev/null)" in
      0)
        ZEROS=$((ZEROS + 1))
        WINNER="r$i"
        ;;
      3) REFUSED=$((REFUSED + 1)) ;;
    esac
  done
  ENTRIES="$(entries "$SRL")"
  if [ "$ZEROS" -eq 1 ] && [ "$REFUSED" -eq $((NREC - 1)) ] \
    && grep -qx "prompt: $WINNER" "$SRL/registry/meta" \
    && [ "$ENTRIES" = "registry " ] && [ "$(entries "$SRL/registry")" = "meta " ]; then
    GOOD=$((GOOD + 1))
  else
    SEEN="$SEEN [round $round: $ZEROS won, $REFUSED refused, locks: $ENTRIES]"
  fi
done
[ "$GOOD" -eq 5 ] \
  && pass "reclaim race: of $NREC concurrent reclaimers exactly one wins, one meta, no tombstone" \
  || fail "reclaim race: of $NREC concurrent reclaimers exactly one wins ($GOOD/5 rounds;$SEEN)"

# --- the workspace root: no --root, from a linked worktree and from a product submodule ---
# Every checkout of one workspace must meet in one ledger, at the primary checkout.
g() { env -u GIT_DIR -u GIT_INDEX_FILE git -c user.name=t -c user.email=t@example.com -c init.defaultBranch=main -c protocol.file.allow=always "$@"; }
WS="$W/ws"
g init -q "$W/product-origin" && g -C "$W/product-origin" commit -q --allow-empty -m p
g init -q "$WS" && g -C "$WS" commit -q --allow-empty -m root
g -C "$WS" submodule add -q "$W/product-origin" product >/dev/null 2>&1 && g -C "$WS" commit -q -m sub
g -C "$WS" worktree add -q -b seat/a "$W/ws-seat" >/dev/null 2>&1
mkdir -p "$WS/.cursor/ledger"
key_dir() { printf '%s/.cursor/ledger/locks/file-%s' "$WS" "$(printf '%s' "$1" | sha | cut -c1-16)"; }
OUT="$(cd "$W/ws-seat" && bash "$TOOL" --take src/x.ts --prompt pa 2>&1)"
RC=$?
[ "$RC" -eq 0 ] && [ -d "$(key_dir src/x.ts)" ] && pass "worktree: the lock lands in the primary's ledger" \
  || fail "worktree: the lock lands in the primary's ledger (rc=$RC out=$OUT)"
[ ! -e "$W/ws-seat/.cursor/ledger" ] && pass "worktree: no private ledger grows in the worktree" \
  || fail "worktree: no private ledger grows in the worktree"
OUT="$(cd "$WS" && bash "$TOOL" --take src/x.ts --prompt pb 2>&1)"
RC=$?
[ "$RC" -eq 1 ] && contains "$OUT" "pa" && pass "primary: the worktree's lock is seen as held" \
  || fail "primary: the worktree's lock is seen as held (rc=$RC out=$OUT)"
OUT="$(cd "$WS/product" && bash "$TOOL" --take product/src/y.ts --prompt pc 2>&1)"
RC=$?
[ "$RC" -eq 0 ] && [ -d "$(key_dir product/src/y.ts)" ] && pass "product: the lock lands in the workspace's ledger" \
  || fail "product: the lock lands in the workspace's ledger (rc=$RC out=$OUT)"
[ ! -e "$WS/product/.cursor/ledger" ] && pass "product: no private ledger grows in the product" \
  || fail "product: no private ledger grows in the product"
# A product worktree spells the path through its own folder; the key is the CANONICAL product path,
# so two sessions editing one logical file collide at the claim, not at the merge. The file
# need not exist yet: a key is an identity, not a file reference.
g -C "$WS/product" worktree add -q -b seat/p "$WS/product-seat" >/dev/null 2>&1
OUT="$(cd "$WS/product-seat" && bash "$TOOL" --take product-seat/src/n.ts --prompt pe 2>&1)"
RC=$?
M="$(cat "$(key_dir product/src/n.ts)/meta" 2>/dev/null)"
[ "$RC" -eq 0 ] && contains "$M" "path: product/src/n.ts" \
  && pass "product worktree: the key folds onto the product path" \
  || fail "product worktree: the key folds onto the product path (rc=$RC out=$OUT meta=$M)"
OUT="$(cd "$WS" && bash "$TOOL" --take product/src/n.ts --prompt pf 2>&1)"
RC=$?
[ "$RC" -eq 1 ] && pass "product worktree: its lock is held for the product path" \
  || fail "product worktree: its lock is held for the product path (rc=$RC out=$OUT)"
OUT="$(cd "$WS/product-seat" && bash "$TOOL" --release product-seat/src/n.ts --prompt pe 2>&1)"
RC=$?
[ "$RC" -eq 0 ] && [ ! -d "$(key_dir product/src/n.ts)" ] && pass "product worktree: release folds too" \
  || fail "product worktree: release folds too (rc=$RC out=$OUT)"
OUT="$(cd "$WS" && bash "$TOOL" --take docs/a.md --prompt pg 2>&1)"
RC=$?
[ "$RC" -eq 0 ] && [ -d "$(key_dir docs/a.md)" ] && pass "a root path is not folded" \
  || fail "a root path is not folded (rc=$RC out=$OUT)"
# Pinned, deliberately: a product checked out inside a linked worktree of the ROOT (its git common
# directory is <ws>/.git/worktrees/<wt>/modules/<product>, not <ws>/.git/modules/<product>) is
# not folded. A path through it keeps the key of the path as spelled from the ledger root, so a
# session there and one in the product's own checkout take one logical file under two keys. Rule
# 09 sends such sessions to a product worktree instead; change this pin only with that rule.
g -C "$WS" worktree add -q -b seat/rootwt "$W/ws-rootwt" >/dev/null 2>&1
g -C "$W/ws-rootwt" submodule update --init -q -- product >/dev/null 2>&1
CMN="$(g -C "$W/ws-rootwt/product" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
SPELLED=../ws-rootwt/product/src/r.ts
OUT="$(cd "$W/ws-rootwt/product" && bash "$TOOL" --take "$SPELLED" --prompt pr 2>&1)"
RC=$?
M="$(cat "$(key_dir "$SPELLED")/meta" 2>/dev/null)"
OUT2="$(cd "$WS" && bash "$TOOL" --take product/src/r.ts --prompt pq 2>&1)"
RC2=$?
contains "$CMN" "/.git/worktrees/ws-rootwt/modules/product" \
  && [ "$RC" -eq 0 ] && contains "$M" "path: $SPELLED" && [ "$RC2" -eq 0 ] \
  && pass "pinned: a product inside a root linked worktree is not folded (keyed as spelled)" \
  || fail "pinned: a product inside a root linked worktree is not folded (common=$CMN rc=$RC
    out=$OUT meta=$M; the product path's take rc=$RC2 out=$OUT2)"
rm -rf "$(key_dir "$SPELLED")" "$(key_dir product/src/r.ts)"

# --- release only what landed: asked of the path's own checkout, never the commit's rc ---
mkdir -p "$WS/docs"
OUT="$(cd "$WS" && bash "$TOOL" --take docs/u.md --prompt ph 2>&1)"
printf 'draft\n' >"$WS/docs/u.md"
OUT="$(cd "$WS" && bash "$TOOL" --release docs/u.md --prompt ph 2>&1)"
RC=$?
[ "$RC" -eq 1 ] && [ -d "$(key_dir docs/u.md)" ] && contains "$OUT" "differs from HEAD" \
  && pass "release: an untracked, never-committed path keeps its lock" \
  || fail "release: an untracked, never-committed path keeps its lock (rc=$RC out=$OUT)"
g -C "$WS" add -- docs/u.md
OUT="$(cd "$WS" && bash "$TOOL" --release docs/u.md --prompt ph 2>&1)"
RC=$?
[ "$RC" -eq 1 ] && [ -d "$(key_dir docs/u.md)" ] && pass "release: a staged, uncommitted path keeps its lock" \
  || fail "release: a staged, uncommitted path keeps its lock (rc=$RC out=$OUT)"
g -C "$WS" commit -q -m u -- docs/u.md
OUT="$(cd "$WS" && bash "$TOOL" --release docs/u.md --prompt ph 2>&1)"
RC=$?
[ "$RC" -eq 0 ] && [ ! -d "$(key_dir docs/u.md)" ] && pass "release: a committed path is released" \
  || fail "release: a committed path is released (rc=$RC out=$OUT)"
OUT="$(cd "$WS" && bash "$TOOL" --take docs/u.md --prompt ph 2>&1)"
printf 'edit\n' >>"$WS/docs/u.md"
OUT="$(cd "$WS" && bash "$TOOL" --release docs/u.md --prompt ph 2>&1)"
RC=$?
[ "$RC" -eq 1 ] && pass "release: a modified path keeps its lock" || fail "release: a modified path keeps its lock (rc=$RC)"
g -C "$WS" checkout -q -- docs/u.md
OUT="$(cd "$WS" && bash "$TOOL" --release docs/u.md --prompt ph 2>&1)"
RC=$?
[ "$RC" -eq 0 ] && pass "release: a discarded edit is released" || fail "release: a discarded edit is released (rc=$RC out=$OUT)"
OUT="$(cd "$WS" && bash "$TOOL" --take product/m.ts --prompt ph 2>&1)"
printf 'x\n' >"$WS/product/m.ts"
OUT="$(cd "$WS" && bash "$TOOL" --release product/m.ts --prompt ph 2>&1)"
RC=$?
[ "$RC" -eq 1 ] && [ -d "$(key_dir product/m.ts)" ] \
  && pass "release: a dirty path inside a product is asked of the product and kept" \
  || fail "release: a dirty path inside a product is asked of the product and kept (rc=$RC out=$OUT)"
# The landed check asks the CALLER's checkout: a session in a linked worktree edits its own copy,
# and the primary's clean copy of the same path says nothing about it.
OUT="$(cd "$W/ws-seat" && bash "$TOOL" --take docs/w.md --prompt pw 2>&1)"
mkdir -p "$W/ws-seat/docs" && printf 'seat draft\n' >"$W/ws-seat/docs/w.md"
OUT="$(cd "$W/ws-seat" && bash "$TOOL" --release docs/w.md --prompt pw 2>&1)"
RC=$?
[ "$RC" -eq 1 ] && [ -d "$(key_dir docs/w.md)" ] && contains "$OUT" "differs from HEAD" \
  && pass "release: an edit left in a linked worktree keeps its lock" \
  || fail "release: an edit left in a linked worktree keeps its lock (rc=$RC out=$OUT)"
g -C "$W/ws-seat" add -- docs/w.md && g -C "$W/ws-seat" commit -q -m w -- docs/w.md
OUT="$(cd "$W/ws-seat" && bash "$TOOL" --release docs/w.md --prompt pw 2>&1)"
RC=$?
[ "$RC" -eq 0 ] && [ ! -d "$(key_dir docs/w.md)" ] \
  && pass "release: committed in the linked worktree, it is released" \
  || fail "release: committed in the linked worktree, it is released (rc=$RC out=$OUT)"
# A path folded onto a product is asked of the product worktree it was spelled through.
OUT="$(cd "$WS/product-seat" && bash "$TOOL" --take product-seat/src/f.ts --prompt pj 2>&1)"
mkdir -p "$WS/product-seat/src" && printf 'f\n' >"$WS/product-seat/src/f.ts"
OUT="$(cd "$WS/product-seat" && bash "$TOOL" --release product-seat/src/f.ts --prompt pj 2>&1)"
RC=$?
[ "$RC" -eq 1 ] && [ -d "$(key_dir product/src/f.ts)" ] \
  && pass "release: a folded path dirty in the product worktree keeps its lock" \
  || fail "release: a folded path dirty in the product worktree keeps its lock (rc=$RC out=$OUT)"
g -C "$WS/product-seat" add -- src/f.ts && g -C "$WS/product-seat" commit -q -m f -- src/f.ts
OUT="$(cd "$WS/product-seat" && bash "$TOOL" --release product-seat/src/f.ts --prompt pj 2>&1)"
RC=$?
[ "$RC" -eq 0 ] && [ ! -d "$(key_dir product/src/f.ts)" ] \
  && pass "release: a folded path committed in the product worktree is released" \
  || fail "release: a folded path committed in the product worktree is released (rc=$RC out=$OUT)"
mkdir -p "$W/plain/.cursor/ledger"
bash "$TOOL" --root "$W/plain" --take a.txt --prompt pi >/dev/null 2>&1
OUT="$(GIT_CEILING_DIRECTORIES="$W" bash "$TOOL" --root "$W/plain" --release a.txt --prompt pi 2>&1)"
RC=$?
[ "$RC" -eq 2 ] && [ -n "$(ls "$W/plain/.cursor/ledger/locks")" ] \
  && pass "release: outside git it cannot check, exit 2, the lock is kept" \
  || fail "release: outside git it cannot check, exit 2, the lock is kept (rc=$RC out=$OUT)"

g init -q "$W/bare-ws"
OUT="$(cd "$W/bare-ws" && bash "$TOOL" --take src/z.ts --prompt pd 2>&1)"
RC=$?
[ "$RC" -eq 2 ] && [ ! -e "$W/bare-ws/.cursor" ] && pass "no ledger at the root: exit 2, nothing created" \
  || fail "no ledger at the root: exit 2, nothing created (rc=$RC out=$OUT)"

# --- the commit mutex: one per worktree, keyed on its absolute git directory ---
# Each worktree has its own index, so a commit in one never waits for a commit in another.
CR="$W/crepo"
g init -q "$CR" && g -C "$CR" commit -q --allow-empty -m c
mkdir -p "$CR/.cursor/ledger"
g -C "$CR" worktree add -q -b seat/c "$W/crepo-seat" >/dev/null 2>&1
crun() {
  OUT="$(LEDGER_MUTEX_TRIES=2 bash "$TOOL" --root "$CR" "$@" 2>&1)"
  RC=$?
}
commit_dir() {
  local gd
  gd="$(env -u GIT_DIR -u GIT_WORK_TREE git -C "$1" rev-parse --absolute-git-dir)"
  printf '%s/.cursor/ledger/locks/commit-%s' "$CR" "$(printf '%s' "$gd" | sha | cut -c1-16)"
}
CD="$(commit_dir "$CR")"
CS="$(commit_dir "$W/crepo-seat")"
[ "$CD" != "$CS" ] && pass "commit: the primary and its worktree have different keys" \
  || fail "commit: the primary and its worktree have different keys ($CD)"
crun --take-commit p1 --for "$CR"
M="$(cat "$CD/meta" 2>/dev/null)"
[ "$RC" -eq 0 ] && contains "$M" "prompt: p1" && contains "$M" "heartbeat: " \
  && pass "take-commit: exit 0, a meta with the prompt and a heartbeat" \
  || fail "take-commit: exit 0, a meta with the prompt and a heartbeat (rc=$RC out=$OUT meta=$M)"
crun --take-commit p2 --for "$CR"
[ "$RC" -eq 3 ] && contains "$OUT" "p1" && grep -qx 'prompt: p1' "$CD/meta" \
  && pass "take-commit: held by a live peer -> 3, the holder named and kept" \
  || fail "take-commit: held by a live peer -> 3, the holder named and kept (rc=$RC out=$OUT)"
T60=$(($(date +%s) - 60))
sed "s/^heartbeat:.*/heartbeat: $T60/" "$CD/meta" >"$W/m" && mv "$W/m" "$CD/meta"
crun --take-commit p1 --for "$CR"
[ "$RC" -eq 0 ] && [ "$(awk '/^heartbeat:/{print $2}' "$CD/meta")" -gt "$T60" ] \
  && pass "take-commit: the holder's re-take refreshes it" \
  || fail "take-commit: the holder's re-take refreshes it (rc=$RC out=$OUT)"
OUT="$(cd "$W/crepo-seat" && LEDGER_MUTEX_TRIES=2 bash "$TOOL" --root "$CR" --take-commit p2 2>&1)"
RC=$?
[ "$RC" -eq 0 ] && [ -d "$CS" ] \
  && pass "take-commit: another worktree's index is free (--for defaults to the cwd)" \
  || fail "take-commit: another worktree's index is free (rc=$RC out=$OUT)"
crun --release-commit p2 --for "$CR"
[ "$RC" -ne 0 ] && [ -d "$CD" ] && contains "$OUT" "not held" && contains "$OUT" "p1" \
  && pass "release-commit: not the holder -> non-zero, 'not held', the lock kept" \
  || fail "release-commit: not the holder -> non-zero, 'not held', the lock kept (rc=$RC out=$OUT)"
crun --release-commit p1 --for "$CR"
[ "$RC" -eq 0 ] && [ ! -d "$CD" ] && pass "release-commit: the holder releases it" \
  || fail "release-commit: the holder releases it (rc=$RC out=$OUT)"
crun --release-commit p1 --for "$CR"
[ "$RC" -ne 0 ] && contains "$OUT" "not held" \
  && pass "release-commit: nothing held -> 'not held', non-zero" \
  || fail "release-commit: nothing held -> 'not held', non-zero (rc=$RC out=$OUT)"
crun --release-commit p2 --for "$W/crepo-seat"
[ "$RC" -eq 0 ] && [ ! -d "$CS" ] && pass "release-commit: per worktree" \
  || fail "release-commit: per worktree (rc=$RC out=$OUT)"
# The stale rules of the registry mutex: only a readable heartbeat past 300 s is reclaimed.
mkdir -p "$CD"
printf 'lock: commit\nprompt: dead\nheartbeat: 1\n' >"$CD/meta"
crun --take-commit p3 --for "$CR"
[ "$RC" -eq 0 ] && grep -qx 'prompt: p3' "$CD/meta" && pass "take-commit: stale mutex reclaimed" \
  || fail "take-commit: a stale mutex is reclaimed (rc=$RC out=$OUT)"
printf 'lock: commit\nprompt: peer\n' >"$CD/meta"
crun --take-commit p4 --for "$CR"
[ "$RC" -eq 3 ] && grep -qx 'prompt: peer' "$CD/meta" \
  && pass "take-commit: a mutex with no heartbeat is never stale -> 3, kept" \
  || fail "take-commit: a mutex with no heartbeat is never stale -> 3, kept (rc=$RC out=$OUT)"
rm -f "$CD/meta"
crun --take-commit p4 --for "$CR"
[ "$RC" -eq 3 ] && [ -d "$CD" ] && pass "take-commit: no meta (mid-acquire) -> 3, kept" \
  || fail "take-commit: a mutex with no meta (mid-acquire) -> 3, kept (rc=$RC out=$OUT)"
rm -rf "$CD"
# A reclaimer delayed between its staleness check and its reclaim must not take the mutex another
# reclaimer took in that delay. LEDGER_TEST_RECLAIM_GATE is the tool's test-only pause point there:
# the slow reclaimer judges the mutex stale and waits; a fast one reclaims and takes it; then the
# slow one goes on, and must find the mutex live and be refused, leaving the fast one's meta.
mkdir -p "$CD"
printf 'lock: commit\nprompt: dead\nheartbeat: 1\n' >"$CD/meta"
GATE="$W/reclaim-gate"
rm -f "$GATE" "$GATE.waiting" "$W/slow.rc"
(
  LEDGER_TEST_RECLAIM_GATE="$GATE" LEDGER_MUTEX_TRIES=1 \
    bash "$TOOL" --root "$CR" --take-commit pslow --for "$CR" >"$W/slow.out" 2>&1
  echo $? >"$W/slow.rc"
) &
n=0
while [ ! -e "$GATE.waiting" ] && [ "$n" -lt 50 ]; do
  sleep 0.1
  n=$((n + 1))
done
PAUSED=no
[ -e "$GATE.waiting" ] && PAUSED=yes
crun --take-commit pfast --for "$CR"
FAST_RC=$RC
: >"$GATE"
wait
SLOW_RC="$(cat "$W/slow.rc" 2>/dev/null)"
WHY="paused=$PAUSED fast=$FAST_RC slow=$SLOW_RC meta=$(cat "$CD/meta" 2>/dev/null)"
WHY="$WHY locks=$(entries "$CR/.cursor/ledger/locks") slow out=$(cat "$W/slow.out")"
[ "$PAUSED" = yes ] && [ "$FAST_RC" -eq 0 ] && [ "$SLOW_RC" = 3 ] \
  && grep -qx 'prompt: pfast' "$CD/meta" \
  && [ "$(entries "$CR/.cursor/ledger/locks")" = "$(basename "$CD") " ] \
  && [ "$(entries "$CD")" = "meta " ] \
  && pass "reclaim: a reclaimer paused after its check is refused the mutex retaken meanwhile" \
  || fail "reclaim: a reclaimer paused after its check is refused the mutex retaken ($WHY)"
rm -rf "$CD"
crun --take-commit p1 --for "$W/not-a-repo"
[ "$RC" -eq 2 ] && pass "take-commit: --for outside git -> 2" || fail "take-commit: --for (rc=$RC)"
crun --take-commit
[ "$RC" -eq 2 ] && pass "take-commit: no prompt -> 2" || fail "take-commit: no prompt -> 2 (rc=$RC)"
crun --for "$CR"
[ "$RC" -eq 2 ] && pass "--for alone is no subcommand -> 2" || fail "--for alone (rc=$RC)"

# --- the registry mutex for a hand edit of prompts.md: the same verbs, the same rules ---
RG="$CR/.cursor/ledger/locks/registry"
crun --take-registry p1
[ "$RC" -eq 0 ] && grep -qx 'prompt: p1' "$RG/meta" && grep -q '^heartbeat: ' "$RG/meta" \
  && pass "take-registry: exit 0, a meta with the prompt and a heartbeat" \
  || fail "take-registry: exit 0, a meta with the prompt and a heartbeat (rc=$RC out=$OUT)"
crun --take-registry p2
[ "$RC" -eq 3 ] && contains "$OUT" "p1" && pass "take-registry: held by a live peer -> 3" \
  || fail "take-registry: held by a live peer -> 3 (rc=$RC out=$OUT)"
crun --release-registry p2
[ "$RC" -eq 1 ] && [ -d "$RG" ] && contains "$OUT" "not held" \
  && pass "release-registry: not the holder -> 1, 'not held', kept" \
  || fail "release-registry: not the holder -> 1, 'not held', kept (rc=$RC out=$OUT)"
crun --release-registry p1
[ "$RC" -eq 0 ] && [ ! -d "$RG" ] && pass "release-registry: the holder releases it" \
  || fail "release-registry: the holder releases it (rc=$RC out=$OUT)"
crun --release-registry p1
[ "$RC" -eq 1 ] && contains "$OUT" "not held" && pass "release-registry: nothing held -> 1" \
  || fail "release-registry: nothing held -> 1 (rc=$RC out=$OUT)"
crun --take-registry p1 --write
[ "$RC" -eq 2 ] && [ ! -d "$RG" ] && pass "take-registry: never with --write (it waits for itself)" \
  || fail "take-registry: never combined with --write (rc=$RC out=$OUT)"

# --beat does not revive an expired commit mutex either (its TTL is 300 s).
crun --take-commit p5 --for "$CR"
sed 's/^heartbeat:.*/heartbeat: 1/' "$CD/meta" >"$W/m" && mv "$W/m" "$CD/meta"
crun --beat p5
[ "$RC" -eq 1 ] && grep -qx 'heartbeat: 1' "$CD/meta" \
  && pass "beat: an expired commit mutex is not revived" \
  || fail "beat: an expired commit mutex is not revived (rc=$RC out=$OUT)"
rm -rf "$CD"

# --- --check reports stale and malformed locks ---
CL="$CR/.cursor/ledger/locks"
crun --take src/stale.ts --prompt ps
crun --take src/nobeat.ts --prompt ps
crun --take src/badbeat.ts --prompt ps
sk() { printf '%s/file-%s' "$CL" "$(printf '%s' "$1" | sha | cut -c1-16)"; }
S="$(sk src/stale.ts)" && sed 's/^heartbeat:.*/heartbeat: 1/' "$S/meta" >"$W/m" && mv "$W/m" "$S/meta"
grep -v '^heartbeat:' "$(sk src/nobeat.ts)/meta" >"$W/m" && mv "$W/m" "$(sk src/nobeat.ts)/meta"
sed 's/^heartbeat:.*/heartbeat: yesterday/' "$(sk src/badbeat.ts)/meta" >"$W/m" \
  && mv "$W/m" "$(sk src/badbeat.ts)/meta"
mkdir -p "$CL/file-0123456789abcdef"
crun --write
crun --check
contains "$OUT" "stale" && contains "$OUT" "src/stale.ts" \
  && pass "check: reports a lock past its TTL as stale" \
  || fail "check: reports a lock past its TTL as stale (rc=$RC out=$OUT)"
contains "$OUT" "src/nobeat.ts" && contains "$OUT" "no heartbeat" \
  && pass "check: reports a meta with no heartbeat as malformed" \
  || fail "check: reports a meta with no heartbeat as malformed (rc=$RC out=$OUT)"
contains "$OUT" "src/badbeat.ts" && pass "check: reports a heartbeat that is not a number" \
  || fail "check: reports a heartbeat that is not a number (rc=$RC out=$OUT)"
contains "$OUT" "file-0123456789abcdef" && contains "$OUT" "no meta" \
  && pass "check: reports a lock directory with no meta" \
  || fail "check: reports a lock directory with no meta (rc=$RC out=$OUT)"
[ "$RC" -eq 0 ] && [ "$(printf '%s\n' "$OUT" | tail -1)" = "VERDICT: verified" ] \
  && [ -d "$(sk src/stale.ts)" ] && [ -d "$CL/file-0123456789abcdef" ] \
  && pass "check: notes keep the mirror's verdict and delete nothing" \
  || fail "check: notes keep the mirror's verdict and delete nothing (rc=$RC out=$OUT)"
rm -rf "$CL"/file-*
# A reclaim tombstone (a dot-named directory a crashed reclaimer could leave) is no lock: --write,
# --check and --beat walk none of it, so it never shows as a claim, a note or a beaten lock.
TB="$CL/.reclaim-file-0123456789abcdee.99999"
mkdir -p "$TB"
printf 'path: src/tomb.ts\nprompt: pt\nstate: editing\nheartbeat: 1\n' >"$TB/meta"
crun --write
W_OUT="$OUT"
crun --check
C_OUT="$OUT" C_RC=$RC
crun --beat pt
! contains "$(cat "$CR/.cursor/ledger/claims.md")" "src/tomb.ts" && [ "$C_RC" -eq 0 ] \
  && ! contains "$C_OUT" "tomb" && [ "$RC" -eq 0 ] && contains "$OUT" "beat 0 lock(s)" \
  && grep -qx 'heartbeat: 1' "$TB/meta" \
  && pass "a reclaim tombstone is walked by no --write, --check or --beat" \
  || fail "a reclaim tombstone is walked by none (write=$W_OUT check=$C_OUT beat=$OUT rc=$RC)"
rm -rf "$TB"

# --- the empty-key guard: no SHA-1 hasher, no lock ---
# With no hasher the key would be empty, `mkdir locks/file-` would succeed, and no release could
# ever find that lock again. Stub hashers that print nothing stand in for a host without one.
NOHASH="$W/nohash"
mkdir -p "$NOHASH"
printf '#!/bin/sh\ncat >/dev/null\nexit 0\n' >"$NOHASH/shasum"
cp "$NOHASH/shasum" "$NOHASH/sha1sum"
chmod +x "$NOHASH/shasum" "$NOHASH/sha1sum"
OUT="$(PATH="$NOHASH:$PATH" bash "$TOOL" --root "$CR" --take src/k.ts --prompt pk 2>&1)"
RC=$?
[ "$RC" -eq 3 ] && [ ! -e "$CR/.cursor/ledger/locks/file-" ] \
  && pass "empty key: --take refuses with 3 and makes no locks/file-" \
  || fail "empty key: --take refuses with 3 and makes no locks/file- (rc=$RC out=$OUT)"
OUT="$(PATH="$NOHASH:$PATH" bash "$TOOL" --root "$CR" --take-commit pk --for "$CR" 2>&1)"
RC=$?
[ "$RC" -eq 3 ] && [ ! -e "$CR/.cursor/ledger/locks/commit-" ] \
  && pass "empty key: --take-commit refuses with 3 and makes no locks/commit-" \
  || fail "empty key: --take-commit refuses with 3 and makes no locks/commit- (rc=$RC out=$OUT)"
mkdir -p "$CR/.cursor/ledger/locks/file-"
OUT="$(PATH="$NOHASH:$PATH" bash "$TOOL" --root "$CR" --release src/k.ts --prompt pk 2>&1)"
RC=$?
[ "$RC" -eq 3 ] && [ -d "$CR/.cursor/ledger/locks/file-" ] \
  && pass "empty key: --release refuses with 3 and removes nothing" \
  || fail "empty key: --release refuses with 3 and removes nothing (rc=$RC out=$OUT)"
rm -rf "$CR/.cursor/ledger/locks/file-"

# --- usage errors ---
run --bogus
[ "$RC" -eq 2 ] && pass "unknown option: exit 2" || fail "unknown option: exit 2 (rc=$RC)"
run --take src/x.ts
[ "$RC" -eq 2 ] && pass "take without --prompt: exit 2" || fail "take without --prompt: exit 2 (rc=$RC)"
run
[ "$RC" -eq 2 ] && pass "no subcommand: exit 2" || fail "no subcommand: exit 2 (rc=$RC)"
OUT="$(bash "$TOOL" --root "$W/nonexistent" --write 2>&1)"
RC=$?
[ "$RC" -eq 2 ] && pass "missing ledger root: exit 2" || fail "missing ledger root: exit 2 (rc=$RC)"
OUT="$(bash "$TOOL" --help 2>&1)"
RC=$?
{ [ "$RC" -eq 0 ] && contains "$OUT" "Usage"; } && pass "--help: usage, exit 0" || fail "--help (rc=$RC)"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (ledger-claims.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (ledger-claims.test.sh)"
  exit 1
fi
