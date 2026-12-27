#!/usr/bin/env bash
#
# test_workflow_examples.sh - the CI and audit workflow examples can reach what they check.
#
# In a superproject the products are separate private repositories. GitHub's default job token
# reads only the repository the workflow runs in, so a root checkout with submodules, a root audit
# and a product job that reads the workspace root each need a token that can read the others
# (SUBMODULE_TOKEN), and a product needs its own scheduled audit. These are examples, not
# live workflows, so the test reads them as text.
#
# Run:  bash tools/tests/test_workflow_examples.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_ROOT="$(cd "$TESTS_DIR/../.." && pwd)"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}

echo "test_workflow_examples.sh"

SP="$TEMPLATE_ROOT/superproject"
PT="$SP/product-template"
TOKEN='secrets.SUBMODULE_TOKEN'

# code_line <file> <fixed string>: the number of the first line holding the string that is not a
# YAML comment, or nothing.
code_line() {
  awk -v s="$2" '!/^[ \t]*#/ && index($0, s) { print NR; exit }' "$1" 2>/dev/null
}
# has <label> <file> <fixed string>
has() {
  if [ -f "$2" ] && grep -qF -- "$3" "$2"; then pass "$1"; else fail "$1 ($2 lacks '$3')"; fi
}

has "root CI: the checkout with submodules uses the token" "$SP/.github/workflows/ci.yml.example" \
  "token: \${{ $TOKEN }}"
has "root CI: says why the default token is not enough" "$SP/.github/workflows/ci.yml.example" \
  "SUBMODULE_TOKEN"
has "root audit: the checkout uses the token" "$SP/.github/workflows/dependency-audit.yml.example" \
  "token: \${{ $TOKEN }}"
has "root audit: checks out the products" "$SP/.github/workflows/dependency-audit.yml.example" \
  "submodules: true"
has "product CI: an optional root checkout with the token" "$PT/.github/workflows/ci.yml.example" \
  "#     token: \${{ $TOKEN }}"

# The root gate's shell step exits 3 without shellcheck and shfmt, so the root CI example shows how
# to install them, commented, before the gate step.
CI="$SP/.github/workflows/ci.yml.example"
has "root CI: a commented shellcheck and shfmt install step" "$CI" \
  "# - name: Install shellcheck and shfmt"
i="$(grep -nF -- '# - name: Install shellcheck and shfmt' "$CI" | head -1 | cut -d: -f1)"
g="$(grep -nF -- '- name: Verification gate' "$CI" | head -1 | cut -d: -f1)"
if [ -n "$i" ] && [ -n "$g" ] && [ "$i" -lt "$g" ]; then
  pass "root CI: the install step comes before the gate step"
else
  fail "root CI: the install step comes before the gate step (install '$i', gate '$g')"
fi

# A product's replaced gate can stop answering the way the root hook and CI read it; the root CI
# example runs the gate contract check over every product, beside the other root checks.
has "root CI: runs the gate contract check" "$CI" "run: ./tools/check-gate-contract.sh"

# Every variant's gate runs the same shell step, so the single-repo and product CI examples show
# the same commented install step before their gate step.
for pair in "single-repo CI:$TEMPLATE_ROOT/single-repo/.github/workflows/ci.yml.example" \
  "product CI:$PT/.github/workflows/ci.yml.example"; do
  label="${pair%%:*}"
  CI="${pair#*:}"
  has "$label: a commented shellcheck and shfmt install step" "$CI" \
    "# - name: Install shellcheck and shfmt"
  i="$(grep -nF -- '# - name: Install shellcheck and shfmt' "$CI" | head -1 | cut -d: -f1)"
  g="$(grep -nF -- '- name: Verification gate' "$CI" | head -1 | cut -d: -f1)"
  if [ -n "$i" ] && [ -n "$g" ] && [ "$i" -lt "$g" ]; then
    pass "$label: the install step comes before the gate step"
  else
    fail "$label: the install step comes before the gate step (install '$i', gate '$g')"
  fi
done

# The product bootstrap names a product audit example; product-template must ship it, and it is
# the single-repo audit example (one project's own audit) byte for byte.
if [ -f "$PT/.github/workflows/dependency-audit.yml.example" ]; then
  pass "product-template ships dependency-audit.yml.example"
  if cmp -s "$PT/.github/workflows/dependency-audit.yml.example" \
    "$TEMPLATE_ROOT/single-repo/.github/workflows/dependency-audit.yml.example"; then
    pass "product audit example matches the single-repo one"
  else
    fail "product audit example matches the single-repo one"
  fi
else
  fail "product-template ships dependency-audit.yml.example"
fi

# Every audit example sets up the scanners audit.conf names, runs the audit so that a scanner
# skipped for a missing tool fails the job, and also runs when a lockfile changes
# (a new dependency is audited when it lands, not at the next schedule).
for f in "$TEMPLATE_ROOT/single-repo/.github/workflows/dependency-audit.yml.example" \
  "$PT/.github/workflows/dependency-audit.yml.example" \
  "$SP/.github/workflows/dependency-audit.yml.example"; do
  l="${f#"$TEMPLATE_ROOT"/}"
  has "$l: a scanner setup step" "$f" "# - name: Set up the scanners tools/audit.conf names"
  has "$l: runs the audit with --require-tools" "$f" "run: ./tools/audit.sh --require-tools"
  has "$l: runs on a push" "$f" "  push:"
  has "$l: the push is filtered by paths" "$f" "    paths:"
  has "$l: names common lockfiles" "$f" '# - "**/package-lock.json"'
  has "$l: runs when the audit conf changes" "$f" '- "tools/audit.conf"'
done
has "root audit: a product's lockfile reaches the root as a gitlink" \
  "$SP/.github/workflows/dependency-audit.yml.example" "gitlink"

# The artifacts profile ships a release example in every copy, staged off like the others: it
# runs the target-matrix check (tools/multiarch-check.sh, reading multiarch.conf) before it builds,
# so a release can never ship the build machine's architecture alone. A product of a superproject
# has no checker of its own and reads the workspace root's.
for v in single-repo superproject superproject/product-template; do
  f="$TEMPLATE_ROOT/$v/.github/workflows/release.yml.example"
  has "$v release: ships release.yml.example" "$f" "name: Release"
  has "$v release: staged off until renamed" "$f" "rename to \`release.yml\`"
  has "$v release: the targets come from multiarch.conf" "$f" "multiarch.conf"
  # The checks below read code lines only: a match in a comment never passes them.
  c="$(code_line "$f" 'c=tools/multiarch-check.sh')"
  w="$(code_line "$f" 'workspace-root/tools/multiarch-check.sh')"
  r="$(code_line "$f" 'bash "$c"')"
  b="$(code_line "$f" '- name: Build and publish every target')"
  [ -n "$c" ] && pass "$v release: a code line names the target-matrix check" \
    || fail "$v release: a code line names the target-matrix check"
  [ -n "$w" ] && pass "$v release: a product falls back to the workspace root's checker" \
    || fail "$v release: a product falls back to the workspace root's checker"
  if [ -n "$c" ] && [ -n "$r" ] && [ -n "$b" ] && [ "$c" -lt "$r" ] && [ "$r" -lt "$b" ]; then
    pass "$v release: a bash line runs the matrix check before the build"
  else
    fail "$v release: a bash line runs the matrix check before the build (name '$c', run '$r', build '$b')"
  fi
done
if awk '$1 == "artifacts" && $2 == ".github/workflows/release.yml.example" { f = 1 } END { exit !f }' \
  "$TEMPLATE_ROOT/profiles.manifest"; then
  pass "profiles.manifest ships release.yml.example with the artifacts profile"
else
  fail "profiles.manifest ships release.yml.example with the artifacts profile"
fi

# The CI step that runs the pre-commit hook on a pull request is run here as it is written, in a clone
# checked out the way the runner does it - detached, nobody recorded, nothing staged - and must pass a
# clean change and refuse one that was committed without the hook.
W="$(mktemp -d "${TMPDIR:-/tmp}/workflow-examples.XXXXXX")"
trap 'rm -rf "$W"' EXIT
step_script() { # step_script <workflow>: the run block of that step, the base branch filled in
  awk '/- name: Run the pre-commit hook on the whole change/ { on = 1 }
    on && /run: \|/ { body = 1; match($0, /^ */); ind = RLENGTH + 2; next }
    body && NF && match($0, /^ */) && RLENGTH < ind { exit }
    body { print substr($0, ind + 1) }' "$1" | sed 's/\${{ github.base_ref }}/main/g'
}
q() { env -u GIT_DIR -u GIT_INDEX_FILE git -c user.name=t -c user.email=t@example.com -c core.hooksPath=/dev/null "$@"; }
for v in single-repo superproject/product-template; do
  script="$(step_script "$TEMPLATE_ROOT/$v/.github/workflows/ci.yml.example")"
  [ -n "$script" ] && pass "$v CI: has the hook step" || fail "$v CI: has the hook step"
  R="$W/$(basename "$v")"
  cp -R "$TEMPLATE_ROOT/$v" "$R"
  q init -q -b main "$R"
  q -C "$R" add -A
  q -C "$R" commit -q -m "chore: base"
  for change in clean leaked; do
    q -C "$R" checkout -q -B "$change" main
    printf 'a change\n' >"$R/note.txt"
    # A fake key built here, so this file never carries one a scanner would flag.
    [ "$change" = clean ] || printf 'key = %s\n' "AKIA""ABCDEFGHIJKLMNOP" >"$R/note.txt"
    q -C "$R" add note.txt
    q -C "$R" commit -q -m "chore: $change"
    q clone -q "$R" "$W/run" && q -C "$W/run" checkout -q --detach "origin/$change"
    OUT="$(cd "$W/run" && env -u GIT_DIR -u GIT_INDEX_FILE HOME="$W" GIT_CONFIG_NOSYSTEM=1 bash -e -c "$script" 2>&1 </dev/null)"
    RC=$?
    rm -rf "$W/run"
    case "$change:$RC:$OUT" in
      clean:0:* | leaked:1:*"possible secret"*) pass "$v CI: the hook step judges a $change change" ;;
      *) fail "$v CI: the hook step judges a $change change (rc=$RC $OUT)" ;;
    esac
  done
done

# The document checks are a job of their own: in the security job, a failed scan would hide them.
for v in single-repo superproject/product-template; do
  job="$(awk '/^  [a-z-]+:$/ { on = ($1 == "docs:") } on' "$TEMPLATE_ROOT/$v/.github/workflows/ci.yml.example")"
  ok=1
  for step in "actions/checkout" check-placeholders.sh check-portable-paths.sh "issue-register.sh --check" LINK_CHECK_COMMAND; do
    case "$job" in *"$step"*) ;; *) ok=0 ;; esac
  done
  if [ "$ok" -eq 1 ]; then pass "$v CI: the document checks are a job of their own"; else fail "$v CI: the document checks are a job of their own"; fi
done

# A single repository reads only itself: its examples need no extra token.
for f in "$TEMPLATE_ROOT"/single-repo/.github/workflows/*.example; do
  if grep -qF "$TOKEN" "$f"; then fail "single-repo: $(basename "$f") needs no extra token"; else pass "single-repo: $(basename "$f") needs no extra token"; fi
done

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (test_workflow_examples.sh)"
  exit 0
fi
echo "FAIL: $FAILS check(s) (test_workflow_examples.sh)"
exit 1
