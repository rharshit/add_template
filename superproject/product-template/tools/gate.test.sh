#!/usr/bin/env bash
#
# gate.test.sh - behavioural tests for tools/gate.sh.
#
# Each case builds a scratch repository with the gate and a gate.conf whose step commands are
# small stand-ins, so the order, the skip reporting and the exit codes can be checked without any
# real toolchain.
#
# Run:  bash tools/gate.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/gate.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/gate-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test

echo "gate.test.sh"
[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

repo() { # fresh repo at $W/r with the gate and the given gate.conf body
  rm -rf "$W/r"
  mkdir -p "$W/r/tools"
  git -c core.hooksPath=/dev/null init -q "$W/r"
  cp "$TOOL" "$W/r/tools/gate.sh"
  printf '%s\n' "$1" >"$W/r/tools/gate.conf"
}
run() {
  OUT="$(cd "$W/r" && PATH="$W/bin:$W/lint:$PATH" bash tools/gate.sh "$@" 2>&1)"
  RC=$?
}
mkdir -p "$W/bin" "$W/lint"
# Stand-in shell linters that pass, so a case does not depend on what this machine has installed:
# the shell step reads the untracked tools/gate.sh in every scratch repository.
printf '#!/bin/sh
exit 0
' >"$W/lint/shellcheck"
printf '#!/bin/sh
exit 0
' >"$W/lint/shfmt"
chmod +x "$W/lint/shellcheck" "$W/lint/shfmt"
printf '#!/bin/sh\necho "ran $*" >> "%s/log"\nexit 0\n' "$W" >"$W/bin/okcmd"
chmod +x "$W/bin/okcmd"
printf '#!/bin/sh\necho "ran $*" >> "%s/log"\nexit 3\n' "$W" >"$W/bin/badcmd"
chmod +x "$W/bin/badcmd"

# Steps run in order: format, lint, types; tests only with --tests.
repo "format: okcmd fmt
lint: okcmd lint
types: okcmd types
tests: okcmd tests"
: >"$W/log"
run
[ "$RC" -eq 0 ] && pass "all ok: exit 0" || fail "all ok: exit 0 (rc=$RC out=$OUT)"
[ "$(tr '\n' ' ' <"$W/log")" = "ran fmt ran lint ran types " ] && pass "order: format, lint, types; no tests by default" \
  || fail "order: format, lint, types; no tests by default ($(tr '\n' ' ' <"$W/log"))"
contains "$OUT" "VERDICT: verified" && pass "verdict printed" || fail "verdict printed"
: >"$W/log"
run --tests
grep -q 'ran tests' "$W/log" && pass "--tests runs the tests step" || fail "--tests runs the tests step"

# A failing step fails the gate and is named; later steps still run and report.
repo "format: okcmd fmt
lint: badcmd lint
types: okcmd types"
: >"$W/log"
run
[ "$RC" -eq 1 ] && pass "failing step: exit 1" || fail "failing step: exit 1 (rc=$RC)"
contains "$OUT" "FAIL lint" && pass "failing step: named" || fail "failing step: named ($OUT)"
grep -q 'ran types' "$W/log" && pass "failing step: later steps still run" || fail "failing step: later steps still run"

# A step whose command is not installed is skipped and reported, never passed: the gate is
# incomplete, exit 3, so a runner with no toolchain cannot read as green.
repo "format: no-such-tool-xyz --check
lint: okcmd lint"
run
[ "$RC" -eq 3 ] && pass "missing toolchain: incomplete, exit 3" || fail "missing toolchain: incomplete, exit 3 (rc=$RC)"
contains "$OUT" "VERDICT: incomplete" && pass "missing toolchain: verdict incomplete" \
  || fail "missing toolchain: verdict incomplete ($OUT)"
contains "$OUT" "SKIPPED format (no-such-tool-xyz not installed)" && pass "missing toolchain: reported" || fail "missing toolchain: reported ($OUT)"
contains "$OUT" "SKIPPED types (not configured)" && pass "unconfigured step: reported" || fail "unconfigured step: reported"

# A command may start with its own settings, as a run in another time zone does: the tool looked for is
# the first word that is not one, and the command runs with them.
repo "lint: ZONE=there okcmd lint
types: ZONE=there no-such-tool-xyz"
: >"$W/log"
run
{ [ "$RC" -eq 3 ] && contains "$OUT" "ok lint" && [ "$(cat "$W/log")" = "ran lint" ]; } \
  && pass "a step that starts with VAR=value runs" || fail "a step that starts with VAR=value runs (rc=$RC out=$OUT)"
contains "$OUT" "SKIPPED types (no-such-tool-xyz not installed)" && pass "and names its command, not the setting" \
  || fail "and names its command, not the setting ($OUT)"

# A setting may be quoted and hold spaces.
repo "lint: OPTS='-x -y' ZONE=\"a b\" okcmd lint
types: OPTS='-x -y' no-such-tool-xyz"
: >"$W/log"
run
{ [ "$RC" -eq 3 ] && contains "$OUT" "ok lint" && [ "$(cat "$W/log")" = "ran lint" ] \
  && contains "$OUT" "SKIPPED types (no-such-tool-xyz not installed)"; } \
  && pass "a quoted setting with spaces is read as one" || fail "a quoted setting with spaces is read as one (rc=$RC out=$OUT)"

# However sh lets it be written: a tab, a value quoted in part, an escape, a substitution, a group.
for line in $'okcmd\tlint' $'ZONE=a\tokcmd lint' 'A="x y"z okcmd lint' "A=x'y z' okcmd lint" 'A="say \"hi\" now" okcmd lint' \
  'A=a\ b okcmd lint' 'A=$(printf "%s" "a b") okcmd lint' '(okcmd lint)' '{ okcmd lint; }'; do
  repo "lint: $line"
  : >"$W/log"
  run
  { [ "$RC" -eq 0 ] && contains "$OUT" "ok lint" && [ "$(cat "$W/log")" = "ran lint" ]; } \
    && pass "a step written as: $line" || fail "a step written as: $line (rc=$RC out=$OUT)"
done
# A comment, or a setting with no command, is a step nobody configured: sh would run nothing and say 0.
repo "format: # none yet
lint: # TODO: okcmd lint
types: ZONE=there"
run
{ [ "$RC" -eq 0 ] && contains "$OUT" "SKIPPED format (not configured)" && contains "$OUT" "SKIPPED lint (not configured)" \
  && contains "$OUT" "SKIPPED types (not configured)"; } && pass "a step that is only a comment or a setting is not configured" \
  || fail "a step that is only a comment or a setting is not configured (rc=$RC out=$OUT)"
repo "lint: (no-such-tool-xyz lint)"
run
{ [ "$RC" -eq 3 ] && contains "$OUT" "SKIPPED lint ("; } && pass "a missing tool in a group is still a missing tool" \
  || fail "a missing tool in a group is still a missing tool (rc=$RC out=$OUT)"

# A step that is not configured is a reported skip, not a missing tool: the gate can still pass.
repo "lint: okcmd lint"
run
[ "$RC" -eq 0 ] && contains "$OUT" "VERDICT: verified" && pass "unconfigured steps only: verified, exit 0" \
  || fail "unconfigured steps only: verified, exit 0 (rc=$RC out=$OUT)"

# The multiarch step (rule 26) runs after types, before the tests; unconfigured, it is reported.
repo "format: okcmd fmt
lint: okcmd lint
types: okcmd types
multiarch: okcmd multiarch
tests: okcmd tests"
: >"$W/log"
run --tests
[ "$(tr '\n' ' ' <"$W/log")" = "ran fmt ran lint ran types ran multiarch ran tests " ] \
  && pass "multiarch step: runs after types, before tests" \
  || fail "multiarch step: runs after types, before tests ($(tr '\n' ' ' <"$W/log"))"
repo "multiarch: badcmd multiarch"
run
[ "$RC" -eq 1 ] && contains "$OUT" "FAIL multiarch" && pass "multiarch step: a failure is named" \
  || fail "multiarch step: a failure is named (rc=$RC out=$OUT)"
repo "lint: okcmd lint"
run
contains "$OUT" "SKIPPED multiarch (not configured)" && pass "multiarch step: unconfigured, reported" \
  || fail "multiarch step: unconfigured, reported ($OUT)"

# A finding outranks an incomplete run.
repo "format: no-such-tool-xyz --check
lint: badcmd lint"
run
[ "$RC" -eq 1 ] && contains "$OUT" "VERDICT: finding" && pass "finding and a skip: exit 1" \
  || fail "finding and a skip: exit 1 (rc=$RC out=$OUT)"

# The shell step's own linters count too: tracked scripts, shellcheck and shfmt absent -> exit 3.
mkdir -p "$W/min"
for t in git bash sh sed grep head cat tr dirname; do
  p="$(command -v "$t" 2>/dev/null)" && ln -sf "$p" "$W/min/$t"
done
repo "lint: okcmd lint"
printf '#!/usr/bin/env bash\necho ok\n' >"$W/r/tools/fine.sh"
git -C "$W/r" add tools/fine.sh
OUT="$(cd "$W/r" && PATH="$W/bin:$W/min" bash tools/gate.sh 2>&1)"
RC=$?
[ "$RC" -eq 3 ] && contains "$OUT" "SKIPPED shell: shellcheck (not installed)" \
  && pass "shell linters absent: incomplete, exit 3" || fail "shell linters absent: incomplete, exit 3 (rc=$RC out=$OUT)"

# The repository's own shell scripts are syntax-checked.
repo "lint: okcmd lint"
printf '#!/usr/bin/env bash\nif then\n' >"$W/r/tools/broken.sh"
git -C "$W/r" add tools/broken.sh
run
[ "$RC" -eq 1 ] && pass "shell syntax error: exit 1" || fail "shell syntax error: exit 1 (rc=$RC)"
contains "$OUT" "tools/broken.sh" && pass "shell syntax error: names the file" || fail "shell syntax error: names the file"

# The shell step also reads files git has not been told about yet but does not ignore: a new
# script is untracked until it is staged, and that is when its author runs the gate.
repo "lint: okcmd lint"
printf '#!/usr/bin/env bash\nif then\n' >"$W/r/tools/new.sh"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "tools/new.sh"; } && pass "untracked script: read, exit 1" \
  || fail "untracked script: read, exit 1 (rc=$RC out=$OUT)"
printf 'tools/new.sh\n' >"$W/r/.gitignore"
run
{ [ "$RC" -eq 0 ] && ! contains "$OUT" "tools/new.sh"; } && pass "ignored script: not read" \
  || fail "ignored script: not read (rc=$RC out=$OUT)"

# The shell step says how many files it read, so a run that read nothing cannot pass for clean.
repo "lint: okcmd lint"
printf '#!/usr/bin/env bash\necho a\n' >"$W/r/tools/a.sh"
printf '#!/usr/bin/env bash\necho b\n' >"$W/r/tools/b.sh"
git -C "$W/r" add tools/a.sh
run
contains "$OUT" "ok shell (3 files)" && pass "shell step: counts tracked and untracked files" \
  || fail "shell step: counts tracked and untracked files ($OUT)"
printf '#!/usr/bin/env bash\nif then\n' >"$W/r/tools/c.sh"
run --staged
{ [ "$RC" -eq 0 ] && contains "$OUT" "ok shell (1 file)"; } \
  && pass "--staged: staged files only, counted" \
  || fail "--staged: staged files only (rc=$RC out=$OUT)"
git -C "$W/r" rm -q --cached tools/a.sh
run --staged
contains "$OUT" "ok shell (0 files)" && pass "--staged, nothing staged: 0 files read" \
  || fail "--staged, nothing staged: 0 files read ($OUT)"

# A tracked link replaced by a file is new content, like any other staged change.
repo "lint: okcmd lint"
printf 'x\n' >"$W/r/target"
ln -s ../target "$W/r/tools/a.sh"
git -C "$W/r" add target tools/a.sh
git -C "$W/r" -c core.hooksPath=/dev/null commit -q -m "chore: a link"
rm "$W/r/tools/a.sh"
printf '#!/usr/bin/env bash\nif then\n' >"$W/r/tools/a.sh"
git -C "$W/r" add tools/a.sh
run --staged
{ [ "$RC" -eq 1 ] && contains "$OUT" "tools/a.sh"; } && pass "--staged: a link replaced by a script is read" \
  || fail "--staged: a link replaced by a script is read (rc=$RC out=$OUT)"

# --tests also runs the agent guards' own tests: a guard nobody tests can stop guarding unseen.
repo "lint: okcmd lint"
mkdir -p "$W/r/.claude/hooks"
printf '#!/usr/bin/env bash\nexit 1\n' >"$W/r/.claude/hooks/y.test.sh"
git -C "$W/r" add .claude/hooks/y.test.sh
run --tests
{ [ "$RC" -eq 1 ] && contains "$OUT" "self-test failed: .claude/hooks/y.test.sh"; } \
  && pass "--tests: runs the agent guards' tests" || fail "--tests: runs the agent guards' tests (rc=$RC out=$OUT)"
rm -r "$W/r/.claude"

# --tests also runs the repository's own *.test.sh self-tests.
repo "lint: okcmd lint"
printf '#!/usr/bin/env bash\nexit 1\n' >"$W/r/tools/x.test.sh"
git -C "$W/r" add tools/x.test.sh
run --tests
[ "$RC" -eq 1 ] && pass "--tests: failing self-test fails the gate" || fail "--tests: failing self-test fails the gate (rc=$RC)"
contains "$OUT" "x.test.sh" && pass "--tests: names the self-test" || fail "--tests: names the self-test"

# --full runs the guard pack and the full suite.
repo "guard-pack: okcmd guards
full-suite: okcmd full"
: >"$W/log"
run --full
grep -q 'ran guards' "$W/log" && grep -q 'ran full' "$W/log" && pass "--full: guard pack and full suite ran" || fail "--full: guard pack and full suite ran"

run --bogus
[ "$RC" -eq 2 ] && pass "unknown option: exit 2" || fail "unknown option: exit 2 (rc=$RC)"

# The gate gates the repository that holds it, whatever the working directory: the root hook, a
# product contract check and a person all call it by path from elsewhere.
repo "lint: okcmd lint"
rm -rf "$W/plain" "$W/o"
mkdir -p "$W/plain/tools"
OUT="$(cd "$W/plain" && PATH="$W/bin:$W/lint:$PATH" bash "$W/r/tools/gate.sh" 2>&1)"
RC=$?
{ [ "$RC" -eq 0 ] && contains "$OUT" "VERDICT: verified"; } \
  && pass "called by path from outside any repository: gates its own" \
  || fail "called by path from outside any repository (rc=$RC out=$OUT)"
git -c core.hooksPath=/dev/null init -q "$W/o"
printf '#!/usr/bin/env bash\nif then\n' >"$W/o/broken.sh"
git -C "$W/o" add broken.sh
OUT="$(cd "$W/o" && PATH="$W/bin:$W/lint:$PATH" bash "$W/r/tools/gate.sh" 2>&1)"
RC=$?
{ [ "$RC" -eq 0 ] && ! contains "$OUT" "broken.sh"; } \
  && pass "called from inside another repository: gates its own, not the other" \
  || fail "called from inside another repository (rc=$RC out=$OUT)"

# A gate in a folder of a larger repository (a product not yet split out) gates that folder.
rm -rf "$W/s"
mkdir -p "$W/s/p/tools"
git -c core.hooksPath=/dev/null init -q "$W/s"
cp "$TOOL" "$W/s/p/tools/gate.sh"
printf 'lint: okcmd lint\n' >"$W/s/p/tools/gate.conf"
printf '#!/usr/bin/env bash\nif then\n' >"$W/s/top.sh"
git -C "$W/s" add top.sh
OUT="$(cd "$W/s" && PATH="$W/bin:$W/lint:$PATH" bash p/tools/gate.sh 2>&1)"
RC=$?
{ [ "$RC" -eq 0 ] && ! contains "$OUT" "top.sh"; } \
  && pass "gate in a folder: reads that folder only" \
  || fail "gate in a folder: reads that folder only (rc=$RC out=$OUT)"
printf '#!/usr/bin/env bash\nif then\n' >"$W/s/p/tools/bad.sh"
git -C "$W/s" add p/tools/bad.sh
OUT="$(cd "$W/s" && PATH="$W/bin:$W/lint:$PATH" bash p/tools/gate.sh --staged 2>&1)"
RC=$?
{ [ "$RC" -eq 1 ] && contains "$OUT" "bash -n: tools/bad.sh"; } \
  && pass "gate in a folder, --staged: staged paths relative to the folder" \
  || fail "gate in a folder, --staged (rc=$RC out=$OUT)"

# With only bash and git on PATH, a configured step whose tool is missing is still found and
# reported, and the run is incomplete (exit 3), never a pass that read nothing.
mkdir -p "$W/bg"
for t in bash git; do
  p="$(command -v "$t" 2>/dev/null)" && ln -sf "$p" "$W/bg/$t"
done
BASH_BIN="$(command -v bash)"
repo "format: okcmd fmt"
OUT="$(cd "$W/r" && PATH="$W/bg" "$BASH_BIN" tools/gate.sh 2>&1)"
RC=$?
{ [ "$RC" -eq 3 ] && contains "$OUT" "SKIPPED format (okcmd not installed)" \
  && contains "$OUT" "SKIPPED shell: shellcheck (not installed)" \
  && contains "$OUT" "ok shell (1 file)" \
  && [ "$(printf '%s\n' "$OUT" | tail -1)" = "VERDICT: incomplete" ]; } \
  && pass "only bash and git on PATH: incomplete, exit 3" \
  || fail "only bash and git on PATH: incomplete, exit 3 (rc=$RC out=$OUT)"

cp "$TOOL" "$W/plain/tools/gate.sh"
OUT="$(cd "$W/plain" && GIT_CEILING_DIRECTORIES="$W" bash tools/gate.sh 2>&1)"
RC=$?
{ [ "$RC" -eq 2 ] && contains "$OUT" "VERDICT: could not check"; } && pass "not a repo: exit 2" \
  || fail "not a repo: exit 2 (rc=$RC out=$OUT)"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (gate.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (gate.test.sh)"
  exit 1
fi
