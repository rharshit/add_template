# Known issues

The living register of **cross-product** defects and risks that are **not yet fixed**: the
contract between products, the shared trust and security model, the transport of the
cross-product channel, and anything spanning more than one product or the superproject itself.

Defects internal to a single product live in **that product's** `issues.md`, even when the impact
is felt across the wire - the register follows the cause and the remedy, not the symptom.

This is **not a changelog and not a history**. A fixed issue is **marked `State: fixed` in
place**, with the resolving change and the test that now covers it as evidence, and **removed only
after explicit user confirmation**, or under a standing grant in rule 01. Removal leaves a one-line
record in `issues-removed.md`, beside this file (created at the first removal): id, title, and the
commit the entry is recoverable from. The full discipline is in
[`05-issues-tracking.mdc`](.cursor/rules/05-issues-tracking.mdc).

Planned work belongs in [`TODO.md`](TODO.md), not here. Accepted architectural limits belong in
[`ARCHITECTURE.md`](ARCHITECTURE.md) under `## Caveats and known limits`.

ID prefix for this register: `X-NN`. IDs are stable and are **never renumbered** when an entry is
added or removed. An issue that migrates up from a product keeps its provenance at the end
of its title: `X-NN - <title> (was <old-id>)`.

Each entry here also carries a **`Products:`** field naming which products it spans. A bare
`ARCHITECTURE.md:N` citation here means the workspace root's file; a product's is written with its
folder, as `<product>/ARCHITECTURE.md:N`.

Entries are ordered by **severity descending**, then **ID ascending** within a severity. Above
roughly 8 open entries, group them under `## Critical` / `## High` / `## Medium` / `## Low` bands, demote entries
to `###`, and add a `Contents:` anchor list at the top of the file.

## Open issues

None are currently tracked. When the first issue is added, replace this line with the entry, and
replace the placeholder row in the summary table.

The entry format, for reference:

```markdown
## X-01 - <one-line title>

**Severity:** critical | high | medium | low
**Status:** confirmed | confirmed-with-adjustment, plus reachability (latent, not-yet-reachable)
**State:** open | fixed - the first word is the only machine-read lifecycle
**Products:** `<product>`, `<product>`

**What it is.** A precise, self-contained description of the defect or risk. A reader who has
never seen the code should understand the failure mode.

**Evidence.** `Symbol.name` (`path/to/file.ext:44-58`); how it was reproduced, and where.

**Solution options.**
1. <Best option.> <Its trade-offs.> Recommended.
2. <Alternative.> <Why it is worse.>
```

When no fix has been found or investigated, do **not** leave the section blank or omit it. State
it explicitly: `**Solution options.** none yet - needs investigation`.

## Severity

| Severity | Means |
|----------|-------|
| `critical` | Data loss, security breach, or total unavailability; reachable now |
| `high` | Incorrect behavior on a main path, or a security or concurrency hazard with a plausible trigger |
| `medium` | Incorrect or fragile behavior on a secondary path, or a hazard needing an unlikely trigger |
| `low` | Cosmetic, hygiene, or a risk with negligible blast radius |

## Summary

| ID | Title | Severity | Fix locus |
|----|-------|----------|-----------|
| - | - | - | - |

## Used ids

Ids at or below `<<FILL: X-N, the highest id ever issued; X-0 at start>>` have been used and are
never reused, even after their entry is removed. The next entry takes the number after it; raise this
line in the same change that adds the entry.
