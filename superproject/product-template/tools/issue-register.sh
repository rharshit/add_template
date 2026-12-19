#!/usr/bin/env bash
#
# issue-register.sh - check (and regenerate) the machine-read parts of an issues.md register.
#
# Why: the register's summary table, its Contents list, its entry order and its "Used ids" footer
# are all derived from the entries, and they drift when edited by hand. This tool reads the
# entries and either reports the drift (--check) or repairs the derived parts (--write).
#
# Usage:
#   issue-register.sh [--check|--write] [<path to issues.md>]
#   issue-register.sh -h | --help
#
# Default mode is --check; default path is issues.md in the current directory.
#
# Prefix: the register declares it on the line "ID prefix for this <register>: `R-NN`"; a prefix
# is capitals and digits, starting with a capital. While that line is missing or its prefix is a
# placeholder (the template's fill marker in place of the prefix, as the frames ship it), the tool
# cannot tell an entry from a heading, so it says "could not check" (exit 2) and --write changes
# nothing.
#
# Entries: a heading "## <ID> - <title>" or "### <ID> - <title>" outside any ``` fenced block,
# where <ID> is <PREFIX>-<digits> with the declared prefix.
# Each entry's **Severity:** and **State:** first words are read; a word ends at the first
# character that is not a letter, so `fixed,` and `open;` read as fixed and open.
#
# --check findings (one per line, then the verdict): duplicate id; missing Severity or State;
#   State not open|fixed; Severity not critical|high|medium|low; Severity not the first field
#   (Status, State and Products follow it in any order; Status and Products optional; the first
#   line of each counts);
#   entries out of order (severity, then numeric id); an entry under a band heading (## Critical,
#   ## High, ## Medium, ## Low) its Severity does not name; summary table not matching the entries
#   (exactly one row per entry, carrying its severity; the row of only "-" cells means no
#   entries, and an em-dash row is named); "Used ids" footer missing, below the highest id, or
#   carrying another prefix. The summary's row order and titles are not checked: --write renders
#   them from the entries, and registers in use keep other orders and shortened titles.
#   The footer value is `<PREFIX>-<n>` (`R-42`, the shipped form) or a bare `42`. A banded
#   register (any ## Critical, ## High, ## Medium or ## Low heading) needs a "Contents:" list,
#   one line per severity with entries, e.g. "- **[High](#high)** - `R-01`, `R-03`"; a missing or
#   stale list is a finding. A flat register's Contents list, if any, is not read. A count line
#   under ## Summary, a line of its own reading "<N> entries are recorded: <c> critical, <h> high,
#   <m> medium, <l> low; <o> open, <f> fixed." ("1 entry is recorded: ..."), is optional; when
#   present it must match the entries.
# --write regenerates the summary rows from the entries (extra columns copied from the existing
#   row with the same id, blank when new), the count line when present, and a banded register's
#   Contents list (added above the first "## Open issues" or band heading when missing); raises
#   the footer to the highest id in the form it has (a placeholder footer becomes the highest id,
#   prefixed; never lowered); does NOT reorder entries; then runs the check.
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
#   E<TAB>id<TAB>title<TAB>severity<TAB>state<TAB>order<TAB>band<TAB>level
#                                               one per entry, in file order; order is empty or
#                                               the first field out of order; band is the
#                                               severity band heading above it, or empty; level
#                                               is 2 for a ## heading, 3 for ###
#   M<TAB>heading                               a heading that starts with an id but is not
#                                               "<ID> - <title>", so it is not read as an entry
#   B<TAB>1                                     the register has a severity band heading
#   CS<TAB>1                                    the register has a "Contents:" line
#   C<TAB>bullet line                           each "- " line of the Contents list
#   K<TAB>count line                            the first count line under ## Summary
#   H<TAB>header line                           the summary table header
#   R<TAB>row line                              each summary body row
#   F<TAB>value                                 the footer's backticked value
parse() {
  awk -v pfx="$PFX" '
    function flush() {
      if (id != "") printf "E\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", id, title, sev, st, ord, band, lv
      id = ""
    }
    # field: the first line of each field, ranked Severity 1, then Status, State and Products 2:
    # Severity leads and the other three come in any order (registers in use write Status after
    # State, and Products first).
    function field(k, name) {
      if (name in seenf) return
      seenf[name] = 1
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
    # The Contents list: the first "Contents:" line, then its "- " lines (blank lines before them).
    /^Contents:[ \t]*$/ && !cseen { cseen = 1; incont = 1; print "CS\t1"; next }
    incont {
      if (/^[ \t]*$/ && !cb) next
      if (/^- /) { cb = 1; printf "C\t%s\n", $0; next }
      incont = 0
    }
    /^#+ / {
      flush(); insum = 0
      if ($0 ~ /^## +(Critical|High|Medium|Low)[ \t]*$/) {
        band = tolower($2); if (!banded) print "B\t1"; banded = 1; next
      }
      if ($0 ~ /^##? /) band = ""
      if ($0 ~ /^## +Summary[ \t]*$/) { insum = 1; tn = 0; next }
      if ($0 ~ /^###? /) {
        tok = $2
        if ($3 == "-" && tok ~ ("^" pfx "-[0-9]+$")) {
          id = tok; t = $0; sub(/^#+ [^ ]+ - /, "", t); title = trim(t); sev = ""; st = ""
          hs = 0; hst = 0; last = 0; lastn = ""; ord = ""; split("", seenf)
          lv = ($0 ~ /^## /) ? 2 : 3
        } else if (tok ~ ("^" pfx "-[0-9]+")) printf "M\t%s\n", trim($0)
      }
      next
    }
    insum && /^[0-9]+ (entries are|entry is) recorded/ && !kseen {
      kseen = 1; printf "K\t%s\n", $0; next
    }
    insum && /^\|/ {
      tn++
      if (tn == 1) printf "H\t%s\n", $0
      else if (tn > 2) printf "R\t%s\n", $0
      next
    }
    id != "" && /^\*\*Severity:\*\*/ { field(1, "Severity") }
    id != "" && /^\*\*Status:\*\*/ { field(2, "Status") }
    id != "" && /^\*\*State:\*\*/ { field(2, "State") }
    id != "" && /^\*\*Products:\*\*/ { field(2, "Products") }
    id != "" && /^\*\*Severity:\*\*/ && !hs {
      v = $0; sub(/^\*\*Severity:\*\*/, "", v); sev = first(v); hs = 1; next
    }
    id != "" && /^\*\*State:\*\*/ && !hst {
      v = $0; sub(/^\*\*State:\*\*/, "", v); st = first(v); hst = 1; next
    }
    tolower($0) ~ /ids at or below `[^`]*`/ && !fseen {
      match(tolower($0), /ids at or below `[^`]*`/)
      v = substr($0, RSTART, RLENGTH); sub(/^[^`]*`/, "", v); sub(/`$/, "", v)
      printf "F\t%s\n", v; fseen = 1
    }
    END { flush() }
  ' "$FILE"
}

# derive: what the entries call for, from $T/rec.
#   $T/contents  the Contents list: one "- " line per severity that has entries, critical first,
#                each naming its band anchor and its ids in file order
#   $T/count     the count line: "<N> entries are recorded: <c> critical, <h> high, <m> medium,
#                <l> low; <o> open, <f> fixed." ("1 entry is recorded: ..." for one)
derive() {
  awk -F'\t' -v cont="$T/contents" -v count="$T/count" '
    $1 == "E" {
      n++; k[$4]++; s[$5]++
      ids[$4] = (ids[$4] == "" ? "" : ids[$4] ", ") "`" $2 "`"
    }
    END {
      split("critical high medium low", band, " ")
      printf "" >cont
      for (b = 1; b <= 4; b++) {
        if (ids[band[b]] == "") continue
        name = toupper(substr(band[b], 1, 1)) substr(band[b], 2)
        printf "- **[%s](#%s)** - %s\n", name, band[b], ids[band[b]] >cont
      }
      printf "%d %s recorded: %d critical, %d high, %d medium, %d low; %d open, %d fixed.\n", \
        n, (n == 1 ? "entry is" : "entries are"), k["critical"], k["high"], k["medium"], \
        k["low"], s["open"], s["fixed"] >count
    }
  ' "$T/rec"
}

# check: read the records and print findings; exit status 1 when there are any.
check() {
  parse >"$T/rec"
  derive
  awk -F'\t' -v pfx="$PFX" -v cont="$T/contents" -v count="$T/count" '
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
      if ($6 != "") find($2 ": " $6 " (Severity comes first; Status, State and Products follow in any order)")
      if ($7 != "" && rank($4) >= 0 && $4 != $7)
        find($2 ": severity " $4 " but filed under ## " toupper(substr($7, 1, 1)) substr($7, 2))
      if ($5 == "") find($2 ": missing State")
      else if ($5 != "open" && $5 != "fixed") find($2 ": state \"" $5 "\" is not open|fixed")
      lvl[n] = $8
    }
    $1 == "M" {
      find("heading \"" $2 "\" starts with an id but is not \"<ID> - <title>\";" \
        " it is not read as an entry")
    }
    $1 == "R" { r++; row[r] = $2 }
    $1 == "H" { hdr = $2 }
    $1 == "F" { foot = $2; hasfoot = 1 }
    $1 == "B" { banded = 1 }
    $1 == "CS" { hascont = 1 }
    $1 == "C" { cn++; cl[cn] = $2 }
    $1 == "K" { kline = $2; haskl = 1 }
    END {
      # The count line, when the register carries one, is derived from the entries.
      if (haskl) {
        getline want < count; close(count)
        if (kline != want) find("count line says \"" kline "\", the entries say \"" want "\"")
      }
      # A banded register files every entry as ### under its band; a ## entry heading clears the
      # band, so it is named here or the band check would never see it.
      if (banded) for (i = 1; i <= n; i++)
        if (lvl[i] == 2) find(id[i] ": not demoted to ###, outside any band" \
          " (a banded register files entries as ### under their band)")
      # Contents list: required once the register is banded, and derived from the entries.
      if (banded && !hascont) find("banded register has no Contents: list (--write adds it)")
      else if (banded) {
        en = 0
        while ((getline l < cont) > 0) { en++; el[en] = l }
        close(cont)
        for (i = 1; i <= (en > cn ? en : cn); i++) {
          if (cl[i] == el[i]) continue
          if (i > en) find("Contents list has an extra line: \"" cl[i] "\"")
          else find("Contents list line " i " differs from the entries, expected \"" el[i] "\"")
          break
        }
      }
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
        m++; rid[m] = c[1]; rsv[m] = c[3]
      }
      if (n == 0 && m > 0) find("summary has " m " row(s) but there are no entries")
      if (n > 0 && ph > 0) find("summary has the placeholder row but there are " n " entries")
      # One row per entry, matched by id, with the severity of that entry. Row order and titles
      # are rendered by --write, so they are not compared.
      for (i = 1; i <= m; i++) { rows[rid[i]]++; rsvof[rid[i]] = rsv[i] }
      for (i = 1; i <= n; i++) {
        if (!(id[i] in rows)) find("summary is missing a row for " id[i])
        else if (rows[id[i]] > 1) find("summary has " rows[id[i]] " rows for " id[i])
        else if (rsvof[id[i]] != sv[i])
          find("summary severity for " id[i] " differs: \"" rsvof[id[i]] "\" vs \"" sv[i] "\"")
      }
      for (i = 1; i <= m; i++) if (!(rid[i] in seen)) find("summary row " rid[i] " has no entry")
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

# write: regenerate the summary rows and the Contents list and raise the footer, via a temp
# file and mv.
write() {
  parse >"$T/rec"
  derive
  BANDED=0 HASCONT=0
  grep -q '^B' "$T/rec" && BANDED=1
  grep -q '^CS' "$T/rec" && HASCONT=1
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
  awk -v gen="$T/gen" -v newn="$NEWN" -v cont="$T/contents" -v banded="$BANDED" \
    -v hascont="$HASCONT" -v count="$T/count" '
    function emit(   l) { while ((getline l < gen) > 0) print l; close(gen); emitted = 1 }
    function bullets(   l) { while ((getline l < cont) > 0) print l; close(cont) }
    /^```/ { fence = !fence; print; next }
    fence { print; next }
    # A banded register: regenerate its Contents list in place, or add one above the first
    # "## Open issues" or band heading.
    banded && !hascont && !cdone && /^## +(Open issues|Critical|High|Medium|Low)[ \t]*$/ {
      print "Contents:"; print ""; bullets(); print ""; cdone = 1
    }
    banded && hascont && !cdone && /^Contents:[ \t]*$/ {
      print; print ""; bullets(); cdone = 1; skipc = 1; next
    }
    skipc {
      if (/^[ \t]*$/ || /^- /) next
      print ""; skipc = 0
    }
    /^#+ / { if (insum && ti >= 2 && !emitted) emit(); insum = ($0 ~ /^## +Summary[ \t]*$/); ti = 0; emitted = 0; print; next }
    insum && !kdone && /^[0-9]+ (entries are|entry is) recorded/ {
      getline l < count; close(count); print l; kdone = 1; next
    }
    insum && /^\|/ {
      ti++
      if (ti <= 2) { print; next }
      if (!emitted) emit()
      next
    }
    insum && ti >= 2 && !emitted { emit() }
    newn != "" && tolower($0) ~ /ids at or below `[^`]*`/ && !fdone {
      # Only the backticked value changes, so the line keeps the case it was written in.
      match(tolower($0), /ids at or below `[^`]*`/)
      v = substr($0, RSTART, RLENGTH); sub(/`[^`]*`$/, "`" newn "`", v)
      $0 = substr($0, 1, RSTART - 1) v substr($0, RSTART + RLENGTH)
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
