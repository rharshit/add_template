#!/usr/bin/env bash
#
# git-identity.sh - who commits and who pushes from this project, on this PC.
#
# One PC can hold several people, GitHub users and projects, while git's own setting is PC-wide.
# Each project therefore keeps its name, email and GitHub user in .git-identity: gitignored, never
# committed, one per PC. This tool asks for them, writes them into the clone's git configuration,
# and is what the hooks call to hold every commit and push to them. The file lives in the primary
# checkout, so every linked worktree shares it. In a superproject the root's file covers every
# product; a product that commits as somebody else has its own (--here).
#
#   --show            the identity in force and the file it came from (the default)
#   --suggest         what to put in it: the authors of past commits, this PC's git setting, and the
#                     GitHub users its SSH keys and the gh CLI log in as (this reaches github.com)
#   --ask             ask for each value in the terminal, a suggestion ready, then save as --set does
#   --set             save, and apply to this clone (and, for a root's file, to every product's):
#       --name N --email E --github-user U    a value left out keeps the one recorded
#       --ssh-key PATH|none                   the key to push with; without it, the key under
#                                             ~/.ssh that logs in to GitHub as U is looked for
#       --here                                this repository's own file, not the workspace root's
#   --apply           write the recorded identity into this clone's git configuration
#   --check-commit    for pre-commit: refuse a commit by anybody else. A wrong setting is corrected
#                     first, but git has already fixed this commit's author, so the commit is
#                     stopped once and works when it is run again
#   --check-author SOURCE COMMIT   for prepare-commit-msg, with what git tells that hook: the same,
#                     and an author named some other way must have come with an existing commit
#   --check-push URL  for pre-push: refuse a push to github.com that logs in as another user
#
# An agent never fills the values in by itself: it shows the user the suggestions, asks, and runs
# --set with the answer. An author taken from an existing commit (an amend, commit -C, a
# cherry-pick, a rebase) is left alone; the committer never is. git am and git rebase --apply run
# neither hook, so they are not checked.
#
# Exit codes: 0 done, or the identity is right; 1 no identity recorded, or the commit or push was
# refused; 2 could not run (bad usage or value, not a git repository, a write that failed).
# Portability: bash 3.2 (macOS default), git and coreutils; ssh and gh are used when present.

set -uo pipefail

FILE_NAME=.git-identity
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TAB="$(printf '\t')"
GH_NOTE="signed in to gh, for an HTTPS remote"

say() { printf 'git-identity: %s\n' "$1" >&2; }
die() {
  say "$1"
  exit 2
}
usage() { sed -n '2,/^# Portability/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

# ---- where the file is ----
# primary <dir>: the primary checkout of the repository <dir> is in. A submodule's git folder names
# its checkout in core.worktree; anything else is the folder that holds .git. A product checked out
# inside a linked worktree of the workspace has a git folder of its own there, and goes with that
# worktree: its lasting place is the same path under the workspace root.
primary() {
  local common wt super
  common="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  wt="$(git --git-dir="$common" config core.worktree 2>/dev/null)"
  if [ -n "$wt" ]; then
    wt="$(cd "$common" && cd "$wt" 2>/dev/null && pwd -P)" || return 1
    case "$common" in
      */.git/worktrees/*/modules/*)
        super="$(git -C "$wt" rev-parse --show-superproject-working-tree 2>/dev/null)"
        [ -z "$super" ] || wt="$(workspace_root "$1")${wt#"$super"}"
        ;;
    esac
    printf '%s\n' "$wt"
  elif [ "${common##*/}" = .git ]; then
    (cd "${common%/.git}" && pwd -P)
  else
    git -C "$1" rev-parse --show-toplevel
  fi
}
# file_for <dir>: the identity file in force there, or where one belongs when there is none.
file_for() {
  local own root
  own="$(primary "$1")" || return 1
  root="$(workspace_root "$1" 2>/dev/null)" || root="$own"
  if [ -f "$own/$FILE_NAME" ]; then
    printf '%s\n' "$own/$FILE_NAME"
  else
    printf '%s\n' "$root/$FILE_NAME"
  fi
}
# read_file: the values of $FILE into NAME, EMAIL, LOGIN and KEY; LACKS names what is missing.
read_file() {
  NAME="" EMAIL="" LOGIN="" KEY="" LACKS=""
  if [ -f "$FILE" ]; then
    NAME="$(git config --file "$FILE" user.name 2>/dev/null)"
    EMAIL="$(git config --file "$FILE" user.email 2>/dev/null)"
    LOGIN="$(git config --file "$FILE" github.user 2>/dev/null)"
    KEY="$(git config --file "$FILE" github.sshkey 2>/dev/null)"
  fi
  [ -n "$NAME" ] || LACKS="$LACKS, name"
  [ -n "$EMAIL" ] || LACKS="$LACKS, email"
  [ -n "$LOGIN" ] || LACKS="$LACKS, GitHub user"
  LACKS="${LACKS#, }"
}

# ---- applying it ----
# quoted <text>: one shell word. ssh_command <key>: how git runs ssh with that key alone; git hands
# the value to a shell.
quoted() {
  local quote="'\\''"
  printf "'%s'" "${1//\'/$quote}"
}
ssh_command() { printf 'ssh -i %s -o IdentitiesOnly=yes' "$(quoted "$1")"; }
# put <dir> <key> <value>: set it in that clone unless it already reads so. PUT counts the writes.
put() {
  [ "$(git -C "$1" config --local --get-all "$2" 2>/dev/null)" = "$3" ] && return 0
  git -C "$1" config --local --replace-all "$2" "$3" || die "could not write $2 in $1"
  PUT=$((PUT + 1))
}
# apply <dir>: the values read from the file, into that clone. WHO_PUT and SSH_PUT count what was
# wrong. author.* and committer.* outrank user.*, so they are written where any are set. The key is
# for GitHub: a clone whose remotes are all elsewhere does not get it, and loses one written before.
# An ssh command this tool did not write, the PC's own included, is somebody's choice: it stays, and
# KEPT_SSH holds it, unless the user named the key outright (KEY_NAMED): then it is said and replaced.
KEY_NAMED=0
apply() {
  local role want=""
  PUT=0
  put "$1" user.name "$NAME"
  put "$1" user.email "$EMAIL"
  for role in author committer; do
    [ -n "$(git -C "$1" config --get-regexp "^$role\\.(name|email)\$" 2>/dev/null)" ] || continue
    put "$1" "$role.name" "$NAME"
    put "$1" "$role.email" "$EMAIL"
  done
  WHO_PUT=$PUT
  PUT=0
  put "$1" credential.https://github.com.username "$LOGIN"
  if [ -n "$KEY" ] && pushes_to_github "$1"; then want="$(ssh_command "$KEY")"; fi
  KEPT_SSH="$(foreign_ssh "$1")"
  if [ -n "$KEPT_SSH" ] && [ "$KEY_NAMED" -eq 1 ] && [ -n "$want" ]; then
    printf 'replaced the ssh command set in %s: %s\n' "$1" "$KEPT_SSH"
    KEPT_SSH=""
  fi
  if [ -n "$KEPT_SSH" ]; then
    :
  elif [ -n "$want" ]; then
    put "$1" core.sshCommand "$want"
  else
    git -C "$1" config --local --unset-all core.sshCommand 2>/dev/null
  fi
  SSH_PUT=$PUT
}
# foreign_ssh <dir>: the ssh command in use there, when it is not one this tool writes.
foreign_ssh() {
  local have
  have="$(git -C "$1" config --get core.sshCommand 2>/dev/null)"
  case "$have" in "ssh -i '"*"' -o IdentitiesOnly=yes") ;; *) printf '%s' "$have" ;; esac
}
# ssh_url <url>: DEST (user@host), PORT and REPO (owner/name) of a remote reached over ssh; 1 for
# any other URL, or one whose host or port is not plain text: they reach a shell in greet.
ssh_url() {
  DEST="" PORT="" REPO=""
  case "$1" in
    ssh://*)
      DEST="${1#ssh://}"
      REPO="${DEST#*/}"
      DEST="${DEST%%/*}"
      case "$DEST" in *:*) PORT="${DEST##*:}" ;; esac
      DEST="${DEST%%:*}"
      ;;
    *://* | /* | ./* | ../*) return 1 ;;
    *:*)
      DEST="${1%%:*}"
      REPO="${1#*:}"
      ;;
    *) return 1 ;;
  esac
  REPO="${REPO#/}"
  REPO="${REPO%/}"
  REPO="${REPO%.git}"
  case "$DEST$PORT" in '' | *[!A-Za-z0-9@._-]* | -*) return 1 ;; esac
}
# github_host <user@host>: github.com, by its name or by an alias the PC's ssh configuration gives it.
github_host() {
  local host="${1#*@}"
  case "$host" in github.com | ssh.github.com) return 0 ;; esac
  case "$(ssh -G "$host" 2>/dev/null | sed -n 's/^hostname //p')" in
    github.com | ssh.github.com) return 0 ;;
    *) return 1 ;;
  esac
}
# pushes_to_github <dir>: a remote there is on GitHub, or there is no remote yet to say otherwise.
pushes_to_github() {
  local remote url any=1
  while IFS= read -r remote; do
    [ -n "$remote" ] || continue
    any=0
    while IFS= read -r url; do
      case "$url" in https://github.com/* | https://*@github.com/*) return 0 ;; esac
      if ssh_url "$url" && github_host "$DEST"; then return 0; fi
    done <<<"$(git -C "$1" remote get-url --push --all "$remote" 2>/dev/null)"
  done <<<"$(git -C "$1" remote 2>/dev/null)"
  [ "$any" -eq 1 ]
}
# apply_everywhere: this clone, and with the workspace root's file each product it covers. A path in
# .gitmodules is data: one that leads to another project, or to a product with a file of its own, has
# another file in force, and is left alone.
apply_everywhere() {
  local root p
  apply "$TOP"
  root="$(dirname "$FILE")"
  [ -f "$root/.gitmodules" ] || return 0
  apply "$root"
  while IFS= read -r p; do
    [ -e "$root/$p/.git" ] && [ "$(file_for "$root/$p")" = "$FILE" ] && apply "$root/$p"
  done < <(git config --file "$root/.gitmodules" --get-regexp '\.path$' 2>/dev/null | cut -d' ' -f2-)
}

# ---- suggestions ----
# past_authors: "Name <email>  (n of the last m commits)", most frequent first, bots left out; the
# workspace root's when this repository has no commit yet.
past_authors() {
  local dir log
  for dir in "$TOP" "$(dirname "$FILE")"; do
    log="$(git -C "$dir" log -500 --format='%an <%ae>' 2>/dev/null)"
    [ -n "$log" ] && break
  done
  [ -n "$log" ] || return 0
  grep -vE '\[bot\]|<noreply@github\.com>' <<<"$log" | sort | uniq -c | sort -rn | head -5 \
    | awk -v m="$(grep -c . <<<"$log")" \
      '{ n = $1; sub(/^ *[0-9]+ /, ""); printf "%s  (%d of the last %d commits)\n", $0, n, m }'
}
pc_setting() {
  local n e
  n="$(git config user.name)"
  e="$(git config user.email)"
  [ -z "$n$e" ] || printf '%s <%s>  (the git setting in use here now)\n' "$n" "$e"
}
people() { {
  past_authors
  pc_setting
} | awk -F'  [(]' 'NF && !seen[$1]++ { print "  " $0 }'; }
# greet <ssh command> <destination>: what GitHub answers a login with that command.
greet() { sh -c "$1 -T -o BatchMode=yes -o ConnectTimeout=8 $2" 2>&1 </dev/null | tr -d '\r'; }
# login_in <answer>: the user GitHub greeted, or for a deploy key its repository; or nothing.
login_in() { sed -n 's/^Hi \([^! ]*\)!.*/\1/p' <<<"$1" | head -1; }
# keys: "login<TAB>key" for each key under ~/.ssh GitHub knows as a user. The PC's ssh
# configuration is not read: it could offer a second key and answer for that one. An answer that is
# neither a greeting nor a refusal means GitHub cannot be asked, so the rest are not tried and the
# last line is "!<TAB>ssh's own words".
keys() {
  local pub key out who
  for pub in "$HOME"/.ssh/*.pub; do
    [ -f "$pub" ] || continue
    key="${pub%.pub}"
    [ -f "$key" ] || key="$pub"
    out="$(greet "$(ssh_command "$key") -F /dev/null" git@github.com)"
    who="$(login_in "$out")"
    case "$who" in
      '')
        case "$out" in *"Permission denied"*) continue ;; esac
        printf '!\t%s\n' "$(tail -1 <<<"$out")"
        return 0
        ;;
      */*) ;;
      *) printf '%s\t%s\n' "$who" "$key" ;;
    esac
  done
}
# logins: "login<TAB>how" for every GitHub user this PC can push as: the one who owns the remote
# first, then the one git logs in as here now.
logins() {
  local owner
  owner="$(git remote get-url origin 2>/dev/null | sed -n 's#.*github\.com[:/]\([^/]*\)/.*#\1#p')"
  every_login | awk -F'\t' -v owner="$owner" '
    owner != "" && tolower($1) == tolower(owner) { print; next }
    { rest = rest $0 "\n" }
    END { printf "%s", rest }'
}
every_login() {
  local now
  now="$(login_in "$(greet "${BEFORE_SSH:-ssh}" git@github.com)")"
  case "$now" in '' | */*) ;; *) printf '%s\tgit logs in as this user here now\n' "$now" ;; esac
  keys | awk -F'\t' '
    $1 == "!" { print "git-identity: GitHub could not be asked about the keys: " $2 >"/dev/stderr"; next }
    { printf "%s\tlogs in with %s\n", $1, $2 }'
  command -v gh >/dev/null 2>&1 || return 0
  gh auth status 2>/dev/null \
    | sed -n "s/.*github\\.com account \\([^ ]*\\).*/\\1$TAB$GH_NOTE/p" | sort -u
  return 0 # gh signed out is an answer: nobody
}
same() { [ "$(tr '[:upper:]' '[:lower:]' <<<"$1")" = "$(tr '[:upper:]' '[:lower:]' <<<"$2")" ]; }

# ---- saving ----
bad_value() { # bad_value <field> <value>: says why and returns 0 when git or GitHub would not take it
  case "$1:$2" in
    *:'') say "no $1 given" ;;
    name:*[\<\>]*) say "a name cannot hold < or >: $2" ;;
    email:*[\<\>[:space:]]* | email:*@*@* | email:@* | email:*@) say "not an email address: $2" ;;
    email:*@*) return 1 ;;
    email:*) say "not an email address: $2" ;;
    "GitHub user:"*[!A-Za-z0-9_-]*) say "not a GitHub user name (letters, digits and - only): $2" ;;
    *) return 1 ;;
  esac
  return 0
}
save() { # save <key given: 0 or 1>: check NAME, EMAIL, LOGIN and KEY, write $FILE, apply it
  local tmp dir who key asked=""
  bad_value name "$NAME" && exit 2
  bad_value email "$EMAIL" && exit 2
  bad_value "GitHub user" "$LOGIN" && exit 2
  # A recorded key that is gone is looked for again, like one that was never recorded.
  if [ "$1" -eq 0 ] && { [ -z "$KEY" ] || [ ! -f "$KEY" ]; }; then
    KEY=""
    while IFS="$TAB" read -r who key; do
      [ "$who" != "!" ] || asked="$key"
      if [ -z "$KEY" ] && same "$who" "$LOGIN"; then KEY="$key"; fi
    done <<<"$(keys)"
  fi
  [ -z "$KEY" ] || [ -f "$KEY" ] || die "no such SSH key: $KEY"
  dir="$(dirname "$FILE")"
  tmp="$(mktemp "$dir/$FILE_NAME.XXXXXX")" || die "cannot write in $dir"
  {
    printf '# Who commits and pushes from this project on this PC. Gitignored: never commit it.\n'
    printf '# Change it with %s --set, or ask your agent session to.\n' "$TOOL"
  } >"$tmp"
  if ! { git config --file "$tmp" user.name "$NAME" && git config --file "$tmp" user.email "$EMAIL" \
    && git config --file "$tmp" github.user "$LOGIN" \
    && { [ -z "$KEY" ] || git config --file "$tmp" github.sshkey "$KEY"; } \
    && mv "$tmp" "$FILE"; }; then
    rm -f "$tmp"
    die "could not write $FILE"
  fi
  # A project older than this tool may not name the file in its .gitignore.
  if ! git -C "$dir" check-ignore -q "$FILE_NAME"; then
    dir="$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir)/info"
    mkdir -p "$dir" && printf '\n/%s\n' "$FILE_NAME" >>"$dir/exclude"
  fi
  apply_everywhere
  show
  if [ -n "$asked" ]; then
    say "GitHub could not be asked which SSH key logs in as $LOGIN: $asked"
    say "Until it can, git picks the key for a push. Then run $TOOL --set again, or name it with --ssh-key."
  elif [ -z "$KEY" ] && [ "$1" -eq 1 ]; then
    say "no SSH key is recorded, as asked, so git picks the key for a push."
  elif [ -z "$KEY" ]; then
    say "no SSH key on this PC could be matched to $LOGIN, so git picks the key for a push. \
Add that user's key and run $TOOL --set again, or name it with --ssh-key."
  fi
}
show() {
  printf 'commits as:  %s <%s>\n' "$NAME" "$EMAIL"
  printf 'pushes as:   %s (%s)\n' "$LOGIN" "${KEY:-no SSH key recorded}"
  printf 'recorded in: %s\n' "$FILE"
  local kept
  kept="$(foreign_ssh "$TOP")"
  if [ -n "$kept" ] && [ -n "$KEY" ]; then
    printf 'ssh command: %s\n             (already set here, so it is used; --set --ssh-key PATH replaces it)\n' "$kept"
  fi
}
missing() { # missing <what was stopped>: nothing recorded, or not all of it
  local known
  if [ -f "$FILE" ]; then
    say "$FILE lacks: $LACKS. $1"
  else
    say "this project has no git identity on this PC yet. $1"
  fi
  {
    printf '  It is the name, email and GitHub user its commits and pushes carry, kept in %s.\n' "$FILE_NAME"
    printf '  In a terminal:    %s --ask\n' "$TOOL"
    printf '  An agent session: ask the user for all three, showing the suggestions; never choose them. Then\n'
    printf '                    %s --set --name "..." --email "..." --github-user "..."\n' "$TOOL"
    known="$(people)"
    [ -z "$known" ] || printf '  Suggestions:\n%s\n' "$known"
    printf '  GitHub users this PC logs in as: %s --suggest\n' "$TOOL"
  } >&2
}

# ---- the hooks' checks ----
# ident <AUTHOR|COMMITTER>: "Name <email>" as git will record it.
ident() { git var "GIT_$1_IDENT" 2>/dev/null | sed 's/ [0-9]* [-+][0-9]*$//'; }
# author_of <commit> [date]: its "Name <email>" as git would record it today, which trims what old
# history may hold; with date, its author date. The PC's log settings are kept out of the answer.
author_of() {
  local name email date
  IFS="$TAB" read -r name email date \
    <<<"$(git -c log.showSignature=false log -1 --date=raw --format='%an%x09%ae%x09%ad' "$1" -- 2>/dev/null)"
  if [ $# -eq 2 ]; then
    printf '%s\n' "$date"
  else
    GIT_AUTHOR_NAME="$name" GIT_AUTHOR_EMAIL="$email" ident AUTHOR
  fi
}
# came_with_a_commit <author> <source> <commit>: that author belongs to an existing commit. A pick or
# a rebase in progress has one; so have --amend, -c and -C, which git names to the hook. An amend that
# was given its message on the command line is not named, so there the date must be HEAD's too. (A new
# commit given HEAD's author and HEAD's date reads the same to a hook, and passes.)
came_with_a_commit() {
  local gd
  gd="$(git rev-parse --absolute-git-dir)"
  if [ -f "$gd/CHERRY_PICK_HEAD" ] || [ -d "$gd/rebase-merge" ]; then return 0; fi
  if [ "$2" = commit ]; then
    [ "$1" = "$(author_of "$3")" ]
  else
    [ "$1" = "$(author_of HEAD)" ] \
      && [ "$(git var GIT_AUTHOR_IDENT 2>/dev/null | sed 's/.*> //')" = "$(author_of HEAD date)" ]
  fi
}
check_commit() { # check_commit [<source> <commit>]: the two only from prepare-commit-msg
  local want author committer setting blame set_by
  if [ -n "$LACKS" ]; then
    missing "The commit is stopped."
    return 1
  fi
  # What git makes of the recorded values: it trims some punctuation from a name.
  want="$(GIT_COMMITTER_NAME="$NAME" GIT_COMMITTER_EMAIL="$EMAIL" ident COMMITTER)"
  author="$(ident AUTHOR)"
  committer="$(ident COMMITTER)"
  setting="$(unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL && ident AUTHOR)"
  apply "$TOP"
  if [ "$committer" != "$want" ]; then
    blame="$committer"
  elif [ "$author" = "$want" ]; then
    return 0
  elif [ "$author" != "$setting" ] && { [ $# -eq 0 ] || came_with_a_commit "$author" "$@"; }; then
    # Named some other way than by a setting: pre-commit cannot tell how, prepare-commit-msg can.
    return 0
  else
    blame="$author"
  fi
  if [ "$WHO_PUT" -gt 0 ]; then
    say "this commit would be by $blame, but this project commits as $want."
    say "The git setting is now corrected. git had already read the old one: run the same commit again."
    say "Finish a merge, revert or cherry-pick with git commit. For a rebase, run git rebase --continue;"
    say "only if that says you have staged changes, run git commit first."
  else
    say "this commit names $blame, but this project commits as $want."
    set_by="$(env -u GIT_CONFIG_PARAMETERS -u GIT_CONFIG_COUNT git config --show-origin \
      --get-regexp '^(user|author|committer)\.(name|email)$' | tail -1)"
    case "$set_by" in
      *"$NAME" | *"$EMAIL")
        say "That comes from --author, git -c user.*, GIT_AUTHOR_* or GIT_COMMITTER_*: drop it and commit again."
        ;;
      *) say "That comes from a git setting that outranks this clone's: $set_by" ;;
    esac
    say "If the project's own identity changed, record it: $TOOL --set"
  fi
  return 1
}
check_push() { # check_push <url>
  local cmd who
  if [ -n "$LACKS" ]; then
    missing "The push is stopped."
    return 1
  fi
  apply "$TOP"
  if ! ssh_url "$1" || ! github_host "$DEST"; then return 0; fi
  # What this push runs: git reads these in this order.
  cmd="${GIT_SSH_COMMAND:-$BEFORE_SSH}"
  if [ -z "$cmd" ] && [ -n "${GIT_SSH:-}" ]; then cmd="$(quoted "$GIT_SSH")"; fi
  who="$(login_in "$(greet "${cmd:-ssh}" "${PORT:+-p $PORT }$DEST")")"
  if [ -z "$who" ]; then
    say "could not tell which GitHub user this push logs in as; it should be $LOGIN"
  elif ! same "$who" "$LOGIN" && ! same "$who" "$REPO"; then
    say "this push logs in to GitHub as $who, but this project pushes as $LOGIN."
    if [ -n "${GIT_SSH_COMMAND:-}" ]; then
      say "That comes from GIT_SSH_COMMAND: unset it and push again."
    elif [ "$SSH_PUT" -gt 0 ]; then
      say "The git setting is now corrected: push again."
    elif [ -n "$KEPT_SSH" ]; then
      say "That comes from the ssh command already set here (git config core.sshCommand): $KEPT_SSH"
      say "To use the key that logs in as $LOGIN instead: $TOOL --set --ssh-key PATH"
    else
      say "Record the key that logs in as $LOGIN: $TOOL --set --ssh-key PATH"
    fi
    return 1
  fi
  return 0
}

# ---- asking ----
# ask_one <field> <suggestion>: ANSWER is a value git takes; Enter takes the suggestion.
ask_one() {
  local tries=0
  while [ "$tries" -lt 5 ]; do
    printf '%s%s: ' "$1" "${2:+ [$2]}" >&2
    IFS= read -r ANSWER || die "no answer, so nothing was saved"
    ANSWER="${ANSWER:-$2}"
    bad_value "$1" "$ANSWER" || return 0
    tries=$((tries + 1))
  done
  die "no usable $1 after $tries tries, so nothing was saved"
}
ask() {
  local first known
  printf 'Who commits and pushes from %s on this PC?\n' "$(dirname "$FILE")" >&2
  first="$(people | head -1 | sed 's/^ *//')"
  people >&2
  [ -n "$NAME" ] || NAME="${first%% <*}"
  [ -n "$EMAIL" ] || EMAIL="$(sed -n 's/.*<\([^>]*\)>.*/\1/p' <<<"$first")"
  ask_one name "$NAME"
  NAME="$ANSWER"
  ask_one email "$EMAIL"
  EMAIL="$ANSWER"
  known="$(logins | cut -f1 | awk '!seen[tolower($0)]++')"
  [ -z "$known" ] || printf 'GitHub users this PC logs in as: %s\n' "$(tr '\n' ' ' <<<"$known")" >&2
  first="${LOGIN:-$(head -1 <<<"$known")}"
  ask_one "GitHub user" "$first"
  [ "$ANSWER" = "$LOGIN" ] || KEY=""
  LOGIN="$ANSWER"
  save 0
}

# ---- arguments ----
MODE=show
URL=""
SOURCE="" FROM=""
OWN=0
N="" E="" U="" K="" K_GIVEN=0
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --show | --suggest | --ask | --set | --apply | --check-commit) MODE="${1#--}" ;;
    --here) OWN=1 ;;
    --check-author)
      [ $# -eq 3 ] || die "$1 needs the source and the commit git gives prepare-commit-msg"
      MODE=check-author SOURCE="$2" FROM="$3"
      shift 2
      ;;
    --check-push | --name | --email | --github-user | --ssh-key)
      [ $# -ge 2 ] || die "$1 needs a value"
      case "$1" in
        --check-push) MODE=check-push URL="$2" ;;
        --name) N="$2" ;;
        --email) E="$2" ;;
        --github-user) U="$2" ;;
        --ssh-key) K="$2" K_GIVEN=1 ;;
      esac
      shift
      ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
  shift
done

# shellcheck source=/dev/null
. "$HERE/workspace-root.sh" 2>/dev/null || die "tools/workspace-root.sh is missing"
TOP="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not in a git repository"
[ -n "$TOP" ] || die "not in a git repository with a checkout"
# A hook runs with these exported for the repository being committed; from here on every git call
# names its repository. The author variables stay: they are what the commit check reads.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX GIT_OBJECT_DIRECTORY
cd "$TOP" || die "cannot enter $TOP"
# How the messages name this tool: from the repository's root when it is inside it, else in full.
case "$HERE" in "$(pwd -P)"/*) TOOL=".${HERE#"$(pwd -P)"}/git-identity.sh" ;; *) TOOL="$HERE/git-identity.sh" ;; esac
FILE="$(file_for "$TOP")" || die "cannot find this repository's primary checkout"
[ "$OWN" -eq 0 ] || FILE="$(primary "$TOP")/$FILE_NAME"
read_file
BEFORE_SSH="$(git config core.sshCommand)"

case "$MODE" in
  show | apply)
    if [ -n "$LACKS" ]; then
      missing "Nothing was changed."
      exit 1
    fi
    [ "$MODE" = show ] || apply_everywhere
    show
    ;;
  suggest)
    printf 'Name and email:\n'
    people
    printf 'GitHub user:\n'
    logins | awk -F'\t' '{ printf "  %s  (%s)\n", $1, $2 }'
    ;;
  ask) ask ;;
  set)
    NAME="${N:-$NAME}"
    EMAIL="${E:-$EMAIL}"
    if [ -n "$U" ] && ! same "$U" "$LOGIN"; then KEY=""; fi
    LOGIN="${U:-$LOGIN}"
    if [ "$K_GIVEN" -eq 1 ]; then
      KEY="$K"
      [ "$K" != none ] || KEY=""
    fi
    [ -z "$KEY" ] || KEY_NAMED=$K_GIVEN
    save "$K_GIVEN"
    ;;
  check-commit) check_commit ;;
  check-author) check_commit "$SOURCE" "$FROM" ;;
  check-push) check_push "$URL" ;;
esac
