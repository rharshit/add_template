# Postgres pack

Review checklist for PostgreSQL schema, migrations, queries, roles and transactions.

## When a project names this pack

A project names this pack in its `CODE_STYLE.md` when it stores data in PostgreSQL. The generic
code reviewer reads it for a diff that touches a migration, a query, a repository or a schema
file, the test reviewer reads the testing items, and the gate fixer reads the diagnostic commands.
Rule 19 governs persistence and rule 16 governs migrations; this pack is the concrete checklist
for both. It is vendor-neutral: it assumes plain PostgreSQL, whatever hosts it. It reports and
never rewrites.

## Diagnostic commands

```bash
git diff -- '*.sql' '**/migrations/**'
psql "$DATABASE_URL" -c "EXPLAIN (ANALYZE, BUFFERS) <query>"
psql "$DATABASE_URL" -c "SELECT query, calls, mean_exec_time FROM pg_stat_statements \
  ORDER BY mean_exec_time DESC LIMIT 10"
psql "$DATABASE_URL" -c "SELECT indexrelname, idx_scan FROM pg_stat_user_indexes \
  ORDER BY idx_scan"
```

Run these against a disposable or read-only copy only. The project's real commands live in
`CODE_STYLE.md` and `tools/gate.conf`; use those first.

## Checklist

### CRITICAL

- Query built by string concatenation or interpolation: use bind parameters (rule 14).
- Foreign key with no index on the referencing column: index every foreign key, no exceptions.
- Migration that takes a long lock: no `lock_timeout` and `statement_timeout` set at its start.
- Index built or dropped in a migration with no `lock_timeout` set before it, or on a table too
  large for a plain build with no batching or scheduled window (rule 16).
- `CREATE INDEX CONCURRENTLY` or `DROP INDEX CONCURRENTLY` in a migration with no integration test
  proving the tool runs it outside any transaction and holds no lock in an open one (rule 16;
  Flyway on PostgreSQL at its default fails this), or `CONCURRENTLY` inside a transaction block.
- Migration that drops or rewrites a column in the same release that still reads it: expand,
  migrate, contract (rule 16).
- Application connects as the owner or a superuser; `GRANT ALL` to an application role; the public
  schema left open to everyone. Use least-privilege roles per service.
- Multi-tenant table with no enforced tenant filter, and no test proving isolation (rule 33,
  multi-tenant profile).

### HIGH

- `timestamp` without time zone: use `TIMESTAMPTZ`, bound as an instant at UTC, with the session
  zone set to UTC (rule 23).
- `OFFSET` pagination on a growing table: use keyset pagination (`WHERE id > $last ORDER BY id`).
- N+1: a query issued inside a loop; batch with `IN`, a join, or `ANY($1)`.
- Transaction too wide: holds locks across an external call, or a read-modify-write with no row
  lock or version check (rule 19).
- Locks taken in an inconsistent order: lock rows in a stable order (`ORDER BY id FOR UPDATE`).
- Queue consumer without `FOR UPDATE SKIP LOCKED`.
- `SELECT *` in application code, or an unbounded `SELECT` with no `LIMIT`.
- Composite index with the wrong column order (equality columns first, then range).
- `NOT NULL`, `CHECK`, unique and foreign-key constraints missing where the rule is known.
- Row-by-row inserts in a loop instead of multi-row `INSERT` or `COPY`.

### MEDIUM

- `int` identifiers where `bigint` is needed; `varchar(n)` with no reason instead of `text`.
- `numeric` required for money but `float` used.
- Mixed-case quoted identifiers instead of lower snake case.
- No partial index for a soft-delete or status filter that every query repeats.
- Index that nothing reads (check `idx_scan`) or that duplicates another.
- Connection pool unbounded or larger than the server allows; no statement timeout set.
- Migration with no tested rollback or forward-fix note, or edited after it was applied (rule 16).

## Common false positives

- An unindexed foreign key on a tiny, static lookup table that is never joined at volume.
- `OFFSET` on an admin screen over a bounded, small set.
- A table rewrite inside a migration on a table that is empty at that point of the release.
- `SELECT *` inside a view or test fixture where the column list is the point.
