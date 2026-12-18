#!/usr/bin/env bash
#
# workspace-root.sh - the one answer to "where is this workspace's root?".
#
# The shared stores - the ledger (.cursor/ledger/), the mailbox and the tool state - live at the
# workspace root: the primary checkout of the outermost repository. A session may work in a linked
# worktree, inside a product submodule (also one checked out inside a linked worktree), or in a
# linked worktree of a product, and from every one of those it must reach the same store, or
# each session grows a private one and its locks and mail never meet the others'.
# `git rev-parse --show-toplevel` answers with the current worktree, and a naive dirname of
# `--git-common-dir` answers `<root>/.git/modules` inside a submodule, so every tool that needs
# the root asks here instead. A product cloned alone is its own root.
#
# Command:  tools/workspace-root.sh [DIR]   print the workspace root for DIR (default: the current
#                                           directory)
# Sourced:  . tools/workspace-root.sh; workspace_root [DIR]
#
# Exit codes: 0 printed the root; 1 git cannot answer for DIR (not a repository, no such
#             directory), nothing printed; 2 usage error.
#
# git exports GIT_DIR to every hook, and an exported GIT_DIR overrides `git -C`, so it is dropped
# for the one call. Needs git 2.31 or later (--path-format). The tests are workspace-root.test.sh.
# This file never creates anything.

workspace_root() {
  local dir="${1:-$PWD}" common
  common="$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_COMMON_DIR \
    git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  # Anything under a .git folder - a submodule's .git/modules/<product>, or a product checked
  # out inside a linked worktree at .git/worktrees/<wt>/modules/<product> - is the workspace
  # whose .git it is.
  case "$common" in
    */.git/*) printf '%s\n' "${common%%/.git/*}" ;;
    */.git) printf '%s\n' "${common%/.git}" ;;
    *) return 1 ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "$#:${1:-}" in
    1:-h | 1:--help)
      sed -n '2,/^# This file never/p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    0:* | 1:*)
      workspace_root "$@"
      exit $?
      ;;
    *)
      echo "usage: $0 [DIR]" >&2
      exit 2
      ;;
  esac
fi
