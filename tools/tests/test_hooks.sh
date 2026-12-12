#!/usr/bin/env bash
#
# test_hooks.sh - behavioural tests for the git hooks shipped in every variant.
#
# The three copies (single-repo, superproject, superproject/product-template) are byte-identical,
# so each case runs against all three: a copy that drifted would fail here before the sync check.
#
# Run:  bash tools/tests/test_hooks.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_ROOT="$(cd "$TESTS_DIR/../.." && pwd)"
COPIES="single-repo superproject superproject/product-template"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() { printf '  FAIL - %s\n' "$1"; FAILS=$((FAILS + 1)); }

SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/hooks-test.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT

# msg_rc <hook> <message>: run a commit-msg hook on a message; sets RC and ERR.
msg_rc() {
  printf '%s\n' "$2" > "$SCRATCH/msg"
  ERR="$(bash "$1" "$SCRATCH/msg" 2>&1 >/dev/null)"; RC=$?
}

echo "test_hooks.sh"

for c in $COPIES; do
  hook="$TEMPLATE_ROOT/$c/.githooks/commit-msg"

  msg_rc "$hook" "feat(auth): add token rotation"
  [ "$RC" -eq 0 ] && pass "$c commit-msg: plain subject accepted" || fail "$c commit-msg: plain subject accepted ($ERR)"

  msg_rc "$hook" "$(printf 'fix: a thing\n\nBody.\n\nCo-Authored-By: Some Tool <noreply@example.com>')"
  [ "$RC" -ne 0 ] && pass "$c commit-msg: co-author trailer refused" || fail "$c commit-msg: co-author trailer refused"

  msg_rc "$hook" "$(printf 'fix: a thing\n\nco-authored-by: x <x@example.com>')"
  [ "$RC" -ne 0 ] && pass "$c commit-msg: lower-case trailer refused" || fail "$c commit-msg: lower-case trailer refused"

  msg_rc "$hook" "$(printf 'docs: a thing\n\nGenerated with Some Tool')"
  [ "$RC" -ne 0 ] && pass "$c commit-msg: generated-with line refused" || fail "$c commit-msg: generated-with line refused"

  msg_rc "$hook" "$(printf 'docs: explain the co-author policy\n\nThe body may discuss attribution trailers in prose.')"
  [ "$RC" -eq 0 ] && pass "$c commit-msg: prose about attribution accepted" || fail "$c commit-msg: prose about attribution accepted ($ERR)"

  # With perl absent the emoji check cannot run; the hook must say so, not skip silently.
  mkdir -p "$SCRATCH/noperl"
  for t in bash grep sed head wc tr cat printf; do
    p="$(command -v "$t" 2>/dev/null)" && ln -sf "$p" "$SCRATCH/noperl/$t"
  done
  printf 'feat: add x\n' > "$SCRATCH/msg"
  ERR="$(PATH="$SCRATCH/noperl" "$SCRATCH/noperl/bash" "$hook" "$SCRATCH/msg" 2>&1 >/dev/null)"; RC=$?
  case "$ERR" in
    *perl*) pass "$c commit-msg: warns when perl is missing" ;;
    *) fail "$c commit-msg: warns when perl is missing (rc=$RC err=$ERR)" ;;
  esac
done

# ---- pre-commit ----------------------------------------------------------------------------
# A fake key built at run time, so this file never carries one a scanner would flag.
FAKE_KEY="AKIA""ABCDEFGHIJKLMNOP"
EMOJI="$(printf '\360\237\230\200')"

# new_repo <copy>: a scratch repo whose hooks are the copy's .githooks; prints its path.
new_repo() {
  local r; r="$(mktemp -d "$SCRATCH/repo.XXXXXX")"
  ( cd "$r" && git init -q -b main && git config user.email t@t.test && git config user.name tester \
    && mkdir .githooks && cp "$TEMPLATE_ROOT/$1/.githooks/"* .githooks/ \
    && printf 'seed\n' > seed.txt && git add seed.txt && git -c core.hooksPath=/dev/null commit -q -m "chore: seed" )
  printf '%s' "$r"
}
# precommit <repo>: run the repo's pre-commit; sets RC and ERR.
precommit() { ERR="$(cd "$1" && bash .githooks/pre-commit 2>&1)"; RC=$?; }

for c in $COPIES; do
  r="$(new_repo "$c")"
  printf 'ok\n' > "$r/a.txt"; git -C "$r" add a.txt
  precommit "$r"
  [ "$RC" -eq 0 ] && pass "$c pre-commit: clean file accepted" || fail "$c pre-commit: clean file accepted ($ERR)"

  printf 'key = %s\n' "$FAKE_KEY" > "$r/b.txt"; git -C "$r" add b.txt; printf 'clean now\n' > "$r/b.txt"
  precommit "$r"
  [ "$RC" -ne 0 ] && pass "$c pre-commit: staged secret refused though the tree copy is clean" \
    || fail "$c pre-commit: staged secret refused though the tree copy is clean"
  git -C "$r" reset -q -- b.txt; rm -f "$r/b.txt"

  printf 'clean\n' > "$r/c.txt"; git -C "$r" add c.txt; printf 'key = %s\n' "$FAKE_KEY" > "$r/c.txt"
  precommit "$r"
  [ "$RC" -eq 0 ] && pass "$c pre-commit: an unstaged tree edit is not what gets judged" \
    || fail "$c pre-commit: an unstaged tree edit is not what gets judged ($ERR)"
  git -C "$r" reset -q -- c.txt; rm -f "$r/c.txt"

  nf="caf$(printf '\303\251').txt"
  printf 'face %s\n' "$EMOJI" > "$r/$nf"; git -C "$r" add -- "$nf"
  precommit "$r"
  [ "$RC" -ne 0 ] && pass "$c pre-commit: emoji in a non-ASCII file name refused" \
    || fail "$c pre-commit: emoji in a non-ASCII file name refused"
  git -C "$r" reset -q -- "$nf"; rm -f "$r/$nf"

  git -C "$r" -c core.hooksPath=/dev/null commit -q -m "chore: a" -- a.txt
  git -C "$r" checkout -q --detach
  printf 'more\n' >> "$r/a.txt"; git -C "$r" add a.txt
  precommit "$r"
  [ "$RC" -ne 0 ] && pass "$c pre-commit: commit on a detached HEAD refused" \
    || fail "$c pre-commit: commit on a detached HEAD refused"
done

# ---- install-git-hooks.sh -------------------------------------------------------------------
# The superproject root sets the two settings a superproject needs; a product or single repo
# does not touch submodule settings.
for c in $COPIES; do
  r="$(new_repo "$c")"; mkdir -p "$r/tools"; cp "$TEMPLATE_ROOT/$c/tools/install-git-hooks.sh" "$r/tools/"
  ( cd "$r" && bash tools/install-git-hooks.sh >/dev/null 2>&1 ); RC=$?
  [ "$RC" -eq 0 ] && pass "$c installer: exit 0" || fail "$c installer: exit 0"
  [ "$(git -C "$r" config core.hooksPath)" = ".githooks" ] && pass "$c installer: hooksPath set" || fail "$c installer: hooksPath set"
  prs="$(git -C "$r" config push.recurseSubmodules)"; sr="$(git -C "$r" config submodule.recurse)"
  if [ "$c" = superproject ]; then
    [ "$prs" = check ] && pass "$c installer: push.recurseSubmodules=check" || fail "$c installer: push.recurseSubmodules=check (got '$prs')"
    [ "$sr" = false ] && pass "$c installer: submodule.recurse=false" || fail "$c installer: submodule.recurse=false (got '$sr')"
  else
    [ -z "$prs$sr" ] && pass "$c installer: leaves submodule settings alone" || fail "$c installer: leaves submodule settings alone"
  fi
done

echo ""
if [ "$FAILS" -eq 0 ]; then echo "PASS (test_hooks.sh)"; exit 0
else echo "FAIL: $FAILS check(s) (test_hooks.sh)"; exit 1; fi
