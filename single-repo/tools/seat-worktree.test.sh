#!/usr/bin/env bash
#
# seat-worktree.test.sh - behavioural tests for tools/seat-worktree.sh.
#
# Run:  bash tools/seat-worktree.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/seat-worktree.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/seat-worktree-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test
g() { git -c core.hooksPath=/dev/null "$@"; }

P="$W/proj"
run() {
  OUT="$(cd "$P" && bash "$TOOL" "$@" 2>&1)"
  RC=$?
}

echo "seat-worktree.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

g init -q -b main "$P"
printf 'a\n' >"$P/a.txt"
g -C "$P" add a.txt
g -C "$P" commit -q -m "chore: a"
has_branch() { g -C "$P" show-ref --verify --quiet "refs/heads/$1"; }

# create
run create alpha
{ [ "$RC" -eq 0 ] && [ -d "$W/proj-alpha" ]; } && pass "create: worktree at <repo>-<name>" || fail "create: worktree (rc=$RC out=$OUT)"
contains "$OUT" "$W/proj-alpha" && pass "create: prints the path" || fail "create: prints the path ($OUT)"
has_branch work/alpha && pass "create: branch work/alpha" || fail "create: branch work/alpha"

run create alpha
[ "$RC" -eq 1 ] && pass "create: duplicate refused" || fail "create: duplicate refused (rc=$RC)"

g -C "$P" branch work/beta
run create beta
[ "$RC" -eq 1 ] && pass "create: existing branch refused" || fail "create: existing branch refused (rc=$RC)"
g -C "$P" branch -q -D work/beta

mkdir "$W/proj-gamma"
run create gamma
[ "$RC" -eq 1 ] && pass "create: existing path refused" || fail "create: existing path refused (rc=$RC)"
rmdir "$W/proj-gamma"

# create from a base ref
printf 'b\n' >"$P/b.txt"
g -C "$P" add b.txt
g -C "$P" commit -q -m "chore: b"
run create delta --base HEAD~1
{ [ "$RC" -eq 0 ] && [ ! -f "$W/proj-delta/b.txt" ]; } && pass "create: --base honoured" || fail "create: --base honoured (rc=$RC out=$OUT)"

# list
run list
contains "$OUT" "proj-alpha" && pass "list: shows worktrees" || fail "list: shows worktrees ($OUT)"

# remove clean + merged
run remove alpha
{ [ "$RC" -eq 0 ] && [ ! -d "$W/proj-alpha" ] && ! has_branch work/alpha; } \
  && pass "remove: clean merged tree removed, branch deleted" || fail "remove: clean merged (rc=$RC out=$OUT)"

# remove dirty (untracked) refused
printf 'x\n' >"$W/proj-delta/new.txt"
run remove delta
{ [ "$RC" -eq 1 ] && [ -d "$W/proj-delta" ]; } && pass "remove: untracked file refused" || fail "remove: untracked refused (rc=$RC)"
run remove delta --abandon
{ [ "$RC" -eq 1 ] && [ -d "$W/proj-delta" ]; } && pass "remove --abandon: still refuses uncommitted" || fail "remove --abandon dirty (rc=$RC)"
contains "$OUT" "commit or discard" && pass "remove: tells the user what to do" || fail "remove: tells the user ($OUT)"
rm -f "$W/proj-delta/new.txt"

# tracked modification refused
printf 'changed\n' >>"$W/proj-delta/a.txt"
run remove delta
[ "$RC" -eq 1 ] && pass "remove: modified tracked file refused" || fail "remove: modified refused (rc=$RC)"
g -C "$W/proj-delta" restore -- a.txt

# unmerged refused, --abandon keeps the branch
printf 'u\n' >"$W/proj-delta/u.txt"
g -C "$W/proj-delta" add u.txt
g -C "$W/proj-delta" commit -q -m "feat: u"
run remove delta
{ [ "$RC" -eq 1 ] && [ -d "$W/proj-delta" ]; } && pass "remove: unmerged branch refused" || fail "remove: unmerged refused (rc=$RC)"
run remove delta --abandon
{ [ "$RC" -eq 0 ] && [ ! -d "$W/proj-delta" ] && has_branch work/delta; } \
  && pass "remove --abandon: tree removed, branch kept" || fail "remove --abandon (rc=$RC out=$OUT)"
contains "$OUT" "kept" && pass "remove --abandon: says the branch is kept" || fail "says kept ($OUT)"

# errors
run create "Bad_Name"
[ "$RC" -eq 2 ] && pass "bad name: exit 2" || fail "bad name: exit 2 (rc=$RC)"
run remove "no spaces"
[ "$RC" -eq 2 ] && pass "bad name on remove: exit 2" || fail "bad name on remove (rc=$RC)"
run remove nosuch
[ "$RC" -eq 1 ] && pass "remove: unknown worktree -> 1" || fail "remove: unknown worktree (rc=$RC)"
run bogus
[ "$RC" -eq 2 ] && pass "unknown subcommand: exit 2" || fail "unknown subcommand (rc=$RC)"
run create alpha --bogus
[ "$RC" -eq 2 ] && pass "unknown option: exit 2" || fail "unknown option (rc=$RC)"
run
[ "$RC" -eq 2 ] && pass "no subcommand: exit 2" || fail "no subcommand (rc=$RC)"
mkdir "$W/plain"
OUT="$(cd "$W/plain" && bash "$TOOL" list 2>&1)"
RC=$?
[ "$RC" -eq 2 ] && pass "not a repo: exit 2" || fail "not a repo: exit 2 (rc=$RC)"
OUT="$(bash "$TOOL" --help 2>&1)"
RC=$?
{ [ "$RC" -eq 0 ] && contains "$OUT" "Usage"; } && pass "--help: exit 0" || fail "--help (rc=$RC)"

# --- inside a product submodule: the worktree sits beside the product's own checkout, never
# under the superproject's .git/modules/, and the same holds when run from a product worktree.
gg() { env -u GIT_DIR -u GIT_INDEX_FILE git -c core.hooksPath=/dev/null -c protocol.file.allow=always "$@"; }
gg init -q -b main "$W/product-origin"
gg -C "$W/product-origin" commit -q --allow-empty -m p
gg init -q -b main "$W/ws"
gg -C "$W/ws" commit -q --allow-empty -m r
gg -C "$W/ws" submodule add -q "$W/product-origin" product >/dev/null 2>&1
gg -C "$W/ws" commit -q -m sub
gg -C "$W/ws/product" checkout -q -B main
OUT="$(cd "$W/ws/product" && bash "$TOOL" create sx 2>&1)"
RC=$?
[ "$RC" -eq 0 ] && [ "$OUT" = "$W/ws/product-sx" ] && [ -d "$W/ws/product-sx" ] \
  && pass "product: the worktree sits beside the product checkout" \
  || fail "product: the worktree sits beside the product checkout (rc=$RC out=$OUT)"
[ ! -e "$W/ws/.git/modules/product-sx" ] && pass "product: nothing is created under .git/modules" \
  || fail "product: nothing is created under .git/modules"
OUT="$(cd "$W/ws/product-sx" && bash "$TOOL" create sy 2>&1)"
RC=$?
[ "$RC" -eq 0 ] && [ "$OUT" = "$W/ws/product-sy" ] && pass "product worktree: names the product's own checkout" \
  || fail "product worktree: names the product's own checkout (rc=$RC out=$OUT)"

# It stands inside the root's checkout, so the root is told to look past it, and told no more once it is
# gone: a root that reads changed stops the tools that want a clean tree.
[ -z "$(gg -C "$W/ws" status --porcelain)" ] && pass "product worktree: the root still reads clean" \
  || fail "product worktree: the root still reads clean ($(gg -C "$W/ws" status --porcelain))"
printf '*.log' >>"$W/ws/.git/info/exclude" # no newline at the end: the next line must not join it
OUT="$(cd "$W/ws/product" && bash "$TOOL" create sz 2>&1)"
: >"$W/ws/a.log"
[ -z "$(gg -C "$W/ws" status --porcelain)" ] && pass "product worktree: the root's own exclude lines are kept" \
  || fail "product worktree: the root's own exclude lines are kept ($(gg -C "$W/ws" status --porcelain))"
for n in sx sy sz; do (cd "$W/ws/product" && bash "$TOOL" remove "$n") >/dev/null 2>&1; done
if grep -q 'product-s' "$W/ws/.git/info/exclude" || ! grep -qxF '*.log' "$W/ws/.git/info/exclude"; then
  fail "removed: its line goes, and only its line ($(cat "$W/ws/.git/info/exclude"))"
else pass "removed: its line goes, and only its line"; fi

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (seat-worktree.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (seat-worktree.test.sh)"
  exit 1
fi
