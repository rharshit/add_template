# Design language - `<PROJECT_NAME>`

The visual design language: the styling system, the design tokens, and the per-component visual
treatment. Governed by [`20-ui-design.mdc`](.cursor/rules/20-ui-design.mdc).

**Delete this file for projects with no user interface.**

This document and the style-token module are two halves of one source of truth: every value here
exists as a named token in code, and every token in code is described here. A value in one and not
the other is a bug. Geometry - size, margin, spacing, container sizing - belongs in
[`LAYOUT.md`](LAYOUT.md), not here.

## Stack and styling system

| Concern | Choice |
|---------|--------|
| Interface toolkit | `<toolkit and version>` |
| Styling mechanism | `<theme engine / stylesheet system / component library / utility classes>` |
| Style variant | `<the specific style or preset in use, if the system has them>` |
| Token source of truth | `<path to the module holding every named token>` |
| Bridge to the view layer | `<the object exposing tokens to views; it defines no values of its own>` |
| Theme variants supported | `<light / dark / high contrast>` |

`<If the project mixes styling stacks during a migration, describe how they coexist and which one
is the target.>`

## Design tokens

Tokens are named **semantically, by role** - never by appearance. `surface` survives a theme
change; `light-grey-3` does not.

### Color

| Token | Role | Light | Dark |
|-------|------|-------|------|
| `<surface>` | `<the base background of a container>` | `<value>` | `<value>` |
| `<on-surface>` | `<primary text on that surface>` | `<value>` | `<value>` |
| `<accent>` | `<primary interactive affordance>` | `<value>` | `<value>` |
| `<danger>` | `<destructive action, error state>` | `<value>` | `<value>` |
| `<border-subtle>` | `<low-emphasis separation>` | `<value>` | `<value>` |

### Typography

| Token | Role | Family | Size | Weight | Line height |
|-------|------|--------|------|--------|-------------|
| `<body>` | `<default running text>` | `<family>` | `<size>` | `<weight>` | `<height>` |
| `<heading>` | `<section title>` | `<family>` | `<size>` | `<weight>` | `<height>` |
| `<caption>` | `<secondary or metadata text>` | `<family>` | `<size>` | `<weight>` | `<height>` |

### Shape, stroke, and elevation

| Token | Role | Value |
|-------|------|-------|
| `<radius-default>` | `<corner radius for containers>` | `<value>` |
| `<stroke-default>` | `<border weight>` | `<value>` |
| `<elevation-raised>` | `<shadow for a raised surface>` | `<value>` |

No custom border, shadow, or elevation exists outside this table. Adding one means adding a token
here **and** in the style module, in the same change set.

### Motion

| Token | Role | Duration | Easing |
|-------|------|----------|--------|
| `<transition-fast>` | `<state change on an interactive element>` | `<ms>` | `<curve>` |

All motion is disabled under a reduced-motion preference.

## Per-component treatment

### `<Component name>`

| State | Treatment |
|-------|-----------|
| Default | `<which tokens apply>` |
| Hover | `<which tokens change>` |
| Focus | `<the focus indicator - never removed>` |
| Active | `<treatment>` |
| Selected | `<treatment>` |
| Disabled | `<treatment>` |
| Loading | `<treatment>` |
| Error | `<treatment>` |
| Empty | `<what is shown when there is nothing to show>` |

`<Repeat one `###` per component with a distinct visual treatment.>`

## Iconography

- Source: `<icon set, or how icons are generated or painted>`.
- Icons are **theme-aware** and re-render on theme change. An icon baked in one theme's colors is
  a bug the first time the theme changes.
- `<Coordinate frame that painted or generated glyphs are authored on, if any. This lives with the
  icon shape system in the style module, not in LAYOUT.md, because it is part of the shape
  definition rather than an on-screen display dimension.>`

## Accessibility commitments

Governed by [`22-ui-accessibility-and-i18n.mdc`](.cursor/rules/22-ui-accessibility-and-i18n.mdc).

| Commitment | Target |
|------------|--------|
| Text contrast | `<ratio>` |
| Non-text and focus-indicator contrast | `<ratio>` |
| Minimum touch or pointer target | `<size>` |
| Text scaling supported to | `<percentage or platform maximum>` |

Meaning is **never** conveyed by color alone: every color-coded state is paired with text, an
icon, a pattern, or a position.

## Platform preferences honored

- System theme (light or dark)
- Reduced motion
- Font scale
- High contrast
- `<any other platform preference this project respects>`
