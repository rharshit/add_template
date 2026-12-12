#!/usr/bin/env bash
#
# apply.sh - apply this template's rules and enforcement into the project that contains it.
#
# Intended flow (see README.md):
#   1. Copy this whole `template/` folder into your new project:  cp -R template <new-project>/
#   2. From inside it, run:  cd <new-project>/template && ./apply.sh single-repo   (or superproject)
#
# It resolves the target project as the PARENT of its own directory, copies the chosen variant's
# files into that project, makes sure the project ignores `template/` so the template never lands in
# the project's git history, installs the git hooks, best-effort installs the external plugin(s),
# then STAGES the applied files and prints the exact commit command - it never commits for you.
#
# Portable bash (macOS bash 3.2 and typical Linux). No dependencies beyond git and coreutils.
#
# Usage:  ./apply.sh <single-repo|superproject> [--force]
#   --force   overwrite an existing rule set (a project that already has .cursor/rules/)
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
CLAUDE_CLI="${CLAUDE_CLI:-claude}"

VARIANT=""
FORCE=0

usage() {
  cat <<EOF
Usage: ./apply.sh <single-repo|superproject> [--force]

Applies the template's rules and enforcement into the project that contains this template/ folder
($PROJECT_ROOT).

  single-repo    one repository, one project
  superproject   one repository tracking several products as git submodules
  --force        overwrite an existing rule set (project already has .cursor/rules/)
EOF
}

die() { printf 'apply.sh: %s\n\n' "$1" >&2; usage >&2; exit "${2:-2}"; }

# ---- parse arguments (variant is positional; --force may appear anywhere) ----
for arg in "$@"; do
  case "$arg" in
    -h|--help) usage; exit 0 ;;
    --force)   FORCE=1 ;;
    single-repo|superproject)
      [ -z "$VARIANT" ] || die "variant given twice: '$VARIANT' and '$arg'"
      VARIANT="$arg" ;;
    -*)  die "unknown option: $arg" ;;
    *)   die "unknown argument: $arg" ;;
  esac
done

[ -n "$VARIANT" ] || die "no variant given"

VARIANT_DIR="$SCRIPT_DIR/$VARIANT"
[ -d "$VARIANT_DIR" ] || die "variant directory not found: $VARIANT_DIR (is this the copied-in template/?)"

# ---- safety: never silently clobber an existing rule set ----
if [ -d "$PROJECT_ROOT/.cursor/rules" ] && [ "$FORCE" -ne 1 ]; then
  die "$PROJECT_ROOT already has .cursor/rules/ - refusing to overwrite. Re-run with --force to replace it." 3
fi

printf 'Applying "%s" template into: %s\n\n' "$VARIANT" "$PROJECT_ROOT"

# ---- 1. copy variant contents (dotfiles included) into the project root ----
printf '1. Copying %s files...\n' "$VARIANT"
cp -R "$VARIANT_DIR/." "$PROJECT_ROOT/" || die "copy failed" 1
printf '   done.\n'

# ---- 2. ensure the project ignores this template folder ----
printf '2. Ensuring %s/ is gitignored...\n' "$TEMPLATE_NAME"
GITIGNORE="$PROJECT_ROOT/.gitignore"
touch "$GITIGNORE"
if grep -qxF "$TEMPLATE_NAME/" "$GITIGNORE"; then
  printf '   %s/ already ignored.\n' "$TEMPLATE_NAME"
else
  # keep a blank-line separator only when the file is non-empty and lacks a trailing blank line
  [ -s "$GITIGNORE" ] && printf '\n' >> "$GITIGNORE"
  printf '# Reusable project-starter template (local only; applied by %s/apply.sh, never committed)\n%s/\n' \
    "$TEMPLATE_NAME" "$TEMPLATE_NAME" >> "$GITIGNORE"
  printf '   added %s/ to .gitignore.\n' "$TEMPLATE_NAME"
fi

# ---- 3. install git hooks (needs a git repo) ----
printf '3. Installing git hooks...\n'
IS_GIT=0
if git -C "$PROJECT_ROOT" rev-parse --git-dir >/dev/null 2>&1; then
  IS_GIT=1
  if [ -f "$PROJECT_ROOT/tools/install-git-hooks.sh" ]; then
    # Invoke via bash: a freshly copied file may not carry the executable bit.
    ( cd "$PROJECT_ROOT" && bash ./tools/install-git-hooks.sh ) | sed 's/^/   /' || printf '   (hook install reported a problem; continuing)\n'
  else
    printf '   tools/install-git-hooks.sh not found; skipping.\n'
  fi
else
  printf '   not a git repository yet. Run this first, then re-run with --force:\n'
  printf '     cd %s && git init\n' "$PROJECT_ROOT"
fi

# ---- 4. best-effort external plugin install (declarative config always ships in settings.json) ----
printf '4. External plugins...\n'
if command -v "$CLAUDE_CLI" >/dev/null 2>&1; then
  "$CLAUDE_CLI" plugin marketplace add anthropics/claude-plugins-official >/dev/null 2>&1 || true
  if "$CLAUDE_CLI" plugin install superpowers@claude-plugins-official >/dev/null 2>&1; then
    printf '   installed superpowers via %s.\n' "$CLAUDE_CLI"
  else
    printf '   could not auto-install; the enabledPlugins block in .claude/settings.json will prompt on open.\n'
  fi
else
  printf '   claude CLI not found; the enabledPlugins block in .claude/settings.json will prompt to install superpowers on open.\n'
fi

# ---- 5. stage applied files; never commit ----
printf '5. Git status...\n'
if [ "$IS_GIT" -eq 1 ]; then
  # Stage by explicit path: exactly the files this run copied, plus .gitignore. Never stage the
  # whole tree, which would sweep the project's own untracked files into the commit.
  ( cd "$VARIANT_DIR" && find . -type f ) | sed 's|^\./||' | while IFS= read -r rel; do
    git -C "$PROJECT_ROOT" add -- "$rel" >/dev/null 2>&1 || true
  done
  git -C "$PROJECT_ROOT" add -- .gitignore >/dev/null 2>&1 || true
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
product-template/ stays as the scaffold for the next product; delete it once you will not add more.
EOF
fi

printf '\nThe %s/ folder stays local and ignored. Fill in the placeholder values next - see %s/README.md.\n' "$TEMPLATE_NAME" "$TEMPLATE_NAME"
exit 0
