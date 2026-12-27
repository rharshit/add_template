#!/usr/bin/env bash
#
# install-git-hooks.sh - point this clone's git hooks at the version-controlled .githooks/ directory.
#
# Git hooks live in .git/hooks/, which is not version controlled, so every clone must opt in once.
# Using core.hooksPath means the hooks stay in the repository, get reviewed like code, and update
# for everyone when they change.
#
# Run once per clone:  ./tools/install-git-hooks.sh

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if ! git rev-parse --git-dir >/dev/null 2>&1; then
  printf 'Not a git repository: %s\n' "$ROOT" >&2
  exit 1
fi

if [ ! -d .githooks ]; then
  printf 'No .githooks/ directory found in %s\n' "$ROOT" >&2
  exit 1
fi

chmod +x .githooks/* 2>/dev/null || true
git config core.hooksPath .githooks

# Superproject root only. push.recurseSubmodules=check refuses a root push whose recorded product
# commits are not on the product's remote yet. submodule.recurse=false keeps a root checkout, reset
# or restore from moving every product back to its recorded gitlink and detaching it - products
# run ahead of their gitlinks for a whole phase by design. Do not set these inside a product.
git config push.recurseSubmodules check
git config submodule.recurse false

printf 'Git hooks installed. core.hooksPath -> .githooks\n'
printf 'Superproject settings: push.recurseSubmodules=check, submodule.recurse=false\n'
printf 'Active hooks:\n'
for h in .githooks/*; do
  case "$h" in *.test.sh) continue ;; esac
  [ -f "$h" ] && printf '  %s\n' "$(basename "$h")"
done
# Who commits from here (tools/git-identity.sh): applied to this clone when it is recorded.
if [ -f tools/git-identity.sh ]; then
  if WHO="$(bash tools/git-identity.sh --apply 2>/dev/null </dev/null)"; then
    printf '\nGit identity applied to this clone:\n%s\n' "$WHO"
  else
    printf '\nNo git identity is recorded for this project, so commits are stopped until one is.\n'
    printf 'Record it with ./tools/git-identity.sh --ask, or --suggest and --set from an agent session.\n'
  fi
fi
printf '\nA refused commit is fixed and staged again; the hooks are never bypassed.\n'
