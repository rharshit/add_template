#!/usr/bin/env bash
#
# check-hook-timeouts.sh - check the agent harness settings: every hook timeout is in seconds,
# every hook command is rooted at the project directory, and every hook file it names exists.
#
# What:  reads .claude/settings.json and, when present, .claude/settings.local.json under the
#        project root. For each hook it checks three things:
#          1. "timeout", when given, is a number of SECONDS above 0 and at most 600. A larger
#             value is almost certainly milliseconds written in a seconds field.
#          2. a command that names a file in the project names it through ${CLAUDE_PROJECT_DIR}
#             (or "$CLAUDE_PROJECT_DIR", or ${CLAUDE_PROJECT_DIR:-...}). A relative path, or one
#             built on $PWD, works only when the session's working directory is the project root.
#          3. the file named after ${CLAUDE_PROJECT_DIR} exists, so a renamed or deleted hook
#             fails here and not silently in every session.
# Why:   a hook timeout in milliseconds lets a hung hook hold a session for hours, and a hook
#        that cannot be found never runs; neither shows until the day it matters. Run it from
#        pre-commit when a settings file is staged.
#
# Usage:
#   tools/check-hook-timeouts.sh [<project-root>]   default: the folder above this script
#   tools/check-hook-timeouts.sh -h | --help
#
# Needs python3 to read JSON; tool-check.conf lists it as mandatory, since the command guard
# needs it too. Without it the checker says it could not check.
#
# Exit codes: 0 every hook passes, 1 a finding (each one is named, file and event), 2 could not
#             check: bad usage, no python3, no settings file, a file that is not JSON, or no
#             hooks at all. A finding outranks an unreadable file.
# The last line is VERDICT: verified | finding | could not check.

set -uo pipefail

MAX_SECONDS=600

usage() {
  cat <<'U'
Usage: check-hook-timeouts.sh [<project-root>]
  Checks .claude/settings.json and .claude/settings.local.json under the root (default: the
  folder above this script): timeouts in seconds (0 < t <= 600), hook commands rooted at
  ${CLAUDE_PROJECT_DIR}, and every hook file they name present.
Exit: 0 verified, 1 a finding, 2 could not check.
U
}

could_not_check() {
  echo "check-hook-timeouts: $1" >&2
  echo "VERDICT: could not check"
  exit 2
}

case "${1:-}" in
  -h | --help)
    usage
    exit 0
    ;;
esac
[ $# -le 1 ] || could_not_check "takes at most one argument, the project root (see --help)"
if [ $# -eq 1 ]; then
  ROOT="$1"
else
  ROOT="$(dirname "${BASH_SOURCE[0]}")/.."
fi
[ -d "$ROOT" ] || could_not_check "not a directory: $ROOT"
ROOT="$(cd "$ROOT" && pwd)"

command -v python3 >/dev/null 2>&1 \
  || could_not_check "python3 is not installed, so the settings could not be read"

python3 - "$ROOT" "$MAX_SECONDS" <<'PY'
import json
import os
import re
import shlex
import sys

root, limit = sys.argv[1], int(sys.argv[2])
PROJECT_DIR = re.compile(r"\$\{?CLAUDE_PROJECT_DIR(?![A-Za-z0-9_])(?::?-[^}]*)?\}?")
findings, unreadable, files, hooks_read = [], [], 0, 0


def words(command):
    """The command's words, with redirection and control operators split off."""
    try:
        lexer = shlex.shlex(command, posix=True, punctuation_chars=True)
        lexer.whitespace_split = True
        return list(lexer)
    except ValueError:
        return command.split()


def path_problems(command):
    """Yield one message per word that names a project file badly."""
    for word in words(command):
        match = PROJECT_DIR.search(word)
        if match:
            rest = word[match.end():]
            if rest.startswith("/") and not re.search(r"[$*?\[]", rest):
                if not os.path.exists(os.path.join(root, rest.lstrip("/"))):
                    yield "names %s, which does not exist" % rest.lstrip("/")
            continue
        if re.match(r"\$\{?PWD\b", word):
            yield "names %s, built on $PWD; use ${CLAUDE_PROJECT_DIR} instead" % word
        elif "/" in word and not word.startswith(("/", "$", "~", "-")) and "://" not in word:
            yield ("names %s relative to the working directory; root it at "
                   "\"${CLAUDE_PROJECT_DIR}\"/%s" % (word, re.sub(r"^(\./)+", "", word)))


def timeout_problem(value):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return "timeout %s is not a number of seconds" % json.dumps(value)
    if value <= 0:
        return "timeout %s is not above 0 seconds" % value
    if value > limit:
        return ("timeout %s exceeds %d seconds (milliseconds written in a seconds field?)"
                % (value, limit))
    return None


for rel in (".claude/settings.json", ".claude/settings.local.json"):
    path = os.path.join(root, rel)
    if not os.path.exists(path):
        continue
    files += 1
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
    except (OSError, ValueError) as exc:
        unreadable.append("%s: not readable as JSON: %s" % (rel, exc))
        continue
    hooks = data.get("hooks") if isinstance(data, dict) else None
    if hooks is None:
        continue
    if not isinstance(hooks, dict):
        findings.append("%s: \"hooks\" is not an object" % rel)
        continue
    for event, groups in hooks.items():
        for group in groups if isinstance(groups, list) else [groups]:
            entries = group.get("hooks") if isinstance(group, dict) else None
            if not isinstance(entries, list):
                findings.append("%s: %s: a matcher group has no \"hooks\" list" % (rel, event))
                continue
            for hook in entries:
                hooks_read += 1
                if not isinstance(hook, dict):
                    findings.append("%s: %s: a hook is not an object" % (rel, event))
                    continue
                if "timeout" in hook:
                    problem = timeout_problem(hook["timeout"])
                    if problem:
                        findings.append("%s: %s hook: %s" % (rel, event, problem))
                command = hook.get("command")
                if hook.get("type") == "command" and isinstance(command, str):
                    for problem in path_problems(command):
                        findings.append("%s: %s hook `%s` %s" % (rel, event, command, problem))

for line in findings + unreadable:
    print(line)
if findings:
    print("check-hook-timeouts: %d finding(s) in %d hook(s)" % (len(findings), hooks_read))
    print("VERDICT: finding")
    sys.exit(1)
if files == 0:
    print("check-hook-timeouts: no .claude/settings.json or settings.local.json under %s" % root)
    print("VERDICT: could not check")
    sys.exit(2)
if unreadable:
    print("check-hook-timeouts: %d settings file(s) could not be read" % len(unreadable))
    print("VERDICT: could not check")
    sys.exit(2)
if hooks_read == 0:
    print("check-hook-timeouts: the settings define no hooks - nothing was checked")
    print("VERDICT: could not check")
    sys.exit(2)
print("check-hook-timeouts: %d hook(s) in %d file(s) checked: timeouts in seconds, paths "
      "rooted, hook files present" % (hooks_read, files))
print("VERDICT: verified")
PY
