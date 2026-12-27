#!/usr/bin/env bash
#
# gate.sh - the one verification gate, run identically by the pre-commit hook, locally, and in CI.
#
# Steps, in order (rule 17, "The verification gate"):
#   shell      the repository's own shell scripts: bash -n always; shellcheck and shfmt -d when
#              installed (*.sh files and the git hooks, tracked or untracked but not ignored;
#              with --staged, the staged ones). It prints how many files it read.
#   format     the project's format CHECK (never a rewrite)       } commands from tools/gate.conf,
#   lint       the project's linter                                } named in CODE_STYLE.md
#   types      the project's type checker                         }
#   multiarch  the build target check (rule 26), for example ./tools/multiarch-check.sh
#   tests      the task's targeted tests                 (--tests or --full)
#   self-tests every tracked *.test.sh under tools/, .githooks/ and .claude/hooks/
#                                                        (--tests or --full)
#   guard-pack the enumerating guard tests              (--full)
#   full-suite the whole test suite                     (--full)
#
# tools/gate.conf holds one `<step>: <command line>` per line (# comments allowed). A step with no
# line is reported "SKIPPED <step> (not configured)"; a step whose command is not installed is
# reported "SKIPPED <step> (<command> not installed)". A skip is never a pass: it is printed, so
# the reader knows what did not run, and a step skipped for a MISSING TOOL (a step command, or the
# shell step's own linters) makes the run incomplete. Every configured step runs even after one
# fails, so one run shows every failure.
#
# Usage:  ./tools/gate.sh [--tests | --full] [--staged]
#   --staged  limit the shell step to staged files (what the pre-commit hook uses)
#
# It gates the folder that holds tools/ (normally the repository root), whatever the working
# directory: a hook, a contract check or a person may call it by path from elsewhere. It needs only
# bash and git itself, so with every other tool missing it still finds and reports each configured
# step and the run is incomplete, never a pass that read nothing.
#
# Exit status (the checker contract): 0 every step that ran passed, 1 a step failed, 2 could not
# run (bad usage, not a git repository), 3 incomplete - no step failed, but one was skipped for a
# missing tool. A finding outranks incomplete. The verdict is printed last; the pre-commit hook
# refuses on 3 and CI fails on it.

set -uo pipefail

LEVEL=commit
STAGED=0
for a in "$@"; do
  case "$a" in
    --tests) LEVEL=tests ;;
    --full) LEVEL=full ;;
    --staged) STAGED=1 ;;
    -h | --help)
      sed -n '2,/^# refuses on 3/p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      printf 'gate: unknown option: %s\n' "$a" >&2
      printf 'VERDICT: could not check\n'
      exit 2
      ;;
  esac
done

case "${BASH_SOURCE[0]}" in
  */*) HERE="${BASH_SOURCE[0]%/*}" ;;
  *) HERE=. ;;
esac
ROOT="$(cd "$HERE/.." && pwd)" && git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1 || {
  printf 'gate: not inside a git repository\n' >&2
  printf 'VERDICT: could not check\n'
  exit 2
}
cd "$ROOT" || exit 2
CONF="tools/gate.conf"
BASH_BIN="${BASH:-bash}" # the running shell: bash -n works even with bash off PATH

STATUS=0
INCOMPLETE=0
ok() { printf 'ok %s\n' "$1"; }
bad() {
  printf 'FAIL %s\n' "$1"
  STATUS=1
}
skip() { printf 'SKIPPED %s\n' "$1"; }
missing() { # a skip for a missing tool: the run cannot be verified
  skip "$1"
  INCOMPLETE=1
}

# conf_cmd <step>: the configured command line for a step, or empty (shell builtins only).
conf_cmd() {
  local line
  [ -f "$CONF" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      "$1":*)
        line="${line#"$1":}"
        printf '%s\n' "${line#"${line%%[![:space:]]*}"}"
        return 0
        ;;
    esac
  done <"$CONF"
}

# shell_only: keep the lines naming a shell file - *.sh, or a git hook (.githooks/<name>, no dot).
shell_only() {
  local f
  while IFS= read -r f; do
    case "$f" in
      *.sh) printf '%s\n' "$f" ;;
      .githooks/*/* | .githooks/*.*) ;;
      .githooks/?*) printf '%s\n' "$f" ;;
    esac
  done
}

# first_word <command line>: its own word, past any VAR=value settings, read as sh reads it: quotes, an
# escape, and a $( ) or a group hold their spaces.
first_word() {
  local s="$1" word="" quote="" depth=0 c i
  for ((i = 0; i < ${#s}; i++)); do
    c="${s:i:1}"
    if [ "$c" = "\\" ] && [ "$quote" != "'" ]; then
      word="$word${s:i:2}"
      i=$((i + 1))
      continue
    fi
    case "$quote$c" in
      "''" | '""') quote="" ;;
      [\'\"]?) ;;
      \' | \") quote="$c" ;;
      "(") depth=$((depth + 1)) ;;
      ")") depth=$((depth - 1)) ;;
      [[:blank:]])
        if [ "$depth" -eq 0 ]; then
          case "$word" in "" | [A-Za-z_]*=*) word="" && continue ;; *) break ;; esac
        fi
        ;;
    esac
    word="$word$c"
  done
  case "$word" in [A-Za-z_]*=*) ;; *) printf '%s\n' "$word" ;; esac
}

# run_step <step>: run the configured command for a step, reporting ok, FAIL or SKIPPED.
run_step() {
  local step="$1" cmd first rc
  cmd="$(conf_cmd "$step")"
  if [ -z "$cmd" ]; then
    skip "$step (not configured)"
    return
  fi
  first="$(first_word "$cmd")"
  # A comment, or settings alone: sh would run nothing, and answer 0.
  case "$first" in
    "" | "#"*)
      skip "$step (not configured)"
      return
      ;;
  esac
  # A plain name is looked for first. Anything else, a group say, is run: sh answers 127 for a command
  # it cannot find.
  case "$first" in
    *[!A-Za-z0-9_./+-]*) ;;
    *)
      if ! command -v "$first" >/dev/null 2>&1; then
        missing "$step ($first not installed)"
        return
      fi
      ;;
  esac
  sh -c "$cmd"
  rc=$?
  case "$rc" in
    0) ok "$step" ;;
    127) missing "$step (a command it runs is not installed: $cmd)" ;;
    *) bad "$step (exit $rc: $cmd)" ;;
  esac
}

# ---- shell: the repository's own scripts ----
# Untracked, non-ignored files are read too: a new script is untracked until it is staged, and
# that is when its author runs the gate, so a list of tracked files alone would pass a file it never
# read. An ignored file is not this repository's code.
if [ "$STAGED" -eq 1 ]; then
  SHELL_FILES="$(git -c core.quotepath=off diff --cached --name-only --relative \
    --diff-filter=ACMRT | shell_only)"
else
  SHELL_FILES="$({
    git -c core.quotepath=off ls-files
    git -c core.quotepath=off ls-files --others --exclude-standard
  } | shell_only)"
fi
shell_fail=0
shell_read=0
while IFS= read -r f; do
  [ -z "$f" ] || [ ! -f "$f" ] && continue
  shell_read=$((shell_read + 1))
  if ! "$BASH_BIN" -n "$f" 2>/dev/null; then
    printf '        bash -n: %s\n' "$f"
    shell_fail=1
  fi
done <<EOF
$SHELL_FILES
EOF
for t in shellcheck shfmt; do
  [ -z "$SHELL_FILES" ] && break
  if ! command -v "$t" >/dev/null 2>&1; then
    missing "shell: $t (not installed)"
    continue
  fi
  while IFS= read -r f; do
    [ -z "$f" ] || [ ! -f "$f" ] && continue
    case "$t" in
      shellcheck) shellcheck "$f" >/dev/null 2>&1 || {
        printf '        shellcheck: %s\n' "$f"
        shell_fail=1
      } ;;
      shfmt) [ -z "$(shfmt -d "$f" 2>&1)" ] || {
        printf '        shfmt -d: %s\n' "$f"
        shell_fail=1
      } ;;
    esac
  done <<EOF
$SHELL_FILES
EOF
done
if [ "$shell_read" -eq 1 ]; then shell_count="1 file"; else shell_count="$shell_read files"; fi
if [ "$shell_fail" -eq 1 ]; then bad "shell ($shell_count)"; else ok "shell ($shell_count)"; fi

# ---- project steps ----
run_step format
run_step lint
run_step types
run_step multiarch

if [ "$LEVEL" = tests ] || [ "$LEVEL" = full ]; then
  run_step tests
  self_fail=0
  for t in $(git ls-files 'tools/*.test.sh' '.githooks/*.test.sh' '.claude/hooks/*.test.sh' 2>/dev/null); do
    "$BASH_BIN" "$t" >/dev/null 2>&1 || {
      printf '        self-test failed: %s\n' "$t"
      self_fail=1
    }
  done
  if [ "$self_fail" -eq 1 ]; then bad "self-tests"; else ok "self-tests"; fi
fi
if [ "$LEVEL" = full ]; then
  run_step guard-pack
  run_step full-suite
fi

if [ "$STATUS" -ne 0 ]; then
  printf 'VERDICT: finding\n'
elif [ "$INCOMPLETE" -eq 1 ]; then
  printf 'VERDICT: incomplete\n'
  STATUS=3
else
  printf 'VERDICT: verified\n'
fi
exit "$STATUS"
