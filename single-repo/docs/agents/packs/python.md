# Python pack

Review checklist for Python code: security, errors, types, concurrency, plus web-API checks.

## When a project names this pack

A project names this pack in its `CODE_STYLE.md` when it ships Python, whether a service, a tool
or a verification script. The generic code reviewer reads it for a `.py` diff, the test reviewer
reads the testing items, and the gate fixer reads the diagnostic commands. The web-API section
applies only when the diff touches an async web framework app; broad Python style is out of scope
for that section and stays with the main checklist. The pack reports and never rewrites code.

## Diagnostic commands

```bash
git diff -- '*.py'
ruff check .
ruff format --check .
mypy .
bandit -r .
pytest -q
```

The project's real commands live in `CODE_STYLE.md` and `tools/gate.conf`; use those first and
treat the list above as read-only extras. Run a checker over the tree the gate runs it over, since
a linter reads files beyond the diff.

## Checklist

### CRITICAL

- SQL built with an f-string or `%` formatting: use parameters (rule 19).
- Shell command built from input, or `shell=True` with any variable part: pass a list.
- User path used without normalising and rejecting escapes.
- `eval`, `exec`, `pickle.loads` or `yaml.load` on untrusted data.
- Secret literal in source; weak hash (MD5, SHA-1) used for a security purpose (rule 14).
- Bare `except:` or `except Exception: pass`; a swallowed error with no log (rule 12).
- File, socket or lock managed by hand where a `with` block belongs.
- Naive `datetime` (`datetime.now()`, `utcnow()`) instead of an aware UTC instant (rule 23).

### HIGH

- Public function with no annotations; `Any` where a precise type exists; a nullable parameter
  not typed as optional.
- Mutable default argument (`def f(x=[])`): use `None` and build inside.
- Shared state mutated across threads with no lock; sync and async code mixed (blocking call
  inside a coroutine) (rule 11).
- Query inside a loop (N+1); fix by batching.
- Function over about 50 lines, more than 5 parameters, or nesting deeper than 4 levels.
- Magic numbers where an `Enum` or named constant belongs.
- `type(x) == T` instead of `isinstance`.

### MEDIUM

- `print()` where the project logs; `from module import *`; shadowing a builtin.
- `value == None` instead of `is None`.
- String built by `+=` in a loop instead of `"".join`.
- Missing docstring on a public function the project documents.
- Test that sleeps instead of waiting on a condition; test that depends on run order (rule 04).

### Web-API checks (only when the diff touches an async web app)

- CRITICAL: password, token hash or internal field present in a response model.
- CRITICAL: auth dependency that does not check expiry or signature, or can be bypassed.
- HIGH: blocking database or HTTP client inside an async route.
- HIGH: database session created inline in a handler instead of a dependency.
- HIGH: wildcard CORS origin combined with credentials; write endpoint with no request model.
- HIGH: test overrides a different dependency than the one the route uses.
- MEDIUM: list endpoint with no pagination; outbound HTTP client with no timeout; response model
  or error description missing from the generated API document.

## Common false positives

- `Any` at a boundary with an untyped third-party library, narrowed on the next line.
- `print` in a command-line tool whose output is the product.
- A mutable default that is a deliberate, documented shared cache.
- `except Exception` at a top-level loop that logs with context and continues by design.
