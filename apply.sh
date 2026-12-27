#!/usr/bin/env bash
#
# apply.sh - apply this template's rules and enforcement into the project that contains it.
#
# Intended flow (see README.md):
#   1. Copy this whole template folder into your new project:  cp -R template <new-project>/
#   2. From inside it, run:  cd <new-project>/template && ./apply.sh single-repo   (or superproject)
#
# It resolves the target project as the PARENT of its own directory, copies the chosen variant's
# files (the core, plus any opt-in profiles named with --with) into that project, makes sure the
# project ignores this template folder, writes .template-version, installs the git hooks, records
# who commits and pushes from the project on this PC (asked for in a terminal, before the first
# commit), best-effort installs the external plugin(s), then STAGES exactly the applied files by path and
# prints the commit command - it never commits for you. In every copied Markdown file (.md, .mdc)
# a link to a file of a profile not chosen is written as its link text, and in CLAUDE.md,
# AGENTS.md and rule 00 an index table row that links such a file is dropped, so nothing links
# nowhere.
#
# Portable bash (macOS bash 3.2 and typical Linux). No dependencies beyond git and coreutils.
#
# Usage:  ./apply.sh <single-repo|superproject> [--with <p1,p2,...>] [--force] [--dry-run]
#         ./apply.sh --diff [<single-repo|superproject>] [--with <p1,p2,...>]
#         ./apply.sh product <path> [--with <p1,p2,...>] [--force] [--dry-run] [--diff]
#   product     stamp one product checkout of a superproject: copy superproject/product-template/
#               (filtered by --with, the product's own profiles) into <path>, write a
#               .template-version there, install its hooks and stage by path when <path> is its
#               own repository. <path> is relative to the project root; it must exist (add the
#               submodule first). `product <path> --diff` later brings that product forward.
#   --with      opt-in profiles from profiles.manifest: interface, service, artifacts, spec,
#               multi-session, multi-tenant, offline-sync, ai. Without it, only the core is applied.
#   --force     overwrite an existing rule set (a project that already has .cursor/rules/), or other
#               files of the project's own that the template also ships, and re-record
#               .template-version: the profiles recorded become the --with given now, none when
#               --with is left out. Pass the profiles again to keep them; files of a
#               profile dropped this way stay on disk, untracked by the record.
#   --dry-run   print what would be copied and written, and which of the project's own files would be
#               replaced; change nothing
#   --diff      compare the project with this template three ways, against the template at the
#               sha recorded in .template-version: an update (the template changed a file the
#               project left untouched), a new or removed file, and a merge (both changed it), and
#               the template commits since. Reads variant and profiles from .template-version
#               unless given. Changes nothing. The recorded base is rendered (links to left-out
#               files written as text, index rows dropped) by today's apply.sh, not the one that
#               applied it, so a change to that rendering between versions shows as drift.
#
# Exit codes: 0 done (for --diff: no template update waiting), 1 a failure (for --diff: the
# template moved and the project has an update, new or removed file, or merge to take), 2 bad
# usage (for --diff: no recorded sha this template can resolve, so it could not check), 3 an
# existing rule set, or a file of the project's own that would be replaced, without --force.
#
# The `claude` CLI used for the plugin step can be overridden with the CLAUDE_CLI environment
# variable (used by the tests); it defaults to `claude`.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# The ignore line follows this folder's own name, so a template copied in under any name stays
# out of the project's history (a hard-coded `template/` let any other name be staged as an
# embedded repository).
TEMPLATE_NAME="$(basename "$SCRIPT_DIR")"
MANIFEST="$SCRIPT_DIR/profiles.manifest"
CLAUDE_CLI="${CLAUDE_CLI:-claude}"

VARIANT=""
PRODUCT_PATH=""
FORCE=0
DRY=0
DIFF=0
WITH=""
WITH_GIVEN=0

usage() {
  cat <<EOF
Usage: ./apply.sh <single-repo|superproject> [--with <profiles>] [--force] [--dry-run]
       ./apply.sh --diff [<single-repo|superproject>] [--with <profiles>]
       ./apply.sh product <path> [--with <profiles>] [--force] [--dry-run] [--diff]

Applies the template's rules and enforcement into the project that contains this $TEMPLATE_NAME/
folder ($PROJECT_ROOT).

  single-repo    one repository, one project
  superproject   one repository tracking several products as git submodules
  product <path> stamp one product checkout (relative to the project root) from
                 superproject/product-template/, so --diff can bring it forward later
  --with LIST    comma-separated opt-in profiles: $(known_profiles | tr '\n' ' ')
  --force        overwrite an existing rule set (project already has .cursor/rules/), or other
                 files of its own that the template also ships, and re-record .template-version:
                 the profiles recorded become the --with given now, none when --with is left out
  --dry-run      print what would happen; change nothing
  --diff         three-way drift against the template version recorded at apply time;
                 exit 1 when the template moved under the project; change nothing. The
                 base is rendered by today's apply.sh, so a rendering change shows as drift
EOF
}

die() {
  printf 'apply.sh: %s\n\n' "$1" >&2
  usage >&2
  exit "${2:-2}"
}

known_profiles() {
  [ -f "$MANIFEST" ] || return 0
  awk '!/^#/ && NF >= 2 { print $1 }' "$MANIFEST" | sort -u
}

# ---- parse arguments ----
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --force) FORCE=1 ;;
    --dry-run) DRY=1 ;;
    --diff) DIFF=1 ;;
    --with)
      [ $# -ge 2 ] || die "--with needs a comma-separated list"
      WITH="$2"
      WITH_GIVEN=1
      shift
      ;;
    --with=*)
      WITH="${1#--with=}"
      WITH_GIVEN=1
      ;;
    product)
      [ -z "$VARIANT" ] || die "variant given twice: '$VARIANT' and '$1'"
      VARIANT=product
      { [ $# -ge 2 ] && [ "${2#-}" = "$2" ]; } || die "product needs a path: product <path>"
      PRODUCT_PATH="$2"
      shift
      ;;
    single-repo | superproject)
      [ -z "$VARIANT" ] || die "variant given twice: '$VARIANT' and '$1'"
      VARIANT="$1"
      ;;
    -*) die "unknown option: $1" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift
done

# The folder written to: the project, or in product mode one product checkout inside it.
TARGET="$PROJECT_ROOT"
if [ -n "$PRODUCT_PATH" ]; then
  case "$PRODUCT_PATH" in
    /*) TARGET="$PRODUCT_PATH" ;;
    *) TARGET="$PROJECT_ROOT/$PRODUCT_PATH" ;;
  esac
  [ -d "$TARGET" ] || die "product folder not found: $TARGET (add the submodule first)"
  TARGET="$(cd "$TARGET" && pwd)"
  # Its links to the workspace rules, and the root's product checks, both count on this. One applied
  # before that was asked for can still be compared.
  [ "$DIFF" -eq 1 ] || [ "$(cd "$TARGET/.." && pwd -P)" = "$(cd "$PROJECT_ROOT" && pwd -P)" ] \
    || die "a product sits directly under the workspace root ($PROJECT_ROOT), not at $PRODUCT_PATH"
fi
VERSION_FILE="$TARGET/.template-version"
if [ "$DIFF" -eq 1 ] && [ -f "$VERSION_FILE" ]; then
  [ -n "$VARIANT" ] || VARIANT="$(awk -F': ' '$1 == "variant" { print $2 }' "$VERSION_FILE")"
  [ "$WITH_GIVEN" -eq 1 ] || WITH="$(awk -F': ' '$1 == "profiles" { print $2 }' "$VERSION_FILE")"
fi

[ -n "$VARIANT" ] || die "no variant given"
# The variant's folder inside the template; a product is stamped from the superproject's scaffold.
VARIANT_SUB="$VARIANT"
[ "$VARIANT" = product ] && VARIANT_SUB="superproject/product-template"
VARIANT_DIR="$SCRIPT_DIR/$VARIANT_SUB"
[ -d "$VARIANT_DIR" ] || die "variant directory not found: $VARIANT_DIR (is this the copied-in template?)"

# ---- validate profiles ----
WITH="$(printf '%s' "$WITH" | tr -d ' ')"
[ "$WITH" = "none" ] && WITH=""
KNOWN="$(known_profiles)"
OLDIFS="$IFS"
IFS=','
for p in $WITH; do
  [ -z "$p" ] && continue
  printf '%s\n' "$KNOWN" | grep -qx "$p" || {
    IFS="$OLDIFS"
    die "unknown profile: $p (known: $(printf '%s' "$KNOWN" | tr '\n' ' '))"
  }
done
IFS="$OLDIFS"

selected() { case ",$WITH," in *",$1,"*) return 0 ;; *) return 1 ;; esac }

# excluded <rel>: true when <rel> belongs only to profiles that were not chosen.
EXCLUDE_LIST="$([ -f "$MANIFEST" ] && awk '!/^#/ && NF >= 2 { print $1, $2 }' "$MANIFEST")"
excluded() {
  local rel="$1" hit=0 keep=0 prof path
  case "$rel" in product-template/*) return 1 ;; esac
  while read -r prof path; do
    [ -z "$path" ] && continue
    case "$path" in
      */) case "$rel" in "$path"*) ;; *) continue ;; esac ;;
      *) [ "$rel" = "$path" ] || continue ;;
    esac
    if selected "$prof"; then keep=1; else hit=1; fi
  done <<EOF
$EXCLUDE_LIST
EOF
  [ "$hit" -eq 1 ] && [ "$keep" -eq 0 ]
}

# The variant's files to apply, relative to its root, one per line; and the ones left out.
ALL_FILES="$( (cd "$VARIANT_DIR" && find . -type f) | sed 's|^\./||' | sort)"
FILES="$(while IFS= read -r rel; do
  excluded "$rel" || printf '%s\n' "$rel"
done <<<"$ALL_FILES")"
LEFT_OUT="$(comm -23 <(printf '%s\n' "$ALL_FILES") <(printf '%s\n' "$FILES") | sed '/^$/d')"

# A Markdown link to a file of a profile not chosen would be a dead link. In every shipped .md
# and .mdc file such a link is written as its link text, so the words stay and nothing links
# nowhere; a code span or a fenced block is copied as it stands. The agent index files and rule
# 00's index list every rule in a table: there a row that links a left-out file is dropped whole
# (a row of plain text would list nothing).
filtered() { # <rel>: true when apply.sh rewrites <rel> rather than copying it byte for byte
  [ -n "$LEFT_OUT" ] || return 1
  case "$1" in
    *.md | *.mdc) return 0 ;;
    *) return 1 ;;
  esac
}
index_file() { # <rel>: true for a file whose index table rows are dropped
  case "$1" in
    CLAUDE.md | AGENTS.md | .cursor/rules/00-master-guidelines.mdc) return 0 ;;
    *) return 1 ;;
  esac
}
render() { # <src> <rel>: print <src> as apply.sh writes it to <rel>
  local d rows=0
  d="$(dirname "$2")"
  [ "$d" = . ] && d=""
  index_file "$2" && rows=1
  if filtered "$2"; then
    # A link is relative to the file, so each target is resolved from the file's own folder.
    LEFT_OUT="$LEFT_OUT" LINK_DIR="$d" DROP_ROWS="$rows" awk '
      BEGIN {
        n = split(ENVIRON["LEFT_OUT"], g, "\n")
        for (i = 1; i <= n; i++) if (g[i] != "") gone[g[i]] = 1
        dir = ENVIRON["LINK_DIR"]
        rows = (ENVIRON["DROP_ROWS"] == "1")
      }
      # resolve <target>: the variant-relative file a link from this file names, the #anchor
      # dropped; empty for a URL, an absolute path, or one that climbs out of the variant.
      function resolve(t, p, m, parts, i, k, out) {
        if (t ~ /^[A-Za-z][A-Za-z0-9+.-]*:/ || t ~ /^\//) return ""
        sub(/#.*/, "", t)
        if (t == "") return ""
        p = (dir == "") ? t : dir "/" t
        m = split(p, parts, "/")
        k = 0
        for (i = 1; i <= m; i++) {
          if (parts[i] == "" || parts[i] == ".") continue
          if (parts[i] == "..") { if (k == 0) return ""; k--; continue }
          out[++k] = parts[i]
        }
        p = ""
        for (i = 1; i <= k; i++) p = p (i > 1 ? "/" : "") out[i]
        return p
      }
      # A link is [text](target), [text](target "title"), [text](<target>) or both, a target
      # holding one level of balanced parentheses; an image is the same with a leading !.
      # target <link>: the target of a whole link match, its title and angle brackets dropped.
      function target(l) {
        sub(/^\[[^]]*\]\(/, "", l); sub(/\)$/, "", l); sub(/[ \t]+"[^"]*"$/, "", l)
        if (l ~ /^<.*>$/) l = substr(l, 2, length(l) - 2)
        return l
      }
      # text <link>: the text of a whole link match.
      function text(l) { sub(/^\[/, "", l); sub(/\]\(.*$/, "", l); return l }
      # unlink <line>: each link or image outside a code span whose target is a left-out file
      # becomes its text (an image loses its ! with it); a code span is copied as it stands, and
      # so is an escaped character. Links nest from the inside: a link whose text holds another
      # ([![badge](a)](b)) is read from its inner one.
      function unlink(s, out, c, run, rest, j, whole, bang) {
        if (index(s, "](") == 0) return s
        out = ""
        while (s != "") {
          c = substr(s, 1, 1)
          if (c == "`") {
            match(s, /^`+/)
            run = substr(s, 1, RLENGTH)
            rest = substr(s, RLENGTH + 1)
            j = index(rest, run)
            if (j == 0) { out = out s; break }
            out = out run substr(rest, 1, j - 1 + length(run))
            s = substr(rest, j + length(run))
            continue
          }
          if (c == "\\") { out = out substr(s, 1, 2); s = substr(s, 3); continue }
          bang = (c == "!" && substr(s, 2, 1) == "[") ? 1 : 0
          if ((c == "[" || bang) \
            && match(substr(s, bang + 1), /^\[[^]]*\]\((<[^>]*>|([^()<> ]|\([^()<> ]*\))+)([ \t]+"[^"]*")?\)/)) {
            whole = substr(s, bang + 1, RLENGTH)
            if (index(text(whole), "[")) { out = out c; s = substr(s, 2); continue }
            if ((resolve(target(whole)) in gone)) out = out text(whole)
            else out = out substr(s, 1, bang) whole
            s = substr(s, bang + RLENGTH + 1)
            continue
          }
          out = out c
          s = substr(s, 2)
        }
        return out
      }
      # A fenced block opens with a run of three or more ` or ~, and closes only on a line that is
      # a run of the same character at least as long (spaces around it and a CR allowed), so a
      # longer fence can hold a ``` block. A close indented four or more spaces past the opener
      # is code, not a close. A backtick run followed by text holding a backtick (```a``` on a
      # line) is an inline span, not a fence.
      !fence && match($0, /^[ \t]*(```+|~~~+)/) {
        f = substr($0, RSTART, RLENGTH); sub(/^[ \t]*/, "", f)
        if (substr(f, 1, 1) == "~" || !index(substr($0, RSTART + RLENGTH), "`")) {
          match($0, /^[ \t]*/); find = RLENGTH
          fch = substr(f, 1, 1); flen = length(f); fence = 1; print; next
        }
      }
      fence {
        f = $0; sub(/\r$/, "", f); sub(/[ \t]+$/, "", f)
        match(f, /^[ \t]*/); lead = RLENGTH; f = substr(f, lead + 1)
        if (lead < find + 4 && length(f) >= flen && f ~ (fch == "~" ? "^~+$" : "^`+$")) fence = 0
        print; next
      }
      # An index row that links a left-out file goes whole: a row of plain text would list nothing.
      rows && /^\|/ {
        s = $0
        while (match(s, /\[[^]]*\]\((<[^>]*>|([^()<> ]|\([^()<> ]*\))+)([ \t]+"[^"]*")?\)/)) {
          if ((resolve(target(substr(s, RSTART, RLENGTH))) in gone)) next
          s = substr(s, RSTART + RLENGTH)
        }
      }
      { print unlink($0) }
    ' "$1"
  else
    cat "$1"
  fi
}

# The template's own repository, when it has one. A template folder copied in without its history
# sits inside the project's repository, ignored: that HEAD is the project's and holds no template
# files, so it is never recorded. The test is that apply.sh itself is tracked where it sits.
TEMPLATE_SHA="unknown"
TEMPLATE_TOP=""
TEMPLATE_PREFIX=""
if git -C "$SCRIPT_DIR" ls-files --error-unmatch apply.sh >/dev/null 2>&1 \
  && git -C "$SCRIPT_DIR" rev-parse --verify -q HEAD >/dev/null 2>&1; then
  TEMPLATE_TOP="$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel)"
  TEMPLATE_PREFIX="$(git -C "$SCRIPT_DIR" rev-parse --show-prefix)"
  TEMPLATE_SHA="$(git -C "$SCRIPT_DIR" rev-parse HEAD)"
  [ -n "$(git -C "$SCRIPT_DIR" status --porcelain -- . 2>/dev/null)" ] \
    && TEMPLATE_SHA="$TEMPLATE_SHA-dirty"
fi

# ---- --diff: report only ----
# Three-way: base is the variant at the sha recorded at apply time, theirs is the template now,
# ours is the project. Only the template's moves are findings (rc 1): an update to a file the
# project left untouched, a file it added or removed, and a file both sides changed (a merge). A
# change the project alone made is its own business. Without a base the template can resolve,
# only a content comparison is possible, and whether an update is waiting cannot be known (rc 2).
# The base is rendered by this apply.sh, not the one that applied it: an older apply.sh has no
# render-only mode to call, and a false drift line is visible where a wrong render would not be.
if [ "$DIFF" -eq 1 ]; then
  printf 'Template drift for %s (variant %s, profiles: %s)\n' "$TARGET" "$VARIANT" "${WITH:-none}"
  recorded=""
  [ -f "$VERSION_FILE" ] \
    && recorded="$(awk -F': ' '$1 == "template_sha" { print $2 }' "$VERSION_FILE")"
  recorded="${recorded%-dirty}"
  base_ok=0
  if [ -n "$recorded" ] && [ "$recorded" != unknown ] && [ -n "$TEMPLATE_TOP" ] \
    && git -C "$TEMPLATE_TOP" cat-file -e "$recorded^{commit}" 2>/dev/null; then
    base_ok=1
  fi
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/apply-diff.XXXXXX")" || die "cannot make a temporary folder" 2
  trap 'rm -rf "$tmp"' EXIT
  # as_applied <src> <rel> <name>: a path holding <src> as apply.sh would write it to <rel>; a
  # rewritten one goes to the temporary folder under <name>, never beside <src>.
  as_applied() {
    if filtered "$2"; then
      render "$1" "$2" >"$tmp/$3.applied"
      printf '%s' "$tmp/$3.applied"
    else
      printf '%s' "$1"
    fi
  }
  if [ "$base_ok" -eq 0 ]; then
    same=0
    changed=0
    missing=0
    while IFS= read -r rel; do
      [ -z "$rel" ] && continue
      # apply.sh appends its own ignore line to .gitignore, and a project adds its own entries:
      # it is never drift, so it is not compared.
      [ "$rel" = .gitignore ] && continue
      if [ ! -f "$TARGET/$rel" ]; then
        printf '  missing %s\n' "$rel"
        missing=$((missing + 1))
      elif cmp -s "$(as_applied "$VARIANT_DIR/$rel" "$rel" theirs)" "$TARGET/$rel"; then
        same=$((same + 1))
      else
        printf '  changed %s\n' "$rel"
        changed=$((changed + 1))
      fi
    done <<EOF
$FILES
EOF
    printf '%s same, %s changed, %s missing. A changed file may hold your own filled-in values.\n' \
      "$same" "$changed" "$missing"
    printf 'No recorded template sha this template can resolve, so no base to tell a template\n'
    printf 'update from a local edit: compared by content only.\n'
    printf 'VERDICT: could not check\n'
    exit 2
  fi
  base_dir="${TEMPLATE_PREFIX}${VARIANT_SUB}"
  # The base file list, filtered by the same profiles as the files of today.
  BASE_FILES="$(git -C "$TEMPLATE_TOP" ls-tree -r --name-only "$recorded" -- "$base_dir/" \
    | sed "s|^$base_dir/||" | sort | while IFS= read -r rel; do
    excluded "$rel" || printf '%s\n' "$rel"
  done)"
  in_list() { grep -qxF -- "$1" <<<"$2"; }
  same=0 local_n=0 missing=0 update=0 new=0 removed=0 merge=0
  while IFS= read -r rel; do
    [ -z "$rel" ] && continue
    [ "$rel" = .gitignore ] && continue
    ours="$TARGET/$rel"
    theirs="$VARIANT_DIR/$rel"
    [ -f "$theirs" ] && theirs="$(as_applied "$theirs" "$rel" theirs)"
    base="$tmp/base"
    have_base=0
    if in_list "$rel" "$BASE_FILES" \
      && git -C "$TEMPLATE_TOP" show "$recorded:$base_dir/$rel" >"$base" 2>/dev/null; then
      have_base=1
      base="$(as_applied "$base" "$rel" base)"
    fi
    if ! in_list "$rel" "$FILES"; then
      # Gone from the template, or from the chosen profiles, since the recorded version.
      [ -f "$ours" ] || continue
      printf '  removed %s\n' "$rel"
      removed=$((removed + 1))
    elif [ "$have_base" -eq 0 ]; then
      if [ ! -f "$ours" ]; then
        printf '  new %s\n' "$rel"
        new=$((new + 1))
      elif cmp -s "$theirs" "$ours"; then
        same=$((same + 1))
      else
        printf '  merge %s\n' "$rel"
        merge=$((merge + 1))
      fi
    elif [ ! -f "$ours" ]; then
      if cmp -s "$base" "$theirs"; then
        printf '  missing %s\n' "$rel"
        missing=$((missing + 1))
      else
        printf '  merge %s\n' "$rel"
        merge=$((merge + 1))
      fi
    elif cmp -s "$theirs" "$ours"; then
      same=$((same + 1))
    elif cmp -s "$base" "$ours"; then
      printf '  update %s\n' "$rel"
      update=$((update + 1))
    elif cmp -s "$base" "$theirs"; then
      printf '  changed %s\n' "$rel"
      local_n=$((local_n + 1))
    else
      printf '  merge %s\n' "$rel"
      merge=$((merge + 1))
    fi
  done <<EOF
$(printf '%s\n%s\n' "$FILES" "$BASE_FILES" | sed '/^$/d' | sort -u)
EOF
  printf '%s same; the project alone: %s changed, %s missing; the template moved: %s update,' \
    "$same" "$local_n" "$missing" "$update"
  printf ' %s new, %s removed, %s merge.\n' "$new" "$removed" "$merge"
  printf 'Template commits since the applied version (%s):\n' "${recorded:0:9}"
  git -C "$TEMPLATE_TOP" log --oneline "$recorded..HEAD" -- "$base_dir" \
    "${TEMPLATE_PREFIX}profiles.manifest" "${TEMPLATE_PREFIX}apply.sh" | sed 's/^/  /'
  if [ $((update + new + removed + merge)) -gt 0 ]; then
    printf 'VERDICT: finding\n'
    exit 1
  fi
  printf 'VERDICT: verified\n'
  exit 0
fi

# in_the_way <path>: a line when the path, or a folder above it in the project, is not what this apply
# can write to: writing through a link would change what it points at, and a file and a folder cannot
# take each other's place.
in_the_way() {
  local rest="$1" at=""
  while [ "$rest" != "${rest#*/}" ]; do
    at="$at${rest%%/*}"
    rest="${rest#*/}"
    if [ -L "$TARGET/$at" ]; then printf '%s (a link, where a folder goes)\n' "$at" && return; fi
    [ -e "$TARGET/$at" ] || return
    if [ ! -d "$TARGET/$at" ]; then printf '%s (a file, where a folder goes)\n' "$at" && return; fi
    at="$at/"
  done
  [ -L "$TARGET/$1" ] || [ ! -d "$TARGET/$1" ] || printf '%s (a folder, where a file goes)\n' "$1"
}
OBSTACLES="$(while IFS= read -r rel; do
  [ -z "$rel" ] || in_the_way "$rel"
done <<<"$FILES" | sort -u)"
# The project's own files this apply would replace: links, and files that differ from what it writes.
CLASHES="$(while IFS= read -r rel; do
  [ -n "$rel" ] && [ -z "$(in_the_way "$rel")" ] || continue
  if [ -L "$TARGET/$rel" ]; then
    printf '%s (a link)\n' "$rel"
  elif [ -e "$TARGET/$rel" ]; then
    render "$VARIANT_DIR/$rel" "$rel" | cmp -s - "$TARGET/$rel" || printf '%s\n' "$rel"
  fi
done <<<"$FILES")"
# lines <text> <before>: the text with <before> at the start of each line.
lines() { while IFS= read -r l; do printf '%s%s\n' "$2" "$l"; done <<<"$1"; }
# This run's own words, quoted for a command printed to be pasted.
CD_ROOT="$(printf 'cd %q' "$PROJECT_ROOT")"
CD_TARGET="$(printf 'cd %q' "$TARGET")"
APPLY="$(printf './%q/apply.sh' "$TEMPLATE_NAME")"
RERUN="$APPLY $VARIANT"
[ "$VARIANT" = product ] && RERUN="$RERUN $(printf '%q' "$PRODUCT_PATH")"
[ -n "$WITH" ] && RERUN="$RERUN --with $WITH"

# ---- --dry-run: report only; before the overwrite guard, so it runs on an applied project ----
if [ "$DRY" -eq 1 ]; then
  printf 'Dry run: would apply "%s" (profiles: %s) into %s\n' "$VARIANT" "${WITH:-none}" "$TARGET"
  printf 'Files that would be copied:\n'
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    if grep -qxF -e "$rel" -e "$rel (a link)" <<<"$CLASHES"; then
      printf '  %s (exists: would be replaced)\n' "$rel"
    else printf '  %s\n' "$rel"; fi
  done <<<"$FILES"
  [ -z "$OBSTACLES" ] || { printf 'In the way, so a real run stops until they are moved:\n' && lines "$OBSTACLES" '  '; }
  ign=""
  [ "$VARIANT" = product ] || ign="ensure $TEMPLATE_NAME/ is in .gitignore, "
  printf 'Would %swrite .template-version (template_sha %s),\n' "$ign" "$TEMPLATE_SHA"
  printf 'install the git hooks, record who commits here (asked in a terminal), and stage the files\n'
  printf 'above by path. Nothing was changed.\n'
  if filtered CLAUDE.md; then
    printf 'A link to a file left out would be written as its text; CLAUDE.md, AGENTS.md and\n'
    printf 'rule 00 would lose the index rows that link one.\n'
  fi
  if [ -d "$TARGET/.cursor/rules" ] && [ "$FORCE" -ne 1 ]; then
    printf 'Note: %s already has .cursor/rules/, so a real run needs --force.\n' "$TARGET"
  elif [ -n "$CLASHES" ] && [ "$FORCE" -ne 1 ]; then
    printf 'Note: %s has files of its own that would be replaced, so a real run needs --force.\n' "$TARGET"
  fi
  exit 0
fi

# ---- safety: nothing is written through a link or over the wrong kind of thing, forced or not ----
if [ -n "$OBSTACLES" ]; then
  {
    printf 'apply.sh: these are in the way in %s:\n' "$TARGET"
    lines "$OBSTACLES" '  '
    printf 'Nothing was changed. Move them aside, then run this again.\n'
  } >&2
  exit 3
fi
# ---- safety: never replace an existing rule set, or a file of the project's own, unasked ----
if [ "$FORCE" -ne 1 ] && { [ -d "$TARGET/.cursor/rules" ] || [ -n "$CLASHES" ]; }; then
  {
    [ ! -d "$TARGET/.cursor/rules" ] || printf 'apply.sh: %s already has .cursor/rules/.\n' "$TARGET"
    if [ -n "$CLASHES" ]; then
      printf 'apply.sh: %s already has these files, and they would be replaced:\n' "$TARGET"
      lines "$CLASHES" '  '
    fi
    printf 'Nothing was changed. Commit them, or move them aside, so that nothing of yours is lost; then\n'
    printf 'replace them, and copy back into the new files what you want to keep:\n'
    printf '  %s && %s --force\n' "$CD_ROOT" "$RERUN"
    printf 'That re-records .template-version with these profiles: %s. Name in --with every profile the\n' \
      "${WITH:-none}"
    printf 'project uses.\n'
  } >&2
  exit 3
fi

printf 'Applying "%s" template (profiles: %s) into: %s\n\n' "$VARIANT" "${WITH:-none}" "$TARGET"

# ---- 1. copy the variant's files (dotfiles included), minus unchosen profiles ----
printf '1. Copying %s files...\n' "$VARIANT"
while IFS= read -r rel; do
  [ -z "$rel" ] && continue
  [ ! -L "$TARGET/$rel" ] || rm -f "$TARGET/$rel" # the link goes, what it points at stays
  mkdir -p "$TARGET/$(dirname "$rel")" && cp -p "$VARIANT_DIR/$rel" "$TARGET/$rel" \
    || die "copy failed: $rel" 1
  if filtered "$rel"; then
    render "$VARIANT_DIR/$rel" "$rel" >"$TARGET/$rel" || die "copy failed: $rel" 1
  fi
done <<EOF
$FILES
EOF
[ -z "$CLASHES" ] || lines "$CLASHES" '   replaced '
printf '   done.\n'

# ---- 2. ensure the project ignores this template folder (a product never holds it) ----
printf '2. Ensuring %s/ is gitignored...\n' "$TEMPLATE_NAME"
GITIGNORE="$TARGET/.gitignore"
if [ "$VARIANT" = product ]; then
  printf '   skipped for a product: the template folder sits in the project, not here.\n'
elif ! touch "$GITIGNORE"; then
  die "cannot write $GITIGNORE" 1
elif grep -qxF "$TEMPLATE_NAME/" "$GITIGNORE"; then
  printf '   %s/ already ignored.\n' "$TEMPLATE_NAME"
else
  # keep a blank-line separator only when the file is non-empty and lacks a trailing blank line
  [ -s "$GITIGNORE" ] && printf '\n' >>"$GITIGNORE"
  printf '# Reusable project-starter template (local only; applied by %s/apply.sh, never committed)\n%s/\n' \
    "$TEMPLATE_NAME" "$TEMPLATE_NAME" >>"$GITIGNORE"
  printf '   added %s/ to .gitignore.\n' "$TEMPLATE_NAME"
fi

# ---- 3. record which template version was applied ----
printf '3. Writing .template-version...\n'
[ ! -L "$VERSION_FILE" ] || rm -f "$VERSION_FILE" # as for every other file: what it points at stays
{
  printf '# Written by %s/apply.sh. Read by apply.sh --diff to bring the project forward.\n' "$TEMPLATE_NAME"
  printf 'template_sha: %s\n' "$TEMPLATE_SHA"
  printf 'variant: %s\n' "$VARIANT"
  printf 'profiles: %s\n' "${WITH:-none}"
  printf 'applied_at: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} >"$VERSION_FILE"
printf '   done.\n'

# ---- 4. install git hooks (needs a git repo) ----
printf '4. Installing git hooks...\n'
IS_GIT=0
# A product must be its own repository: a folder inside the superproject's would install the
# hooks into, and stage into, the superproject.
if [ "$VARIANT" = product ]; then
  top="$(git -C "$TARGET" rev-parse --show-toplevel 2>/dev/null)"
  [ -n "$top" ] && [ "$(cd "$top" && pwd -P)" = "$(cd "$TARGET" && pwd -P)" ] && IS_GIT=1
elif git -C "$TARGET" rev-parse --git-dir >/dev/null 2>&1; then
  IS_GIT=1
fi
if [ "$IS_GIT" -eq 1 ]; then
  if [ -f "$TARGET/tools/install-git-hooks.sh" ]; then
    # Invoke via bash: a freshly copied file may not carry the executable bit.
    (cd "$TARGET" && bash ./tools/install-git-hooks.sh) | sed 's/^/   /' || printf '   (hook install reported a problem; continuing)\n'
  else
    printf '   tools/install-git-hooks.sh not found; skipping.\n'
  fi
else
  printf '   not a git repository yet: git init, then apply again (the command is at the end).\n'
fi

# ---- 5. who commits and pushes from this project (asked before its first commit) ----
printf '5. Git identity for this project...\n'
IDENTITY=0
if [ "$IS_GIT" -ne 1 ]; then
  printf '   asked once this is a git repository: see step 4.\n'
elif [ ! -f "$TARGET/tools/git-identity.sh" ]; then
  printf '   tools/git-identity.sh not found; skipping.\n'
  IDENTITY=1
else
  identity() { (cd "$TARGET" && bash ./tools/git-identity.sh "$@"); }
  identity --apply >/dev/null 2>&1 </dev/null && IDENTITY=1
  if [ "$IDENTITY" -eq 0 ] && [ -t 0 ] && [ -t 1 ] && [ -t 2 ] && identity --ask; then
    IDENTITY=1
  else
    # Recorded: what it is. Not recorded: how to record it, with the suggestions.
    identity --show 2>&1 </dev/null | sed 's/^/   /'
  fi
fi

# ---- 6. best-effort external plugin install (optional; settings.json declares it) ----
printf '6. Optional external plugins...\n'
if [ "$VARIANT" = product ]; then
  printf '   skipped for a product: the project-level apply handles them.\n'
elif command -v "$CLAUDE_CLI" >/dev/null 2>&1; then
  "$CLAUDE_CLI" plugin marketplace add anthropics/claude-plugins-official >/dev/null 2>&1 || true
  if "$CLAUDE_CLI" plugin install superpowers@claude-plugins-official >/dev/null 2>&1; then
    printf '   installed superpowers via %s.\n' "$CLAUDE_CLI"
  else
    printf '   could not auto-install; the enabledPlugins block in .claude/settings.json will prompt on open.\n'
  fi
else
  printf '   agent CLI not found; the enabledPlugins block in .claude/settings.json will prompt to install superpowers on open.\n'
fi

# ---- 7. stage applied files by path; never commit ----
printf '7. Git status...\n'
if [ "$IS_GIT" -eq 1 ]; then
  # Stage by explicit path: exactly the files this run copied, plus .gitignore and the version
  # stamp. Never stage the whole tree, which would sweep the project's own untracked files in.
  {
    printf '%s\n' "$FILES"
    printf '.gitignore\n.template-version\n'
  } | while IFS= read -r rel; do
    [ -z "$rel" ] && continue
    git -C "$TARGET" add -- "$rel" >/dev/null 2>&1 || true
  done
  n="$(git -C "$TARGET" diff --cached --name-only | grep -c . || true)"
  printf '   %s applied file(s) staged by path; %s/ is ignored and unstaged.\n' "$n" "$TEMPLATE_NAME"
else
  printf '   skipped (no git repo yet).\n'
fi

# ---- done: report + next steps ----
printf '\nRules applied.\n'
if [ "$IS_GIT" -eq 1 ]; then
  [ "$IDENTITY" -eq 1 ] || printf 'Record the git identity first (step 5): the commit is stopped until then.\n'
  printf 'Review, then commit (this script never commits for you):\n'
  if [ "$VARIANT" = product ]; then
    printf '  %s && git commit -m "chore: apply the product template"\n' "$CD_TARGET"
  else
    printf '  %s && git commit -m "chore: apply %s project rules and enforcement from template"\n' \
      "$CD_TARGET" "$VARIANT"
  fi
else
  printf 'Initialise git, re-run with --force, then commit:\n'
  if [ "$VARIANT" = product ]; then
    printf '  %s && git init && %s && %s --force\n' "$CD_TARGET" "$CD_ROOT" "$RERUN"
  else
    printf '  %s && git init && %s --force\n' "$CD_TARGET" "$RERUN"
  fi
fi

if [ "$VARIANT" = "superproject" ]; then
  cat <<EOF

Superproject next steps - for each product:
  git submodule add <PRODUCT_REMOTE_URL> <product_path>
  $APPLY product <product_path> [--with <the product's profiles>]
product-template/ stays as the scaffold for every later product; keep it. Later,
$APPLY product <product_path> --diff brings a product forward.
EOF
fi

if [ "$VARIANT" = product ]; then
  printf '\nFill in the placeholder values next. Later, %s product %q --diff\n' "$APPLY" "$PRODUCT_PATH"
  printf 'shows what changed in the template since this apply.\n'
  exit 0
fi

printf '\nThe %s/ folder stays local and ignored. Fill in the placeholder values next - see %s/README.md.\n' "$TEMPLATE_NAME" "$TEMPLATE_NAME"
printf 'Later, %s --diff shows what changed in the template since this apply.\n' "$APPLY"
exit 0
