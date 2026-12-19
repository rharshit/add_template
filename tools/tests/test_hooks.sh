#!/usr/bin/env bash
#
# test_hooks.sh - behavioural tests for the git hooks shipped in every variant.
#
# The three copies (single-repo, superproject, superproject/product-template) are byte-identical,
# so each case runs against all three: a copy that drifted would fail here before the sync check.
#
# Run:  bash tools/tests/test_hooks.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_ROOT="$(cd "$TESTS_DIR/../.." && pwd)"
COPIES="single-repo superproject superproject/product-template"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}

SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/hooks-test.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT

# msg_rc <hook> <message>: run a commit-msg hook on a message; sets RC and ERR.
msg_rc() {
  printf '%s\n' "$2" >"$SCRATCH/msg"
  ERR="$(bash "$1" "$SCRATCH/msg" 2>&1 >/dev/null)"
  RC=$?
}

echo "test_hooks.sh"

for c in $COPIES; do
  hook="$TEMPLATE_ROOT/$c/.githooks/commit-msg"

  msg_rc "$hook" "feat(auth): add token rotation"
  [ "$RC" -eq 0 ] && pass "$c commit-msg: plain subject accepted" || fail "$c commit-msg: plain subject accepted ($ERR)"

  msg_rc "$hook" "$(printf 'fix: a thing\n\nBody.\n\nCo-Authored-By: Some Tool <noreply@example.com>')"
  [ "$RC" -ne 0 ] && pass "$c commit-msg: co-author trailer refused" || fail "$c commit-msg: co-author trailer refused"

  msg_rc "$hook" "$(printf 'fix: a thing\n\nco-authored-by: x <x@example.com>')"
  [ "$RC" -ne 0 ] && pass "$c commit-msg: lower-case trailer refused" || fail "$c commit-msg: lower-case trailer refused"

  msg_rc "$hook" "$(printf 'docs: a thing\n\nGenerated with Some Tool')"
  [ "$RC" -ne 0 ] && pass "$c commit-msg: generated-with line refused" || fail "$c commit-msg: generated-with line refused"

  msg_rc "$hook" "$(printf 'docs: explain the co-author policy\n\nThe body may discuss attribution trailers in prose.')"
  [ "$RC" -eq 0 ] && pass "$c commit-msg: prose about attribution accepted" || fail "$c commit-msg: prose about attribution accepted ($ERR)"

  # With perl absent the emoji check cannot run; the hook must say so, not skip silently.
  mkdir -p "$SCRATCH/noperl"
  for t in bash grep sed head wc tr cat printf; do
    p="$(command -v "$t" 2>/dev/null)" && ln -sf "$p" "$SCRATCH/noperl/$t"
  done
  printf 'feat: add x\n' >"$SCRATCH/msg"
  ERR="$(PATH="$SCRATCH/noperl" "$SCRATCH/noperl/bash" "$hook" "$SCRATCH/msg" 2>&1 >/dev/null)"
  RC=$?
  case "$ERR" in
    *perl*) pass "$c commit-msg: warns when perl is missing" ;;
    *) fail "$c commit-msg: warns when perl is missing (rc=$RC err=$ERR)" ;;
  esac
done

# ---- pre-commit ----------------------------------------------------------------------------
# A fake key built at run time, so this file never carries one a scanner would flag.
FAKE_KEY="AKIA""ABCDEFGHIJKLMNOP"
EMOJI="$(printf '\360\237\230\200')"

# new_repo <copy>: a scratch repo whose hooks are the copy's .githooks; prints its path.
new_repo() {
  local r
  r="$(mktemp -d "$SCRATCH/repo.XXXXXX")"
  (cd "$r" && git init -q -b main && git config user.email t@t.test && git config user.name tester \
    && mkdir .githooks && cp "$TEMPLATE_ROOT/$1/.githooks/"* .githooks/ \
    && printf 'seed\n' >seed.txt && git add seed.txt && git -c core.hooksPath=/dev/null commit -q -m "chore: seed")
  printf '%s' "$r"
}
# precommit <repo>: run the repo's pre-commit; sets RC and ERR.
precommit() {
  ERR="$(cd "$1" && bash .githooks/pre-commit 2>&1)"
  RC=$?
}

for c in $COPIES; do
  r="$(new_repo "$c")"
  printf 'ok\n' >"$r/a.txt"
  git -C "$r" add a.txt
  precommit "$r"
  [ "$RC" -eq 0 ] && pass "$c pre-commit: clean file accepted" || fail "$c pre-commit: clean file accepted ($ERR)"

  printf 'key = %s\n' "$FAKE_KEY" >"$r/b.txt"
  git -C "$r" add b.txt
  printf 'clean now\n' >"$r/b.txt"
  precommit "$r"
  [ "$RC" -ne 0 ] && pass "$c pre-commit: staged secret refused though the tree copy is clean" \
    || fail "$c pre-commit: staged secret refused though the tree copy is clean"
  git -C "$r" reset -q -- b.txt
  rm -f "$r/b.txt"

  printf 'clean\n' >"$r/c.txt"
  git -C "$r" add c.txt
  printf 'key = %s\n' "$FAKE_KEY" >"$r/c.txt"
  precommit "$r"
  [ "$RC" -eq 0 ] && pass "$c pre-commit: an unstaged tree edit is not what gets judged" \
    || fail "$c pre-commit: an unstaged tree edit is not what gets judged ($ERR)"
  git -C "$r" reset -q -- c.txt
  rm -f "$r/c.txt"

  nf="caf$(printf '\303\251').txt"
  printf 'face %s\n' "$EMOJI" >"$r/$nf"
  git -C "$r" add -- "$nf"
  precommit "$r"
  [ "$RC" -ne 0 ] && pass "$c pre-commit: emoji in a non-ASCII file name refused" \
    || fail "$c pre-commit: emoji in a non-ASCII file name refused"
  git -C "$r" reset -q -- "$nf"
  rm -f "$r/$nf"

  git -C "$r" -c core.hooksPath=/dev/null commit -q -m "chore: a" -- a.txt
  git -C "$r" checkout -q --detach
  printf 'more\n' >>"$r/a.txt"
  git -C "$r" add a.txt
  precommit "$r"
  [ "$RC" -ne 0 ] && pass "$c pre-commit: commit on a detached HEAD refused" \
    || fail "$c pre-commit: commit on a detached HEAD refused"
done

# ---- pre-commit: the checks that call the shipped tools and the configured limits ----------
for c in $COPIES; do
  r="$(new_repo "$c")"
  mkdir -p "$r/tools"
  for t in gate.sh issue-register.sh check-portable-paths.sh; do
    [ -f "$TEMPLATE_ROOT/$c/tools/$t" ] && cp "$TEMPLATE_ROOT/$c/tools/$t" "$r/tools/"
  done
  # The hook reads gate.conf from the index, so it is committed, as a project keeps it.
  printf 'migrations-dir: db/migrations\n' >"$r/tools/gate.conf"
  git -C "$r" add tools/gate.conf
  git -C "$r" -c core.hooksPath=/dev/null commit -q -m "chore: gate.conf" -- tools/gate.conf

  # A run file under tools/ must be executable.
  printf '#!/usr/bin/env bash\necho hi\n' >"$r/tools/run.sh"
  chmod 644 "$r/tools/run.sh"
  git -C "$r" add tools/run.sh
  precommit "$r"
  [ "$RC" -ne 0 ] && pass "$c pre-commit: non-executable tool refused" || fail "$c pre-commit: non-executable tool refused"
  chmod 755 "$r/tools/run.sh"
  git -C "$r" add tools/run.sh
  precommit "$r"
  [ "$RC" -eq 0 ] && pass "$c pre-commit: executable tool accepted" || fail "$c pre-commit: executable tool accepted ($ERR)"
  git -C "$r" -c core.hooksPath=/dev/null commit -q -m "chore: tools" -- tools

  # A file above the size ceiling is refused (ceiling lowered for the test).
  head -c 300 /dev/zero | tr '\0' 'a' >"$r/big.txt"
  printf '\n' >>"$r/big.txt"
  git -C "$r" add big.txt
  ERR="$(cd "$r" && PRECOMMIT_MAX_BYTES=100 bash .githooks/pre-commit 2>&1)"
  RC=$?
  [ "$RC" -ne 0 ] && pass "$c pre-commit: file over the size ceiling refused" || fail "$c pre-commit: file over the size ceiling refused"
  git -C "$r" reset -q -- big.txt
  rm -f "$r/big.txt"

  # An applied migration is never edited; a new one is fine.
  mkdir -p "$r/db/migrations"
  printf 'create table a (id int);\n' >"$r/db/migrations/001.sql"
  git -C "$r" add db/migrations/001.sql
  git -C "$r" -c core.hooksPath=/dev/null commit -q -m "feat: m1" -- db/migrations/001.sql
  printf 'create table a (id bigint);\n' >"$r/db/migrations/001.sql"
  git -C "$r" add db/migrations/001.sql
  precommit "$r"
  [ "$RC" -ne 0 ] && pass "$c pre-commit: edit of a committed migration refused" || fail "$c pre-commit: edit of a committed migration refused"
  git -C "$r" checkout -q -- db/migrations/001.sql 2>/dev/null
  git -C "$r" reset -q -- db/migrations/001.sql
  git -C "$r" checkout -q -- db/migrations/001.sql
  printf 'create table b (id int);\n' >"$r/db/migrations/002.sql"
  git -C "$r" add db/migrations/002.sql
  precommit "$r"
  [ "$RC" -eq 0 ] && pass "$c pre-commit: a new migration accepted" || fail "$c pre-commit: a new migration accepted ($ERR)"
  git -C "$r" reset -q -- db/migrations/002.sql
  rm -f "$r/db/migrations/002.sql"

  # The gate runs: a staged shell script with a syntax error is refused.
  printf '#!/usr/bin/env bash\nif then\n' >"$r/tools/broken.sh"
  chmod 755 "$r/tools/broken.sh"
  git -C "$r" add tools/broken.sh
  precommit "$r"
  [ "$RC" -ne 0 ] && pass "$c pre-commit: the gate runs and refuses a broken script" || fail "$c pre-commit: the gate runs and refuses a broken script"
  git -C "$r" reset -q -- tools/broken.sh
  rm -f "$r/tools/broken.sh"

  # A staged register whose summary disagrees with its entries is refused.
  if [ -f "$r/tools/issue-register.sh" ]; then
    pfx=R
    [ "$c" = superproject ] && pfx=X
    # Fill the shipped placeholder prefix (`<R>-NN` or `<<FILL: PREFIX>>-NN`), so the case fails
    # for drift, not for the placeholder.
    sed "s/^\(ID prefix for this [^:]*: \`\)<\{1,2\}[^<>]*>\{1,2\}-NN\`/\1$pfx-NN\`/" \
      "$TEMPLATE_ROOT/$c/issues.md" >"$r/issues.md"
    printf '\n## %s-01 - stray entry\n\n**Severity:** low\n**State:** open\n' "$pfx" >>"$r/issues.md"
    git -C "$r" add issues.md
    precommit "$r"
    [ "$RC" -ne 0 ] && pass "$c pre-commit: register summary drift refused" || fail "$c pre-commit: register summary drift refused"
    git -C "$r" reset -q -- issues.md
    rm -f "$r/issues.md"
  fi

  # Executed config with a home-directory path is refused.
  if [ -f "$r/tools/check-portable-paths.sh" ]; then
    mkdir -p "$r/.claude"
    printf '{"command": "/Users/someone/x.sh"}\n' >"$r/.claude/settings.json"
    git -C "$r" add .claude/settings.json
    precommit "$r"
    [ "$RC" -ne 0 ] && pass "$c pre-commit: home-directory path in executed config refused" || fail "$c pre-commit: home-directory path in executed config refused"
    git -C "$r" reset -q -- .claude/settings.json
    rm -rf "$r/.claude"
  fi
done

# ---- pre-commit: agent wrappers stay generated from their briefs -----------------------------
for c in single-repo superproject; do
  r="$(new_repo "$c")"
  mkdir -p "$r/tools" "$r/docs/agents"
  cp "$TEMPLATE_ROOT/$c/tools/gen-agents.sh" "$r/tools/"
  printf '# alpha\n\n**Purpose:** Review a range.\n**Kind:** reviewer\n**Tools:** read-only\n\n## Inputs\n\nA range.\n' >"$r/docs/agents/alpha.md"
  git -C "$r" add docs/agents/alpha.md
  precommit "$r"
  [ "$RC" -ne 0 ] && pass "$c pre-commit: brief without its generated wrapper refused" || fail "$c pre-commit: brief without its generated wrapper refused"
  (cd "$r" && bash tools/gen-agents.sh --write >/dev/null 2>&1)
  git -C "$r" add .claude/agents/alpha.md
  precommit "$r"
  [ "$RC" -eq 0 ] && pass "$c pre-commit: brief with its wrapper accepted" || fail "$c pre-commit: brief with its wrapper accepted ($ERR)"
done

# ---- install-git-hooks.sh -------------------------------------------------------------------
# Each copy ships its own installer test, so a project applied from any variant can test its
# installer; the test reads whether it sits at a superproject root. The installers differ by
# design, so each copy's test runs against its own installer.
for c in $COPIES; do
  t="$TEMPLATE_ROOT/$c/tools/install-git-hooks.test.sh"
  if [ ! -f "$t" ]; then
    fail "$c installer: ships tools/install-git-hooks.test.sh"
    continue
  fi
  if OUT="$(bash "$t" 2>&1 </dev/null)"; then
    pass "$c installer: its shipped test passes"
  else
    fail "$c installer: its shipped test passes ($(grep 'FAIL' <<<"$OUT" | head -5))"
  fi
done

# ---- agent hooks: each ships its own test -------------------------------------------------------
# A project applied from any variant keeps .claude/hooks/ but not this template's tools/tests/, so
# each agent hook carries a sibling <stem>.test.sh that the project can run, and that test passes
# here in every copy.
for c in $COPIES; do
  hooks="$TEMPLATE_ROOT/$c/.claude/hooks"
  [ -d "$hooks" ] || continue
  for h in "$hooks"/*; do
    [ -f "$h" ] || continue
    case "$h" in *.test.sh) continue ;; esac
    name="$(basename "$h")"
    t="$hooks/${name%.*}.test.sh"
    if [ ! -f "$t" ]; then
      fail "$c agent hook $name: ships .claude/hooks/${name%.*}.test.sh"
      continue
    fi
    if OUT="$(bash "$t" 2>&1 </dev/null)"; then
      pass "$c agent hook $name: its shipped test passes"
    else
      fail "$c agent hook $name: its shipped test passes ($(grep 'FAIL' <<<"$OUT" | head -5))"
    fi
  done
done

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (test_hooks.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (test_hooks.sh)"
  exit 1
fi
