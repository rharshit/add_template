#!/usr/bin/env bash
#
# check-current-state.sh - a rule's dated "Current state" block must match the workflows on disk.
#
# What:  a rule that states a target can carry a block recording what is true today: a heading
#        whose text starts "Current state" (any level, any case), running to the next heading of
#        the same or a higher level. For every such block in .cursor/rules/*.mdc (or in the rule
#        files named) this checks that
#          - the block carries a date, YYYY-MM-DD, in its heading or its body;
#          - every workflow file the block names exists in .github/workflows/, or, written
#            <product>/.github/workflows/<file> in a superproject, in that product;
#        and, across all blocks, that every workflow present (*.yml, *.yaml, *.example in
#        .github/workflows/) is named by at least one block, and so is every one that runs (*.yml,
#        *.yaml) in a product checked out here (.gitmodules names the products).
#        A name counts as a workflow when it ends .yml or .yaml (optionally followed by .example)
#        and is written bare or under .github/workflows/; a YAML file elsewhere is written with
#        its folder (deploy/compose.yml) and is not read as a workflow. A present *.example file
#        is matched by name too. A heading inside a code fence is an example, not a block.
# Why:   a current-state block goes stale the moment a workflow is added, renamed or removed,
#        and then the rule claims a pipeline nobody runs, or misses one that does.
# Unfilled: a block that still holds a fill marker (the template's placeholder; the marker form
#        quoted in inline code is a mention, not a marker) is not judged, and while one does the
#        workflows present are not checked against the blocks: the result is "could not check".
#
# Usage:
#   tools/check-current-state.sh [--root <dir>] [<rule file>...]
#     --root <dir>  the project root holding .cursor/rules and .github/workflows (default: the
#                   folder above this script)
#     <rule file>   check only these files; each must exist and hold a block
#     -h, --help    print this usage and exit 0
#
# Exit codes: 0 verified, 1 a finding (no date, a named workflow missing, a present workflow
#             unnamed), 2 could not check (bad usage, no rule file, no block, or a block still
#             holding a fill marker and no finding elsewhere).
# The last line is VERDICT: verified | finding | could not check.

set -uo pipefail

# Built in two parts so the placeholder checker does not read this file as unfilled.
MARK='<<''FILL:'
MENTION='`<<''FILL: ...>>`'

could_not_check() {
  printf 'check-current-state: %s\n' "$1" >&2
  echo "VERDICT: could not check"
  exit 2
}

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
FILES=()
EXPLICIT=0
while [ $# -gt 0 ]; do
  case "$1" in
    --root)
      [ $# -ge 2 ] && [ -n "$2" ] || could_not_check "--root needs a folder"
      ROOT="$2"
      shift 2
      ;;
    -h | --help)
      sed -n '3,/^# The last line/p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    --)
      shift
      while [ $# -gt 0 ]; do
        FILES+=("$1")
        shift
      done
      ;;
    -*) could_not_check "unknown option: $1" ;;
    *)
      FILES+=("$1")
      shift
      ;;
  esac
done
[ -d "$ROOT" ] || could_not_check "no such folder: $ROOT"
ROOT="$(cd "$ROOT" && pwd)"
WF="$ROOT/.github/workflows"

if [ "${#FILES[@]}" -gt 0 ]; then
  EXPLICIT=1
  for f in "${FILES[@]}"; do
    [ -f "$f" ] || could_not_check "no such rule file: $f"
  done
else
  [ -d "$ROOT/.cursor/rules" ] || could_not_check "no rules folder: $ROOT/.cursor/rules"
  while IFS= read -r f; do FILES+=("$f"); done < <(find "$ROOT/.cursor/rules" -maxdepth 1 \
    -type f -name '*.mdc' | LC_ALL=C sort)
  [ "${#FILES[@]}" -gt 0 ] || could_not_check "no .mdc file in $ROOT/.cursor/rules"
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/check-current-state.XXXXXX")" || could_not_check "no temp dir"
trap 'rm -rf "$TMP"' EXIT

# blocks <file> <prefix>: writes each block to <prefix>.<k> and prints "<k> TAB <heading line>".
# awk prints a block's index line while it is still writing that block's file, so the caller
# writes the index to a file and reads it only after awk has exited: read from a pipe, a block
# file could be read before it exists, and a dated block would read as undated.
blocks() {
  awk -v pre="$2" '
    /^(```|~~~)/ { fence = !fence }
    !fence && /^#+[ \t]/ {
      level = match($0, /[^#]/) - 1
      if (inb && level <= blevel) { inb = 0; close(out) }
      if (!inb && tolower($0) ~ /^#+[ \t]+current state/) {
        inb = 1; blevel = level; k++; out = pre "." k
        printf "%d\t%d\n", k, FNR
      }
    }
    inb { print > out }
  ' "$1"
}

# is_in <word> <newline-separated list>
is_in() { grep -qxF -- "$1" <<<"$2"; }

FINDINGS=0
UNFILLED=0
NBLOCKS=0
ALL_NAMES=""
fi_n=0
for f in "${FILES[@]}"; do
  fi_n=$((fi_n + 1))
  shown="${f#"$ROOT"/}"
  found=0
  blocks "$f" "$TMP/$fi_n" >"$TMP/$fi_n.idx"
  while IFS="$(printf '\t')" read -r k line; do
    [ -n "$k" ] || continue
    found=1
    NBLOCKS=$((NBLOCKS + 1))
    b="$TMP/$fi_n.$k"
    echo "check-current-state: $shown:$line: current-state block"
    text="$(cat "$b")"
    text="${text//"$MENTION"/}"
    case "$text" in
      *"$MARK"*)
        echo "  not checked: it still holds a fill marker"
        UNFILLED=$((UNFILLED + 1))
        continue
        ;;
    esac
    date="$(grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}' "$b" | head -n 1)"
    if [ -z "$date" ]; then
      echo "  FINDING: no date (YYYY-MM-DD) in the block: record when it was last checked"
      FINDINGS=$((FINDINGS + 1))
    fi
    names=""
    while IFS= read -r tok; do
      [ -n "$tok" ] || continue
      case "$tok" in
        .github/workflows/*) tok="${tok##*/}" ;;
        */.github/workflows/*)
          is_in "$tok" "$names" && continue
          names="$names$tok"$'\n'
          ALL_NAMES="$ALL_NAMES$tok"$'\n'
          p="${tok%%/.github/workflows/*}"
          if [ -f "$ROOT/.gitmodules" ] && ! git config --file "$ROOT/.gitmodules" --get-regexp '\.path$' \
            | cut -d' ' -f2- | grep -qxF -- "$p"; then
            echo "  FINDING: it names $tok, and $p is no product here (.gitmodules)"
            FINDINGS=$((FINDINGS + 1))
          elif [ -z "$(ls -A "$ROOT/$p" 2>/dev/null)" ]; then
            echo "  $p is not checked out here, so $tok was not looked for"
          elif [ ! -f "$ROOT/$tok" ]; then
            echo "  FINDING: it names $tok, which is not there"
            FINDINGS=$((FINDINGS + 1))
          fi
          continue
          ;;
        */*) continue ;;
        *.yml | *.yaml | *.yml.example | *.yaml.example) ;;
        *)
          # A bare non-YAML name (.env.example) can still name a present *.example workflow.
          ALL_NAMES="$ALL_NAMES$tok"$'\n'
          continue
          ;;
      esac
      ALL_NAMES="$ALL_NAMES$tok"$'\n'
      is_in "$tok" "$names" && continue
      names="$names$tok"$'\n'
      if [ ! -f "$WF/$tok" ]; then
        echo "  FINDING: it names $tok, which is not in .github/workflows/"
        FINDINGS=$((FINDINGS + 1))
      fi
    done < <(grep -oE '[A-Za-z0-9_./-]+\.(ya?ml(\.example)?|example)' "$b")
    listed="$(printf '%s' "$names" | tr '\n' ' ')"
    listed="${listed% }"
    echo "  read: dated ${date:-never}; names ${listed:-no workflow}"
  done <"$TMP/$fi_n.idx"
  if [ "$found" -eq 0 ] && [ "$EXPLICIT" -eq 1 ]; then
    echo "check-current-state: $shown: no current-state block"
    UNFILLED=$((UNFILLED + 1))
  fi
done

if [ "$NBLOCKS" -eq 0 ]; then
  could_not_check "no current-state block in the rules read"
fi

if [ "$UNFILLED" -gt 0 ]; then
  echo "check-current-state: the workflows present were not checked: a block is not judged"
elif [ -d "$WF" ]; then
  while IFS= read -r w; do
    name="${w##*/}"
    is_in "$name" "$ALL_NAMES" && continue
    echo "check-current-state: FINDING: .github/workflows/$name is named by no current-state block"
    FINDINGS=$((FINDINGS + 1))
  done < <(find "$WF" -maxdepth 1 -type f \
    \( -name '*.yml' -o -name '*.yaml' -o -name '*.example' \) | LC_ALL=C sort)
fi
if [ "$UNFILLED" -eq 0 ] && [ -f "$ROOT/.gitmodules" ]; then
  while IFS= read -r p; do
    for w in "$ROOT/$p"/.github/workflows/*.yml "$ROOT/$p"/.github/workflows/*.yaml; do
      [ -f "$w" ] || continue
      name="$p/.github/workflows/${w##*/}"
      is_in "$name" "$ALL_NAMES" || is_in "${w##*/}" "$ALL_NAMES" && continue
      echo "check-current-state: FINDING: $name is named by no current-state block"
      FINDINGS=$((FINDINGS + 1))
    done
  done < <(git config --file "$ROOT/.gitmodules" --get-regexp '\.path$' 2>/dev/null | cut -d' ' -f2-)
fi

if [ "$FINDINGS" -gt 0 ]; then
  echo "VERDICT: finding"
  exit 1
fi
if [ "$UNFILLED" -gt 0 ]; then
  echo "VERDICT: could not check"
  exit 2
fi
echo "VERDICT: verified"
exit 0
