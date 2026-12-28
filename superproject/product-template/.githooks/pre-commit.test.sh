#!/usr/bin/env bash
#
# pre-commit.test.sh - behavioural tests for the pre-commit hook beside it, in a scratch repository.
# Shipped with the hook so a project keeps them; tools/gate.sh --tests runs every *.test.sh here.
#
# Run:  bash .githooks/pre-commit.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

# Run from inside a git hook, git exports GIT_DIR and GIT_INDEX_FILE; they would point every git
# command below at the outer repository instead of the scratch one.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_PREFIX GIT_OBJECT_DIRECTORY

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
W="$(mktemp -d "${TMPDIR:-/tmp}/pre-commit-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test

R="$W/r"
git init -q -b main "$R" && mkdir "$R/.githooks" && cp "$HERE/pre-commit" "$R/.githooks/"
printf 'seed\n' >"$R/seed.txt"
git -C "$R" add seed.txt
git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: seed"

# check <expect ok|refused> <label>: run the hook on what is staged, then unstage and clean up.
check() {
  (cd "$R" && bash .githooks/pre-commit >/dev/null 2>&1)
  rc=$?
  if { [ "$1" = ok ] && [ "$rc" -eq 0 ]; } || { [ "$1" = refused ] && [ "$rc" -ne 0 ]; }; then pass "$2"; else fail "$2 (rc=$rc)"; fi
  git -C "$R" reset -q
  git -C "$R" clean -qfd -e .githooks >/dev/null 2>&1
}
stage() {
  printf '%b' "$2" >"$R/$1"
  git -C "$R" add -- "$1"
}

echo "pre-commit.test.sh"
KEY="AKIA""ABCDEFGHIJKLMNOP"
stage ok.txt 'fine\n'
check ok "clean file accepted"
stage s.txt "key = $KEY\n"
check refused "secret refused"
# The value is put together here, so that no line of this file is one itself.
VAL="Zx9kQ2mm""Pl77vb"
for form in '%s' 'export %s' '  - %s' 'ENV %s' 'ARG %s' '%s ./run.sh' 'ENV %s && true'; do
  # shellcheck disable=SC2059 # the form is the format
  stage app.conf "$(printf "$form" "DB_PASSWORD=$VAL")\n"
  check refused "an unquoted credential refused, written as '$form'"
done
for name in AWS_SECRET_ACCESS_KEY DJANGO_SECRET_KEY PGPASSWORD GITHUB_TOKEN SSH_PRIVATE_KEY; do
  stage app.conf "$name=$VAL\n"
  check refused "an unquoted $name refused"
done
stage app.conf "AWS_SECRET_ACCESS_KEY=/${VAL}+a\n"
check refused "a key that starts with a slash is no path"
# shellcheck disable=SC2016 # written for the scanned file, never expanded here
for line in 'DB_PASSWORD=/run/secrets/db1_password' 'JWT_TOKEN=process.env.JWT_TOKEN_V1' 'TOKEN=%DB_TOKEN_V1%' \
  'DB_PASSWORD=your-password-here-1' 'DB_PASSWORD=changeme-12345678' 'ACCESS_TOKEN=REPLACE_WITH_TOKEN_1' \
  'API_KEY=op://vault/item1/password' 'SECRET=xxxxxxxx1234xxxx' 'DB_PASSWORD=./secrets/db1_password' \
  'SECRET=~/secrets/db1_password' 'SECRET=arn:aws:secretsmanager:eu-1:secret1' 'TOKEN=@TOKEN_VALUE_1@' \
  'DB_PASSWORD=$DB_PASSWORD_1' 'DB_PASSWORD=${DB_PASSWORD:-}' 'DB_PASSWORD=$(cat /run/secrets/db1)' 'DB_PASSWORD=' \
  'DB_PASSWORD=change-me-before-use' 'DB_PASSWORD=<your password 1234>' 'PASSWORD_MIN_LENGTH=123456789012' 'token = next1token2value3'; do
  stage app.conf "$line\n"
  check ok "not a credential: $line"
done
stage e.md "smile \360\237\230\200\n"
check refused "emoji refused"
stage .env 'A=1\n'
check refused "environment file refused"
# A type change is staged content too: a tracked symlink replaced by a regular file holding a key
# is scanned and refused; a regular file replaced by a symlink commits without breaking the hook.
ln -s seed.txt "$R/link.txt"
printf 'plain\n' >"$R/plain.txt"
git -C "$R" add link.txt plain.txt
git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: a link and a file"
rm "$R/link.txt"
printf 'key = %s\n' "$KEY" >"$R/link.txt"
git -C "$R" add link.txt
check refused "a symlink replaced by a file holding a secret is refused"
rm "$R/link.txt"
ln -s seed.txt "$R/link.txt"
rm "$R/plain.txt"
ln -s seed.txt "$R/plain.txt"
git -C "$R" add plain.txt
check ok "a file replaced by a symlink commits"
git -C "$R" checkout -q -- plain.txt
# A symlink added for the first time commits too: its blob is its target, which has no final
# newline, and no text check applies to it.
ln -s seed.txt "$R/newlink"
git -C "$R" add newlink
check ok "a newly added symlink commits"
git -C "$R" rm -q link.txt plain.txt
git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: drop the link and the file"
# Secret files are refused by NAME, whatever they hold: every .env.<name> but .env.example, and the
# key and credential file names (a binary keystore never reaches the content scan, and a key file
# may hold nothing the secret patterns know). Each is staged with neutral content, some nested. The
# SSH identities are named one by one, so a look-alike such as id_mapping.md still commits.
for n in .env.staging .env.test.local sub/.env.production server.pem tls.key store.p12 app.jks \
  id_rsa id_dsa id_ecdsa sub/id_ed25519 credentials.json .npmrc .netrc; do
  mkdir -p "$R/sub"
  stage "$n" 'neutral\n'
  check refused "secret file refused by name: $n"
done
for n in .env.example id_mapping.md .envrc; do
  mkdir -p "$R/sub"
  stage "$n" 'neutral\n'
  check ok "a look-alike of a secret file name is accepted: $n"
done
# The key and credential names are the gate.conf key secret-files, read from the index, with the
# list above as its default: a project that tracks its .npmrc names the files it still refuses.
mkdir -p "$R/tools"
printf 'secret-files: *.key id_rsa\n' >"$R/tools/gate.conf"
git -C "$R" add tools/gate.conf
git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: secret-files"
stage .npmrc 'registry=x\n'
check ok "secret-files: a name the project dropped from the list commits"
stage tls.key 'neutral\n'
check refused "secret-files: a name still on the list is refused"
stage .env.local 'A=1\n'
check refused "secret-files: every .env.<name> is refused whatever the key says"
# The key is read from the index: an unstaged edit of gate.conf neither adds a name nor drops one.
printf 'secret-files: *.key id_rsa .npmrc\n' >"$R/tools/gate.conf"
stage .npmrc 'registry=x\n'
check ok "secret-files: an unstaged edit that adds .npmrc does not refuse it"
printf 'secret-files: id_rsa\n' >"$R/tools/gate.conf"
stage tls.key 'neutral\n'
check refused "secret-files: an unstaged edit that drops *.key still refuses it"
git -C "$R" checkout -q -- tools/gate.conf
# An empty value is a choice too: no key or credential name is refused, while .env still is.
printf 'secret-files:\n' >"$R/tools/gate.conf"
git -C "$R" add tools/gate.conf
git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: an empty secret-files"
stage tls.key 'neutral\n'
check ok "secret-files: an empty value refuses no key or credential name"
stage .env 'A=1\n'
check refused "secret-files: an empty value still refuses .env"
git -C "$R" rm -q tools/gate.conf
git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: drop secret-files"
# The shipped .gitignore ignores the same names, so a secret file never shows as untracked work
# to stage; .env.example and the look-alikes stay visible.
if [ -f "$HERE/../.gitignore" ]; then
  GI="$W/gitignore-check"
  git init -q -b main "$GI"
  cp "$HERE/../.gitignore" "$GI/.gitignore"
  for n in .env .env.staging .env.test.local sub/.env.production server.pem tls.key store.p12 \
    app.jks id_rsa id_dsa id_ecdsa sub/id_ed25519 credentials.json .npmrc .netrc; do
    if git -C "$GI" check-ignore -q -- "$n"; then pass ".gitignore ignores the secret file $n"; else
      fail ".gitignore ignores the secret file $n"
    fi
  done
  for n in .env.example id_mapping.md .envrc; do
    if git -C "$GI" check-ignore -q -- "$n"; then fail ".gitignore leaves the look-alike $n visible"; else
      pass ".gitignore leaves the look-alike $n visible"
    fi
  done
else
  fail ".gitignore ships beside the hooks, so its secret-file names can be checked"
fi
stage t.txt 'trailing \n'
check refused "trailing whitespace refused"
stage n.txt 'no final newline'
check refused "missing final newline refused"
stage d.md '# T\n\n```\ncode\n```\n'
check refused "untagged code fence refused"
stage c.txt '<<<<<<< ours\nx\n'
check refused "conflict marker refused"
mkdir -p "$R/.cursor/ledger"
stage .cursor/ledger/x.md 'x\n'
check refused "ledger file refused"
stage b.txt "key = $KEY\n"
printf 'clean\n' >"$R/b.txt"
check refused "staged blob scanned, not the tree copy"
git -C "$R" checkout -q --detach
stage dh.txt 'x\n'
check refused "detached HEAD refused"
# A rebase or a bisect in progress detaches HEAD on purpose.
GDIR="$(git -C "$R" rev-parse --absolute-git-dir)"
mkdir "$GDIR/rebase-merge"
stage dh.txt 'x\n'
check ok "detached HEAD during a rebase accepted"
rmdir "$GDIR/rebase-merge"
: >"$GDIR/BISECT_LOG"
stage dh.txt 'x\n'
check ok "detached HEAD during a bisect accepted"
rm -f "$GDIR/BISECT_LOG"
git -C "$R" checkout -q main

# The cases a project keeps with its hook: an unstaged edit is not judged, a non-ASCII file
# name is scanned, the size ceiling, the exec bit, and the shipped register and portable-path
# checkers where they ship beside this hook.
stage u.txt 'clean\n'
printf 'key = %s\n' "$KEY" >"$R/u.txt"
check ok "an unstaged tree edit is not what gets judged"
NF="caf$(printf '\303\251').txt"
stage "$NF" 'face \360\237\230\200\n'
check refused "emoji in a non-ASCII file name refused"
stage "$NF" 'plain\n'
check ok "a clean file with a non-ASCII name accepted"
head -c 300 /dev/zero | tr '\0' 'a' >"$R/big.txt"
printf '\n' >>"$R/big.txt"
git -C "$R" add big.txt
OUT="$(cd "$R" && PRECOMMIT_MAX_BYTES=100 bash .githooks/pre-commit 2>&1 </dev/null)"
RC=$?
l="a file over the size ceiling refused, naming the ceiling"
case "$RC:$OUT" in 0:*) fail "$l" ;; *"size ceiling"*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
OUT="$(cd "$R" && PRECOMMIT_MAX_BYTES=1000 bash .githooks/pre-commit 2>&1 </dev/null)"
RC=$?
l="a file under the size ceiling accepted"
[ "$RC" -eq 0 ] && pass "$l" || fail "$l ($OUT)"
git -C "$R" reset -q
rm -f "$R/big.txt"
mkdir -p "$R/tools"
printf '#!/usr/bin/env bash\necho x\n' >"$R/tools/run.sh"
chmod 755 "$R/tools/run.sh"
git -C "$R" add tools/run.sh
check ok "an executable run file accepted"
REAL=0
for t in issue-register check-portable-paths; do
  [ -f "$HERE/../tools/$t.sh" ] || continue
  mkdir -p "$R/tools"
  REAL=1
  cp "$HERE/../tools/$t.sh" "$R/tools/"
  git -C "$R" add "tools/$t.sh"
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: the real $t"
done
if [ -f "$R/tools/issue-register.sh" ] && [ -f "$HERE/../issues.md" ]; then
  # This project's own register, its placeholder prefix filled, so the case fails for the drift
  # and not for the prefix. The placeholder is any <...> inside the code span: a bare <R> or the
  # frames' doubled fill marker, whose own > would end a <[^>]*> match too soon.
  sed "s/^\(ID prefix for this [^:]*: \`\)<[^\`]*>-NN\`/\1R-NN\`/" "$HERE/../issues.md" \
    >"$W/issues.md"
  pfx="$(sed -n 's/^ID prefix for this [^:]*: `\([A-Z][A-Z0-9]*\)-NN`.*/\1/p' "$W/issues.md")"
  cp "$W/issues.md" "$R/issues.md"
  git -C "$R" add issues.md
  check ok "real issue-register: a register in step accepted"
  cp "$W/issues.md" "$R/issues.md"
  printf '\n## %s-01 - stray entry\n\n**Severity:** low\n**State:** open\n' "${pfx:-R}" \
    >>"$R/issues.md"
  git -C "$R" add issues.md
  check refused "real issue-register: register summary drift refused"
fi
if [ -f "$R/tools/check-portable-paths.sh" ]; then
  # The home-directory path is built at run time, so this hook file (executed configuration
  # itself) never carries one the checker would refuse.
  mkdir -p "$R/.claude"
  stage .claude/settings.json "{\"command\": \"/Use""rs/someone/x.sh\"}\n"
  check refused "real check-portable-paths: a home-directory path in executed config refused"
  mkdir -p "$R/.claude"
  stage .claude/settings.json '{"command": "hooks/x.sh"}\n'
  check ok "real check-portable-paths: a relative path in executed config accepted"
fi
if [ "$REAL" -eq 1 ]; then
  git -C "$R" rm -q -r tools
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: drop the real checkers"
fi

# The gate's verdict: exit 1 refuses the commit; 3, incomplete (a step skipped for a missing
# tool), refuses too, because a skip that is never punished lets findings through, with its own
# message naming the skipped tools and how to install them; 2, could not run, warns and lets it
# through; any other code (a gate killed by a signal: 130, 137) refuses, because a gate that
# stopped part way checked nothing it can vouch for.
mkdir -p "$R/tools"
for grc in 1 3 2 130 137; do
  printf '#!/usr/bin/env bash\necho "SKIPPED lint (x not installed)"\nexit %s\n' "$grc" >"$R/tools/gate.sh"
  git -C "$R" add tools/gate.sh
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: gate $grc"
  stage "g$grc.txt" 'fine\n'
  OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1)"
  RC=$?
  git -C "$R" reset -q
  git -C "$R" clean -qfd -e .githooks >/dev/null 2>&1
  case "$grc:$RC:$OUT" in
    1:0:*) fail "gate exit 1: commit refused" ;;
    1:*) pass "gate exit 1: commit refused" ;;
    130:0:* | 137:0:*) fail "gate exit $grc: a gate that stopped part way refuses the commit" ;;
    130:*"exit $grc"* | 137:*"exit $grc"*)
      pass "gate exit $grc: a gate that stopped part way refuses the commit, naming the code"
      ;;
    3:0:*) fail "gate exit 3: incomplete refuses the commit" ;;
    3:*"x not installed"*)
      # The hint line itself, not a word the refusal line ("... is not installed") also carries.
      if grep -q '^    install each tool named above' <<<"$OUT"; then
        pass "gate exit 3: incomplete refuses, naming the tool and the install hint"
      else
        fail "gate exit 3: incomplete refuses, naming the tool and the install hint (out=$OUT)"
      fi
      ;;
    2:0:*"could not run"*) pass "gate exit 2: warns could not run, commit goes through" ;;
    *) fail "gate exit $grc: verdict handled (rc=$RC out=$OUT)" ;;
  esac
done
# A step the project never configured is said at every commit: the gate passes without it, and its own
# output is not shown when it passes. The build-target step is only some projects', so it is not named.
printf '#!/usr/bin/env bash\nfor s in format lint multiarch; do echo "SKIPPED $s (not configured)"; done\n' >"$R/tools/gate.sh"
chmod +x "$R/tools/gate.sh"
git -C "$R" add tools/gate.sh
OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1)"
RC=$?
l="a passing gate with unconfigured steps: accepted, and the steps are named"
case "$RC:$OUT" in 0:*"without format lint"*) pass "$l" ;; *) fail "$l (rc=$RC $OUT)" ;; esac
case "$OUT" in *multiarch*) fail "the optional build-target step is not named ($OUT)" ;; *) pass "the optional build-target step is not named" ;; esac
: >"$R/tools/multiarch-check.sh"
OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1)"
case "$OUT" in *"without format lint multiarch"*) pass "a project that ships artifacts: the build-target step is named" ;; *) fail "a project that ships artifacts: the build-target step is named ($OUT)" ;; esac
rm "$R/tools/multiarch-check.sh"
# A product ships no check of its own: the profiles it was made with say that it builds artifacts.
printf 'variant: product\nprofiles: service,artifacts\n' >"$R/.template-version"
OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1)"
case "$OUT" in *"without format lint multiarch"*) pass "a product with the artifacts profile: the build-target step is named" ;; *) fail "a product with the artifacts profile: the build-target step is named ($OUT)" ;; esac
rm "$R/.template-version"
printf '#!/usr/bin/env bash\necho "ok format"\n' >"$R/tools/gate.sh"
OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1)"
case "$OUT" in *"not configured"*) fail "every step configured: nothing is said ($OUT)" ;; *) pass "every step configured: nothing is said" ;; esac
git -C "$R" rm -q --cached tools/gate.sh
rm "$R/tools/gate.sh"
git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: drop the gate stub"
mkdir -p "$R/tools"
for grc in 1 3; do
  printf '#!/usr/bin/env bash\necho "prod gate INCOMPLETE"\nexit %s\n' "$grc" >"$R/tools/check-gate.sh"
  git -C "$R" add tools/check-gate.sh
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: check-gate $grc"
  stage "c$grc.txt" 'fine\n'
  OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1)"
  RC=$?
  git -C "$R" reset -q
  git -C "$R" clean -qfd -e .githooks >/dev/null 2>&1
  case "$grc:$RC:$OUT" in
    1:0:*) fail "check-gate exit 1: commit refused" ;;
    1:*) pass "check-gate exit 1: commit refused" ;;
    3:0:*) fail "check-gate exit 3: an incomplete product gate refuses the commit" ;;
    3:*INCOMPLETE*)
      if grep -q '^    install each tool the product gate above names' <<<"$OUT"; then
        pass "check-gate exit 3: an incomplete product gate refuses, naming the install hint"
      else
        fail "check-gate exit 3: an incomplete product gate refuses, naming the install hint ($OUT)"
      fi
      ;;
    *) fail "check-gate exit $grc: verdict handled (rc=$RC out=$OUT)" ;;
  esac
done
git -C "$R" rm -q tools/check-gate.sh
git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: drop the check-gate stub"

# A refusal never suggests bypassing the hooks; the exec-bit hint names the command that
# fixes the staged mode.
mkdir -p "$R/tools"
printf '#!/usr/bin/env bash\necho x\n' >"$R/tools/run.sh"
chmod 644 "$R/tools/run.sh"
git -C "$R" add tools/run.sh
OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1)"
RC=$?
git -C "$R" reset -q
git -C "$R" clean -qfd -e .githooks >/dev/null 2>&1
case "$RC:$OUT" in
  0:*) fail "a non-executable run file is refused" ;;
  *"git update-index --chmod=+x"*) pass "the exec-bit refusal names git update-index --chmod=+x" ;;
  *) fail "the exec-bit refusal names git update-index --chmod=+x ($OUT)" ;;
esac
case "$OUT" in
  *no-verify*) fail "a refusal never suggests bypassing the hooks ($OUT)" ;;
  *) pass "a refusal never suggests bypassing the hooks" ;;
esac
if grep -q 'no-verify' "$HERE/pre-commit"; then fail "the hook never mentions bypassing itself"; else pass "the hook never mentions bypassing itself"; fi
# Without perl, run for real on a PATH that has no perl: the secret check still runs its two grep
# patterns, so a private key block and an AWS access key id are still refused, and the warning
# says the check is narrowed to them, never that it is skipped.
NOPERL="$W/noperl-bin"
mkdir -p "$NOPERL"
OLDIFS="$IFS"
IFS=:
for d in $PATH; do
  [ -d "$d" ] || continue
  for x in "$d"/*; do
    n="${x##*/}"
    case "$n" in perl*) continue ;; esac
    [ -x "$x" ] && [ ! -e "$NOPERL/$n" ] && ln -s "$x" "$NOPERL/$n"
  done
done
IFS="$OLDIFS"
# noperl_run: run the hook on what is staged with perl off PATH; sets RC and OUT, then cleans up.
noperl_run() {
  OUT="$(cd "$R" && PATH="$NOPERL" "$NOPERL/bash" .githooks/pre-commit 2>&1 </dev/null)"
  RC=$?
  git -C "$R" reset -q
  git -C "$R" clean -qfd -e .githooks >/dev/null 2>&1
}
if [ -x "$NOPERL/git" ] && [ ! -e "$NOPERL/perl" ]; then
  stage clean.txt 'fine\n'
  noperl_run
  l="no perl: a clean file is accepted"
  [ "$RC" -eq 0 ] && pass "$l" || fail "$l (rc=$RC out=$OUT)"
  l="no perl: the warning says the secret check is narrowed, and to what"
  case "$OUT" in
    *"perl not found"*"secret check is narrowed"*"private key"*"AWS access key"*) pass "$l" ;;
    *) fail "$l ($OUT)" ;;
  esac
  l="no perl: the warning never says the secret check is skipped"
  case "$OUT" in *skip*secret*) fail "$l ($OUT)" ;; *) pass "$l" ;; esac
  stage pk.txt "-----BEGIN RSA ""PRIVATE KEY-----\nabc\n"
  noperl_run
  l="no perl: a staged private key block is still refused"
  case "$RC:$OUT" in 0:*) fail "$l (rc=0 out=$OUT)" ;; *"possible secret"*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
  stage ak.txt "key = $KEY\n"
  noperl_run
  l="no perl: a staged AWS access key id is still refused"
  case "$RC:$OUT" in 0:*) fail "$l (rc=0 out=$OUT)" ;; *"possible secret"*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
else
  fail "no perl: a PATH without perl could be built ($NOPERL)"
fi

# The checker contract for every shipped checker: 0 passes, 1 refuses, 2 (could not check)
# warns and lets the commit through, any other code refuses. Each runs with stdin closed, so one
# that reads stdin cannot swallow the list of files still to check.
mkdir -p "$R/tools"
for tool in issue-register check-portable-paths gen-agents; do
  for crc in 1 2 5; do
    mkdir -p "$R/tools"
    printf '#!/usr/bin/env bash\necho "ran $*" >>"%s/checker.log"\ncat >/dev/null\nexit %s\n' "$W" "$crc" \
      >"$R/tools/$tool.sh"
    git -C "$R" add "tools/$tool.sh"
    git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: $tool stub $crc"
    : >"$W/checker.log"
    case "$tool" in
      issue-register)
        mkdir -p "$R/sub"
        stage issues.md '# Issues\n'
        stage sub/issues.md '# Issues\n'
        ;;
      check-portable-paths)
        mkdir -p "$R/.claude"
        stage .claude/settings.json '{}\n'
        ;;
      gen-agents)
        mkdir -p "$R/docs/agents"
        stage docs/agents/x.md '# x\n'
        ;;
    esac
    OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1)"
    RC=$?
    git -C "$R" reset -q
    git -C "$R" clean -qfd -e .githooks >/dev/null 2>&1
    case "$crc:$RC:$OUT" in
      1:0:* | 5:0:*) fail "$tool exit $crc: commit refused" ;;
      1:* | 5:*) pass "$tool exit $crc: commit refused" ;;
      2:0:*"could not check"*) pass "$tool exit 2: warns could not check, commit goes through" ;;
      *) fail "$tool exit $crc: verdict handled (rc=$RC out=$OUT)" ;;
    esac
    if [ "$tool" = issue-register ] && [ "$crc" = 2 ]; then
      n="$(grep -c '^ran ' "$W/checker.log")"
      [ "$n" -eq 2 ] && pass "a checker reading stdin does not swallow the files after it" \
        || fail "a checker reading stdin does not swallow the files after it (ran $n of 2)"
    fi
  done
  git -C "$R" rm -q "tools/$tool.sh"
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: drop the $tool stub"
done

# put_stub <tool> <exit code> <log line>: commit a stub checker at tools/<tool>.sh that appends the
# log line (a double-quoted shell word, so it may read the stub's arguments) to $W/checker.log, then
# exits with the code.
put_stub() {
  mkdir -p "$R/tools"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s" >>"%s/checker.log"\nexit %s\n' "$3" "$W" "$2" \
    >"$R/tools/$1.sh"
  git -C "$R" add "tools/$1.sh"
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: $1 stub $2"
  : >"$W/checker.log"
}
# drop_stub <tool>: remove the committed stub.
drop_stub() {
  git -C "$R" rm -q "tools/$1.sh"
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: drop the $1 stub"
}
# hook_run: run the hook on what is staged (sets RC and OUT), then unstage and clean up.
hook_run() {
  OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1 </dev/null)"
  RC=$?
  git -C "$R" reset -q
  git -C "$R" clean -qfd -e .githooks >/dev/null 2>&1
}
# verdict_is <code> <label>: the checker contract for the last hook_run - 0 passes, 2 warns
# "could not check" and passes, any other code refuses.
verdict_is() {
  case "$1:$RC:$OUT" in
    0:0:* | 2:0:*"could not check"*) pass "$2" ;;
    0:* | 2:*) fail "$2 (rc=$RC out=$OUT)" ;;
    *:0:*) fail "$2: refused (rc=0 out=$OUT)" ;;
    *) pass "$2" ;;
  esac
}

# At a superproject root, product-template/ is the seed every new product is copied from; its
# register keeps the placeholder prefix on purpose, so it is never checked as a live register.
put_stub issue-register 0 'ran $2'
mkdir -p "$R/product-template"
stage issues.md '# Issues\n'
stage product-template/issues.md '# Issues\n'
hook_run
if grep -q 'product-template' "$W/checker.log"; then
  fail "the product seed's register is not checked ($(cat "$W/checker.log"))"
elif grep -q 'issues.md' "$W/checker.log"; then
  pass "the product seed's register is not checked; the root register still is"
else
  fail "the root register is still checked ($(cat "$W/checker.log"))"
fi
drop_stub issue-register

# The agent harness settings: a staged .claude/settings.json or settings.local.json runs
# tools/check-hook-timeouts.sh on an export of the index - the staged settings and the hook files
# they name - through the checker contract. No settings file staged: it does not run.
for crc in 1 2 5; do
  put_stub check-hook-timeouts "$crc" 'ran $(cat "$1/.claude/settings.local.json")'
  mkdir -p "$R/.claude"
  stage .claude/settings.local.json '{"staged": 1}\n'
  printf '{"tree": 1}\n' >"$R/.claude/settings.local.json"
  hook_run
  verdict_is "$crc" "check-hook-timeouts exit $crc: the checker contract"
  if [ "$crc" = 1 ]; then
    l="check-hook-timeouts: the refusal names the agent harness settings"
    case "$OUT" in *"agent harness settings"*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
    l="check-hook-timeouts reads the staged settings, not the tree copy"
    case "$(cat "$W/checker.log")" in 'ran {"staged": 1}') pass "$l" ;; *) fail "$l" ;; esac
    : >"$W/checker.log"
    stage ok.txt 'fine\n'
    hook_run
    if [ "$RC" -eq 0 ] && [ ! -s "$W/checker.log" ]; then
      pass "check-hook-timeouts does not run when no settings file is staged"
    else
      fail "check-hook-timeouts does not run when no settings file is staged (rc=$RC)"
    fi
  fi
  drop_stub check-hook-timeouts
done

# gen-agents --check reads the staged briefs and wrappers, from an export of the index: an
# unstaged edit can neither fail nor pass it. The stub reads its repository's top level, as the
# real tool does, and fails on a brief that says "bad".
mkdir -p "$R/tools"
printf '#!/usr/bin/env bash\ncd "$(git rev-parse --show-toplevel)" || exit 2\n! grep -q bad docs/agents/x.md\n' \
  >"$R/tools/gen-agents.sh"
git -C "$R" add tools/gen-agents.sh
git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: a gen-agents stub"
mkdir -p "$R/docs/agents"
stage docs/agents/x.md 'good\n'
printf 'bad\n' >"$R/docs/agents/x.md"
hook_run
[ "$RC" -eq 0 ] && pass "gen-agents: an unstaged bad edit cannot fail the check" \
  || fail "gen-agents: an unstaged bad edit cannot fail the check (rc=$RC out=$OUT)"
mkdir -p "$R/docs/agents"
stage docs/agents/x.md 'bad\n'
printf 'good\n' >"$R/docs/agents/x.md"
hook_run
[ "$RC" -ne 0 ] && pass "gen-agents: an unstaged good edit cannot pass the check" \
  || fail "gen-agents: an unstaged good edit cannot pass the check (rc=$RC out=$OUT)"
drop_stub gen-agents

# A list of staged paths grows with the commit, so it is never piped into `grep -q`: that stops at the
# match, its writer dies of SIGPIPE, and pipefail makes the match read as none.
piped="$(grep -nE 'printf [^|]*"\$[A-Z_]*(STAGED|RAW|SCAN|PATHS)[A-Z_]*"[^|]*\|(.*\|)? *grep -[a-zA-Z]*q' "$HERE/pre-commit")"
if [ -z "$piped" ]; then pass "no list of paths is piped into grep -q"; else fail "no list of paths is piped into grep -q ($piped)"; fi

# The always-on budget: a staged rule (or the budget's conf) runs tools/check-rule-budget.sh on an
# export of the index. Over the budget is a warning, never a refusal - trimming is a decision, not
# a blocked commit - and a staged path that is no rule does not run it.
put_stub check-rule-budget 1 'ran $*'
mkdir -p "$R/.cursor/rules"
stage .cursor/rules/00-x.mdc '---\nalwaysApply: true\n---\n# x\n'
hook_run
l="rule budget: a staged rule over the budget is accepted"
[ "$RC" -eq 0 ] && pass "$l" || fail "$l (rc=$RC out=$OUT)"
l="rule budget: the hook warns that the always-on rules are over their budget"
case "$OUT" in *"always-on rules"*budget*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
l="rule budget: the check reads the staged rules through --rules"
case "$(cat "$W/checker.log")" in "ran --rules "*/.cursor/rules*) pass "$l" ;; *) fail "$l ($(cat "$W/checker.log"))" ;; esac
: >"$W/checker.log"
stage ok.txt 'fine\n'
hook_run
l="rule budget: no rule staged, no budget check"
if [ "$RC" -eq 0 ] && [ ! -s "$W/checker.log" ]; then pass "$l"; else fail "$l (rc=$RC)"; fi
drop_stub check-rule-budget
# The other exits never refuse: 2 (or any other code) says it could not check; 0 says nothing.
for brc in 2 7; do
  put_stub check-rule-budget "$brc" 'ran $*'
  mkdir -p "$R/.cursor/rules"
  stage .cursor/rules/00-x.mdc '---\nalwaysApply: true\n---\n# x\n'
  hook_run
  l="rule budget: exit $brc lets the commit through and says it could not check"
  case "$RC:$OUT" in 0:*"could not check"*"always-on budget"*) pass "$l" ;; *) fail "$l (rc=$RC out=$OUT)" ;; esac
  drop_stub check-rule-budget
done
put_stub check-rule-budget 0 'ran $*'
mkdir -p "$R/.cursor/rules"
stage .cursor/rules/00-x.mdc '---\nalwaysApply: true\n---\n# x\n'
hook_run
l="rule budget: within the budget, the hook says nothing"
if [ "$RC" -eq 0 ] && [ -z "$OUT" ] && [ -s "$W/checker.log" ]; then pass "$l"; else fail "$l (rc=$RC out=$OUT)"; fi
# Only the budget's conf staged: the check runs, reading the staged conf.
: >"$W/checker.log"
mkdir -p "$R/tools"
stage tools/check-rule-budget.conf 'BUDGET_BYTES=10\n'
hook_run
l="rule budget: a staged conf alone runs the check with that conf"
case "$(cat "$W/checker.log")" in *"--conf "*/tools/check-rule-budget.conf*) pass "$l" ;; *) fail "$l ($(cat "$W/checker.log"))" ;; esac
drop_stub check-rule-budget
# Without the tool the hook stays silent about the budget.
mkdir -p "$R/.cursor/rules"
stage .cursor/rules/00-x.mdc '---\nalwaysApply: true\n---\n# x\n'
hook_run
l="rule budget: without tools/check-rule-budget.sh, no budget warning"
case "$RC:$OUT" in 0:*budget*) fail "$l ($OUT)" ;; 0:*) pass "$l" ;; *) fail "$l (rc=$RC out=$OUT)" ;; esac
# With the real checker, where this project ships it: a budget of 10 bytes and one always-on rule.
if [ -f "$HERE/../tools/check-rule-budget.sh" ]; then
  mkdir -p "$R/tools"
  cp "$HERE/../tools/check-rule-budget.sh" "$R/tools/"
  printf 'BUDGET_BYTES=10\n' >"$R/tools/check-rule-budget.conf"
  git -C "$R" add tools/check-rule-budget.sh tools/check-rule-budget.conf
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: the rule budget"
  mkdir -p "$R/.cursor/rules"
  stage .cursor/rules/00-x.mdc '---\nalwaysApply: true\n---\n# a rule well over ten bytes\n'
  hook_run
  l="rule budget: the real check over its budget warns and lets the commit through"
  case "$RC:$OUT" in 0:*"always-on rules"*budget*) pass "$l" ;; *) fail "$l (rc=$RC out=$OUT)" ;; esac
  git -C "$R" rm -q tools/check-rule-budget.sh tools/check-rule-budget.conf
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: drop the rule budget"
fi

# stage_gitlink <path>: stage a gitlink (mode 160000), as a superproject records a product bump.
stage_gitlink() {
  git -C "$R" update-index --add --cacheinfo "160000,1111111111111111111111111111111111111111,$1"
}

# A superproject root's bridge and gitlink checks: a staged agent index file
# (CLAUDE.md or AGENTS.md at any depth) or a staged gitlink runs tools/check-bridge-drift.sh; a
# staged gitlink runs tools/check-gitlinks.sh --index. Both through the checker contract.
for crc in 1 2 5; do
  put_stub check-bridge-drift "$crc" 'ran $*'
  mkdir -p "$R/prod"
  stage prod/CLAUDE.md '# prod\n'
  hook_run
  verdict_is "$crc" "check-bridge-drift exit $crc, a nested CLAUDE.md staged: the checker contract"
  stage AGENTS.md '# agents\n'
  hook_run
  verdict_is "$crc" "check-bridge-drift exit $crc, AGENTS.md staged: the checker contract"
  stage_gitlink prod
  hook_run
  verdict_is "$crc" "check-bridge-drift exit $crc, a gitlink staged: the checker contract"
  if [ "$crc" = 1 ]; then
    l="check-bridge-drift: the refusal names the rule bridge"
    case "$OUT" in *"rule bridge"*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
    : >"$W/checker.log"
    stage ok.txt 'fine\n'
    hook_run
    l="check-bridge-drift does not run without an agent index file or a gitlink staged"
    if [ "$RC" -eq 0 ] && [ ! -s "$W/checker.log" ]; then pass "$l"; else fail "$l (rc=$RC)"; fi
  fi
  drop_stub check-bridge-drift
done
for crc in 1 2 5; do
  put_stub check-gitlinks "$crc" 'ran $*'
  stage_gitlink prod
  hook_run
  verdict_is "$crc" "check-gitlinks exit $crc, a gitlink staged: the checker contract"
  if [ "$crc" = 1 ]; then
    l="check-gitlinks runs with --index, on the staged gitlinks"
    case "$(cat "$W/checker.log")" in 'ran --index') pass "$l" ;; *) fail "$l" ;; esac
    l="check-gitlinks: the refusal names the staged gitlink"
    case "$OUT" in *"staged gitlink"*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
    : >"$W/checker.log"
    mkdir -p "$R/prod"
    stage prod/CLAUDE.md '# prod\n'
    hook_run
    l="check-gitlinks does not run without a gitlink staged"
    if [ "$RC" -eq 0 ] && [ ! -s "$W/checker.log" ]; then pass "$l"; else fail "$l (rc=$RC)"; fi
  fi
  drop_stub check-gitlinks
done

# The gate contract at a superproject root: a staged gitlink whose product changed its
# tools/gate.sh between the recorded commit and the staged one runs tools/check-gate-contract.sh,
# through the checker contract; a bump that leaves the gate alone does not run it. The product is a
# real repository, so the hook can compare the two commits.
GP="$R/gprod"
git init -q -b main "$GP"
mkdir -p "$GP/tools"
printf '#!/usr/bin/env bash\necho "VERDICT: verified"\nexit 0\n' >"$GP/tools/gate.sh"
printf 'a\n' >"$GP/a.txt"
git -C "$GP" add -A && git -C "$GP" -c core.hooksPath=/dev/null commit -q -m "chore: seed"
GP0="$(git -C "$GP" rev-parse HEAD)"
git -C "$R" update-index --add --cacheinfo "160000,$GP0,gprod"
git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: record gprod"
printf 'a2\n' >"$GP/a.txt"
git -C "$GP" add -A && git -C "$GP" -c core.hooksPath=/dev/null commit -q -m "chore: no gate change"
GP_SAME="$(git -C "$GP" rev-parse HEAD)"
printf '#!/usr/bin/env bash\necho changed\necho "VERDICT: verified"\nexit 0\n' >"$GP/tools/gate.sh"
git -C "$GP" add -A && git -C "$GP" -c core.hooksPath=/dev/null commit -q -m "chore: gate change"
GP_GATE="$(git -C "$GP" rev-parse HEAD)"
for crc in 1 2 5; do
  put_stub check-gate-contract "$crc" 'ran $*'
  git -C "$R" update-index --cacheinfo "160000,$GP_GATE,gprod"
  hook_run
  l="check-gate-contract runs for a bump that changes the product's gate"
  if grep -q '^ran' "$W/checker.log"; then pass "$l (exit $crc)"; else fail "$l (exit $crc)"; fi
  verdict_is "$crc" "check-gate-contract exit $crc, a bump that changes the gate: the checker contract"
  if [ "$crc" = 1 ]; then
    l="check-gate-contract: the refusal names the gate contract"
    case "$OUT" in *"gate contract"*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
    : >"$W/checker.log"
    git -C "$R" update-index --cacheinfo "160000,$GP_SAME,gprod"
    hook_run
    l="check-gate-contract does not run for a bump that leaves the gate alone"
    if [ "$RC" -eq 0 ] && [ ! -s "$W/checker.log" ]; then pass "$l"; else fail "$l (rc=$RC)"; fi
  fi
  drop_stub check-gate-contract
done
# The safe paths: a product recorded for the first time, and a gitlink whose folder is not a
# repository git can compare in, both count as a changed gate; and git's own hook variables
# (GIT_DIR, GIT_INDEX_FILE, exported to every hook) never turn the comparison into an error.
put_stub check-gate-contract 0 'ran $*'
git -C "$R" update-index --add --cacheinfo "160000,$GP_SAME,gprod-new"
hook_run
l="check-gate-contract runs for a product recorded for the first time"
if grep -q '^ran' "$W/checker.log"; then pass "$l"; else fail "$l (rc=$RC out=$OUT)"; fi
: >"$W/checker.log"
git -C "$R" update-index --add --cacheinfo "160000,$GP0,gghost"
git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: record gghost"
mkdir -p "$R/gghost"
git -C "$R" update-index --cacheinfo "160000,$GP_SAME,gghost"
hook_run
l="check-gate-contract runs when the gitlink's folder is not a repository to compare in"
if grep -q '^ran' "$W/checker.log"; then pass "$l"; else fail "$l (rc=$RC out=$OUT)"; fi
: >"$W/checker.log"
git -C "$R" update-index --cacheinfo "160000,$GP_SAME,gprod"
OUT="$(cd "$R" && GIT_DIR="$R/.git" GIT_INDEX_FILE="$R/.git/index" bash .githooks/pre-commit 2>&1 </dev/null)"
RC=$?
git -C "$R" reset -q
l="with GIT_DIR and GIT_INDEX_FILE exported, a bump that leaves the gate alone does not run it"
if [ "$RC" -eq 0 ] && [ ! -s "$W/checker.log" ]; then pass "$l"; else fail "$l (rc=$RC $(cat "$W/checker.log"))"; fi
git -C "$R" rm -q --cached gghost
git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: drop gghost"
rmdir "$R/gghost"
drop_stub check-gate-contract
# With the real checker, where this project ships it: a planted gate that fails without its
# toolchain (exit 1 where the contract wants 3 or 0) is refused.
if [ -f "$HERE/../tools/check-gate-contract.sh" ]; then
  mkdir -p "$R/tools"
  cp "$HERE/../tools/check-gate-contract.sh" "$R/tools/"
  git -C "$R" add tools/check-gate-contract.sh
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: the gate contract checker"
  printf '#!/usr/bin/env bash\necho "VERDICT: finding"\nexit 1\n' >"$GP/tools/gate.sh"
  git -C "$GP" add -A && git -C "$GP" -c core.hooksPath=/dev/null commit -q -m "chore: a bad gate"
  git -C "$R" update-index --cacheinfo "160000,$(git -C "$GP" rev-parse HEAD),gprod"
  hook_run
  l="a bump to a product gate that breaks the contract is refused"
  case "$RC:$OUT" in 0:*) fail "$l (rc=0 out=$OUT)" ;; *"gate contract"*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
  git -C "$R" rm -q tools/check-gate-contract.sh
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: drop the gate contract checker"
fi
git -C "$R" rm -q --cached gprod
git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: drop gprod"
rm -rf "$GP"

# A rule's dated current-state block names the workflows on disk: staging a workflow file or rule
# 16 runs tools/check-current-state.sh on an export of the index (--root), through the checker
# contract. Staging anything else does not run it.
for crc in 1 2 5; do
  put_stub check-current-state "$crc" 'ran $1 $(ls "$2/.github/workflows" 2>/dev/null)'
  mkdir -p "$R/.github/workflows"
  stage .github/workflows/ci.yml 'name: ci\n'
  hook_run
  verdict_is "$crc" "check-current-state exit $crc, a workflow staged: the checker contract"
  if [ "$crc" = 1 ]; then
    l="check-current-state reads the staged tree through --root"
    case "$(cat "$W/checker.log")" in 'ran --root ci.yml') pass "$l" ;; *) fail "$l ($(cat "$W/checker.log"))" ;; esac
    l="check-current-state: the refusal names the current-state block"
    case "$OUT" in *"current-state block"*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
    : >"$W/checker.log"
    mkdir -p "$R/.cursor/rules"
    stage .cursor/rules/16-delivery-and-ci.mdc '# 16\n'
    hook_run
    l="check-current-state runs when rule 16 is staged"
    if [ "$RC" -ne 0 ] && [ -s "$W/checker.log" ]; then pass "$l"; else fail "$l (rc=$RC)"; fi
    : >"$W/checker.log"
    stage ok.txt 'fine\n'
    hook_run
    l="check-current-state does not run without a workflow or rule 16 staged"
    if [ "$RC" -eq 0 ] && [ ! -s "$W/checker.log" ]; then pass "$l"; else fail "$l (rc=$RC)"; fi
  fi
  drop_stub check-current-state
done
# With the real checker, where this project ships it: a block naming a workflow that is not there
# is refused; a block still holding a fill marker cannot be judged, so the hook warns.
if [ -f "$HERE/../tools/check-current-state.sh" ]; then
  mkdir -p "$R/tools"
  cp "$HERE/../tools/check-current-state.sh" "$R/tools/"
  git -C "$R" add tools/check-current-state.sh
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: the current-state checker"
  mkdir -p "$R/.cursor/rules"
  stage .cursor/rules/16-delivery-and-ci.mdc '# 16\n\n## Current state (2026-01-01)\n\nCI runs `ci.yml`.\n'
  hook_run
  l="a current-state block naming a missing workflow is refused"
  case "$RC:$OUT" in 0:*) fail "$l (rc=0 out=$OUT)" ;; *"current-state block"*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
  mkdir -p "$R/.cursor/rules"
  stage .cursor/rules/16-delivery-and-ci.mdc "# 16\n\n## Current state (2026-01-01)\n\n<<""FILL: the workflows>>\n"
  hook_run
  l="a current-state block still holding a fill marker warns and lets the commit through"
  case "$RC:$OUT" in 0:*"could not check"*) pass "$l" ;; *) fail "$l (rc=$RC out=$OUT)" ;; esac
  # The check reads the index, not the disk: a workflow taken out of the index but left on disk
  # is gone for the commit, so a block still naming it is refused; and an unstaged edit to rule 16
  # is not what the commit records, so it is not judged.
  mkdir -p "$R/.github/workflows" "$R/.cursor/rules"
  printf 'name: ci\n' >"$R/.github/workflows/ci.yml"
  printf '# 16\n\n## Current state (2026-01-01)\n\nCI runs `ci.yml`.\n' \
    >"$R/.cursor/rules/16-delivery-and-ci.mdc"
  git -C "$R" add .github/workflows/ci.yml .cursor/rules/16-delivery-and-ci.mdc
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: a workflow and its block"
  git -C "$R" rm -q --cached .github/workflows/ci.yml
  OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1 </dev/null)"
  RC=$?
  git -C "$R" reset -q
  l="a workflow taken out of the index but left on disk, still named by rule 16, is refused"
  case "$RC:$OUT" in 0:*) fail "$l (rc=0 out=$OUT)" ;; *"current-state block"*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
  printf 'on: push\n' >>"$R/.github/workflows/ci.yml"
  git -C "$R" add .github/workflows/ci.yml
  printf '# 16\n\n## Current state (2026-01-01)\n\nCI runs `missing.yml`.\n' \
    >"$R/.cursor/rules/16-delivery-and-ci.mdc"
  OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1 </dev/null)"
  RC=$?
  git -C "$R" reset -q
  git -C "$R" checkout -q -- .github/workflows/ci.yml .cursor/rules/16-delivery-and-ci.mdc
  l="an unstaged edit to rule 16 is not judged"
  [ "$RC" -eq 0 ] && pass "$l" || fail "$l (rc=$RC out=$OUT)"
  git -C "$R" rm -q .github/workflows/ci.yml .cursor/rules/16-delivery-and-ci.mdc
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: drop the workflow and its block"
  git -C "$R" rm -q tools/check-current-state.sh
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m "chore: drop the current-state checker"
fi

# Forward-only migrations (rule 16). A migration is compared with the DEFAULT branch, not
# HEAD: one added on this branch may still be edited before it merges; one already on the default
# branch is never edited, renamed or deleted. The default branch comes from a `default-branch:`
# key in tools/gate.conf, else origin's HEAD branch, else main; a branch that does not exist falls
# back to HEAD, and the hook says so. A `migrations-exempt:` glob is skipped.
G() { git -C "$R" -c core.hooksPath=/dev/null "$@"; }
conf() { # conf <gate.conf body>: commit tools/gate.conf with the body
  mkdir -p "$R/tools"
  printf '%b' "$1" >"$R/tools/gate.conf"
  G add tools/gate.conf
  G commit -q -m "chore: gate.conf"
}
# mig <expect ok|refused> <label>: run the hook on what is staged; sets OUT.
mig() {
  OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1 </dev/null)"
  RC=$?
  if { [ "$1" = ok ] && [ "$RC" -eq 0 ]; } || { [ "$1" = refused ] && [ "$RC" -ne 0 ]; }; then
    pass "$2"
  else
    fail "$2 (rc=$RC out=$OUT)"
  fi
  G reset -q
  G checkout -q -- . 2>/dev/null
  git -C "$R" clean -qfd -e .githooks -e tools >/dev/null 2>&1
}
PRE_MIG="$(G rev-parse HEAD)"
conf 'migrations-dir: db/migrations\n'
mkdir -p "$R/db/migrations"
printf 'create table a (id int);\n' >"$R/db/migrations/001.sql"
printf 'create view v as select 1;\n' >"$R/db/migrations/R__v.sql"
G add db/migrations
G commit -q -m "feat: m1"
G checkout -q -b feature
printf 'create table b (id int);\n' >"$R/db/migrations/002.sql"
G add db/migrations/002.sql
G commit -q -m "feat: m2 on the branch"

printf 'create table a (id bigint);\n' >"$R/db/migrations/001.sql"
G add db/migrations/001.sql
mig refused "migrations: an edit of one on the default branch is refused"
G rm -q db/migrations/001.sql
mig refused "migrations: a deletion of one on the default branch is refused, staged alone"
G mv db/migrations/001.sql db/migrations/001b.sql
mig refused "migrations: a rename of one on the default branch is refused"
printf 'create table b (id bigint);\n' >"$R/db/migrations/002.sql"
G add db/migrations/002.sql
mig ok "migrations: one added on this branch may still be edited before it merges"
printf 'create table c (id int);\n' >"$R/db/migrations/003.sql"
G add db/migrations/003.sql
mig ok "migrations: a new one is accepted"
printf 'create table a (id bigint);\n' >"$R/db/migrations/001.sql"
G commit -q -am "chore: an edit that skipped the hook"
G checkout -q main -- db/migrations/001.sql
mig ok "migrations: restoring the default branch's content is accepted"
G reset -q --hard HEAD~1

conf 'migrations-dir: db/migrations\nmigrations-exempt: db/migrations/R__*\n'
printf 'create view v as select 2;\n' >"$R/db/migrations/R__v.sql"
G add db/migrations/R__v.sql
mig ok "migrations: a path matching migrations-exempt is skipped"
printf 'create table a (id bigint);\n' >"$R/db/migrations/001.sql"
G add db/migrations/001.sql
mig refused "migrations: migrations-exempt skips only what it matches"

G branch -q trunk "$PRE_MIG"
conf 'migrations-dir: db/migrations\ndefault-branch: trunk\n'
printf 'create table a (id bigint);\n' >"$R/db/migrations/001.sql"
G add db/migrations/001.sql
mig ok "migrations: default-branch in gate.conf names the branch compared with"

G update-ref refs/remotes/origin/trunk "$PRE_MIG"
G symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
conf 'migrations-dir: db/migrations\n'
G branch -q -D trunk
printf 'create table a (id bigint);\n' >"$R/db/migrations/001.sql"
G add db/migrations/001.sql
mig ok "migrations: with no default-branch key, origin's HEAD branch is compared with"
G symbolic-ref -d refs/remotes/origin/HEAD
G update-ref -d refs/remotes/origin/trunk

conf 'migrations-dir: db/migrations\ndefault-branch: no-such-branch\n'
printf 'create table b (id bigint);\n' >"$R/db/migrations/002.sql"
G add db/migrations/002.sql
mig refused "migrations: a default branch that does not exist falls back to HEAD"
l="migrations: the fallback to HEAD is said, naming the missing branch"
case "$OUT" in *no-such-branch*HEAD*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
# The gate.conf keys are read from the index, never the working tree: an unstaged edit of
# gate.conf can neither switch the migration check off nor on.
conf 'migrations-dir: db/migrations\n'
printf 'migrations-dir: elsewhere\n' >"$R/tools/gate.conf"
printf 'create table a (id bigint);\n' >"$R/db/migrations/001.sql"
G add db/migrations/001.sql
mig refused "gate.conf: an unstaged edit that drops migrations-dir does not switch the check off"
conf 'default-branch: main\n'
printf 'migrations-dir: db/migrations\n' >"$R/tools/gate.conf"
printf 'create table a (id bigint);\n' >"$R/db/migrations/001.sql"
G add db/migrations/001.sql
mig ok "gate.conf: an unstaged edit that adds migrations-dir does not switch the check on"
G checkout -q main
G branch -q -D feature
G rm -q -r db tools/gate.conf
G commit -q -m "chore: drop the migrations"

# A staged hook runs its own test: a staged .githooks/<name> or .githooks/<name>.test.sh
# runs .githooks/<name>.test.sh from an export of the index, stdin closed. When every staged path
# is a test and only those tests fail, that is the red step of strict TDD: the hook accepts it and
# records its verdict in <git dir>/template-red-step, and commit-msg refuses that verdict unless
# the subject's type is test.
cp "$HERE/commit-msg" "$R/.githooks/commit-msg"
G add .githooks/commit-msg
G commit -q -m "chore: the commit-msg hook"
VERDICT_FILE="$(git -C "$R" rev-parse --absolute-git-dir)/template-red-step"
# demo_test <exit code>: write .githooks/demo.test.sh, which logs where it ran and git's hook
# variables, then exits with the code.
demo_test() {
  {
    printf '#!/usr/bin/env bash\n'
    printf 'printf "%%s|%%s|%%s\\n" "$PWD" "${GIT_DIR-}" "${GIT_INDEX_FILE-}" '
    printf '>>"%s/demo.log"\n' "$W"
    printf '[ -z "${GIT_AUTHOR_NAME-}${GIT_AUTHOR_EMAIL-}${GIT_AUTHOR_DATE-}" ] || echo leak >>"%s/leak.log"\n' "$W"
    printf 'echo DEMO-%s\nexit %s\n' "$1" "$1"
  } >"$R/.githooks/demo.test.sh"
  chmod +x "$R/.githooks/demo.test.sh"
}
: >"$W/demo.log"
demo_test 1
printf '#!/usr/bin/env bash\nexit 0\n' >"$R/.githooks/demo"
chmod +x "$R/.githooks/demo"
G add .githooks/demo .githooks/demo.test.sh
OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1 </dev/null)"
RC=$?
case "$RC:$OUT" in
  0:*) fail "a staged hook whose test fails is refused ($OUT)" ;;
  *DEMO-1*) pass "a staged hook whose test fails is refused, showing the test's output" ;;
  *) fail "a staged hook whose test fails is refused, showing the test's output ($OUT)" ;;
esac
l="the hook's test ran from an export of the index, not the working tree"
case "$(cat "$W/demo.log")" in "$R|"* | '') fail "$l ($(cat "$W/demo.log"))" ;; *) pass "$l" ;; esac
# git exports the commit's own author to the hook; a test's scratch commits must not take it.
l="the hook's test does not inherit the author of the commit being made"
[ -e "$W/leak.log" ] && fail "$l" || pass "$l"
l="a refused run records no red verdict"
[ -f "$VERDICT_FILE" ] && fail "$l" || pass "$l"
G reset -q
G rm -q --cached .githooks/demo >/dev/null 2>&1
rm -f "$R/.githooks/demo"

demo_test 0
G add .githooks/demo.test.sh
demo_test 1
: >"$W/demo.log"
OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1 </dev/null)"
RC=$?
l="the staged copy of a hook test runs, not the tree copy"
if [ "$RC" -eq 0 ] && [ -s "$W/demo.log" ]; then pass "$l"; else fail "$l (rc=$RC $OUT)"; fi
G reset -q

demo_test 1
G add .githooks/demo.test.sh
OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1 </dev/null)"
RC=$?
l="only a failing test staged: accepted as the red step"
case "$RC:$OUT" in 0:*"red step"*) pass "$l" ;; *) fail "$l (rc=$RC $OUT)" ;; esac
l="the red step records its verdict: the staged tree and the failing test"
if grep -qx "tree: $(git -C "$R" write-tree)" "$VERDICT_FILE" 2>/dev/null \
  && grep -q '^tests:.*\.githooks/demo\.test\.sh' "$VERDICT_FILE"; then
  pass "$l"
else
  fail "$l ($(cat "$VERDICT_FILE" 2>/dev/null))"
fi
printf 'fine\n' >"$R/other.txt"
G add other.txt
OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1 </dev/null)"
RC=$?
l="a failing test staged with other paths is refused, not the red step"
if [ "$RC" -ne 0 ] && [ ! -f "$VERDICT_FILE" ]; then pass "$l"; else fail "$l (rc=$RC $OUT)"; fi
G reset -q -- other.txt
rm -f "$R/other.txt"

# A real commit through both hooks.
: >"$W/demo.log"
HEAD0="$(G rev-parse HEAD)"
# hooked_commit <subject>: git commit through both hooks; sets OUT and RC.
hooked_commit() {
  OUT="$(git -C "$R" -c core.hooksPath=.githooks commit -q -m "$1" 2>&1 </dev/null)"
  RC=$?
}
hooked_commit "feat: add the demo"
l="git commit: the red step under a feat subject is refused by commit-msg"
if [ "$RC" -ne 0 ] && [ "$(G rev-parse HEAD)" = "$HEAD0" ]; then
  case "$OUT" in *"red step"*) pass "$l" ;; *) fail "$l, naming the red step ($OUT)" ;; esac
else
  fail "$l (rc=$RC $OUT)"
fi
l="git commit: the hook's test ran without git's hook variables"
case "$(cat "$W/demo.log")" in *"||") pass "$l" ;; *) fail "$l ($(cat "$W/demo.log"))" ;; esac
hooked_commit "test: the demo fails first"
l="git commit: the red step under a test subject is committed"
if [ "$RC" -eq 0 ] && [ "$(G rev-parse HEAD)" != "$HEAD0" ]; then pass "$l"; else fail "$l $OUT"; fi
l="git commit: commit-msg consumed the verdict"
[ -f "$VERDICT_FILE" ] && fail "$l" || pass "$l"

demo_test 0
G add .githooks/demo.test.sh
hooked_commit "fix: the demo passes"
l="git commit: a passing hook test is committed under any type"
if [ "$RC" -eq 0 ]; then pass "$l"; else fail "$l (rc=$RC $OUT)"; fi
G rm -q .githooks/demo.test.sh .githooks/commit-msg
G commit -q -m "chore: drop the demo"

# File locks of other sessions (multi-session): with tools/ledger-claims.sh and a ledger at
# the workspace root, a staged path whose file lock another prompt holds is refused when
# LEDGER_PROMPT names this session's prompt; with LEDGER_PROMPT unset, the hook warns and lists the
# locked staged paths. The lock key is ledger-claims.sh's own: the first 16 hex characters of the
# SHA-1 of the workspace-relative path, a product's linked worktree folded onto the product. The
# real ledger-claims.sh takes the locks when it ships beside this hook; otherwise the test makes
# the lock directories itself and the hook only needs the file to exist. ledger-claims.sh ships
# only at the workspace root - a product of a superproject never carries it - so the fixtures put
# it there alone, and the hook must look for it at the root, not in the committing repository.
if [ -f "$HERE/../tools/workspace-root.sh" ]; then
  REAL_CLAIMS=0
  [ -f "$HERE/../tools/ledger-claims.sh" ] && REAL_CLAIMS=1
  # lock_ws <workspace root>: give the workspace root ledger-claims.sh (untracked until a
  # lock_repo of the same folder commits its tools/).
  lock_ws() {
    mkdir -p "$1/tools"
    if [ "$REAL_CLAIMS" -eq 1 ]; then
      cp "$HERE/../tools/ledger-claims.sh" "$1/tools/"
    else
      printf '#!/usr/bin/env bash\nexit 2\n' >"$1/tools/ledger-claims.sh"
    fi
  }
  # lock_repo <repo>: give the repository the hook and workspace-root.sh, as every repository
  # that runs the hook ships them, and commit its tools/.
  lock_repo() {
    mkdir -p "$1/tools" "$1/.githooks"
    cp "$HERE/pre-commit" "$1/.githooks/pre-commit"
    cp "$HERE/../tools/workspace-root.sh" "$1/tools/"
    git -C "$1" add .githooks/pre-commit tools
    git -C "$1" -c core.hooksPath=/dev/null commit -q -m "chore: the lock tools"
  }
  # take <workspace-relative path> <prompt>: lock the path in $R's ledger for the prompt.
  take() {
    mkdir -p "$R/.cursor/ledger/locks"
    if [ "$REAL_CLAIMS" -eq 1 ]; then
      bash "$HERE/../tools/ledger-claims.sh" --root "$R" --take "$1" --prompt "$2" >/dev/null 2>&1
    else
      if command -v shasum >/dev/null 2>&1; then k="$(printf '%s' "$1" | shasum)"; else
        k="$(printf '%s' "$1" | sha1sum)"
      fi
      k="$(cut -c1-16 <<<"$k")"
      mkdir -p "$R/.cursor/ledger/locks/file-$k"
      printf 'path: %s\nprompt: %s\nstate: editing\nheartbeat: %s\n' "$1" "$2" "$(date +%s)" \
        >"$R/.cursor/ledger/locks/file-$k/meta"
    fi
  }
  # lockrun <expect ok|refused> <label> <repo> [LEDGER_PROMPT]: run the repo's hook; sets OUT.
  lockrun() {
    if [ $# -ge 4 ]; then
      OUT="$(cd "$3" && LEDGER_PROMPT="$4" bash .githooks/pre-commit 2>&1 </dev/null)"
    else
      OUT="$(cd "$3" && env -u LEDGER_PROMPT bash .githooks/pre-commit 2>&1 </dev/null)"
    fi
    RC=$?
    if { [ "$1" = ok ] && [ "$RC" -eq 0 ]; } || { [ "$1" = refused ] && [ "$RC" -ne 0 ]; }; then
      pass "$2"
    else
      fail "$2 (rc=$RC out=$OUT)"
    fi
  }
  lock_ws "$R"
  lock_repo "$R"
  take x.txt other
  take sub/z.txt other
  take mine.txt me
  printf 'x\n' >"$R/x.txt"
  G add x.txt
  lockrun refused "locks: a staged path locked by another prompt is refused" "$R" me
  case "$OUT" in
    *x.txt*other*) pass "locks: the refusal names the path and the holding prompt" ;;
    *) fail "locks: the refusal names the path and the holding prompt ($OUT)" ;;
  esac
  lockrun ok "locks: a path locked by this session's own prompt is accepted" "$R" other
  lockrun ok "locks: LEDGER_PROMPT unset, a locked path is accepted" "$R"
  l="locks: LEDGER_PROMPT unset, the warning lists the locked path"
  case "$OUT" in *LEDGER_PROMPT*x.txt*other*) pass "$l" ;; *) fail "$l ($OUT)" ;; esac
  G reset -q
  mkdir -p "$R/sub"
  printf 'z\n' >"$R/sub/z.txt"
  printf 'm\n' >"$R/mine.txt"
  G add sub/z.txt mine.txt
  lockrun refused "locks: a nested path is keyed by its full path" "$R" me
  l="locks: this prompt's own lock is not reported"
  case "$OUT" in *mine.txt*) fail "$l ($OUT)" ;; *) pass "$l" ;; esac
  G reset -q
  printf 'y\n' >"$R/y.txt"
  G add y.txt
  lockrun ok "locks: an unlocked path is accepted" "$R" me
  l="locks: an unlocked path draws no warning"
  case "$OUT" in *lock*) fail "$l ($OUT)" ;; *) pass "$l" ;; esac
  G reset -q
  rm -rf "$R/.cursor/ledger" "$R/x.txt" "$R/y.txt" "$R/mine.txt" "$R/sub"

  # A product of a superproject, and a linked worktree of that product, key a path on the
  # product's own checkout, as ledger-claims.sh folds it. The product carries the hook and
  # workspace-root.sh; ledger-claims.sh sits at the workspace root only.
  WSR="$W/ws"
  PRD="$W/prd-origin"
  git init -q -b main "$PRD"
  printf 'a\n' >"$PRD/a.txt"
  git -C "$PRD" add a.txt
  git -C "$PRD" -c core.hooksPath=/dev/null commit -q -m "chore: seed"
  git init -q -b main "$WSR"
  git -C "$WSR" -c protocol.file.allow=always submodule add -q "$PRD" prod >/dev/null 2>&1
  git -C "$WSR" -c core.hooksPath=/dev/null commit -q -m "chore: add prod"
  lock_ws "$WSR"
  lock_repo "$WSR/prod"
  git -C "$WSR/prod" worktree add -q -b seat "$WSR/prod-seat" >/dev/null 2>&1
  R_SAVED="$R"
  R="$WSR"
  take prod/a.txt other
  R="$R_SAVED"
  printf 'a2\n' >"$WSR/prod/a.txt"
  git -C "$WSR/prod" add a.txt
  lockrun refused "locks: in a product, the path is keyed under the product's folder" "$WSR/prod" me
  git -C "$WSR/prod" reset -q
  printf 'a3\n' >"$WSR/prod-seat/a.txt"
  git -C "$WSR/prod-seat" add a.txt
  lockrun refused "locks: in a product's linked worktree, the path folds onto the product" \
    "$WSR/prod-seat" me
  git -C "$WSR/prod-seat" reset -q
  # A workspace with a ledger but without ledger-claims.sh is not a multi-session workspace: no
  # lock check runs, so a lock left in its ledger refuses nothing and draws no warning.
  mv "$WSR/tools/ledger-claims.sh" "$WSR/tools/ledger-claims.sh.off"
  printf 'a4\n' >"$WSR/prod/a.txt"
  git -C "$WSR/prod" add a.txt
  lockrun ok "locks: a workspace without ledger-claims.sh runs no lock check" "$WSR/prod" me
  l="locks: a workspace without ledger-claims.sh draws no lock warning"
  case "$OUT" in *lock*) fail "$l ($OUT)" ;; *) pass "$l" ;; esac
  lockrun ok "locks: no ledger-claims.sh and LEDGER_PROMPT unset, no lock check" "$WSR/prod"
  l="locks: no ledger-claims.sh and LEDGER_PROMPT unset, no lock warning"
  case "$OUT" in *lock*) fail "$l ($OUT)" ;; *) pass "$l" ;; esac
  # The tool counts only at the workspace root: a copy inside the product does not make the
  # workspace a multi-session one, so a lock in the root's ledger still refuses nothing there.
  mkdir -p "$WSR/prod/tools"
  cp "$WSR/tools/ledger-claims.sh.off" "$WSR/prod/tools/ledger-claims.sh"
  lockrun ok "locks: ledger-claims.sh in the product only runs no lock check" "$WSR/prod" me
  l="locks: ledger-claims.sh in the product only draws no lock warning"
  case "$OUT" in *lock*) fail "$l ($OUT)" ;; *) pass "$l" ;; esac
  rm -f "$WSR/prod/tools/ledger-claims.sh"
  git -C "$WSR/prod" reset -q
  mv "$WSR/tools/ledger-claims.sh.off" "$WSR/tools/ledger-claims.sh"
  # Without workspace-root.sh the hook cannot find the root: no lock check, no output at all, so
  # an empty root never becomes a /tools/... path or a refusal.
  mv "$WSR/prod/tools/workspace-root.sh" "$WSR/prod/tools/workspace-root.sh.off"
  printf 'a5\n' >"$WSR/prod/a.txt"
  git -C "$WSR/prod" add a.txt
  lockrun ok "locks: no workspace-root.sh, no lock check" "$WSR/prod" me
  l="locks: no workspace-root.sh, the hook prints nothing"
  [ -z "$OUT" ] && pass "$l" || fail "$l ($OUT)"
  git -C "$WSR/prod" reset -q
  mv "$WSR/prod/tools/workspace-root.sh.off" "$WSR/prod/tools/workspace-root.sh"
  rm -rf "$WSR/.cursor/ledger"
  lockrun ok "locks: no ledger at the workspace root, no lock check" "$WSR/prod" me
  G rm -q -r tools
  G rm -q --cached .githooks/pre-commit
  G commit -q -m "chore: drop the lock tools"
  # The workspace resolver runs with stdin closed, as every checker does: one that reads stdin
  # must never swallow the caller's input or wait on it. The stub counts what it was given.
  mkdir -p "$R/tools"
  printf '#!/usr/bin/env bash\nwc -c >"%s/ws-stdin.log"\nexit 1\n' "$W" >"$R/tools/workspace-root.sh"
  printf '#!/usr/bin/env bash\nexit 2\n' >"$R/tools/ledger-claims.sh"
  stage ws.txt 'ws\n'
  OUT="$(cd "$R" && printf 'caller input\n' | bash .githooks/pre-commit 2>&1)"
  l="locks: the workspace resolver runs with stdin closed"
  [ "$(tr -d ' ' <"$W/ws-stdin.log" 2>/dev/null)" = 0 ] && pass "$l" \
    || fail "$l (it read $(tr -d ' ' <"$W/ws-stdin.log" 2>/dev/null) bytes)"
  git -C "$R" reset -q
  rm -rf "$R/tools" "$R/ws.txt" "$W/ws-stdin.log"
fi

# The git identity (check 15). It comes before the rest, so a commit that stages nothing is held to
# it too, and it reads the author variables exported above: t <t@t.test> is this commit's author.
if [ -f "$HERE/../tools/git-identity.sh" ]; then
  mkdir -p "$R/tools"
  cp "$HERE/../tools/git-identity.sh" "$HERE/../tools/workspace-root.sh" "$R/tools/"
  hook() {
    OUT="$(cd "$R" && bash .githooks/pre-commit 2>&1 </dev/null)"
    RC=$?
  }
  record() { (cd "$R" && bash tools/git-identity.sh --set --ssh-key none "$@") >/dev/null 2>&1; }
  hook
  l="identity: none recorded, refused even with nothing staged"
  case "$RC:$OUT" in 1:*"no git identity"*) pass "$l" ;; *) fail "$l (rc=$RC $OUT)" ;; esac
  record --name t --email t@t.test --github-user t-gh
  hook
  l="identity: the recorded author commits"
  [ "$RC" -eq 0 ] && pass "$l" || fail "$l (rc=$RC $OUT)"
  record --name Else --email else@t.test
  hook
  l="identity: another author is refused, both named"
  case "$RC:$OUT" in 1:*"t <t@t.test>"*"Else <else@t.test>"*) pass "$l" ;; *) fail "$l (rc=$RC $OUT)" ;; esac
  record --name t --email t@t.test
  git -C "$R" add -f .git-identity
  hook
  l="identity: the file itself is refused by name"
  case "$RC:$OUT" in 1:*".git-identity"*) pass "$l" ;; *) fail "$l (rc=$RC $OUT)" ;; esac
  git -C "$R" reset -q
  rm -rf "$R/tools" "$R/.git-identity"
fi

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (pre-commit.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (pre-commit.test.sh)"
  exit 1
fi
