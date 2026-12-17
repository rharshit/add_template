#!/usr/bin/env bash
#
# check-gitlinks.test.sh - behavioural tests for tools/check-gitlinks.sh.
#
# Builds a throwaway superproject with one product submodule cloned from a local bare remote, then
# moves the product and the gitlink through each state the checker must tell apart.
#
# Run:  bash tools/check-gitlinks.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/check-gitlinks.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/gitlinks-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test
g() { git -c core.hooksPath=/dev/null -c protocol.file.allow=always "$@"; }

run() {
  OUT="$(cd "$W/root" && bash "$TOOL" "$@" 2>&1)"
  RC=$?
}

echo "check-gitlinks.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

# A product with one commit, published to a bare remote.
g init -q -b main "$W/prod-src" && printf 'a\n' >"$W/prod-src/a.txt"
g -C "$W/prod-src" add a.txt && g -C "$W/prod-src" commit -q -m "feat: a"
g clone -q --bare "$W/prod-src" "$W/prod.git"

# The superproject.
g init -q -b main "$W/root"
printf 'root\n' >"$W/root/README.md"
g -C "$W/root" add README.md
g -C "$W/root" commit -q -m "chore: root"
# Nothing to compare is not a pass: exit 2, could not check, with and without --published (NT-8).
run
[ "$RC" -eq 2 ] && contains "$OUT" "VERDICT: could not check" && pass "no submodules: exit 2, could not check" \
  || fail "no submodules: exit 2, could not check (rc=$RC out=$OUT)"
run --published
[ "$RC" -eq 2 ] && pass "no submodules, --published: exit 2" || fail "no submodules, --published: exit 2 (rc=$RC out=$OUT)"

g -C "$W/root" submodule -q add "$W/prod.git" prod >/dev/null 2>&1
g -C "$W/root" commit -q -m "chore: add prod"
g -C "$W/root/prod" checkout -q main 2>/dev/null || true

run
[ "$RC" -eq 0 ] && pass "in sync: exit 0" || fail "in sync: exit 0 (rc=$RC out=$OUT)"
contains "$OUT" "current" && pass "in sync: reports current" || fail "in sync: reports current ($OUT)"

# The product moves ahead of the recorded gitlink.
printf 'b\n' >"$W/root/prod/b.txt"
g -C "$W/root/prod" add b.txt
g -C "$W/root/prod" commit -q -m "feat: b"
run
[ "$RC" -eq 1 ] && pass "ahead: exit 1" || fail "ahead: exit 1 (rc=$RC out=$OUT)"
contains "$OUT" "ahead" && pass "ahead: reports ahead" || fail "ahead: reports ahead ($OUT)"

# --index compares against the staged gitlink, not HEAD's.
g -C "$W/root" add prod
run --index
[ "$RC" -eq 0 ] && pass "--index: staged bump reads current" || fail "--index: staged bump reads current (rc=$RC out=$OUT)"

# --published: the recorded commit is not on any remote yet.
g -C "$W/root" commit -q -m "chore: bump prod"
run --published
[ "$RC" -eq 1 ] && pass "--published: unpushed gitlink refused" || fail "--published: unpushed gitlink refused (rc=$RC out=$OUT)"
contains "$OUT" "not on any remote" && pass "--published: names the cause" || fail "--published: names the cause ($OUT)"

g -C "$W/root/prod" push -q origin main 2>/dev/null
run --published
[ "$RC" -eq 0 ] && pass "--published: pushed gitlink accepted" || fail "--published: pushed gitlink accepted (rc=$RC out=$OUT)"

# A missing checkout cannot be compared.
mv "$W/root/prod" "$W/prod-away"
mkdir "$W/root/prod"
run
[ "$RC" -eq 1 ] && pass "missing checkout: exit 1" || fail "missing checkout: exit 1 (rc=$RC out=$OUT)"
contains "$OUT" "not checked out" && pass "missing checkout: says so" || fail "missing checkout: says so ($OUT)"
rmdir "$W/root/prod"
mv "$W/prod-away" "$W/root/prod"

run --bogus
[ "$RC" -eq 2 ] && pass "unknown option: exit 2" || fail "unknown option: exit 2 (rc=$RC)"

# Outside a git repository the check cannot run.
mkdir "$W/plain"
OUT="$(cd "$W/plain" && bash "$TOOL" 2>&1)"
RC=$?
[ "$RC" -eq 2 ] && pass "not a repo: exit 2" || fail "not a repo: exit 2 (rc=$RC)"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (check-gitlinks.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (check-gitlinks.test.sh)"
  exit 1
fi
