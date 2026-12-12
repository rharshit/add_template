# Go pack

Review checklist for Go code: errors, concurrency, resource ownership, security, idiom.

## When a project names this pack

A project names this pack in its `CODE_STYLE.md` when it ships Go code. The generic code reviewer
reads it for a `.go` diff, the test reviewer reads the testing items, and the gate fixer reads the
diagnostic commands to reproduce a failing step. The pack reports findings and does not rewrite
code. Style questions the project's linter configuration already decides (including error-string
capitalisation, which a project may deliberately allow) are the linter's call, not the reviewer's.

## Diagnostic commands

```bash
git diff -- '*.go'
go vet ./...
staticcheck ./...
golangci-lint run
go build -race ./...
go test -race ./...
govulncheck ./...
```

The project's real commands live in `CODE_STYLE.md` and `tools/gate.conf`; use those first and
treat the list above as read-only extras. Each binary targets every supported `GOOS/GOARCH` with
`CGO_ENABLED=0` where the project says so (rule 26).

## Checklist

### CRITICAL

- Error discarded with `_` or never checked, including `defer f.Close()` on a written file.
- `return err` with no context where the caller cannot tell where it came from: wrap with `%w`
  (rule 12).
- `err == target` instead of `errors.Is`, or a type assertion instead of `errors.As`.
- `panic` for a recoverable condition in production paths.
- Shared state touched from several goroutines with no lock, channel or atomic (rule 11).
- SQL built by string concatenation in `database/sql` calls: use placeholders.
- Unvalidated input reaching `os/exec`, or a user path with no `filepath.Clean` plus prefix check.
- `InsecureSkipVerify: true`, or `unsafe` with no written justification (rule 14).
- Secret literal in source.

### HIGH

- Goroutine with no way to stop (no `context.Context`, no done channel): a leak.
- Send or receive on a channel with no counterpart, or a channel closed by the receiver.
- Goroutines started with no `sync.WaitGroup` or `errgroup` owning their completion.
- `mu.Lock()` without a deferred unlock on every path; lock held across a blocking call.
- Loop variable captured by a closure on a toolchain older than the per-iteration semantics.
- `defer` inside a loop: resources pile up until the function returns.
- HTTP client or server with no timeout; response body not closed.
- Mutable package-level variable used as hidden state.
- Time read from `time.Now()` deep in logic instead of an injected clock; local zone used (rule 23).

### MEDIUM

- `ctx context.Context` not the first parameter, or stored in a struct.
- Function over about 50 lines or nesting deeper than 4 levels; `else` after a returning `if`.
- Interface declared by the producer with one implementation and no consumer need.
- String concatenation in a loop (`strings.Builder`), missing slice pre-allocation on a known size.
- Database query inside a loop (N+1, rule 19).
- Tests that are not table-driven where cases only differ by data; no `-race` run on concurrent code.
- Package name with underscores or a stuttering exported name.

## Common false positives

- Ignoring the error of `fmt.Fprintf` to a `strings.Builder` or of `Close` on a read-only file.
- A package-level `var` that is an immutable sentinel error or a compiled regular expression.
- A goroutine owned by `main` for the life of the process needs no cancellation of its own.
- Error strings that start with a capital letter, when the project has chosen to allow that.
