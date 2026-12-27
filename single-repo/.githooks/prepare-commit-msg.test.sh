#!/usr/bin/env bash
#
# prepare-commit-msg.test.sh - behavioural tests for the prepare-commit-msg hook beside it. Shipped
# with the hook so a project keeps them; tools/gate.sh --tests runs every *.test.sh here.
#
# What: each way git makes a commit without running pre-commit - a merge, a revert, a cherry-pick, a
# rebase - is stopped while nobody is recorded or somebody else would be the committer, and goes
# through for the recorded person with nothing printed and the message untouched.
#
# Run:  bash .githooks/prepare-commit-msg.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

# Run from inside a git hook, git exports these; they would point every git command below at the
# outer repository, or give its author to the scratch commits.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_PREFIX GIT_OBJECT_DIRECTORY
unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
W="$(mktemp -d "${TMPDIR:-/tmp}/prepare-commit-msg-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export HOME="$W/home" GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"

echo "prepare-commit-msg.test.sh"
R="$W/r"
git init -q -b main "$R"
git -C "$R" config user.name Else
git -C "$R" config user.email else@t.test
bare() { git -C "$R" -c core.hooksPath=/dev/null "$@"; }
file() { # file <name>: one commit that adds it, no hook run
  printf 'x\n' >"$R/$1"
  bare add "$1"
  bare commit -q -m "chore: $1"
}
file base
bare branch side
file one
bare checkout -q side
file two
bare checkout -q main
mkdir "$R/.githooks"
cp "$HERE/prepare-commit-msg" "$R/.githooks/"
chmod +x "$R/.githooks/prepare-commit-msg"
git -C "$R" config core.hooksPath .githooks

# try <git args>: run one operation from the same starting point; sets OUT, RC and WHO, HEAD's
# committer.
START="$(git -C "$R" rev-parse main)"
try() {
  local state
  for state in merge revert cherry-pick rebase; do git -C "$R" "$state" --abort >/dev/null 2>&1; done
  bare checkout -q -f -B work "$START"
  OUT="$(GIT_EDITOR=true git -C "$R" "$@" 2>&1 </dev/null)"
  RC=$?
  WHO="$(git -C "$R" log -1 --format='%cn')"
}
each() { # each <refused|made> <label>: the four operations
  local op
  for op in "merge --no-ff -m Merge side" "revert --no-edit HEAD" "cherry-pick side" "rebase --force-rebase HEAD~1"; do
    # shellcheck disable=SC2086 # the operation is a word list by design
    try $op
    case "$1:$RC:$WHO" in
      refused:0:*) fail "$2: ${op%% *} is refused ($OUT)" ;;
      refused:* | made:0:t) pass "$2: ${op%% *} is $1" ;;
      *) fail "$2: ${op%% *} is $1 (rc=$RC by $WHO, $OUT)" ;;
    esac
    [ "$1" = refused ] || case "$OUT" in *git-identity*) fail "$2: ${op%% *} says nothing ($OUT)" ;; esac
  done
}

try cherry-pick side
[ "$RC" -eq 0 ] && pass "a project without the identity tool commits" \
  || fail "a project without the identity tool commits (rc=$RC $OUT)"

if [ -f "$HERE/../tools/git-identity.sh" ]; then
  mkdir -p "$R/tools"
  cp "$HERE/../tools/git-identity.sh" "$HERE/../tools/workspace-root.sh" "$R/tools/"
  each refused "nobody recorded"
  (cd "$R" && bash tools/git-identity.sh --set --name t --email t@t.test --github-user t-gh \
    --ssh-key none) >/dev/null 2>&1
  each made "the recorded person"
  # Every refusal corrects the setting, so it is made wrong again before each operation.
  for op in "merge --no-ff -m Merge side" "revert --no-edit HEAD" "cherry-pick side" "rebase --force-rebase HEAD~1"; do
    git -C "$R" config user.email else@t.test
    # shellcheck disable=SC2086
    try $op
    l="somebody else: ${op%% *} is refused"
    [ "$RC" -ne 0 ] && pass "$l" || fail "$l ($OUT)"
    # Then finished the way the refusal says: git commit, and for a rebase its --continue.
    GIT_EDITOR=true git -C "$R" commit --no-edit >/dev/null 2>&1 </dev/null
    [ "${op%% *}" != rebase ] || GIT_EDITOR=true git -C "$R" rebase --continue >/dev/null 2>&1 </dev/null
    l="somebody else: ${op%% *} is then finished by the recorded person"
    if [ "$(git -C "$R" log -1 --format='%cn')" = t ] && [ -z "$(git -C "$R" status --porcelain -uno)" ] \
      && [ ! -d "$R/.git/rebase-merge" ] && [ "$(git -C "$R" rev-parse HEAD)" != "$START" ]; then
      pass "$l"
    else
      fail "$l ($(git -C "$R" log -1 --format='%cn %s') $(git -C "$R" status --short -uno))"
    fi
  done
  l="the message is left alone"
  printf 'fix: x\n\nbody\n' >"$W/msg"
  cp "$W/msg" "$W/msg.before"
  (cd "$R" && bash .githooks/prepare-commit-msg "$W/msg" message) >/dev/null 2>&1
  cmp -s "$W/msg" "$W/msg.before" && pass "$l" || fail "$l"
fi

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (prepare-commit-msg.test.sh)"
  exit 0
fi
echo "FAIL: $FAILS check(s) (prepare-commit-msg.test.sh)"
exit 1
