# React pack

Review checklist for React components: hooks, state, boundaries, accessibility, render cost.

## When a project names this pack

A project names this pack in its `CODE_STYLE.md` when it ships React components (client-only,
server-rendered or both). The generic code reviewer reads it for a `.tsx` or `.jsx` diff alongside
the typescript pack, which keeps ownership of type safety, promises and generic injection. The test
reviewer reads the testing items and the gate fixer reads the diagnostic commands. Interface-wide
concerns (focus, contrast, spacing) are in the interface pack. The pack reports and never rewrites.

## Diagnostic commands

```bash
git diff -- '*.tsx' '*.jsx'
npm run lint --if-present
npm run typecheck --if-present
eslint . --rule 'react-hooks/exhaustive-deps: error'
eslint . --rule 'jsx-a11y/alt-text: error'
prettier --check .
```

The project's real commands live in `CODE_STYLE.md` and `tools/gate.conf`; use those first and
treat the list above as read-only extras. Confirm the hooks and accessibility lint plugins are
configured; if they are not, say so as a finding.

## Checklist

### CRITICAL

- Untrusted HTML rendered through `dangerouslySetInnerHTML` with no allowlist sanitiser (rule 14).
- `href` or `src` taken from user input with no scheme check (`javascript:` and `data:` run code).
- A server-action or server-function entry point with no input schema and no authorisation check.
- A private key or token held in a variable that the bundler exposes to the client.
- Session token kept in `localStorage` or `sessionStorage`.
- Hook called conditionally, in a loop, after an early return, or outside a component or hook.
- State mutated in place and then set again (`list.push(x); setList(list)`).

### HIGH

- Effect or memo with a missing dependency; every disabled `exhaustive-deps` needs a reason.
- State derived from props or other state inside an effect instead of computed during render.
- Effect that starts a subscription, timer, listener or fetch and returns no cleanup or abort.
- Stale closure in an async handler or interval; use a functional update or a ref.
- `key={index}` on a list that reorders, inserts or deletes; use a stable id.
- The same data held in two pieces of state; an effect chain where one effect sets state that
  triggers the next.
- State seeded from a prop with no `key` to reset it when the prop changes.
- Client-only module imported into a server component, or a whole record (with hashes or tokens)
  passed to a client component as props.
- Clickable `div` or `span` instead of a button or link; input with no associated label; image with
  no `alt`; `target="_blank"` with no `rel`.

### MEDIUM

- `useMemo` or `useCallback` added with no measured benefit and no memoised consumer.
- Inline object or function passed to a component that is memoised, defeating the memo.
- Expensive parsing or sorting in render with nothing caching it.
- A frequently changing value in context, re-rendering every consumer.
- A long list rendered without windowing once rows are many and non-trivial.
- A loading boundary only at the route root, hiding content that could appear progressively.
- A form without a `form` element, or a submit handler that does not prevent the default.
- Prop drilling beyond three levels; a component well over 200 lines; a class component in new code.

## Common false positives

- `key={index}` on a static list that never changes order.
- A missing dependency that is a stable setter or a ref object.
- `useMemo` around a value that is a dependency of another hook or a memoised child, when measured.
- An empty dependency array on an effect that really should run once on mount.
