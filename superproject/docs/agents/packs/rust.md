# Rust pack

Review checklist for Rust code: safety, error handling, ownership, async and concurrency.

## When a project names this pack

A project names this pack in its `CODE_STYLE.md` when it ships Rust, whether a service, a library
or the native shell of a desktop app. The generic code reviewer reads it for a `.rs` diff, the test
reviewer reads the testing items, and the gate fixer reads the diagnostic commands to reproduce a
failing step. If the build, the linter or the tests fail, the review stops and reports that
failure first. The pack reports findings and never rewrites code.

## Diagnostic commands

```bash
git diff -- '*.rs'
cargo check
cargo clippy -- -D warnings
cargo fmt --check
cargo test
cargo audit
cargo deny check
```

The project's real commands live in `CODE_STYLE.md` and `tools/gate.conf`; use those first and
treat the list above as read-only extras. `cargo audit` and `cargo deny` only count when installed;
report an absent tool rather than a pass. Release targets follow rule 26.

## Checklist

### CRITICAL

- `unwrap()` or `expect()` on a value that can fail in a production path: use `?` or handle it.
- `unsafe` block with no `// SAFETY:` comment stating the invariant it relies on (rule 14).
- Raw pointer use with no lifetime argument that stops a dangling access.
- SQL built by string interpolation; command built from unvalidated input; path from a user with
  no canonicalise-and-prefix check.
- Untrusted data deserialised with no size or depth limit.
- Secret literal in source.
- `let _ = result;` on a `#[must_use]` value: a silenced error (rule 12).
- `return Err(e)` that drops all context: add `.context()` or `map_err`.
- `panic!`, `todo!` or `unreachable!` on a path a user can reach.

### HIGH

- `.clone()` added only to quiet the borrow checker, with the cause not understood.
- Parameter typed `String` or `Vec<T>` where `&str` or `&[T]` would do.
- Blocking call (`std::thread::sleep`, `std::fs`, a blocking lock held across `.await`) in async code.
- Unbounded channel with no justification; prefer a bounded one and say what happens when full.
- Poisoned lock ignored; nested locks taken in inconsistent order (rule 11).
- Values shared across threads without the required `Send` or `Sync` bounds being understood.
- `_ =>` wildcard on a domain enum, hiding a new variant from the compiler.
- `Box<dyn Error>` in a library API where a typed error enum fits (rule 12).
- Function over about 50 lines or nesting deeper than 4 levels; dead code left behind.

### MEDIUM

- `#[allow(...)]` without a comment explaining why the lint is wrong here.
- `to_string()` or `to_owned()` in a hot path; allocation inside a loop; `Vec::new()` where the
  size is known.
- Database query in a loop (N+1, rule 19).
- Public item without a doc comment; missing `#[must_use]` on a return value that is easy to ignore.
- Timestamps taken in the local zone or stored without an offset (rule 23).
- Feature flags or `cfg` branches with no test building each side.

## Common false positives

- `unwrap()` or `expect()` in tests, in `main` startup of a binary, or on a value just proved by
  the line above, when the message states the invariant.
- `clone()` of a cheap `Arc` or a small `Copy`-like value.
- `unsafe` in an FFI wrapper that follows the project's documented template.
- A wildcard match on an external, `#[non_exhaustive]` enum.
