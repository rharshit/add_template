#!/usr/bin/env bash
#
# absence-guard.test.sh - behavioural tests for tools/absence-guard.sh.
#
# Run:  bash tools/absence-guard.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/absence-guard.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/absence-guard-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test
export GIT_CEILING_DIRECTORIES="$W"

run() {
  OUT="$(bash "$TOOL" "$@" 2>&1)"
  RC=$?
}

echo "absence-guard.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

# A repository with main, and a worktree branch that falls behind it.
R="$W/repo"
git init -q -b main "$R"
echo one >"$R/a.txt"
git -C "$R" add a.txt && git -C "$R" commit -q -m one
git -C "$R" branch seat

# 1. A clean tree level with its base is safe, and the sentence carries the sha and the claim.
run "$R" "no file names X"
[ "$RC" -eq 0 ] && pass "level: exit 0" || fail "level: exit 0 (rc=$RC out=$OUT)"
sha="$(git -C "$R" rev-parse --short HEAD)"
contains "$OUT" "$sha" && contains "$OUT" "no file names X" && pass "level: provenance names sha and claim" \
  || fail "level: provenance names sha and claim ($OUT)"

# 2. A tree one commit behind its base is REFUSED with 4, however small the distance.
echo two >"$R/b.txt"
git -C "$R" add b.txt && git -C "$R" commit -q -m two
git -C "$R" checkout -q seat
run "$R" "no file b.txt"
[ "$RC" -eq 4 ] && pass "behind: exit 4" || fail "behind: exit 4 (rc=$RC out=$OUT)"
contains "$OUT" "1 commit" && pass "behind: names the distance" || fail "behind: names the distance ($OUT)"

# 3. A tree level with its base but with uncommitted changes is REFUSED with 6...
git -C "$R" checkout -q main
echo dirty >>"$R/a.txt"
run "$R"
[ "$RC" -eq 6 ] && pass "dirty: exit 6" || fail "dirty: exit 6 (rc=$RC out=$OUT)"

# 4. ...unless the caller waives it with --dirty-ok, and then the sentence says so.
run "$R" --dirty-ok
[ "$RC" -eq 0 ] && pass "dirty-ok: exit 0" || fail "dirty-ok: exit 0 (rc=$RC out=$OUT)"
contains "$OUT" "uncommitted" && pass "dirty-ok: sentence says the tree was dirty" \
  || fail "dirty-ok: sentence says the tree was dirty ($OUT)"
git -C "$R" checkout -q -- a.txt

# 5. --base names another ref; an unknown base cannot be measured (2).
run "$R" --base seat
[ "$RC" -eq 0 ] && pass "base: ahead of the base is safe" || fail "base: ahead of the base is safe (rc=$RC)"
run "$R" --base no-such-ref
[ "$RC" -eq 2 ] && pass "base: unknown base is 2" || fail "base: unknown base is 2 (rc=$RC)"

# 6. A path that is not a repository root is REFUSED with 2: git would measure the parent.
mkdir -p "$R/sub"
run "$R/sub"
[ "$RC" -eq 2 ] && pass "subdir: exit 2" || fail "subdir: exit 2 (rc=$RC out=$OUT)"
contains "$OUT" "not a repository root" && pass "subdir: says why" || fail "subdir: says why ($OUT)"

# 7. A directory outside any repository, and a repository with no commit, are 2.
mkdir -p "$W/plain"
run "$W/plain"
[ "$RC" -eq 2 ] && pass "no repo: exit 2" || fail "no repo: exit 2 (rc=$RC)"
git init -q -b main "$W/empty"
run "$W/empty"
[ "$RC" -eq 2 ] && pass "no HEAD: exit 2" || fail "no HEAD: exit 2 (rc=$RC)"

# 8. The documented exit codes in the header are exactly the codes the tool returns.
doc="$(sed -n '1,/^set -uo/p' "$TOOL" | grep -oE '^#   rc [0-9]+' | awk '{print $3}' | sort -n | tr '\n' ' ')"
[ "$doc" = "0 2 4 6 " ] && pass "header documents 0 2 4 6" || fail "header documents 0 2 4 6 (got '$doc')"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (absence-guard.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (absence-guard.test.sh)"
  exit 1
fi
