#!/usr/bin/env bash
#
# check-placeholders.test.sh - behavioural tests for tools/check-placeholders.sh.
#
# Run:  bash tools/check-placeholders.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/check-placeholders.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/placeholders-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test
g() { git -c core.hooksPath=/dev/null "$@"; }

run_in() {
  local d="$1"
  shift
  OUT="$(cd "$d" && bash "$TOOL" "$@" 2>&1)"
  RC=$?
}
last_line() { printf '%s\n' "$1" | tail -n 1; }

echo "check-placeholders.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

# --- a repository with markers in two files, an excluded template, a binary, an untracked file
R="$W/repo"
g init -q "$R"
mkdir -p "$R/docs" "$R/tools"
printf 'name: <<FILL: project name>>\nok line\nowner: <<FILL: owner>>\n' >"$R/README.md"
printf 'x\n<<FILL: second>>\n' >"$R/docs/guide.md"
printf '<<FILL: template only>>\n' >"$R/docs/TEMPLATE-notes.md"
printf '<<FILL: root template>>\n' >"$R/TEMPLATE.md"
printf '<<FILL: self>>\n' >"$R/tools/check-placeholders.sh"
printf '<<FILL: self test>>\n' >"$R/tools/check-placeholders.test.sh"
printf 'a\000b <<FILL: in binary>>\n' >"$R/blob.bin"
printf '<<FILL: other>>\n' >"$R/docs/extra.md"
g -C "$R" add -A
g -C "$R" commit -q -m "init"
printf '<<FILL: untracked>>\n' >"$R/untracked.md"

run_in "$R" --exclude 'docs/extra.md'
[ "$RC" -eq 1 ] && pass "markers remain: exit 1" || fail "markers remain: exit 1 (rc=$RC out=$OUT)"
contains "$OUT" "README.md:1: name: <<FILL: project name>>" && pass "finding printed as file:line: text" || fail "finding format ($OUT)"
contains "$OUT" "README.md:3: " && pass "second marker in the same file" || fail "second marker ($OUT)"
contains "$OUT" "docs/guide.md:2: " && pass "marker in a second file" || fail "second file ($OUT)"
contains "$OUT" "TEMPLATE" && fail "TEMPLATE files are excluded ($OUT)" || pass "TEMPLATE files are excluded"
contains "$OUT" "check-placeholders" && fail "the tool and its test are excluded ($OUT)" || pass "the tool and its test are excluded"
contains "$OUT" "blob.bin" && fail "binary file ignored ($OUT)" || pass "binary file ignored"
contains "$OUT" "untracked.md" && fail "untracked file ignored in a repo ($OUT)" || pass "untracked file ignored in a repo"
contains "$OUT" "extra.md" && fail "--exclude drops the file ($OUT)" || pass "--exclude drops the file"
contains "$OUT" "3 placeholder(s) in 2 file(s)" && pass "count line" || fail "count line ($OUT)"
[ "$(last_line "$OUT")" = "VERDICT: finding" ] && pass "finding verdict" || fail "finding verdict ($OUT)"

# --- without --exclude the extra file counts too
run_in "$R"
contains "$OUT" "docs/extra.md:1: " && pass "without --exclude the file is listed" || fail "extra listed ($OUT)"
contains "$OUT" "4 placeholder(s) in 3 file(s)" && pass "count includes it" || fail "count 4/3 ($OUT)"

# --- --exclude is repeatable
run_in "$R" --exclude 'docs/extra.md' --exclude 'docs/guide.md'
contains "$OUT" "2 placeholder(s) in 1 file(s)" && pass "--exclude repeatable" || fail "repeatable ($OUT)"

# --- --count prints only the count and the verdict
run_in "$R" --count
[ "$RC" -eq 1 ] && pass "--count: exit 1 with markers" || fail "--count rc ($RC)"
contains "$OUT" "README.md:1" && fail "--count hides findings ($OUT)" || pass "--count hides findings"
contains "$OUT" "placeholder(s) in" && pass "--count prints the count line" || fail "--count line ($OUT)"
[ "$(last_line "$OUT")" = "VERDICT: finding" ] && pass "--count verdict" || fail "--count verdict ($OUT)"

# --- a clean repository
C="$W/clean"
g init -q "$C"
printf 'nothing to fill\n' >"$C/README.md"
printf '<<FILL: only in template>>\n' >"$C/TEMPLATE-x.md"
g -C "$C" add -A
g -C "$C" commit -q -m "init"
run_in "$C"
[ "$RC" -eq 0 ] && pass "clean repo: exit 0" || fail "clean repo (rc=$RC out=$OUT)"
contains "$OUT" "0 placeholder(s) in 0 file(s)" && pass "clean count line" || fail "clean count ($OUT)"
[ "$(last_line "$OUT")" = "VERDICT: verified" ] && pass "clean verdict verified" || fail "clean verdict ($OUT)"

# --- outside a repository: find fallback, .git/ skipped
N="$W/plain"
mkdir -p "$N/sub" "$N/.git"
printf '<<FILL: here>>\n' >"$N/sub/a.txt"
printf '<<FILL: in dot git>>\n' >"$N/.git/inner"
GIT_CEILING_DIRECTORIES="$W" run_in "$N"
[ "$RC" -eq 1 ] && contains "$OUT" "sub/a.txt:1: " && pass "non-repo: finds files with find" || fail "non-repo (rc=$RC out=$OUT)"
contains "$OUT" ".git/inner" && fail "non-repo: .git/ skipped ($OUT)" || pass "non-repo: .git/ skipped"

# --- error paths
run_in "$C" --bogus
[ "$RC" -eq 2 ] && pass "bad option: exit 2" || fail "bad option (rc=$RC)"
[ "$(last_line "$OUT")" = "VERDICT: could not check" ] && pass "bad option verdict" || fail "bad option verdict ($OUT)"
run_in "$C" --exclude
[ "$RC" -eq 2 ] && pass "--exclude without value: exit 2" || fail "--exclude no value (rc=$RC)"
run_in "$C" --help
[ "$RC" -eq 0 ] && contains "$OUT" "Usage" && pass "--help: usage, exit 0" || fail "--help (rc=$RC)"

# --- a mention of the marker is not a placeholder; product-template/ is a seed; nothing
# scanned is not a pass.
M="$W/mention"
g init -q "$M"
mkdir -p "$M/product-template"
printf 'Replace every `<<FILL: ...>>` marker.\nName: `<<FILL: PROJECT_NAME>>`\n' >"$M/README.md"
printf 'See `<<FILL: ...>>`, then <<FILL: X>>\n' >"$M/both.md"
printf 'name: <<FILL: product name>>\n' >"$M/product-template/README.md"
g -C "$M" add -A
g -C "$M" commit -q -m "init"
run_in "$M"
contains "$OUT" "README.md:2: " && pass "a placeholder inside inline code still counts" \
  || fail "a placeholder inside inline code still counts ($OUT)"
contains "$OUT" "README.md:1: " && fail "the inline-code mention \`<<FILL: ...>>\` is skipped ($OUT)" \
  || pass "the inline-code mention \`<<FILL: ...>>\` is skipped"
contains "$OUT" "both.md:1: " && pass "a mention beside a real marker: the marker counts" \
  || fail "a mention beside a real marker: the marker counts ($OUT)"
contains "$OUT" "product-template/" && fail "product-template/ is excluded ($OUT)" \
  || pass "product-template/ is excluded"
contains "$OUT" "2 placeholder(s) in 2 file(s)" && pass "mention count line" || fail "mention count line ($OUT)"

# A staged CI example is filled when the pipeline is turned on, which is the owner's decision and renames
# it; until then its markers are not this project's to fill, and under its real name they are.
mkdir -p "$M/.github/workflows"
printf 'uses: <<FILL: COMMIT_SHA>>\n' >"$M/.github/workflows/ci.yml.example"
printf 'uses: <<FILL: COMMIT_SHA>>\n' >"$M/.github/workflows/live.yml"
g -C "$M" add -A
run_in "$M"
contains "$OUT" "ci.yml.example" && fail "a staged workflow example is not scanned ($OUT)" \
  || pass "a staged workflow example is not scanned"
contains "$OUT" "live.yml:1: " && pass "a workflow that runs is" || fail "a workflow that runs is ($OUT)"

E="$W/empty"
g init -q "$E"
printf '<<FILL: x>>\n' >"$E/untracked.md"
run_in "$E"
[ "$RC" -eq 2 ] && [ "$(last_line "$OUT")" = "VERDICT: could not check" ] \
  && pass "nothing tracked: could not check, exit 2" || fail "nothing tracked: could not check, exit 2 (rc=$RC out=$OUT)"

# The shipped gate.conf examples are orientation, not placeholders a project must fill.
if [ -f "$HERE/gate.conf" ]; then
  if grep -qF '<<FILL:' "$HERE/gate.conf"; then fail "gate.conf examples carry no <<FILL: marker"; else pass "gate.conf examples carry no <<FILL: marker"; fi
fi

if [ "$FAILS" -eq 0 ]; then
  echo "PASS (check-placeholders.test.sh)"
  exit 0
fi
echo "FAIL: $FAILS check(s) (check-placeholders.test.sh)"
exit 1
