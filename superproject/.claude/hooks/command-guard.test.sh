#!/usr/bin/env bash
#
# command-guard.test.sh - behavioural tests for command-guard.py, the agent hook beside it.
#
# The guard is an agent PreToolUse hook: it reads the tool call as JSON on stdin and exits 2 (block,
# reason on stderr) for a whole-tree git command that would discard or sweep up work that is not
# the caller's, or for an unquoted heredoc whose body holds an unescaped backtick or $(, and 0 for
# everything else. It fails open: input it cannot parse is allowed. This test ships beside the
# guard, so a project can run it after the template is applied.
#
# Run:  bash .claude/hooks/command-guard.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GUARD="$HERE/command-guard.py"
SETTINGS="$HERE/../settings.json"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}

echo "command-guard.test.sh"

if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 not installed - command-guard cannot be exercised here (SKIP)"
  exit 0
fi

if [ ! -f "$GUARD" ]; then
  fail "the guard exists"
  echo "FAIL: $FAILS check(s) (command-guard.test.sh)"
  exit 1
fi
pass "the guard exists"

# guard <command string>: sets RC and ERR.
guard() {
  local json
  json="$(python3 -c 'import json,sys; print(json.dumps({"tool_name":"Bash","tool_input":{"command":sys.argv[1]}}))' "$1")"
  ERR="$(printf '%s' "$json" | python3 "$GUARD" 2>&1 >/dev/null)"
  RC=$?
}
blocks() {
  guard "$1"
  [ "$RC" -eq 2 ] && pass "blocks: $1" || fail "blocks: $1 (rc=$RC)"
}
allows() {
  guard "$1"
  [ "$RC" -eq 0 ] && pass "allows: $1" || fail "allows: $1 (rc=$RC err=$ERR)"
}

blocks "git stash"
blocks "git stash push -m wip"
blocks "git reset --hard"
blocks "git reset --hard HEAD~1"
blocks "git checkout -- ."
blocks "git checkout ."
blocks "git restore ."
blocks "git restore --staged --worktree -- ."
blocks "git clean -fd"
blocks "git add -A"
blocks "git add ."
blocks "git add --all"
blocks "git commit -am 'fix: x'"
blocks "git commit -a -m 'fix: x'"
blocks "cd sub && git stash"
blocks "git -C some/dir reset --hard"
blocks "GIT_DIR=x git stash pop"
blocks "git stash pop"
blocks "git stash drop"
blocks "git stash apply stash@{0}"
blocks "echo ok; git clean -n -x -f"
blocks "git submodule update --init --recursive"
allows "git status"
# Reading the stash changes nothing, so listing and showing it is allowed.
allows "git stash list"
allows "git stash show"
allows "git stash show -p stash@{0}"
allows "GIT_DIR=x git stash list"
allows "git add -- src/a.txt"
allows "git add src/a.txt docs/b.md"
# Rule 06 records a deletion with -A scoped to named paths; only the whole tree is refused.
allows "git add -A -- src/old.txt src/new.txt"
# -A is allowed only as `-A -- <paths>`. A word after it is no path unless the -- says so: a redirection,
# a comment or an & stages the whole tree all the same.
blocks "git add --all src/old.txt"
blocks "git add -A 2>&1"
blocks "git add -A 2>/dev/null"
blocks "git add -A >/dev/null"
blocks "git add -A 2>&1 | tail -3"
blocks "git add -A &"
blocks "git add -A # everything"
blocks "git add -A --"
blocks "git add -A -- 2>&1"
for whole in . ./ ./. .. ../ ../.. :/ "':(top)'" "':(top).'" "'*'" "'**'" '"$PWD"' '"${PWD}"' '$(pwd)' \
  '"$(git rev-parse --show-toplevel)"' "':!vendor'"; do
  blocks "git add -A -- $whole"
done
allows "git add -A -- ../docs src/a.txt 2>&1"
blocks "git checkout -- ./."
blocks "git restore .."
allows "git checkout \$BRANCH"
# A word that may expand to nothing leaves -A on the whole tree.
blocks 'git add -A -- $FILES'
blocks 'git add -A -- $(git ls-files -d)'
blocks 'git add -A -- $(git rev-parse --show-toplevel)'
allows 'git add -A -- "$FILE"'
allows 'git add -A -- docs $FILES'
blocks "git add -Av"
blocks "git add -u"
blocks "git add -u 2>&1"
allows "git add -u -- src"
allows "git add -u src"
blocks "git submodule update --init -- ."
# The command is found behind a keyword, a wrapper, a bracket or a continued line.
blocks "if true; then git stash; fi"
blocks "for i in 1 2; do git stash; done"
blocks "{ git stash; }"
blocks "(cd web && git stash)"
blocks "true & git stash"
blocks "time git stash"
blocks "sudo -n git stash"
blocks "f() { git stash; }"
blocks "timeout 9 git stash"
blocks "nice -n 5 git stash"
blocks "env -u X git add -A"
# A script given to a shell as text is commands too.
blocks "bash -c 'git stash'"
blocks 'bash -lc "cd web && git add -A && git commit -m x"'
blocks "bash -euo pipefail -c 'git reset --hard'"
blocks "nohup bash -c 'sleep 1; git stash' &"
blocks "docker exec app sh -c 'cd /app && git reset --hard && make'"
blocks $'sh -c \'cd web\ngit stash\n\''
blocks "eval 'git stash'"
blocks "bash <<< 'git stash'"
allows "bash -c 'git status && echo ok'"
allows "bash -c 'git commit -m \"drop git stash\" -- a.md'"
allows "grep -c 'git stash' a.sh"
blocks 'echo "$(git stash)"'
blocks 'x=`git stash`'
blocks $'git add -A \\\n  && git commit -m x -- a.md'
blocks $'git \\\n  stash'
allows "echo git stash"
allows "git commit -m 'one; git stash; two' -- a.md"
allows "git add -- a.md 2>&1 | tail -3"
blocks "git submodule update --init --"
allows "git commit -m 'docs: mention git stash in prose' -- README.md"
allows "git restore -- src/a.txt"
allows "git checkout -- src/a.txt"
allows "git checkout main"
allows "git reset -- src/a.txt"
allows "git clean -n"
allows "git submodule update --init -- productA"
allows "grep -rn 'git stash' docs"
allows "ls -la"

# Dangerous heredoc: an UNQUOTED delimiter whose body holds an unescaped backtick or $(, wherever
# the heredoc goes. The shell runs each substitution before the command reads the text, so a
# commit message, a file or a pipe gets the command's output and the command runs. A quoted
# delimiter (<<'EOF', <<"EOF", <<\EOF), an escaped \` or \$(, or plain text and $VAR is allowed.
hd_blocks() {
  guard "$2"
  [ "$RC" -eq 2 ] && pass "heredoc blocks: $1" || fail "heredoc blocks: $1 (rc=$RC)"
}
hd_allows() {
  guard "$2"
  [ "$RC" -eq 0 ] && pass "heredoc allows: $1" || fail "heredoc allows: $1 (rc=$RC err=$ERR)"
}
hd_blocks "backtick, > file" $'cat <<EOF > out.sh\necho `date`\nEOF'
hd_blocks "\$(, redirect before the operator" $'cat > out.txt <<EOF\nnow: $(date)\nEOF'
hd_blocks "<<- with >> append" $'cat <<-EOF >> log.txt\n\tid: $(id -u)\n\tEOF'
hd_blocks "tee to a file" $'tee out.txt <<END\n$(whoami)\nEND'
hd_blocks "after another command" $'mkdir -p d && cat <<EOF > d/f.sh\nx=$(pwd)\nEOF'
hd_blocks "commit message from stdin, backtick" $'git commit -F - <<EOF\nfix: run `ls`\nEOF'
hd_blocks "commit message from stdin, \$(" $'git commit -F - <<EOF\nfix: $(id -u)\nEOF'
hd_blocks "not redirected" $'cat <<EOF\n$(date)\nEOF'
hd_blocks "redirected to a descriptor" $'cat <<EOF >&2\n$(date)\nEOF'
hd_blocks "redirected to /dev/null" $'cat <<EOF >/dev/null\n`date`\nEOF'
hd_blocks "piped to another command" $'cat <<EOF | sh\n$(date)\nEOF'
hd_blocks "an escaped backslash before a backtick" $'cat <<EOF\na \\\\`id`\nEOF'
hd_blocks "the second of two heredocs" $'cat <<A <<B\nplain\nA\n`id`\nB'
hd_blocks "an unterminated heredoc" $'cat <<EOF\n`id`'
guard $'cat <<EOF > out.sh\necho `date`\nEOF'
case "$ERR" in
  *"<<'EOF'"*) pass "heredoc: suggests quoting the delimiter" ;;
  *) fail "heredoc: suggests quoting the delimiter ($ERR)" ;;
esac
guard $'git commit -F - <<MSG\nfix: `ls`\nMSG'
case "$ERR" in
  *"<<'MSG'"*) pass "heredoc: names the delimiter it saw" ;;
  *) fail "heredoc: names the delimiter it saw ($ERR)" ;;
esac
hd_allows "single-quoted delimiter" $'cat <<\'EOF\' > out.sh\necho $(date) `id`\nEOF'
hd_allows "double-quoted delimiter" $'cat <<"EOF" > out.sh\necho $(date)\nEOF'
hd_allows "backslash-quoted delimiter" $'cat <<\\EOF > out.sh\necho $(date)\nEOF'
hd_allows "quoted <<- delimiter" $'cat <<-\'EOF\'\n\t`id`\n\tEOF'
hd_allows "partly quoted delimiter" $'cat <<E"OF"\n`id` $(date)\nEOF'
hd_allows "quoted commit message" $'git commit -F - <<\'EOF\'\nfix: run `ls`\nEOF'
hd_allows "no substitution in the body" $'cat <<EOF > a.txt\nplain $HOME ${USER} text\nEOF'
hd_allows "an escaped backtick" $'cat <<EOF\nrun \\`ls\\` by hand\nEOF'
hd_allows "an escaped \$(" $'cat <<EOF\nwrite \\$(date) literally\nEOF'
# A heredoc's body is text for the program that reads it, so a document may name a banned command.
# When the program is a shell the body is commands, and they are read as such.
hd_allows "a document that names a banned command" $'cat > notes.md <<\'EOF\'\nnever run:\ngit add -A\ngit stash\nEOF'
hd_allows "a commit message that names one" $'git commit -F - -- a.md <<\'EOF\'\ndocs: say why\n\ngit reset --hard is banned\nEOF'
hd_blocks "a banned command after the heredoc" $'cat > a.md <<\'EOF\'\ntext\nEOF\ngit stash'
hd_blocks "a banned command on the operator line" $'git stash && cat > a.md <<\'EOF\'\ntext\nEOF'
hd_blocks "a heredoc a shell runs" $'bash <<\'EOF\'\ngit stash\nEOF'
hd_blocks "a heredoc piped to a shell" $'cat <<\'EOF\' | sh\ngit add -A\nEOF'
hd_blocks "a heredoc a remote shell runs" $'ssh host bash -s <<\'EOF\'\ngit reset --hard\nEOF'
# What only looks like a heredoc hides nothing after it: no terminator, or the << is a shift or quoted.
hd_blocks "a quoted << then a banned command" $'grep -rn \'<<EOF\' docs\ngit add -A'
hd_blocks "a shift, then a banned command" $'m=$((1<<n))\ngit stash'
hd_blocks "a message naming <<, then a banned command" $'git commit -m \'docs: say <<EOF\' -- a.md\ngit reset --hard'
hd_blocks "a heredoc nobody closed, then a banned command" $'cat > a.md <<\'EOF\'\ngit stash'
hd_allows "a shift in an arithmetic test, then a substitution" $'if (( (1<<n) & mask )); then\n  echo $(date)\nfi'
hd_blocks "an unquoted heredoc in a script given as text" $'bash -c \'cat <<X\n$(date)\nX\''
hd_allows "a shift, then a substitution" $'m=$((1 << n))\necho $(date)'
hd_allows "a quoted << on a line of a longer string" $'git commit -m "docs: a\n\nwrite <<EOF there" -- a.md\necho $(date)'
hd_allows "a document inside a command substitution" $'git commit -m "$(cat <<\'EOF\'\ndocs: x\n\ngit stash is banned\nEOF\n)" -- a.md'
hd_blocks "a banned command after such a message" $'git commit -m "$(cat <<\'EOF\'\ndocs: x\nEOF\n)" -- a.md\ngit stash'
# A shell can read the body in more ways than by its name on the operator's line.
hd_blocks "source reads the body" $'source /dev/stdin <<\'EOF\'\ngit stash\nEOF'
hd_blocks "the dot command reads the body" $'. /dev/stdin <<\'EOF\'\ngit stash\nEOF'
hd_blocks "eval runs the body" $'eval "$(cat <<\'EOF\'\ngit stash\nEOF\n)"'
hd_blocks "\$SHELL reads the body" $'$SHELL <<\'EOF\'\ngit stash\nEOF'
hd_blocks "a shell named on the line before" $'bash \\\n  <<\'EOF\'\ngit stash\nEOF'
hd_blocks "a shell named after the body" $'cat <<\'EOF\' |\ngit stash\nEOF\nsh'
hd_blocks "a continued line before the body" $'cat > a.md <<\'EOF\' && \\\ngit add -A\ntext\nEOF'
hd_blocks "a shell on a continued line before the body" $'cat <<\'EOF\' | \\\n  sh\ngit stash\nEOF'
hd_blocks "a shell two lines after the body" $'cat <<\'EOF\' |\ngit stash\nEOF\n\nsh'
hd_blocks "a group piped to a shell" $'{ cat <<\'EOF\'\ngit stash\nEOF\n} | bash'
hd_blocks "a subshell piped to a shell" $'(cat <<\'EOF\'\ngit stash\nEOF\n) | sh'
hd_blocks "a group that is the shell" $'{ bash; } <<\'EOF\'\ngit stash\nEOF'
hd_blocks "eval, the heredoc on the next line" $'eval "$(\ncat <<\'EOF\'\ngit stash\nEOF\n)"'
hd_blocks "ssh with no command" $'ssh host <<\'EOF\'\ngit stash\nEOF'
hd_allows "a dot that is an argument" $'cp x . && cat > n.md <<\'EOF\'\ngit stash\nEOF'
hd_allows "a shell in another command of the line" $'bash -n x.sh && git commit -F - -- a.md <<\'EOF\'\ndocs: x\n\ngit stash\nEOF'
hd_allows "a document in a folder named after a shell" $'cat > docs/bash/a.md <<\'EOF\'\ngit stash\nEOF'
hd_allows "a body with quotes that do not close" $'cat > a.md <<\'EOF\'\nit\'s "\ngit stash\nEOF\necho ok'
hd_allows "a document in a folder named source" $'cat > docs/source/a.md <<\'EOF\'\ngit stash\nEOF'
hd_allows "a here-string is not a heredoc" 'cat <<< "$(date)" > f.txt'
hd_allows "substitution only after the terminator" $'cat <<EOF > a.txt\nplain\nEOF\necho $(date)'
hd_allows "substitution on the operator line" $'cat <<EOF > "$(mktemp)"\nplain\nEOF'

# Fail open on input it cannot read; other tools pass through.
printf 'not json' | python3 "$GUARD" >/dev/null 2>&1
RC=$?
[ "$RC" -eq 0 ] && pass "fails open on bad input" || fail "fails open on bad input (rc=$RC)"
printf '{"tool_name":"Edit","tool_input":{}}' | python3 "$GUARD" >/dev/null 2>&1
RC=$?
[ "$RC" -eq 0 ] && pass "ignores other tools" || fail "ignores other tools (rc=$RC)"

# Registered in settings.json as a PreToolUse hook.
if grep -q 'command-guard.py' "$SETTINGS" 2>/dev/null && grep -q '"PreToolUse"' "$SETTINGS"; then
  pass "registered in settings.json"
else
  fail "registered in settings.json"
fi

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (command-guard.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (command-guard.test.sh)"
  exit 1
fi
