# Interface pack

Review checklist for user interfaces: keyboard, focus, names, contrast, motion, spacing, one base.

## When a project names this pack

A project names this pack in its `CODE_STYLE.md` when it ships a user interface (a web page, a
desktop shell, a local control panel). The generic code reviewer reads it for any change to a view,
a component, a stylesheet or a token, the test reviewer reads it to see which guard tests must
exist, and the gate fixer reads the diagnostic commands. It applies rules 20 (design language),
21 (layout), 22 (accessibility and i18n) and 29 (spacing). It audits and reports; the fix is a
separate, test-first task. Target WCAG 2.2 level AA.

## Diagnostic commands

```bash
git diff -- 'src/**' '*.css' 'DESIGN.md' 'LAYOUT.md'
npm run lint --if-present
npm run test -- --run
grep -rnE "outline:\s*(none|0)" src --include="*.css" --include="*.tsx"
grep -rnE "onClick" src --include="*.tsx" | grep -E "<(div|span)"
```

The project's real commands live in `CODE_STYLE.md` and `tools/gate.conf`; use those first. A
rendered measurement at the smallest and largest supported window, in each theme, backs every
spacing and contrast claim (rule 29).

## Checklist

### CRITICAL

- Interactive element not reachable or operable by keyboard alone (clickable `div`, hover-only
  action, drag with no keyboard alternative).
- Keyboard trap: focus enters a component and cannot leave it, or a dialog that does not contain
  focus and return it to the opener on close.
- Control with no accessible name: icon-only button, input with no label, link reading "click here".
- Focus indicator removed or invisible (rule 20: never removed).
- Information carried by colour alone (an error shown only as red text).
- Text contrast below 4.5 to 1, or control and icon contrast below 3 to 1, in any theme.

### HIGH

- Animation that ignores the reduced-motion preference, or that auto-plays with no pause.
- Focus order that does not follow the visual and reading order; positive `tabindex` values.
- Target smaller than 24 by 24 CSS pixels with no spacing exception.
- Error not tied to its field, or not announced when it appears; required state not exposed.
- Wrong role or state: `aria-label` on a non-interactive element, a disclosure with no
  `aria-expanded`, ARIA overriding a native element that already had the meaning.
- Content that does not reflow at 400 percent zoom, or a fixed-height container that clips text
  when the font size grows (rule 21).
- Content touching its container edge, or adjacent siblings with no gap (rule 29); a padding or
  gap value off the scale; a container height fixed instead of content plus padding.
- A second primitive base imported beside the pinned one (rule 20): two focus and keyboard models.

### MEDIUM

- Heading levels skipped, or headings used only for size.
- Image with no `alt`, or decorative image that is not hidden from assistive technology.
- Hover, focus, active, disabled, loading, error and empty states not all designed and tokenised.
- Colour, size or shadow written as a literal instead of a token (rule 20).
- A restyle that also moves a handler, an element order or an accessible name.
- Strings built by concatenation, or fixed-width labels, that break under translation (rule 22).
- Missing guard test for spacing or for the single primitive base; no must-fire control on it.

## Common false positives

- A visually hidden label that is still read by assistive technology is correct, not a missing label.
- `outline: none` on an element whose focus style is supplied by a visible replacement.
- A deliberately fixed height on a media or canvas element, not on text content.
- A gap the project has accepted and recorded as a decision (`docs/decisions.md`) with its scope.
