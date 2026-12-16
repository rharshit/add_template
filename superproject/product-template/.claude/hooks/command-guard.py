#!/usr/bin/env python3
"""command-guard.py - agent PreToolUse hook that blocks whole-tree git commands and unsafe heredocs.

These commands act on the whole working tree or the whole repository, so they discard or sweep up
work that is not the caller's: uncommitted edits by the user, another session's files, or another
product's checkout. The rules forbid them (rule 06; rule 09 where several sessions share a tree);
this hook makes the rule mechanical for an agent harness that runs it.

Blocked:
  git stash (any form)                 the stash is shared by every worktree of the repository
  git reset --hard                     discards every uncommitted change
  git checkout [--] .  / restore .     discards every uncommitted change in the tree
  git clean -f...                      deletes untracked files (a dry run with -n alone is allowed)
  git add -A / --all / .               stages the whole tree, including other people's work
  git commit -a / -am                  commits every modified tracked file
  git submodule update without -- <path>   moves every product to its recorded gitlink
  a dangerous heredoc                  an UNQUOTED delimiter (<<EOF, <<-EOF) whose body holds a
                                       backtick or $( while the heredoc's output is redirected to a
                                       file (> f, >> f, tee f). The shell runs each substitution as
                                       it writes, so the file receives the command's output instead
                                       of the text, and the command runs. Quote the delimiter
                                       (<<'EOF') to write the text as it stands. $VAR alone is
                                       allowed: expanding a variable runs nothing.

Protocol: the tool call arrives as JSON on stdin. Exit 2 blocks the call and the reason on stderr
is shown to the agent; exit 0 allows it. The guard FAILS OPEN: input it cannot read, or a command
it cannot tokenise, is allowed, so a guard defect never stops work - the rules still apply.
"""

import json
import re
import shlex
import sys

SEPARATORS = re.compile(r"(?:&&|\|\||;|\||\n)")
ENV_ASSIGN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
# git options that take a separate value before the subcommand
GIT_OPTS_WITH_VALUE = {"-C", "-c", "--git-dir", "--work-tree", "--namespace"}


def git_args(tokens):
    """Return the arguments after `git [global options]`, or None if this is not a git call."""
    i = 0
    while i < len(tokens) and ENV_ASSIGN.match(tokens[i]):
        i += 1
    if i >= len(tokens) or tokens[i] not in ("git", "/usr/bin/git"):
        return None
    i += 1
    while i < len(tokens) and tokens[i].startswith("-"):
        i += 2 if tokens[i] in GIT_OPTS_WITH_VALUE else 1
    return tokens[i:]


def whole_tree_paths(args):
    """True when the pathspec part of args is exactly the whole tree ('.' or ':/')."""
    paths = args[args.index("--") + 1:] if "--" in args else [a for a in args if not a.startswith("-")]
    return any(p in (".", "./", ":/", "*") for p in paths)


def reason_for(args):
    if not args:
        return None
    sub, rest = args[0], args[1:]
    if sub == "stash":
        return "git stash is shared by every worktree; commit, or discard by path"
    if sub == "reset" and "--hard" in rest:
        return "git reset --hard discards every uncommitted change; restore by path instead"
    if sub in ("checkout", "restore") and whole_tree_paths(rest):
        return f"git {sub} on the whole tree discards work that may not be yours; name the paths"
    if sub == "clean":
        flags = "".join(a.lstrip("-") for a in rest if a.startswith("-") and not a.startswith("--"))
        if "f" in flags or "--force" in rest:
            return "git clean deletes untracked files, including other people's; remove by path"
    if sub == "add" and ("-A" in rest or "--all" in rest or whole_tree_paths(rest)):
        return "git add of the whole tree stages work that may not be yours; name the paths"
    if sub == "commit":
        for a in rest:
            if a == "--all" or (a.startswith("-") and not a.startswith("--") and "a" in a[1:]
                                and not a.startswith("-m")):
                return "git commit -a commits every modified file; commit by pathspec: git commit -- <paths>"
    if sub == "submodule" and rest[:1] == ["update"] and "--" not in rest:
        return "a whole-tree submodule update detaches every product; use git submodule update --init -- <product>"
    return None


# A heredoc operator: << or <<-, then the delimiter, possibly quoted. <<< (a here-string) is not one.
HEREDOC = re.compile(r"(?<!<)<<(?!<)(-?)\s*(\\?)(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\3")
# An output redirection to a file: >, >>, n>, &> - but not >&n (a descriptor) and not /dev/null.
FILE_REDIRECT = re.compile(r"(?:^|[^<>&0-9])(?:[0-9]?>>?|&>>?)\s*(?!&)(?!/dev/null\b)[^\s|;&<>]+")
TEE_TO_FILE = re.compile(r"\btee\b(?:\s+-[A-Za-z]+)*\s+(?!/dev/null\b)[^\s|;&<>-][^\s|;&<>]*")


def dangerous_heredoc(command):
    """Return the delimiter of the first heredoc that writes a substitution to a file, or None."""
    lines = command.split("\n")
    i = 0
    while i < len(lines):
        line = lines[i]
        i += 1
        ops = list(HEREDOC.finditer(line))
        if not ops:
            continue
        rest = HEREDOC.sub(" ", line)
        to_file = bool(FILE_REDIRECT.search(rest) or TEE_TO_FILE.search(rest))
        for op in ops:
            strip_tabs, backslash, quote, delim = op.group(1), op.group(2), op.group(3), op.group(4)
            body = []
            while i < len(lines):
                text = lines[i].lstrip("\t") if strip_tabs else lines[i]
                i += 1
                if text == delim:
                    break
                body.append(text)
            if backslash or quote or not to_file:
                continue
            joined = "\n".join(body)
            if "`" in joined or "$(" in joined:
                return delim
    return None


def main():
    try:
        call = json.load(sys.stdin)
        if call.get("tool_name") != "Bash":
            return 0
        command = call.get("tool_input", {}).get("command", "")
    except Exception:  # fail open: unreadable input is allowed
        return 0
    try:
        delim = dangerous_heredoc(command)
    except Exception:  # fail open on a command this parser cannot read
        delim = None
    if delim:
        sys.stderr.write(
            f"command-guard: blocked an unquoted heredoc (<<{delim}) that writes a backtick or $( to a "
            f"file: the shell runs the substitution and the file gets its output, not the text. "
            f"Quote the delimiter: <<'{delim}'.\n")
        return 2
    for segment in SEPARATORS.split(command):
        segment = segment.strip()
        if not segment:
            continue
        try:
            tokens = shlex.split(segment)
        except ValueError:  # fail open on a segment we cannot tokenise
            continue
        args = git_args(tokens)
        if args is None:
            continue
        reason = reason_for(args)
        if reason:
            sys.stderr.write(f"command-guard: blocked `{segment}`: {reason}.\n")
            return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
