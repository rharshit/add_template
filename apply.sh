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
# project ignores this template folder, writes .template-version, installs the git hooks,
# best-effort installs the external plugin(s), then STAGES exactly the applied files by path and
# prints the commit command - it never commits for you.
#
# Portable bash (macOS bash 3.2 and typical Linux). No dependencies beyond git and coreutils.
#
# Usage:  ./apply.sh <single-repo|superproject> [--with <p1,p2,...>] [--force] [--dry-run]
#         ./apply.sh --diff [<single-repo|superproject>] [--with <p1,p2,...>]
#   --with      opt-in profiles from profiles.manifest: interface, service, artifacts, spec,
#               multi-session, multi-tenant, offline-sync, ai. Without it, only the core is applied.
#   --force     overwrite an existing rule set (a project that already has .cursor/rules/)
#   --dry-run   print what would be copied and written; change nothing
#   --diff      compare the project with this template: files changed or missing since apply, and
#               the template commits since the recorded sha. Reads variant and profiles from the
#               project's .template-version unless given. Changes nothing.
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
FORCE=0
DRY=0
DIFF=0
WITH=""
WITH_GIVEN=0

usage() {
  cat <<EOF
Usage: ./apply.sh <single-repo|superproject> [--with <profiles>] [--force] [--dry-run]
       ./apply.sh --diff [<single-repo|superproject>] [--with <profiles>]

Applies the template's rules and enforcement into the project that contains this $TEMPLATE_NAME/
folder ($PROJECT_ROOT).

  single-repo    one repository, one project
  superproject   one repository tracking several products as git submodules
  --with LIST    comma-separated opt-in profiles: $(known_profiles | tr '\n' ' ')
  --force        overwrite an existing rule set (project already has .cursor/rules/)
  --dry-run      print what would happen; change nothing
  --diff         report drift between the project and this template; change nothing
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
    single-repo | superproject)
      [ -z "$VARIANT" ] || die "variant given twice: '$VARIANT' and '$1'"
      VARIANT="$1"
      ;;
    -*) die "unknown option: $1" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift
done

VERSION_FILE="$PROJECT_ROOT/.template-version"
if [ "$DIFF" -eq 1 ] && [ -f "$VERSION_FILE" ]; then
  [ -n "$VARIANT" ] || VARIANT="$(awk -F': ' '$1 == "variant" { print $2 }' "$VERSION_FILE")"
  [ "$WITH_GIVEN" -eq 1 ] || WITH="$(awk -F': ' '$1 == "profiles" { print $2 }' "$VERSION_FILE")"
fi

[ -n "$VARIANT" ] || die "no variant given"
VARIANT_DIR="$SCRIPT_DIR/$VARIANT"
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

# The variant's files to apply, relative to its root, one per line.
FILES="$( (cd "$VARIANT_DIR" && find . -type f) | sed 's|^\./||' | sort | while IFS= read -r rel; do
  excluded "$rel" || printf '%s\n' "$rel"
done)"

TEMPLATE_SHA="unknown"
if git -C "$SCRIPT_DIR" rev-parse --verify HEAD >/dev/null 2>&1; then
  TEMPLATE_SHA="$(git -C "$SCRIPT_DIR" rev-parse HEAD)"
  [ -n "$(git -C "$SCRIPT_DIR" status --porcelain -- . 2>/dev/null)" ] && TEMPLATE_SHA="$TEMPLATE_SHA-dirty"
fi

# ---- --diff: report only ----
if [ "$DIFF" -eq 1 ]; then
  printf 'Template drift for %s (variant %s, profiles: %s)\n' "$PROJECT_ROOT" "$VARIANT" "${WITH:-none}"
  same=0
  changed=0
  missing=0
  while IFS= read -r rel; do
    [ -z "$rel" ] && continue
    # apply.sh appends its own ignore line to .gitignore, and a project adds its own entries:
    # it is never drift, so it is not compared.
    [ "$rel" = .gitignore ] && continue
    if [ ! -f "$PROJECT_ROOT/$rel" ]; then
      printf '  missing %s\n' "$rel"
      missing=$((missing + 1))
    elif cmp -s "$VARIANT_DIR/$rel" "$PROJECT_ROOT/$rel"; then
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
  recorded=""
  [ -f "$VERSION_FILE" ] && recorded="$(awk -F': ' '$1 == "template_sha" { print $2 }' "$VERSION_FILE")"
  recorded="${recorded%-dirty}"
  if [ -n "$recorded" ] && [ "$recorded" != unknown ] && git -C "$SCRIPT_DIR" cat-file -e "$recorded^{commit}" 2>/dev/null; then
    printf 'Template commits since the applied version (%s):\n' "$(printf '%s' "$recorded" | cut -c1-9)"
    git -C "$SCRIPT_DIR" log --oneline "$recorded..HEAD" -- "$VARIANT" profiles.manifest apply.sh | sed 's/^/  /'
  else
    printf 'No recorded template sha this template can resolve; compare by content only.\n'
  fi
  exit 0
fi

# ---- safety: never silently clobber an existing rule set ----
if [ -d "$PROJECT_ROOT/.cursor/rules" ] && [ "$FORCE" -ne 1 ]; then
  die "$PROJECT_ROOT already has .cursor/rules/ - refusing to overwrite. Re-run with --force to replace it." 3
fi

# ---- --dry-run: report only ----
if [ "$DRY" -eq 1 ]; then
  printf 'Dry run: would apply "%s" (profiles: %s) into %s\n' "$VARIANT" "${WITH:-none}" "$PROJECT_ROOT"
  printf 'Files that would be copied:\n'
  printf '%s\n' "$FILES" | sed '/^$/d; s/^/  /'
  printf 'Would ensure %s/ is in .gitignore, write .template-version (template_sha %s),\n' "$TEMPLATE_NAME" "$TEMPLATE_SHA"
  printf 'install the git hooks, and stage the files above by path. Nothing was changed.\n'
  exit 0
fi

printf 'Applying "%s" template (profiles: %s) into: %s\n\n' "$VARIANT" "${WITH:-none}" "$PROJECT_ROOT"

# ---- 1. copy the variant's files (dotfiles included), minus unchosen profiles ----
printf '1. Copying %s files...\n' "$VARIANT"
while IFS= read -r rel; do
  [ -z "$rel" ] && continue
  mkdir -p "$PROJECT_ROOT/$(dirname "$rel")" && cp -p "$VARIANT_DIR/$rel" "$PROJECT_ROOT/$rel" \
    || die "copy failed: $rel" 1
done <<EOF
$FILES
EOF
printf '   done.\n'

# ---- 2. ensure the project ignores this template folder ----
printf '2. Ensuring %s/ is gitignored...\n' "$TEMPLATE_NAME"
GITIGNORE="$PROJECT_ROOT/.gitignore"
touch "$GITIGNORE"
if grep -qxF "$TEMPLATE_NAME/" "$GITIGNORE"; then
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
if git -C "$PROJECT_ROOT" rev-parse --git-dir >/dev/null 2>&1; then
  IS_GIT=1
  if [ -f "$PROJECT_ROOT/tools/install-git-hooks.sh" ]; then
    # Invoke via bash: a freshly copied file may not carry the executable bit.
    (cd "$PROJECT_ROOT" && bash ./tools/install-git-hooks.sh) | sed 's/^/   /' || printf '   (hook install reported a problem; continuing)\n'
  else
    printf '   tools/install-git-hooks.sh not found; skipping.\n'
  fi
else
  printf '   not a git repository yet. Run this first, then re-run with --force:\n'
  printf '     cd %s && git init\n' "$PROJECT_ROOT"
fi

# ---- 5. best-effort external plugin install (optional; settings.json declares it) ----
printf '5. Optional external plugins...\n'
if command -v "$CLAUDE_CLI" >/dev/null 2>&1; then
  "$CLAUDE_CLI" plugin marketplace add anthropics/claude-plugins-official >/dev/null 2>&1 || true
  if "$CLAUDE_CLI" plugin install superpowers@claude-plugins-official >/dev/null 2>&1; then
    printf '   installed superpowers via %s.\n' "$CLAUDE_CLI"
  else
    printf '   could not auto-install; the enabledPlugins block in .claude/settings.json will prompt on open.\n'
  fi
else
  printf '   agent CLI not found; the enabledPlugins block in .claude/settings.json will prompt to install superpowers on open.\n'
fi

# ---- 6. stage applied files by path; never commit ----
printf '6. Git status...\n'
if [ "$IS_GIT" -eq 1 ]; then
  # Stage by explicit path: exactly the files this run copied, plus .gitignore and the version
  # stamp. Never stage the whole tree, which would sweep the project's own untracked files in.
  {
    printf '%s\n' "$FILES"
    printf '.gitignore\n.template-version\n'
  } | while IFS= read -r rel; do
    [ -z "$rel" ] && continue
    git -C "$PROJECT_ROOT" add -- "$rel" >/dev/null 2>&1 || true
  done
  n="$(git -C "$PROJECT_ROOT" diff --cached --name-only | grep -c . || true)"
  printf '   %s applied file(s) staged by path; %s/ is ignored and unstaged.\n' "$n" "$TEMPLATE_NAME"
else
  printf '   skipped (no git repo yet).\n'
fi

# ---- done: report + next steps ----
printf '\nRules applied.\n'
if [ "$IS_GIT" -eq 1 ]; then
  printf 'Review, then commit (this script never commits for you):\n'
  printf '  cd %s && git commit -m "chore: apply %s project rules and enforcement from template"\n' "$PROJECT_ROOT" "$VARIANT"
else
  printf 'Initialise git, re-run with --force, then commit:\n'
  printf '  cd %s && git init && ./%s/apply.sh %s --force\n' "$PROJECT_ROOT" "$TEMPLATE_NAME" "$VARIANT"
fi

if [ "$VARIANT" = "superproject" ]; then
  cat <<EOF

Superproject next steps - for each product:
  git submodule add <PRODUCT_REMOTE_URL> <product_path>
  cp -R product-template/. <product_path>/ && ( cd <product_path> && ./tools/install-git-hooks.sh )
product-template/ stays as the scaffold for every later product; keep it.
EOF
fi

printf '\nThe %s/ folder stays local and ignored. Fill in the placeholder values next - see %s/README.md.\n' "$TEMPLATE_NAME" "$TEMPLATE_NAME"
printf 'Later, ./%s/apply.sh --diff shows what changed in the template since this apply.\n' "$TEMPLATE_NAME"
exit 0
