# Spec pack

Audit checklist for spec drift: does the behaviour spec still say what the code and tests do?

## When a project names this pack

A project names this pack in its `CODE_STYLE.md` when it keeps a behaviour specification under
`docs/spec/` (rule 25). The generic code reviewer reads it when a diff changes anything a user can
observe, to confirm the spec entry, both sides of the code and their tests moved in one change
set. A periodic audit reads it to compare the whole spec with the code. It reports drift and
unproven claims; it never invents behaviour, and a behaviour the code expresses unclearly is
recorded as an uncertainty for the owner, not guessed. Read-only: fixes are separate tasks.

## Diagnostic commands

```bash
ls docs/spec
git diff --name-only -- docs/spec
grep -n "^## Bindings" -r docs/spec
git log -1 --format=%H
# every bound path must exist: extract the Bindings tables, then test each path
```

The project's real checker for bindings lives in `CODE_STYLE.md` and `tools/gate.conf`; run it
first and read its output. Record the commit hash an audit was done against.

## Checklist

### CRITICAL

- A binding names a client path, a server path or a test that does not exist, or a test that does
  not exercise the behaviour the entry states (rule 25, item 7).
- Status `implemented` on an entry whose bindings are missing or whose test fails: status is
  earned in order, `draft`, `agreed`, `implemented`, with nothing skipped (item 8).
- Behaviour changed in code, or in only one side, with no spec change in the same change set
  (item 3); or the spec changed with no code and test change.
- A criterion that a plausible but wrong implementation would satisfy: no sufficient condition or
  no observable that settles it (item 10).
- A breaking behaviour change with no version bump and no expand, migrate, contract path (item 9).

### HIGH

- An entry id missing from the registry, reused or renumbered, or a removed entry whose registry
  row is gone instead of marked `removed` (item 6).
- A section deleted instead of reading `None.`; an entry copied from a neighbour rather than the
  template, carrying its omissions (items 4 and 5).
- A wire shape restated in the spec instead of linked to the contract document (item 2).
- Structure leaking into the spec (a type, a table, a module name) where behaviour belongs (item 1).
- A known deviation between spec and code recorded nowhere: it belongs in the issues register,
  linked from the entry.
- A criterion that cannot be observed from outside (it describes an internal state).

### MEDIUM

- Vague words in a criterion ("quickly", "appropriate", "as expected") with no number or state.
- A behaviour present in the code, enforced by a guard, but absent from the spec.
- Two entries stating the same rule differently.
- Entry text that names a platform detail that the platform-behaviour section should own.
- An entry with no negative case (what is refused, what happens on failure).

## Common false positives

- A `draft` entry with bindings still marked pending: that is what `draft` means.
- A binding to a generated file, when the project's checker accepts that path form.
- A criterion that quotes an exact user-facing string: observable text is a valid observable.
- A deviation that already has an issue-register link on the entry.
