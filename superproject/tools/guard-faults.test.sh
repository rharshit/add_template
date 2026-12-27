#!/usr/bin/env bash
#
# guard-faults.test.sh - plant each guarded fault and expect its guard to refuse it.
#
# Why: a guard is proven only by the fault it exists to stop. A hook whose own tests all pass can
# still let that fault through, when no test ever planted it: an attribution line on a merge, a
# checker that read nothing and called it verified. This builds scratch repositories from this
# project's own hooks and tools, plants one fault in each, and checks the answer: a refusal that
# names the fault, or the checker contract's "could not check". It also commits something clean
# through the same hooks first, so a refusal is the fault's and not the scratch repository's.
#
# A future guard is one more case: write a case_<name> function that calls new_repo and the
# expect_* helpers, and add <name> to CASES. A checker that must say "could not check" when it has
# nothing to read is one more line in case_empty_inputs.
#
# Never touches the real tree: every repository is under mktemp -d and removed on exit. A tool
# this project does not ship (another variant's, or an opt-in profile's) is reported as skipped.
#
# Run:  bash tools/guard-faults.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail
# A hook or caller may export these; they would point every git call below at another repository.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/guard-faults.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
skip() { printf '  skip - %s\n' "$1"; }
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

# The planted attribution lines, built from parts so this file is never read as carrying one.
TRAILER="Co-Authored""-By: Someone <someone@example.test>"
GENLINE="Generated"" with some tool"
SCISSORS='# ------------------------ >8 ------------------------'

echo "guard-faults.test.sh"

# g <git args...>: git in the current repository, with no signing from the caller's config.
g() { git -c commit.gpgsign=false -c tag.gpgsign=false "$@"; }

# new_repo <name> [<tool file>...]: a fresh repository at $SCRATCH/<name>, on branch main, holding
# this project's git hooks (untracked: no commit below records them) and the
# named files from tools/, with the hooks installed by install-git-hooks.sh. It commits one clean
# file through the hooks; when the hooks refuse that, the case cannot be judged, which is a FAIL.
# Sets REPO; returns 1 when a named tool is not shipped here or the clean commit was refused.
new_repo() {
  local name="$1" t out
  shift
  REPO="$SCRATCH/$name"
  mkdir -p "$REPO/.githooks" "$REPO/tools" || return 1
  for t in "$@"; do
    if [ ! -f "$SRC/tools/$t" ]; then
      skip "$name: $t is not shipped in this project"
      return 1
    fi
    cp -p "$SRC/tools/$t" "$REPO/tools/$t"
  done
  for t in pre-commit commit-msg; do cp -p "$SRC/.githooks/$t" "$REPO/.githooks/$t"; done
  for t in .shellcheckrc .editorconfig; do [ -f "$SRC/$t" ] && cp -p "$SRC/$t" "$REPO/$t"; done
  cp -p "$SRC/tools/install-git-hooks.sh" "$REPO/tools/"
  cd "$REPO" || return 1
  g init -q && g symbolic-ref HEAD refs/heads/main \
    && g config user.email guard@example.test && g config user.name "Guard Test" || return 1
  bash tools/install-git-hooks.sh >/dev/null 2>&1 || {
    fail "$name: install-git-hooks.sh installs the hooks"
    return 1
  }
  printf 'base\n' >base.txt
  g add base.txt
  if out="$(g commit -q -m "chore: base" 2>&1)"; then
    return 0
  fi
  fail "$name: a clean commit passes the hooks, so a refusal below is the fault's ($out)"
  return 1
}

# expect_refused <label> <words the guard prints> <command...>: the command fails, prints the
# words, and HEAD has not moved.
expect_refused() {
  local label="$1" words="$2" before out rc
  shift 2
  before="$(g rev-parse HEAD)"
  out="$("$@" 2>&1 </dev/null)"
  rc=$?
  if [ "$rc" -ne 0 ] && contains "$out" "$words" && [ "$(g rev-parse HEAD)" = "$before" ]; then
    pass "$label: refused"
  else
    fail "$label: refused, naming '$words' (exit $rc, HEAD moved: \
$([ "$(g rev-parse HEAD)" = "$before" ] && echo no || echo yes)): $(tail -3 <<<"$out")"
  fi
}

# expect_accepted <label> <command...>: the command succeeds and HEAD moves.
expect_accepted() {
  local label="$1" before out rc
  shift
  before="$(g rev-parse HEAD)"
  out="$("$@" 2>&1 </dev/null)"
  rc=$?
  if [ "$rc" -eq 0 ] && [ "$(g rev-parse HEAD)" != "$before" ]; then
    pass "$label: accepted"
  else
    fail "$label: accepted (exit $rc): $(tail -3 <<<"$out")"
  fi
}

# expect_cannot_check <label> <command...>: exit 2 and the last line VERDICT: could not check.
expect_cannot_check() {
  local label="$1" out rc
  shift
  out="$("$@" 2>&1 </dev/null)"
  rc=$?
  if [ "$rc" -eq 2 ] && [ "$(tail -n 1 <<<"$out")" = "VERDICT: could not check" ]; then
    pass "$label: could not check (exit 2)"
  else
    fail "$label: could not check, never a pass (exit $rc, last: $(tail -n 1 <<<"$out"))"
  fi
}

# stage_change: a new staged file, so the next commit has something to record.
N=0
stage_change() {
  N=$((N + 1))
  printf 'change %s\n' "$N" >"change-$N.txt"
  g add "change-$N.txt"
}

# (a) A merge subject is exempt from the format rules, never from the attribution rule.
case_merge_trailer() {
  new_repo merge-trailer || return 0
  g checkout -q -b side && stage_change && g commit -q -m "feat: side work"
  g checkout -q main && stage_change && g commit -q -m "feat: main work"
  printf "Merge branch 'side'\n\n%s\n" "$TRAILER" >"$SCRATCH/msg"
  expect_refused "merge with a co-author trailer" "no attribution lines" \
    g merge --no-ff -q -F "$SCRATCH/msg" side
  g merge --abort >/dev/null 2>&1
}

# (b) A revert subject is exempt from the format rules, never from the attribution rule.
case_revert_generated() {
  new_repo revert-generated || return 0
  stage_change
  printf 'Revert "feat: x"\n\nThis reverts an earlier commit.\n\n%s\n' "$GENLINE" >"$SCRATCH/msg"
  expect_refused "revert with a generated-with line" "no attribution lines" \
    g commit -q -F "$SCRATCH/msg"
}

# (c) Git cuts a message at its scissors line only when it edits the message (or with --verbose);
# a message given with -F keeps everything below it in history. The hook cannot tell which, so a
# trailer is refused above the line and below it, edited or not, and history never carries it.
case_fixup_scissors() {
  new_repo fixup-scissors || return 0
  stage_change
  printf 'fixup! chore: base\n\n%s\n%s\n' "$SCISSORS" "$TRAILER" >"$SCRATCH/msg"
  expect_refused "fixup with the trailer below the scissors line, -F" "no attribution lines" \
    g commit -q -F "$SCRATCH/msg"
  expect_refused "fixup with the trailer below the scissors line, edited" "no attribution lines" \
    env GIT_EDITOR=true git -c commit.gpgsign=false commit -q -e --cleanup=scissors \
    -F "$SCRATCH/msg"
  if contains "$(g log --format=%B)" "Someone"; then
    fail "fixup below the scissors: the trailer reached history"
  else
    pass "fixup below the scissors: the trailer never reached history"
  fi
  printf 'fixup! chore: base\n\n%s\n%s\n' "$TRAILER" "$SCISSORS" >"$SCRATCH/msg"
  expect_refused "fixup with the trailer above the scissors line" "no attribution lines" \
    env GIT_EDITOR=true git -c commit.gpgsign=false commit -q -e --cleanup=scissors \
    -F "$SCRATCH/msg"
}

# plain_repo <name>: a fresh repository at $SCRATCH/<name> with no commit, no hooks and nothing
# tracked: nothing for a checker to read. Sets REPO.
plain_repo() {
  REPO="$SCRATCH/$1"
  mkdir -p "$REPO/tools" && cd "$REPO" && g init -q || return 1
  [ -f "$SRC/tools/workspace-root.sh" ] && cp -p "$SRC/tools/workspace-root.sh" tools/
  return 0
}

# (d) A checker given nothing to read says "could not check", never "verified".
# checker <tool file> <args...>: run it from the case repository, if this project ships it.
checker() {
  local t="$1"
  shift
  if [ ! -f "$SRC/tools/$t" ]; then
    skip "empty input: $t is not shipped in this project"
    return 0
  fi
  cp -p "$SRC/tools/$t" "$REPO/tools/$t"
  expect_cannot_check "empty input: $(printf '%s' "$t $*" | sed 's/ *$//')" bash "tools/$t" "$@"
}
case_empty_inputs() {
  plain_repo empty-inputs || return 0
  mkdir -p .cursor/rules empty-a empty-b
  : >empty.md
  printf '# nothing but a comment\n' >comment-only.conf
  checker issue-register.sh --check empty.md
  checker check-portable-paths.sh
  checker check-rule-refs.sh --root .
  checker check-placeholders.sh
  checker check-rule-budget.sh --rules .cursor/rules
  checker check-hook-timeouts.sh .
  checker check-current-state.sh --root .
  checker compare-test-counts.sh empty-a empty-b
  checker gen-agents.sh --check
  checker check-patch.sh
  checker audit.sh --conf comment-only.conf
  checker tool-check.sh --conf comment-only.conf
  checker multiarch-check.sh --conf comment-only.conf
  checker check-gitlinks.sh
  checker check-gate-contract.sh --root empty-a
}

# (e) A gate step whose tool is missing makes the run incomplete (exit 3), and pre-commit refuses.
case_gate_missing_tool() {
  new_repo gate-missing-tool gate.sh || return 0
  printf 'lint: guard-faults-no-such-linter --check\n' >tools/gate.conf
  local out rc
  out="$(bash tools/gate.sh 2>&1 </dev/null)"
  rc=$?
  if [ "$rc" -eq 3 ] && [ "$(tail -n 1 <<<"$out")" = "VERDICT: incomplete" ]; then
    pass "gate with a missing step tool: incomplete (exit 3)"
  else
    fail "gate with a missing step tool: incomplete (exit $rc, last: $(tail -n 1 <<<"$out"))"
  fi
  stage_change
  expect_refused "pre-commit on an incomplete gate" "verification gate is incomplete" \
    g commit -q -m "chore: a change the gate cannot fully check"
}

# (f) A staged file over the size ceiling, and a tool script staged without its run bit.
case_staged_files() {
  new_repo staged-files || return 0
  head -c 200 /dev/zero | tr '\0' 'x' >big.txt
  printf '\n' >>big.txt
  g add big.txt
  expect_refused "a staged file over the size ceiling" "above the size ceiling" \
    env PRECOMMIT_MAX_BYTES=100 git -c commit.gpgsign=false commit -q -m "chore: add a big file"
  g rm -q --cached big.txt
  local run="plain-run.sh"
  printf '#!/usr/bin/env bash\necho hi\n' >"tools/$run"
  chmod 644 "tools/$run"
  g add "tools/$run"
  expect_refused "a tool script without its run bit" "run file is not executable" \
    g commit -q -m "chore: add a tool"
}

# (g) A session in a linked worktree takes its lock in the primary checkout's ledger, the one store
# every session reads; a lock taken in a private store would never meet another session's.
case_second_worktree() {
  local t out key
  for t in ledger-claims.sh workspace-root.sh; do
    if [ ! -f "$SRC/tools/$t" ]; then
      skip "second worktree: $t is not shipped in this project"
      return 0
    fi
  done
  plain_repo second-worktree || return 0
  cp -p "$SRC/tools/ledger-claims.sh" tools/
  printf 'x\n' >x.txt
  g add tools x.txt && g -c user.email=guard@example.test -c user.name="Guard Test" commit -q \
    -m "chore: base" || {
    fail "second worktree: the base commit"
    return 0
  }
  mkdir -p .cursor/ledger
  g worktree add -q -b seat "$SCRATCH/second-worktree-seat" >/dev/null 2>&1 || {
    fail "second worktree: a linked worktree is added"
    return 0
  }
  out="$(cd "$SCRATCH/second-worktree-seat" \
    && bash tools/ledger-claims.sh --take x.txt --prompt guard 2>&1 </dev/null)"
  if command -v shasum >/dev/null 2>&1; then key="$(printf 'x.txt' | shasum)"; else
    key="$(printf 'x.txt' | sha1sum)"
  fi
  key="$(cut -c1-16 <<<"$key")"
  if [ -f "$REPO/.cursor/ledger/locks/file-$key/meta" ]; then
    pass "second worktree: the lock lands in the primary checkout's ledger"
  else
    fail "second worktree: the lock lands in the primary checkout's ledger ($out)"
  fi
  if [ -e "$SCRATCH/second-worktree-seat/.cursor" ]; then
    fail "second worktree: no ledger is made in the linked worktree"
  else
    pass "second worktree: no ledger is made in the linked worktree"
  fi
}

# (i) A product of a superproject ships no lock tool: its commit is still checked against the file
# locks in the workspace root's ledger, and one another prompt holds is refused.
case_product_lock() {
  local t ws="$SCRATCH/product-lock-ws" origin="$SCRATCH/product-lock-origin" p
  for t in ledger-claims.sh workspace-root.sh; do
    if [ ! -f "$SRC/tools/$t" ]; then
      skip "product lock: $t is not shipped in this project"
      return 0
    fi
  done
  g init -q -b main "$origin" && printf 'a\n' >"$origin/a.txt" && g -C "$origin" add a.txt \
    && g -C "$origin" -c user.email=guard@example.test -c user.name="Guard Test" \
      -c core.hooksPath=/dev/null commit -q -m "chore: seed" || {
    fail "product lock: the product repository is made"
    return 0
  }
  g init -q -b main "$ws" && g -C "$ws" -c protocol.file.allow=always submodule add -q \
    "$origin" prod >/dev/null 2>&1 && g -C "$ws" -c user.email=guard@example.test \
    -c user.name="Guard Test" -c core.hooksPath=/dev/null commit -q -m "chore: add prod" || {
    fail "product lock: the workspace with its product is made"
    return 0
  }
  mkdir -p "$ws/tools" "$ws/.cursor/ledger"
  cp -p "$SRC/tools/ledger-claims.sh" "$SRC/tools/workspace-root.sh" "$ws/tools/"
  p="$ws/prod"
  mkdir -p "$p/.githooks" "$p/tools"
  for t in pre-commit commit-msg; do cp -p "$SRC/.githooks/$t" "$p/.githooks/$t"; done
  cp -p "$SRC/tools/workspace-root.sh" "$p/tools/"
  cd "$p" || return 0
  g config user.email guard@example.test && g config user.name "Guard Test" \
    && g config core.hooksPath .githooks
  bash "$ws/tools/ledger-claims.sh" --root "$ws" --take prod/a.txt --prompt other >/dev/null 2>&1 \
    || {
      fail "product lock: another prompt takes the lock"
      return 0
    }
  printf 'b\n' >b.txt
  g add b.txt
  expect_accepted "a product commit of an unlocked path" env LEDGER_PROMPT=me \
    git -c commit.gpgsign=false commit -q -m "chore: an unlocked path"
  printf 'a2\n' >a.txt
  g add a.txt
  expect_refused "a product commit under another prompt's lock" "another session's file lock" \
    env LEDGER_PROMPT=me git -c commit.gpgsign=false commit -q -m "chore: a locked path"
}

# (h) The agent command guard blocks a whole-tree command that would discard or sweep up work
# another session has not committed.
case_command_guard() {
  local guard="$SRC/.claude/hooks/command-guard.py" c json rc
  if [ ! -f "$guard" ]; then
    skip "command guard: .claude/hooks/command-guard.py is not shipped in this project"
    return 0
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    skip "command guard: python3 is not installed"
    return 0
  fi
  for c in "git stash" "git reset --hard"; do
    json="$(python3 -c 'import json,sys; print(json.dumps({"tool_name":"Bash","tool_input":{"command":sys.argv[1]}}))' "$c")"
    printf '%s' "$json" | python3 "$guard" >/dev/null 2>&1
    rc=$?
    if [ "$rc" -eq 2 ]; then pass "command guard: '$c' is blocked"; else
      fail "command guard: '$c' is blocked (exit $rc)"
    fi
  done
}

# (i) Every commit is by the person this project records, a merge included, and none is made while
# nobody is recorded.
case_git_identity() {
  new_repo git-identity || return 0
  if [ ! -f "$SRC/tools/git-identity.sh" ]; then
    skip "git identity: git-identity.sh is not shipped in this project"
    return 0
  fi
  g checkout -q -b side
  g -c core.hooksPath=/dev/null commit -q --allow-empty -m "chore: side"
  g checkout -q main
  cp -p "$SRC/tools/git-identity.sh" "$SRC/tools/workspace-root.sh" tools/
  cp -p "$SRC/.githooks/prepare-commit-msg" .githooks/
  expect_refused "a commit with no identity recorded" "no git identity" \
    git -c commit.gpgsign=false commit --allow-empty -m "chore: nobody"
  bash tools/git-identity.sh --set --ssh-key none --name "Guard Test" \
    --email guard@example.test --github-user guard >/dev/null 2>&1
  expect_accepted "a commit by the recorded person" \
    git -c commit.gpgsign=false commit --allow-empty -m "chore: the right person"
  expect_refused "a commit by --author" "Somebody Else" git -c commit.gpgsign=false commit \
    --allow-empty --author "Somebody Else <else@example.test>" -m "chore: somebody else"
  g config user.email wrong@example.test
  expect_refused "a merge by the wrong person" "corrected" \
    git -c commit.gpgsign=false merge --no-ff -m "Merge branch 'side'" side
  g merge --abort >/dev/null 2>&1
  g config user.email wrong@example.test
  expect_refused "a revert by the wrong person" "corrected" git -c commit.gpgsign=false revert --no-edit HEAD~1
}

# (j) Recording a product: with the project's real hooks and checkers, a workspace of two products
# records a finished one whatever the other is doing, from any working tree of the root, and never one
# whose own gate fails. The hook's unit tests stub these checkers; git's own hook environment is what
# breaks them, and only a real commit has it.
case_product_bumps() {
  local up="$SCRATCH/bump-up" ws="$SCRATCH/bump-ws" t p
  for t in check-gate.sh check-gitlinks.sh gate.sh; do
    if [ ! -f "$SRC/tools/$t" ]; then
      skip "product bumps: $t is not shipped in this project"
      return 0
    fi
  done
  bare() { g -c core.hooksPath=/dev/null -c protocol.file.allow=always "$@"; }
  bare init -q -b main "$up" && mkdir "$up/tools" && cp -p "$SRC/tools/gate.sh" "$up/tools/" \
    && printf '# none yet\n' >"$up/tools/gate.conf" && cp -p "$SRC/.editorconfig" "$SRC/.shellcheckrc" "$up/" \
    && bare -C "$up" add -A \
    && bare -C "$up" -c user.email=guard@example.test -c user.name="Guard Test" commit -q -m "chore: seed" \
    && bare init -q -b main "$ws" && g -C "$ws" config user.email guard@example.test \
    && g -C "$ws" config user.name "Guard Test" && mkdir "$ws/tools" "$ws/.githooks" || {
    fail "product bumps: the scratch workspace is made"
    return 0
  }
  cp -p "$SRC/tools/check-gate.sh" "$SRC/tools/check-gitlinks.sh" "$ws/tools/"
  cp -p "$SRC/.githooks/pre-commit" "$ws/.githooks/"
  for p in one two; do bare -C "$ws" submodule add -q "$up" "$p" >/dev/null 2>&1; done
  bare -C "$ws" add -A
  bare -C "$ws" commit -q -m "chore: two products"
  g -C "$ws" config core.hooksPath .githooks
  # work <product checkout> <message>: one commit there, its own hooks off
  work() {
    bare -C "$1" -c user.email=guard@example.test -c user.name="Guard Test" \
      commit -q --allow-empty -m "$2"
  }
  record() { git -c commit.gpgsign=false commit -m "$1"; }

  cd "$ws" || return 0
  work two "feat: half a phase"
  work one "feat: finished"
  g add one
  expect_accepted "recording a finished product while another is mid-phase" record "chore: bump one"

  printf '#!/usr/bin/env bash\nif then\n' >one/tools/bad.sh
  bare -C one add tools/bad.sh
  work one "chore: a broken script"
  g add one
  expect_refused "recording a product whose own gate fails" "gate FAILED" record "chore: bump one"
  bare -C one rm -q --cached tools/bad.sh
  rm one/tools/bad.sh
  work one "fix: no broken script"
  g add one
  expect_accepted "recording it once its gate passes" record "chore: bump one"

  g worktree add -q -b seat "$SCRATCH/bump-seat" >/dev/null 2>&1
  cd "$SCRATCH/bump-seat" || return 0
  cp -Rp "$ws/tools" "$ws/.githooks" .
  bare -C "$ws/two" push -q "$up" HEAD:refs/heads/seat >/dev/null 2>&1
  bare submodule update -q --init two >/dev/null 2>&1
  work two "feat: from a linked worktree"
  g add two
  expect_accepted "recording a product from a linked worktree of the root" record "chore: bump two"
}

CASES="merge_trailer revert_generated fixup_scissors empty_inputs gate_missing_tool staged_files"
CASES="$CASES second_worktree command_guard product_lock git_identity product_bumps"
for c in $CASES; do
  "case_$c"
  cd "$SCRATCH" || exit 1
done

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (guard-faults.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (guard-faults.test.sh)"
  exit 1
fi
