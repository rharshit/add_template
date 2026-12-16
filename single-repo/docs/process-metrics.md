# Process metrics

Four numbers that say whether the way this project works is getting faster or safer, measured from
git and the per-prompt ledger (rule 02) rather than from anyone's memory. They describe the
process, never a person: no metric here is reported per author, and none is a target to hit
(a target turns a measure into something to game). Read the trend over several weeks, not one
value.

In a superproject, run each recipe inside each product's repository; the root's own history holds
only pointer bumps and workspace meta.

## The four metrics

| Metric | Question | Source | Better is |
|--------|----------|--------|-----------|
| **Lead time** | How long from the first commit of a change to that change on the default branch? | git | Shorter |
| **Change-failure rate** | What share of landed changes needed a revert or a follow-up fix? | git | Lower |
| **Red-to-green time** | How long from a failing test commit to the commit that makes it pass? | git | Shorter, and steady |
| **Test-run cost** | What does one gate run and one full-suite run cost in wall time and memory? | ledger | Flat or falling as the suite grows |

## Conventions the recipes rely on

These are already rules; the metrics only read what they leave behind.

- **One task per commit, Conventional Commits** (rules 06 and 07): `test:` for the failing test,
  `feat:` or `fix:` for the change that makes it pass.
- **A fix for a change that already landed names it**: its body carries a line
  `Fixes-change: <short sha>`, or it is a `git revert` (whose body says `This reverts commit`).
- **A batch run is recorded in the ledger**: the task output of every guard-pack and full-suite run
  carries its wall time, peak memory and test count (see "Test-run cost").

## Lead time

For a change merged with a merge commit, the lead time is the merge's commit time minus the
earliest author time among the commits it brought in:

```bash
git log --first-parent --merges --format='%H %ct' main | while read -r m t; do
  first="$(git log --format=%at "$m^1..$m^2" | sort -n | head -n 1)"
  [ -n "$first" ] && printf '%s %d\n' "${m:0:9}" $(( (t - first) / 3600 ))
done   # prints: <merge> <lead time in hours>
```

For a change that lands by fast-forward, take the first and last sha of the phase from the
ledger's commit list and subtract their commit times:

```bash
lead_hours() { # <first-sha> <landed-sha>
  echo $(( ($(git show -s --format=%ct "$2") - $(git show -s --format=%at "$1")) / 3600 ))
}
lead_hours <first-sha> <landed-sha>
```

Report the median and the 90th percentile per month; a mean hides the one change that waited a
week.

## Change-failure rate

Count the changes that landed, and the ones that were reverted or fixed afterwards, over the same
window:

```bash
since=2026-01-01
landed="$(git log --since="$since" --no-merges --format=%s main | grep -cE '^(feat|fix)(\(|:|!)')"
failed="$(git log --since="$since" --no-merges --format=%B main \
  | grep -cE '^(Fixes-change: [0-9a-f]{7,}|This reverts commit [0-9a-f]{7,})')"
echo "change-failure rate: $failed / $landed"
```

A failed change counts once however many fixes it took. When the same sha appears in several
`Fixes-change:` lines, count the distinct shas (`grep -oE '[0-9a-f]{7,}' | sort -u | wc -l`).

## Red-to-green time

Strict TDD (rule 04) leaves a `test:` commit followed by the commit that makes it pass. The time
between them is how long a red test stays red:

```bash
git log --reverse --no-merges --format='%ct %h %s' main | awk '
  { scope = ""; if (match($3, /\([^)]*\)/)) scope = substr($3, RSTART, RLENGTH) }
  $3 ~ /^test(\(|:)/ { red[scope] = $1; sha[scope] = $2; next }
  $3 ~ /^(feat|fix)(\(|:|!)/ && (scope in red) {
    printf "%s %s %d\n", sha[scope], $2, ($1 - red[scope]) / 60; delete red[scope] }'
# prints: <test sha> <green sha> <minutes red>, pairing a test with the next change of its scope
```

A long red-to-green time points at a task cut too large (rule 07 asks for the smallest task); a
green commit with no `test:` before it is a TDD gap worth reading, not a metric to average.

## Test-run cost

Each batch run of the guard pack and the full suite (rule 04, "Test scope") records, in its ledger
task output:

```text
run: full-suite | sha: <sha> | wall: <seconds> s | peak-rss: <MB> MB | tests: <count> | result: pass
```

Measure it with `/usr/bin/time` around the gate command: `/usr/bin/time -l` on macOS or
`/usr/bin/time -v` on Linux. The ledger is never committed (rule 02), so
copy the lines out when the prompt completes, into the place this project keeps its metrics, and
name that place in this section.

Watch two ratios, not the raw number: wall time per hundred tests, and wall time of the guard pack
against the full suite. A guard pack that creeps towards the full suite's cost has stopped being a
quick check.

## Reading them together

- Lead time falls while change-failure rate rises: changes are landing before they are ready.
- Red-to-green time rises while lead time is flat: tasks are getting larger, or the tests slower.
- Test-run cost rises faster than the test count: a slow fixture or a leaked resource; profile it
  (rule 18) before adding hardware.

Review the four numbers at each release (see [`release-readiness.md`](release-readiness.md)) and
record any change of practice they lead to in [`decisions.md`](decisions.md).
