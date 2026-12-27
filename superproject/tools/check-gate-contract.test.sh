#!/usr/bin/env bash
#
# check-gate-contract.test.sh - behavioural tests for tools/check-gate-contract.sh.
#
# Each case builds a scratch superproject whose products carry either a copy of the shipped gate
# or a small stand-in gate that breaks one clause of the contract, so every finding the checker can
# report is seen once. Stand-in gates use shell builtins only: the checker runs them with only bash
# and git on PATH.
#
# Run:  bash tools/check-gate-contract.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/check-gate-contract.sh"
GATE="$HERE/gate.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/check-gate-contract-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test

echo "check-gate-contract.test.sh"
[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

SP="$W/sp"
fresh() { # an empty scratch superproject at $SP
  rm -rf "$SP"
  mkdir -p "$SP"
  git -c core.hooksPath=/dev/null init -q "$SP"
}
real_product() { # real_product <name>: a product repository with the shipped gate
  mkdir -p "$SP/$1/tools"
  git -c core.hooksPath=/dev/null init -q "$SP/$1"
  cp "$GATE" "$SP/$1/tools/gate.sh"
  printf 'format: no-such-tool-xyz --check\n' >"$SP/$1/tools/gate.conf"
}
stub_product() { # stub_product <name> <gate body>: a product whose gate is a stand-in
  mkdir -p "$SP/$1/tools"
  printf '#!/usr/bin/env bash\n%s\n' "$2" >"$SP/$1/tools/gate.sh"
}
run() {
  OUT="$(cd "$W" && bash "$TOOL" --root "$SP" "$@" 2>&1)"
  RC=$?
}
last() { printf '%s\n' "$OUT" | tail -1; }

# Rejects an unknown option the way the contract asks; used by the stand-ins that break another
# clause, so each case fails for one reason only.
OPT='case "${1:-}" in "") ;; *) echo "VERDICT: could not check"; exit 2 ;; esac'

# The shipped gate honours the contract, product-template included; a gate deeper than depth 1
# is not a product gate and is not run.
fresh
real_product app
real_product product-template
stub_product deep/inner 'exit 1'
run
{ [ "$RC" -eq 0 ] && [ "$(last)" = "VERDICT: verified" ]; } \
  && pass "shipped gate: verified, exit 0" \
  || fail "shipped gate: verified, exit 0 (rc=$RC out=$OUT)"
{ contains "$OUT" "ok app" && contains "$OUT" "ok product-template"; } \
  && pass "every product at depth 1 is checked, product-template included" \
  || fail "every product at depth 1 is checked ($OUT)"
! contains "$OUT" "inner" && pass "a gate below depth 1 is not run" || fail "below depth 1 ($OUT)"
contains "$OUT" "exit 3, VERDICT: incomplete" && pass "names what the gate answered" \
  || fail "names what the gate answered ($OUT)"

# A gate that checks only what bash and git can check may pass honestly.
fresh
stub_product honest "$OPT
echo \"VERDICT: verified\"; exit 0"
run
[ "$RC" -eq 0 ] && pass "exit 0 with VERDICT: verified: honours the contract" \
  || fail "exit 0 with VERDICT: verified (rc=$RC out=$OUT)"

# A gate that FAILS when its tools are missing breaks the contract.
fresh
real_product app
stub_product fails "$OPT
echo \"FAIL lint (eslint not found)\"; echo \"VERDICT: finding\"; exit 1"
run
{ [ "$RC" -eq 1 ] && [ "$(last)" = "VERDICT: finding" ]; } \
  && pass "missing tools fail the gate: exit 1" \
  || fail "missing tools fail the gate: exit 1 (rc=$RC out=$OUT)"
contains "$OUT" "FINDING fails" && pass "the finding names the product" \
  || fail "names the product ($OUT)"
contains "$OUT" "ok app" && pass "the other products are still checked" \
  || fail "others checked ($OUT)"

# An exit code and a verdict line that disagree break the contract.
fresh
stub_product liar "$OPT
echo \"VERDICT: verified\"; exit 3"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "FINDING liar"; } \
  && pass "exit 3 with VERDICT: verified: finding" \
  || fail "exit 3 with VERDICT: verified (rc=$RC out=$OUT)"
fresh
stub_product noverdict "$OPT
echo \"SKIPPED lint\"; exit 3"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "FINDING noverdict"; } \
  && pass "exit 3 without a verdict line: finding" \
  || fail "exit 3 without a verdict line (rc=$RC out=$OUT)"

# A gate that only works from its own directory breaks the contract.
fresh
stub_product cwd "$OPT
[ -f tools/gate.sh ] || { echo \"VERDICT: could not check\"; exit 2; }
echo \"VERDICT: incomplete\"; exit 3"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "FINDING cwd" && contains "$OUT" "another directory"; } \
  && pass "a gate tied to its working directory: finding" \
  || fail "a gate tied to its working directory (rc=$RC out=$OUT)"

# A gate that runs on an unknown option instead of refusing it breaks the contract.
fresh
stub_product lax 'echo "VERDICT: incomplete"; exit 3'
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "FINDING lax" && contains "$OUT" "unknown option"; } \
  && pass "an unknown option not refused with exit 2: finding" \
  || fail "an unknown option not refused (rc=$RC out=$OUT)"

# Nothing to check, and usage errors.
fresh
mkdir -p "$SP/nogate/tools"
run
{ [ "$RC" -eq 2 ] && [ "$(last)" = "VERDICT: could not check" ]; } \
  && pass "no product gate: exit 2" \
  || fail "no product gate: exit 2 (rc=$RC out=$OUT)"
run --bogus
[ "$RC" -eq 2 ] && pass "unknown option: exit 2" || fail "unknown option: exit 2 (rc=$RC)"
OUT="$(bash "$TOOL" --root 2>&1)"
RC=$?
[ "$RC" -eq 2 ] && pass "--root without a folder: exit 2" || fail "--root without a folder (rc=$RC)"
OUT="$(bash "$TOOL" --root "$W/missing" 2>&1)"
RC=$?
[ "$RC" -eq 2 ] && pass "--root that does not exist: exit 2" || fail "--root missing (rc=$RC)"
# A session's own worktree of a product, beside it at the top level, is not another product.
fresh
stub_product app "$OPT; echo 'VERDICT: verified'"
stub_product app-feature 'exit 1'
printf 'gitdir: %s/.git/modules/app/worktrees/app-feature\n' "$SP" >"$SP/app-feature/.git"
run
{ [ "$RC" -eq 0 ] && ! contains "$OUT" "app-feature"; } && pass "a linked worktree of a product is not a product" \
  || fail "a linked worktree of a product is not a product (rc=$RC out=$OUT)"

OUT="$(bash "$TOOL" --help 2>&1)"
RC=$?
{ [ "$RC" -eq 0 ] && contains "$OUT" "Usage"; } && pass "--help: exit 0" || fail "--help (rc=$RC)"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (check-gate-contract.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (check-gate-contract.test.sh)"
  exit 1
fi
