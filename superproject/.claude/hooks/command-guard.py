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
  git add -A / --all / -u / .          stages the whole tree, including other people's work;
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

The command is read the way bash reads it: quotes, comments, continued lines, substitutions, groups
and heredocs, and the text given to a shell with -c or to eval. Known limits: a command built at run
time (a variable that holds "stash", an alias, a script file, text that echo pipes to a shell) is not
seen.

Protocol: the tool call arrives as JSON on stdin. Exit 2 blocks the call and the reason on stderr
is shown to the agent; exit 0 allows it. The guard FAILS OPEN: input it cannot read, or a command
it cannot tokenise, is allowed, so a guard defect never stops work - the rules still apply.
"""

import json
import posixpath
import re
import shlex
import sys

ENV_ASSIGN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
# git options that take a separate value before the subcommand
GIT_OPTS_WITH_VALUE = {"-C", "-c", "--git-dir", "--work-tree", "--namespace"}


# Words that may stand before a command and leave it the one that runs.
BEFORE = {"then", "do", "else", "elif", "if", "while", "until", "!", "time", "command", "builtin",
          "exec", "sudo", "env", "nohup", "nice", "timeout"}
# What may follow a wrapper before the command: its options, their values, a number.
WRAPPER_VALUE = {"-u", "-n", "-g", "-k", "-s", "-C"}


def own_words(tokens):
    """The tokens from the command itself on, past settings, keywords and wrappers with their options."""
    i = 0
    wrapped = False
    while i < len(tokens):
        if tokens[i] in BEFORE:
            wrapped = True
        elif wrapped and tokens[i] in WRAPPER_VALUE and tokens[i + 1:i + 2] not in (["git"], []):
            i += 1
        elif not (ENV_ASSIGN.match(tokens[i])
                  or (wrapped and re.match(r"-|\d+(?:\.\d+)?[smhd]?$", tokens[i]))):
            break
        i += 1
    return tokens[i:]


def git_args(tokens):
    """Return the arguments after `git [global options]`, or None if this is not a git call."""
    tokens = own_words(tokens)
    if not tokens or tokens[0] not in ("git", "/usr/bin/git"):
        return None
    i = 1
    while i < len(tokens) and tokens[i].startswith("-"):
        i += 2 if tokens[i] in GIT_OPTS_WITH_VALUE else 1
    return tokens[i:]


REDIRECTION = re.compile(r"^(?:\d*|&)[<>]")
# The working directory or the top of the tree, however a command spells it.
HERE = re.compile(r"^\$(?:PWD|\{PWD\}|\(\s*(?:pwd|git\s+rev-parse\s+--show-(?:toplevel|cdup))\s*\))")
# The reader puts this mark before an unquoted $: such a word may expand to nothing at all.
UNQUOTED = "\x01"


def paths_after_dashes(args):
    """The words after `--`, without redirections; empty when there is no `--`."""
    words = args[args.index("--") + 1:] if "--" in args else []
    return [a for a in words if a != "&" and not REDIRECTION.match(a)]


def is_whole_tree(path):
    """True when one pathspec names the whole tree, or a folder above here."""
    path = HERE.sub(".", path.replace(UNQUOTED, ""))
    path = re.sub(r"^:(?:/|\([^)]*\))", "", path) or "."
    path = posixpath.normpath(path)
    return path in (".", "*", "**", "**/*") or set(path.split("/")) == {".."}


def whole_tree_paths(args):
    """True when the pathspec part of args takes in the whole tree."""
    paths = paths_after_dashes(args) if "--" in args else [a for a in args if not a.startswith("-")]
    named = [p for p in paths if not re.match(r":(?:[!^]|\([^)]*exclude)", p)]
    # Only exclusions: everything else is meant.
    return any(is_whole_tree(p) for p in named) or (bool(paths) and not named)


def options(args):
    """The words before `--`."""
    return args[:args.index("--")] if "--" in args else args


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
    if sub == "add":
        flags = options(rest)
        everything = any(a == "--all" or re.match(r"-[a-zA-Z]*A", a) for a in flags)
        tracked = any(a == "--update" or re.match(r"-[a-zA-Z]*u", a) for a in flags)
        paths = paths_after_dashes(rest)
        if tracked and not everything and not paths:
            paths = [a for a in flags if not a.startswith("-") and a != "&" and not REDIRECTION.match(a)]
        if whole_tree_paths(rest) or (
                (everything or tracked) and all(p.startswith(UNQUOTED) for p in paths)):
            return ("git add of the whole tree stages work that may not be yours; name the paths "
                    "(git add -- <paths>, or git add -A -- <paths> to record a deletion)")
    if sub == "commit":
        for a in rest:
            if a == "--all" or (a.startswith("-") and not a.startswith("--") and "a" in a[1:]
                                and not a.startswith("-m")):
                return "git commit -a commits every modified file; commit by pathspec: git commit -- <paths>"
    if sub == "submodule" and rest[:1] == ["update"] and (
            not paths_after_dashes(rest) or whole_tree_paths(rest)):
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


SHELL = re.compile(r"^(?:/\S*/)?(?:ba|da|k|z)?sh$|^\x01?\$(?:SHELL|\{SHELL\})$")


class Command:
    """One member of a pipeline: a simple command or a group, with the heredocs it is given."""

    def __init__(self):
        self.runs = False  # it runs what it reads
        self.group = False
        self.bodies = []
        self.inside = []  # the pipelines in its group and its substitutions


class Frame:
    """A list of commands being read: the line itself, a group, or a substitution."""

    def __init__(self, kind, start):
        self.kind, self.start = kind, start
        self.text, self.command = "", Command()
        self.pipeline, self.pipelines = [], []
        self.after_pipe = False


def runs_stdin(command):
    return command.runs or (command.group and any(runs_stdin(c) for p in command.inside for c in p))


def bodies_run(pipelines, fed=False):
    """The heredoc bodies that a shell runs: its own, or those of a command it shares a pipeline with."""
    found = []
    for pipeline in pipelines:
        for command in pipeline:
            run = fed or command.runs or any(runs_stdin(c) for c in pipeline if c is not command)
            if run:
                found.extend(command.bodies)
            elif command.group and runs_stdin(command):  # { bash; } <<EOF
                found.extend(command.bodies)
            found.extend(bodies_run(command.inside, run))
    return found


def is_arithmetic(text, i):
    """True when the (( at i closes with )): otherwise it is a group that opens a group."""
    depth = 0
    for at in range(i, len(text)):
        if text[at] == "(":
            depth += 1
        elif text[at] == ")":
            depth -= 1
            if depth == 1:
                return text[at + 1:at + 2] == ")"
    return True


class Reader:
    """Reads a command line as bash does, up to what the guard needs to know.

    commands   every simple command: those in groups, in substitutions and in what a shell reads too
    unsafe     the delimiter of the first unquoted heredoc whose body runs a substitution, or None
    """

    def __init__(self, text):
        self.text = text
        self.commands = []
        self.unsafe = None
        self.quotes = []  # what is open inside the current frame: ' " $' (( and a ( within ((
        self.outer = []  # the frames around the current one, each with its quotes
        self.frame = Frame("", 0)
        self.pending = []  # (operator, command) of the heredocs whose bodies start after this line
        self.endless = set()  # the delimiters no line closes from here on
        self.read()
        for body in bodies_run(self.frame.pipelines):
            self.read_script(body)

    def read_script(self, text):
        inner = Reader(text)
        self.commands.extend(inner.commands)
        self.unsafe = self.unsafe or inner.unsafe

    def end_command(self):
        frame = self.frame
        text, command = frame.text.strip(), frame.command
        if text:
            self.commands.append(text)
            command.runs = reads_commands(text)
            if command.runs:
                for script in scripts_in(text):
                    self.read_script(script)
        if text or command.inside or command.group or any(c is command for _, c in self.pending):
            frame.pipeline.append(command)
            frame.after_pipe = False
        frame.text, frame.command = "", Command()

    def end_pipeline(self):
        self.end_command()
        if self.frame.pipeline:
            self.frame.pipelines.append(self.frame.pipeline)
        self.frame.pipeline = []
        self.frame.after_pipe = False

    def open(self, kind, start):
        self.outer.append((self.frame, self.quotes))
        self.frame, self.quotes = Frame(kind, start), []

    def close(self, end):
        """Close a group or a substitution. A substitution stays one word of the command around it."""
        self.end_pipeline()
        inner = self.frame
        self.frame, self.quotes = self.outer.pop()
        self.frame.command.inside.extend(inner.pipelines)
        if inner.kind in "({":
            self.frame.command.group = True
        else:
            self.frame.text += "$(" + re.sub(r"[\s'\"\\]+", "\x02", self.text[inner.start:end]) + ")"

    def take_bodies(self, i):
        """Read the bodies of the pending heredocs from i, the start of a line; return where they end."""
        for op, command in self.pending:
            delim = re.sub(r"""['"\\]""", "", op.group(2))
            if (delim, op.group(1)) in self.endless:
                break
            at, body, closed = i, [], False
            while at < len(self.text) and not closed:
                end = self.text.find("\n", at)
                end = len(self.text) if end < 0 else end
                line = self.text[at:end]
                at = end + 1
                closed = (line.lstrip("\t") if op.group(1) else line).rstrip("\r") == delim
                if not closed:
                    body.append(line)
            if self.unsafe is None and delim == op.group(2) and runs_a_substitution("\n".join(body)):
                self.unsafe = delim
            if not closed:  # nothing ends it: what follows is read as commands
                self.endless.add((delim, op.group(1)))
                break
            command.bodies.append("\n".join(body))
            i = at
        self.pending = []
        return min(i, len(self.text))

    def read(self):
        t, i = self.text, 0
        while i < len(t):
            i = self.step(i, t[i], t[i:i + 2], self.quotes[-1] if self.quotes else "") + 1
        while self.outer:  # something never closed: keep what was read
            self.quotes = []
            self.close(len(t))
        self.end_pipeline()

    def step(self, i, c, two, top):
        """Read what stands at i; return the last index it takes."""
        t, frame = self.text, self.frame
        if top == "'" or (top == "$'" and c != "\\"):
            if c == "'":
                self.quotes.pop()
            frame.text += c
        elif two == "\\\n":
            return i + 1  # a continued line
        elif c == "\\":
            frame.text += two
            return i + 1
        elif top not in ("((", "(((") and t.startswith("$((", i) and is_arithmetic(t, i + 1):
            self.quotes.append("((")
            return i + 2
        elif two == "$(":
            frame.text += "" if top == '"' else UNQUOTED
            self.open("$(", i + 2)
            return i + 1
        elif c == "`" and frame.kind == "`" and not top:
            self.close(i)
        elif c == "`":
            frame.text += "" if top == '"' else UNQUOTED
            self.open("`", i + 1)
        elif top in ("((", "((("):
            if c == "(":
                self.quotes.append("(((")
            elif top == "(((" and c == ")":
                self.quotes.pop()
            elif two == "))":
                self.quotes.pop()
                return i + 1
        elif top == '"':
            if c == '"':
                self.quotes.pop()
            frame.text += c
        else:
            return self.step_code(i, c, two)
        return i

    def step_code(self, i, c, two):
        """The same outside every quote."""
        t, frame = self.text, self.frame
        at_word = not frame.text or frame.text[-1].isspace()
        op = HEREDOC.match(t, i) if c == "<" else None
        if op:
            self.pending.append((op, frame.command))
            frame.text += " "
            return op.end() - 1
        if two == "$'":
            self.quotes.append("$'")
            frame.text += "'"
            return i + 1
        if c in "'\"":
            self.quotes.append(c)
            frame.text += c
        elif c == "$":
            frame.text += UNQUOTED + c
        elif c == "#" and at_word:
            end = t.find("\n", i)
            return (len(t) if end < 0 else end) - 1
        elif two == "((" and not own_words(frame.text.split()) and is_arithmetic(t, i):
            self.quotes.append("((")
            return i + 1
        elif c == "(" or (c == "{" and at_word and t[i + 1:i + 2].isspace()):
            if frame.text.strip():  # f() {, and the = of an array
                self.end_command()
            self.open(c, i + 1)
        elif (c == ")" and frame.kind in ("(", "$(")) or (c == "}" and frame.kind == "{" and at_word):
            self.close(i)
        elif c == "\n":
            after = self.take_bodies(i + 1) if self.pending else i + 1
            if not frame.after_pipe or frame.text.strip() or frame.command.group:
                self.end_pipeline()
            return after - 1
        elif c in ";)" or two in ("&&", "||"):
            self.end_pipeline()
            return i + (two in ("&&", "||"))
        elif c == "|":
            self.end_command()
            frame.after_pipe = True
            return i + (two == "|&")
        elif c == "&" and t[i - 1:i] not in ("<", ">") and two != "&>":
            self.end_pipeline()
        else:
            frame.text += c
        return i


def tokens_of(command):
    try:
        return [w.replace("\x02", " ") for w in shlex.split(command)]
    except ValueError:  # fail open on what cannot be split into words
        return []


def scripts_in(command):
    """The scripts a shell or eval is given as words: after -c, after <<<, or all that eval is given."""
    words = own_words(tokens_of(command))
    if words[0] == "eval":
        return [" ".join(words[1:])]
    at = next((i for i, w in enumerate(words) if SHELL.match(w)), None)
    if at is None:
        return []
    rest = words[at + 1:]
    found = [(w[3:] or "".join(rest[i + 1:i + 2])) for i, w in enumerate(rest) if w.startswith("<<<")]
    flag = next((i for i, w in enumerate(rest) if re.match(r"-[a-zA-Z]*c[a-zA-Z]*$", w)), None)
    if flag is not None:
        found.extend([w for w in rest[flag + 1:] if not w.startswith("-")][:1])
    return found


def reads_commands(command):
    """True for a command that runs what it reads: a shell, one named by another command, source, eval."""
    words = own_words(tokens_of(command))
    return bool(words) and (words[0] in ("source", ".", "eval", "ssh") or any(SHELL.match(w) for w in words))


def main():
    try:
        call = json.load(sys.stdin)
        if call.get("tool_name") != "Bash":
            return 0
        command = call.get("tool_input", {}).get("command", "")
    except Exception:  # fail open: unreadable input is allowed
        return 0
    try:
        reader = Reader(command)
    except Exception:  # fail open on a command this reader cannot follow
        return 0
    if reader.unsafe:
        sys.stderr.write(
            f"command-guard: blocked an unquoted heredoc (<<{reader.unsafe}) whose body holds a "
            f"backtick or $(: the shell runs the substitution before the command reads the text. "
            f"Quote the delimiter: <<'{reader.unsafe}', or escape it as \\` or \\$(.\n")
        return 2
    for command in reader.commands:
        args = git_args(tokens_of(command))
        reason = reason_for(args) if args else None
        if reason:
            shown = re.sub(r"[\x01\x02]", " ", command)
            sys.stderr.write(f"command-guard: blocked `{shown}`: {reason}.\n")
            return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
