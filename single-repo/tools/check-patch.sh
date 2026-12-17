#!/usr/bin/env bash
#
# check-patch.sh - name what a patch DOES before it is applied, and refuse the surprises.
#
# What:  for each patch, against the repository the current directory is in, and without applying
#        anything:
#          1. prints `git apply --stat --summary`, so the operation is always on screen (for a
#             pure modification the summary part is empty, and that emptiness is the signal);
#          2. refuses a delete, rename, copy or mode change unless --allow-ops says it is intended
#             (a created file is listed and passes: it is the ordinary handed-over patch);
#          3. refuses a path change that has NO rename header, whatever the flags: git applies it
#             as a delete plus a create and --summary prints nothing for it, so it is found by
#             comparing git's own old (-R --numstat) and new (--numstat) name for every file;
#          4. refuses an absolute path or one with a '..' component, whatever the flags;
#          5. with --only, refuses a path (old or new name) that matches none of the globs the
#             patch claims to touch;
#          6. runs `git apply --check` at the same -pN and refuses the patch when it fails.
#        Every step runs even after one refuses, so one read names every problem.
# Why:   `git apply --check` answers "does this patch apply" and nothing else. A patch generated
#        against a scratch copy, with a prefix that doubles a directory, can pass --check at one
#        strip level and, applied, delete tracked files and create a stray directory. A patch can
#        be right about what it changes and wrong about what it is; this reads what it is.
# Limits: paths are judged AFTER -pN strips them, because those are the paths git will touch. A
#        creation at a mangled but relative path passes steps 2 to 4, which is why step 1 always
#        prints and why --only exists.
#
# Usage:
#   tools/check-patch.sh [--allow-ops] [-pN] [--only <glob>]... [--] <patch>...
#     --allow-ops    a delete, rename, copy or mode change is intended (never lifts 3 or 4)
#     -pN            strip level passed to every git call (default -p1)
#     --only <glob>  every touched path must match one of these globs (repeatable; a glob is a
#                    shell case pattern, so * also matches '/')
#     -h, --help     print this usage and exit 0
#
# Exit codes: 0 every patch passed, 1 a patch was refused, 2 could not check (bad usage, an
#             unreadable patch, or not inside a git work tree): nothing was judged.
# The last line is VERDICT: verified | finding | could not check.

set -uo pipefail

could_not_check() {
  printf 'check-patch: %s\n' "$1" >&2
  printf 'usage: check-patch.sh [--allow-ops] [-pN] [--only <glob>]... <patch>...\n' >&2
  echo "VERDICT: could not check"
  exit 2
}

ALLOW_OPS=0
STRIP=1
ONLY=()
while [ $# -gt 0 ]; do
  case "$1" in
    --allow-ops) ALLOW_OPS=1 ;;
    -p[0-9] | -p[0-9][0-9]) STRIP="${1#-p}" ;;
    --only)
      [ $# -ge 2 ] && [ -n "$2" ] || could_not_check "--only needs a glob"
      ONLY+=("$2")
      shift
      ;;
    -h | --help)
      sed -n '3,/^# The last line/p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    --)
      shift
      break
      ;;
    -*) could_not_check "unknown option $1" ;;
    *) break ;;
  esac
  shift
done
[ $# -gt 0 ] || could_not_check "no patch named"

# Git exports GIT_DIR to every hook, and an inherited GIT_DIR overrides both `git -C` and the
# current directory. The repository judged must be the one the caller is standing in.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
TOP="$(git rev-parse --show-toplevel 2>/dev/null)"
[ -n "$TOP" ] || could_not_check "not inside a git work tree: run it from the repository it targets"

# Every name is checked before any patch is, so a typo in the third cannot leave a partial pass.
for p in "$@"; do
  { [ -f "$p" ] && [ -r "$p" ]; } || could_not_check "cannot read patch $p"
done

TMP="$(mktemp -d "${TMPDIR:-/tmp}/check-patch.XXXXXX")" || could_not_check "no temporary directory"
trap 'rm -rf "$TMP"' EXIT
TAB="$(printf '\t')"
NL='
'
ABS=""

# Every git call runs from the top level: run from a subdirectory, git apply silently ignores the
# files outside it, and the check would pass a patch it never read.
ap() { git -C "$TOP" apply "-p$STRIP" "$@" "$ABS"; }
indent() { sed 's/^ */    /'; }
is_unsafe() {
  case "$1" in
    /* | .. | ../* | */.. | */../*) return 0 ;;
  esac
  return 1
}
# in_only <path>: true when no --only was given or the path matches one of its globs.
in_only() {
  local glob
  [ "${#ONLY[@]}" -gt 0 ] || return 0
  for glob in "${ONLY[@]}"; do
    # shellcheck disable=SC2254 # the glob is a pattern on purpose
    case "$1" in $glob) return 0 ;; esac
  done
  return 1
}

# check_one <patch>: prints what the patch does; returns 1 when any step refuses it.
check_one() {
  local patch="$1" out summary ops old new moves="" unsafe="" outside="" n_moves=0 n_headed
  local refused=0
  printf 'check-patch: %s (-p%s)\n' "$patch" "$STRIP"

  # 1. The operation, always on screen.
  if ! out="$(ap --stat --summary 2>&1)"; then
    printf '%s\n' "$out" | indent >&2
    printf 'check-patch: REFUSED %s - git cannot read it as a patch at -p%s\n' \
      "$patch" "$STRIP" >&2
    return 1
  fi
  printf '%s\n' "$out"
  summary="$(ap --summary 2>&1)"

  # 2. Anything beyond modify and create. The indented "mode change" line git prints under a
  # rename is matched too: it belongs to that rename and is refused with it.
  ops="$(grep -E '^ +(delete|rename|copy|mode change) ' <<<"$summary")"
  if [ -n "$ops" ] && [ "$ALLOW_OPS" -eq 0 ]; then
    printf 'check-patch: REFUSED %s - it does more than modify and create files:\n' "$patch" >&2
    printf '%s\n' "$ops" | indent >&2
    printf '    pass --allow-ops if that is intended\n' >&2
    refused=1
  fi

  # 3, 4 and 5 read git's own parse of every name. --numstat prints a file's new name (the old
  # one for a delete), and -R swaps the sides so the same call prints its old name. -z keeps a
  # name with a space, a quote or a newline byte-exact.
  if ! ap --numstat -z >"$TMP/new" 2>/dev/null || ! ap -R --numstat -z >"$TMP/old" 2>/dev/null; then
    printf 'check-patch: REFUSED %s - git could not list the paths it touches\n' "$patch" >&2
    return 1
  fi
  # -R lists the files in REVERSE order (git reverses the patch to apply it backwards), so the
  # old names are read into an array first and taken from its far end. bash 3.2 has no mapfile.
  local olds=() n_old=0 k
  while IFS= read -r -d '' old; do
    olds[n_old]="$old"
    n_old=$((n_old + 1))
  done <"$TMP/old"
  k=$n_old
  while IFS= read -r -d '' new; do
    k=$((k - 1))
    [ "$k" -ge 0 ] || break
    old="${olds[k]}"
    # A record is "<added>TAB<deleted>TAB<name>": the name is everything after the second tab.
    old="${old#*"$TAB"}"
    old="${old#*"$TAB"}"
    new="${new#*"$TAB"}"
    new="${new#*"$TAB"}"
    is_unsafe "$old" && unsafe="$unsafe    $old$NL"
    in_only "$old" || outside="$outside    $old$NL"
    [ "$old" = "$new" ] && continue
    n_moves=$((n_moves + 1))
    moves="$moves    $old => $new$NL"
    is_unsafe "$new" && unsafe="$unsafe    $new$NL"
    in_only "$new" || outside="$outside    $new$NL"
  done <"$TMP/new"
  # The two listings name the same files. If git ever disagreed with itself, nothing above could
  # be paired, and a check that cannot pair must not pass.
  if [ "$k" -ne 0 ]; then
    printf 'check-patch: REFUSED %s - git listed its files differently forwards and in reverse\n' \
      "$patch" >&2
    return 1
  fi

  # 3. A rename or copy that HAS its header prints one summary line, so path changes beyond that
  # count have none. Which of several they are cannot be told apart, so every one is listed.
  n_headed="$(grep -cE '^ +(rename|copy) ' <<<"$summary")"
  if [ "$n_moves" -gt "$n_headed" ]; then
    printf 'check-patch: REFUSED %s - a path changes with no rename header:\n' "$patch" >&2
    printf '%s' "$moves" >&2
    printf '    git applies that as a delete plus a create, and --summary prints nothing\n' >&2
    printf '    for it: the prefixes do not match the paths. Regenerate the patch inside\n' >&2
    printf '    the repository; --allow-ops does not lift this\n' >&2
    refused=1
  fi

  # 4. Outside the repository, or climbing out of it.
  if [ -n "$unsafe" ]; then
    printf "check-patch: REFUSED %s - an absolute or '..' path, which no flag lifts:\n" "$patch" >&2
    printf '%s' "$unsafe" >&2
    refused=1
  fi

  # 5. Beyond what the patch claims to touch.
  if [ -n "$outside" ]; then
    printf 'check-patch: REFUSED %s - it touches a path outside --only:\n' "$patch" >&2
    printf '%s' "$outside" >&2
    refused=1
  fi

  # 6. Applicability, last, and only that.
  if ! out="$(ap --check 2>&1)"; then
    printf 'check-patch: REFUSED %s - it does not apply at -p%s:\n' "$patch" "$STRIP" >&2
    printf '%s\n' "$out" | indent >&2
    refused=1
  fi

  [ "$refused" -eq 0 ] || return 1
  if [ -n "$ops" ]; then
    printf 'check-patch: OK %s - the operations above are allowed by --allow-ops\n' "$patch"
  elif [ -z "$summary" ]; then
    printf 'check-patch: OK %s - a pure modification: the summary is empty\n' "$patch"
  else
    printf 'check-patch: OK %s - its summary has no delete, rename, copy or mode change\n' \
      "$patch"
  fi
}

STATUS=0
for p in "$@"; do
  case "$p" in
    /*) ABS="$p" ;;
    *) ABS="$PWD/$p" ;;
  esac
  check_one "$p" || STATUS=1
done
if [ "$STATUS" -eq 0 ]; then
  echo "VERDICT: verified"
  exit 0
fi
echo "VERDICT: finding"
exit 1
