#!/usr/bin/env bash
#
# multiarch-check.test.sh - behavioural tests for tools/multiarch-check.sh.
#
# Run:  bash tools/multiarch-check.test.sh   (exits 0 on pass, 1 on fail)

set -uo pipefail
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$HERE/multiarch-check.sh"

FAILS=0
pass() { printf '  ok   - %s\n' "$1"; }
fail() {
  printf '  FAIL - %s\n' "$1"
  FAILS=$((FAILS + 1))
}
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac }

W="$(mktemp -d "${TMPDIR:-/tmp}/multiarch-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t.test

R="$W/repo"
mkdir -p "$R"
git -c core.hooksPath=/dev/null init -q -b main "$R"
CONF="$W/multiarch.conf"
run() {
  OUT="$(cd "$R" && bash "$TOOL" --conf "$CONF" "$@" 2>&1)"
  RC=$?
}
last() { printf '%s\n' "$OUT" | tail -1; }
reset() { rm -rf "$R/scripts" "$R/tools" "$R/.github" "$R/Dockerfile" "$R/docker-compose.yml" "$R/Makefile" "$R/sub"; }

echo "multiarch-check.test.sh"

[ -f "$TOOL" ] && pass "tool exists" || {
  fail "tool exists"
  echo "FAIL: 1"
  exit 1
}

printf 'target linux/amd64\ntarget linux/arm64\n' >"$CONF"

# Clean tree: a buildx build with --platform naming both targets.
mkdir -p "$R/scripts"
cat >"$R/scripts/build.sh" <<'S'
#!/bin/sh
docker buildx build --platform linux/amd64,linux/arm64 -t img .
S
run
[ "$RC" -eq 0 ] && pass "clean tree: exit 0" || fail "clean tree: exit 0 (rc=$RC out=$OUT)"
[ "$(last)" = "VERDICT: verified" ] && pass "clean tree: verdict verified" || fail "clean tree verdict ($(last))"

# (a) compose platform: key
printf 'services:\n  app:\n    image: x\n    platform: linux/amd64\n' >"$R/docker-compose.yml"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "docker-compose.yml" && contains "$OUT" "platform"; } \
  && pass "compose platform pin: finding" || fail "compose platform pin (rc=$RC out=$OUT)"
[ "$(last)" = "VERDICT: finding" ] && pass "finding: verdict line" || fail "finding verdict ($(last))"
printf 'services:\n  app:\n    image: x\n' >"$R/docker-compose.yml"
run
[ "$RC" -eq 0 ] && pass "compose without pin: ok" || fail "compose without pin (rc=$RC out=$OUT)"
rm -f "$R/docker-compose.yml"

# (b) plain docker build in script, workflow, Makefile
printf '#!/bin/sh\ndocker build -t img .\n' >"$R/scripts/bad.sh"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "scripts/bad.sh"; } && pass "docker build in script: finding" || fail "docker build in script (rc=$RC out=$OUT)"
rm "$R/scripts/bad.sh"
mkdir -p "$R/.github/workflows"
printf 'jobs:\n  b:\n    steps:\n      - run: docker build -t img .\n' >"$R/.github/workflows/ci.yml"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "ci.yml"; } && pass "docker build in workflow: finding" || fail "docker build in workflow (rc=$RC out=$OUT)"
rm -rf "$R/.github"
printf 'img:\n\tdocker build -t img .\n' >"$R/Makefile"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "Makefile"; } && pass "docker build in Makefile: finding" || fail "docker build in Makefile (rc=$RC out=$OUT)"
rm "$R/Makefile"

# (c) buildx build without --platform, including a continuation line that carries it
printf '#!/bin/sh\ndocker buildx build -t img .\n' >"$R/scripts/nop.sh"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "nop.sh" && contains "$OUT" "--platform"; } && pass "buildx without --platform: finding" || fail "buildx without --platform (rc=$RC out=$OUT)"
printf '#!/bin/sh\ndocker buildx build \\\n  --platform linux/amd64,linux/arm64 \\\n  -t img .\n' >"$R/scripts/nop.sh"
run
[ "$RC" -eq 0 ] && pass "buildx with --platform on a continuation line: ok" || fail "continuation line (rc=$RC out=$OUT)"
rm "$R/scripts/nop.sh"

# A "# multi-arch-exempt: <reason>" marker on the build line (rule 26: a local image that is
# never pushed) is reported with its reason, not a finding; a marker with no reason is a finding.
printf '#!/bin/sh\ndocker build -t lo . # multi-arch-exempt: local test image, never pushed\n' \
  >"$R/scripts/local.sh"
run
{ [ "$RC" -eq 0 ] && contains "$OUT" "scripts/local.sh:2" && contains "$OUT" "exempt" \
  && contains "$OUT" "local test image, never pushed" && ! contains "$OUT" "FINDING"; } \
  && pass "exempt docker build: reported with its reason, not a finding" \
  || fail "exempt docker build: reported with its reason, not a finding (rc=$RC out=$OUT)"
printf '#!/bin/sh\ndocker buildx build \\\n  -t lo . # multi-arch-exempt: loaded locally only\n' \
  >"$R/scripts/local.sh"
run
{ [ "$RC" -eq 0 ] && contains "$OUT" "scripts/local.sh:2" \
  && contains "$OUT" "loaded locally only"; } \
  && pass "exempt buildx without --platform, marker on a continuation line: ok" \
  || fail "exempt buildx, marker on a continuation line (rc=$RC out=$OUT)"
printf '#!/bin/sh\ndocker build -t local-img . # multi-arch-exempt:\n' >"$R/scripts/local.sh"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "scripts/local.sh:2" && contains "$OUT" "multi-arch-exempt" \
  && contains "$OUT" "reason"; } \
  && pass "exempt marker with an empty reason: finding" \
  || fail "exempt marker with an empty reason: finding (rc=$RC out=$OUT)"
printf '#!/bin/sh\ndocker build -t local-img . # multi-arch-exempt:   \n' >"$R/scripts/local.sh"
run
[ "$RC" -eq 1 ] && pass "exempt marker with a blank reason: finding" \
  || fail "exempt marker with a blank reason: finding (rc=$RC out=$OUT)"
printf '#!/bin/sh\n# multi-arch-exempt: local only\ndocker build -t lo .\n' >"$R/scripts/local.sh"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "scripts/local.sh:3"; } \
  && pass "marker on another line does not exempt the build line" \
  || fail "marker on another line does not exempt the build line (rc=$RC out=$OUT)"
printf '#!/bin/sh\ndocker buildx build --platform linux/amd64,linux/arm64 . #multi-arch-exempt:\n' \
  >"$R/scripts/local.sh"
run
[ "$RC" -eq 1 ] && pass "empty marker on a multi-platform build line: finding" \
  || fail "empty marker on a multi-platform build line: finding (rc=$RC out=$OUT)"
rm "$R/scripts/local.sh"

# (d) a target named in no scanned file
printf 'target linux/amd64\ntarget linux/arm64\ntarget linux/riscv64\n' >"$CONF"
run
{ [ "$RC" -eq 1 ] && contains "$OUT" "linux/riscv64"; } && pass "unnamed target: finding" || fail "unnamed target (rc=$RC out=$OUT)"
printf 'GOOS=linux GOARCH=riscv64 go build -o dist/tool-linux-riscv64\n' >"$R/Makefile"
run
[ "$RC" -eq 0 ] && pass "target in os-arch spelling: ok" || fail "os-arch spelling (rc=$RC out=$OUT)"
rm "$R/Makefile"
printf 'gap linux/riscv64 no hosted runner yet\n' >>"$CONF"
run
{ [ "$RC" -eq 0 ] && contains "$OUT" "no hosted runner yet"; } && pass "gap: exempt, reason printed" || fail "gap exemption (rc=$RC out=$OUT)"

# Scan exclusions: node_modules and a name in a comment-free skipped dir do not count.
printf 'target linux/amd64\ntarget linux/arm64\ntarget linux/s390x\n' >"$CONF"
mkdir -p "$R/node_modules/p" "$R/sub"
printf 'linux/s390x\n' >"$R/node_modules/p/Dockerfile"
run
[ "$RC" -eq 1 ] && pass "node_modules is skipped" || fail "node_modules skipped (rc=$RC out=$OUT)"
printf 'FROM scratch\n# linux/s390x\n' >"$R/sub/Dockerfile.prod"
run
[ "$RC" -eq 0 ] && pass "nested Dockerfile.* scanned" || fail "nested Dockerfile scanned (rc=$RC out=$OUT)"
rm -rf "$R/node_modules" "$R/sub"

# The tool's own files are not scanned (they mention docker build in their text).
mkdir -p "$R/tools"
printf '# docker build -t x .\n' >"$R/tools/multiarch-check.sh"
printf 'target linux/amd64\ntarget linux/arm64\n' >"$CONF"
run
[ "$RC" -eq 0 ] && pass "multiarch-check* files excluded from the scan" || fail "self exclusion (rc=$RC out=$OUT)"
reset

# Conf: missing, no target, comments ignored.
OUT="$(cd "$R" && bash "$TOOL" --conf "$W/none.conf" 2>&1)"
RC=$?
{ [ "$RC" -eq 2 ] && [ "$(last)" = "VERDICT: could not check" ]; } && pass "missing conf: exit 2" || fail "missing conf (rc=$RC out=$OUT)"
printf '# target linux/amd64\n\n' >"$CONF"
run
[ "$RC" -eq 2 ] && pass "no target in conf: exit 2" || fail "no target (rc=$RC out=$OUT)"

# Usage errors.
run --bogus
[ "$RC" -eq 2 ] && pass "unknown option: exit 2" || fail "unknown option (rc=$RC)"
mkdir "$W/plain"
OUT="$(cd "$W/plain" && bash "$TOOL" --conf "$CONF" 2>&1)"
RC=$?
[ "$RC" -eq 2 ] && pass "not a repo: exit 2" || fail "not a repo (rc=$RC)"
OUT="$(bash "$TOOL" --help 2>&1)"
RC=$?
{ [ "$RC" -eq 0 ] && contains "$OUT" "Usage"; } && pass "--help: exit 0" || fail "--help (rc=$RC)"

# The shipped default conf is valid.
OUT="$(cd "$R" && bash "$TOOL" --conf "$HERE/multiarch.conf" 2>&1)"
RC=$?
[ "$RC" -ne 2 ] && pass "shipped multiarch.conf parses (has targets)" || fail "shipped conf (rc=$RC out=$OUT)"

echo ""
if [ "$FAILS" -eq 0 ]; then
  echo "PASS (multiarch-check.test.sh)"
  exit 0
else
  echo "FAIL: $FAILS check(s) (multiarch-check.test.sh)"
  exit 1
fi
