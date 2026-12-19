#!/usr/bin/env bash
#
# check-rule-refs.sh - check that the rules' references to each other resolve and say true things.
#
# Why: a reference can resolve and still mislead. "rule 13" may name a file that exists while the
# thing it is cited for lives in another rule, and "rule 19 defers here" may be a claim rule 19
# never makes. A grep proves a file exists, not that it says the thing.
#
# Usage:  check-rule-refs.sh [--root <dir>]     (default root: the git top level)
#   -h, --help   this text
#
# Reads <root>/.cursor/rules/*.mdc and the agent index files <root>/CLAUDE.md and <root>/AGENTS.md;
# fenced code blocks are skipped. Findings, each "FINDING: <file>:<line>: <what>":
#   (a) "rule NN" (two digits; "rule 4" is an item number and ignored) with no rule file NN-*.mdc
#   (b) a relative link whose file does not exist (web links, #anchors alone and <placeholders>
#       are skipped), or whose #anchor names no heading of the .md or .mdc file it points to
#   (c) "rule NN (topic)", "rule NN, \"topic\"", or a link to a rule file followed by "(topic)",
#       where a word of the topic (four letters or more) appears nowhere in rule NN (case and
#       line breaks ignored; a plural also matches its singular)
#   (d) a one-way claim about another rule where that rule never points back ("rule MM" or a
#       link to MM-*.mdc, MM being this rule's number): a paragraph saying a rule "defers here"
#       or rules "defer here", for every rule it names; or "the short form of" or "sits beside",
#       for the one rule named right after the phrase, a line break allowed: plain "rule NN", or a
#       link whose text is the rule file ([`NN-name.mdc`](...)). Not matched, by decision: link
#       text "[rule NN](...)" and a list such as "rules NN and MM" - write the claim as plain
#       "rule NN", as the template's rules do
#
# Profiles: a rule of an opt-in profile ships only with that profile, so in a project whose
# <root>/.template-version has a "profiles:" line (apply.sh writes it), (a) or (b) for a missing
# rule of a profile not on that line is printed as "NOTE: <file>:<line>: ..." instead: it does not
# change the exit code or the verdict. Which rule belongs to which profile is read from the
# template's profiles.manifest when the template folder .template-version names ("Written by
# <folder>/apply.sh") holds one, else from the built-in map below. Without a .template-version, or
# without its "profiles:" line, every missing rule is a finding.
#
# Exit codes: 0 verified, 1 a finding, 2 could not check (bad usage, the root missing or not a git
# repository, no rule file to read). The last line is VERDICT: verified | finding | could not check.

set -uo pipefail

usage() { sed -n '2,/^# repository, no rule file/p' "$0" | sed 's/^# \{0,1\}//'; }

cant() {
  echo "$1" >&2
  echo "VERDICT: could not check"
  exit 2
}

ROOT=""
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --root)
      [ $# -ge 2 ] || cant "--root needs a folder"
      ROOT="$2"
      shift 2
      ;;
    *) cant "unknown option: $1" ;;
  esac
done

if [ -z "$ROOT" ]; then
  ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || cant "not in a git repository"
fi
[ -d "$ROOT" ] || cant "root not found: $ROOT"
ROOT="$(cd "$ROOT" && pwd)"
RULES="$ROOT/.cursor/rules"

# profile_rules: "<profile> <NN>" for each rule of an opt-in profile, as the template's
# profiles.manifest lists them. An applied project usually keeps the template folder it was applied
# from; when that folder's manifest is at hand it is the map, else this copy of it is.
profile_rules() {
  if [ -n "$MANIFEST" ]; then
    sed -nE 's|^([a-z-]+)[[:space:]]+\.cursor/rules/([0-9][0-9])-[^/]*\.mdc[[:space:]]*$|\1 \2|p' \
      "$MANIFEST"
    return
  fi
  cat <<'MAP'
interface 20
interface 21
interface 22
interface 29
service 24
service 31
artifacts 26
spec 25
multi-session 08
multi-session 09
multi-tenant 33
offline-sync 34
ai 35
MAP
}

# The applied profiles, from the "profiles:" line of .template-version; HAVE_WS=0 when there is
# none, and every missing rule is then a finding.
HAVE_WS=0 WS_PROFILES="" MANIFEST="" PROFILE_RULES=""
VERSION_FILE="$ROOT/.template-version"
if [ -f "$VERSION_FILE" ] && grep -q '^profiles:' "$VERSION_FILE"; then
  HAVE_WS=1
  WS_PROFILES=" $(awk -F': *' '$1 == "profiles" { print $2; exit }' "$VERSION_FILE" \
    | tr ',' ' ') "
  tpl="$(sed -nE 's|^# Written by ([A-Za-z0-9._-]+)/apply\.sh.*|\1|p' "$VERSION_FILE" | head -n 1)"
  case "$tpl" in "" | . | ..) ;; *)
    [ -f "$ROOT/$tpl/profiles.manifest" ] && MANIFEST="$ROOT/$tpl/profiles.manifest"
    ;;
  esac
  PROFILE_RULES="$(profile_rules)"
fi

# unapplied NN: the profile rule NN belongs to, when the project applied none of its profiles;
# empty for a core rule, an applied one, or when the project records no profiles.
unapplied() {
  local prof nn first=""
  [ "$HAVE_WS" -eq 1 ] || return 0
  while read -r prof nn; do
    [ "$nn" = "$1" ] || continue
    case "$WS_PROFILES" in *" $prof "*) return 0 ;; esac
    [ -n "$first" ] || first="$prof"
  done <<<"$PROFILE_RULES"
  printf '%s' "$first"
}

FILES=""
for f in "$RULES"/*.mdc "$ROOT/CLAUDE.md" "$ROOT/AGENTS.md"; do
  [ -f "$f" ] && FILES="$FILES$f
"
done
RULE_COUNT=0
for f in "$RULES"/*.mdc; do [ -f "$f" ] && RULE_COUNT=$((RULE_COUNT + 1)); done
[ "$RULE_COUNT" -gt 0 ] || cant "no rule file under $RULES"

# rule_file NN: the path of rule NN, or empty.
rule_file() {
  local f
  for f in "$RULES/$1"-*.mdc; do
    [ -f "$f" ] && {
      printf '%s' "$f"
      return
    }
  done
}

# flat <file>: its text on one line, whitespace collapsed, lower case.
flat() { tr -s ' \t\n' '   ' <"$1" | tr '[:upper:]' '[:lower:]'; }

# absent_words <topic> <rule file>: the topic's words (four letters or more, a few common words
# left out) that the rule never mentions, each with a leading space; a plural also matches its
# singular ("queries" counts "query" too, by its stem).
STOP=" with that this from into when what which their there only item rule "
absent_words() {
  local text w
  text="$(flat "$2")"
  for w in $(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9\n' ' '); do
    [ "${#w}" -ge 4 ] || continue
    case "$STOP" in
      *" $w "*) continue ;;
    esac
    grep -qF -- "$w" <<<"$text" && continue
    case "$w" in
      *ies) grep -qF -- "${w%ies}y" <<<"$text" && continue ;;
      *s) grep -qF -- "${w%s}" <<<"$text" && continue ;;
    esac
    printf ' %s' "$w"
  done
}

# anchors <file>: the heading slugs of a markdown file, one per line (GitHub style).
anchors() {
  awk '/^[ \t]*```/ { code = !code; next }
    !code && /^#+[ \t]/ {
      h = tolower($0); sub(/^#+[ \t]+/, "", h); gsub(/[^a-z0-9 _-]/, "", h); gsub(/ /, "-", h)
      print h
    }' "$1"
}

# The scanner: one record per reference, tab-separated.
#   R <line> <NN>              a "rule NN" mention
#   T <line> <NN> <topic>      a topic claimed for rule NN
#   L <line> <target>          a relative link
#   D <line> <NN>              a rule a one-way claim names (defer here, short form of, sits
#                              beside)
# shellcheck disable=SC2016  # awk program
SCAN='
function emit_rule_refs(s, low, start, m, p, nn, rest, topic) {
  low = tolower(s)
  while (match(low, /(^|[^a-z])rules? [0-9][0-9]([^0-9]|$)/)) {
    start = RSTART
    m = substr(low, RSTART, RLENGTH)
    p = match(m, /[0-9][0-9]/)
    nn = substr(m, p, 2)
    rest = substr(s, start + p + 1)
    printf "R\t%d\t%s\n", FNR, nn
    topic = topic_after(rest)
    if (topic != "") printf "T\t%d\t%s\t%s\n", FNR, nn, topic
    refs = refs " " nn
    s = rest
    low = tolower(s)
  }
}
function topic_after(rest, t) {
  if (match(rest, /^ \([^()]+\)/)) t = substr(rest, 3, RLENGTH - 3)
  else if (match(rest, /^,? "[^"]+"/)) {
    t = substr(rest, 1, RLENGTH)
    sub(/^,? "/, "", t)
    sub(/"$/, "", t)
  }
  else return ""
  gsub(/[`"*]/, "", t)
  return t
}
function emit_links(s, m, target, rest, base, topic) {
  while (match(s, /\]\([^)]+\)/)) {
    target = substr(s, RSTART + 2, RLENGTH - 3)
    rest = substr(s, RSTART + RLENGTH)
    s = rest
    if (target ~ /^(https?:|mailto:|#)/ || target ~ /[<>{} ]/) continue
    printf "L\t%d\t%s\n", FNR, target
    base = target
    sub(/#.*/, "", base)
    sub(/.*\//, "", base)
    if (base !~ /^[0-9][0-9]-.*\.mdc$/) continue
    refs = refs " " substr(base, 1, 2)
    topic = topic_after(rest)
    if (topic != "") printf "T\t%d\t%s\t%s\n", FNR, substr(base, 1, 2), topic
  }
}
# spans_out: the line with each inline code span emptied, so `[text](path)` is not a link.
function spans_out(s, out) {
  out = ""
  while (match(s, /`[^`]*`/)) {
    out = out substr(s, 1, RSTART - 1) "``"
    s = substr(s, RSTART + RLENGTH)
  }
  return out s
}
# A "short form of" or "sits beside" claim ties this rule to the one rule named right after it.
function close_para(i, k, list, low, m, nn) {
  if (inpara && defer_here && self != "") {
    k = split(refs, list, " ")
    for (i = 1; i <= k; i++) if (list[i] != self) printf "D\t%d\t%s\n", para_start, list[i]
  }
  if (inpara && claim_line && self != "") {
    low = tolower(ptext)
    while (match(low, /(short form of|sits? beside)[ \t]+(the )?(rule |\[`?)?[0-9][0-9]/)) {
      m = substr(low, RSTART, RLENGTH)
      nn = substr(m, length(m) - 1, 2)
      if (nn != self) printf "D\t%d\t%s\n", claim_line, nn
      low = substr(low, RSTART + RLENGTH)
    }
  }
  inpara = 0; refs = ""; defer_here = 0; claim_line = 0; ptext = ""
}
/^[ \t]*```/ { close_para(); code = !code; next }
code { next }
/^[ \t]*$/ { close_para(); next }
{
  if (!inpara) { inpara = 1; para_start = FNR; refs = "" }
  if (tolower($0) ~ /defers? here/) defer_here = 1
  if (claim_line == 0 && tolower($0) ~ /short form of|sits? beside/) claim_line = FNR
  ptext = ptext " " $0
  emit_rule_refs($0)
  emit_links(spans_out($0))
}
END { close_para() }
'

FINDINGS=0 NOTES=0
finding() {
  echo "FINDING: $1"
  FINDINGS=$((FINDINGS + 1))
}
# missing_rule <where> <NN> <what>: a finding, or a note when rule NN belongs to a profile the
# project did not apply.
missing_rule() {
  local prof
  prof="$(unapplied "$2")"
  if [ -z "$prof" ]; then
    finding "$1: $3"
    return
  fi
  echo "NOTE: $1: $3; rule $2 ships with the $prof profile, not applied here (.template-version)"
  NOTES=$((NOTES + 1))
}

while IFS= read -r file; do
  [ -n "$file" ] || continue
  rel="${file#"$ROOT"/}"
  dir="$(dirname "$file")"
  self=""
  case "$(basename "$file")" in [0-9][0-9]-*.mdc) self="$(basename "$file" | cut -c1-2)" ;; esac
  while IFS="$(printf '\t')" read -r kind line a b; do
    case "$kind" in
      R)
        [ -n "$(rule_file "$a")" ] \
          || missing_rule "$rel:$line" "$a" "rule $a names no rule file ($a-*.mdc)"
        ;;
      T)
        rf="$(rule_file "$a")"
        [ -n "$rf" ] || continue
        missing="$(absent_words "$b" "$rf")"
        [ -z "$missing" ] \
          || finding "$rel:$line: rule $a is cited for \"$b\", but never mentions:$missing"
        ;;
      L)
        path="${a%%#*}"
        anchor=""
        case "$a" in *"#"*) anchor="${a#*#}" ;; esac
        if [ -n "$path" ] && [ ! -e "$dir/$path" ]; then
          case "${path##*/}" in
            [0-9][0-9]-*.mdc)
              missing_rule "$rel:$line" "$(cut -c1-2 <<<"${path##*/}")" \
                "link target not found: $a"
              ;;
            *) finding "$rel:$line: link target not found: $a" ;;
          esac
          continue
        fi
        [ -n "$anchor" ] || continue
        case "$path" in *.md | *.mdc) ;; *) continue ;; esac
        target="$dir/$path"
        [ -n "$path" ] || target="$file"
        grep -qxF -- "$anchor" <<<"$(anchors "$target")" \
          || finding "$rel:$line: link names a section that does not exist: $a"
        ;;
      D)
        rf="$(rule_file "$a")"
        [ -n "$rf" ] || continue
        # The rule file is read as one line, whitespace runs folded to a space, so a link back
        # split across a line break counts, as the claim does. (No pipe into grep -q: under
        # pipefail an early match can fail the writer.)
        body="$(tr -s '[:space:]' ' ' <"$rf")"
        grep -qiE "(rule $self([^0-9]|\$))|(^|[^0-9])$self-[a-z]" <<<"$body" \
          || finding "$rel:$line: claims a tie to rule $a (defers here, short form of, sits beside), \
but rule $a never points to rule $self"
        ;;
    esac
  done <<EOT
$(awk -v self="$self" "$SCAN" "$file")
EOT
done <<<"$FILES"

if [ "$FINDINGS" -gt 0 ]; then
  echo "$FINDINGS finding(s)"
  echo "VERDICT: finding"
  exit 1
fi
if [ "$NOTES" -gt 0 ]; then
  echo "every rule reference resolves ($RULE_COUNT rule files read; $NOTES note(s) on rules of" \
    "profiles not applied)"
else
  echo "every rule reference resolves ($RULE_COUNT rule files read)"
fi
echo "VERDICT: verified"
exit 0
