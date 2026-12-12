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

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_ROOT="$(cd "$TESTS_DIR/../.." && pwd)"
APPLY="$TEMPLATE_ROOT/apply.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() { printf '  FAIL - %s\n' "$1"; FAILS=$((FAILS + 1)); }
contains() { case "$1" in *"$2"*) return 0;; *) return 1;; esac; }

# A throwaway project: <root>/template/{apply.sh,<variant>/...}
setup_project() {
  local variant="$1" root
  root="$(mktemp -d "${TMPDIR:-/tmp}/apply-test.XXXXXX")"
  mkdir -p "$root/template"
  cp "$APPLY" "$root/template/apply.sh"
  chmod +x "$root/template/apply.sh"
  cp -R "$TEMPLATE_ROOT/$variant" "$root/template/$variant"
  printf '%s' "$root"
}

init_git() { ( cd "$1" && git init -q && git config user.email t@t.test && git config user.name tester ); }

# A fake `claude` that records its invocations to $1/calls.log.
make_fake_claude() {
  local bin="$1"
  mkdir -p "$bin"
  cat > "$bin/claude" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$bin/calls.log"
exit 0
EOF
  chmod +x "$bin/claude"
}

run_apply() { # <project-root> <variant> [extra args...]; sets OUT and CODE
  local root="$1" variant="$2"; shift 2
  OUT="$(cd "$root/template" && "$@" bash ./apply.sh "$variant" 2>&1)"; CODE=$?
}

echo "test_apply.sh"

# --- existence -----------------------------------------------------------------------------
[ -f "$APPLY" ] && pass "apply.sh exists" || { fail "apply.sh exists"; echo "FAIL: 1"; exit 1; }
[ -x "$APPLY" ] && pass "apply.sh is executable" || fail "apply.sh is executable"

# --- Case 1: no variant -> usage error -----------------------------------------------------
out="$(bash "$APPLY" 2>&1)"; code=$?
[ "$code" -ne 0 ] && pass "no-arg: non-zero exit" || fail "no-arg: non-zero exit"
contains "$out" "Usage" && pass "no-arg: prints usage" || fail "no-arg: prints usage"

# --- Case 2: invalid variant -> error ------------------------------------------------------
root="$(setup_project single-repo)"
out="$(cd "$root/template" && bash ./apply.sh bogus 2>&1)"; code=$?
[ "$code" -ne 0 ] && pass "bad-variant: non-zero exit" || fail "bad-variant: non-zero exit"
contains "$out" "Usage" && pass "bad-variant: prints usage" || fail "bad-variant: prints usage"
rm -rf "$root"

# --- Case 3: happy path, git repo, single-repo ---------------------------------------------
root="$(setup_project single-repo)"; init_git "$root"
bin="$root/fakebin"; make_fake_claude "$bin"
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

# --- Case 4: refuse to clobber existing rules without --force ------------------------------
root="$(setup_project single-repo)"; init_git "$root"
run_apply "$root" single-repo env "CLAUDE_CLI=nope-no-claude-xyz"   # first apply
first_code=$CODE
run_apply "$root" single-repo env "CLAUDE_CLI=nope-no-claude-xyz"   # second apply, no --force
[ "$first_code" -eq 0 ] && pass "reapply: first apply ok" || fail "reapply: first apply ok"
[ "$CODE" -ne 0 ] && pass "reapply: refuses without --force" || fail "reapply: refuses without --force"
contains "$OUT" "force" && pass "reapply: mentions --force" || fail "reapply: mentions --force"
rm -rf "$root"

# --- Case 5: --force re-applies and gitignore stays idempotent -----------------------------
root="$(setup_project single-repo)"; init_git "$root"
run_apply "$root" single-repo env "CLAUDE_CLI=nope"                              # first apply
OUT2="$(cd "$root/template" && CLAUDE_CLI=nope bash ./apply.sh single-repo --force 2>&1)"; C2=$?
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
  pass "no-claude: prints declarative note"; else fail "no-claude: prints declarative note"; fi
rm -rf "$root"

# --- Case 7: superproject copies product-template and advises submodule steps ---------------
root="$(setup_project superproject)"; init_git "$root"
run_apply "$root" superproject env "CLAUDE_CLI=nope"
[ "$CODE" -eq 0 ] && pass "super: exit 0" || fail "super: exit 0 (out=$OUT)"
[ -d "$root/product-template" ] && pass "super: copied product-template" || fail "super: copied product-template"
contains "$OUT" "submodule" && pass "super: advises submodule steps" || fail "super: advises submodule steps"
rm -rf "$root"

# --- Case 8: stages only the files it copied, never the user's own untracked files ------------
root="$(setup_project single-repo)"; init_git "$root"
printf 'mine\n' > "$root/notes.txt"
run_apply "$root" single-repo env "CLAUDE_CLI=nope"
staged="$(git -C "$root" diff --cached --name-only)"
if printf '%s\n' "$staged" | grep -qx 'notes.txt'; then fail "explicit: user's untracked file NOT staged"
else pass "explicit: user's untracked file NOT staged"; fi
contains "$staged" "issues.md" && pass "explicit: applied files staged" || fail "explicit: applied files staged"
grep -q 'add -A' "$APPLY" && fail "explicit: apply.sh never runs git add -A" || pass "explicit: apply.sh never runs git add -A"
rm -rf "$root"

# --- Case 9: the ignore line follows the template folder's own name -------------------------
root="$(mktemp -d "${TMPDIR:-/tmp}/apply-test.XXXXXX")"; mkdir -p "$root/my_starter"
cp "$APPLY" "$root/my_starter/apply.sh"; cp -R "$TEMPLATE_ROOT/single-repo" "$root/my_starter/single-repo"
init_git "$root"
OUT="$(cd "$root/my_starter" && CLAUDE_CLI=nope bash ./apply.sh single-repo 2>&1)"; CODE=$?
[ "$CODE" -eq 0 ] && pass "name: exit 0" || fail "name: exit 0 (out=$OUT)"
grep -qxF "my_starter/" "$root/.gitignore" && pass "name: gitignore has my_starter/" || fail "name: gitignore has my_starter/"
if git -C "$root" diff --cached --name-only | grep -q '^my_starter'; then fail "name: my_starter/ NOT staged"
else pass "name: my_starter/ NOT staged"; fi
rm -rf "$root"

echo ""
if [ "$FAILS" -eq 0 ]; then echo "PASS (test_apply.sh)"; exit 0
else echo "FAIL: $FAILS check(s) (test_apply.sh)"; exit 1; fi
