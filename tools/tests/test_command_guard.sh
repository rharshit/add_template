#!/usr/bin/env bash
#
# test_command_guard.sh - behavioural tests for .claude/hooks/command-guard.py in each variant.
#
# The guard is an agent PreToolUse hook: it reads the tool call as JSON on stdin and exits 2 (block,
# reason on stderr) for a whole-tree git command that would discard or sweep up work that is not
# the caller's, or for an unquoted heredoc whose body holds an unescaped backtick or $(, and 0 for
# everything else. It fails open: input it cannot parse is allowed. All three copies are exercised.
#
# Run:  bash tools/tests/test_command_guard.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_ROOT="$(cd "$TESTS_DIR/../.." && pwd)"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}

echo "test_command_guard.sh"

if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 not installed - command-guard cannot be exercised here (SKIP)"
  exit 0
fi

# guard <variant> <command string>: sets RC and ERR.
guard() {
  local json
  json="$(python3 -c 'import json,sys; print(json.dumps({"tool_name":"Bash","tool_input":{"command":sys.argv[1]}}))' "$2")"
  ERR="$(printf '%s' "$json" | python3 "$TEMPLATE_ROOT/$1/.claude/hooks/command-guard.py" 2>&1 >/dev/null)"
  RC=$?
}
blocks() {
  guard "$1" "$2"
  [ "$RC" -eq 2 ] && pass "$1 blocks: $2" || fail "$1 blocks: $2 (rc=$RC)"
}
allows() {
  guard "$1" "$2"
  [ "$RC" -eq 0 ] && pass "$1 allows: $2" || fail "$1 allows: $2 (rc=$RC err=$ERR)"
}

for v in single-repo superproject superproject/product-template; do
  [ -f "$TEMPLATE_ROOT/$v/.claude/hooks/command-guard.py" ] && pass "$v: guard exists" || {
    fail "$v: guard exists"
    continue
  }
  blocks "$v" "git stash"
  blocks "$v" "git stash push -m wip"
  blocks "$v" "git reset --hard"
  blocks "$v" "git reset --hard HEAD~1"
  blocks "$v" "git checkout -- ."
  blocks "$v" "git checkout ."
  blocks "$v" "git restore ."
  blocks "$v" "git restore --staged --worktree -- ."
  blocks "$v" "git clean -fd"
  blocks "$v" "git add -A"
  blocks "$v" "git add ."
  blocks "$v" "git add --all"
  blocks "$v" "git commit -am 'fix: x'"
  blocks "$v" "git commit -a -m 'fix: x'"
  blocks "$v" "cd sub && git stash"
  blocks "$v" "git -C some/dir reset --hard"
  blocks "$v" "GIT_DIR=x git stash pop"
  blocks "$v" "git stash pop"
  blocks "$v" "git stash drop"
  blocks "$v" "git stash apply stash@{0}"
  blocks "$v" "echo ok; git clean -n -x -f"
  blocks "$v" "git submodule update --init --recursive"
  allows "$v" "git status"
  # Reading the stash changes nothing, so listing and showing it is allowed.
  allows "$v" "git stash list"
  allows "$v" "git stash show"
  allows "$v" "git stash show -p stash@{0}"
  allows "$v" "GIT_DIR=x git stash list"
  allows "$v" "git add -- src/a.txt"
  allows "$v" "git add src/a.txt docs/b.md"
  allows "$v" "git commit -m 'docs: mention git stash in prose' -- README.md"
  allows "$v" "git restore -- src/a.txt"
  allows "$v" "git checkout -- src/a.txt"
  allows "$v" "git checkout main"
  allows "$v" "git reset -- src/a.txt"
  allows "$v" "git clean -n"
  allows "$v" "git submodule update --init -- productA"
  allows "$v" "grep -rn 'git stash' docs"
  allows "$v" "ls -la"
  # Dangerous heredoc: an UNQUOTED delimiter whose body holds an unescaped backtick or $(,
  # wherever the heredoc goes. The shell runs each substitution before the command reads the text,
  # so a commit message, a file or a pipe gets the command's output and the command runs. A quoted
  # delimiter (<<'EOF', <<"EOF", <<\EOF), an escaped \` or \$(, or plain text and $VAR is allowed.
  hd_blocks() {
    guard "$1" "$3"
    [ "$RC" -eq 2 ] && pass "$1 heredoc blocks: $2" || fail "$1 heredoc blocks: $2 (rc=$RC)"
  }
  hd_allows() {
    guard "$1" "$3"
    [ "$RC" -eq 0 ] && pass "$1 heredoc allows: $2" || fail "$1 heredoc allows: $2 (rc=$RC err=$ERR)"
  }
  hd_blocks "$v" "backtick, > file" $'cat <<EOF > out.sh\necho `date`\nEOF'
  hd_blocks "$v" "\$(, redirect before the operator" $'cat > out.txt <<EOF\nnow: $(date)\nEOF'
  hd_blocks "$v" "<<- with >> append" $'cat <<-EOF >> log.txt\n\tid: $(id -u)\n\tEOF'
  hd_blocks "$v" "tee to a file" $'tee out.txt <<END\n$(whoami)\nEND'
  hd_blocks "$v" "after another command" $'mkdir -p d && cat <<EOF > d/f.sh\nx=$(pwd)\nEOF'
  hd_blocks "$v" "commit message from stdin, backtick" $'git commit -F - <<EOF\nfix: run `ls`\nEOF'
  hd_blocks "$v" "commit message from stdin, \$(" $'git commit -F - <<EOF\nfix: $(id -u)\nEOF'
  hd_blocks "$v" "not redirected" $'cat <<EOF\n$(date)\nEOF'
  hd_blocks "$v" "redirected to a descriptor" $'cat <<EOF >&2\n$(date)\nEOF'
  hd_blocks "$v" "redirected to /dev/null" $'cat <<EOF >/dev/null\n`date`\nEOF'
  hd_blocks "$v" "piped to another command" $'cat <<EOF | sh\n$(date)\nEOF'
  hd_blocks "$v" "an escaped backslash before a backtick" $'cat <<EOF\na \\\\`id`\nEOF'
  hd_blocks "$v" "the second of two heredocs" $'cat <<A <<B\nplain\nA\n`id`\nB'
  hd_blocks "$v" "an unterminated heredoc" $'cat <<EOF\n`id`'
  guard "$v" $'cat <<EOF > out.sh\necho `date`\nEOF'
  case "$ERR" in *"<<'EOF'"*) pass "$v heredoc: suggests quoting the delimiter" ;; *) fail "$v heredoc: suggests quoting the delimiter ($ERR)" ;; esac
  guard "$v" $'git commit -F - <<MSG\nfix: `ls`\nMSG'
  case "$ERR" in
    *"<<'MSG'"*) pass "$v heredoc: names the delimiter it saw" ;;
    *) fail "$v heredoc: names the delimiter it saw ($ERR)" ;;
  esac
  hd_allows "$v" "single-quoted delimiter" $'cat <<\'EOF\' > out.sh\necho $(date) `id`\nEOF'
  hd_allows "$v" "double-quoted delimiter" $'cat <<"EOF" > out.sh\necho $(date)\nEOF'
  hd_allows "$v" "backslash-quoted delimiter" $'cat <<\\EOF > out.sh\necho $(date)\nEOF'
  hd_allows "$v" "quoted <<- delimiter" $'cat <<-\'EOF\'\n\t`id`\n\tEOF'
  hd_allows "$v" "partly quoted delimiter" $'cat <<E"OF"\n`id` $(date)\nEOF'
  hd_allows "$v" "quoted commit message" $'git commit -F - <<\'EOF\'\nfix: run `ls`\nEOF'
  hd_allows "$v" "no substitution in the body" $'cat <<EOF > a.txt\nplain $HOME ${USER} text\nEOF'
  hd_allows "$v" "an escaped backtick" $'cat <<EOF\nrun \\`ls\\` by hand\nEOF'
  hd_allows "$v" "an escaped \$(" $'cat <<EOF\nwrite \\$(date) literally\nEOF'
  hd_allows "$v" "a here-string is not a heredoc" 'cat <<< "$(date)" > f.txt'
  hd_allows "$v" "substitution only after the terminator" $'cat <<EOF > a.txt\nplain\nEOF\necho $(date)'
  hd_allows "$v" "substitution on the operator line" $'cat <<EOF > "$(mktemp)"\nplain\nEOF'
  # Fail open on input it cannot read.
  ERR="$(printf 'not json' | python3 "$TEMPLATE_ROOT/$v/.claude/hooks/command-guard.py" 2>&1)"
  RC=$?
  [ "$RC" -eq 0 ] && pass "$v: fails open on bad input" || fail "$v: fails open on bad input (rc=$RC)"
  ERR="$(printf '{"tool_name":"Edit","tool_input":{}}' | python3 "$TEMPLATE_ROOT/$v/.claude/hooks/command-guard.py" 2>&1)"
  RC=$?
  [ "$RC" -eq 0 ] && pass "$v: ignores other tools" || fail "$v: ignores other tools (rc=$RC)"
  # Registered in settings.json as a PreToolUse hook on Bash.
  grep -q 'command-guard.py' "$TEMPLATE_ROOT/$v/.claude/settings.json" && grep -q '"PreToolUse"' "$TEMPLATE_ROOT/$v/.claude/settings.json" \
    && pass "$v: registered in settings.json" || fail "$v: registered in settings.json"
done

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (test_command_guard.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (test_command_guard.sh)"
  exit 1
fi
