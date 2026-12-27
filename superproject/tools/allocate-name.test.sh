#!/usr/bin/env bash
#
# allocate-name.test.sh - behavioural tests for tools/allocate-name.sh.
#
# Run:  bash tools/allocate-name.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/allocate-name.sh"
# The start of the template's fill marker, built in two pieces so this file carries no marker of
# its own: check-placeholders.sh lists every one left in a project, and one here could never go.
FILL='<<''FILL:'

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}

W="$(mktemp -d "${TMPDIR:-/tmp}/allocate-name-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test
export TOOL_STATE_DIR="$W/state"

run() {
  OUT="$(bash "$TOOL" "$@" 2>&1)"
  RC=$?
}
check() { # check <label> <expected-out> <expected-rc>
  if [ "$OUT" = "$2" ] && [ "$RC" -eq "$3" ]; then pass "$1"; else fail "$1 (rc=$RC out=$OUT)"; fi
}

echo "allocate-name.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1 check(s)"
  exit 1
}

run -h
[ "$RC" -eq 0 ] && pass "-h exits 0" || fail "-h exits 0 (rc=$RC)"

run seq1 --prefix R- --width 2
check "first allocation" "R-01" 0
run seq1 --prefix R- --width 2
check "second allocation" "R-02" 0
run seq1 --prefix R- --width 2 --peek
check "peek does not reserve" "R-03" 0
run seq1 --prefix R- --width 2
check "allocation after peek" "R-03" 0
run seq2 --width 4
check "no prefix, width 4" "0001" 0
run seq3
check "no width: plain number" "1" 0
run seq4 --floor 41 --width 4
check "floor raises the start" "0042" 0
run seq4 --floor 10 --width 4
check "floor below counter is ignored" "0043" 0
run seq5 --floor 5 --peek
check "peek honours floor" "6" 0
run seq5
check "peek did not store the floor" "1" 0

# --floor takes a register footer's value as written, prefix and all: `R-41`.
run seq6 --prefix R- --width 2 --floor R-41
check "prefixed floor" "R-42" 0
run seq7 --floor R-07 --peek
check "prefixed floor without --prefix" "8" 0
run seq8 --prefix Q- --floor R-41
[ "$RC" -eq 2 ] && pass "floor prefix differs from --prefix: exit 2" \
  || fail "floor prefix differs from --prefix: exit 2 (rc=$RC out=$OUT)"
run seq8 --floor R-x
[ "$RC" -eq 2 ] && pass "floor neither a number nor prefixed: exit 2" \
  || fail "floor neither a number nor prefixed: exit 2 (rc=$RC out=$OUT)"
[ ! -e "$TOOL_STATE_DIR/allocations/seq8" ] && pass "refused floor reserves nothing" \
  || fail "refused floor reserves nothing"

# --floor-from reads the floor from a register's "Ids at or below `R-41`" footer, so the
# first reservation in an existing register never hands out a recorded id.
footer() { # footer <file> <value>: a register whose footer is <value>, after a fenced decoy
  printf '# Known issues\n\n```markdown\nIds at or below `R-999` in an example.\n```\n\n' >"$1"
  printf '## Used ids\n\nIds at or below `%s` have been used and are never reused.\n' "$2" >>"$1"
}
footer "$W/reg.md" R-41
run seq9 --prefix R- --width 2 --floor-from "$W/reg.md"
check "floor from a prefixed footer" "R-42" 0
footer "$W/bare.md" 41
run seq10 --floor-from "$W/bare.md" --peek
check "floor from a bare footer" "42" 0
run seq10 --floor-from "$W/bare.md" --floor 50 --peek
check "floor and floor-from: the higher wins" "51" 0
run seq10 --floor 30 --floor-from "$W/bare.md" --peek
check "floor-from above floor: the higher wins" "42" 0
run seq11 --prefix Q- --floor-from "$W/reg.md"
[ "$RC" -eq 2 ] && pass "footer prefix differs from --prefix: exit 2" \
  || fail "footer prefix differs from --prefix: exit 2 (rc=$RC out=$OUT)"
footer "$W/fill.md" "$FILL PREFIX-N, the highest id ever issued; PREFIX-0 at start>>"
run seq11 --floor-from "$W/fill.md"
[ "$RC" -eq 2 ] && pass "placeholder footer: exit 2" || fail "placeholder footer: exit 2 (rc=$RC)"
case "$OUT" in
  *placeholder*) pass "placeholder footer: says why" ;;
  *) fail "placeholder footer: says why ($OUT)" ;;
esac
printf '# Known issues\n' >"$W/nofooter.md"
run seq11 --floor-from "$W/nofooter.md"
[ "$RC" -eq 2 ] && pass "register without a footer: exit 2" \
  || fail "register without a footer: exit 2 (rc=$RC)"
run seq11 --floor-from "$W/absent.md"
[ "$RC" -eq 2 ] && pass "missing register: exit 2" || fail "missing register: exit 2 (rc=$RC)"
[ ! -e "$TOOL_STATE_DIR/allocations/seq11" ] && pass "refused floor-from reserves nothing" \
  || fail "refused floor-from reserves nothing"

run
[ "$RC" -eq 2 ] && pass "no sequence: exit 2" || fail "no sequence: exit 2 (rc=$RC)"
run 'bad name'
[ "$RC" -eq 2 ] && pass "bad sequence name: exit 2" || fail "bad sequence name: exit 2 (rc=$RC)"
run seq1 --bogus
[ "$RC" -eq 2 ] && pass "unknown option: exit 2" || fail "unknown option: exit 2 (rc=$RC)"
run seq1 --width abc
[ "$RC" -eq 2 ] && pass "non-numeric width: exit 2" || fail "non-numeric width: exit 2 (rc=$RC)"
run seq1 --floor
[ "$RC" -eq 2 ] && pass "missing option value: exit 2" || fail "missing option value: exit 2 (rc=$RC)"

# Outside a git repo with TOOL_STATE_DIR unset: exit 2.
mkdir "$W/plain"
OUT="$(cd "$W/plain" && env -u TOOL_STATE_DIR GIT_CEILING_DIRECTORIES="$W" bash "$TOOL" seq1 2>&1)"
RC=$?
[ "$RC" -eq 2 ] && pass "outside git repo: exit 2" || fail "outside git repo: exit 2 (rc=$RC out=$OUT)"

# Inside a git repo, the state lives under the common git dir.
git -c core.hooksPath=/dev/null init -q -b main "$W/repo"
OUT="$(cd "$W/repo" && env -u TOOL_STATE_DIR bash "$TOOL" seq1 2>&1)"
RC=$?
if [ "$OUT" = "1" ] && [ -f "$W/repo/.git/tool-state/allocations/seq1" ]; then
  pass "default state under common git dir"
else fail "default state under common git dir (rc=$RC out=$OUT)"; fi

# From the root, a product and a linked worktree: one sequence, stored at the workspace root.
# The workspace for the shared-state cases: a superproject with one product submodule and a linked
# worktree (root and products share one state, under the workspace root's git directory).
g() { env -u GIT_DIR -u GIT_INDEX_FILE git -c user.name=t -c user.email=t@example.com -c init.defaultBranch=main -c protocol.file.allow=always -c core.hooksPath=/dev/null "$@"; }
WS="$W/ws"
g init -q "$W/product-origin" && g -C "$W/product-origin" commit -q --allow-empty -m p
g init -q "$WS" && g -C "$WS" commit -q --allow-empty -m root
g -C "$WS" submodule add -q "$W/product-origin" product >/dev/null 2>&1 && g -C "$WS" commit -q -m sub
g -C "$WS" worktree add -q -b seat/a "$W/ws-seat" >/dev/null 2>&1
A="$(cd "$WS" && env -u TOOL_STATE_DIR bash "$TOOL" shared 2>&1)"
B="$(cd "$WS/product" && env -u TOOL_STATE_DIR bash "$TOOL" shared 2>&1)"
C="$(cd "$W/ws-seat" && env -u TOOL_STATE_DIR bash "$TOOL" shared 2>&1)"
if [ "$A $B $C" = "1 2 3" ] && [ -f "$WS/.git/tool-state/allocations/shared" ] \
  && [ ! -e "$WS/.git/modules/product/tool-state" ]; then
  pass "root, product and worktree share one sequence at the workspace root"
else fail "root, product and worktree share one sequence at the workspace root (got '$A $B $C')"; fi

# Concurrency: 10 racing allocations give 10 distinct, contiguous numbers.
mkdir "$W/out"
i=0
while [ "$i" -lt 10 ]; do
  (bash "$TOOL" race >"$W/out/$i" 2>&1) &
  i=$((i + 1))
done
wait
GOT="$(cat "$W"/out/* | sort -n | tr '\n' ' ')"
[ "$GOT" = "1 2 3 4 5 6 7 8 9 10 " ] && pass "10 racing allocations: distinct and contiguous" \
  || fail "10 racing allocations (got: $GOT)"
[ ! -d "$TOOL_STATE_DIR/allocations/race.lock" ] && pass "lock released" || fail "lock released"

# Told to stop, it stops with the lock given back, and hands out no number. A slow mv holds it at the
# point where it has the lock and has not printed yet.
mkdir "$W/slow"
printf '#!/usr/bin/env bash\n: >"%s/at-mv"\nsleep 2\nexec /bin/mv "$@"\n' "$W" >"$W/slow/mv"
chmod +x "$W/slow/mv"
PATH="$W/slow:$PATH" bash "$TOOL" stopseq >"$W/stop.out" 2>&1 &
STOPPED=$!
until [ -e "$W/at-mv" ]; do sleep 0.1; done
kill -TERM "$STOPPED"
wait "$STOPPED"
RC=$?
if [ "$RC" -eq 143 ] && [ ! -s "$W/stop.out" ] && [ ! -d "$TOOL_STATE_DIR/allocations/stopseq.lock" ]; then
  pass "told to stop: exits 143, prints no number, gives the lock back"
else fail "told to stop: exits 143, prints no number, gives the lock back (rc=$RC out=$(cat "$W/stop.out"))"; fi

if [ "$FAILS" -eq 0 ]; then
  echo "PASS (allocate-name.test.sh)"
  exit 0
fi
echo "FAIL: $FAILS check(s) (allocate-name.test.sh)"
exit 1
