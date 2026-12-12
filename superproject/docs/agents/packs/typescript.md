# TypeScript pack

Review checklist for TypeScript and JavaScript: type safety, async correctness, errors, boundaries.

## When a project names this pack

A project names this pack in its `CODE_STYLE.md` when it ships TypeScript or JavaScript, in a
browser, a server or a desktop shell. The generic code reviewer reads it for a `.ts`, `.tsx`, `.js`
or `.jsx` diff, the test reviewer reads the testing items, and the gate fixer reads the diagnostic
commands. Run the project's canonical type-check command first; if it fails, the review stops and
reports that failure. Component-specific concerns live in the react pack. The pack reports and
never rewrites code.

## Diagnostic commands

```bash
git diff -- '*.ts' '*.tsx' '*.js' '*.jsx'
npm run typecheck --if-present
tsc --noEmit -p tsconfig.json
eslint .
prettier --check .
npm audit
vitest run
```

The project's real commands live in `CODE_STYLE.md` and `tools/gate.conf`; use those first and
treat the list above as read-only extras. Name the package manager the project actually uses.

## Checklist

### CRITICAL

- `eval`, `new Function`, or a string passed to a timer with attacker-influenced content.
- Untrusted HTML assigned to `innerHTML` or `document.write` (rule 14).
- Query built by string concatenation; use parameters or the query builder's bindings.
- User-controlled path in `fs` calls or `path.join` with no resolve-and-prefix check.
- `child_process` with user input and no allowlist.
- Object merge of untrusted input without schema validation: prototype pollution.
- Secret or token literal in source; secrets in a client bundle through a public env prefix.

### HIGH

- `any` with no justification: use `unknown` and narrow, or a precise type.
- Non-null assertion (`value!`) with no guard before it; `as` cast to an unrelated type to silence
  an error.
- A change to `tsconfig` that weakens strictness (rule 17: never weaken a rule to pass).
- Promise created and neither awaited nor caught; `array.forEach(async ...)` which awaits nothing.
- Independent awaits in sequence inside a loop where `Promise.all` is safe.
- Empty `catch`, or `catch` that drops the error object (rule 12).
- `JSON.parse` of external data with no try and no schema validation at the boundary (rule 13).
- `throw` of a non-Error value.
- Module-level mutable state shared across requests.
- Synchronous `fs` calls in a request handler; `process.env` read without startup validation.

### MEDIUM

- Public function with no explicit return type where inference leaks an internal type.
- `==` instead of `===`; `var` instead of `const` or `let`.
- Magic numbers or strings repeated instead of a named constant or a union type.
- `console.log` left in committed code instead of the project logger (rule 12).
- Deep optional chaining ending in an unchecked value with no default.
- Import of a whole library for one function when a named import exists.
- Date handling with local-zone parsing or formatting outside the display layer (rule 23).
- Mixed callbacks and promises in one flow; `require` mixed into an ES module.

## Common false positives

- `any` in a test double or a declaration file for an untyped dependency, with a comment saying so.
- `!` after a lookup the same function has just proved, when a guard would only repeat it.
- `console` in a CLI whose job is to print, or in a script outside the shipped bundle.
- Sequential awaits that are deliberately ordered (a migration, a rate-limited API).
