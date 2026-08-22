#!/usr/bin/env bash
#
# check-variant-sync.sh - assert that topology-neutral rule files stay identical across variants.
#
# `template/single-repo/` and `template/superproject/` are deliberately self-contained, so a
# project copies one directory and is done. The cost of that choice is duplication: most rule
# files exist twice and will drift the moment someone edits one and forgets the other.
#
# This script makes that drift LOUD instead of silent. It compares the rule files that are
# supposed to be identical, and reports the ones that are not.
#
# The six topology-sensitive files are expected to differ and are skipped - but their DIFFERENCE
# is also checked: if one of them is byte-identical across variants, the superproject copy was
# probably never patched, which is its own bug.
#
# Run from anywhere:  ./template/tools/check-variant-sync.sh
# Exits 0 when in sync, 1 when drift is found.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
A="$ROOT/single-repo"
B="$ROOT/superproject"

RED=''; GRN=''; YEL=''; RST=''
if [ -t 1 ]; then RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; RST=$'\033[0m'; fi

# Files that legitimately differ between the two variants. Keep this list in step with
# template/README.md; a file added here must be justified there.
TOPOLOGY_SENSITIVE="
00-master-guidelines.mdc
03-doc-style.mdc
05-issues-tracking.mdc
06-git-and-version-control.mdc
10-architecture-and-modularity.mdc
13-api-and-contracts.mdc
"

is_sensitive() {
  printf '%s\n' "$TOPOLOGY_SENSITIVE" | grep -qx "$1"
}

for d in "$A" "$B"; do
  if [ ! -d "$d/.cursor/rules" ]; then
    printf '%sMissing: %s/.cursor/rules%s\n' "$RED" "$d" "$RST"
    exit 1
  fi
done

STATUS=0
SHARED_OK=0
DRIFTED=""
MISSING=""
UNPATCHED=""

for f in "$A"/.cursor/rules/*.mdc; do
  name="$(basename "$f")"
  other="$B/.cursor/rules/$name"

  if [ ! -f "$other" ]; then
    MISSING="$MISSING  $name (present in single-repo, absent in superproject)\n"
    STATUS=1
    continue
  fi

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
    DRIFTED="$DRIFTED  $name\n"
    STATUS=1
  fi
done

# Rules present only in the superproject.
for f in "$B"/.cursor/rules/*.mdc; do
  name="$(basename "$f")"
  if [ ! -f "$A/.cursor/rules/$name" ]; then
    MISSING="$MISSING  $name (present in superproject, absent in single-repo)\n"
    STATUS=1
  fi
done

printf 'Variant sync check\n'
printf '  shared rule files identical: %s%d%s\n' "$GRN" "$SHARED_OK" "$RST"

if [ -n "$DRIFTED" ]; then
  printf '\n%sDRIFT - these are supposed to be byte-identical across both variants:%s\n' "$RED" "$RST"
  printf "$DRIFTED"
  printf '  Reconcile with:  diff %s/.cursor/rules/<file> %s/.cursor/rules/<file>\n' "$A" "$B"
fi

if [ -n "$MISSING" ]; then
  printf '\n%sMISSING - a rule exists in one variant only:%s\n' "$RED" "$RST"
  printf "$MISSING"
fi

if [ -n "$UNPATCHED" ]; then
  printf '\n%sUNPATCHED - these are topology-sensitive but identical, so the superproject\n' "$YEL"
  printf 'copy was probably never adapted:%s\n' "$RST"
  printf "$UNPATCHED"
fi

if [ "$STATUS" -eq 0 ]; then
  printf '\n%sIn sync.%s\n' "$GRN" "$RST"
else
  printf '\n%sOut of sync - fix the files listed above.%s\n' "$RED" "$RST"
fi

exit "$STATUS"
