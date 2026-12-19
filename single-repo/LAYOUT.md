# Layout - `<<FILL: PROJECT_NAME>>`

The sizing model and per-component dimensions. Governed by
[`21-ui-layout.mdc`](.cursor/rules/21-ui-layout.mdc).

**Delete this file for projects with no user interface.**

This document and the dimension module are two halves of one source of truth: every value here
exists as a named constant in code, and every constant in code is described here. Visual style -
color, radius, stroke, typography - belongs in [`DESIGN.md`](DESIGN.md), not here.

## Sizing model

| Concern | Choice |
|---------|--------|
| Dimension source of truth | `<<FILL: path to the module holding every named dimension>>` |
| Bridge to the view layer | `<<FILL: the object exposing dimensions to views; it defines no geometry of its own>>` |
| Overflow policy | `<<FILL: what happens to surplus space: centered blank margin, leading, or trailing>>` |
| Resizable | `<<FILL: yes, above the computed minimum / no, and why>>` |

**Containers are sized from their components**, never from a screen fraction or a magic number.
Each state's size is computed from the components it contains, and that computed size is both the
minimum and the default.

## Spacing scale

Every spacing value comes from this scale. A value not on the scale is a bug.

| Token | Value | Used for |
|-------|-------|----------|
| `<space-xs>` | `<value>` | `<<FILL: tight grouping within a component>>` |
| `<space-sm>` | `<value>` | `<<FILL: between related elements>>` |
| `<space-md>` | `<value>` | `<<FILL: between components>>` |
| `<space-lg>` | `<value>` | `<<FILL: between sections>>` |
| `<space-xl>` | `<value>` | `<<FILL: page or window padding>>` |

## Spacing floors

The floors [`29-ui-spacing.mdc`](.cursor/rules/29-ui-spacing.mdc) requires: defaults a component may raise but never
lower. Each is a token from the scale above; by default the floors are the scale's first two
steps.

| Floor | Token | Value |
|-------|-------|-------|
| Container padding, every side | `<<FILL: scale token>>` | `<value>` |
| Sibling gap, between adjacent elements | `<<FILL: scale token>>` | `<value>` |
| Group gap, between groups of siblings | `<<FILL: scale token>>` | `<value>` |
| Popover and menu maximum width | `<<FILL: scale token or computed value>>` | `<value>` |
| Popover and menu maximum height | `<<FILL: scale token or computed value>>` | `<value>` |

A value that rule leaves open is chosen from the scale by whoever specifies the fix, and is
recorded here.

## Per-state container sizes

| State | Composition | Computed minimum | Default | Maximum |
|-------|-------------|------------------|---------|---------|
| `<<FILL: state name>>` | `<<FILL: which components it contains>>` | `<W x H>` | `<W x H>` | `<W x H or none>` |

`<Show the derivation, not just the result: which component dimensions sum to the computed
minimum. A number with no derivation goes stale silently and cannot be reviewed.>`

## Per-component dimensions

### `<Component name>`

| Property | Value |
|----------|-------|
| Width | `<<FILL: fixed value, or min/max range>>` |
| Height | `<<FILL: fixed value, or min/max range>>` |
| Padding | `<<FILL: top right bottom left>>` |
| Margin | `<<FILL: top right bottom left>>` |
| Border width | `<<FILL: value - the WEIGHT is style; see DESIGN.md>>` |
| Growth behavior | `<<FILL: absorbs surplus / caps at maximum / fixed>>` |

`<For a complex component, document each child's dimensions here or in a linked file.>`

`<Repeat one `###` per component.>`

## Rendered layout

ASCII box diagrams, one per screen or state. They are version-controllable and diffable, so a
layout change shows up in review rather than only in a screenshot.

```text
+--------------------------------------------------+  <- window minimum: <W> x <H>
| <header>                              height: <H> |
+--------------------------------------------------+
| <sidebar>   | <content>                           |
| width: <W>  | absorbs surplus width and height    |
| fixed       |                                     |
|             |                                     |
+--------------------------------------------------+
| <status bar>                          height: <H> |
+--------------------------------------------------+
```

`<One diagram per distinct state. Annotate which component absorbs growth.>`

## Responsive behavior

| Breakpoint | Trigger | What changes |
|------------|---------|--------------|
| `<name>` | `<<FILL: width or size class>>` | `<<FILL: which components reflow, hide, or restack>>` |

- The layout is verified at the **smallest** and **largest** supported sizes, and across
  orientation changes.
- The layout survives **longer translated text** and an **increased system font scale** without
  clipping or overlap (§25).

## Growth and overflow

- **Designated filler:** `<<FILL: which component absorbs surplus space>>`.
- **Capping:** every other flexible component stops at its documented maximum.
- **Surplus:** when all flexible children are at their maximum and space remains, the surplus
  becomes blank margin per the policy above - never a component stretched past its intended size.
