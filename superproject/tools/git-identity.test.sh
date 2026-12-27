#!/usr/bin/env bash
#
# git-identity.test.sh - behavioural tests for git-identity.sh beside it, in scratch repositories.
#
# What: the identity file is asked for when missing, found from a linked worktree and from a product
# of a superproject, written into the clone's git configuration, and every commit and push is held
# to it: a wrong author is corrected and stopped once, an existing commit's author is left alone,
# and a push that logs in as another GitHub user is stopped. A fake `ssh` and `gh` on PATH stand in
# for GitHub, and HOME is a scratch folder, so no test reads a real key or reaches the network.
#
# Run:  bash tools/git-identity.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

# Run from inside a git hook, git exports these; they would point every git command below at the
# outer repository, and GIT_AUTHOR_* would override the identities under test.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
unset GIT_COMMITTER_DATE GIT_SSH_COMMAND GIT_SSH GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT EMAIL

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
W="$(mktemp -d "${TMPDIR:-/tmp}/git-identity-test.XXXXXX")"
W="$(cd "$W" && pwd -P)"
trap 'rm -rf "$W"' EXIT
export GIT_CEILING_DIRECTORIES="$W" GIT_CONFIG_NOSYSTEM=1 HOME="$W/home"
unset XDG_CONFIG_HOME GIT_CONFIG_GLOBAL
mkdir -p "$HOME/.ssh" "$W/bin"
git config --global init.defaultBranch main
git config --global protocol.file.allow always

# Two keys, one of them under a name with a space: "work" logs in as ann-gh, "my home" as Bob-GH.
# Without -i the fake logs in as default-gh. `ssh -G` resolves the alias github-work to github.com.
for k in work "my home" deploy; do
  : >"$HOME/.ssh/$k"
  : >"$HOME/.ssh/$k.pub"
done
cat >"$W/bin/ssh" <<'EOF'
#!/usr/bin/env bash
key=""
host=""
resolve=0
while [ $# -gt 0 ]; do
  case "$1" in
    -i) key="$2"; shift ;;
    -o | -p | -F) shift ;;
    -G) resolve=1 ;;
    -*) ;;
    *) [ -n "$host" ] || host="$1" ;;
  esac
  shift
done
host="${host#*@}"
[ "$host" = github-work ] && host=github.com
if [ "$resolve" -eq 1 ]; then
  printf 'user git\nhostname %s\n' "$host"
  exit 0
fi
printf '%s\n' "${key:-none}" >>"${FAKE_SSH_LOG:-/dev/null}"
if [ -n "${FAKE_SSH_OFFLINE:-}" ]; then
  echo "ssh: connect to host $host port 22: Operation timed out" >&2
  exit 255
fi
case "$(basename "${key:-none}")" in
  work) who=ann-gh ;;
  "my home") who=Bob-GH ;;
  deploy) who=acme/app ;;
  none) who=default-gh ;;
  *) echo "git@$host: Permission denied (publickey)." >&2; exit 255 ;;
esac
echo "Hi $who! You've successfully authenticated, but GitHub does not provide shell access." >&2
exit 1
EOF
cat >"$W/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf 'github.com\n  Logged in to github.com account cli-gh (keyring)\n  - Active account: true\n'
EOF
chmod +x "$W/bin/ssh" "$W/bin/gh"
export PATH="$W/bin:$PATH"

# tools <repo>: put the tool and the resolver it reads into <repo>.
tools() {
  mkdir -p "$1/tools"
  cp "$HERE/git-identity.sh" "$HERE/workspace-root.sh" "$1/tools/" 2>/dev/null
}
repo() { # repo <dir>: a scratch repository with the tool and no commit yet
  git init -q "$1"
  tools "$1"
  printf '/tools/\n' >"$1/.git/info/exclude"
}
# T <repo> <args>: run the tool there; sets OUT and RC.
T() {
  local r="$1"
  shift
  OUT="$(cd "$r" && bash tools/git-identity.sh "$@" 2>&1 </dev/null)"
  RC=$?
}
no() { fail "$1 (rc=$RC ${OUT:-})"; }
rc_is() { # rc_is <exit code> <label>
  if [ "$RC" -eq "$1" ]; then pass "$2"; else no "$2"; fi
}
refused() { # refused <label>: the last command exited non-zero
  if [ "$RC" -ne 0 ]; then pass "$1"; else no "$1"; fi
}
has() { case "$OUT" in *"$1"*) return 0 ;; *) return 1 ;; esac }
lc() { git -C "$1" config --local --get "$2"; }
# as <name> <email> <repo> <message>: one empty commit by that author, hooks off.
as() { git -C "$3" -c core.hooksPath=/dev/null -c user.name="$1" -c user.email="$2" commit -q --allow-empty -m "$4"; }

echo "git-identity.test.sh"

# ---- a new project with nothing recorded and no commit ----
R="$W/new"
repo "$R"
T "$R" --check-commit
rc_is 1 "missing file: the commit is stopped, exit 1"
l="missing file: names the terminal command"
if has "tools/git-identity.sh --ask"; then pass "$l"; else no "$l"; fi
l="missing file: tells an agent to ask the user"
if has "ask the user"; then pass "$l"; else no "$l"; fi
T "$R" --show
rc_is 1 "show with no file: exit 1"
git config --global user.name "Pc Wide"
git config --global user.email pc@example.test
T "$R" --suggest
l="suggest with no commit: this PC's git setting"
if [ "$RC" -eq 0 ] && has "Pc Wide <pc@example.test>"; then pass "$l"; else no "$l"; fi
l="suggest: the GitHub user git logs in as here now comes first"
case "$OUT" in *"GitHub user:
  default-gh "*) pass "$l" ;; *) no "$l" ;; esac
l="suggest: every GitHub user this PC logs in as"
if has "ann-gh" && has "Bob-GH" && has "cli-gh"; then pass "$l"; else no "$l"; fi
if has "acme/app"; then
  no "suggest: a deploy key is not offered as a user"
else
  pass "suggest: a deploy key is not offered as a user"
fi

# ---- suggestions from past commits ----
for i in 1 2 3; do as "Ann Lee" ann@example.test "$R" "c$i"; done
as "Bob" bob@example.test "$R" "c4"
as "ci[bot]" ci@example.test "$R" "c5"
T "$R" --suggest
first="$(printf '%s\n' "$OUT" | grep -m1 '@')"
l="suggest: the most frequent author first, with its count"
case "$first" in *"Ann Lee <ann@example.test>"*3*) pass "$l" ;; *) no "$l" ;; esac
if has "[bot]"; then no "suggest: a bot is left out"; else pass "suggest: a bot is left out"; fi
T "$R" --check-commit
l="missing file: the refusal carries the suggestions"
if has "Ann Lee <ann@example.test>"; then pass "$l"; else no "$l"; fi

# ---- set: validation, then the file and this clone's configuration ----
T "$R" --set --name "Ann Lee" --email ann@example.test
l="set without a GitHub user: refused, exit 2, nothing written"
if [ "$RC" -eq 2 ] && has "GitHub user" && [ ! -e "$R/.git-identity" ]; then pass "$l"; else no "$l"; fi
T "$R" --set --name "Ann Lee" --email "not an email" --github-user ann-gh
l="set with a bad email: refused, exit 2"
if [ "$RC" -eq 2 ] && [ ! -e "$R/.git-identity" ]; then pass "$l"; else no "$l"; fi
T "$R" --set --name "Ann <x>" --email ann@example.test --github-user ann-gh
rc_is 2 "set with angle brackets in the name: refused, exit 2"
T "$R" --set --name "Ann Lee" --email ann@example.test --github-user "acme/app"
rc_is 2 "set with a repository as the GitHub user: refused, exit 2"
T "$R" --set --name "Ann Lee" --email ann@example.test --github-user ANN-GH
l="set: exit 0 and the file is written"
if [ "$RC" -eq 0 ] && [ -f "$R/.git-identity" ]; then pass "$l"; else no "$l"; fi
l="set: this clone's name and email"
if [ "$(lc "$R" user.name)|$(lc "$R" user.email)" = "Ann Lee|ann@example.test" ]; then pass "$l"; else no "$l"; fi
l="set: the key that logs in as that user is found, whatever the case of the name"
if [ "$(lc "$R" core.sshCommand)" = "ssh -i '$HOME/.ssh/work' -o IdentitiesOnly=yes" ]; then pass "$l"; else no "$l"; fi
l="set: git is told the user for an HTTPS remote"
if [ "$(lc "$R" credential.https://github.com.username)" = ANN-GH ]; then pass "$l"; else no "$l"; fi
l="set: the file is ignored even where .gitignore does not name it"
if git -C "$R" check-ignore -q .git-identity; then pass "$l"; else no "$l"; fi
T "$R" --show
l="show: the identity in force"
if [ "$RC" -eq 0 ] && has "Ann Lee" && has "ann@example.test" && has "ANN-GH"; then pass "$l"; else no "$l"; fi
T "$R" --set --email ann.lee@example.test
l="set one value: the others are kept"
if [ "$RC" -eq 0 ] && [ "$(lc "$R" user.name)|$(lc "$R" user.email)" = "Ann Lee|ann.lee@example.test" ]; then pass "$l"; else no "$l"; fi
T "$R" --set --name Bob --email bob@example.test --github-user bob-gh
l="set another user: that user's key, quoted for its space"
if [ "$(lc "$R" core.sshCommand)" = "ssh -i '$HOME/.ssh/my home' -o IdentitiesOnly=yes" ]; then pass "$l"; else no "$l"; fi
T "$R" --set --github-user nobody-gh
l="set a user no key logs in as: saved, said, and the old key dropped"
if [ "$RC" -eq 0 ] && has "no SSH key" && [ -z "$(lc "$R" core.sshCommand)" ]; then pass "$l"; else no "$l"; fi
git -C "$R" config core.sshCommand "ssh -F custom"
T "$R" --set --github-user nobody-gh --ssh-key none
l="an ssh command this tool did not write is left alone when no key is recorded"
if [ "$(lc "$R" core.sshCommand)" = "ssh -F custom" ]; then pass "$l"; else no "$l"; fi
git -C "$R" config --unset core.sshCommand
: >"$W/ssh.log"
FAKE_SSH_LOG="$W/ssh.log" FAKE_SSH_OFFLINE=1 T "$R" --set --github-user ann-gh
l="set while offline: saved, and says no key could be matched"
if [ "$RC" -eq 0 ] && has "no SSH key"; then pass "$l"; else no "$l"; fi
l="offline: the first unreachable answer ends the search"
if [ "$(grep -c . "$W/ssh.log")" -eq 1 ]; then pass "$l"; else no "$l"; fi
T "$R" --set --github-user ann-gh --ssh-key "$HOME/.ssh/nope"
rc_is 2 "set with a key that does not exist: refused, exit 2"

# ---- the commit check, through real hooks ----
hooks() { # hooks <repo>: pre-commit and commit-msg that run only this check
  mkdir -p "$1/.git/h"
  printf '#!/usr/bin/env bash\nexec bash tools/git-identity.sh --check-commit\n' >"$1/.git/h/pre-commit"
  cp "$1/.git/h/pre-commit" "$1/.git/h/commit-msg"
  chmod +x "$1/.git/h/pre-commit" "$1/.git/h/commit-msg"
  git -C "$1" config core.hooksPath "$(cd "$1" && pwd -P)/.git/h"
}
# C <repo> <git args>: run git there; sets OUT and RC.
C() {
  local r="$1"
  shift
  OUT="$(git -C "$r" "$@" 2>&1 </dev/null)"
  RC=$?
}
who() { git -C "$1" log -1 --format='%an <%ae>|%cn <%ce>'; }
R="$W/work"
repo "$R"
hooks "$R"
C "$R" commit --allow-empty -m "first"
l="first commit of a new project without an identity: stopped"
if [ "$RC" -ne 0 ] && ! git -C "$R" rev-parse -q --verify HEAD >/dev/null; then pass "$l"; else no "$l"; fi
T "$R" --set --name "Ann Lee" --email ann@example.test --github-user ann-gh
C "$R" commit --allow-empty -m "first"
l="the same commit after set: made by the recorded author"
if [ "$RC" -eq 0 ] && [ "$(who "$R")" = "Ann Lee <ann@example.test>|Ann Lee <ann@example.test>" ]; then pass "$l"; else no "$l"; fi
git -C "$R" config user.name Wrong
git -C "$R" config user.email wrong@example.test
C "$R" commit --allow-empty -m "second"
l="wrong author in the clone's settings: stopped, corrected, says to run it again"
if [ "$RC" -ne 0 ] && has "corrected" && has "again"; then pass "$l"; else no "$l"; fi
C "$R" commit --allow-empty -m "second"
l="the same commit again: the right author"
if [ "$RC" -eq 0 ] && [ "$(who "$R")" = "Ann Lee <ann@example.test>|Ann Lee <ann@example.test>" ]; then pass "$l"; else no "$l"; fi
C "$R" commit --allow-empty -m "third" --author "Eve <eve@example.test>"
l="--author with somebody else: stopped, and the cause is named"
if [ "$RC" -ne 0 ] && has "--author" && has "Eve <eve@example.test>"; then pass "$l"; else no "$l"; fi
C "$R" -c user.email=eve@example.test commit --allow-empty -m "third"
l="git -c user.email: stopped, never reported as corrected"
if [ "$RC" -ne 0 ] && ! has "corrected"; then pass "$l"; else no "$l"; fi
OUT="$(GIT_COMMITTER_NAME=Eve git -C "$R" commit --allow-empty -m "third" 2>&1 </dev/null)"
RC=$?
refused "GIT_COMMITTER_NAME with somebody else: stopped"
as Eve eve@example.test "$R" "by eve"
C "$R" commit --amend --allow-empty -m "by eve, reworded"
l="an amend keeps the commit's own author, and says so"
if [ "$RC" -eq 0 ] && [ "$(who "$R")" = "Eve <eve@example.test>|Ann Lee <ann@example.test>" ] && has "Eve"; then pass "$l"; else no "$l"; fi
C "$R" commit --amend --allow-empty -m "by eve, mine now" --reset-author
l="an amend with --reset-author: the recorded author"
if [ "$RC" -eq 0 ] && [ "$(who "$R")" = "Ann Lee <ann@example.test>|Ann Lee <ann@example.test>" ]; then pass "$l"; else no "$l"; fi
git -C "$R" branch side
git -C "$R" checkout -q side
echo s >"$R/s"
git -C "$R" add s
as2() { git -C "$R" -c core.hooksPath=/dev/null -c user.name=Eve -c user.email=eve@example.test commit -q -m "$1"; }
as2 "side by eve"
git -C "$R" checkout -q main
C "$R" cherry-pick side
l="a cherry-pick keeps its author"
if [ "$RC" -eq 0 ] && [ "$(who "$R")" = "Eve <eve@example.test>|Ann Lee <ann@example.test>" ]; then pass "$l"; else no "$l"; fi
git -C "$R" config user.email wrong@example.test
C "$R" merge --no-ff -m "merge side" side
l="a merge with the wrong author is stopped too"
if [ "$RC" -ne 0 ] && has "corrected"; then pass "$l"; else no "$l"; fi
C "$R" commit --no-edit
l="the merge completed: the right author"
if [ "$RC" -eq 0 ] && [ "$(who "$R")" = "Ann Lee <ann@example.test>|Ann Lee <ann@example.test>" ]; then pass "$l"; else no "$l"; fi

# A name git trims must not read as wrong for ever.
T "$R" --set --name "'Sam' Roy," --email sam@example.test
C "$R" commit --allow-empty -m "trimmed"
l="a name git trims (quotes and a comma at its ends) still commits"
if [ "$RC" -eq 0 ] && [ "$(git -C "$R" log -1 --format=%an)" = "Sam' Roy" ]; then pass "$l"; else no "$l"; fi

# Two values for one key, and a hand edit of the file.
git -C "$R" config --add user.name Twice
T "$R" --set --name "Ann Lee" --email ann@example.test
l="two values for user.name: replaced by the one recorded"
if [ "$(git -C "$R" config --local --get-all user.name)" = "Ann Lee" ]; then pass "$l"; else no "$l"; fi
git config --file "$R/.git-identity" user.email edited@example.test
C "$R" commit --allow-empty -m "edited"
l="the file edited by hand: taken up at the next commit"
if [ "$RC" -ne 0 ] && has "corrected" && [ "$(lc "$R" user.email)" = edited@example.test ]; then pass "$l"; else no "$l"; fi
git config --file "$R/.git-identity" --unset github.user
C "$R" commit --allow-empty -m "incomplete"
l="an incomplete file: stopped, and the missing value is named"
if [ "$RC" -ne 0 ] && has "GitHub user"; then pass "$l"; else no "$l"; fi
printf '[user\n' >"$R/.git-identity"
C "$R" commit --allow-empty -m "broken"
refused "an unreadable file: stopped"
T "$R" --set --name "Ann Lee" --email ann@example.test --github-user ann-gh
rc_is 0 "set repairs an unreadable file"

# ---- one identity for every linked worktree ----
git -C "$R" worktree add -q -b seat "$W/seat" 2>/dev/null
tools "$W/seat"
T "$W/seat" --show
l="a linked worktree reads the primary checkout's file"
if [ "$RC" -eq 0 ] && has "$R/.git-identity"; then pass "$l"; else no "$l"; fi
C "$W/seat" commit --allow-empty -m "from the seat"
l="a commit in a linked worktree: the recorded author"
if [ "$RC" -eq 0 ] && [ "$(who "$W/seat")" = "Ann Lee <ann@example.test>|Ann Lee <ann@example.test>" ]; then pass "$l"; else no "$l"; fi
T "$W/seat" --set --name "Ann B. Lee"
l="set from a linked worktree writes the primary checkout's file"
if [ "$RC" -eq 0 ] && [ ! -e "$W/seat/.git-identity" ] && [ "$(git config --file "$R/.git-identity" user.name)" = "Ann B. Lee" ]; then pass "$l"; else no "$l"; fi

# ---- a superproject: the root's file covers its products, and a product may have its own ----
for p in one two; do
  git init -q "$W/up-$p"
  as Up up@example.test "$W/up-$p" "start"
done
S="$W/super"
repo "$S"
git -C "$S" -c core.hooksPath=/dev/null submodule add -q "$W/up-one" one 2>/dev/null
git -C "$S" -c core.hooksPath=/dev/null submodule add -q "$W/up-two" two 2>/dev/null
as Up up@example.test "$S" "add products"
for p in one two; do
  tools "$S/$p"
  printf '/tools/\n' >>"$S/.git/modules/$p/info/exclude"
done
T "$S/one" --check-commit
rc_is 1 "a product with no identity anywhere: stopped"
T "$S/one" --set --name "Ann Lee" --email ann@example.test --github-user ann-gh
l="set in a product: the workspace root's file, which covers every product"
if [ "$RC" -eq 0 ] && [ -f "$S/.git-identity" ] && [ ! -e "$S/one/.git-identity" ]; then pass "$l"; else no "$l"; fi
l="set: the root and every product's clone take it at once"
if [ "$(lc "$S" user.name)|$(lc "$S/one" user.name)|$(lc "$S/two" user.name)" = "Ann Lee|Ann Lee|Ann Lee" ]; then pass "$l"; else no "$l"; fi
T "$S/two" --set --here --name Bob --email bob@example.test --github-user bob-gh
l="set --here: this product's own file, the rest unchanged"
if [ "$RC" -eq 0 ] && [ -f "$S/two/.git-identity" ] && [ "$(lc "$S/two" user.name)|$(lc "$S" user.name)" = "Bob|Ann Lee" ]; then pass "$l"; else no "$l"; fi
T "$S" --set --name "Ann C. Lee"
l="a change at the root leaves a product with its own file alone"
if [ "$(lc "$S/one" user.name)|$(lc "$S/two" user.name)" = "Ann C. Lee|Bob" ]; then pass "$l"; else no "$l"; fi
T "$S/two" --show
l="show in a product names the file in force"
if [ "$RC" -eq 0 ] && has "$S/two/.git-identity" && has "bob@example.test"; then pass "$l"; else no "$l"; fi
git -C "$S/one" worktree add -q -b seat "$W/one-seat" 2>/dev/null
tools "$W/one-seat"
T "$W/one-seat" --show
l="a product's linked worktree reads the workspace root's file"
if [ "$RC" -eq 0 ] && has "$S/.git-identity"; then pass "$l"; else no "$l"; fi

# ---- the push check ----
R="$W/work"
P() { # P <url>: the push check as the hook calls it
  T "$R" --check-push "$1"
}
T "$R" --set --name "Ann Lee" --email ann@example.test --github-user ann-gh
P git@github.com:acme/app.git
rc_is 0 "push as the recorded user: allowed"
P ssh://git@github.com/acme/app.git
rc_is 0 "push over an ssh:// URL as the recorded user: allowed"
git -C "$R" config core.sshCommand "ssh -i '$HOME/.ssh/my home' -o IdentitiesOnly=yes"
P git@github.com:acme/app.git
l="push as another user: stopped, corrected, says to push again"
if [ "$RC" -eq 1 ] && has "Bob-GH" && has "again"; then pass "$l"; else no "$l"; fi
P git@github.com:acme/app.git
rc_is 0 "the same push again: allowed"
OUT="$(cd "$R" && GIT_SSH_COMMAND="ssh -i '$HOME/.ssh/my home'" bash tools/git-identity.sh --check-push git@github.com:acme/app.git 2>&1)"
RC=$?
l="GIT_SSH_COMMAND with another user's key: stopped, and the cause is named"
if [ "$RC" -eq 1 ] && has "Bob-GH" && has "GIT_SSH_COMMAND"; then pass "$l"; else no "$l"; fi
OUT="$(cd "$R" && GIT_SSH_COMMAND="ssh -i '$HOME/.ssh/my home'" bash tools/git-identity.sh --check-push git@github-work:acme/app.git 2>&1)"
RC=$?
rc_is 1 "a host alias for github.com is checked too"
OUT="$(cd "$R" && GIT_SSH_COMMAND="ssh -i $HOME/.ssh/deploy" bash tools/git-identity.sh --check-push git@github.com:acme/app.git 2>&1)"
RC=$?
rc_is 0 "this repository's own deploy key: allowed"
OUT="$(cd "$R" && FAKE_SSH_OFFLINE=1 bash tools/git-identity.sh --check-push git@github.com:acme/app.git 2>&1)"
RC=$?
l="GitHub unreachable: a warning, never a refusal"
if [ "$RC" -eq 0 ] && has "could not tell"; then pass "$l"; else no "$l"; fi
: >"$W/ssh.log"
for u in "$W/up-one" https://github.com/acme/app.git git@gitlab.test:acme/app.git; do
  OUT="$(cd "$R" && FAKE_SSH_LOG="$W/ssh.log" bash tools/git-identity.sh --check-push "$u" 2>&1)"
  RC=$?
  rc_is 0 "push to $(basename "$(dirname "$u")") by path, HTTPS or another host: allowed"
done
l="and nothing logs in anywhere for those"
if [ ! -s "$W/ssh.log" ]; then pass "$l"; else no "$l"; fi
mv "$R/.git-identity" "$W/aside"
P git@github.com:acme/app.git
l="push with no identity: stopped"
if [ "$RC" -eq 1 ] && has "--ask"; then pass "$l"; else no "$l"; fi
mv "$W/aside" "$R/.git-identity"

# ---- ask: each value with its suggestion, Enter takes it ----
R="$W/ask"
repo "$R"
as "Ann Lee" ann@example.test "$R" "c1"
A() { # A <answers>: run --ask with those lines typed
  OUT="$(cd "$R" && printf '%b' "$1" | bash tools/git-identity.sh --ask 2>&1)"
  RC=$?
}
A '\n\nann-gh\n'
l="ask: Enter takes the suggested name and email"
if [ "$RC" -eq 0 ] && [ "$(lc "$R" user.name)|$(lc "$R" user.email)" = "Ann Lee|ann@example.test" ]; then pass "$l"; else no "$l"; fi
A 'Bob\nbad\nbob@example.test\nbob-gh\n'
l="ask: a bad answer is asked again"
if [ "$RC" -eq 0 ] && [ "$(lc "$R" user.name)|$(lc "$R" user.email)" = "Bob|bob@example.test" ]; then pass "$l"; else no "$l"; fi
rm -f "$R/.git-identity"
A ''
l="ask with nobody to answer: exit 2, nothing written"
if [ "$RC" -eq 2 ] && [ ! -e "$R/.git-identity" ]; then pass "$l"; else no "$l"; fi

# ---- apply, usage and no repository ----
T "$R" --apply
rc_is 1 "apply with no file: exit 1"
T "$R" --nonsense
rc_is 2 "an unknown option: exit 2"
T "$R" --help
l="help: exit 0"
if [ "$RC" -eq 0 ] && has "--check-commit"; then pass "$l"; else no "$l"; fi
mkdir -p "$W/plain"
tools "$W/plain"
T "$W/plain" --show
rc_is 2 "outside a git repository: exit 2"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (git-identity.test.sh)"
  exit 0
fi
echo "FAIL: $FAILS check(s) (git-identity.test.sh)"
exit 1
