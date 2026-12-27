#!/usr/bin/env python3
"""command-guard.py - agent PreToolUse hook that blocks whole-tree git commands and unsafe heredocs.

These commands act on the whole working tree or the whole repository, so they discard or sweep up
work that is not the caller's: uncommitted edits by the user, another session's files, or another
product's checkout. The rules forbid them (rule 06; rule 09 where several sessions share a tree);
this hook makes the rule mechanical for an agent harness that runs it.

Blocked:
  git stash (any form but list, show)  the stash is shared by every worktree of the repository;
                                       listing or showing it only reads it
  git reset --hard                     discards every uncommitted change
  git checkout [--] .  / restore .     discards every uncommitted change in the tree
  git clean -f...                      deletes untracked files (a dry run with -n alone is allowed)
  git add -A / --all / .               stages the whole tree, including other people's work;
                                       `git add -A -- <paths>` records the deletion of named paths
                                       too, and is allowed
  git commit -a / -am                  commits every modified tracked file
  git submodule update without -- <path>   moves every product to its recorded gitlink
  a dangerous heredoc                  an UNQUOTED delimiter (<<EOF, <<-EOF) whose body holds an
                                       unescaped backtick or $(, wherever the heredoc goes: a file,
                                       a pipe, `git commit -F -`. The shell runs each substitution
                                       before the command reads the text, so the command runs and
                                       its output replaces the text. Quote the delimiter (<<'EOF')
                                       to keep the text as it stands, or escape it (\\` or \\$().
                                       $VAR alone is allowed: expanding a variable runs nothing.

The body of a heredoc is text for the program that reads it, so a document or a commit message may
name any of these commands. When a shell reads it, the body is commands and is checked like the rest.

Protocol: the tool call arrives as JSON on stdin. Exit 2 blocks the call and the reason on stderr
is shown to the agent; exit 0 allows it. The guard FAILS OPEN: input it cannot read, or a command
it cannot tokenise, is allowed, so a guard defect never stops work - the rules still apply.
"""

import json
import posixpath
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


REDIRECTION = re.compile(r"^(?:\d*|&)[<>]")
# The working directory or the top of the tree, however a command spells it.
HERE = re.compile(r"^\$(?:PWD|\{PWD\}|\((?:pwd|git rev-parse --show-(?:toplevel|cdup))\))")


def paths_after_dashes(args):
    """The words after `--`, without redirections; empty when there is no `--`."""
    words = args[args.index("--") + 1:] if "--" in args else []
    return [a for a in words if a != "&" and not REDIRECTION.match(a)]


def is_whole_tree(path):
    """True when one pathspec names the whole tree, or a folder above here."""
    path = HERE.sub(".", path)
    path = re.sub(r"^:(?:/|\([^)]*\))", "", path) or "."
    path = posixpath.normpath(path)
    return path in (".", "*", "**", "**/*") or set(path.split("/")) == {".."}


def whole_tree_paths(args):
    """True when the pathspec part of args takes in the whole tree."""
    paths = paths_after_dashes(args) if "--" in args else [a for a in args if not a.startswith("-")]
    named = [p for p in paths if not re.match(r":(?:[!^]|\([^)]*exclude)", p)]
    # Only exclusions: everything else is meant.
    return any(is_whole_tree(p) for p in named) or (bool(paths) and not named)


def reason_for(args):
    if not args:
        return None
    sub, rest = args[0], args[1:]
    if sub == "stash" and rest[:1] not in (["list"], ["show"]):
        return ("git stash is shared by every worktree; commit, or discard by path "
                "(git stash list and git stash show only read it, and are allowed)")
    if sub == "reset" and "--hard" in rest:
        return "git reset --hard discards every uncommitted change; restore by path instead"
    if sub in ("checkout", "restore") and whole_tree_paths(rest):
        return f"git {sub} on the whole tree discards work that may not be yours; name the paths"
    if sub == "clean":
        flags = "".join(a.lstrip("-") for a in rest if a.startswith("-") and not a.startswith("--"))
        if "f" in flags or "--force" in rest:
            return "git clean deletes untracked files, including other people's; remove by path"
    everything = ("-A" in rest or "--all" in rest) and not paths_after_dashes(rest)
    if sub == "add" and (everything or whole_tree_paths(rest)):
        return ("git add of the whole tree stages work that may not be yours; name the paths "
                "(git add -- <paths>, or git add -A -- <paths> to record a deletion)")
    if sub == "commit":
        for a in rest:
            if a == "--all" or (a.startswith("-") and not a.startswith("--") and "a" in a[1:]
                                and not a.startswith("-m")):
                return "git commit -a commits every modified file; commit by pathspec: git commit -- <paths>"
    if sub == "submodule" and rest[:1] == ["update"] and not paths_after_dashes(rest):
        return "a whole-tree submodule update detaches every product; use git submodule update --init -- <product>"
    return None


# A heredoc operator: << or <<-, then the delimiter word, which may be quoted in whole or in part
# ('EOF', "EOF", \EOF, E"OF"), and starts with a letter, _ or a quote. <<< (a here-string) is not
# one. Group 1 is the dash, group 2 the word.
_PART = r"""'[^'\n]*'|"[^"\n]*"|\\."""
HEREDOC = re.compile(
    r"(?<!<)<<(?!<)(-?)[ \t]*((?:[A-Za-z_]|%s)(?:[A-Za-z0-9_]|%s)*)" % (_PART, _PART))


def runs_a_substitution(text):
    """True when text, read as an unquoted heredoc body, holds an unescaped backtick or $(."""
    i = 0
    while i < len(text):
        ch = text[i]
        if ch == "\\":
            i += 2  # the backslash escapes the next character: \` and \$( are text
            continue
        if ch == "`" or (ch == "$" and text[i + 1:i + 2] == "("):
            return True
        i += 1
    return False


# A shell named on the command of the operator: it reads the heredoc, directly or through a pipe.
SHELL_WORD = re.compile(
    r"(?<![\w.-])(?:ba|da|k|z)?sh(?![\w.-])|\$\{?SHELL\b|(?<!\S)(?:source|eval|\.)(?=\s)")


def heredoc_operators(line, state):
    """The heredoc operators of one line, skipping what only looks like one: a `<<` in quotes, in a
    comment, or a shift in arithmetic. `state` is the stack of what is open, carried between lines.
    """
    found = []
    i = 0
    while i < len(line):
        ch, top = line[i], state[-1] if state else ""
        if top == "'":
            if ch == "'":
                state.pop()
        elif ch == "\\":
            i += 1  # the next character is text
        elif top == "$'":
            if ch == "'":
                state.pop()
        elif line.startswith("$((", i) or (top not in ('"', "((") and line.startswith("((", i)):
            state.append("((")
            i += 2 if ch == "$" else 1
        elif line.startswith("$(", i):
            state.append("(")
            i += 1
        elif top == "((":
            if ch == "(":
                state.append("(in((")
            elif line.startswith("))", i):
                state.pop()
                i += 1
        elif top == "(in((":
            if ch == ")":
                state.pop()
        elif ch == "`":
            if top == "`":
                state.pop()
            else:
                state.append("`")
        elif top == '"':
            if ch == '"':
                state.pop()
        elif line.startswith("$'", i):
            state.append("$'")
            i += 1
        elif ch in "'\"(":
            state.append(ch)
        elif ch == ")":
            if top == "(":
                state.pop()
        elif ch == "#" and (i == 0 or line[i - 1] in " \t;&|("):
            break
        else:
            op = HEREDOC.match(line, i)
            if op:
                found.append(op)
                i = op.end() - 1
        i += 1
    return found


def read_heredocs(command):
    """Return (delimiter, command text).

    The delimiter is that of the first unquoted heredoc whose body runs a substitution, or None. The
    text is the command without the heredoc bodies that no shell reads. A heredoc whose end is never
    found hides nothing: its lines stay commands.
    """
    lines = command.split("\n")
    kept = []
    found = None
    state = []
    joined = ""  # the lines before this one that end in a backslash: the same command
    i = 0
    while i < len(lines):
        line = lines[i]
        ops = heredoc_operators(line, state)
        whole = joined + line
        joined = whole[:-1] + " " if line.endswith("\\") else ""
        kept.append(line)
        i += 1
        bodies = []
        for op in ops:
            strip_tabs, word = op.group(1), op.group(2)
            quoted = any(c in word for c in "'\"\\")
            delim = re.sub(r"""['"\\]""", "", word)
            ends = i
            while ends < len(lines):
                text = lines[ends].lstrip("\t") if strip_tabs else lines[ends]
                if text.rstrip("\r") == delim:
                    break
                ends += 1
            body = lines[i:ends]
            if found is None and not quoted and runs_a_substitution("\n".join(body)):
                found = delim
            if ends == len(lines):
                break
            bodies.extend(body)
            i = ends + 1
        # `cat <<EOF |`, the body, then the shell on the line after it.
        reader = whole + (" " + lines[i] if whole.rstrip().endswith("|") and i < len(lines) else "")
        if SHELL_WORD.search(reader):
            kept.extend(bodies)
    return found, "\n".join(kept)


def main():
    try:
        call = json.load(sys.stdin)
        if call.get("tool_name") != "Bash":
            return 0
        command = call.get("tool_input", {}).get("command", "")
    except Exception:  # fail open: unreadable input is allowed
        return 0
    try:
        delim, command = read_heredocs(command)
    except Exception:  # fail open on a command this parser cannot read
        delim = None
    if delim:
        sys.stderr.write(
            f"command-guard: blocked an unquoted heredoc (<<{delim}) whose body holds a "
            f"backtick or $(: the shell runs the substitution before the command reads the text. "
            f"Quote the delimiter: <<'{delim}', or escape it as \\` or \\$(.\n")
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
