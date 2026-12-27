#!/usr/bin/env bash
#
# check-gate.test.sh - behavioural tests for tools/check-gate.sh.
#
# A scratch superproject with one product submodule: when the root stages a bump of the product's
# gitlink, the checker runs that product's own tools/gate.sh and reports its verdict.
#
# Run:  bash tools/check-gate.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/check-gate.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/check-gate-test.XXXXXX")"
trap '[ -n "${KEEP:-}" ] || rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test
g() { git -c core.hooksPath=/dev/null -c protocol.file.allow=always "$@"; }
run() {
  OUT="$(cd "$W/root" && bash "$TOOL" "$@" 2>&1)"
  RC=$?
}

echo "check-gate.test.sh"
[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

g init -q -b main "$W/src"
mkdir -p "$W/src/tools"
printf '#!/usr/bin/env bash\necho "gate ran in $(pwd)"; exit "${GATE_RC:-0}"\n' >"$W/src/tools/gate.sh"
g -C "$W/src" add tools/gate.sh
g -C "$W/src" commit -q -m "feat: gate"
g clone -q --bare "$W/src" "$W/prod.git"
g init -q -b main "$W/root"
printf 'r\n' >"$W/root/README.md"
g -C "$W/root" add README.md
g -C "$W/root" commit -q -m "chore: r"
g -C "$W/root" submodule -q add "$W/prod.git" prod >/dev/null 2>&1
g -C "$W/root" commit -q -m "chore: add prod"

run
[ "$RC" -eq 0 ] && pass "no gitlink staged: exit 0" || fail "no gitlink staged: exit 0 (rc=$RC $OUT)"
contains "$OUT" "no product gitlink staged" && pass "no gitlink staged: says so" || fail "no gitlink staged: says so ($OUT)"
# Nothing in scope is normal on most root commits: exit 0, but an explicit verdict that is never
# "verified", so an empty run cannot read as a pass.
[ "$(tail -n 1 <<<"$OUT")" = "VERDICT: nothing to check" ] && pass "no gitlink staged: nothing to check" \
  || fail "no gitlink staged: VERDICT: nothing to check ($OUT)"

printf 'b\n' >"$W/root/prod/b.txt"
g -C "$W/root/prod" add b.txt
g -C "$W/root/prod" commit -q -m "feat: b"
g -C "$W/root" add prod
run
[ "$RC" -eq 0 ] && pass "bumped product, gate green: exit 0" || fail "bumped product, gate green: exit 0 (rc=$RC $OUT)"
contains "$OUT" "gate ran in" && pass "bumped product: its gate ran" || fail "bumped product: its gate ran ($OUT)"

# git exports its own variables to the hook that runs this; the product's gate must see none of them,
# or it lists the root's files instead of its own.
printf '#!/usr/bin/env bash\necho "git env: [${GIT_DIR-}${GIT_INDEX_FILE-}${GIT_WORK_TREE-}${GIT_PREFIX-}]"\n' \
  >"$W/root/prod/tools/gate.sh"
OUT="$(cd "$W/root" && GIT_DIR=.git GIT_INDEX_FILE=.git/index GIT_PREFIX=x bash "$TOOL" 2>&1)"
contains "$OUT" "git env: []" && pass "the product's gate runs without git's hook environment" \
  || fail "the product's gate runs without git's hook environment ($OUT)"
g -C "$W/root/prod" checkout -q -- tools/gate.sh

# A product's path may hold a space, and its own gate is the one that runs.
g init -q -b main "$W/root/my api"
mkdir -p "$W/root/my api/tools"
printf '#!/usr/bin/env bash\necho "spaced gate"\nexit 1\n' >"$W/root/my api/tools/gate.sh"
g -C "$W/root/my api" add -A
g -C "$W/root/my api" commit -q -m "feat: a"
g -C "$W/root" add "my api" 2>/dev/null
run
[ "$RC" -eq 1 ] && contains "$OUT" "my api " && contains "$OUT" "spaced gate" && pass "a product path with a space: its own gate runs" \
  || fail "a product path with a space: its own gate runs (rc=$RC $OUT)"
g -C "$W/root" rm -q --cached "my api"
rm -rf "$W/root/my api"

OUT="$(cd "$W/root" && GATE_RC=1 bash "$TOOL" 2>&1)"
RC=$?
[ "$RC" -eq 1 ] && pass "bumped product, gate red: exit 1" || fail "bumped product, gate red: exit 1 (rc=$RC)"
contains "$OUT" "prod" && pass "bumped product, gate red: names the product" || fail "bumped product, gate red: names the product"

# A product gate that skipped a step for a missing tool is incomplete, not green and not red.
OUT="$(cd "$W/root" && GATE_RC=3 bash "$TOOL" 2>&1)"
RC=$?
[ "$RC" -eq 3 ] && contains "$OUT" "VERDICT: incomplete" && contains "$OUT" "gate INCOMPLETE" \
  && pass "bumped product, gate incomplete: exit 3, named" \
  || fail "bumped product, gate incomplete: exit 3, named (rc=$RC out=$OUT)"

rm -f "$W/root/prod/tools/gate.sh"
run
[ "$RC" -eq 0 ] && pass "product without a gate: not a failure" || fail "product without a gate: not a failure (rc=$RC)"
contains "$OUT" "no tools/gate.sh" && pass "product without a gate: reported" || fail "product without a gate: reported ($OUT)"

run --bogus
[ "$RC" -eq 2 ] && pass "unknown option: exit 2" || fail "unknown option: exit 2"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (check-gate.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (check-gate.test.sh)"
  exit 1
fi
