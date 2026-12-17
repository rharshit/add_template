#!/usr/bin/env bash
#
# compare-test-counts.sh - report a drop in the number of tests run, suite by suite.
#
# What:  compares a baseline test run with a later one and prints, per suite, the number of
#        tests each ran. A suite that ran fewer tests (DROP) or that is gone from the run (GONE)
#        is a finding; a suite that ran more (MORE) or is new (NEW) is reported and passes.
# Why:   a rename or refactor that compiles can still lose tests - a class moved where the runner
#        does not look, a report folder no longer written, a fixture that no longer resolves and
#        so skips. Each leaves its suite green with fewer tests in it, and only a count shows it.
#
# Inputs: each side is either
#   - a directory of JUnit XML reports (what most runners write: surefire, pytest --junitxml,
#     vitest and jest junit reporters, go-junit-report, cargo nextest). Every *.xml file under it
#     is one suite, named by its path relative to the directory; its count is the number of
#     <testcase> ELEMENTS in it, never a tests= attribute (some runners write tests="0" on an
#     outer class whose tests run in nested ones). A directory holding no *.xml is refused: a
#     suite that never ran is not an empty suite. A <testcase in an XML comment is counted.
#   - a counts file: one "<suite> <count>" line per suite (the name has no spaces, the count is a
#     whole number); blank lines and lines starting with # are ignored. Write one by hand from a
#     runner's "N passed" summary, or keep a copy of the baseline's report directory instead,
#     since a later run usually overwrites it.
#   The two sides may differ in kind; their suite names must match.
#
# Usage:
#   tools/compare-test-counts.sh <baseline> <run>
#     -h, --help   print this usage and exit 0
#
# Exit codes: 0 no suite dropped, 1 a suite dropped or is gone, 2 could not check (bad usage, a
#             missing input, a malformed counts file, or a side with no suites).
# The last line is VERDICT: verified | finding | could not check.

set -uo pipefail

could_not_check() {
  printf 'compare-test-counts: %s\n' "$1" >&2
  echo "VERDICT: could not check"
  exit 2
}

ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      sed -n '3,/^# The last line/p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    --)
      shift
      while [ $# -gt 0 ]; do
        ARGS+=("$1")
        shift
      done
      ;;
    -*) could_not_check "unknown option: $1" ;;
    *)
      ARGS+=("$1")
      shift
      ;;
  esac
done
[ "${#ARGS[@]}" -eq 2 ] || could_not_check "usage: compare-test-counts.sh <baseline> <run>"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/compare-test-counts.XXXXXX")" || could_not_check "no temp dir"
trap 'rm -rf "$TMP"' EXIT

# count_junit <file>: the number of <testcase> elements. A space is added to each line so a tag
# whose attributes continue on the next line still ends in a delimiter; </testcase> and a longer
# name such as <testcases> do not match.
count_junit() {
  awk '{ s = $0 " "; n += gsub(/<testcase[ \t\/>]/, "", s) } END { print n + 0 }' "$1"
}

# load <input> <out>: writes "<suite> TAB <count>" lines, sorted by suite, or refuses the input.
load() {
  local in="$1" out="$2" f rel err
  if [ -d "$in" ]; then
    # Strip trailing slashes, or the directory itself would stay in every suite name.
    while [ "${#in}" -gt 1 ] && [ "${in%/}" != "$in" ]; do in="${in%/}"; done
    : >"$out.raw"
    while IFS= read -r f; do
      rel="${f#"$in"/}"
      printf '%s\t%s\n' "$rel" "$(count_junit "$f")" >>"$out.raw"
    done < <(find "$in" -type f -name '*.xml' | LC_ALL=C sort)
    [ -s "$out.raw" ] || could_not_check "$in: a report directory with no *.xml file"
  elif [ -f "$in" ]; then
    err="$(awk -v f="$in" '
      /^[[:space:]]*(#|$)/ { next }
      NF != 2 || $2 !~ /^[0-9]+$/ { print f ":" FNR ": not a <suite> <count> line: " $0; exit }
      seen[$1]++ { print f ":" FNR ": suite " $1 " named twice"; exit }
      { printf "%s\t%s\n", $1, $2 > out }
    ' out="$out.raw" "$in")"
    [ -z "$err" ] || could_not_check "$err"
    [ -s "$out.raw" ] || could_not_check "$in: a counts file with no suites"
  else
    could_not_check "no such file or directory: $in"
  fi
  LC_ALL=C sort -t "$(printf '\t')" -k1,1 "$out.raw" >"$out"
}

BASE="${ARGS[0]}"
RUN="${ARGS[1]}"
load "$BASE" "$TMP/base"
load "$RUN" "$TMP/run"

echo "compare-test-counts: $BASE -> $RUN"
# Both lists are read into one awk: the run first (into a map), then the baseline in order, then
# the run's suites the baseline lacks.
awk -F '\t' '
  FNR == NR { run[$1] = $2; order[++n] = $1; next }
  {
    seen[$1] = 1
    tb += $2
    if (!($1 in run)) { printf "GONE   %s: %s -> missing\n", $1, $2; bad = 1; next }
    tr += run[$1]
    tag = "SAME"
    if (run[$1] + 0 < $2 + 0) { tag = "DROP"; bad = 1 } else if (run[$1] + 0 > $2 + 0) tag = "MORE"
    printf "%-5s  %s: %s -> %s\n", tag, $1, $2, run[$1]
  }
  END {
    for (i = 1; i <= n; i++) if (!(order[i] in seen)) {
      printf "NEW    %s: none -> %s\n", order[i], run[order[i]]
      tr += run[order[i]]
    }
    printf "total: %d -> %d\n", tb, tr
    exit bad
  }
' "$TMP/run" "$TMP/base"
STATUS=$?

if [ "$STATUS" -eq 0 ]; then
  echo "VERDICT: verified"
  exit 0
fi
[ "$STATUS" -eq 1 ] || could_not_check "the comparison itself failed (awk exit $STATUS)"
echo "compare-test-counts: a suite ran fewer tests than the baseline, or did not run" >&2
echo "VERDICT: finding"
exit 1
