#!/usr/bin/env bash
#
# prepare-commit-msg.test.sh - behavioural tests for the template repository's own prepare-commit-msg.
#
# The shipped copies have their own full tests; this one checks that the template's finds the tool
# where the template keeps it, and refuses, for a merge, which runs this hook and not pre-commit.
#
# Run:  bash .githooks/prepare-commit-msg.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOLS="$HERE/../single-repo/tools"
FAILS=0
W="$(mktemp -d "${TMPDIR:-/tmp}/tpl-prepare-msg-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT

echo "prepare-commit-msg.test.sh (template repository)"
R="$W/r"
git init -q -b main "$R"
mkdir -p "$R/.githooks" "$R/single-repo/tools"
cp "$HERE/prepare-commit-msg" "$R/.githooks/"
cp "$TOOLS/git-identity.sh" "$TOOLS/workspace-root.sh" "$R/single-repo/tools/"
G() { git -C "$R" -c user.name=t -c user.email=t@example.com -c core.hooksPath=/dev/null "$@"; }
G commit -q --allow-empty -m "chore: one"
G branch side
G commit -q --allow-empty -m "chore: two"
G checkout -q side
G commit -q --allow-empty -m "chore: three"
G checkout -q main
git -C "$R" config core.hooksPath .githooks
# merge <ok|refused> <label> <email>: a merge by t at that address
merge() {
  git -C "$R" -c user.name=t -c user.email="$3" merge -q --no-ff -m "Merge branch 'side'" side \
    >/dev/null 2>&1 </dev/null
  rc=$?
  git -C "$R" merge --abort >/dev/null 2>&1
  if { [ "$1" = ok ] && [ "$rc" -eq 0 ]; } || { [ "$1" = refused ] && [ "$rc" -ne 0 ]; }; then
    printf '  ok   - %s\n' "$2"
  else
    printf '  FAIL - %s (rc=%s)\n' "$2" "$rc"
    FAILS=$((FAILS + 1))
  fi
}
merge refused "a merge with nobody recorded is refused" t@example.com
(cd "$R" && bash single-repo/tools/git-identity.sh --set --name t --email t@example.com \
  --github-user t --ssh-key none) >/dev/null 2>&1
merge refused "a merge by anybody else is refused" else@example.com
merge ok "a merge by the recorded person is made" t@example.com

printf '\n%s failure(s)\n' "$FAILS"
[ "$FAILS" -eq 0 ]
