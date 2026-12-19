#!/usr/bin/env bash
#
# check-variant-sync.sh - assert that topology-neutral files stay identical across variants.
#
# `template/single-repo/` and `template/superproject/` are deliberately self-contained, so a
# project copies one directory and is done. The cost of that choice is duplication: most rule
# files and every shared tool exist two or three times and will drift the moment someone edits one
# and forgets the others. This script makes that drift LOUD instead of silent.
#
# What it compares:
#   - the rules: every .cursor/rules/*.mdc of single-repo against the superproject root. The
#     topology-sensitive rules are expected to differ, and an identical one is reported UNPATCHED
#     (the superproject copy was probably never adapted). A rule in one variant only is MISSING.
#   - the shared files: everything under .githooks/ .claude/ tools/ .github/ docs/ plus every file
#     at the variant root (root docs and dotfiles), compared in three pairs:
#       single-repo           -> superproject (root)
#       single-repo           -> superproject/product-template
#       superproject (root)   -> superproject/product-template, for a file single-repo lacks
#     A file present in only one of a pair is allowed (a tool only a superproject needs). A file
#     present in both must be byte-identical unless its copy is on EXPECTED_DIFFER; an
#     EXPECTED_DIFFER copy that is identical is UNPATCHED, and one that no longer exists is STALE.
#
# Run from anywhere:  ./template/tools/check-variant-sync.sh
# Exit codes (the checker contract): 0 verified (in sync), 1 a finding (drift, a missing rule, an
# unpatched or stale entry), 2 could not check (a variant missing, or nothing was compared).
# The last line printed is VERDICT: verified | finding | could not check.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
A="$ROOT/single-repo"
B="$ROOT/superproject"
P="$B/product-template"

RED=''
GRN=''
YEL=''
RST=''
if [ -t 1 ]; then
  RED=$'\033[31m'
  GRN=$'\033[32m'
  YEL=$'\033[33m'
  RST=$'\033[0m'
fi

# Rules that legitimately differ between the two variants. Keep this list in step with
# template/README.md; a file added here must be justified there.
TOPOLOGY_SENSITIVE="
00-master-guidelines.mdc
03-doc-style.mdc
05-issues-tracking.mdc
06-git-and-version-control.mdc
09-multi-session-work.mdc
10-architecture-and-modularity.mdc
13-api-and-contracts.mdc
"

# Shared files whose copy must differ from the file it is compared with, one per line as
# "<copy path, relative to the template root>|<the reason>". "superproject/x" is compared with
# single-repo/x; "superproject/product-template/x" with single-repo/x, or with superproject/x when
# single-repo has no x. Every entry needs its one-line reason; keep the list explicit.
EXPECTED_DIFFER="
superproject/tools/install-git-hooks.sh|the root also sets push.recurseSubmodules, submodule.recurse
superproject/.github/workflows/ci.yml.example|root CI checks out the products and runs the root gate
superproject/.github/workflows/dependency-audit.yml.example|root audit checks out the products
superproject/product-template/.github/workflows/ci.yml.example|a product may check out the root
superproject/product-template/.github/workflows/release.yml.example|a product checks out the root for its target-matrix checker
superproject/.gitignore|the root tracks submodule pointers only, so no dependency or build entries
superproject/docs/docs.md|the root docs/ index lists workspace-wide, cross-product docs
superproject/product-template/docs/docs.md|a product's docs/ index; workspace docs live at the root
superproject/AGENTS.md|the root agent index: workspace, products and the submodule order
superproject/product-template/AGENTS.md|a product agent index links the workspace rules plus product facts
superproject/CLAUDE.md|the root agent index: workspace, products and the submodule order
superproject/product-template/CLAUDE.md|a product agent index links the workspace rules plus product facts
superproject/ARCHITECTURE.md|the root holds the cross-product contracts
superproject/product-template/ARCHITECTURE.md|a product mirrors its side and defers to the root
superproject/product-template/CHANGELOG.md|a product's changelog names the product
superproject/CODE_STYLE.md|the root style covers the workspace and points to each product's
superproject/product-template/CODE_STYLE.md|a product's style names its own toolchain
superproject/product-template/SECURITY.md|a product's security policy links the workspace's rules, one level up
superproject/CONTRIBUTING.md|contributing to a superproject: the product-first commit order
superproject/DESIGN.md|the root design doc is the shared system across products
superproject/product-template/DESIGN.md|a product's design doc defers to the root system
superproject/LAYOUT.md|the root layout doc is the shared system across products
superproject/product-template/LAYOUT.md|a product's layout doc defers to the root system
superproject/README.md|the root README describes the workspace and its products
superproject/product-template/README.md|a product README names the product and its workspace
superproject/SETUP.md|the root setup clones the workspace and initialises each product
superproject/product-template/SETUP.md|a product's setup names its own toolchain
superproject/bootstrap.md|bootstrapping a workspace: the root, then each product
superproject/product-template/bootstrap.md|bootstrapping one product inside a workspace
superproject/issues.md|the root register holds cross-product issues only
superproject/product-template/issues.md|a product register holds that product's issues only
"

is_sensitive() { grep -qx "$1" <<<"$TOPOLOGY_SENSITIVE"; }
# expected <copy path>: true when the copy is on EXPECTED_DIFFER.
expected() { awk -F'|' -v p="$1" '$1 == p { f = 1 } END { exit !f }' <<<"$EXPECTED_DIFFER"; }

cant() {
  printf '%s\n' "$1" >&2
  printf 'VERDICT: could not check\n'
  exit 2
}

for d in "$A" "$B"; do
  [ -d "$d/.cursor/rules" ] || cant "Missing: $d/.cursor/rules"
done

STATUS=0
COMPARED=0
SHARED_OK=0
FILES_OK=0
DIFFER_OK=0
DRIFTED=""
MISSING=""
UNPATCHED=""
STALE=""

for f in "$A"/.cursor/rules/*.mdc; do
  [ -f "$f" ] || continue
  name="$(basename "$f")"
  other="$B/.cursor/rules/$name"

  if [ ! -f "$other" ]; then
    MISSING="$MISSING  $name (present in single-repo, absent in superproject)\n"
    STATUS=1
    continue
  fi
  COMPARED=$((COMPARED + 1))

  if is_sensitive "$name"; then
    # Expected to differ. Identical means the superproject copy was never patched.
    if cmp -s "$f" "$other"; then
      UNPATCHED="$UNPATCHED  $name\n"
      STATUS=1
    fi
    continue
  fi

  if cmp -s "$f" "$other"; then
    SHARED_OK=$((SHARED_OK + 1))
  else
    DRIFTED="$DRIFTED  superproject/.cursor/rules/$name\n"
    STATUS=1
  fi
done

# Rules present only in the superproject.
for f in "$B"/.cursor/rules/*.mdc; do
  [ -f "$f" ] || continue
  name="$(basename "$f")"
  if [ ! -f "$A/.cursor/rules/$name" ]; then
    MISSING="$MISSING  $name (present in superproject, absent in single-repo)\n"
    STATUS=1
  fi
done

# ---- shared files ----
shared_files() { # the shared files of a variant, relative to it
  [ -d "$1" ] || return 0
  (
    cd "$1" || exit 0
    find .githooks .claude tools .github docs -type f 2>/dev/null
    find . -maxdepth 1 -type f
  ) | sed 's|^\./||' | grep -v '\.DS_Store$' | LC_ALL=C sort
}

# compare <reference dir> <copy dir> <copy label, relative to the template root> <rel>
compare() {
  local ref="$1/$4" copy="$2/$4" label="$3/$4"
  [ -f "$copy" ] || return 0
  COMPARED=$((COMPARED + 1))
  if expected "$label"; then
    if cmp -s "$ref" "$copy"; then
      UNPATCHED="$UNPATCHED  $label\n"
      STATUS=1
    else
      DIFFER_OK=$((DIFFER_OK + 1))
    fi
  elif cmp -s "$ref" "$copy"; then
    FILES_OK=$((FILES_OK + 1))
  else
    DRIFTED="$DRIFTED  $label\n"
    STATUS=1
  fi
}

for rel in $(shared_files "$A"); do
  compare "$A" "$B" superproject "$rel"
  compare "$A" "$P" superproject/product-template "$rel"
done
for rel in $(shared_files "$B"); do
  [ -f "$A/$rel" ] && continue
  compare "$B" "$P" superproject/product-template "$rel"
done

if [ "$COMPARED" -eq 0 ] && [ -z "$MISSING" ]; then
  cant "Nothing was compared: no rule or shared file exists in two variants."
fi

# An entry whose copy is gone no longer describes the template.
while IFS='|' read -r path _; do
  [ -n "$path" ] || continue
  [ -f "$ROOT/$path" ] || {
    STALE="$STALE  $path\n"
    STATUS=1
  }
done <<<"$EXPECTED_DIFFER"

printf 'Variant sync check\n'
printf '  shared rule files identical: %s%d%s\n' "$GRN" "$SHARED_OK" "$RST"
printf '  shared files identical: %s%d%s\n' "$GRN" "$FILES_OK" "$RST"
printf '  shared files differing by design (EXPECTED_DIFFER): %d\n' "$DIFFER_OK"

if [ -n "$DRIFTED" ]; then
  printf '\n%sDRIFT - these must be byte-identical to the copy they are compared with:%s\n' \
    "$RED" "$RST"
  printf '%b' "$DRIFTED"
  printf '  Reconcile with:  diff %s/<path> <the variant copy named above>\n' "$A"
fi

if [ -n "$MISSING" ]; then
  printf '\n%sMISSING - a rule exists in one variant only:%s\n' "$RED" "$RST"
  printf '%b' "$MISSING"
fi

if [ -n "$UNPATCHED" ]; then
  printf '\n%sUNPATCHED - these must differ by design but are identical, so the copy was\n' "$YEL"
  printf 'probably never adapted:%s\n' "$RST"
  printf '%b' "$UNPATCHED"
fi

if [ -n "$STALE" ]; then
  printf '\n%sSTALE - EXPECTED_DIFFER names a copy that does not exist:%s\n' "$YEL" "$RST"
  printf '%b' "$STALE"
fi

if [ "$STATUS" -ne 0 ]; then
  printf '\n%sOut of sync - fix the files listed above.%s\n' "$RED" "$RST"
  printf 'VERDICT: finding\n'
  exit 1
fi
printf '\n%sIn sync.%s\n' "$GRN" "$RST"
printf 'VERDICT: verified\n'
exit 0
