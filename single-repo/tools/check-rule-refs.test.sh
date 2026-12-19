#!/usr/bin/env bash
#
# check-rule-refs.test.sh - behavioural tests for tools/check-rule-refs.sh.
#
# Each case writes a small set of rule files and an agent index into a scratch folder, plants one
# kind of broken or misleading reference, and checks the verdict.
#
# Run:  bash tools/check-rule-refs.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/check-rule-refs.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/rule-refs-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT

echo "check-rule-refs.test.sh"
[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

R="$W/r"
D="$R/.cursor/rules"
# fresh: three rules that reference each other correctly, and an agent index.
fresh() {
  rm -rf "$R"
  mkdir -p "$D"
  cat >"$D/04-tdd.mdc" <<'M'
# 04 - TDD

## Guard tests

A guard test enumerates the whole surface. Time handling follows rule 23.
M
  cat >"$D/19-data.mdc" <<'M'
# 19 - Data

Timestamp columns follow [`23-time.mdc`](23-time.mdc).
M
  cat >"$D/23-time.mdc" <<'M'
# 23 - Time

Rules [`19-data.mdc`](19-data.mdc) (timestamp
columns) defer here for time. A scan (rule 04, "Guard tests") finds the avoided types.

## Clocks

Clock leeway is stated.
M
  printf '# Agents\n\nRead [rule 04](.cursor/rules/04-tdd.mdc#guard-tests) first.\n' >"$R/CLAUDE.md"
}
run() {
  OUT="$(bash "$TOOL" --root "$R" 2>&1)"
  RC=$?
}
last() { printf '%s\n' "$OUT" | tail -n 1; }

fresh
run
[ "$RC" -eq 0 ] && pass "clean references: exit 0" || fail "clean references: exit 0 (rc=$RC $OUT)"
[ "$(last)" = "VERDICT: verified" ] && pass "clean references: verdict verified, printed last" \
  || fail "clean references: verdict verified, printed last ($(last))"

fresh
printf '\nSee rule 42 for the rest.\n' >>"$D/19-data.mdc"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "19-data.mdc:5" && contains "$OUT" "rule 42"; } \
  && pass "rule NN with no rule file: finding, named with its line" \
  || fail "rule NN with no rule file: finding, named with its line (rc=$RC $OUT)"
[ "$(last)" = "VERDICT: finding" ] && pass "finding: verdict finding, printed last" \
  || fail "finding: verdict finding, printed last ($(last))"

fresh
printf '\nSee [the other](07-missing.mdc).\n' >>"$D/19-data.mdc"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "07-missing.mdc"; } \
  && pass "broken relative link: finding" \
  || fail "broken relative link: finding (rc=$RC $OUT)"

fresh
printf '# Agents\n\nRead [rule 04](.cursor/rules/04-tdd.mdc#no-such-part) first.\n' >"$R/CLAUDE.md"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "CLAUDE.md:3" && contains "$OUT" "no-such-part"; } \
  && pass "link to a missing section of a rule: finding" \
  || fail "link to a missing section of a rule: finding (rc=$RC $OUT)"

fresh
printf '# Agents\n\nRead [rule 07](.cursor/rules/07-flow.mdc) first.\n' >"$R/AGENTS.md"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "AGENTS.md:3"; } \
  && pass "index file link to a missing rule: finding" \
  || fail "index file link to a missing rule: finding (rc=$RC $OUT)"

fresh
printf '\nAn edge clock is trusted within a window (rule 23, "Version skew").\n' >>"$D/19-data.mdc"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "19-data.mdc:5" && contains "$OUT" "Version skew"; } \
  && pass "rule NN, \"topic\" where rule NN never mentions it: finding" \
  || fail "rule NN, \"topic\" where rule NN never mentions it: finding (rc=$RC $OUT)"

fresh
printf '\nA leeway applies (rule 23 (clock leeway)).\n' >>"$D/19-data.mdc"
run
[ "$RC" -eq 0 ] && pass "rule NN (topic), topic present in another case: ok" \
  || fail "rule NN (topic), topic present in another case: ok (rc=$RC $OUT)"

# The topic's words are matched one by one, so a phrase the rule words differently still counts.
fresh
printf '\nA scan runs ([`04-tdd.mdc`](04-tdd.mdc) (surface guard)).\n' >>"$D/19-data.mdc"
run
[ "$RC" -eq 0 ] && pass "topic words present apart: ok" \
  || fail "topic words present apart: ok (rc=$RC $OUT)"
fresh
printf '\nA scan runs ([`04-tdd.mdc`](04-tdd.mdc) (surface coverage)).\n' >>"$D/19-data.mdc"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "surface coverage"; } \
  && pass "one topic word absent: finding" \
  || fail "one topic word absent: finding (rc=$RC $OUT)"

fresh
printf '\nA leeway applies (rule 23 (wire names)).\n' >>"$D/19-data.mdc"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "wire names"; } \
  && pass "rule NN (topic), topic absent: finding" \
  || fail "rule NN (topic), topic absent: finding (rc=$RC $OUT)"

fresh
printf '\nNames follow [`23-time.mdc`](23-time.mdc) (wire names).\n' >>"$D/19-data.mdc"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "wire names"; } \
  && pass "rule link (topic), topic absent: finding" \
  || fail "rule link (topic), topic absent: finding (rc=$RC $OUT)"

# A "defer here" claim must be reciprocated: the rule said to defer has to point back.
fresh
printf '# 19 - Data\n\nTimestamp columns are instants.\n' >"$D/19-data.mdc"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "23-time.mdc:3" && contains "$OUT" "19"; } \
  && pass "one-way \"defer here\" claim: finding" \
  || fail "one-way \"defer here\" claim: finding (rc=$RC $OUT)"
printf '# 19 - Data\n\nTimestamp columns follow rule 23.\n' >"$D/19-data.mdc"
run
[ "$RC" -eq 0 ] && pass "\"defer here\" reciprocated by a rule NN mention: ok" \
  || fail "\"defer here\" reciprocated by a rule NN mention: ok (rc=$RC $OUT)"

# Two more one-way claims must be reciprocated the same way: a rule that calls itself "the short
# form of rule NN", or says it "sits beside rule NN", needs rule NN to point back.
for claim in "This rule is the short form of rule 04." "It sits beside rule 04 for time."; do
  fresh
  printf '\n%s\n' "$claim" >>"$D/19-data.mdc"
  run
  { [ "$RC" -eq 1 ] && contains "$OUT" "19-data.mdc:5" && contains "$OUT" "rule 04"; } \
    && pass "one-way claim with no link back: finding ($claim)" \
    || fail "one-way claim with no link back: finding ($claim) (rc=$RC $OUT)"
  printf '\nData rules: rule 19.\n' >>"$D/04-tdd.mdc"
  run
  [ "$RC" -eq 0 ] && pass "the claim reciprocated by rule 04: ok ($claim)" \
    || fail "the claim reciprocated by rule 04: ok ($claim) (rc=$RC $OUT)"
done

# A short-form or sits-beside claim ties this rule to the one rule named right after the phrase,
# not to every rule its paragraph names: a claim on rule 23 (which points back) beside a mention of
# rule 04 (which does not) is clean, and a claim on rule 04 beside rule 23 finds 04 alone.
fresh
printf '\nThis is the short form of rule 23; see rule 04 for tests.\n' >>"$D/19-data.mdc"
run
[ "$RC" -eq 0 ] && pass "a claim is scoped to the rule after the phrase, not its paragraph" \
  || fail "a claim is scoped to the rule after the phrase, not its paragraph (rc=$RC $OUT)"
fresh
printf '\nThis is the short form of rule 04; rule 23 covers time.\n' >>"$D/19-data.mdc"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "rule 04" && ! contains "$OUT" "tie to rule 23"; } \
  && pass "a claim on rule 04 beside rule 23 finds 04 alone" \
  || fail "a claim on rule 04 beside rule 23 finds 04 alone (rc=$RC $OUT)"
# A rule naming itself is not a claim about another rule.
fresh
printf '\nIt sits beside rule 19 and nothing else.\n' >>"$D/19-data.mdc"
run
[ "$RC" -eq 0 ] && pass "a rule saying it sits beside itself is clean" \
  || fail "a rule saying it sits beside itself is clean (rc=$RC $OUT)"
# A claim on this rule's own number is never one-way, however it is written: with the number on
# the next line, and with two rule files sharing the number.
fresh
printf '# 19 - Data\n\nTime follows rule 23.\n\nIt sits beside rule\n19 only.\n' >"$D/19-data.mdc"
run
[ "$RC" -eq 0 ] && pass "a self claim split across a line break is clean" \
  || fail "a self claim split across a line break is clean (rc=$RC $OUT)"
fresh
printf '# 19 - Also data\n\nTime follows rule 23.\n' >"$D/19-also.mdc"
printf '# 19 - Data\n\nTime follows rule 23.\n\nIt sits beside rule 19.\n' >"$D/19-data.mdc"
run
[ "$RC" -eq 0 ] && pass "a self claim with two rule files numbered 19 is clean" \
  || fail "a self claim with two rule files numbered 19 is clean (rc=$RC $OUT)"
# The link back is read the way the claim is, a line break allowed inside "rule NN".
fresh
printf '\nThis is the short form of rule 04.\n' >>"$D/19-data.mdc"
printf '\nData rules are in rule\n  19, kept apart.\n' >>"$D/04-tdd.mdc"
run
[ "$RC" -eq 0 ] && pass "a link back split across a line break counts" \
  || fail "a link back split across a line break counts (rc=$RC $OUT)"
# A bare number after the phrase is no rule: the word "rule" or the rule-file link form is needed.
fresh
printf '\nThis is the short form of 04 pages of notes.\n' >>"$D/19-data.mdc"
run
[ "$RC" -eq 0 ] && pass "a bare number after the phrase is no claim" \
  || fail "a bare number after the phrase is no claim (rc=$RC $OUT)"
fresh
printf '\nThis is the short form of [`04-tdd.mdc`](04-tdd.mdc).\n' >>"$D/19-data.mdc"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "rule 04"; } && pass "the rule-file link form is still a claim" \
  || fail "the rule-file link form is still a claim (rc=$RC $OUT)"
# The rule may follow the phrase on the next line.
fresh
printf '\nThis is the short form of\nrule 04, read first.\n' >>"$D/19-data.mdc"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "19-data.mdc:5" && contains "$OUT" "rule 04"; } \
  && pass "a claim split across a line break is found" \
  || fail "a claim split across a line break is found (rc=$RC $OUT)"

# Not references: a fenced code block, a single-digit item number, a web link, a placeholder.
fresh
{
  printf '\n```\nrule 42 and [x](missing.md)\n```\n\nItem rule 4 above.\n'
  printf '[site](https://example.test/x.md) [p](<path>) [q](#local)\n'
  printf 'Links look like `[text](path)` in prose.\n'
} >>"$D/19-data.mdc"
run
[ "$RC" -eq 0 ] && pass "code blocks and spans, item numbers, web links, placeholders: ignored" \
  || fail "code blocks and spans, item numbers, web links, placeholders: ignored (rc=$RC $OUT)"

# Profiles: a reference to a rule of an opt-in profile the project did not apply (the "profiles:"
# line of its .template-version) is a note, not a finding; one it did apply must resolve.
notes() { grep -c '^NOTE: ' <<<"$OUT"; }
findings() { grep -c '^FINDING: ' <<<"$OUT"; }
# version <template folder> <line>: a .template-version as apply.sh writes it, with one line given.
version() {
  printf '# Written by %s/apply.sh.\nvariant: single-repo\n%s\n' "$1" "$2" >"$R/.template-version"
}
fresh
printf '\nRoles follow rule 08 and [the lock rule](09-multi-session-work.mdc#locks).\n' \
  >>"$D/19-data.mdc"
version tpl "profiles: none"
run
{ [ "$RC" -eq 0 ] && [ "$(notes)" -eq 2 ] && [ "$(findings)" -eq 0 ] \
  && contains "$OUT" "NOTE: .cursor/rules/19-data.mdc:5: rule 08" \
  && contains "$OUT" "multi-session"; } \
  && pass "profile not applied: a note per reference, naming the line and the profile, exit 0" \
  || fail "profile not applied: a note per reference, naming the line and the profile (rc=$RC $OUT)"
[ "$(last)" = "VERDICT: verified" ] && pass "profile not applied: verdict verified, printed last" \
  || fail "profile not applied: verdict verified, printed last ($(last))"
version tpl "profiles: interface,multi-session"
run
{ [ "$RC" -eq 1 ] && [ "$(findings)" -eq 2 ] && [ "$(notes)" -eq 0 ]; } \
  && pass "profile applied: its missing rules are findings" \
  || fail "profile applied: its missing rules are findings (rc=$RC $OUT)"
version tpl "applied_at: 2026-01-01T00:00:00Z"
run
{ [ "$RC" -eq 1 ] && [ "$(findings)" -eq 2 ]; } \
  && pass "no profiles line in .template-version: findings, as without one" \
  || fail "no profiles line in .template-version: findings, as without one (rc=$RC $OUT)"
rm -f "$R/.template-version"
run
{ [ "$RC" -eq 1 ] && [ "$(findings)" -eq 2 ] && [ "$(notes)" -eq 0 ]; } \
  && pass "no .template-version: findings" \
  || fail "no .template-version: findings (rc=$RC $OUT)"
version tpl "profiles: none"
printf '\nSee rule 42 for the rest.\n' >>"$D/19-data.mdc"
run
{ [ "$RC" -eq 1 ] && [ "$(findings)" -eq 1 ] && [ "$(notes)" -eq 2 ] \
  && [ "$(last)" = "VERDICT: finding" ]; } \
  && pass "a note beside a real finding: the finding decides the verdict" \
  || fail "a note beside a real finding: the finding decides the verdict (rc=$RC $OUT)"

# The profile map comes from the template's profiles.manifest when the folder .template-version
# names holds one; it replaces the built-in map.
fresh
printf '\nSee rule 42 and rule 08.\n' >>"$D/19-data.mdc"
version tpl "profiles: none"
mkdir -p "$R/tpl"
printf '# a comment\ninterface      .cursor/rules/42-extra.mdc\nspec  docs/spec/\n' \
  >"$R/tpl/profiles.manifest"
run
{ [ "$RC" -eq 1 ] && [ "$(notes)" -eq 1 ] && [ "$(findings)" -eq 1 ] \
  && contains "$OUT" "rule 42" && contains "$OUT" "interface" \
  && contains "$OUT" "FINDING: .cursor/rules/19-data.mdc:5: rule 08"; } \
  && pass "the template's profiles.manifest, when present, is the profile map" \
  || fail "the template's profiles.manifest, when present, is the profile map (rc=$RC $OUT)"

# The built-in map matches the template's profiles.manifest, where that is at hand: with no
# profile applied, of every two-digit rule number only the manifest's rules are notes, each
# naming the manifest's profile for it.
MANIFEST="$HERE/../../profiles.manifest"
if [ -f "$MANIFEST" ]; then
  fresh
  rm -f "$D"/*.mdc "$R/CLAUDE.md"
  printf '# 01 - Only\n\n' >"$D/01-only.mdc"
  for n in 0 1 2 3 4 5 6 7 8 9; do
    for m in 0 1 2 3 4 5 6 7 8 9; do [ "$n$m" = 01 ] || printf 'See rule %s%s.\n' "$n" "$m"; done
  done >>"$D/01-only.mdc"
  version tpl "profiles: none"
  run
  WANT="$(sed -nE 's|^([a-z-]+)[[:space:]]+\.cursor/rules/([0-9][0-9])-.*|\2 \1|p' "$MANIFEST")"
  WANT="$(LC_ALL=C sort -u <<<"$WANT")"
  GOT="$(sed -nE 's/^NOTE: [^ ]+ rule ([0-9][0-9]) .* the ([a-z-]+) profile, .*/\1 \2/p' <<<"$OUT")"
  GOT="$(LC_ALL=C sort -u <<<"$GOT")"
  CORE=$((99 - $(wc -l <<<"$WANT")))
  { [ -n "$WANT" ] && [ "$WANT" = "$GOT" ] && [ "$(findings)" -eq "$CORE" ]; } \
    && pass "the built-in profile map matches profiles.manifest" \
    || fail "the built-in profile map matches profiles.manifest (want: $WANT got: $GOT)"
else
  pass "the built-in profile map: no profiles.manifest beside this copy, nothing to compare"
fi

# Could not check: nothing to read, a bad root, bad usage, no repository.
rm -rf "$R"
mkdir -p "$R"
run
{ [ "$RC" -eq 2 ] && [ "$(last)" = "VERDICT: could not check" ]; } \
  && pass "no rule files: could not check, exit 2" \
  || fail "no rule files: could not check, exit 2 (rc=$RC $OUT)"
OUT="$(bash "$TOOL" --root "$W/none" 2>&1)"
RC=$?
[ "$RC" -eq 2 ] && pass "missing --root folder: exit 2" \
  || fail "missing --root folder: exit 2 (rc=$RC)"
OUT="$(bash "$TOOL" --bogus 2>&1)"
RC=$?
[ "$RC" -eq 2 ] && pass "unknown option: exit 2" || fail "unknown option: exit 2 (rc=$RC)"
mkdir -p "$W/plain"
OUT="$(cd "$W/plain" && bash "$TOOL" 2>&1)"
RC=$?
[ "$RC" -eq 2 ] && pass "not a repository, no --root: exit 2" \
  || fail "not a repository, no --root: exit 2 (rc=$RC)"
OUT="$(bash "$TOOL" --help 2>&1)"
RC=$?
{ [ "$RC" -eq 0 ] && contains "$OUT" "Usage"; } && pass "--help: exit 0" || fail "--help (rc=$RC)"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (check-rule-refs.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (check-rule-refs.test.sh)"
  exit 1
fi
