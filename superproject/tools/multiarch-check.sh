#!/usr/bin/env bash
#
# multiarch-check.sh - check that build files name every target platform and pin none.
#
# Why: an artifact must run on every supported machine, not only the one that built it (rule
# 26-multi-arch-and-multi-platform-builds). This checker reads the target matrix from a conf file
# and scans the build files for the usual ways a single-platform build slips in.
#
# Usage:  multiarch-check.sh [--conf <file>]        (default conf: multiarch.conf beside this script)
#   -h, --help   this text
#
# Conf lines:  target <os>/<arch>   |   gap <os>/<arch> <reason words>   |   # comment
#
# Scanned (relative to the git top level; .git/ and node_modules/ skipped): Dockerfile*,
# Containerfile*, *compose*.yml|yaml, .github/workflows/*, Makefile, and *.sh under scripts/ or
# tools/ (multiarch-check* excluded). Findings:
#   (a) a compose file with a "platform:" key
#   (b) a script, workflow or Makefile line running "docker build" (use docker buildx build)
#   (c) a "docker buildx build" command with no --platform (continuation lines are joined)
#   (d) a target named in no scanned file as os/arch or os-arch, unless a gap line names it
#       (the gap reason is printed as info)
#   (e) a "# multi-arch-exempt:" marker with no reason on a docker build line
# A single-platform build of a local image that is never pushed is allowed when its build line
# (the last line of a continued command) carries "# multi-arch-exempt: <reason>" (rule 26): (b)
# and (c) then print "exempt: <file>:<line>: <reason>" instead of a finding.
#
# Exit codes: 0 verified, 1 a finding, 2 could not check (bad usage, conf missing or without a
# target, not a git repository). The last line is VERDICT: verified | finding | could not check.

set -uo pipefail

usage() { sed -n '2,/^# target, not a git/p' "$0" | sed 's/^# \{0,1\}//'; }

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF="$HERE/multiarch.conf"
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --conf)
      [ $# -ge 2 ] || {
        echo "--conf needs a file" >&2
        echo "VERDICT: could not check"
        exit 2
      }
      CONF="$2"
      shift 2
      ;;
    *)
      echo "unknown option: $1" >&2
      echo "VERDICT: could not check"
      exit 2
      ;;
  esac
done

cant() {
  echo "$1" >&2
  echo "VERDICT: could not check"
  exit 2
}

TOP="$(git rev-parse --show-toplevel 2>/dev/null)" || cant "not in a git repository"
[ -f "$CONF" ] || cant "conf not found: $CONF"

# --- read the conf ---
TARGETS="" GAPS="" # newline-separated: targets; "target<TAB>reason" for gaps
NL='
'
while IFS= read -r line || [ -n "$line" ]; do
  # shellcheck disable=SC2086  # word splitting on purpose: directive, platform, reason words
  set -- $line
  [ $# -gt 0 ] || continue
  case "$1" in
    "#"*) continue ;;
    target) [ $# -ge 2 ] && TARGETS="$TARGETS$2$NL" ;;
    gap) if [ $# -ge 2 ]; then
      p="$2"
      shift 2
      GAPS="$GAPS$p	$*$NL"
    fi ;;
  esac
done <"$CONF"
[ -n "$TARGETS" ] || cant "no 'target' line in $CONF"

# --- collect the files to scan ---
cd "$TOP" || cant "cannot enter $TOP"
FILES="$(find . \( -name .git -o -name node_modules \) -prune -o -type f ! -name 'multiarch-check*' \
  \( -name 'Dockerfile*' -o -name 'Containerfile*' -o -name '*compose*.yml' -o -name '*compose*.yaml' \
  -o -path '*/.github/workflows/*' -o -name Makefile \
  -o \( -name '*.sh' \( -path '*/scripts/*' -o -path '*/tools/*' \) \) \) -print | sed 's|^\./||' | LC_ALL=C sort)"

FINDINGS=0
finding() {
  echo "FINDING: $1"
  FINDINGS=$((FINDINGS + 1))
}

# --- (a) compose platform pins ---
for f in $FILES; do
  case "$f" in
    *compose*.yml | *compose*.yaml)
      hit="$(grep -nE '^[[:space:]]*platform:' "$f" | head -1)"
      [ -n "$hit" ] && finding "$f:${hit%%:*}: compose file pins platform (let the host pick its native variant)"
      ;;
  esac
done

# --- (b), (c) docker build lines in scripts, workflows, Makefiles ---
for f in $FILES; do
  case "$f" in
    *.sh | .github/workflows/* | */.github/workflows/* | Makefile | */Makefile) ;;
    *) continue ;;
  esac
  awk -v F="$f" '
    { line = $0
      start = NR
      while (line ~ /\\[ \t]*$/ && (getline nxt) > 0) { sub(/\\[ \t]*$/, " ", line); line = line nxt }
      if (line ~ /^[ \t]*#/) next
      plain = line ~ /docker[ \t]+build([ \t]|$)/
      noplat = line ~ /docker[ \t]+buildx[ \t]+build/ && line !~ /--platform/
      if (!plain && line !~ /docker[ \t]+buildx[ \t]+build/) next
      marked = match(line, /#[ \t]*multi-arch-exempt:/)
      reason = ""
      if (marked) {
        reason = substr(line, RSTART + RLENGTH)
        gsub(/^[ \t]+|[ \t]+$/, "", reason)
        if (reason == "") {
          printf "FINDING: %s:%d: multi-arch-exempt marker without a reason\n", F, start
          next
        }
      }
      if (!plain && !noplat) next
      if (marked) printf "exempt: %s:%d: %s\n", F, start, reason
      else if (plain)
        printf "FINDING: %s:%d: \"docker build\" is single-platform; use docker buildx build --platform ...\n", F, start
      else
        printf "FINDING: %s:%d: docker buildx build without --platform\n", F, start
    }' "$f"
done >"${TMPDIR:-/tmp}/multiarch.$$"
FOUND_BC="$(cat "${TMPDIR:-/tmp}/multiarch.$$")"
rm -f "${TMPDIR:-/tmp}/multiarch.$$"
if [ -n "$FOUND_BC" ]; then
  printf '%s\n' "$FOUND_BC"
  FINDINGS=$((FINDINGS + $(grep -c '^FINDING: ' <<<"$FOUND_BC")))
fi

# --- (d) every target named somewhere ---
CORPUS="$(for f in $FILES; do
  cat "$f"
  echo
done)"
while IFS= read -r t; do
  [ -n "$t" ] || continue
  dashed="$(printf '%s' "$t" | tr '/' '-')"
  if grep -qF -e "$t" -e "$dashed" <<<"$CORPUS"; then continue; fi
  reason="$(printf '%s' "$GAPS" | awk -F '\t' -v t="$t" '$1 == t { print $2; exit }')"
  if [ -n "$reason" ]; then
    echo "info: $t is a recorded gap: $reason"
  else
    finding "target $t is named in no scanned build file (add it, or record 'gap $t <reason>' in the conf)"
  fi
done <<EOT
$TARGETS
EOT

if [ "$FINDINGS" -gt 0 ]; then
  echo "$FINDINGS finding(s)"
  echo "VERDICT: finding"
  exit 1
fi
echo "every target is named and no build is single-platform"
echo "VERDICT: verified"
exit 0
