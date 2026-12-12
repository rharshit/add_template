# `<<FILL: PROJECT_NAME>>` Architecture

The structure of this project, the responsibilities of each module, and the **canonical
definition of every contract that crosses a boundary**. This document is the single source of
truth for those contracts (§17): any other document mirrors it and must not diverge.

## Purpose

`<What the system does, the problem it solves, and the boundary of its responsibility - two to
four sentences. State explicitly what it does NOT do, if that is a common misunderstanding.>`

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

Dependencies point **inward**: the domain depends on nothing, and infrastructure depends on the
domain, never the reverse (§6). Each significant package carries its own nested
`ARCHITECTURE.md`.

| Path | Layer | Responsibility | May depend on |
|------|-------|----------------|---------------|
| `<src>/<entry>` | Entry point | Startup, wiring, configuration | Everything |
| `<src>/<interface>/` | Interface | Controllers, views, command-line surface | Services, domain |
| `<src>/<services>/` | Application | Use-case orchestration, transactions | Domain, infrastructure interfaces |
| `<src>/<domain>/` | Domain | Entities, value objects, invariants, pure rules | Nothing |
| `<src>/<infrastructure>/` | Infrastructure | Storage, network clients, external systems | Domain |
| `<src>/<shared>/` | Shared | Constants, base types, cross-cutting utilities | Nothing above it |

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

The canonical definition of every payload that crosses a boundary. Producer, consumer, and this
section change in the **same change set** (§17).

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

Documented even though they cross no service boundary: a format change is still a breaking
change against the previous version of this software (§17.4).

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

| ADR | Decision |
|-----|----------|
| [`0001`](docs/adr/0001-record-architecture-decisions.md) | Record architecture decisions |
