# `<<FILL: WORKSPACE_NAME>>` Architecture

How the products in this workspace fit together, and the **canonical definition of every contract
that crosses between them**. This document is the single source of truth for those contracts
(§17): each product's `ARCHITECTURE.md` mirrors its own side and must not diverge.

## Purpose

`<What the system as a whole does, the problem it solves, and the boundary of its responsibility -
two to four sentences. State explicitly what it does NOT do, if that is a common
misunderstanding.>`

## Git layout (submodules)

The root repository stores workspace meta and **gitlink commit SHAs only**. Product source lives
in the product repositories.

| Repository | Path | Remote | Contains |
|------------|------|--------|----------|
| Workspace root | `.` | `<<FILL: ROOT_REMOTE_URL>>` | Rules, cross-product docs, `.gitmodules`, gitlinks |
| `<<FILL: PRODUCT_A>>` | `<product_a>/` | `<<FILL: PRODUCT_A_REMOTE_URL>>` | `<<FILL: what it is>>` |
| `<<FILL: PRODUCT_B>>` | `<product_b>/` | `<<FILL: PRODUCT_B_REMOTE_URL>>` | `<<FILL: what it is>>` |

Commit and push order is load-bearing: children first, root last. See
[`README.md`](README.md#submodule-commit-order) and §14.

## Products

| Product | Responsibility | Owns | Does not own |
|---------|----------------|------|--------------|
| `<<FILL: PRODUCT_A>>` | `<<FILL: one line>>` | `<<FILL: state and behavior it is authoritative for>>` | `<<FILL: what it must ask another product for>>` |
| `<<FILL: PRODUCT_B>>` | `<<FILL: one line>>` | `<<FILL: state and behavior it is authoritative for>>` | `<<FILL: what it must ask another product for>>` |

## Non-goals

- `<Something a reader might reasonably expect this system to do, but which is deliberately out
  of scope, and why.>`

## System topology

`<An ASCII diagram of the components and how they communicate. Keep it in a text fence so it is
diffable in review.>`

```text
   +-------------------+          +-------------------+
   |  <component A>    |  <---->  |  <component B>    |
   |  <role>           |  <proto> |  <role>           |
   +-------------------+          +-------------------+
             |
             v
   +-------------------+
   |  <datastore>      |
   +-------------------+
```

| Component | Responsibility | Talks to | Over |
|-----------|----------------|----------|------|
| `<name>` | `<<FILL: what it owns>>` | `<name>` | `<protocol>` |

## Module layout

At this level, the "modules" are the repositories. Each product's internal layering is documented
in **its own** `ARCHITECTURE.md`; this table says only what each path is and where to read further.

| Path | Kind | Read next |
|------|------|-----------|
| `.cursor/rules/` | Canonical rules for every repository here | [`00-master-guidelines.mdc`](.cursor/rules/00-master-guidelines.mdc) |
| `.claude/`, `.githooks/`, `tools/` | Enforcement: ledger hook, pre-commit gate, installer | [`SETUP.md`](SETUP.md) |
| `docs/adr/` | Cross-product decision records | [`docs/adr/README.md`](docs/adr/README.md) |
| `<product_a>/` | Submodule | [`<product_a>/ARCHITECTURE.md`](<product_a>/ARCHITECTURE.md) |
| `<product_b>/` | Submodule | [`<product_b>/ARCHITECTURE.md`](<product_b>/ARCHITECTURE.md) |

Within each product, dependencies point **inward**: the domain depends on nothing, and
infrastructure depends on the domain, never the reverse (§6).

**Across products**, the only permitted coupling is the contract below. No shared datastore
written by both, no shared file, no assumption about the other's internal structure.

## Concurrency model

Required whenever the system owns shared mutable state or runs work concurrently (§15).

| State | Owner | Access rule | Protection |
|-------|-------|-------------|------------|
| `<what>` | `<<FILL: which component or thread>>` | `<<FILL: single-writer / serial queue / immutable snapshot>>` | `<<FILL: none needed / per-key lock / atomic>>` |

- **Lock order (global):** `<<FILL: lock A>>` before `<<FILL: lock B>>`. Never acquire in the reverse order.
- **Never hold a lock across** network I/O, a subprocess, `await`, or a callback into unknown
  code. Snapshot under the lock, release, then act.
- **Cancellation and shutdown:** `<<FILL: how in-flight work is drained or cancelled, and the deadline>>`.
- `<For interface projects: which work runs on the interface thread and which on workers, and how
  results are marshalled back.>`

## Contracts

The canonical definition of every payload that crosses **between products**. Producer code,
consumer code, this section, and **both** product `ARCHITECTURE.md` files change in the **same
change set** (§17) - which means the change spans three repositories and commits in submodule
order, children first.

Each product `ARCHITECTURE.md` mirrors **its own side** (what it sends, what it expects) and
defers to this document as canonical rather than reproducing the tables below (§19).

### Envelope

`<If messages share an envelope, define it once here - its fields, its version, and how an
action or type selects the payload shape.>`

```json
{
  "action": "<action name>",
  "version": 1,
  "payload": {}
}
```

### Actions and payloads

| Action | Direction | Payload | Response | Status |
|--------|-----------|---------|----------|--------|
| `<name>` | `<A -> B>` | `<<FILL: fields and types>>` | `<shape>` | implemented / planned |

### Endpoints

| Method | Path | Auth | Request | Response | Status |
|--------|------|------|---------|----------|--------|
| `<<FILL: GET>>` | `<path>` | `<<FILL: public / token>>` | `<shape>` | `<shape>` | implemented / planned |

### Error envelope

Uniform across every endpoint and action. The message is user-safe and operation-specific; the
raise site sets it, and the boundary handler returns it **verbatim**
(`12-errors-logging-observability.mdc`).

```json
{ "message": "Error in <operation>" }
```

An error that is not the application error is logged in full internally and surfaced as the
generic `"Error in operation"`.

### Authentication

`<Token format, where it is carried, its claims, its lifetime, how it is refreshed, and how
revocation works.>`

### Persisted structures

Each product documents its own persisted shapes in its own `ARCHITECTURE.md`. Listed here only
when a structure is written by one product and read by another, or when its format is part of the
cross-product agreement. A format change is a breaking change even when it crosses no service
boundary (§17.4).

| Path or table | Shape | Written by | Read by | Migration |
|---------------|-------|------------|---------|-----------|
| `<path>` | `<<FILL: fields and types>>` | `<component>` | `<component>` | `<<FILL: how a version change is handled>>` |

### Contract status

| Contract | State | Notes |
|----------|-------|-------|
| `<name>` | implemented / partial / planned | `<<FILL: what is missing>>` |

## Data and control flow

`<Walk the two or three most important paths end to end: what enters, which component handles it,
what state changes, and what leaves. This is what a newcomer reads to orient.>`

1. `<step>`
2. `<step>`

## Caveats and known limits

Deliberate trade-offs and their consequences. Anything here that is an actual defect belongs in
[`issues.md`](issues.md) instead; this section is for accepted limits.

- `<<FILL: limit, why it was accepted, and what would need to change to remove it>>`

## Decisions

The **why** behind this architecture lives in [`docs/adr/`](docs/adr/). This document describes
what the system is; the ADRs record why it is that way and what was rejected.

**Cross-product** decisions - those constraining more than one product, or the contract between
them - live here at root. Decisions internal to one product live in that product's `docs/adr/`.

| ADR | Decision |
|-----|----------|
| [`0001`](docs/adr/0001-record-architecture-decisions.md) | Record architecture decisions |
