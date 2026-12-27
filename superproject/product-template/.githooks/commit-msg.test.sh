#!/usr/bin/env bash
#
# commit-msg.test.sh - behavioural tests for the commit-msg hook beside it. Shipped with the hook
# so a project keeps them; tools/gate.sh --tests runs every *.test.sh here.
#
# Run:  bash .githooks/commit-msg.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

# Run from inside a git hook, git exports GIT_DIR and GIT_INDEX_FILE; they would point every git
# command below at the outer repository instead of the scratch one.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_PREFIX GIT_OBJECT_DIRECTORY

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$HERE/commit-msg"
FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
W="$(mktemp -d "${TMPDIR:-/tmp}/commit-msg-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT

# expect <rc-kind: ok|refused> <label> <message>
expect() {
  printf '%s\n' "$3" >"$W/msg"
  (cd "${CWD:-$W}" && bash "$HOOK" "$W/msg") >/dev/null 2>&1
  rc=$?
  if { [ "$1" = ok ] && [ "$rc" -eq 0 ]; } || { [ "$1" = refused ] && [ "$rc" -ne 0 ]; }; then pass "$2"; else fail "$2 (rc=$rc)"; fi
}

echo "commit-msg.test.sh"
expect ok "conventional subject accepted" "feat(auth): add token rotation"
expect refused "missing type refused" "add token rotation"
expect refused "unknown type refused" "feature: add token rotation"
expect refused "capitalised summary refused" "fix: Add a thing"
expect refused "trailing period refused" "fix: add a thing."
expect refused "over-long subject refused" "fix: $(printf 'x%.0s' $(seq 1 95))"
expect refused "emoji refused" "fix: add a thing $(printf '\360\237\230\200')"
expect refused "breaking marker needs a footer" "feat!: drop the old endpoint"
expect ok "breaking marker with footer" "$(printf 'feat!: drop the old endpoint\n\nBREAKING CHANGE: use the new one')"
expect refused "co-author trailer refused" "$(printf 'fix: a thing\n\nCo-Authored-By: Someone <x@example.com>')"
expect refused "generated-with line refused" "$(printf 'fix: a thing\n\nGenerated with a tool')"
expect ok "prose about attribution accepted" "$(printf 'docs: explain the policy\n\nThe body may discuss attribution trailers.')"
expect ok "merge subject exempt" "Merge branch 'x'"
expect ok "revert subject exempt" "$(printf 'Revert "fix: a thing"\n\nThis reverts commit 0123456789abcdef.')"
# Attribution is refused on every subject: the format exemption never carries it through.
expect refused "co-author trailer on a merge refused" \
  "$(printf "Merge branch 'x'\n\nCo-Authored-By: Someone <x@example.com>")"
expect refused "co-author trailer on a revert refused" \
  "$(printf 'Revert "fix: a thing"\n\nCo-Authored-By: Someone <x@example.com>')"
expect refused "generated-with line on a fixup refused" "$(printf 'fixup! fix: a thing\n\nGenerated with a tool')"
expect refused "spaced co-author trailer refused" "$(printf 'fix: a thing\n\nCo-Authored-By : Someone <x@example.com>')"
expect refused "generated-with link refused" "$(printf 'fix: a thing\n\nGenerated with[a tool](https://example.com)')"
# Parity with the template's own hook (Phase 0 review): only git's scissors line ends the message;
# a large body keeps its match; attribution is read before '#' lines go; Reapply and amend! are
# exempt; CR is removed; the 90 limit counts characters.
SCISSORS='# ------------------------ >8 ------------------------'
expect ok "verbose: everything below git's scissors line is ignored" \
  "$(printf 'feat: add x\n\n%s\ndiff --git a/x b/x\n+Co-Authored-By: y <y@example.com>\n' "$SCISSORS")"
# git cuts at the scissors line only when it edits the message (or with --verbose); a message given
# with -F keeps everything below it in history, so a trailer there at column 0 is refused too.
# The diff --verbose appends never matches: each of its lines starts with +, -, a space, @, diff
# or index.
expect refused "a trailer below the scissors line of a -F message is refused" \
  "$(printf 'fixup! fix: a thing\n\n%s\nCo-authored-by: X <x@example.com>\n' "$SCISSORS")"
expect refused "a generated-with line below the scissors line is refused" \
  "$(printf 'fix: a thing\n\n%s\nGenerated with a tool\n' "$SCISSORS")"
expect refused "a diff --git line in the body does not hide a trailer" \
  "$(printf 'fix: x\n\ndiff --git a/x b/x\n\nCo-Authored-By: Bot <b@example.com>')"
BIG="$(
  printf 'fix: x\n\nCo-Authored-By: Bot <b@example.com>\n'
  for _ in $(seq 1 4000); do printf '%s\n' 'filler line of fifty characters, repeated many times'; done
)"
expect refused "a trailer early in a 200 KB body is refused" "$BIG"
expect refused "a commented co-author trailer is refused" "$(printf 'fix: x\n\n# Co-Authored-By: Bot <b@example.com>')"
expect refused "generated and with apart by two spaces refused" "$(printf 'docs: a thing\n\nGenerated  with a tool')"
expect ok "reapply subject exempt" "$(printf 'Reapply "fix: a thing"\n\nThis reverts commit 0123456789abcdef.')"
expect ok "amend! subject exempt" "amend! fix: a thing"
expect refused "a CRLF message still has its trailing period found" "$(printf 'fix: add a thing.\r\n')"
expect ok "a 90-character subject of multibyte characters is accepted" \
  "fix: $(printf '\303\251%.0s' $(seq 1 85))"

# The red step: pre-commit records in <git dir>/template-red-step that the staged tree is
# failing tests only; commit-msg consumes that verdict and refuses it unless the subject's type is
# test. A verdict for another tree is stale and ignored.
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test
R="$W/r"
git init -q -b main "$R"
mkdir "$R/.githooks"
cp "$HOOK" "$R/.githooks/commit-msg"
cp "$HERE/pre-commit" "$R/.githooks/pre-commit"
printf 'seed\n' >"$R/seed.txt"
git -C "$R" add -A
git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: seed"
V="$(git -C "$R" rev-parse --absolute-git-dir)/template-red-step"
mkdir -p "$R/t"
printf 'x\n' >"$R/t/a.test.sh"
git -C "$R" add t/a.test.sh
red() { printf 'tree: %s\ntests: t/a.test.sh\n' "${1:-$(git -C "$R" write-tree)}" >"$V"; }
red
CWD="$R" expect refused "red verdict: a feat subject is refused" "feat: add a"
l="red verdict: consumed by the run that read it"
[ -f "$V" ] && fail "$l" || pass "$l"
red
CWD="$R" expect ok "red verdict: a test subject is accepted" "test(a): a fails first"
red
CWD="$R" expect ok "red verdict: a scoped breaking test subject is accepted" \
  "$(printf 'test(a)!: a fails first\n\nBREAKING CHANGE: none')"
red 0123456789abcdef0123456789abcdef01234567
CWD="$R" expect ok "red verdict for another tree: stale, ignored" "feat: add a"
red
CWD="$R" expect refused "red verdict: a merge subject does not slip past it" "Merge branch 'x'"

# A real commit through both hooks: the staged failing test is the red step.
printf '#!/usr/bin/env bash\nexit 1\n' >"$R/.githooks/demo.test.sh"
git -C "$R" add .githooks/demo.test.sh
git -C "$R" reset -q -- t/a.test.sh
H0="$(git -C "$R" rev-parse HEAD)"
commit_through_hooks() {
  git -C "$R" -c core.hooksPath=.githooks commit -q -m "$1" </dev/null >/dev/null 2>&1
}
commit_through_hooks "feat: add the demo"
l="git commit: a failing test alone under feat is refused"
[ "$(git -C "$R" rev-parse HEAD)" = "$H0" ] && pass "$l" || fail "$l"
commit_through_hooks "test: the demo fails first"
l="git commit: a failing test alone under test is committed; the verdict is consumed"
if [ "$(git -C "$R" rev-parse HEAD)" != "$H0" ] && [ ! -f "$V" ]; then pass "$l"; else fail "$l"; fi

# The git identity, for the commits pre-commit never sees: a merge runs this hook only.
if [ -f "$HERE/../tools/git-identity.sh" ]; then
  mkdir -p "$R/tools"
  cp "$HERE/../tools/git-identity.sh" "$HERE/../tools/workspace-root.sh" "$R/tools/"
  record() { (cd "$R" && bash tools/git-identity.sh --set --ssh-key none "$@") >/dev/null 2>&1; }
  CWD="$R" expect refused "identity: a merge with none recorded is refused" "Merge branch 'x'"
  record --name Else --email else@t.test --github-user t-gh
  CWD="$R" expect refused "identity: a merge by another author is refused" "Merge branch 'x'"
  record --name t --email t@t.test
  CWD="$R" expect ok "identity: a merge by the recorded author is accepted" "Merge branch 'x'"
  l="identity: an accepted commit says nothing"
  printf 'fix: x\n' >"$W/msg"
  OUT="$(cd "$R" && bash "$HOOK" "$W/msg" 2>&1)"
  [ -z "$OUT" ] && pass "$l" || fail "$l ($OUT)"
  rm -rf "$R/tools" "$R/.git-identity"
fi

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (commit-msg.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (commit-msg.test.sh)"
  exit 1
fi
