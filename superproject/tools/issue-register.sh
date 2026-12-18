#!/usr/bin/env bash
#
# issue-register.sh - check (and regenerate) the machine-read parts of an issues.md register.
#
# Why: the register's summary table, its entry order and its "Used ids" footer are all derived
# from the entries, and they drift when edited by hand. This tool reads the entries and either
# reports the drift (--check) or repairs the derived parts (--write).
#
# Usage:
#   issue-register.sh [--check|--write] [<path to issues.md>]
#   issue-register.sh -h | --help
#
# Default mode is --check; default path is issues.md in the current directory.
#
# Prefix: the register declares it on the line "ID prefix for this <register>: `R-NN`"; a prefix
# is capitals and digits, starting with a capital. While that line is missing or its prefix is a
# placeholder (`<<FILL: PREFIX>>-NN`), the tool cannot tell an entry from a heading, so it says
# "could not check" (exit 2) and --write changes nothing.
#
# Entries: a heading "## <ID> - <title>" or "### <ID> - <title>" outside any ``` fenced block,
# where <ID> is <PREFIX>-<digits> with the declared prefix.
# Each entry's **Severity:** and **State:** first words are read; a word ends at the first
# character that is not a letter, so `fixed,` and `open;` read as fixed and open.
#
# --check findings (one per line, then the verdict): duplicate id; missing Severity or State;
#   State not open|fixed; Severity not critical|high|medium|low; fields not in the order Severity,
#   Status, State, Products (Status and Products optional; the first line of each counts);
#   entries out of order (severity, then numeric id); an entry under a band heading (## Critical,
#   ## High, ## Medium, ## Low) its Severity does not name; summary table not matching the entries
#   (ids, order, title, severity; the row of only "-" cells means no entries, and an em-dash
#   row is named); "Used ids" footer missing, below the highest id, or carrying another prefix.
#   The footer value is `<PREFIX>-<n>` (`R-42`, the shipped form) or a bare `42`.
# --write regenerates the summary rows from the entries (extra columns copied from the existing
#   row with the same id, blank when new), raises the footer to the highest id in the form it has
#   (a placeholder footer becomes the highest id, prefixed; never lowered), does NOT reorder
#   entries, then runs the check.
#
# Exit codes: 0 verified, 1 a finding, 2 could not check (bad usage, missing file, no prefix
# declared).
# The last line printed is VERDICT: verified | finding | could not check.

set -uo pipefail

usage() { sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//; /^#$/d' | sed '1d'; }

MODE=check
FILE=""
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      echo "Usage: issue-register.sh [--check|--write] [<path to issues.md>]"
      usage
      exit 0
      ;;
    --check) MODE="check" ;;
    --write) MODE="write" ;;
    -*)
      echo "issue-register.sh: unknown option: $1" >&2
      echo "VERDICT: could not check"
      exit 2
      ;;
    *) FILE="$1" ;;
  esac
  shift
done
FILE="${FILE:-issues.md}"
if [ ! -f "$FILE" ]; then
  echo "issue-register.sh: no such file: $FILE" >&2
  echo "VERDICT: could not check"
  exit 2
fi

# The declared prefix: capitals and digits, starting with a capital; anything else is unset.
PFX="$(sed -n 's/^ID prefix for this [^:]*: `\([^`]*\)-NN`.*/\1/p' "$FILE" | head -n 1)"
if [ -z "$PFX" ]; then
  echo "issue-register.sh: $FILE declares no ID prefix (a line \"ID prefix for this" \
    "<register>: \`R-NN\`\")" >&2
  echo "VERDICT: could not check"
  exit 2
fi
if ! [[ "$PFX" =~ ^[A-Z][A-Z0-9]*$ ]]; then
  echo "issue-register.sh: $FILE: the ID prefix \"$PFX\" is still a placeholder or not capitals" \
    "and digits starting with a capital; set it on the \"ID prefix for this\" line" >&2
  echo "VERDICT: could not check"
  exit 2
fi

T="$(mktemp -d "${TMPDIR:-/tmp}/issue-register.XXXXXX")"
trap 'rm -rf "$T"' EXIT

# parse: emit tagged records, fence-aware.
#   E<TAB>id<TAB>title<TAB>severity<TAB>state<TAB>order<TAB>band
#                                               one per entry, in file order; order is empty or
#                                               the first field out of order; band is the
#                                               severity band heading above it, or empty
#   H<TAB>header line                           the summary table header
#   R<TAB>row line                              each summary body row
#   F<TAB>value                                 the footer's backticked value
parse() {
  awk -v pfx="$PFX" '
    function flush() {
      if (id != "") printf "E\t%s\t%s\t%s\t%s\t%s\t%s\n", id, title, sev, st, ord, band
      id = ""
    }
    # field: the first line of each field, ranked Severity 1, Status 2, State 3, Products 4.
    function field(k, name) {
      if (k in seenf) return
      seenf[k] = 1
      if (k < last) { if (ord == "") ord = "field " name " follows " lastn }
      else { last = k; lastn = name }
    }
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t\r]+$/, "", s); return s }
    # The first word ends at the first non-letter (`fixed,` reads as fixed); a value that does not
    # start with a letter keeps its first token, so the check names it rather than calling it empty.
    function first(s) {
      s = trim(s)
      if (match(s, /^[A-Za-z]+/)) return substr(s, 1, RLENGTH)
      sub(/[ \t].*/, "", s); return s
    }
    /^```/ { fence = !fence; next }
    fence { next }
    /^#+ / {
      flush(); insum = 0
      if ($0 ~ /^## +(Critical|High|Medium|Low)[ \t]*$/) {
        band = tolower($2); next
      }
      if ($0 ~ /^##? /) band = ""
      if ($0 ~ /^## +Summary[ \t]*$/) { insum = 1; tn = 0; next }
      if ($0 ~ /^###? /) {
        tok = $2
        if ($3 == "-" && tok ~ ("^" pfx "-[0-9]+$")) {
          id = tok; t = $0; sub(/^#+ [^ ]+ - /, "", t); title = trim(t); sev = ""; st = ""
          hs = 0; hst = 0; last = 0; lastn = ""; ord = ""; split("", seenf)
        }
      }
      next
    }
    insum && /^\|/ {
      tn++
      if (tn == 1) printf "H\t%s\n", $0
      else if (tn > 2) printf "R\t%s\n", $0
      next
    }
    id != "" && /^\*\*Severity:\*\*/ { field(1, "Severity") }
    id != "" && /^\*\*Status:\*\*/ { field(2, "Status") }
    id != "" && /^\*\*State:\*\*/ { field(3, "State") }
    id != "" && /^\*\*Products:\*\*/ { field(4, "Products") }
    id != "" && /^\*\*Severity:\*\*/ && !hs {
      v = $0; sub(/^\*\*Severity:\*\*/, "", v); sev = first(v); hs = 1; next
    }
    id != "" && /^\*\*State:\*\*/ && !hst {
      v = $0; sub(/^\*\*State:\*\*/, "", v); st = first(v); hst = 1; next
    }
    /Ids at or below `[^`]*`/ && !fseen {
      match($0, /Ids at or below `[^`]*`/)
      v = substr($0, RSTART, RLENGTH); sub(/^Ids at or below `/, "", v); sub(/`$/, "", v)
      printf "F\t%s\n", v; fseen = 1
    }
    END { flush() }
  ' "$FILE"
}

# check: read the records and print findings; exit status 1 when there are any.
check() {
  parse >"$T/rec"
  awk -F'\t' -v pfx="$PFX" '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t\r]+$/, "", s); return s }
    function rank(s) { return s == "critical" ? 0 : s == "high" ? 1 : s == "medium" ? 2 : s == "low" ? 3 : -1 }
    function num(s) { sub(/^.*-/, "", s); return s + 0 }
    function find(msg) { print "finding: " msg; bad++ }
    $1 == "E" {
      n++; id[n] = $2; ti[n] = $3; sv[n] = $4; stt[n] = $5
      if ($2 in seen) find("duplicate id " $2); seen[$2] = 1
      if (num($2) > max) max = num($2)
      if ($4 == "") find($2 ": missing Severity")
      else if (rank($4) < 0) find($2 ": severity \"" $4 "\" is not critical|high|medium|low")
      if ($6 != "") find($2 ": " $6 " (the order is Severity, Status, State, Products)")
      if ($7 != "" && rank($4) >= 0 && $4 != $7)
        find($2 ": severity " $4 " but filed under ## " toupper(substr($7, 1, 1)) substr($7, 2))
      if ($5 == "") find($2 ": missing State")
      else if ($5 != "open" && $5 != "fixed") find($2 ": state \"" $5 "\" is not open|fixed")
    }
    $1 == "R" { r++; row[r] = $2 }
    $1 == "H" { hdr = $2 }
    $1 == "F" { foot = $2; hasfoot = 1 }
    END {
      # entry order
      for (i = 2; i <= n; i++) {
        a = rank(sv[i - 1]); b = rank(sv[i])
        if (a < 0 || b < 0) continue
        if (a > b || (a == b && num(id[i - 1]) > num(id[i])))
          find("order: " id[i] " (" sv[i] ") follows " id[i - 1] " (" sv[i - 1] ")")
      }
      # summary table: rows to cells
      m = 0; ph = 0
      for (i = 1; i <= r; i++) {
        s = row[i]; sub(/^[ \t]*\|/, "", s); sub(/\|[ \t\r]*$/, "", s)
        k = split(s, c, "|")
        # The empty row is "-" cells; an em-dash row (U+2014) is named so it can be rewritten.
        dash = 1; em = 1
        for (j = 1; j <= k; j++) {
          c[j] = trim(c[j]); if (c[j] != "-") dash = 0; if (c[j] != "\342\200\224") em = 0
        }
        if (em) find("summary placeholder row uses an em-dash; write - in each cell")
        if (dash || em) { ph++; continue }
        m++; rid[m] = c[1]; rti[m] = c[2]; rsv[m] = c[3]
      }
      if (n == 0 && m > 0) find("summary has " m " row(s) but there are no entries")
      if (n > 0 && ph > 0) find("summary has the placeholder row but there are " n " entries")
      for (i = 1; i <= m; i++) rows[rid[i]]++
      miss = 0
      for (i = 1; i <= n; i++) if (!(id[i] in rows)) { find("summary is missing a row for " id[i]); miss++ }
      for (i = 1; i <= m; i++) if (!(rid[i] in seen)) { find("summary row " rid[i] " has no entry"); miss++ }
      if (!miss && n == m) {
        for (i = 1; i <= n; i++) {
          if (rid[i] != id[i]) { find("summary row " i " is " rid[i] ", expected " id[i] " (order)"); continue }
          if (rti[i] != ti[i]) find("summary title for " id[i] " differs: \"" rti[i] "\" vs \"" ti[i] "\"")
          if (rsv[i] != sv[i]) find("summary severity for " id[i] " differs: \"" rsv[i] "\" vs \"" sv[i] "\"")
        }
      } else if (!miss && n != m) find("summary has " m " row(s), entries are " n)
      # footer
      if (!hasfoot) find("Used ids footer line (Ids at or below `N` have been used) is missing")
      else {
        # A bare number, or <PREFIX>-<n> with the declared prefix (the form rule 05 ships).
        if (foot ~ /^[0-9]+$/) fv = foot + 0
        else if (foot ~ /^[A-Z][A-Z0-9]*-[0-9]+$/) {
          fp = foot; sub(/-[0-9]+$/, "", fp); fv = num(foot)
          if (fp != pfx) {
            find("Used ids value " foot " has the prefix " fp ", not " pfx); fv = -1
          }
        } else if (foot ~ /FILL/) fv = 0
        else { find("Used ids value \"" foot "\" is not a number or " pfx "-<n>"); fv = -1 }
        if (fv >= 0 && fv < max) find("Used ids value " foot " is below the highest entry id number " max)
      }
      exit (bad ? 1 : 0)
    }
  ' "$T/rec"
}

# write: regenerate the summary rows and raise the footer, via a temp file and mv.
write() {
  parse >"$T/rec"
  awk -F'\t' -v out="$T/gen" '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t\r]+$/, "", s); return s }
    function num(s) { sub(/^.*-/, "", s); return s + 0 }
    $1 == "E" {
      n++; id[n] = $2; ti[n] = $3; sv[n] = $4
      if (n == 1 || num($2) > max) { max = num($2); maxid = $2 }
    }
    $1 == "H" { h = $2 }
    $1 == "R" {
      s = $2; sub(/^[ \t]*\|/, "", s); sub(/\|[ \t\r]*$/, "", s)
      k = split(s, c, "|")
      key = trim(c[1])
      for (j = 4; j <= k; j++) ex[key, j] = trim(c[j])
      if (k > ncols_seen && key != "-") ncols_seen = k
    }
    $1 == "F" { foot = $2 }
    END {
      s = h; sub(/^[ \t]*\|/, "", s); sub(/\|[ \t\r]*$/, "", s)
      cols = split(s, hc, "|"); if (cols < 3) cols = 3
      if (n == 0) {
        line = "|"
        for (j = 1; j <= cols; j++) line = line " - |"
        print line > out
      }
      for (i = 1; i <= n; i++) {
        line = "| " id[i] " | " ti[i] " | " sv[i] " |"
        for (j = 4; j <= cols; j++) line = line " " ((id[i], j) in ex ? ex[id[i], j] : "") " |"
        print line > out
      }
      # Raise the footer in the form it has; a placeholder becomes the prefixed form.
      newn = ""
      if (n > 0 && foot ~ /^[0-9]+$/ && foot + 0 < max) newn = max
      else if (n > 0 && foot ~ /^[A-Z][A-Z0-9]*-[0-9]+$/ && num(foot) < max) newn = maxid
      else if (n > 0 && foot ~ /FILL/) newn = maxid
      print newn > (out ".n")
    }
  ' "$T/rec"
  NEWN="$(cat "$T/gen.n")"
  awk -v gen="$T/gen" -v newn="$NEWN" '
    function emit(   l) { while ((getline l < gen) > 0) print l; close(gen); emitted = 1 }
    /^```/ { fence = !fence; print; next }
    fence { print; next }
    /^#+ / { if (insum && ti >= 2 && !emitted) emit(); insum = ($0 ~ /^## +Summary[ \t]*$/); ti = 0; emitted = 0; print; next }
    insum && /^\|/ {
      ti++
      if (ti <= 2) { print; next }
      if (!emitted) emit()
      next
    }
    insum && ti >= 2 && !emitted { emit() }
    newn != "" && /Ids at or below `[^`]*`/ && !fdone {
      match($0, /Ids at or below `[^`]*`/)
      $0 = substr($0, 1, RSTART - 1) "Ids at or below `" newn "`" substr($0, RSTART + RLENGTH)
      fdone = 1
    }
    { print }
  ' "$FILE" >"$T/out" && cp "$T/out" "$FILE.tmp.$$" && mv "$FILE.tmp.$$" "$FILE"
}

if [ "$MODE" = write ]; then write; fi

if check; then
  echo "VERDICT: verified"
  exit 0
fi
echo "VERDICT: finding"
exit 1
