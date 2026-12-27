#!/usr/bin/env bash
#
# test_apply.sh - behavioural tests for template/apply.sh.
#
# apply.sh resolves the target project as the PARENT of its own directory, so each case builds a
# throwaway project that contains a nested template/ holding a copy of apply.sh and the variant
# under test, then runs it exactly as a user would:  <project>/template/apply.sh <variant>.
#
# The plugin step is made deterministic through the CLAUDE_CLI seam: a fake `claude` that logs its
# arguments (to exercise the install path) or a name that does not resolve (to exercise the
# graceful-degrade path).
#
# Run:  bash template/tools/tests/test_apply.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail
# A hook or caller may export these; they would point every git call below at another repository.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_ROOT="$(cd "$TESTS_DIR/../.." && pwd)"
APPLY="$TEMPLATE_ROOT/apply.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

# A throwaway project: <root>/template/{apply.sh,<variant>/...}
setup_project() {
  local variant="$1" root
  root="$(mktemp -d "${TMPDIR:-/tmp}/apply-test.XXXXXX")"
  mkdir -p "$root/template"
  cp "$APPLY" "$root/template/apply.sh"
  [ -f "$TEMPLATE_ROOT/profiles.manifest" ] && cp "$TEMPLATE_ROOT/profiles.manifest" "$root/template/"
  chmod +x "$root/template/apply.sh"
  cp -R "$TEMPLATE_ROOT/$variant" "$root/template/$variant"
  printf '%s' "$root"
}

init_git() { (cd "$1" && git init -q && git config user.email t@t.test && git config user.name tester); }

# tgit <dir> <git args...>: git with a fixed identity and no hooks or signing from the caller.
tgit() {
  local d="$1"
  shift
  git -C "$d" -c user.email=t@t.test -c user.name=tester -c core.hooksPath=/dev/null \
    -c commit.gpgsign=false "$@"
}

# The template copy of a throwaway project as its own repository with one commit, as a template
# cloned or copied in with its history would be.
init_template_repo() {
  tgit "$1/template" init -q
  tgit "$1/template" add -A
  tgit "$1/template" commit -q -m "template: base"
}

# template_commit <project-root> <message>: commit every change in the template copy.
template_commit() {
  tgit "$1/template" add -A
  tgit "$1/template" commit -q -m "$2"
}

# A fake `claude` that records its invocations to $1/calls.log.
make_fake_claude() {
  local bin="$1"
  mkdir -p "$bin"
  cat >"$bin/claude" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$bin/calls.log"
exit 0
EOF
  chmod +x "$bin/claude"
}

run_apply() { # <project-root> <variant> [extra args...]; sets OUT and CODE
  local root="$1" variant="$2"
  shift 2
  OUT="$(cd "$root/template" && "$@" bash ./apply.sh "$variant" 2>&1)"
  CODE=$?
}

echo "test_apply.sh"

# --- existence -----------------------------------------------------------------------------
[ -f "$APPLY" ] && pass "apply.sh exists" || {
  fail "apply.sh exists"
  echo "FAIL: 1"
  exit 1
}
[ -x "$APPLY" ] && pass "apply.sh is executable" || fail "apply.sh is executable"

# --- Case 1: no variant -> usage error -----------------------------------------------------
out="$(bash "$APPLY" 2>&1)"
code=$?
[ "$code" -ne 0 ] && pass "no-arg: non-zero exit" || fail "no-arg: non-zero exit"
contains "$out" "Usage" && pass "no-arg: prints usage" || fail "no-arg: prints usage"

# --- Case 2: invalid variant -> error ------------------------------------------------------
root="$(setup_project single-repo)"
out="$(cd "$root/template" && bash ./apply.sh bogus 2>&1)"
code=$?
[ "$code" -ne 0 ] && pass "bad-variant: non-zero exit" || fail "bad-variant: non-zero exit"
contains "$out" "Usage" && pass "bad-variant: prints usage" || fail "bad-variant: prints usage"
rm -rf "$root"

# --- Case 3: happy path, git repo, single-repo ---------------------------------------------
root="$(setup_project single-repo)"
init_git "$root"
bin="$root/fakebin"
make_fake_claude "$bin"
run_apply "$root" single-repo env "PATH=$bin:$PATH" "CLAUDE_CLI=$bin/claude"
[ "$CODE" -eq 0 ] && pass "apply: exit 0" || fail "apply: exit 0 (got $CODE; out=$OUT)"
[ -f "$root/.cursor/rules/00-master-guidelines.mdc" ] && pass "apply: copied rules" || fail "apply: copied rules"
[ -f "$root/.claude/hooks/prompt-guard.sh" ] && pass "apply: copied consolidated guard" || fail "apply: copied consolidated guard"
grep -qxF "template/" "$root/.gitignore" && pass "apply: gitignore has template/" || fail "apply: gitignore has template/"
[ "$(git -C "$root" config core.hooksPath)" = ".githooks" ] && pass "apply: git hooks installed" || fail "apply: git hooks installed"
staged="$(git -C "$root" diff --cached --name-only)"
contains "$staged" ".cursor/rules/00-master-guidelines.mdc" && pass "apply: rules staged" || fail "apply: rules staged"
if printf '%s\n' "$staged" | grep -q '^template/'; then fail "apply: template/ NOT staged"; else pass "apply: template/ NOT staged"; fi
git -C "$root" rev-parse --verify HEAD >/dev/null 2>&1 && fail "apply: did not auto-commit" || pass "apply: did not auto-commit"
contains "$OUT" "git commit" && pass "apply: prints commit command" || fail "apply: prints commit command"
[ -f "$bin/calls.log" ] && contains "$(cat "$bin/calls.log")" "plugin install" && pass "apply: invoked claude plugin install" || fail "apply: invoked claude plugin install"
rm -rf "$root"

# --- Case 3b: a new project records who commits before its first commit ----------------------
# The scratch HOME and the fake ssh and gh keep the real keys and the network out of it.
root="$(setup_project single-repo)"
(cd "$root" && git init -q)
bin="$root/fakebin"
mkdir -p "$bin" "$root/home"
printf '#!/usr/bin/env bash\necho "Hi ann-gh! You have successfully authenticated." >&2\nexit 1\n' >"$bin/ssh"
printf '#!/usr/bin/env bash\nexit 1\n' >"$bin/gh"
chmod +x "$bin/ssh" "$bin/gh"
IDENV="env HOME=$root/home GIT_CONFIG_NOSYSTEM=1 CLAUDE_CLI=nope PATH=$bin:$PATH"
# shellcheck disable=SC2086 # the environment is a word list by design
run_apply "$root" single-repo $IDENV
[ "$CODE" -eq 0 ] && pass "identity: apply with nobody to ask still exits 0" \
  || fail "identity: apply with nobody to ask still exits 0 (got $CODE)"
contains "$OUT" "git-identity.sh --set" && pass "identity: says how to record it before the first commit" \
  || fail "identity: says how to record it before the first commit ($OUT)"
# shellcheck disable=SC2086
(cd "$root" && $IDENV git commit -q -m "chore: apply the template") >/dev/null 2>&1
if git -C "$root" rev-parse -q --verify HEAD >/dev/null; then
  fail "identity: the first commit waits for it"
else pass "identity: the first commit waits for it"; fi
if command -v python3 >/dev/null 2>&1; then
  # In a terminal apply.sh asks: a pseudo-terminal stands in for one, and Enter takes the user.
  # shellcheck disable=SC2086
  OUT="$(cd "$root/template" && printf 'Ann Lee\nann@example.test\n\n' | $IDENV python3 -c \
    'import pty,sys; sys.exit(pty.spawn(sys.argv[1:]) >> 8)' bash ./apply.sh single-repo --force 2>&1)"
  who="$(git -C "$root" config --local user.name) <$(git -C "$root" config --local user.email)>"
  [ "$who" = "Ann Lee <ann@example.test>" ] && pass "identity: asked in a terminal and applied" \
    || fail "identity: asked in a terminal and applied (got $who; $OUT)"
  if git -C "$root" diff --cached --name-only | grep -qx '.git-identity'; then
    fail "identity: the file is not staged"
  else pass "identity: the file is not staged"; fi
  # shellcheck disable=SC2086
  OUT="$(cd "$root/template" && $IDENV bash ./apply.sh single-repo --force 2>&1)"
  contains "$OUT" "Ann Lee <ann@example.test>" && pass "identity: a second apply keeps it, no question" \
    || fail "identity: a second apply keeps it, no question ($OUT)"
else
  printf '  skip - identity: the terminal question needs python3 for a pseudo-terminal\n'
fi
rm -rf "$root"

# --- Case 4: refuse to clobber existing rules without --force ------------------------------
root="$(setup_project single-repo)"
init_git "$root"
run_apply "$root" single-repo env "CLAUDE_CLI=nope-no-claude-xyz" # first apply
first_code=$CODE
run_apply "$root" single-repo env "CLAUDE_CLI=nope-no-claude-xyz" # second apply, no --force
[ "$first_code" -eq 0 ] && pass "reapply: first apply ok" || fail "reapply: first apply ok"
[ "$CODE" -ne 0 ] && pass "reapply: refuses without --force" || fail "reapply: refuses without --force"
contains "$OUT" "force" && pass "reapply: mentions --force" || fail "reapply: mentions --force"
rm -rf "$root"

# --- Case 4b: a project's own files are never replaced unasked ------------------------------
# A project that already has a README, a licence or an ignore file is the usual one. Without --force the
# files that would be replaced are listed and nothing is touched, not even the ones that would be new.
root="$(setup_project single-repo)"
init_git "$root"
printf 'MY OWN README\n' >"$root/README.md"
printf 'my-build/\n' >"$root/.gitignore"
cp "$root/template/single-repo/.editorconfig" "$root/.editorconfig" # the same as the template's: no clash
before="$(cd "$root" && find . -path ./.git -prune -o -path ./template -prune -o -type f -print | sort | xargs cat | cksum)"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo --with service --dry-run 2>&1)"
CODE=$?
[ "$CODE" -eq 0 ] && contains "$OUT" "README.md (exists: would be replaced)" && contains "$OUT" "needs --force" \
  && pass "clash: --dry-run marks the files and says --force" \
  || fail "clash: --dry-run marks the files and says --force (got $CODE out=$OUT)"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo --with service 2>&1)"
CODE=$?
after="$(cd "$root" && find . -path ./.git -prune -o -path ./template -prune -o -type f -print | sort | xargs cat | cksum)"
[ "$CODE" -eq 3 ] && pass "clash: stops, exit 3" || fail "clash: stops, exit 3 (got $CODE out=$OUT)"
if contains "$OUT" "  README.md" && contains "$OUT" "  .gitignore" && ! contains "$OUT" "  .editorconfig"; then
  pass "clash: lists what would be replaced, and only that"
else fail "clash: lists what would be replaced, and only that ($OUT)"; fi
contains "$OUT" "apply.sh single-repo --with service --force" && pass "clash: prints the command that replaces them" \
  || fail "clash: prints the command that replaces them ($OUT)"
[ "$before" = "$after" ] && [ ! -d "$root/.cursor" ] && pass "clash: nothing was touched" \
  || fail "clash: nothing was touched"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo --with service --force 2>&1)"
CODE=$?
[ "$CODE" -eq 0 ] && contains "$OUT" "replaced README.md" && ! grep -q 'MY OWN' "$root/README.md" \
  && pass "clash: --force replaces them and says which" \
  || fail "clash: --force replaces them and says which (got $CODE out=$OUT)"
rm -rf "$root"

# --- Case 4d: links and folders in the way --------------------------------------------------
# Writing through a link would change what it points at, outside the project too.
root="$(setup_project single-repo)"
init_git "$root"
mkdir "$root/shared"
printf 'SHARED\n' >"$root/shared/AGENTS.md"
ln -s AGENTS.md "$root/CLAUDE.md"
ln -s shared/none.md "$root/SECURITY.md"
ln -s shared/version "$root/.template-version"
ln -s shared/AGENTS.md "$root/AGENTS.md"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo 2>&1)"
CODE=$?
if [ "$CODE" -eq 3 ] && contains "$OUT" "  AGENTS.md (a link)" && contains "$OUT" "  CLAUDE.md (a link)" \
  && contains "$OUT" "  SECURITY.md (a link)"; then
  pass "links: listed as links, a dangling one too, exit 3"
else fail "links: listed as links, a dangling one too, exit 3 (got $CODE out=$OUT)"; fi
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo --force 2>&1)"
CODE=$?
if [ "$CODE" -eq 0 ] && [ "$(cat "$root/shared/AGENTS.md")" = SHARED ] && [ ! -e "$root/shared/none.md" ] \
  && [ ! -e "$root/shared/version" ] && [ -f "$root/.template-version" ] \
  && [ ! -L "$root/AGENTS.md" ] && [ ! -L "$root/CLAUDE.md" ] \
  && ! cmp -s "$root/AGENTS.md" "$root/CLAUDE.md"; then
  pass "links: --force replaces the link and leaves what it points at"
else fail "links: --force replaces the link and leaves what it points at (got $CODE out=$OUT)"; fi
rm -rf "$root"
root="$(setup_project single-repo)"
init_git "$root"
mkdir -p "$root/LICENSE" "$root/elsewhere"
ln -s elsewhere "$root/docs"
printf 'a file\n' >"$root/tools"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo --force 2>&1)"
CODE=$?
if [ "$CODE" -eq 3 ] && contains "$OUT" "LICENSE (a folder, where a file goes)" \
  && contains "$OUT" "docs (a link, where a folder goes)" && contains "$OUT" "tools (a file, where a folder goes)" \
  && [ ! -e "$root/README.md" ] && [ -z "$(find "$root/elsewhere" "$root/LICENSE" -type f)" ]; then
  pass "in the way: a folder, a link or a file of the wrong kind stops it, even with --force"
else fail "in the way: a folder, a link or a file of the wrong kind stops it, even with --force (got $CODE out=$OUT)"; fi
rm -rf "$root"

# --- Case 4e: every printed command works in a folder with a space ---------------------------
base="$(mktemp -d "${TMPDIR:-/tmp}/apply-test.XXXXXX")"
root="$(setup_project single-repo)"
mv "$root" "$base/my project"
root="$base/my project"
printf 'mine\n' >"$root/README.md"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo --with service 2>&1)"
next="$(grep -E '^  cd .*--force$' <<<"$OUT")"
OUT="$(CLAUDE_CLI=nope bash -c "$next" 2>&1)"
next="$(grep -E '^  cd .*git init.*--force$' <<<"$OUT")"
OUT="$(CLAUDE_CLI=nope bash -c "$next" 2>&1)"
CODE=$?
if [ "$CODE" -eq 0 ] && grep -qx 'profiles: service' "$root/.template-version" && [ -d "$root/.git" ] \
  && contains "$OUT" 'my\ project && git commit'; then
  pass "a folder with a space: each printed command runs as pasted"
else fail "a folder with a space: each printed command runs as pasted (got $CODE next=$next out=$OUT)"; fi
rm -rf "$base"

# --- Case 4c: before git init, the command printed to run next keeps the profiles ------------
# Pasting it must give what was asked for: without them .template-version records none, and the profile
# files stay on disk, unstaged.
root="$(setup_project single-repo)"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo --with interface,service 2>&1)"
next="$(grep -E '^  cd .*git init.*apply\.sh' <<<"$OUT" | tail -1)"
contains "$next" "--with interface,service" && pass "nogit: the printed command keeps the profiles" \
  || fail "nogit: the printed command keeps the profiles ($OUT)"
(CLAUDE_CLI=nope bash -c "$next") >/dev/null 2>&1
if grep -qx 'profiles: interface,service' "$root/.template-version" \
  && ! git -C "$root" status --porcelain | grep -q '^??'; then
  pass "nogit: pasted, it applies what was asked and leaves nothing unstaged"
else fail "nogit: pasted, it applies what was asked and leaves nothing unstaged ($(git -C "$root" status --porcelain | grep '^??' | head -3))"; fi
rm -rf "$root"

# --- Case 5: --force re-applies and gitignore stays idempotent -----------------------------
root="$(setup_project single-repo)"
init_git "$root"
run_apply "$root" single-repo env "CLAUDE_CLI=nope" # first apply
OUT2="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo --force 2>&1)"
C2=$?
[ "$C2" -eq 0 ] && pass "force: re-apply exit 0" || fail "force: re-apply exit 0 (out=$OUT2)"
n="$(grep -cxF "template/" "$root/.gitignore")"
[ "$n" -eq 1 ] && pass "force: gitignore template/ not duplicated" || fail "force: gitignore template/ duplicated ($n)"
rm -rf "$root"

# --- Case 6: non-git target degrades (copies, no staging, exit 0), claude absent -----------
root="$(setup_project single-repo)"
run_apply "$root" single-repo env "CLAUDE_CLI=nope"
[ "$CODE" -eq 0 ] && pass "nogit: exit 0" || fail "nogit: exit 0 (out=$OUT)"
[ -f "$root/.cursor/rules/00-master-guidelines.mdc" ] && pass "nogit: still copies rules" || fail "nogit: still copies rules"
contains "$OUT" "git init" && pass "nogit: advises git init" || fail "nogit: advises git init"
if contains "$OUT" "enabledPlugins" || contains "$OUT" "settings.json"; then
  pass "no-claude: prints declarative note"
else fail "no-claude: prints declarative note"; fi
rm -rf "$root"

# --- Case 7: superproject copies product-template and advises submodule steps ---------------
root="$(setup_project superproject)"
init_git "$root"
run_apply "$root" superproject env "CLAUDE_CLI=nope"
[ "$CODE" -eq 0 ] && pass "super: exit 0" || fail "super: exit 0 (out=$OUT)"
[ -d "$root/product-template" ] && pass "super: copied product-template" || fail "super: copied product-template"
contains "$OUT" "submodule" && pass "super: advises submodule steps" || fail "super: advises submodule steps"
rm -rf "$root"

# --- Case 8: stages only the files it copied, never the user's own untracked files ------------
root="$(setup_project single-repo)"
init_git "$root"
printf 'mine\n' >"$root/notes.txt"
run_apply "$root" single-repo env "CLAUDE_CLI=nope"
staged="$(git -C "$root" diff --cached --name-only)"
if printf '%s\n' "$staged" | grep -qx 'notes.txt'; then
  fail "explicit: user's untracked file NOT staged"
else pass "explicit: user's untracked file NOT staged"; fi
contains "$staged" "issues.md" && pass "explicit: applied files staged" || fail "explicit: applied files staged"
grep -q 'add -A' "$APPLY" && fail "explicit: apply.sh never runs git add -A" || pass "explicit: apply.sh never runs git add -A"
rm -rf "$root"

# --- Case 9: the ignore line follows the template folder's own name -------------------------
root="$(mktemp -d "${TMPDIR:-/tmp}/apply-test.XXXXXX")"
mkdir -p "$root/my_starter"
cp "$APPLY" "$root/my_starter/apply.sh"
cp "$TEMPLATE_ROOT/profiles.manifest" "$root/my_starter/" 2>/dev/null
cp -R "$TEMPLATE_ROOT/single-repo" "$root/my_starter/single-repo"
init_git "$root"
OUT="$(cd "$root/my_starter" && CLAUDE_CLI=nope bash ./apply.sh single-repo 2>&1)"
CODE=$?
[ "$CODE" -eq 0 ] && pass "name: exit 0" || fail "name: exit 0 (out=$OUT)"
grep -qxF "my_starter/" "$root/.gitignore" && pass "name: gitignore has my_starter/" || fail "name: gitignore has my_starter/"
if git -C "$root" diff --cached --name-only | grep -q '^my_starter'; then
  fail "name: my_starter/ NOT staged"
else pass "name: my_starter/ NOT staged"; fi
rm -rf "$root"

# --- Case 10: profiles - the default applies the core only ----------------------------------
[ -f "$TEMPLATE_ROOT/profiles.manifest" ] && pass "profiles: manifest exists" || fail "profiles: manifest exists"
root="$(setup_project single-repo)"
init_git "$root"
run_apply "$root" single-repo env "CLAUDE_CLI=nope"
[ "$CODE" -eq 0 ] && pass "core: exit 0" || fail "core: exit 0 (out=$OUT)"
[ -f "$root/.cursor/rules/00-master-guidelines.mdc" ] && pass "core: core rule copied" || fail "core: core rule copied"
[ ! -f "$root/.cursor/rules/20-ui-design.mdc" ] && pass "core: interface rule left out" || fail "core: interface rule left out"
[ ! -f "$root/.cursor/rules/09-multi-session-work.mdc" ] && pass "core: multi-session rule left out" || fail "core: multi-session rule left out"
[ ! -f "$root/DESIGN.md" ] && pass "core: DESIGN.md left out" || fail "core: DESIGN.md left out"
# work-status.sh reads the ledger's prompts and the file locks of several sessions (rule 08): a
# multi-session tool, as usage.conf is, whose one reader slot.sh is.
for f in tools/work-status.sh tools/work-status.test.sh tools/usage.conf; do
  if [ ! -f "$root/$f" ]; then pass "core: multi-session $f left out"; else
    fail "core: multi-session $f left out"
  fi
done
rm -rf "$root"

# The integrator's duties live in rule 08, so its brief and wrapper ship with the multi-session
# profile; a core-only apply leaves them out, and check-rule-refs notes the core rules'
# references to rules of profiles not applied instead of reporting them.
for v in single-repo superproject; do
  root="$(setup_project "$v")"
  init_git "$root"
  run_apply "$root" "$v" env "CLAUDE_CLI=nope"
  for f in docs/agents/integrator.md .claude/agents/integrator.md; do
    if [ ! -f "$root/$f" ]; then pass "$v core: multi-session $f left out"; else
      fail "$v core: multi-session $f left out"
    fi
  done
  # The rules of the profiles left out are referred to by the core ones: check-rule-refs reads
  # the applied profiles from .template-version and notes those references, finding none.
  OUT="$(cd "$root" && bash tools/check-rule-refs.sh 2>&1)"
  CODE=$?
  { [ "$CODE" -eq 0 ] && contains "$OUT" "NOTE: " \
    && [ "$(tail -n 1 <<<"$OUT")" = "VERDICT: verified" ]; } \
    && pass "$v core: check-rule-refs verified, rules of profiles not applied noted" \
    || fail "$v core: check-rule-refs verified, rules of profiles not applied noted (rc=$CODE)"
  rm -rf "$root"
done

# --- Case 11: --with adds the named profiles -----------------------------------------------
root="$(setup_project single-repo)"
init_git "$root"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo --with interface,multi-session 2>&1)"
CODE=$?
[ "$CODE" -eq 0 ] && pass "with: exit 0" || fail "with: exit 0 (out=$OUT)"
[ -f "$root/.cursor/rules/20-ui-design.mdc" ] && pass "with: interface rule copied" || fail "with: interface rule copied"
[ -f "$root/DESIGN.md" ] && pass "with: DESIGN.md copied" || fail "with: DESIGN.md copied"
[ -f "$root/.cursor/rules/09-multi-session-work.mdc" ] && pass "with: multi-session rule copied" || fail "with: multi-session rule copied"
for f in tools/work-status.sh tools/work-status.test.sh tools/usage.conf \
  docs/agents/integrator.md .claude/agents/integrator.md; do
  if [ -f "$root/$f" ]; then pass "with: multi-session $f copied"; else
    fail "with: multi-session $f copied"
  fi
done
rm -rf "$root"

# --- Case 12: an unknown profile is refused --------------------------------------------------
root="$(setup_project single-repo)"
init_git "$root"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo --with interface,bogus 2>&1)"
CODE=$?
[ "$CODE" -eq 2 ] && pass "with-bad: exit 2" || fail "with-bad: exit 2 (got $CODE)"
contains "$OUT" "bogus" && pass "with-bad: names the bad profile" || fail "with-bad: names the bad profile"
[ ! -d "$root/.cursor/rules" ] && pass "with-bad: nothing copied" || fail "with-bad: nothing copied"
rm -rf "$root"

# --- Case 13: .template-version records sha, variant and profiles, and is staged -----------
root="$(setup_project superproject)"
init_git "$root"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh superproject --with service 2>&1)"
CODE=$?
v="$root/.template-version"
[ -f "$v" ] && pass "version: file written" || fail "version: file written (out=$OUT)"
grep -qx 'variant: superproject' "$v" 2>/dev/null && pass "version: variant recorded" || fail "version: variant recorded"
grep -qx 'profiles: service' "$v" 2>/dev/null && pass "version: profiles recorded" || fail "version: profiles recorded"
grep -q '^template_sha: ' "$v" 2>/dev/null && pass "version: sha line present" || fail "version: sha line present"
git -C "$root" diff --cached --name-only | grep -qx '.template-version' && pass "version: staged" || fail "version: staged"
rm -rf "$root"

# --- Case 14: --dry-run changes nothing ----------------------------------------------------------
root="$(setup_project single-repo)"
init_git "$root"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo --dry-run --with interface 2>&1)"
CODE=$?
[ "$CODE" -eq 0 ] && pass "dry-run: exit 0" || fail "dry-run: exit 0 (out=$OUT)"
[ ! -d "$root/.cursor" ] && pass "dry-run: nothing copied" || fail "dry-run: nothing copied"
[ ! -f "$root/.gitignore" ] && pass "dry-run: .gitignore untouched" || fail "dry-run: .gitignore untouched"
[ -z "$(git -C "$root" config core.hooksPath)" ] && pass "dry-run: hooks not installed" || fail "dry-run: hooks not installed"
contains "$OUT" ".cursor/rules/20-ui-design.mdc" && pass "dry-run: lists a profile file" || fail "dry-run: lists a profile file"
rm -rf "$root"

# --- Case 15: --diff reports drift against the recorded variant and profiles ------------------
root="$(setup_project single-repo)"
init_git "$root"
run_apply "$root" single-repo env "CLAUDE_CLI=nope"
printf '\nlocal edit\n' >>"$root/.cursor/rules/04-tdd-and-testing.mdc"
rm -f "$root/.cursor/rules/05-issues-tracking.mdc"
before="$(cd "$root" && find . -path ./.git -prune -o -type f -print | sort | xargs cat 2>/dev/null | cksum)"
OUT="$(cd "$root/template" && bash ./apply.sh --diff 2>&1)"
CODE=$?
after="$(cd "$root" && find . -path ./.git -prune -o -type f -print | sort | xargs cat 2>/dev/null | cksum)"
# Without a recorded sha the template can resolve there is no base, so whether the template moved
# cannot be known: the content comparison still prints, and the verdict is "could not check".
if [ "$CODE" -eq 2 ] && contains "$OUT" "VERDICT: could not check"; then
  pass "diff: no base sha is could not check, exit 2"
else fail "diff: no base sha is could not check, exit 2 (got $CODE out=$OUT)"; fi
contains "$OUT" "changed .cursor/rules/04-tdd-and-testing.mdc" && pass "diff: reports a changed file" || fail "diff: reports a changed file ($OUT)"
contains "$OUT" "missing .cursor/rules/05-issues-tracking.mdc" && pass "diff: reports a missing file" || fail "diff: reports a missing file"
if contains "$OUT" "20-ui-design.mdc"; then fail "diff: ignores profiles not applied"; else pass "diff: ignores profiles not applied"; fi
[ "$before" = "$after" ] && pass "diff: changes nothing" || fail "diff: changes nothing"
rm -rf "$root"

# --- Case 16: a fresh apply reports no drift (.gitignore, which apply appends to, is not drift) ---
root="$(setup_project single-repo)"
init_git "$root"
run_apply "$root" single-repo env "CLAUDE_CLI=nope"
OUT="$(cd "$root/template" && bash ./apply.sh --diff 2>&1)"
CODE=$?
contains "$OUT" "0 changed, 0 missing" && pass "diff: a fresh apply reports no drift" || fail "diff: a fresh apply reports no drift ($OUT)"
rm -rf "$root"

# --- Case 17: the multi-tenant, offline-sync and ai profiles each add their own rule ----------
for v in single-repo superproject; do
  root="$(setup_project "$v")"
  init_git "$root"
  run_apply "$root" "$v" env "CLAUDE_CLI=nope"
  for r in 33-multi-tenancy-isolation 34-offline-and-edge-sync 35-ai-and-llm-features; do
    [ ! -f "$root/.cursor/rules/$r.mdc" ] && pass "$v core: $r left out" || fail "$v core: $r left out"
  done
  rm -rf "$root"
  root="$(setup_project "$v")"
  init_git "$root"
  OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh "$v" --with multi-tenant,offline-sync,ai 2>&1)"
  CODE=$?
  [ "$CODE" -eq 0 ] && pass "$v new profiles: exit 0" || fail "$v new profiles: exit 0 (out=$OUT)"
  for r in 33-multi-tenancy-isolation 34-offline-and-edge-sync 35-ai-and-llm-features; do
    [ -f "$root/.cursor/rules/$r.mdc" ] && pass "$v with: $r copied" || fail "$v with: $r copied"
  done
  rm -rf "$root"
done

# record_identity <dir>: what the owner answers before the first commit; the hooks stop it without.
record_identity() {
  (cd "$1" && bash ./tools/git-identity.sh --set --name tester --email t@t.test \
    --github-user tester --ssh-key none) >/dev/null 2>&1
}

# --- Case 18: the applied project's first commit passes its own hooks, in both variants --------
# Guards shipped files that their own checks refuse (generated agent wrappers out of step with
# their generator once refused every first commit).
for v in single-repo superproject; do
  root="$(setup_project "$v")"
  init_git "$root"
  OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh "$v" --with interface,service,artifacts,spec,multi-session,multi-tenant,offline-sync,ai 2>&1)"
  record_identity "$root"
  OUT="$(git -C "$root" commit -q -m "chore: apply the project template" 2>&1)"
  CODE=$?
  [ "$CODE" -eq 0 ] && pass "$v first commit: passes its own hooks" || fail "$v first commit: passes its own hooks ($OUT)"
  [ -z "$(git -C "$root" status --porcelain)" ] && pass "$v first commit: clean tree" || fail "$v first commit: clean tree"
  rm -rf "$root"
done

# --- Case 18b: the first commit of a core-only project and of a product passes its hooks --------
# The frames ship their register prefix unfilled, so the staged hook test must fill that form
# itself; it once filled only an older form and refused every such first commit.
# first_commit <dir> <label>: install the hooks as the bootstrap says, stage everything, commit.
first_commit() {
  local d="$1" label="$2"
  (cd "$d" && bash ./tools/install-git-hooks.sh) >/dev/null 2>&1
  record_identity "$d"
  git -C "$d" add -A
  OUT="$(git -C "$d" -c commit.gpgsign=false commit -q -m "chore: apply the project template" 2>&1)"
  CODE=$?
  [ "$CODE" -eq 0 ] && pass "$label first commit: passes its own hooks" \
    || fail "$label first commit: passes its own hooks ($(grep -E 'FAIL|pre-commit:' <<<"$OUT"))"
  [ -z "$(git -C "$d" status --porcelain)" ] && pass "$label first commit: clean tree" \
    || fail "$label first commit: clean tree"
}
root="$(setup_project single-repo)"
init_git "$root"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo 2>&1)"
first_commit "$root" "single-repo core-only"
rm -rf "$root"
root="$(setup_project superproject)"
init_git "$root"
init_template_repo "$root"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh superproject 2>&1)"
mkdir -p "$root/prod"
init_git "$root/prod"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh product prod 2>&1)"
first_commit "$root/prod" "product"
rm -rf "$root"

# --- Case 19: the recorded sha is the template's own, never the project's ---------------------
# A template folder that is not its own repository sits inside the project's: its HEAD is the
# project's, so recording it would give --diff a base that holds no template files.
root="$(setup_project single-repo)"
init_git "$root"
printf 'x\n' >"$root/seed.txt"
tgit "$root" add seed.txt
tgit "$root" commit -q -m "chore: seed"
run_apply "$root" single-repo env "CLAUDE_CLI=nope"
if grep -qx 'template_sha: unknown' "$root/.template-version" 2>/dev/null; then
  pass "sha: a template inside the project records unknown"
else fail "sha: a template inside the project records unknown ($(cat "$root/.template-version"))"; fi
rm -rf "$root"

# --- Case 20: --diff is three-way against the template at the recorded sha --------------------
root="$(setup_project single-repo)"
init_git "$root"
init_template_repo "$root"
run_apply "$root" single-repo env "CLAUDE_CLI=nope"
want="$(tgit "$root/template" rev-parse HEAD)"
if grep -qx "template_sha: $want" "$root/.template-version"; then
  pass "3way: records the template repository's sha"
else fail "3way: records the template repository's sha ($(cat "$root/.template-version"))"; fi
# A local edit alone is the project's own business: nothing to bring forward.
printf '\nlocal edit\n' >>"$root/.cursor/rules/05-issues-tracking.mdc"
OUT="$(cd "$root/template" && bash ./apply.sh --diff 2>&1)"
CODE=$?
if [ "$CODE" -eq 0 ] && contains "$OUT" "VERDICT: verified"; then
  pass "3way: a local edit alone is verified, exit 0"
else fail "3way: a local edit alone is verified, exit 0 (got $CODE out=$OUT)"; fi
contains "$OUT" "changed .cursor/rules/05-issues-tracking.mdc" \
  && pass "3way: names the local edit" || fail "3way: names the local edit ($OUT)"
# The template moves: an untouched file updated, one removed, one added, one changed on both sides.
sr="$root/template/single-repo"
printf '\ntemplate edit\n' >>"$sr/.cursor/rules/03-doc-style.mdc"
rm -f "$sr/.cursor/rules/16-delivery-and-ci.mdc"
printf '# New\n' >"$sr/docs/new-doc.md"
printf '\ntemplate side\n' >>"$sr/.cursor/rules/04-tdd-and-testing.mdc"
template_commit "$root" "template: move"
printf '\nproject side\n' >>"$root/.cursor/rules/04-tdd-and-testing.mdc"
before="$(cd "$root" && find . -path ./.git -prune -o -path ./template -prune -o -type f -print \
  | sort | xargs cat 2>/dev/null | cksum)"
OUT="$(cd "$root/template" && bash ./apply.sh --diff 2>&1)"
CODE=$?
after="$(cd "$root" && find . -path ./.git -prune -o -path ./template -prune -o -type f -print \
  | sort | xargs cat 2>/dev/null | cksum)"
if [ "$CODE" -eq 1 ] && contains "$OUT" "VERDICT: finding"; then
  pass "3way: an available update is a finding, exit 1"
else fail "3way: an available update is a finding, exit 1 (got $CODE out=$OUT)"; fi
contains "$OUT" "update .cursor/rules/03-doc-style.mdc" \
  && pass "3way: names an update to an untouched file" || fail "3way: names an update ($OUT)"
contains "$OUT" "removed .cursor/rules/16-delivery-and-ci.mdc" \
  && pass "3way: names a file the template removed" || fail "3way: names a removed file ($OUT)"
contains "$OUT" "new docs/new-doc.md" \
  && pass "3way: names a file the template added" || fail "3way: names an added file ($OUT)"
contains "$OUT" "merge .cursor/rules/04-tdd-and-testing.mdc" \
  && pass "3way: a file both sides changed needs a merge" || fail "3way: names a merge ($OUT)"
contains "$OUT" "changed .cursor/rules/05-issues-tracking.mdc" \
  && pass "3way: still names the local-only edit" || fail "3way: local-only edit ($OUT)"
if contains "$OUT" "update .cursor/rules/05-issues-tracking.mdc"; then
  fail "3way: a local-only edit is not an update"
else pass "3way: a local-only edit is not an update"; fi
[ "$before" = "$after" ] && pass "3way: changes nothing" || fail "3way: changes nothing"
rm -rf "$root"

# --- Case 21: --dry-run works on an already-applied project, before the overwrite guard -------
root="$(setup_project single-repo)"
init_git "$root"
run_apply "$root" single-repo env "CLAUDE_CLI=nope"
before="$(cd "$root" && find . -path ./.git -prune -o -type f -print | sort | xargs cat | cksum)"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo --dry-run 2>&1)"
CODE=$?
after="$(cd "$root" && find . -path ./.git -prune -o -type f -print | sort | xargs cat | cksum)"
[ "$CODE" -eq 0 ] && pass "dry-run applied: exit 0" || fail "dry-run applied: exit 0 (got $CODE)"
contains "$OUT" "Files that would be copied" \
  && pass "dry-run applied: lists the files" || fail "dry-run applied: lists the files ($OUT)"
contains "$OUT" "--force" \
  && pass "dry-run applied: says a real run needs --force" || fail "dry-run applied: --force ($OUT)"
[ "$before" = "$after" ] && pass "dry-run applied: changes nothing" \
  || fail "dry-run applied: changes nothing"
rm -rf "$root"

# --- Case 22: product mode stamps a product checkout so --diff can bring it forward ------------
root="$(setup_project superproject)"
init_git "$root"
init_template_repo "$root"
run_apply "$root" superproject env "CLAUDE_CLI=nope"
contains "$OUT" "apply.sh product" \
  && pass "product: the superproject next steps name product mode" \
  || fail "product: the superproject next steps name product mode ($OUT)"
mkdir -p "$root/prod" "$root/prod2"
init_git "$root/prod"
gi_before="$(cksum <"$root/.gitignore")"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh product prod --with interface 2>&1)"
CODE=$?
[ "$CODE" -eq 0 ] && pass "product: exit 0" || fail "product: exit 0 (got $CODE out=$OUT)"
p="$root/prod"
[ -f "$p/CLAUDE.md" ] && [ -f "$p/tools/gate.sh" ] \
  && pass "product: copies product-template" || fail "product: copies product-template"
[ -f "$p/DESIGN.md" ] && pass "product: a chosen profile's file copied" \
  || fail "product: a chosen profile's file copied"
want="$(tgit "$root/template" rev-parse HEAD)"
if grep -qx 'variant: product' "$p/.template-version" 2>/dev/null \
  && grep -qx 'profiles: interface' "$p/.template-version" \
  && grep -qx "template_sha: $want" "$p/.template-version"; then
  pass "product: .template-version records product, profiles and sha"
else fail "product: .template-version ($(cat "$p/.template-version" 2>&1))"; fi
[ "$(git -C "$p" config core.hooksPath)" = ".githooks" ] \
  && pass "product: hooks installed in the product" || fail "product: hooks installed in the product"
staged="$(git -C "$p" diff --cached --name-only)"
if grep -qx 'CLAUDE.md' <<<"$staged" && grep -qx '.template-version' <<<"$staged"; then
  pass "product: staged by path in the product"
else fail "product: staged by path in the product ($staged)"; fi
[ "$gi_before" = "$(cksum <"$root/.gitignore")" ] \
  && pass "product: the superproject's .gitignore untouched" || fail "product: .gitignore touched"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh product prod2 2>&1)"
CODE=$?
[ "$CODE" -eq 0 ] && [ ! -f "$root/prod2/DESIGN.md" ] \
  && pass "product: an unchosen profile's file left out" \
  || fail "product: an unchosen profile's file left out (got $CODE)"
OUT="$(cd "$root/template" && bash ./apply.sh product prod --diff 2>&1)"
CODE=$?
if [ "$CODE" -eq 0 ] && contains "$OUT" "VERDICT: verified"; then
  pass "product diff: a fresh product is verified"
else fail "product diff: a fresh product is verified (got $CODE out=$OUT)"; fi
printf '\ntemplate edit\n' >>"$root/template/superproject/product-template/SETUP.md"
template_commit "$root" "template: product setup"
OUT="$(cd "$root/template" && bash ./apply.sh product prod --diff 2>&1)"
CODE=$?
if [ "$CODE" -eq 1 ] && contains "$OUT" "update SETUP.md"; then
  pass "product diff: names an update, exit 1"
else fail "product diff: names an update, exit 1 (got $CODE out=$OUT)"; fi
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh product prod 2>&1)"
CODE=$?
[ "$CODE" -eq 3 ] && pass "product: refuses to overwrite without --force" \
  || fail "product: refuses to overwrite without --force (got $CODE)"
# --force re-stamps: .template-version then records the profiles given now, none when --with is
# left out, so the refusal above must say so before anyone runs it.
if contains "$OUT" "re-records .template-version with these profiles: none" && contains "$OUT" "apply.sh product prod --force"; then
  pass "product: the refusal says --force re-records the profiles, and prints the command"
else fail "product: the refusal says --force re-records the profiles, and prints the command ($OUT)"; fi
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh product prod --force 2>&1)"
CODE=$?
if [ "$CODE" -eq 0 ] && grep -qx 'profiles: none' "$p/.template-version"; then
  pass "product: --force without --with records profiles none"
else
  fail "product: --force without --with records profiles none ($CODE $(cat "$p/.template-version"))"
fi
# A product sits directly under the root: its links to the workspace rules, and the root's product
# checks, both count on it.
mkdir -p "$root/apps/web"
init_git "$root/apps/web"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh product apps/web 2>&1)"
CODE=$?
[ "$CODE" -eq 2 ] && contains "$OUT" "directly under" && [ ! -e "$root/apps/web/CLAUDE.md" ] \
  && pass "product: a nested path is refused, exit 2" \
  || fail "product: a nested path is refused, exit 2 (got $CODE out=$OUT)"
printf 'template_sha: %s\nvariant: product\nprofiles: none\n' "$(tgit "$root/template" rev-parse HEAD)" \
  >"$root/apps/web/.template-version"
OUT="$(cd "$root/template" && bash ./apply.sh product apps/web --diff 2>&1)"
! contains "$OUT" "directly under" && contains "$OUT" "Template drift for" \
  && pass "product: one applied to a nested path before can still be compared" \
  || fail "product: one applied to a nested path before can still be compared ($OUT)"
OUT="$(cd "$root/template" && bash ./apply.sh product nowhere 2>&1)"
CODE=$?
[ "$CODE" -eq 2 ] && contains "$OUT" "product folder not found" \
  && pass "product: a missing folder is exit 2" \
  || fail "product: a missing folder is exit 2 (got $CODE out=$OUT)"
OUT="$(cd "$root/template" && bash ./apply.sh product 2>&1)"
CODE=$?
[ "$CODE" -eq 2 ] && contains "$OUT" "product needs a path" \
  && pass "product: no path is exit 2" || fail "product: no path is exit 2 ($CODE out=$OUT)"
contains "$(bash "$APPLY" --help 2>&1)" "product <path>" \
  && pass "product: usage names the mode" || fail "product: usage names the mode"
rm -rf "$root"

# --- Case 23: index rows that link an unchosen profile's rule are dropped, the rest kept --------
for v in single-repo superproject; do
  root="$(setup_project "$v")"
  init_git "$root"
  OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh "$v" --with interface 2>&1)"
  for f in CLAUDE.md AGENTS.md; do
    if grep -q '](\.cursor/rules/35-ai-and-llm-features\.mdc' "$root/$f" \
      || grep -q '](\.cursor/rules/09-multi-session-work\.mdc' "$root/$f"; then
      fail "$v $f: rows of unchosen profiles dropped"
    else pass "$v $f: rows of unchosen profiles dropped"; fi
    grep -q '](\.cursor/rules/20-ui-design\.mdc)' "$root/$f" \
      && pass "$v $f: a chosen profile's row kept" || fail "$v $f: a chosen profile's row kept"
    grep -q '](\.cursor/rules/23-time-and-timezones\.mdc)' "$root/$f" \
      && pass "$v $f: a core row kept" || fail "$v $f: a core row kept"
    want="$(grep -v -e '35-ai-and-llm' -e '09-multi-session' -e '08-roles' -e '24-service' \
      -e '25-behaviour' -e '26-multi-arch' -e '31-operations' -e '33-multi-tenancy' \
      -e '34-offline' "$root/template/$v/$f")"
    [ "$want" = "$(cat "$root/$f")" ] && pass "$v $f: only those rows change" \
      || fail "$v $f: only those rows change"
  done
  OUT="$(cd "$root/template" && bash ./apply.sh --diff 2>&1)"
  contains "$OUT" "0 changed, 0 missing" \
    && pass "$v: a dropped row is not drift" || fail "$v: a dropped row is not drift ($OUT)"
  rm -rf "$root"
done

# --- Case 23b: no tool, hook or test an apply ships carries a fill marker ----------------------
# A project fills the markers of its own docs, rules and workflows; a marker left in a tool or a
# test (as test data, or in a comment) could never be filled, so check-placeholders could never
# reach 0. With those project-filled files excluded, it must report none. A product checkout is
# applied in product mode, since a superproject's own scan skips product-template/.
no_markers() { # <dir> <label>
  OUT="$(cd "$1" && bash tools/check-placeholders.sh --exclude '*.md' --exclude '*.mdc' \
    --exclude '.github/*' --exclude LICENSE 2>&1)"
  CODE=$?
  if [ "$CODE" -eq 0 ]; then
    pass "$2: check-placeholders finds no marker in a tool, hook or test"
  else
    fail "$2: check-placeholders finds no marker in a tool, hook or test (exit $CODE):"
    printf '%s\n' "$OUT" | sed 's/^/         /'
  fi
}
for v in single-repo superproject; do
  root="$(setup_project "$v")"
  init_git "$root"
  OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh "$v" --with interface,service,artifacts,spec,multi-session,multi-tenant,offline-sync,ai 2>&1)"
  no_markers "$root" "$v"
  if [ "$v" = superproject ]; then
    mkdir -p "$root/prod"
    init_git "$root/prod"
    OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh product prod 2>&1)"
    no_markers "$root/prod" "product"
  fi
  rm -rf "$root"
done

# --- Case 24: every tool, workflow and relative link a shipped file names exists after apply ----
# ref_gaps <root>: print "<file> -> <reference>" for each reference in an applied (staged) file
# whose target is missing. Three kinds are read: a `tools/<x>` path, a `.github/workflows/<x>`
# path (in any file), and a relative Markdown link (in *.md and *.mdc, code spans skipped, the
# #anchor dropped). A tool path resolves from the file's own root (product-template/ for a file
# under it). A `../` path resolves from the file's own folder, as a link does (a rule's
# `../../tools/<x>` is the project's tools/<x>); failing that, as a command run from a product,
# one level below the project root, so `../tools/<x>` is the project's tools/<x>. A workflow
# ships as <name>.example, inactive until renamed, so either name satisfies it.
# The link forms the census reads: the title (double or single quotes, or parentheses) and the
# inline link around a target, in angle brackets or with one level of balanced parentheses.
TITLE="[[:space:]]+(\"[^\"]*\"|'[^']*'|\\([^()]*\\))"
INLINE="\\]\\([[:space:]]*(<[^>]*>|([^()<>[:space:]]|\\([^()<>[:space:]]*\\))+)($TITLE)?[[:space:]]*\\)"
ref_gaps() {
  local root="$1" f home dir ref t tab pat
  tab="$(printf '\t')"
  pat='(^|[^A-Za-z0-9_./$-])(\./|(\.\./)+)?(tools|\.github/workflows)/[A-Za-z0-9_.-]*'
  pat="${pat}[A-Za-z0-9_-]"
  git -C "$root" diff --cached --name-only | while IFS= read -r f; do
    [ -f "$root/$f" ] && grep -Iq . "$root/$f" 2>/dev/null || continue
    case "$f" in product-template/*) home="$root/product-template" ;; *) home="$root" ;; esac
    dir="$(dirname "$root/$f")"
    {
      grep -oE "$pat" "$root/$f" | sed -E 's|^[^.t]||' | while IFS= read -r ref; do
        case "$ref" in
          ../*)
            t="$dir/$ref"
            [ -e "$t" ] || [ ! -e "$root/${ref#../}" ] || t="$root/${ref#../}"
            ;;
          ./*) t="$home/${ref#./}" ;;
          *) t="$home/$ref" ;;
        esac
        printf '%s\t%s\n' "$ref" "$t"
      done
      case "$f" in
        *.md | *.mdc)
          # Inline links in every form a reader follows - spaces inside the parentheses, angle
          # brackets, one level of parentheses in the target, a title in double or single quotes
          # or in parentheses - and reference definitions, a footnote ([^n]:) being no link.
          {
            sed 's/`[^`]*`//g' "$root/$f" | grep -oE "$INLINE" \
              | sed -E "s/^\\]\\([[:space:]]*//; s/[[:space:]]*\\)\$//; s/$TITLE\$//; s/^<(.*)>\$/\\1/"
            sed -nE -e 's/^ {0,3}\[[^]^][^]]*\]:[[:space:]]*<([^>]*)>.*/\1/p' \
              -e 's/^ {0,3}\[[^]^][^]]*\]:[[:space:]]*([^[:space:]<]+).*/\1/p' "$root/$f"
          } | while IFS= read -r ref; do
            case "$ref" in http:* | https:* | mailto:* | '#'*) continue ;; esac
            printf '%s\t%s\n' "$ref" "$dir/${ref%%#*}"
          done
          ;;
      esac
    } | sort -u | while IFS="$tab" read -r ref t; do
      [ -e "$t" ] && continue
      case "$ref" in *.github/workflows/*) [ -e "$t.example" ] && continue ;; esac
      printf '%s -> %s\n' "$f" "$ref"
    done
  done
}

# The census on a planted tree: a link from a rule two folders down resolves from the rule's own
# folder, so `../../tools/<x>` is live when tools/<x> exists and dead when it does not; a
# `../tools/<x>` command a product runs from its own root resolves one level above that root.
root="$(mktemp -d "${TMPDIR:-/tmp}/apply-refs-self.XXXXXX")"
init_git "$root"
mkdir -p "$root/.cursor/rules" "$root/tools" "$root/product-template"
printf 'x\n' >"$root/tools/README.md"
printf 'x\n' >"$root/tools/here.sh"
printf 'The [index](../../tools/README.md) and [gone](../../tools/gone.md).\n' \
  >"$root/.cursor/rules/01-x.mdc"
printf 'Run `../tools/here.sh` and `../tools/absent.sh` from the product.\n' \
  >"$root/product-template/SETUP.md"
tgit "$root" add -A
got="$(ref_gaps "$root")"
want="$(printf '%s\n' ".cursor/rules/01-x.mdc -> ../../tools/gone.md" \
  "product-template/SETUP.md -> ../tools/absent.sh")"
[ "$got" = "$want" ] && pass "refs: a ../ reference resolves from its file's own folder" \
  || fail "refs: a ../ reference resolves from its file's own folder (got: $got)"
# A reference-style link definition is read too, so a form the rewriter does not touch can never
# carry a dead target past the census.
printf 'See [the rule][r] and [this one][h].\n\n[r]: 99-gone.mdc\n[h]: 01-x.mdc\n' \
  >"$root/.cursor/rules/02-y.mdc"
tgit "$root" add -A
got="$(ref_gaps "$root" | grep -F 02-y.mdc)"
[ "$got" = ".cursor/rules/02-y.mdc -> 99-gone.mdc" ] \
  && pass "refs: a reference definition to a missing file is a gap" \
  || fail "refs: a reference definition to a missing file is a gap (got: $got)"
# Every form a reader follows is read, and nothing else: a footnote definition is no link, and an
# angle-bracket target may hold a space; spaces inside the parentheses, a definition with no space
# after its colon, and a title in single quotes or in parentheses are links all the same.
printf 'x\n' >"$root/.cursor/rules/a b.mdc"
{
  printf 'A note[^1], [s][s], [x]( 99-a.mdc ), [t](99-b.mdc '"'"'T'"'"') and [u](99-c.mdc (T)).\n\n'
  printf '[^1]: a note, not a link\n[s]: <a b.mdc>\n[r]:99-d.mdc\n'
} >"$root/.cursor/rules/03-z.mdc"
tgit "$root" add -A
got="$(ref_gaps "$root" | grep -F 03-z.mdc | tr '\n' ' ')"
want=".cursor/rules/03-z.mdc -> 99-a.mdc .cursor/rules/03-z.mdc -> 99-b.mdc .cursor/rules/03-z.mdc -> 99-c.mdc .cursor/rules/03-z.mdc -> 99-d.mdc "
[ "$got" = "$want" ] && pass "refs: each link form a reader follows is read; a footnote is not" \
  || fail "refs: each link form a reader follows is read; a footnote is not (got: $got)"
rm -rf "$root"

# The rewriter on a planted Markdown file (not an index file), applied with the multi-session
# profile left out, so rules 08 and 09 are gone: every link form to a gone file becomes its text
# (an image loses its ! with it), a kept link stays, and code spans and fenced blocks of either
# fence are copied as they stand.
G9='../.cursor/rules/09-multi-session-work.mdc'
G8='../.cursor/rules/08-roles-and-orchestration.mdc'
root="$(setup_project single-repo)"
init_git "$root"
mkdir -p "$root/template/single-repo/docs"
{
  printf '# Planted\n\n'
  printf 'A [rule](%s) and [kept](../README.md) on one line.\n' "$G9"
  printf 'An [anchor](%s#locks) link.\n' "$G9"
  printf 'Code `[c](%s)` stays.\n' "$G9"
  printf '| [cell](%s) | b |\n' "$G9"
  printf 'A [t](%s "Title") title link.\n' "$G9"
  printf 'An [u](<%s>) angle link.\n' "$G9"
  printf 'An ![img](%s) image.\n' "$G9"
  printf 'Two: [x](%s) and [y](%s).\n\n' "$G9" "$G8"
  printf '```\n[f1](%s)\n```\n\n~~~\n[f2](%s)\n~~~\n' "$G9" "$G9"
  # A longer fence holding a ``` block closes only on its own run, so the block stays code.
  printf '\n````\n```\n[f3](%s)\n```\n[f4](%s)\n````\n\n' "$G9" "$G9"
  # An escaped bracket is no link; a link whose text is an image is rewritten from the inside;
  # a target with balanced parentheses is read whole.
  printf 'An \\[esc](%s) bracket.\n' "$G9"
  printf 'A [![badge](%s)](../README.md) badge.\n' "$G9"
  printf 'A [pa](%s#a(b)) tail.\n' "$G9"
  # A closing fence indented four spaces is code, not a close; a line that starts with an inline
  # span (an info string holding a backtick) opens no fence.
  printf '\n```\n    ```\n[n4b](%s)\n```\n\n' "$G9"
  printf '```a``` inline\n\n```\n[n5](%s)\n```\n' "$G9"
} >"$root/template/single-repo/docs/planted.md"
OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo 2>&1)"
want="$(
  printf '# Planted\n\n'
  printf 'A rule and [kept](../README.md) on one line.\n'
  printf 'An anchor link.\n'
  printf 'Code `[c](%s)` stays.\n' "$G9"
  printf '| cell | b |\n'
  printf 'A t title link.\n'
  printf 'An u angle link.\n'
  printf 'An img image.\n'
  printf 'Two: x and y.\n\n'
  printf '```\n[f1](%s)\n```\n\n~~~\n[f2](%s)\n~~~\n' "$G9" "$G9"
  printf '\n````\n```\n[f3](%s)\n```\n[f4](%s)\n````\n\n' "$G9" "$G9"
  printf 'An \\[esc](%s) bracket.\n' "$G9"
  printf 'A [badge](../README.md) badge.\n'
  printf 'A pa tail.\n'
  printf '\n```\n    ```\n[n4b](%s)\n```\n\n' "$G9"
  printf '```a``` inline\n\n```\n[n5](%s)\n```\n' "$G9"
)"
got="$(cat "$root/docs/planted.md" 2>&1)"
if [ "$got" = "$want" ]; then
  pass "rewriter: every link form to a gone file becomes its text; code and fences stay"
else
  fail "rewriter: every link form to a gone file becomes its text; code and fences stay"
  diff <(printf '%s\n' "$want") <(printf '%s\n' "$got") | sed 's/^/         /'
fi
rm -rf "$root"

# profile_of <reference>: the profile profiles.manifest ships the referenced file with, or nothing.
profile_of() {
  local ref="$1"
  while :; do
    case "$ref" in ./*) ref="${ref#./}" ;; ../*) ref="${ref#../}" ;; *) break ;; esac
  done
  awk -v r="$ref" '!/^#/ && NF >= 2 {
    if ($2 == r || (substr($2, length($2)) == "/" && index(r, $2) == 1)) { print $1; exit }
  }' "$TEMPLATE_ROOT/profiles.manifest"
}
# profile_named <file> <reference> <profile>: true when every line of <file> naming <reference>
# names it inside a code span, and the block holding that line names "<profile> profile". A block
# is the paragraph or the list item holding the line: it runs up to a blank line or the line that
# starts the list item, and down to a blank line or the next list item, so a re-wrap of the
# paragraph never moves the name out of it.
profile_named() {
  awk -v ref="$2" -v want="$3 profile" '
    function item(l) { return l ~ /^[ \t]*([-*+]|[0-9]+\.)[ \t]/ }
    { line[NR] = $0 }
    END {
      hits = 0
      for (i = 1; i <= NR; i++) {
        if (!index(line[i], ref)) continue
        hits++
        s = line[i]; inspan = 0
        while (match(s, /`[^`]*`/)) {
          if (index(substr(s, RSTART, RLENGTH), ref)) inspan = 1
          s = substr(s, RSTART + RLENGTH)
        }
        if (!inspan) exit 1
        a = i
        while (a > 1 && !item(line[a]) && line[a - 1] !~ /^[ \t]*$/) a--
        b = i
        while (b < NR && line[b + 1] !~ /^[ \t]*$/ && !item(line[b + 1])) b++
        text = ""
        for (k = a; k <= b; k++) text = text " " line[k]
        gsub(/[ \t]+/, " ", text)
        if (!index(text, want)) exit 1
      }
      exit (hits ? 0 : 1)
    }
  ' "$1"
}
root="$(mktemp -d "${TMPDIR:-/tmp}/apply-profile.XXXXXX")"
printf -- '- **A rule.** Run `tools/slot.sh` (multi-session profile) first.\n' >"$root/same.md"
printf -- '- **A rule.** Two files hold them (multi-session profile):\n  `tools/slot.conf` holds the count;\n  `tools/usage.conf` holds the floors.\n' \
  >"$root/up.md"
printf -- '- **One item** (multi-session profile).\n- **Another item.** Run `tools/slot.sh` here.\n' \
  >"$root/prev.md"
printf -- 'Run tools/slot.sh (multi-session profile).\n' >"$root/bare.md"
profile_named "$root/same.md" tools/slot.sh multi-session \
  && pass "profile: a code-span mention naming its profile on the same line is accepted" \
  || fail "profile: a code-span mention naming its profile on the same line is accepted"
profile_named "$root/up.md" tools/usage.conf multi-session \
  && pass "profile: the profile named two lines up in the same list item is accepted" \
  || fail "profile: the profile named two lines up in the same list item is accepted"
profile_named "$root/prev.md" tools/slot.sh multi-session \
  && fail "profile: a profile named only in the previous list item is refused" \
  || pass "profile: a profile named only in the previous list item is refused"
profile_named "$root/bare.md" tools/slot.sh multi-session \
  && fail "profile: a mention outside a code span is refused" \
  || pass "profile: a mention outside a code span is refused"
[ "$(profile_of ../tools/seat-worktree.sh)" = multi-session ] \
  && pass "profile: a ../ reference is looked up in the manifest" \
  || fail "profile: a ../ reference is looked up in the manifest ($(profile_of ../tools/seat-worktree.sh))"
rm -rf "$root"

# Known dead references, one per line: <kind> <file> -> <reference>. An entry no apply below
# produces fails as stale, so the list can only shrink. Kinds:
#   fixture  a test names a file it writes in its own scratch tree; not a reference to ship
#   guarded  the script tests that the file (or its profile) is present before it uses it
#   profile  a code-span mention of a file that ships only with a profile, in a block (the
#            paragraph or list item) that names that profile: the reader is told the file comes
#            with the profile. Each such entry is checked on every apply that produces it.
#   gap      a real dead reference in a shipped doc or rule. The owner of that file fixes the
#            text and deletes the line here; the check itself is never loosened to hide one.
# A Markdown link to a file the chosen profiles leave out is never a gap: apply.sh writes it as
# its link text, so no applied project carries one. The tool paths left name a file shipping only
# with the multi-session profile (rule 11's slot.sh, slot.conf and usage.conf; a product's
# ../tools/seat-worktree.sh): a core-only apply leaves the file out while the text that names it
# stays, saying which profile carries it, so they are of kind profile.
KNOWN_DEAD_REFS="$(
  cat <<'EOF'
fixture tools/gate.test.sh -> tools/broken.sh
fixture tools/gate.test.sh -> tools/fine.sh
fixture tools/gate.test.sh -> tools/x.test.sh
fixture product-template/tools/gate.test.sh -> tools/broken.sh
fixture product-template/tools/gate.test.sh -> tools/fine.sh
fixture product-template/tools/gate.test.sh -> tools/x.test.sh
fixture .githooks/pre-commit.test.sh -> tools/check-gate.sh
fixture product-template/.githooks/pre-commit.test.sh -> tools/check-gate.sh
fixture .githooks/pre-commit.test.sh -> tools/run.sh
fixture product-template/.githooks/pre-commit.test.sh -> tools/run.sh
fixture tools/gate.test.sh -> tools/a.sh
fixture tools/gate.test.sh -> tools/bad.sh
fixture tools/gate.test.sh -> tools/new.sh
fixture product-template/tools/gate.test.sh -> tools/a.sh
fixture product-template/tools/gate.test.sh -> tools/bad.sh
fixture product-template/tools/gate.test.sh -> tools/new.sh
fixture tools/check-patch.test.sh -> tools/elsewhere.sh
fixture tools/check-patch.test.sh -> tools/new.sh
fixture tools/check-patch.test.sh -> tools/new1.sh
fixture tools/check-patch.test.sh -> tools/new2.sh
fixture tools/check-patch.test.sh -> tools/one
fixture tools/check-patch.test.sh -> tools/one.sh
fixture tools/check-patch.test.sh -> tools/three.sh
fixture tools/check-patch.test.sh -> tools/two.sh
fixture .githooks/pre-commit.test.sh -> tools/check-bridge-drift.sh
fixture .githooks/pre-commit.test.sh -> tools/check-gitlinks.sh
fixture product-template/.githooks/pre-commit.test.sh -> tools/check-bridge-drift.sh
fixture product-template/.githooks/pre-commit.test.sh -> tools/check-gitlinks.sh
fixture .githooks/pre-commit.test.sh -> tools/ledger-claims.sh
fixture product-template/.githooks/pre-commit.test.sh -> tools/ledger-claims.sh
fixture product-template/.githooks/pre-commit.test.sh -> tools/gen-agents.sh
fixture tools/install-git-hooks.test.sh -> tools/check-gitlinks.sh
fixture product-template/tools/install-git-hooks.test.sh -> tools/check-gitlinks.sh
guarded .githooks/pre-commit -> tools/check-gate.sh
guarded .githooks/pre-commit -> tools/multiarch-check.sh
guarded product-template/.githooks/pre-commit -> tools/multiarch-check.sh
guarded product-template/.githooks/pre-commit -> tools/check-gate.sh
guarded product-template/.githooks/pre-commit -> tools/gen-agents.sh
guarded product-template/.githooks/pre-commit -> ./tools/tool-check.sh
guarded .claude/hooks/prompt-guard.sh -> ./tools/ledger-claims.sh
guarded product-template/.claude/hooks/prompt-guard.sh -> ./tools/ledger-claims.sh
guarded .claude/hooks/prompt-guard.sh -> tools/ledger-claims.sh
guarded product-template/.claude/hooks/prompt-guard.sh -> tools/ledger-claims.sh
guarded tools/gate.conf -> ./tools/multiarch-check.sh
guarded tools/gate.sh -> ./tools/multiarch-check.sh
guarded product-template/tools/gate.conf -> ./tools/multiarch-check.sh
guarded product-template/tools/gate.sh -> ./tools/multiarch-check.sh
guarded tools/gate.conf -> ../tools/multiarch-check.sh
guarded product-template/tools/gate.conf -> ../tools/multiarch-check.sh
guarded product-template/.github/workflows/release.yml.example -> tools/multiarch-check.sh
guarded .githooks/pre-commit -> tools/check-bridge-drift.sh
guarded .githooks/pre-commit -> tools/check-gitlinks.sh
guarded product-template/.githooks/pre-commit -> tools/check-bridge-drift.sh
guarded product-template/.githooks/pre-commit -> tools/check-gitlinks.sh
guarded .githooks/pre-commit -> tools/ledger-claims.sh
guarded product-template/.githooks/pre-commit -> tools/ledger-claims.sh
guarded product-template/.githooks/post-merge -> tools/gen-agents.sh
guarded tools/guard-faults.test.sh -> tools/ledger-claims.sh
guarded .githooks/pre-commit -> tools/check-gate-contract.sh
guarded product-template/.githooks/pre-commit -> tools/check-gate-contract.sh
guarded .githooks/pre-commit.test.sh -> tools/check-gate-contract.sh
guarded product-template/.githooks/pre-commit.test.sh -> tools/check-gate-contract.sh
guarded product-template/.githooks/pre-commit -> tools/check-current-state.sh
guarded product-template/.githooks/pre-commit.test.sh -> tools/check-current-state.sh
guarded product-template/.githooks/pre-commit -> tools/check-rule-budget.sh
guarded product-template/.githooks/pre-commit -> tools/check-rule-budget.conf
guarded product-template/.githooks/pre-commit.test.sh -> tools/check-rule-budget.sh
guarded product-template/.githooks/pre-commit.test.sh -> tools/check-rule-budget.conf
profile .cursor/rules/05-issues-tracking.mdc -> tools/allocate-name.sh
profile .cursor/rules/11-concurrency-and-resources.mdc -> tools/slot.sh
profile .cursor/rules/11-concurrency-and-resources.mdc -> tools/slot.conf
profile .cursor/rules/11-concurrency-and-resources.mdc -> tools/usage.conf
profile .cursor/rules/16-delivery-and-ci.mdc -> tools/allocate-name.sh
profile SETUP.md -> ./tools/seat-worktree.sh
profile docs/decisions.md -> tools/allocate-name.sh
profile product-template/SETUP.md -> ../tools/seat-worktree.sh
EOF
)"
# Every profile profiles.manifest names, in its order: a profile added there is censused too.
ALL_PROFILES="$(awk '!/^#/ && NF >= 2 && !seen[$1]++ { print $1 }' "$TEMPLATE_ROOT/profiles.manifest" \
  | paste -sd, -)"
[ -n "$ALL_PROFILES" ] && pass "refs: the census reads its profiles from profiles.manifest ($ALL_PROFILES)" \
  || fail "refs: the census reads its profiles from profiles.manifest (none found)"
seen="$(mktemp "${TMPDIR:-/tmp}/apply-refs.XXXXXX")"
# census <label> <root> [<prefix>]: the dead references of the applied project at <root>, each
# known or a finding; every one is recorded in $seen for the stale check, and a kind-profile entry
# is checked against the block that names it. A product stamped by `apply.sh product` holds the
# files of product-template/, so its paths are matched under that prefix.
census() {
  local label="$1" root="$2" prefix="${3:-}" gaps unknown g f r p
  # An apply that staged nothing would have no reference to find: the census needs the core.
  if ! git -C "$root" diff --cached --name-only | grep -qx 'CLAUDE.md'; then
    fail "$label: the apply staged the core (CLAUDE.md), so there is something to census"
    return
  fi
  gaps="$(ref_gaps "$root" | sed "s|^|$prefix|")"
  [ -n "$gaps" ] && printf '%s\n' "$gaps" >>"$seen"
  unknown="$(while IFS= read -r g; do
    [ -n "$g" ] || continue
    grep -qxF -- "$g" <<<"$(sed -E 's/^[a-z]+ //' <<<"$KNOWN_DEAD_REFS")" || printf '%s\n' "$g"
  done <<<"$gaps")"
  while IFS= read -r g; do
    [ -n "$g" ] || continue
    grep -qxF -- "profile $g" <<<"$KNOWN_DEAD_REFS" || continue
    f="${g%% -> *}"
    r="${g#* -> }"
    p="$(profile_of "$r")"
    if [ -z "$p" ]; then
      fail "$label: $g is of kind profile, but no profile ships $r"
    elif ! profile_named "$root/${f#"$prefix"}" "$r" "$p"; then
      fail "$label: $g is of kind profile, but its block does not name the $p profile"
    fi
  done <<<"$gaps"
  if [ -z "$unknown" ]; then
    pass "$label: every named tool, workflow and link exists, or is known"
  else
    fail "$label: dead references not in KNOWN_DEAD_REFS:"
    printf '%s\n' "$unknown" | sed 's/^/         /'
  fi
}
# Each variant with no profile, each profile alone, and all of them; then a product stamped by
# `apply.sh product` with none and with all, inside a superproject applied with the same set.
for v in single-repo superproject; do
  for w in none ${ALL_PROFILES//,/ } "$ALL_PROFILES"; do
    label="$w"
    [ "$w" = "$ALL_PROFILES" ] && label=all
    root="$(setup_project "$v")"
    init_git "$root"
    OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh "$v" --with "$w" 2>&1)"
    census "$v profiles $label" "$root"
    rm -rf "$root"
  done
done
for w in none "$ALL_PROFILES"; do
  label=all
  [ "$w" = none ] && label=none
  root="$(setup_project superproject)"
  init_git "$root"
  OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh superproject --with "$w" 2>&1)"
  mkdir -p "$root/prod"
  init_git "$root/prod"
  OUT="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh product prod --with "$w" 2>&1)"
  census "product profiles $label" "$root/prod" product-template/
  rm -rf "$root"
done
stale="$(while IFS= read -r k; do
  grep -qxF -- "${k#* }" "$seen" || printf '%s\n' "$k"
done <<<"$KNOWN_DEAD_REFS")"
if [ -z "$stale" ]; then
  pass "refs: every KNOWN_DEAD_REFS entry is still produced"
else
  fail "refs: KNOWN_DEAD_REFS entries no apply produces (delete them):"
  printf '%s\n' "$stale" | sed 's/^/         /'
fi
bad_kind="$(grep -vE '^(fixture|guarded|profile|gap) ' <<<"$KNOWN_DEAD_REFS")"
[ -z "$bad_kind" ] && pass "refs: every known entry has a kind" \
  || fail "refs: known entries without a kind: $bad_kind"
rm -f "$seen"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (test_apply.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (test_apply.sh)"
  exit 1
fi
