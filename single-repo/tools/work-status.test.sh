#!/usr/bin/env bash
#
# work-status.test.sh - behavioural tests for tools/work-status.sh.
#
# work-status.sh makes "every worker's state is readable from outside" (rule 08) a command: the
# prompt registry and its lock holders, the last commit per local branch, and the newest report.
# It must find the ledger at the workspace root from a linked worktree, print instants in UTC,
# put the newest branch first, and never write anything.
#
# Run:  bash tools/work-status.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail

# Run from inside a git hook, git exports GIT_DIR and GIT_INDEX_FILE; they would point the setup
# commands below at the outer repository.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_PREFIX GIT_OBJECT_DIRECTORY

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/work-status.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }
rc_is() { if [ "$RC" -eq "$2" ]; then pass "$1"; else fail "$1 (rc=$RC out=$OUT)"; fi; }
has() { if contains "$OUT" "$2"; then pass "$1"; else fail "$1 (no '$2' in: $OUT)"; fi; }
last_line_is() {
  local last
  last="$(tail -n 1 <<<"$OUT")"
  if [ "$last" = "$2" ]; then pass "$1"; else fail "$1 (last: $last)"; fi
}

echo "work-status.test.sh"

if [ ! -f "$TOOL" ]; then
  fail "the tool exists at tools/work-status.sh"
  echo "FAIL: $FAILS check(s) (work-status.test.sh)"
  exit 1
fi
pass "the tool exists"

W="$(mktemp -d "${TMPDIR:-/tmp}/work-status-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
W="$(cd "$W" && pwd -P)"

g() {
  env -u GIT_DIR -u GIT_INDEX_FILE git -c user.name=t -c user.email=t@example.com \
    -c init.defaultBranch=main -c core.hooksPath=/dev/null "$@"
}
ws() { # <dir> [args...]: run the tool from <dir>
  local d="$1"
  shift
  OUT="$(cd "$d" && bash "$TOOL" "$@" 2>&1)"
  RC=$?
}
# snapshot <dir>: every path under <dir> with a checksum of each file, to prove nothing changed.
snapshot() {
  (cd "$1" && find . -print | LC_ALL=C sort | while IFS= read -r p; do
    if [ -f "$p" ]; then printf '%s %s\n' "$p" "$(cksum <"$p")"; else printf '%s\n' "$p"; fi
  done)
}

ws "$W" -h
rc_is "-h exits 0" 0
ws "$W" --bogus
rc_is "an unknown option: exit 2" 2

mkdir "$W/plain"
OUT="$(cd "$W/plain" && GIT_CEILING_DIRECTORIES="$W" bash "$TOOL" 2>&1)"
RC=$?
rc_is "not in a repository: exit 2" 2
last_line_is "not in a repository: could not check" "VERDICT: could not check"

# A repository with branches but no ledger yet.
R="$W/repo"
g init -q "$R"
GIT_COMMITTER_DATE="2026-01-02T03:04:05+05:30" GIT_AUTHOR_DATE="2026-01-02T03:04:05+05:30" \
  g -C "$R" commit -q --allow-empty -m "first on main"
g -C "$R" branch seat/a
g -C "$R" checkout -q seat/a
GIT_COMMITTER_DATE="2026-03-04T10:00:00Z" GIT_AUTHOR_DATE="2026-03-04T10:00:00Z" \
  g -C "$R" commit -q --allow-empty -m "newer on seat a"
g -C "$R" checkout -q main
MAIN_SHA="$(g -C "$R" rev-parse --short main)"
SEAT_SHA="$(g -C "$R" rev-parse --short seat/a)"

BEFORE="$(snapshot "$R")"
ws "$R"
rc_is "no ledger yet: exit 0" 0
last_line_is "no ledger yet: verified" "VERDICT: verified"
has "no ledger: prompts say none" "prompts: none"
has "no ledger: locks say none" "locks: none"
has "no ledger: report says none" "report: none"
has "main's last commit as a UTC instant" "$MAIN_SHA 2026-01-01T21:34:05Z main first on main"
has "seat/a's last commit" "$SEAT_SHA 2026-03-04T10:00:00Z seat/a newer on seat a"
first="$(grep -n ' seat/a ' <<<"$OUT" | head -n 1 | cut -d: -f1)"
second="$(grep -n ' main ' <<<"$OUT" | head -n 1 | cut -d: -f1)"
if [ -n "$first" ] && [ -n "$second" ] && [ "$first" -lt "$second" ]; then
  pass "the newest branch comes first"
else fail "the newest branch comes first ($OUT)"; fi
[ "$BEFORE" = "$(snapshot "$R")" ] && pass "no ledger: nothing written (no ledger created)" \
  || fail "no ledger: nothing written (no ledger created)"

# A ledger with two prompts, a file lock, a commit lock and two reports.
L="$R/.cursor/ledger"
mkdir -p "$L/locks/file-0123456789abcdef" "$L/locks/commit" "$L/alpha-1a2b/outputs" \
  "$L/beta-3c4d/outputs"
cat >"$L/prompts.md" <<'EOF'
# Active prompt ledgers

## Prompts

- [alpha-1a2b] status: active - build the alpha thing
    owner: session-one
    started: an hour ago
    scope: src/alpha/
- [beta-3c4d] status: blocked - wait on beta
    owner: session-two
    scope: docs/beta.md
EOF
printf 'path: src/alpha/a.sh\nprompt: alpha-1a2b\nstate: editing\nheartbeat: 0\n' \
  >"$L/locks/file-0123456789abcdef/meta"
printf 'lock: commit\nprompt: beta-3c4d\nheartbeat: 86400\n' >"$L/locks/commit/meta"
printf 'old\n' >"$L/alpha-1a2b/outputs/T1.md"
printf 'new\n' >"$L/beta-3c4d/outputs/T7.md"
touch -t 202601010000 "$L/alpha-1a2b/outputs/T1.md"
touch -t 202602020000 "$L/beta-3c4d/outputs/T7.md"

BEFORE="$(snapshot "$R")"
ws "$R"
rc_is "with a ledger: exit 0" 0
last_line_is "with a ledger: verified" "VERDICT: verified"
has "the first prompt and its owner" "[alpha-1a2b] status: active - build the alpha thing"
has "the first prompt's owner" "owner: session-one"
has "the second prompt and its owner" "[beta-3c4d] status: blocked - wait on beta"
has "the second prompt's owner" "owner: session-two"
has "the file lock, its holder and path" \
  "file-0123456789abcdef prompt: alpha-1a2b path: src/alpha/a.sh"
has "a heartbeat as a UTC instant" "heartbeat: 1970-01-01T00:00:00Z"
has "the commit lock and its holder" "commit prompt: beta-3c4d"
has "the commit lock's heartbeat" "heartbeat: 1970-01-02T00:00:00Z"
has "the newest report" ".cursor/ledger/beta-3c4d/outputs/T7.md"
contains "$OUT" "alpha-1a2b/outputs/T1.md" && fail "an older report is not the newest ($OUT)" \
  || pass "an older report is not the newest"
[ "$BEFORE" = "$(snapshot "$R")" ] && pass "with a ledger: nothing written" \
  || fail "with a ledger: nothing written"

# From a linked worktree the ledger is still the workspace root's.
g -C "$R" worktree add -q -b seat/b "$W/repo-seat" >/dev/null 2>&1
ws "$W/repo-seat"
rc_is "from a linked worktree: exit 0" 0
has "from a linked worktree: the root's prompts" "[alpha-1a2b]"
has "from a linked worktree: the shared branches" "seat/b"
[ ! -e "$W/repo-seat/.cursor" ] && pass "from a linked worktree: nothing written there" \
  || fail "from a linked worktree: nothing written there"

if [ "$FAILS" -eq 0 ]; then
  echo "PASS (work-status.test.sh)"
  exit 0
fi
echo "FAIL: $FAILS check(s) (work-status.test.sh)"
exit 1
