#!/usr/bin/env bash
#
# issue-register.test.sh - behavioural tests for tools/issue-register.sh.
#
# Builds small issues.md fixtures in a scratch directory and runs --check and --write against them.
#
# Run:  bash tools/issue-register.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/issue-register.sh"
FRAME="$HERE/../issues.md"
# The start of the template's fill marker, built in two pieces so this file carries no marker of
# its own: check-placeholders.sh lists every one left in a project, and one here could never go.
FILL='<<''FILL:'

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/issue-register-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT

run() {
  OUT="$(bash "$TOOL" "$@" 2>&1)"
  RC=$?
}
last_line() { printf '%s\n' "$OUT" | tail -n 1; }

# expect <label> <rc> [substring]: asserts the last run's exit code and, optionally, a substring.
expect() {
  if [ "$RC" -eq "$2" ]; then pass "$1: exit $2"; else fail "$1: exit $2 (rc=$RC out=$OUT)"; fi
  if [ $# -ge 3 ]; then
    if contains "$OUT" "$3"; then pass "$1: reports '$3'"; else fail "$1: reports '$3' ($OUT)"; fi
  fi
}

# entry <id> <title> <severity> <state>: one entry body, fields in the order the frames use.
entry() {
  printf '## %s - %s\n\n**Severity:** %s\n' "$1" "$2" "$3"
  printf '**Status:** confirmed\n**State:** %s\n\n' "$4"
  printf '**What it is.** x\n\n'
}

# reg <file> <footer-n> <rows-text> <entries-text>: a minimal register around the given parts.
reg() {
  {
    printf '# Known issues\n\nID prefix for this repository: `R-NN`.\n\n## Open issues\n\n'
    printf '%s\n' "$4"
    printf '## Summary\n\n| ID | Title | Severity |\n|----|-------|----------|\n%s\n\n' "$3"
    printf '## Used ids\n\nIds at or below `%s` have been used and are never\nreused.\n' "$2"
  } >"$1"
}

echo "issue-register.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

# The shipped frame: "could not check" while its prefix is a placeholder, else verified.
cp "$FRAME" "$W/frame.md"
FPFX="$(sed -n 's/^ID prefix for this [^:]*: `\([^`]*\)-NN`.*/\1/p' "$FRAME" | head -n 1)"
run --check "$W/frame.md"
if [[ "$FPFX" =~ ^[A-Z][A-Z0-9]*$ ]]; then
  expect "shipped frame, prefix $FPFX" 0 "VERDICT: verified"
else
  expect "shipped frame, prefix not yet set" 2 "VERDICT: could not check"
fi

# The frame with its prefix filled in, as bootstrap does, is clean.
P="${FPFX}"
[[ "$P" =~ ^[A-Z][A-Z0-9]*$ ]] || P=R
sed "s/^\(ID prefix for this [^:]*: \`\)[^\`]*-NN\`/\1$P-NN\`/" "$FRAME" >"$W/frame.md"
run --check "$W/frame.md"
expect "frame with its prefix filled" 0 "VERDICT: verified"
[ "$(last_line)" = "VERDICT: verified" ] && pass "clean frame: verdict is last line" || fail "clean frame: verdict last ($OUT)"

# Default mode is --check and default path is issues.md in the current directory.
OUT="$(cd "$W" && cp frame.md issues.md && bash "$TOOL" 2>&1)"
RC=$?
expect "default args" 0

# A prefix may carry digits after its first capital.
{
  printf '# Known issues\n\nID prefix for this repository: `A2-NN`.\n\n'
  entry A2-01 "one" high open
  printf '## Summary\n\n| ID | Title | Severity |\n|----|-------|----------|\n'
  printf '| A2-01 | one | high |\n\n'
  printf '## Used ids\n\nIds at or below `1` have been used.\n'
} >"$W/digits.md"
run --check "$W/digits.md"
expect "prefix with digits" 0 "VERDICT: verified"

# A placeholder prefix, an old-style one, a bad one, or none at all: could not check.
reg "$W/ph-pfx.md" 0 "| - | - | - |" ""
sed "s/\`R-NN\`/\`$FILL PREFIX>>-NN\`/" "$W/ph-pfx.md" >"$W/fill-pfx.md"
run --check "$W/fill-pfx.md"
expect "placeholder prefix" 2 "VERDICT: could not check"
contains "$OUT" "placeholder" && pass "placeholder prefix: says why" \
  || fail "placeholder prefix: says why ($OUT)"
sed 's/`R-NN`/`<R>-NN`/' "$W/ph-pfx.md" >"$W/old-pfx.md"
run --check "$W/old-pfx.md"
expect "old-style prefix placeholder" 2 "VERDICT: could not check"
sed 's/`R-NN`/`2R-NN`/' "$W/ph-pfx.md" >"$W/bad-pfx.md"
run --check "$W/bad-pfx.md"
expect "prefix starting with a digit" 2 "VERDICT: could not check"
grep -v '^ID prefix' "$W/ph-pfx.md" >"$W/no-pfx.md"
run --check "$W/no-pfx.md"
expect "no prefix line" 2 "VERDICT: could not check"
cp "$W/fill-pfx.md" "$W/fill-pfx.orig"
run --write "$W/fill-pfx.md"
expect "write with a placeholder prefix" 2 "VERDICT: could not check"
if cmp -s "$W/fill-pfx.md" "$W/fill-pfx.orig"; then
  pass "write with a placeholder prefix: file untouched"
else fail "write with a placeholder prefix: file untouched"; fi

# Two entries, in order, table and footer right.
E2="$(
  entry R-09 "nine" high open
  entry R-10 "ten" low fixed
)"
reg "$W/ok.md" 10 "| R-09 | nine | high |
| R-10 | ten | low |" "$E2"
run "$W/ok.md"
expect "two entries in order (numeric 9 before 10)" 0 "VERDICT: verified"

# Entries in the wrong order (severity).
E="$(
  entry R-01 "one" low open
  entry R-02 "two" high open
)"
reg "$W/order.md" 2 "| R-01 | one | low |
| R-02 | two | high |" "$E"
run --check "$W/order.md"
expect "wrong severity order" 1 "order"
[ "$(last_line)" = "VERDICT: finding" ] && pass "wrong order: verdict line" || fail "wrong order: verdict ($OUT)"

# Same severity, ids descending.
E="$(
  entry R-10 "ten" high open
  entry R-09 "nine" high open
)"
reg "$W/order2.md" 10 "| R-10 | ten | high |
| R-09 | nine | high |" "$E"
run --check "$W/order2.md"
expect "wrong id order" 1 "order"

# The summary needs one row per entry with its severity; its row order and titles are
# --write's to render, so a table in another order or with a shorter title still passes.
E="$(
  entry R-01 "one" high open
  entry R-02 "two" low open
)"
reg "$W/roworder.md" 2 "| R-02 | two | low |
| R-01 | one | high |" "$E"
run --check "$W/roworder.md"
expect "summary rows in another order are accepted" 0 "VERDICT: verified"

# Summary row missing.
E="$(
  entry R-01 "one" high open
  entry R-02 "two" low open
)"
reg "$W/missing.md" 2 "| R-01 | one | high |" "$E"
run --check "$W/missing.md"
expect "table row missing" 1 "R-02"

# A summary title unlike the entry's is accepted; --write still renders the entry's title.
reg "$W/title.md" 2 "| R-01 | uno | high |
| R-02 | two | low |" "$E"
run --check "$W/title.md"
expect "a summary title unlike the entry's is accepted" 0 "VERDICT: verified"
run --write "$W/title.md"
contains "$(cat "$W/title.md")" '| R-01 | one | high |' && pass "write renders the entry's title" \
  || fail "write renders the entry's title ($(cat "$W/title.md"))"
reg "$W/roworder.md" 2 "| R-02 | two | low |
| R-01 | one | high |" "$E"
run --write "$W/roworder.md"
l="write renders the rows in entry order"
case "$(cat "$W/roworder.md")" in
  *'| R-01 | one | high |'*'| R-02 | two | low |'*) pass "$l" ;;
  *) fail "$l ($(cat "$W/roworder.md"))" ;;
esac

# A row with no entry is still a finding.
reg "$W/extra.md" 3 "| R-01 | one | high |
| R-02 | two | low |
| R-03 | three | low |" "$E"
run --check "$W/extra.md"
expect "summary row with no entry" 1 "summary row R-03 has no entry"

# Severity mismatch in the table.
reg "$W/sevrow.md" 2 "| R-01 | one | medium |
| R-02 | two | low |" "$E"
run --check "$W/sevrow.md"
expect "table severity mismatch" 1 "severity"

# Placeholder row while entries exist.
reg "$W/ph.md" 2 "| - | - | - |" "$E"
run --check "$W/ph.md"
expect "placeholder with entries" 1

# The empty row is "-" cells; an em-dash row is named as such, and --write repairs it.
MD="$(printf '\342\200\224')"
reg "$W/emdash.md" 0 "| $MD | $MD | $MD |" ""
run --check "$W/emdash.md"
expect "em-dash placeholder row" 1 "em-dash"
run --write "$W/emdash.md"
expect "write repairs the em-dash row" 0 "VERDICT: verified"
contains "$(cat "$W/emdash.md")" '| - | - | - |' && pass "em-dash row rewritten as -" \
  || fail "em-dash row rewritten as -"

# Duplicate id.
E="$(
  entry R-01 "one" high open
  entry R-01 "again" high open
)"
reg "$W/dup.md" 1 "| R-01 | one | high |
| R-01 | again | high |" "$E"
run --check "$W/dup.md"
expect "duplicate id" 1 "duplicate"

# The State and Severity word ends at the first non-letter: `fixed,` reads as fixed.
E="$(
  entry R-01 "one" "high," "fixed, by the change that added the lock"
  entry R-02 "two" "low." "open; the second half remains"
)"
reg "$W/punct.md" 2 "| R-01 | one | high |
| R-02 | two | low |" "$E"
run --check "$W/punct.md"
expect "punctuated state and severity words" 0 "VERDICT: verified"

# A value that does not start with a letter is still refused, not read as empty.
E="$(entry R-01 "one" high '`fixed`')"
reg "$W/tick.md" 1 "| R-01 | one | high |" "$E"
run --check "$W/tick.md"
expect "state not starting with a letter" 1 'state "`fixed`"'

# Fields run Severity first, then Status, State and Products in any order (registers in use write
# Status after State, and Products first); a field above Severity is a finding.
fields() { # fields <id> <field lines...>
  local id="$1"
  shift
  printf '## %s - %s\n\n' "$id" "$id"
  printf '%s\n' "$@"
  printf '\n**What it is.** x\n\n'
}
E="$(
  fields R-01 '**Severity:** high' '**Status:** confirmed' '**State:** open' '**Products:** `a`'
  fields R-02 '**Severity:** low' '**State:** open' '**Products:** `a`'
)"
reg "$W/forder.md" 2 "| R-01 | R-01 | high |
| R-02 | R-02 | low |" "$E"
run --check "$W/forder.md"
expect "fields in order, Status optional" 0 "VERDICT: verified"
E="$(fields R-01 '**Severity:** high' '**State:** open' '**Status:** confirmed')"
reg "$W/forder2.md" 1 "| R-01 | R-01 | high |" "$E"
run --check "$W/forder2.md"
expect "Status after State is accepted" 0 "VERDICT: verified"
E="$(fields R-01 '**Severity:** high' '**Status:** x' '**Products:** `a`' '**State:** open')"
reg "$W/forder3.md" 1 "| R-01 | R-01 | high |" "$E"
run --check "$W/forder3.md"
expect "Products before State is accepted" 0 "VERDICT: verified"
E="$(fields R-01 '**Severity:** high' '**Status:** x' '**State:** open' '**Products:** `a`')"
reg "$W/forder4.md" 1 "| R-01 | R-01 | high |" "$E"
run --check "$W/forder4.md"
expect "State before Products is accepted" 0 "VERDICT: verified"
E="$(fields R-01 '**Severity:** high' '**Products:** `a`' '**Status:** x' '**State:** open')"
reg "$W/forder5.md" 1 "| R-01 | R-01 | high |" "$E"
run --check "$W/forder5.md"
expect "Products before Status is accepted" 0 "VERDICT: verified"
E="$(fields R-01 '**Status:** x' '**Severity:** high' '**State:** open')"
reg "$W/forder6.md" 1 "| R-01 | R-01 | high |" "$E"
run --check "$W/forder6.md"
expect "Status above Severity" 1 "R-01: field Severity follows Status"

# Bad state word.
E="$(entry R-01 "one" high pending)"
reg "$W/state.md" 1 "| R-01 | one | high |" "$E"
run --check "$W/state.md"
expect "bad state word" 1 "state"

# Bad severity word.
E="$(entry R-01 "one" urgent open)"
reg "$W/sev.md" 1 "| R-01 | one | urgent |" "$E"
run --check "$W/sev.md"
expect "bad severity word" 1 "severity"

# Missing State field.
printf '## R-01 - one\n\n**Severity:** high\n\n**What it is.** x\n' >"$W/body.txt"
reg "$W/nostate.md" 1 "| R-01 | one | high |" "$(cat "$W/body.txt")"
run --check "$W/nostate.md"
expect "missing state" 1 "State"

# Footer too low.
E="$(
  entry R-01 "one" high open
  entry R-05 "five" low open
)"
reg "$W/low.md" 3 "| R-01 | one | high |
| R-05 | five | low |" "$E"
run --check "$W/low.md"
expect "footer too low" 1 "Used ids"

# Footer FILL with entries present is a finding.
reg "$W/fill.md" "$FILL highest>>" "| R-01 | one | high |
| R-05 | five | low |" "$E"
run --check "$W/fill.md"
expect "footer placeholder with entries" 1 "Used ids"

# The footer may carry the prefix: `R-05` is the form rule 05 ships.
reg "$W/pfoot.md" R-05 "| R-01 | one | high |
| R-05 | five | low |" "$E"
run --check "$W/pfoot.md"
expect "prefixed footer" 0 "VERDICT: verified"
reg "$W/pfoot-low.md" R-3 "| R-01 | one | high |
| R-05 | five | low |" "$E"
run --check "$W/pfoot-low.md"
expect "prefixed footer too low" 1 "below the highest"
reg "$W/pfoot-other.md" Q-09 "| R-01 | one | high |
| R-05 | five | low |" "$E"
run --check "$W/pfoot-other.md"
expect "footer with another register's prefix" 1 "prefix"
reg "$W/pfoot-bad.md" R-x "| R-01 | one | high |
| R-05 | five | low |" "$E"
run --check "$W/pfoot-bad.md"
expect "footer neither a number nor prefixed" 1 "is not a number"

# The frame as bootstrap leaves it: prefix set and the footer at <PREFIX>-0.
sed "s/Ids at or below \`[^\`]*\`/Ids at or below \`$P-0\`/" "$W/frame.md" >"$W/frame0.md"
run --check "$W/frame0.md"
expect "frame with prefix and footer filled" 0 "VERDICT: verified"
contains "$(cat "$W/frame0.md")" "at or below \`$P-0\`" && pass "frame0: footer filled" \
  || fail "frame0: footer filled"

# Footer line missing.
grep -v 'Ids at or below' "$W/ok.md" >"$W/nofoot.md"
run --check "$W/nofoot.md"
expect "footer missing" 1 "Used ids"

# An entry-looking heading inside a fenced block is ignored.
{
  printf '# Known issues\n\nID prefix for this repository: `R-NN`.\n\n## Open issues\n\n'
  printf '```markdown\n## R-77 - fenced\n\n**Severity:** bogus\n**State:** nonsense\n```\n\n'
  printf '## Summary\n\n| ID | Title | Severity |\n|----|-------|----------|\n| - | - | - |\n\n'
  printf '## Used ids\n\nIds at or below `0` have been used.\n'
} >"$W/fence.md"
run --check "$W/fence.md"
expect "fenced heading ignored" 0

# Banded register: ### entries under a band heading, and the Contents list the rule asks for.
# banded <file> <contents-lines>: R-01 high, R-02 high, R-03 low under ## High and ## Low.
banded() {
  {
    printf '# Known issues\n\nID prefix for this repository: `R-NN`.\n\n'
    [ -n "$2" ] && printf 'Contents:\n\n%s\n\n' "$2"
    printf '## Open issues\n\n## High\n\n'
    entry R-01 "one" high open | sed 's/^## /### /'
    entry R-02 "two" high open | sed 's/^## /### /'
    printf '## Low\n\n'
    entry R-03 "three" low open | sed 's/^## /### /'
    printf '## Summary\n\n| ID | Title | Severity |\n|----|-------|----------|\n'
    printf '| R-01 | one | high |\n| R-02 | two | high |\n| R-03 | three | low |\n\n'
    printf '## Used ids\n\nIds at or below `R-03` have been used.\n'
  } >"$1"
}
CONTENTS='- **[High](#high)** - `R-01`, `R-02`
- **[Low](#low)** - `R-03`'
banded "$W/band.md" "$CONTENTS"
run --check "$W/band.md"
expect "banded register" 0 "VERDICT: verified"

# The Contents list is derived: missing or stale in a banded register is a finding.
banded "$W/band-nocont.md" ""
run --check "$W/band-nocont.md"
expect "banded register without Contents" 1 "Contents"
banded "$W/band-stale.md" '- **[High](#high)** - `R-01`
- **[Low](#low)** - `R-03`'
run --check "$W/band-stale.md"
expect "stale Contents list" 1 "Contents"
contains "$OUT" '`R-01`, `R-02`' && pass "stale Contents: names the expected line" \
  || fail "stale Contents: names the expected line ($OUT)"

# --write regenerates a stale list in place and adds a missing one above ## Open issues.
run --write "$W/band-stale.md"
expect "write regenerates Contents" 0 "VERDICT: verified"
if cmp -s "$W/band-stale.md" "$W/band.md"; then pass "write: Contents regenerated in place"; else
  fail "write: Contents regenerated in place ($(diff "$W/band.md" "$W/band-stale.md"))"
fi
run --write "$W/band-nocont.md"
expect "write adds Contents" 0 "VERDICT: verified"
if cmp -s "$W/band-nocont.md" "$W/band.md"; then pass "write: Contents added"; else
  fail "write: Contents added ($(diff "$W/band.md" "$W/band-nocont.md"))"
fi

# A flat register needs no Contents list.
run --check "$W/ok.md"
expect "flat register without Contents" 0

# An entry sits in the band its Severity names; one under another band is a finding.
{
  printf '# Known issues\n\nID prefix for this repository: `R-NN`.\n\n## High\n\n'
  entry R-01 "one" high open | sed 's/^## /### /'
  entry R-02 "two" low open | sed 's/^## /### /'
  printf '## Low\n\n## Summary\n\n| ID | Title | Severity |\n|----|-------|----------|\n'
  printf '| R-01 | one | high |\n| R-02 | two | low |\n\n'
  printf '## Used ids\n\nIds at or below `2` have been used.\n'
} >"$W/band-wrong.md"
run --check "$W/band-wrong.md"
expect "entry under the wrong band" 1 "R-02: severity low but filed under ## High"

# A heading that starts with an id but is not "<ID> - <title>" is never silently skipped: a
# parenthesis after the id, an em-dash or a colon each make it a finding, so the entry is not lost.
for form in 'R-03 (was R-05) - three' "R-03 $(printf '\342\200\224') three" 'R-03: three'; do
  E="$(
    entry R-01 "one" high open
    entry R-03 "three" low open | sed "1s/.*/## $form/"
  )"
  reg "$W/badhead.md" 1 "| R-01 | one | high |" "$E"
  run --check "$W/badhead.md"
  expect "malformed entry heading '$form'" 1 "is not read as an entry"
done

# In a banded register every entry is a ### heading under its band; a ## entry heading is not
# demoted and sits outside every band, so the band check could never run for it.
sed 's/^### R-03 /## R-03 /' "$W/band.md" >"$W/band-h2.md"
run --check "$W/band-h2.md"
expect "## entry heading in a banded register" 1 "R-03: not demoted to ###, outside any band"

# The footer is matched whatever its case, and --write keeps the case it has.
E="$(
  entry R-01 "one" high open
  entry R-03 "three" low open
)"
reg "$W/fcase.md" R-03 "| R-01 | one | high |
| R-03 | three | low |" "$E"
sed 's/Ids at or below/IDs At Or Below/' "$W/fcase.md" >"$W/fcase2.md"
run --check "$W/fcase2.md"
expect "footer in another case" 0 "VERDICT: verified"
sed 's/`R-03` have/`R-1` have/' "$W/fcase2.md" >"$W/fcase3.md"
run --write "$W/fcase3.md"
expect "write footer in another case" 0
contains "$(cat "$W/fcase3.md")" 'IDs At Or Below `R-03`' && pass "write: footer raised, case kept" \
  || fail "write: footer raised, case kept ($(grep -i 'at or below' "$W/fcase3.md"))"

# The count line under ## Summary, when the register carries one, is derived.
# counted <file> <count-line> <entries>: a register with the count line above its table.
counted() {
  reg "$1" 3 "| R-01 | one | high |
| R-02 | two | high |
| R-03 | three | low |" "$3"
  awk -v c="$2" '{ print } /^## Summary$/ { print ""; print c }' "$1" >"$1.tmp" && mv "$1.tmp" "$1"
}
E="$(
  entry R-01 "one" high open
  entry R-02 "two" high "fixed, by the lock"
  entry R-03 "three" low open
)"
GOOD='3 entries are recorded: 0 critical, 2 high, 0 medium, 1 low; 2 open, 1 fixed.'
counted "$W/count.md" "$GOOD" "$E"
run --check "$W/count.md"
expect "count line right" 0 "VERDICT: verified"
STALE='3 entries are recorded: 0 critical, 3 high, 0 medium, 0 low; 3 open, 0 fixed.'
counted "$W/count-stale.md" "$STALE" "$E"
run --check "$W/count-stale.md"
expect "count line stale" 1 "count line"
contains "$OUT" "$GOOD" && pass "count line stale: names the expected line" \
  || fail "count line stale: names the expected line ($OUT)"
run --write "$W/count-stale.md"
expect "write regenerates the count line" 0 "VERDICT: verified"
if cmp -s "$W/count-stale.md" "$W/count.md"; then pass "write: count line regenerated"; else
  fail "write: count line regenerated ($(diff "$W/count.md" "$W/count-stale.md"))"
fi
E1="$(entry R-01 "one" high open)"
reg "$W/count1.md" 1 "| R-01 | one | high |" "$E1"
awk '{ print } /^## Summary$/ { print ""; print "2 entries are recorded: x." }' "$W/count1.md" \
  >"$W/count1.tmp" && mv "$W/count1.tmp" "$W/count1.md"
run --write "$W/count1.md"
expect "write: one entry" 0 "VERDICT: verified"
ONE='1 entry is recorded: 0 critical, 1 high, 0 medium, 0 low; 1 open, 0 fixed.'
contains "$(cat "$W/count1.md")" "$ONE" && pass "count line: one entry is singular" \
  || fail "count line: one entry is singular"

# --write fixes the table and the footer, then --check passes.
E="$(
  entry R-01 "one" high open
  entry R-03 "three" low open
)"
reg "$W/w.md" "$FILL x>>" "| R-99 | stale | low |" "$E"
run --check "$W/w.md"
expect "before write" 1
run --write "$W/w.md"
expect "write then check" 0 "VERDICT: verified"
contains "$(cat "$W/w.md")" '| R-03 | three | low |' && pass "write: row regenerated" || fail "write: row regenerated"
contains "$(cat "$W/w.md")" 'at or below `R-03`' && pass "write: placeholder footer set to R-03" \
  || fail "write: placeholder footer set to R-03"
contains "$(cat "$W/w.md")" 'R-99' && fail "write: stale row removed" || pass "write: stale row removed"
run --check "$W/w.md"
expect "check after write" 0

# --write raises a footer in the form it has: prefixed stays prefixed, bare stays bare.
reg "$W/wp.md" R-1 "| R-01 | one | high |
| R-03 | three | low |" "$E"
run --write "$W/wp.md"
expect "write prefixed footer" 0
contains "$(cat "$W/wp.md")" 'at or below `R-03`' && pass "write: prefixed footer raised" \
  || fail "write: prefixed footer raised"
reg "$W/wb.md" 1 "| R-01 | one | high |
| R-03 | three | low |" "$E"
run --write "$W/wb.md"
contains "$(cat "$W/wb.md")" 'at or below `3`' && pass "write: bare footer raised, bare" \
  || fail "write: bare footer raised, bare"

# --write never lowers the footer.
reg "$W/nolower.md" 40 "| R-01 | one | high |
| R-03 | three | low |" "$E"
run --write "$W/nolower.md"
contains "$(cat "$W/nolower.md")" 'at or below `40`' && pass "write: footer not lowered" || fail "write: footer not lowered"

# --write does not reorder entries; the check then reports the order.
E="$(
  entry R-01 "one" low open
  entry R-02 "two" high open
)"
reg "$W/wo.md" 0 "" "$E"
run --write "$W/wo.md"
expect "write leaves order" 1 "order"
first="$(grep -n '^## R-0' "$W/wo.md" | head -n 1)"
contains "$first" "R-01" && pass "write: entries not reordered" || fail "write: entries not reordered ($first)"

# --write keeps an extra column's value for an existing id, blank for a new one.
{
  printf '# Known issues\n\nID prefix for this register: `X-NN`.\n\n'
  entry X-01 "one" high open
  entry X-02 "two" low open
  printf '## Summary\n\n| ID | Title | Severity | Fix locus |\n|----|-------|----------|-----------|\n| X-01 | old | high | alpha |\n\n'
  printf '## Used ids\n\nIds at or below `2` have been used.\n'
} >"$W/col.md"
run --write "$W/col.md"
expect "write extra column" 0
contains "$(cat "$W/col.md")" '| X-01 | one | high | alpha |' && pass "extra column value kept" || fail "extra column value kept"
contains "$(cat "$W/col.md")" '| X-02 | two | low |  |' && pass "new id gets blank cell" || fail "new id blank cell ($(cat "$W/col.md"))"

# --write on no entries writes the placeholder with one dash per column.
{
  printf '# Known issues\n\nID prefix for this register: `X-NN`.\n\n'
  printf '## Summary\n\n| ID | Title | Severity | Fix locus |\n'
  printf '|----|-------|----------|-----------|\n| X-01 | gone | high | a |\n\n'
  printf '## Used ids\n\nIds at or below `1` have been used.\n'
} >"$W/empty.md"
run --write "$W/empty.md"
expect "write empty" 0
contains "$(cat "$W/empty.md")" '| - | - | - | - |' && pass "placeholder has 4 dashes" || fail "placeholder dashes"

# A frozen full-shaped register: every shape the rule allows at once - banded ### entries under
# ## Open issues, a Contents list, punctuated State words, a Products field, a fenced ## skeleton,
# code fences in a body, a Fix locus column, a count line, a prefixed footer and removal records.
# Every id, title, product and sha in it is synthetic. Frozen here so the tool cannot drift from
# it unnoticed: --check verifies it and --write leaves it byte-for-byte as it is.
cat >"$W/full.md" <<'FULL'
# Known issues

The living register of defects and risks that are not yet fixed.

ID prefix for this register: `Q-NN`. IDs are stable and are never renumbered.

Each entry here also carries a **`Products:`** field naming which products it spans.

Contents:

- **[High](#high)** - `Q-41`, `Q-120`
- **[Medium](#medium)** - `Q-17`
- **[Low](#low)** - `Q-05`, `Q-06`

## Open issues

## High

### Q-41 - A widget resolves its own host to the wrong address

**Severity:** high
**Status:** confirmed by measurement; the two halves were separated by an
experiment
**State:** open - the first half is built; the second half remains
**Products:** `alpha`, `beta`

**What it is.** The name resolves to one address first and the client tries only that address.

```text
lookup widget.example
192.0.2.1       STREAM widget.example
## Q-99 - not an entry, inside a fence
```

**Evidence.** `Widget.resolve` (`alpha/src/Widget.java:12`).

**Solution options.**
1. Resolve every address and try each in turn. Recommended.

### Q-120 - A cached answer outlives the change that should clear it

**Severity:** high
**Status:** confirmed
**State:** fixed, by the clearing hook; kept pending a final confirmation
**Products:** `beta`, `gamma`

**What it is.** x

**Solution options.** none yet - needs investigation

## Medium

### Q-17 - Nothing limits how often a sample endpoint is called

**Severity:** medium
**Status:** confirmed, latent
**State:** open; option 2 is the cheaper half
**Products:** `gamma`, `delta`

**What it is.** x

## Low

### Q-05 - A message names the wrong file

**Severity:** low
**Status:** confirmed
**State:** open: the second site is unreached
**Products:** `alpha`, `delta`

**What it is.** x

### Q-06 - A comment cites a moved function

**Severity:** low
**Status:** confirmed
**State:** fixed,
**Products:** `beta`, `delta`

**What it is.** x

## Entry format

```markdown
## Q-NN - <one-line title>

**Severity:** critical | high | medium | low
**Status:** confirmed
**State:** open | fixed
**Products:** `<product>`, `<product>`
```

## Summary

5 entries are recorded: 0 critical, 2 high, 1 medium, 2 low; 3 open, 2 fixed.

| ID | Title | Severity | Fix locus |
|----|-------|----------|-----------|
| Q-41 | A widget resolves its own host to the wrong address | high | `alpha` |
| Q-120 | A cached answer outlives the change that should clear it | high | beta / gamma |
| Q-17 | Nothing limits how often a sample endpoint is called | medium | gamma / delta |
| Q-05 | A message names the wrong file | low | alpha |
| Q-06 | A comment cites a moved function | low |  |

## Used ids

Ids at or below `Q-300` have been used and are never reused, even after their entry is removed.

Removed entries (one line each: id, title, the commit the body is recoverable from):

- Q-210 - A sample entry removed once fixed - `0123456789`
- Q-88 - Another sample entry removed once fixed - `abcdef0123`
FULL
run --check "$W/full.md"
expect "frozen full-shaped register" 0 "VERDICT: verified"
cp "$W/full.md" "$W/full.orig"
run --write "$W/full.md"
expect "frozen full-shaped register: write" 0 "VERDICT: verified"
if cmp -s "$W/full.md" "$W/full.orig"; then
  pass "frozen full-shaped register: write changes nothing"
else fail "frozen full-shaped register: write changes it ($(diff "$W/full.orig" "$W/full.md"))"; fi

# Usage errors.
run --check "$W/nonexistent.md"
expect "missing file" 2 "VERDICT: could not check"
run --bogus "$W/ok.md"
expect "bad option" 2
run -h
expect "help" 0 "Usage"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (issue-register.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (issue-register.test.sh)"
  exit 1
fi
