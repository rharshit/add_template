#!/usr/bin/env bash
#
# check-current-state.test.sh - behavioural tests for tools/check-current-state.sh.
#
# A rule that states a target can carry a dated "Current state" block saying what is true today,
# and such a block goes stale the moment a workflow file is added, renamed or removed. These cases
# pin that every workflow a block names exists under .github/workflows/, that every workflow
# present is named by some block, that a block carries a date, that a block still holding a fill
# marker is "could not check" rather than judged, and that no block at all is "could not check".
#
# Everything runs under mktemp, never in this repository.
#
# Run:  bash tools/check-current-state.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/check-current-state.sh"
# Built in two parts so the placeholder checker does not read this file as unfilled.
FILLM='<<''FILL: one of a, b>>'
MENTION='`<<''FILL: ...>>`'

PASS=0
FAILS=0
ok() { PASS=$((PASS + 1)); }
bad() {
  FAILS=$((FAILS + 1))
  echo "  FAIL - $1"
}

echo "check-current-state.test.sh"
[ -f "$TOOL" ] || {
  echo "  FAIL - tool exists: $TOOL"
  echo "check-current-state.test.sh: 0 passed, 1 failed"
  exit 1
}

W="$(mktemp -d "${TMPDIR:-/tmp}/check-current-state-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT

O=""
RC=0
# run <dir> <args>...: runs the tool installed at <dir>/tools, from <dir>.
run() {
  local d="$1"
  shift
  O="$(cd "$d" && bash tools/check-current-state.sh "$@" 2>&1)"
  RC=$?
}
last_line() { printf '%s\n' "$1" | tail -n 1; }
# expect <label> <wanted rc> <wanted verdict> <text the output must contain>...
expect() {
  local label="$1" want="$2" verdict="$3" s
  shift 3
  if [ "$RC" != "$want" ]; then
    bad "$label: rc $RC, wanted $want. Output: $O"
    return
  fi
  if [ "$(last_line "$O")" != "VERDICT: $verdict" ]; then
    bad "$label: the last line is not 'VERDICT: $verdict'. Output: $O"
    return
  fi
  for s in "$@"; do
    case "$O" in
      *"$s"*) ;;
      *)
        bad "$label: the output lacks '$s'. Output: $O"
        return
        ;;
    esac
  done
  ok
}
lacks() {
  case "$O" in
    *"$2"*) bad "$1: the output should not contain '$2'. Output: $O" ;;
    *) ok ;;
  esac
}

# project <dir> <workflow file>...: a scratch project with the tool and those workflows.
project() {
  local d="$1" w
  shift
  mkdir -p "$d/tools" "$d/.cursor/rules" "$d/.github/workflows"
  cp "$TOOL" "$d/tools/"
  for w in "$@"; do printf 'name: %s\n' "$w" >"$d/.github/workflows/$w"; done
}
# rule16 <dir> <block body>: a rule whose current-state block holds that body, then more text.
rule16() {
  printf -- '---\nalwaysApply: false\n---\n\n# Delivery\n\nIntro.\n\n%s\n\n%s\n%s\n' \
    '## Current state (as of 2026-12-18)' "$2" \
    '## The pipeline is the gate

Text after the block names later.yml, which the block does not.' >"$1/.cursor/rules/16-ci.mdc"
}

# --- 1. a dated block naming exactly the workflows present
P="$W/p1"
project "$P" ci.yml.example dependency-audit.yml
rule16 "$P" '- **Pipeline:** staged as `ci.yml.example`;
  `.github/workflows/dependency-audit.yml` runs.
- **Branch protection:** by process only.'
run "$P"
expect "1 a block naming every workflow present" 0 verified "16-ci.mdc" "2026-12-18" \
  "ci.yml.example" "dependency-audit.yml"

# --- 2. a named workflow that is not there is a finding
rule16 "$P" '- **Pipeline:** `ci.yml.example`, `dependency-audit.yml` and `release.yml.example`.'
run "$P"
expect "2 a named workflow that does not exist" 1 finding "release.yml.example"

# --- 3. a workflow present but named by no block is a finding, whatever its extension
project "$P" deploy.yml nightly.yaml staged.example
rule16 "$P" '- **Pipeline:** `ci.yml.example` and `dependency-audit.yml`.'
run "$P"
expect "3 present workflows the block does not name" 1 finding "deploy.yml" "nightly.yaml" \
  "staged.example"
rm "$P/.github/workflows/deploy.yml" "$P/.github/workflows/nightly.yaml" \
  "$P/.github/workflows/staged.example"

# --- 4. the block ends at the next heading of its level: a name after it does not count
project "$P" later.yml
rule16 "$P" '- **Pipeline:** `ci.yml.example` and `dependency-audit.yml`.

### A sub-heading stays inside the block
- also `nested.yml`'
printf 'name: n\n' >"$P/.github/workflows/nested.yml"
run "$P"
expect "4 a name after the block does not count" 1 finding "later.yml"
lacks "4b a name under a sub-heading of the block counts" "nested.yml is named by no"
rm "$P/.github/workflows/later.yml" "$P/.github/workflows/nested.yml"

# --- 5. a block with no date is a finding
printf -- '---\n---\n\n## Current state\n\n- **Pipeline:** `ci.yml.example`, `%s`.\n' \
  'dependency-audit.yml' >"$P/.cursor/rules/16-ci.mdc"
run "$P"
expect "5 an undated block" 1 finding "no date"

# --- 6. a YAML file with a path outside .github/workflows/, and a non-YAML name, are not
# workflow names; a heading is matched whatever its case
printf -- '---\n---\n\n## Current State, checked 2026-12-01\n\n%s\n' \
  'Pipeline: `ci.yml.example`, `dependency-audit.yml`; `deploy/compose.yml` and `.env.example`.' \
  >"$P/.cursor/rules/16-ci.mdc"
run "$P"
expect "6 other files named in the block" 0 verified "2026-12-01"
lacks "6b a YAML path outside the workflows folder is not a workflow" "compose.yml"

# --- 7. a fill marker: the block is not judged, and nothing reads as verified
rule16 "$P" "- **Pipeline:** $FILLM."
run "$P"
expect "7a a block still holding a fill marker" 2 "could not check" "16-ci.mdc" "fill marker"
lacks "7b the unfilled block does not make present workflows a finding" "named by no"
# The marker FORM quoted in inline code is a mention, not a marker.
rule16 "$P" "$(printf -- '- **Pipeline:** `%s`, `%s`; a marker looks like %s.' \
  ci.yml.example dependency-audit.yml "$MENTION")"
run "$P"
expect "7c the quoted marker form is not a marker" 0 verified

# --- 8. blocks in several rules: the workflows present need only be named by one of them
rule16 "$P" '- **Pipeline:** `ci.yml.example` and `dependency-audit.yml`.'
printf -- '---\n---\n\n## Current state (2026-12-18)\n\n- **Monitoring:** none yet.\n' \
  >"$P/.cursor/rules/31-ops.mdc"
run "$P"
expect "8a two blocks, one naming the workflows" 0 verified "16-ci.mdc" "31-ops.mdc"
# A finding in one block outranks an unfilled block in another.
printf -- '---\n---\n\n## Current state (2026-12-18)\n\n- %s and `gone.yml`.\n' "$FILLM" \
  >"$P/.cursor/rules/31-ops.mdc"
rule16 "$P" '- **Pipeline:** `ci.yml.example`, `dependency-audit.yml`, `gone.yml`.'
run "$P"
expect "8b a finding beside an unfilled block" 1 finding "gone.yml"
rm "$P/.cursor/rules/31-ops.mdc"

# --- 9. a heading inside a code fence is an example, not a block
printf -- '---\n---\n\n```markdown\n## Current state (2026-01-01)\n- `x.yml`\n```\n' \
  >"$P/.cursor/rules/03-docs.mdc"
rule16 "$P" '- **Pipeline:** `ci.yml.example` and `dependency-audit.yml`.'
run "$P"
expect "9 a fenced heading is not a block" 0 verified
lacks "9b the fenced example is not read" "x.yml"

# --- 10. named rule files, and could not check
run "$P" .cursor/rules/16-ci.mdc
expect "10a a named rule file" 0 verified "16-ci.mdc"
run "$P" .cursor/rules/03-docs.mdc
expect "10b a named rule file with no block" 2 "could not check" "03-docs.mdc"
run "$P" .cursor/rules/no-such.mdc
expect "10c a named rule file that does not exist" 2 "could not check" "no-such.mdc"
run "$P" --no-such-flag
expect "10d an unknown option" 2 "could not check"
P2="$W/p2"
project "$P2" ci.yml
printf -- '---\n---\n\n# A rule with no block\n' >"$P2/.cursor/rules/00-x.mdc"
run "$P2"
expect "10e no block in any rule" 2 "could not check" "no current-state block"
rm -rf "$P2/.cursor"
run "$P2"
expect "10f no rules folder" 2 "could not check"

# --- 11. no workflows folder: a block that names none is verified, one that names one is not
P3="$W/p3"
project "$P3"
rmdir "$P3/.github/workflows"
printf -- '---\n---\n\n## Current state (2026-12-18)\n\n- **Pipeline:** none.\n' \
  >"$P3/.cursor/rules/16-ci.mdc"
run "$P3"
expect "11a no pipeline and no workflows" 0 verified
printf -- '---\n---\n\n## Current state (2026-12-18)\n\n- **Pipeline:** `ci.yml`.\n' \
  >"$P3/.cursor/rules/16-ci.mdc"
run "$P3"
expect "11b a named workflow with no workflows folder" 1 finding "ci.yml"

# --- 12. a block file is read only once the awk that writes it has exited
# The block scanner prints each block's index line while it still writes that block's file. If the
# loop read the index from a pipe, a block file could be read before it exists: a false "no date".
# An awk shim first on PATH makes that window certain: called with -v pre=, it runs the real awk
# against a staging prefix, prints its output, waits, and only then moves the block files in.
REAL_AWK="$(command -v awk)"
SHIM="$W/shim"
mkdir -p "$SHIM"
cat >"$SHIM/awk" <<SH
#!/usr/bin/env bash
pre=""
args=()
for a in "\$@"; do
  case "\$a" in
    pre=*)
      pre="\${a#pre=}"
      a="pre=\$pre.staged"
      ;;
  esac
  args+=("\$a")
done
[ -n "\$pre" ] || exec "$REAL_AWK" "\$@"
"$REAL_AWK" "\${args[@]}"
rc=\$?
sleep 1
for f in "\$pre.staged".*; do
  [ -e "\$f" ] && mv "\$f" "\$pre.\${f##*.staged.}"
done
exit \$rc
SH
chmod +x "$SHIM/awk"
P4="$W/p4"
project "$P4" ci.yml
printf -- '---\n---\n\n## Current state (2026-12-18)\n\n- **Pipeline:** `ci.yml` runs.\n' \
  >"$P4/.cursor/rules/16-ci.mdc"
O="$(cd "$P4" && PATH="$SHIM:$PATH" bash tools/check-current-state.sh 2>&1)"
RC=$?
expect "12 a slow block writer still reads as dated and verified" 0 verified "dated 2026-12-18"
lacks "12 no block file is read before it exists" "No such file"

# 13: a superproject's block may speak for its products. A name written with a product's folder is held
# to that product, and a product's pipeline that runs must be named; a staged one, or a product that is
# not checked out here, is not asked for.
P5="$W/p5"
project "$P5" ci.yml
mkdir -p "$P5/web/.github/workflows" "$P5/api/.github/workflows" "$P5/away"
printf 'on: push\n' >"$P5/web/.github/workflows/deploy.yml"
printf 'on: push\n' >"$P5/api/.github/workflows/ci.yml.example"
printf '[submodule "web"]\n\tpath = web\n[submodule "api"]\n\tpath = api\n[submodule "away"]\n\tpath = away\n' >"$P5/.gitmodules"
state() { # state <text>: rule 16 with one dated block holding it; runs the checker
  printf -- '---\n---\n\n## Current state (2026-12-18)\n\n- **Pipeline:** `ci.yml` runs%s\n' "$1" >"$P5/.cursor/rules/16-ci.mdc"
  O="$(cd "$P5" && bash tools/check-current-state.sh 2>&1)"
  RC=$?
}
state ', and `web/.github/workflows/deploy.yml` in web.'
expect "13 a product's workflow, named with its folder, is found there" 0 verified "web/.github/workflows/deploy.yml"
state ', and `web/.github/workflows/gone.yml` in web, `web/.github/workflows/deploy.yml` too.'
expect "13 one that is not there is a finding" 1 finding "names web/.github/workflows/gone.yml, which is not there"
state '.'
expect "13 a product's running workflow that no block names is a finding" 1 finding "web/.github/workflows/deploy.yml is named by no"
lacks "13 a product's staged example is not asked for" "api/.github"
state ', `web/.github/workflows/deploy.yml` in web and `away/.github/workflows/x.yml` in away.'
expect "13 a product that is not checked out is not judged" 0 verified "away is not checked out here"
state ', `web/.github/workflows/deploy.yml` in web and `wbe/.github/workflows/ci.yml` in api.'
expect "13 a name that is no product is a finding" 1 finding "wbe is no product here"

echo "check-current-state.test.sh: $PASS passed, $FAILS failed"
[ "$FAILS" -eq 0 ]
