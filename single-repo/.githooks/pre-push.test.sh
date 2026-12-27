#!/usr/bin/env bash
#
# pre-push.test.sh - behavioural tests for the pre-push hook beside it. Shipped with the hook so a
# project keeps them; tools/gate.sh --tests runs every *.test.sh here.
#
# What: through a real `git push` to a local repository standing in for GitHub, a push with no
# identity recorded or by another GitHub user is stopped before anything moves, and the recorded
# user's goes through. A fake `ssh` on PATH greets by key and serves the repository, so nothing
# reaches the network.
#
# Run:  bash .githooks/pre-push.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

# Run from inside a git hook, git exports GIT_DIR and GIT_INDEX_FILE; they would point every git
# command below at the outer repository instead of the scratch one.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_SSH_COMMAND GIT_SSH

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
W="$(mktemp -d "${TMPDIR:-/tmp}/pre-push-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export HOME="$W/home" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test

echo "pre-push.test.sh"
mkdir -p "$HOME/.ssh" "$W/bin"
: >"$HOME/.ssh/right"
: >"$HOME/.ssh/wrong"
git init -q --bare -b main "$W/hub.git"
# The last argument is git's command (git-receive-pack '<path>') when it serves a push, and the
# host when the hook asks who is logging in.
cat >"$W/bin/ssh" <<EOF
#!/usr/bin/env bash
case " \$* " in
  *" -G "*) echo "hostname github.com" ;;
  *git-receive-pack*) exec git receive-pack "$W/hub.git" ;;
  *right*) echo "Hi right-gh! You've successfully authenticated." >&2; exit 1 ;;
  *) echo "Hi wrong-gh! You've successfully authenticated." >&2; exit 1 ;;
esac
EOF
chmod +x "$W/bin/ssh"
export PATH="$W/bin:$PATH"

R="$W/r"
git init -q -b main "$R"
mkdir "$R/.githooks"
cp "$HERE/pre-push" "$R/.githooks/"
chmod +x "$R/.githooks/pre-push"
git -C "$R" config core.hooksPath .githooks
git -C "$R" remote add origin git@github.com:acme/app.git
git -C "$R" commit -q --allow-empty -m "chore: one"
push() {
  OUT="$(git -C "$R" push origin main 2>&1 </dev/null)"
  RC=$?
}
hub() { git -C "$W/hub.git" rev-parse -q --verify refs/heads/main; }

push
l="a project without the identity tool pushes"
[ "$RC" -eq 0 ] && [ -n "$(hub)" ] && pass "$l" || fail "$l (rc=$RC $OUT)"

if [ -f "$HERE/../tools/git-identity.sh" ]; then
  mkdir -p "$R/tools"
  cp "$HERE/../tools/git-identity.sh" "$HERE/../tools/workspace-root.sh" "$R/tools/"
  T() { (cd "$R" && bash tools/git-identity.sh "$@") >/dev/null 2>&1; }
  before="$(hub)"
  git -C "$R" commit -q --allow-empty -m "chore: two"
  push
  l="no identity recorded: stopped, nothing moved"
  if [ "$RC" -ne 0 ] && [ "$(hub)" = "$before" ]; then pass "$l"; else fail "$l (rc=$RC $OUT)"; fi
  T --set --name t --email t@t.test --github-user right-gh --ssh-key "$HOME/.ssh/right"
  git -C "$R" config core.sshCommand "ssh -i '$HOME/.ssh/wrong' -o IdentitiesOnly=yes"
  push
  l="another GitHub user: stopped and named, nothing moved"
  case "$RC:$(hub):$OUT" in
    0:*) fail "$l (rc=$RC $OUT)" ;;
    *":$before:"*wrong-gh*right-gh*) pass "$l" ;;
    *) fail "$l (rc=$RC $OUT)" ;;
  esac
  push
  l="the same push again: the recorded user, and it goes through"
  if [ "$RC" -eq 0 ] && [ "$(hub)" = "$(git -C "$R" rev-parse HEAD)" ]; then pass "$l"; else fail "$l (rc=$RC $OUT)"; fi
fi

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (pre-push.test.sh)"
  exit 0
fi
echo "FAIL: $FAILS check(s) (pre-push.test.sh)"
exit 1
