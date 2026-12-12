# Product-local rules

Stack-specific rules for `<<FILL: PRODUCT_NAME>>`. This directory is **optional and additive**: a product
may have none, and the workspace rules still govern.

## The inheritance contract

The canonical rules live in the **workspace root** `.cursor/rules/`. Rules here are **additive**:

1. **A local rule may tighten a workspace rule.** Making a requirement stricter, more specific, or
   more concrete for this stack is exactly what this directory is for.
2. **A local rule may never relax or contradict a workspace rule.** If a workspace rule seems
   wrong for this product, that is a conversation to have (§1), not something to override locally.
   Change it at root, where it is visible to everyone.
3. **A local rule may not restate a workspace rule.** Duplicating it here creates a second copy
   that will drift (§19). Reference the workspace rule and add only what is new.
4. **When a workspace rule changes**, check whether a local rule that tightens it still makes
   sense, in the same change set.

## Why this directory exists

Cursor loads `.cursor/rules/` relative to the folder that is **open**. Opening this product
standalone loads only what is here - not the workspace rules. That gap is covered by the
`## Workspace rules` section in [`../../CLAUDE.md`](../../CLAUDE.md) and
[`../../AGENTS.md`](../../AGENTS.md), which is why those sections are mandatory and must be kept
current.

## Writing a local rule

One file per topic, named `<topic>.mdc`, with frontmatter:

```markdown
---
description: <one line: when this applies and what it governs>
alwaysApply: <true for a rule that must never be missed, false to attach by relevance>
---

# <Title>

<Which workspace rule this extends, and the paragraph explaining why this stack needs more.>

## Rules

1. <The specific requirement.>

## Checklist

- [ ] <What to verify before claiming the work is done>
```

Follow the workspace `03-doc-style.mdc`: one H1, `##` and `###` only, ASCII glyphs, no emojis,
every code fence language-tagged.

## Good candidates for a local rule

- A hazard specific to this framework that the generic rule cannot name - a teardown ordering
  trap, a lifecycle gotcha, a threading model quirk.
- A dependency manifest convention this ecosystem needs beyond the generic requirement.
- A testing pattern this stack requires: a mandatory fixture, a headless flag, a required marker.
- A packaging or build constraint that only applies here.

## Poor candidates

- Anything already covered by a workspace rule - reference it instead.
- Anything that should apply to every product - raise it at root.
- General coding advice with no connection to this stack.

## Current local rules

| Rule | Extends | Governs |
|------|---------|---------|
| - | - | None yet |
