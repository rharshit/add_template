#!/usr/bin/env bash
#
# check-gate-contract.sh - every product's tools/gate.sh still honours the gate's contract.
#
# Why: the root pre-commit hook (through tools/check-gate.sh), each product's own hook and CI all
# read a product gate's exit code the same way: 0 verified, 1 a finding, 2 could not check, 3
# incomplete (a step skipped for a missing tool). Once a product replaces the skeleton gate with
# its own, nothing else checks that it still answers that way. A gate that FAILS on a machine
# without its toolchain teaches people to bypass the hook; one that PASSES there certified a tree
# it never read; one tied to its working directory gates the wrong repository when called by path.
# Whether a gate is clean today is not asked here: that needs the toolchain and changes with every
# commit. This asks only what must hold whatever the code says.
#
# For each folder at depth 1 under the superproject root that holds tools/gate.sh (product-template
# included, a session's own linked worktree of a product left out), with only bash and git on PATH and an otherwise empty environment (HOME and TMPDIR
# kept), and stdin closed:
#   missing tools  run from the product's folder with no option, the gate exits 3 with the last
#                  line "VERDICT: incomplete" (a step's tool is missing), or 0 with the last line
#                  "VERDICT: verified" (it needs nothing but bash and git). Exit 1, exit 2, any
#                  other exit, or a last line that does not match the exit is a finding.
#   any directory  called by path from a scratch folder outside the product, and from the
#                  superproject root, it gives the same exit and last line as from its own folder.
#   unknown option called with --no-such-gate-option, it exits 2 with the last line
#                  "VERDICT: could not check".
#
# Usage:  ./tools/check-gate-contract.sh [--root <superproject root>]
#   --root     the folder whose depth-1 products are checked (default: the folder holding tools/)
#   -h, --help this text
#
# Exit codes: 0 every product gate honours the contract, 1 at least one does not, 2 could not
# check (bad usage, no such root, bash or git not found, or no product holds tools/gate.sh).
# Last line: VERDICT: verified | finding | could not check.

set -uo pipefail

usage() { sed -n '2,/^# Last line: VERDICT/p' "$0" | sed 's/^# \{0,1\}//'; }
cant() {
  printf 'check-gate-contract: %s\n' "$1" >&2
  echo "VERDICT: could not check"
  exit 2
}

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --root)
      [ $# -ge 2 ] || cant "--root needs a folder"
      ROOT="$2"
      shift 2
      ;;
    *) cant "unknown option: $1" ;;
  esac
done
[ -d "$ROOT" ] || cant "no such folder: $ROOT"
ROOT="$(cd "$ROOT" && pwd)"

BASH_PATH="$(command -v bash)" || cant "bash not found"
GIT_PATH="$(command -v git)" || cant "git not found"
W="$(mktemp -d "${TMPDIR:-/tmp}/check-gate-contract.XXXXXX")" || cant "cannot make a temp folder"
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/bin" "$W/elsewhere" || cant "cannot populate $W"
ln -s "$BASH_PATH" "$W/bin/bash" && ln -s "$GIT_PATH" "$W/bin/git" \
  || cant "cannot link bash and git"

# gate <cwd> <gate> [args]: run a gate with only bash and git; sets RC, OUT, LAST.
gate() {
  local cwd="$1"
  shift
  OUT="$(cd "$cwd" && env -i HOME="${HOME:-/}" TMPDIR="${TMPDIR:-/tmp}" PATH="$W/bin" \
    "$W/bin/bash" "$@" </dev/null 2>&1)"
  RC=$?
  LAST="$(printf '%s\n' "$OUT" | tail -n 1)"
}

CHECKED=0
FINDINGS=0
finding() { # finding <product> <reason words...>: one broken clause, with the gate's last lines
  local p="$1"
  shift
  printf 'FINDING %s: %s\n' "$p" "$*"
  printf '%s\n' "$OUT" | tail -n 10 | sed 's/^/    /'
  FINDINGS=$((FINDINGS + 1))
}

# linked_worktree <dir>: a session's own worktree of a product, which stands beside the products and is
# not one. Its .git file ends in worktrees/<name>; that of a product checked out inside a linked worktree
# of the root goes on to modules/<product>.
linked_worktree() {
  local gd
  [ -f "$1/.git" ] || return 1
  gd="$(sed -n 's/^gitdir: //p' "$1/.git")"
  case "${gd##*/worktrees/}" in "$gd" | */*) return 1 ;; esac
}

for g in "$ROOT"/*/tools/gate.sh; do
  [ -f "$g" ] || continue
  dir="${g%/tools/gate.sh}"
  linked_worktree "$dir" && continue
  p="${dir##*/}"
  CHECKED=$((CHECKED + 1))
  bad=0

  gate "$dir" "$g"
  rc="$RC" last="$LAST"
  case "$rc:$last" in
    "3:VERDICT: incomplete" | "0:VERDICT: verified") ;;
    *)
      finding "$p" "with only bash and git on PATH it gave exit $rc, last line '$last'" \
        "(the contract: exit 3 VERDICT: incomplete, or exit 0 VERDICT: verified)"
      bad=1
      ;;
  esac

  for cwd in "$W/elsewhere" "$ROOT"; do
    gate "$cwd" "$g"
    if [ "$RC" != "$rc" ] || [ "$LAST" != "$last" ]; then
      finding "$p" "called by path from another directory ($cwd) it gave exit $RC, last line" \
        "'$LAST'; from its own folder exit $rc, last line '$last'"
      bad=1
    fi
  done

  gate "$W/elsewhere" "$g" --no-such-gate-option
  if [ "$RC" -ne 2 ] || [ "$LAST" != "VERDICT: could not check" ]; then
    finding "$p" "an unknown option gave exit $RC, last line '$LAST' (the contract: exit 2," \
      "VERDICT: could not check)"
    bad=1
  fi

  [ "$bad" -eq 0 ] && printf 'ok %s (no toolchain: exit %s, %s)\n' "$p" "$rc" "$last"
done

if [ "$CHECKED" -eq 0 ]; then
  printf 'no folder at depth 1 under %s holds tools/gate.sh\n' "$ROOT"
  echo "VERDICT: could not check"
  exit 2
fi
echo "checked $CHECKED product gates, findings $FINDINGS"
if [ "$FINDINGS" -gt 0 ]; then
  echo "VERDICT: finding"
  exit 1
fi
echo "VERDICT: verified"
exit 0
