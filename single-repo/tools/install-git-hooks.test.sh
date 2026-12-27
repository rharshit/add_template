#!/usr/bin/env bash
#
# install-git-hooks.test.sh - behavioural tests for install-git-hooks.sh beside it, in scratch
# repositories. Shipped with the installer so a project keeps them; tools/gate.sh --tests runs every
# *.test.sh under tools/.
#
# What: the installer points core.hooksPath at .githooks, makes the hooks executable, never
# suggests bypassing them, and refuses (exit 1) outside a git repository or without .githooks/. At
# a superproject root (where tools/check-gitlinks.sh ships beside the installer) it also sets
# push.recurseSubmodules=check and submodule.recurse=false; anywhere else it leaves both alone.
#
# Run:  bash tools/install-git-hooks.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

# Run from inside a git hook, git exports GIT_DIR and GIT_INDEX_FILE; they would point every git
# command below at the outer repository instead of the scratch one.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_PREFIX GIT_OBJECT_DIRECTORY

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
W="$(mktemp -d "${TMPDIR:-/tmp}/install-hooks-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export GIT_CEILING_DIRECTORIES="$W"

echo "install-git-hooks.test.sh"
SUPER=0
[ -f "$HERE/check-gitlinks.sh" ] && SUPER=1

# repo <dir> [no-hooks]: a scratch repository with the installer and, unless told not to, a
# .githooks/ folder holding one hook that is not executable yet.
repo() {
  git init -q -b main "$1"
  mkdir -p "$1/tools"
  cp "$HERE/install-git-hooks.sh" "$1/tools/"
  if [ "${2:-}" != no-hooks ]; then
    mkdir -p "$1/.githooks"
    printf '#!/usr/bin/env bash\nexit 0\n' >"$1/.githooks/pre-commit"
    chmod 644 "$1/.githooks/pre-commit"
  fi
}

R="$W/r"
repo "$R"
OUT="$(cd "$R" && bash tools/install-git-hooks.sh 2>&1 </dev/null)"
RC=$?
[ "$RC" -eq 0 ] && pass "exit 0" || fail "exit 0 (rc=$RC $OUT)"
l="core.hooksPath set to .githooks"
[ "$(git -C "$R" config core.hooksPath)" = .githooks ] && pass "$l" || fail "$l"
l="the hooks are made executable"
[ -x "$R/.githooks/pre-commit" ] && pass "$l" || fail "$l"
l="the active hooks are listed"
case "$OUT" in *pre-commit*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
printf 'exit 0\n' >"$R/.githooks/pre-commit.test.sh"
OUT="$(cd "$R" && bash tools/install-git-hooks.sh 2>&1 </dev/null)"
l="a hook's test is not listed as a hook"
case "$OUT" in *pre-commit.test.sh*) fail "$l ($OUT)" ;; *) pass "$l" ;; esac
# The hooks are never bypassed: nothing the installer prints suggests it.
l="never suggests bypassing the hooks"
case "$OUT" in *no-verify*) fail "$l" ;; *) pass "$l" ;; esac
prs="$(git -C "$R" config push.recurseSubmodules)"
sr="$(git -C "$R" config submodule.recurse)"
if [ "$SUPER" -eq 1 ]; then
  l="superproject root: push.recurseSubmodules=check"
  [ "$prs" = check ] && pass "$l" || fail "$l (got '$prs')"
  l="superproject root: submodule.recurse=false"
  [ "$sr" = false ] && pass "$l" || fail "$l (got '$sr')"
else
  l="not a superproject root: submodule settings left alone"
  [ -z "$prs$sr" ] && pass "$l" || fail "$l (got '$prs' '$sr')"
fi
OUT="$(cd "$R" && bash tools/install-git-hooks.sh 2>&1 </dev/null)"
RC=$?
l="a second run is harmless"
[ "$RC" -eq 0 ] && [ "$(git -C "$R" config core.hooksPath)" = .githooks ] && pass "$l" || fail "$l"

# The identity of whoever commits here: asked for once, then applied by the same command, so a new
# clone that already has one (a product under a workspace root) needs no second question.
if [ -f "$HERE/git-identity.sh" ]; then
  I="$W/identity"
  repo "$I"
  cp "$HERE/git-identity.sh" "$HERE/workspace-root.sh" "$I/tools/"
  OUT="$(cd "$I" && bash tools/install-git-hooks.sh 2>&1 </dev/null)"
  RC=$?
  l="no identity recorded: installed all the same, and says how to record one"
  case "$RC:$OUT" in 0:*"git-identity.sh --ask"*) pass "$l" ;; *) fail "$l (rc=$RC $OUT)" ;; esac
  printf '[user]\n\tname = Ann Lee\n\temail = ann@example.test\n[github]\n\tuser = ann-gh\n' >"$I/.git-identity"
  OUT="$(cd "$I" && bash tools/install-git-hooks.sh 2>&1 </dev/null)"
  RC=$?
  l="an identity recorded: applied to this clone"
  if [ "$RC" -eq 0 ] && [ "$(git -C "$I" config --local user.email)" = ann@example.test ]; then
    pass "$l"
  else
    fail "$l (rc=$RC $OUT)"
  fi
fi

N="$W/no-hooks"
repo "$N" no-hooks
OUT="$(cd "$N" && bash tools/install-git-hooks.sh 2>&1 </dev/null)"
RC=$?
l="no .githooks/ folder: refused, exit 1"
[ "$RC" -eq 1 ] && [ -z "$(git -C "$N" config core.hooksPath)" ] && pass "$l" || fail "$l (rc=$RC)"

P="$W/plain"
mkdir -p "$P/tools" "$P/.githooks"
cp "$HERE/install-git-hooks.sh" "$P/tools/"
OUT="$(cd "$P" && bash tools/install-git-hooks.sh 2>&1 </dev/null)"
RC=$?
l="not a git repository: refused, exit 1"
case "$RC:$OUT" in 1:*"Not a git repository"*) pass "$l" ;; *) fail "$l (rc=$RC $OUT)" ;; esac

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (install-git-hooks.test.sh)"
  exit 0
fi
echo "FAIL: $FAILS check(s) (install-git-hooks.test.sh)"
exit 1
