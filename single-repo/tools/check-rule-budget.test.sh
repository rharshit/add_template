#!/usr/bin/env bash
#
# check-rule-budget.test.sh - behavioural tests for tools/check-rule-budget.sh.
#
# Every always-on rule is read at the start of every session, so their total size is a cost paid
# on every task. These cases pin that only rules whose frontmatter says alwaysApply: true are
# counted, per file and in total; that a total above the budget is a finding and one at or below
# it is not; that the budget comes from the conf (default 200000); and that a missing rules folder
# or a bad budget is "could not check", never "verified".
#
# Everything runs under mktemp, never in this repository.
#
# Run:  bash tools/check-rule-budget.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/check-rule-budget.sh"
CONF="$HERE/check-rule-budget.conf"

PASS=0
FAILS=0
ok() { PASS=$((PASS + 1)); }
bad() {
  FAILS=$((FAILS + 1))
  echo "  FAIL - $1"
}

echo "check-rule-budget.test.sh"
[ -f "$TOOL" ] || {
  echo "  FAIL - tool exists: $TOOL"
  echo "check-rule-budget.test.sh: 0 passed, 1 failed"
  exit 1
}

W="$(mktemp -d "${TMPDIR:-/tmp}/check-rule-budget-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT

O=""
RC=0
# run <dir> <args>...: runs the tool installed at <dir>/tools, from <dir>.
run() {
  local d="$1"
  shift
  O="$(cd "$d" && bash tools/check-rule-budget.sh "$@" 2>&1)"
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

# project <dir>: a scratch project with the tool installed and no conf.
project() {
  mkdir -p "$1/tools" "$1/.cursor/rules"
  cp "$TOOL" "$1/tools/"
}
# rule <file> <alwaysApply value or "none"> <body bytes>: a rule of a known total size.
rule() {
  {
    printf -- '---\ndescription: a rule\n'
    [ "$2" = none ] || printf 'alwaysApply: %s\n' "$2"
    printf -- '---\n'
    head -c "$3" /dev/zero | tr '\0' 'x'
  } >"$1"
}
size() { wc -c <"$1" | tr -d ' '; }

# --- 1. only alwaysApply: true counts, per file and in total, under the default budget
P1="$W/p1"
project "$P1"
rule "$P1/.cursor/rules/00-always.mdc" true 1000
rule "$P1/.cursor/rules/01-also.mdc" true 500
rule "$P1/.cursor/rules/10-scoped.mdc" false 9000
rule "$P1/.cursor/rules/11-plain.mdc" none 9000
printf 'alwaysApply: true\nno frontmatter here\n' >"$P1/.cursor/rules/12-nofront.mdc"
printf -- '---\ndescription: x\n---\nalwaysApply: true\n' >"$P1/.cursor/rules/13-body.mdc"
printf -- '---\nalwaysApply: true\nthe frontmatter never closes\n' >"$P1/.cursor/rules/14-open.mdc"
A="$(size "$P1/.cursor/rules/00-always.mdc")"
B="$(size "$P1/.cursor/rules/01-also.mdc")"
T=$((A + B))
run "$P1"
expect "1 two always-on rules under the default budget" 0 verified \
  "$A  00-always.mdc" "$B  01-also.mdc" "$T bytes in 2 always-on rules" "budget 200000"
lacks "1b a scoped rule is not counted" "10-scoped.mdc"
lacks "1c a rule with no alwaysApply is not counted" "11-plain.mdc"
lacks "1d alwaysApply outside the frontmatter is not counted" "12-nofront.mdc"
lacks "1e alwaysApply in the body is not counted" "13-body.mdc"
lacks "1f a frontmatter that never closes is not counted" "14-open.mdc"

# --- 2. the budget comes from the conf beside the tool; above it is a finding
printf 'BUDGET_BYTES=%s\n' "$((T - 1))" >"$P1/tools/check-rule-budget.conf"
run "$P1"
expect "2a one byte over a conf budget" 1 finding "budget $((T - 1))" "over by 1"
printf '# comment\nBUDGET_BYTES = %s  # exactly\n' "$T" >"$P1/tools/check-rule-budget.conf"
run "$P1"
expect "2b exactly at the budget, spaces and a comment in the conf" 0 verified "budget $T"
rm "$P1/tools/check-rule-budget.conf"

# --- 3. --conf and --rules name another conf and folder
mkdir -p "$W/elsewhere"
printf 'BUDGET_BYTES=10\n' >"$W/elsewhere/tight.conf"
run "$P1" --conf "$W/elsewhere/tight.conf"
expect "3a --conf" 1 finding "budget 10"
mkdir -p "$W/other-rules"
rule "$W/other-rules/a.mdc" true 10
run "$P1" --rules "$W/other-rules"
expect "3b --rules" 0 verified "a.mdc" "in 1 always-on rule"
lacks "3b' --rules reads only that folder" "00-always.mdc"

# --- 4. the shipped conf parses and holds the reviewed budget: the always-on set was reviewed at
#     this size, and growth past it warns. A total one byte under it passes; one byte over warns.
SHIPPED=204800
if [ -f "$CONF" ]; then
  if grep -q 'always-on set reviewed at this size on 2026-12-19; growth past it warns' "$CONF"; then
    ok "4a the shipped conf says when the always-on set was reviewed at this size"
  else
    bad "4a the shipped conf says when the always-on set was reviewed at this size"
  fi
  P4="$W/p4"
  project "$P4"
  cp "$CONF" "$P4/tools/check-rule-budget.conf"
  rule "$P4/.cursor/rules/00-big.mdc" true 1
  OVER=$(($(size "$P4/.cursor/rules/00-big.mdc") - 1))
  rule "$P4/.cursor/rules/00-big.mdc" true $((SHIPPED - 1 - OVER))
  run "$P4"
  expect "4b one byte under the shipped budget passes" 0 verified "budget $SHIPPED" \
    "$((SHIPPED - 1)) bytes in 1 always-on rule"
  rule "$P4/.cursor/rules/00-big.mdc" true $((SHIPPED + 1 - OVER))
  run "$P4"
  expect "4c one byte over the shipped budget warns" 1 finding "budget $SHIPPED" "over by 1"
else
  bad "4 the shipped conf exists: $CONF"
fi

# --- 5. rules present but none always-on: measured, zero, verified
P5="$W/p5"
project "$P5"
rule "$P5/.cursor/rules/10-scoped.mdc" false 10
run "$P5"
expect "5 no always-on rule" 0 verified "0 bytes in 0 always-on rules"

# --- 6. could not check: nothing to measure, or no budget to measure against
P6="$W/p6"
project "$P6"
run "$P6"
expect "6a a rules folder with no .mdc file" 2 "could not check" ".cursor/rules"
rm -rf "$P6/.cursor"
run "$P6"
expect "6b no rules folder" 2 "could not check"
run "$P1" --conf "$W/no-such.conf"
expect "6c a named conf that does not exist" 2 "could not check" "no-such.conf"
printf 'BUDGET_BYTES=lots\n' >"$W/elsewhere/bad.conf"
run "$P1" --conf "$W/elsewhere/bad.conf"
expect "6d a budget that is not a whole number" 2 "could not check" "BUDGET_BYTES"
run "$P1" --no-such-flag
expect "6e an unknown option" 2 "could not check"
run "$P1" --conf
expect "6f --conf with no file" 2 "could not check"

echo "check-rule-budget.test.sh: $PASS passed, $FAILS failed"
[ "$FAILS" -eq 0 ]
