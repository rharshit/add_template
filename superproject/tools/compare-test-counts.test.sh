#!/usr/bin/env bash
#
# compare-test-counts.test.sh - behavioural tests for tools/compare-test-counts.sh.
#
# A rename or refactor that compiles can still lose tests: a class moved where the runner does
# not look, a fixture that no longer resolves. Each leaves its suite green with fewer tests in it.
# These cases pin that a drop, per suite, is a finding; that a suite gone from the run is a
# finding; that growth is not; that JUnit tests are counted by <testcase> element, never by an
# attribute; and that an input with nothing in it is "could not check", never "verified".
#
# Everything runs under mktemp, never in this repository.
#
# Run:  bash tools/compare-test-counts.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/compare-test-counts.sh"

PASS=0
FAILS=0
ok() { PASS=$((PASS + 1)); }
bad() {
  FAILS=$((FAILS + 1))
  echo "  FAIL - $1"
}

echo "compare-test-counts.test.sh"
[ -f "$TOOL" ] || {
  echo "  FAIL - tool exists: $TOOL"
  echo "compare-test-counts.test.sh: 0 passed, 1 failed"
  exit 1
}

W="$(mktemp -d "${TMPDIR:-/tmp}/compare-test-counts-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT

O=""
RC=0
run() {
  O="$(cd "$W" && bash "$TOOL" "$@" 2>&1)"
  RC=$?
}
last_line() { printf '%s\n' "$1" | tail -n 1; }
# expect <label> <wanted rc> <wanted verdict> <text the output must contain>...
expect() {
  local label="$1" want="$2" verdict="$3" s
  shift 3
  if [ "$RC" != "$want" ]; then
    bad "$label: rc $RC, wanted $want. Output: $O"
    return
  fi
  if [ "$(last_line "$O")" != "VERDICT: $verdict" ]; then
    bad "$label: the last line is not 'VERDICT: $verdict'. Output: $O"
    return
  fi
  for s in "$@"; do
    case "$O" in
      *"$s"*) ;;
      *)
        bad "$label: the output lacks '$s'. Output: $O"
        return
        ;;
    esac
  done
  ok
}
lacks() {
  case "$O" in
    *"$2"*) bad "$1: the output should not contain '$2'. Output: $O" ;;
    *) ok ;;
  esac
}

# junit <file> <n>: a JUnit report holding n <testcase> elements, and a misleading tests= count.
junit() {
  local i=0
  mkdir -p "$(dirname "$1")"
  {
    printf '<?xml version="1.0" encoding="UTF-8"?>\n'
    printf '<testsuite name="s" tests="0" failures="0">\n'
    while [ "$i" -lt "$2" ]; do
      printf '  <testcase classname="c" name="t%s" time="0.01"/>\n' "$i"
      i=$((i + 1))
    done
    printf '</testsuite>\n'
  } >"$1"
}

# --- baseline and an equal run, as JUnit report directories
junit "$W/base/TEST-alpha.xml" 3
junit "$W/base/TEST-beta.xml" 2
junit "$W/base/nested/TEST-gamma.xml" 1
cp -R "$W/base" "$W/same"
run base same
expect "1 an equal run" 0 verified "TEST-alpha.xml" "nested/TEST-gamma.xml" "6 -> 6"
lacks "1b an equal run has no drop" "DROP"

# --- 1c. a directory named with a trailing slash names its suites the same way
run base/ same/
expect "1c trailing slashes" 0 verified "SAME   TEST-alpha.xml: 3 -> 3"
lacks "1c' no suite is gone" "GONE"

# --- 2. a suite that ran fewer tests is a finding, naming the suite and both counts
cp -R "$W/base" "$W/fewer"
junit "$W/fewer/TEST-alpha.xml" 2
run base fewer
expect "2 a drop in one suite" 1 finding "DROP" "TEST-alpha.xml" "3 -> 2"
lacks "2b an unchanged suite is not a drop" "DROP   TEST-beta.xml"

# --- 3. a suite missing from the run is a finding
cp -R "$W/base" "$W/missing"
rm "$W/missing/TEST-beta.xml"
run base missing
expect "3 a suite gone from the run" 1 finding "GONE" "TEST-beta.xml" "2 -> missing"

# --- 4. growth and a new suite are reported, and are not findings
cp -R "$W/base" "$W/more"
junit "$W/more/TEST-alpha.xml" 5
junit "$W/more/TEST-delta.xml" 4
run base more
expect "4 more tests and a new suite" 0 verified "TEST-alpha.xml" "3 -> 5" "NEW" "TEST-delta.xml"

# --- 5. JUnit counting: elements, never attributes; a tag split over lines; no <testcases>
mkdir -p "$W/shape-base" "$W/shape-run"
junit "$W/shape-base/r.xml" 3
{
  printf '<testsuites tests="99">\n<testsuite name="s" tests="3">\n'
  printf '  <testcase\n    classname="c" name="split"></testcase>\n'
  printf '  <testcase classname="c" name="open">\n  </testcase><testcase name="same-line"/>\n'
  printf '  <testcases-note>not a test</testcases-note>\n'
  printf '</testsuite>\n</testsuites>\n'
} >"$W/shape-run/r.xml"
run shape-base shape-run
expect "5 three testcase elements, however written" 0 verified "r.xml" "3 -> 3"

# --- 6. a counts file: "<suite> <count>" lines, comments and blank lines ignored
printf '# baseline\n\nunit 10\nintegration 4\n' >"$W/base.counts"
printf 'unit 10\nintegration 3\n' >"$W/run.counts"
run base.counts run.counts
expect "6a a counts-file drop" 1 finding "DROP" "integration" "4 -> 3"
printf 'unit 12\nintegration 4\n' >"$W/ok.counts"
run base.counts ok.counts
expect "6b an equal-or-higher counts file" 0 verified "unit" "10 -> 12"

# --- 7. a directory baseline against a counts-file run (the suite names are the file paths)
printf 'TEST-alpha.xml 3\nTEST-beta.xml 1\nnested/TEST-gamma.xml 1\n' >"$W/mixed.counts"
run base mixed.counts
expect "7 a directory against a counts file" 1 finding "DROP" "TEST-beta.xml" "2 -> 1"

# --- 8. could not check: nothing was compared, so nothing is known
run
expect "8a no arguments" 2 "could not check"
run base
expect "8b one argument" 2 "could not check"
run base no-such-dir
expect "8c a missing run" 2 "could not check" "no-such-dir"
mkdir -p "$W/empty"
run base empty
expect "8d a report directory with no XML (a suite that never ran is not empty)" 2 \
  "could not check" "empty"
printf '# nothing\n' >"$W/none.counts"
run none.counts run.counts
expect "8e a counts file with no suites" 2 "could not check" "none.counts"
printf 'unit ten\n' >"$W/bad.counts"
run base.counts bad.counts
expect "8f a malformed counts line" 2 "could not check" "bad.counts:1"
printf 'unit 1\nunit 2\n' >"$W/dup.counts"
run base.counts dup.counts
expect "8g a suite named twice" 2 "could not check" "unit"
run --no-such-flag base same
expect "8h an unknown option" 2 "could not check"

echo "compare-test-counts.test.sh: $PASS passed, $FAILS failed"
[ "$FAILS" -eq 0 ]
