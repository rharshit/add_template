#!/usr/bin/env bash
#
# workspace-root.test.sh - behavioural tests for tools/workspace-root.sh.
#
# The shared stores (the ledger, the mailbox, the tool state) live at the workspace root: the
# primary checkout of the outermost repository. Every checkout shape a session can work in must
# name that same root - the primary, a subdirectory, a linked worktree, a submodule, and a linked
# worktree of a submodule - or the sessions in those checkouts each grow a private store and their
# locks and mail never meet. A product cloned alone is its own workspace root.
#
# Run:  bash tools/workspace-root.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

# Run from inside a git hook, git exports GIT_DIR and GIT_INDEX_FILE; they would point the setup
# commands below at the outer repository.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_PREFIX GIT_OBJECT_DIRECTORY

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/workspace-root.sh"
FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
expect_eq() { # <label> <want> <got>
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (want '$2', got '$3')"; fi
}

echo "workspace-root.test.sh"

if [ ! -f "$TOOL" ]; then
  fail "the tool exists at tools/workspace-root.sh"
  printf '\n%s failure(s)\n' "$FAILS"
  exit 1
fi

W="$(mktemp -d "${TMPDIR:-/tmp}/workspace-root-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
W="$(cd "$W" && pwd -P)"

g() { git -c user.name=t -c user.email=t@example.com -c init.defaultBranch=main -c protocol.file.allow=always "$@"; }

# A workspace with one product submodule, a linked worktree of each, a product cloned alone, a
# directory outside git, and a workspace whose path has a space in it.
g init -q "$W/product-origin"
g -C "$W/product-origin" commit -q --allow-empty -m product
g init -q "$W/root"
g -C "$W/root" commit -q --allow-empty -m root
g -C "$W/root" submodule add -q "$W/product-origin" product >/dev/null 2>&1
g -C "$W/root" commit -q -m "add product"
mkdir -p "$W/root/docs/deep"
g -C "$W/root" worktree add -q -b seat/a "$W/root-seat" >/dev/null 2>&1
g -C "$W/root/product" worktree add -q -b seat/b "$W/product-seat" >/dev/null 2>&1
g clone -q "$W/product-origin" "$W/product-alone" >/dev/null 2>&1
mkdir -p "$W/outside" "$W/with space"
g init -q "$W/with space/repo"
g -C "$W/with space/repo" commit -q --allow-empty -m s
g -C "$W/with space/repo" worktree add -q -b seat/s "$W/with space/repo-seat" >/dev/null 2>&1

ROOT="$W/root"

# As a command: tools/workspace-root.sh [DIR].
root_of() { bash "$TOOL" "$@" 2>/dev/null; }

expect_eq "the primary names itself" "$ROOT" "$(root_of "$ROOT")"
expect_eq "a subdirectory names the primary" "$ROOT" "$(root_of "$ROOT/docs/deep")"
expect_eq "a linked worktree names the primary" "$ROOT" "$(root_of "$W/root-seat")"
expect_eq "a submodule names the workspace, not .git/modules" "$ROOT" "$(root_of "$ROOT/product")"
expect_eq "a linked worktree of a submodule names the workspace" "$ROOT" "$(root_of "$W/product-seat")"
# A product checked out inside a root LINKED worktree keeps its git directory under
# <root>/.git/worktrees/<wt>/modules/<product>; it still belongs to the one workspace.
g -C "$W/root-seat" submodule update -q --init -- product >/dev/null 2>&1
case "$(git -C "$W/root-seat/product" rev-parse --path-format=absolute --git-common-dir 2>&1)" in
  */.git/worktrees/*/modules/*) pass "setup: its product lives under .git/worktrees" ;;
  *) fail "setup: its product lives under .git/worktrees" ;;
esac
expect_eq "a submodule inside a linked worktree names the workspace" "$ROOT" \
  "$(root_of "$W/root-seat/product")"
expect_eq "a product cloned alone is its own workspace" "$W/product-alone" "$(root_of "$W/product-alone")"
expect_eq "a path with a space survives" "$W/with space/repo" "$(root_of "$W/with space/repo-seat")"

OUT="$(GIT_CEILING_DIRECTORIES="$W" bash "$TOOL" "$W/outside" 2>&1)"
RC=$?
if [ "$RC" -eq 1 ] && [ -z "$OUT" ]; then
  pass "outside git: exit 1, nothing printed"
else
  fail "outside git: exit 1, nothing printed (rc=$RC out=$OUT)"
fi

OUT="$(bash "$TOOL" "$W/no-such-dir" 2>&1)"
RC=$?
[ "$RC" -eq 1 ] && [ -z "$OUT" ] && pass "a missing directory: exit 1, nothing printed" \
  || fail "a missing directory: exit 1, nothing printed (rc=$RC out=$OUT)"

# git exports GIT_DIR to every hook, and an exported GIT_DIR overrides `git -C`.
expect_eq "an exported GIT_DIR does not redirect the answer" "$ROOT" \
  "$(GIT_DIR="$W/product-alone/.git" bash "$TOOL" "$W/root-seat" 2>/dev/null)"

# With no DIR, the answer is for the checkout the current directory is in.
expect_eq "no DIR: the current directory's workspace" "$ROOT" "$(cd "$W/product-seat" && bash "$TOOL" 2>/dev/null)"

OUT="$(bash "$TOOL" a b 2>&1)"
RC=$?
[ "$RC" -eq 2 ] && pass "two arguments: usage error, exit 2" || fail "two arguments: usage error, exit 2 (rc=$RC)"

# Sourced: the function, with the same answers, and the caller's shell options left alone.
OUT="$(
  set +u
  # shellcheck source=/dev/null
  . "$TOOL"
  workspace_root "$W/product-seat"
  if [[ $- == *u* ]]; then echo "nounset turned on"; fi
)"
expect_eq "sourced: workspace_root names the workspace" "$ROOT" "$OUT"

printf '\n%s failure(s)\n' "$FAILS"
[ "$FAILS" -eq 0 ]
