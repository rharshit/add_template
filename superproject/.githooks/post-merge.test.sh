#!/usr/bin/env bash
#
# post-merge.test.sh - behavioural tests for the post-merge hook beside it, in a scratch repository.
# Shipped with the hook so a project keeps them; tools/gate.sh --tests runs every *.test.sh here.
#
# Run:  bash .githooks/post-merge.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }
W="$(mktemp -d "${TMPDIR:-/tmp}/post-merge-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test

echo "post-merge.test.sh"
[ -f "$HERE/post-merge" ] && pass "hook exists" || {
  fail "hook exists"
  echo "FAIL: 1"
  exit 1
}

# A repository whose checkers are stand-ins: the register checker reports a finding, the agent
# generator is verified. Each logs that it ran.
R="$W/r"
git init -q -b main "$R"
mkdir -p "$R/.githooks" "$R/tools" "$R/.cursor/rules" "$R/docs/agents"
cp "$HERE/post-merge" "$R/.githooks/"
cat >"$R/tools/issue-register.sh" <<'STUB'
#!/usr/bin/env bash
echo "issue-register ran $*" >>"$(dirname "$0")/../ran.log"
echo "duplicate id X-1"
echo "VERDICT: finding"
exit 1
STUB
cat >"$R/tools/gen-agents.sh" <<'STUB'
#!/usr/bin/env bash
echo "gen-agents ran $*" >>"$(dirname "$0")/../ran.log"
echo "VERDICT: verified"
exit 0
STUB
chmod +x "$R/tools/"*.sh "$R/.githooks/post-merge"
printf 'ran.log\n' >"$R/.gitignore"
printf '# Issues\n' >"$R/issues.md"
printf 'rule\n' >"$R/.cursor/rules/04-tdd.mdc"
printf 'brief\n' >"$R/docs/agents/planner.md"
printf 'seed\n' >"$R/seed.txt"
git -C "$R" add -A && git -C "$R" commit -q -m "chore: seed"
git -C "$R" config core.hooksPath .githooks

# merge_branch <name> <file> <text>: commit <text> to <file> on a branch, then merge it into main.
merge_branch() {
  git -C "$R" checkout -q -b "$1" main
  printf '%s\n' "$3" >>"$R/$2"
  git -C "$R" commit -q -am "docs: change $2"
  git -C "$R" checkout -q main
  : >"$R/ran.log"
  OUT="$(git -C "$R" merge -q --no-ff --no-edit "$1" 2>&1)"
  RC=$?
}

# 1. A merge that changes the register runs its checker and warns with the finding; it never fails.
merge_branch b1 issues.md "## X-1"
[ "$RC" -eq 0 ] && pass "register: merge exit 0" || fail "register: merge exit 0 ($OUT)"
grep -q 'issue-register ran --check' "$R/ran.log" && pass "register: checker ran" || fail "register: checker ran"
contains "$OUT" "duplicate id X-1" && pass "register: finding shown" || fail "register: finding shown ($OUT)"
contains "$OUT" "warning" && pass "register: reported as a warning" || fail "register: reported as a warning ($OUT)"

# 2. A merge that changes an agent brief runs the generator's drift check, which passes quietly.
merge_branch b2 docs/agents/planner.md "more"
grep -q 'gen-agents ran --check' "$R/ran.log" && pass "agents: drift check ran" || fail "agents: drift check ran"
if contains "$OUT" "gen-agents"; then fail "agents: a verified check is silent ($OUT)"; else pass "agents: a verified check is silent"; fi

# 3. A merge that changes a rule names the rule to re-read.
merge_branch b3 .cursor/rules/04-tdd.mdc "new clause"
contains "$OUT" "04-tdd.mdc" && pass "rules: names the changed rule" || fail "rules: names the changed rule ($OUT)"

# 4. A merge that touches none of these runs nothing and prints nothing.
merge_branch b4 seed.txt "more"
[ ! -s "$R/ran.log" ] && pass "unrelated: no checker ran" || fail "unrelated: no checker ran"
[ -z "$OUT" ] && pass "unrelated: silent" || fail "unrelated: silent ($OUT)"

# 5. A checker the project does not ship is skipped, and the merge still succeeds.
rm "$R/tools/issue-register.sh"
merge_branch b5 issues.md "## X-2"
[ "$RC" -eq 0 ] && pass "missing tool: merge exit 0" || fail "missing tool: merge exit 0 ($OUT)"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (post-merge.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (post-merge.test.sh)"
  exit 1
fi
