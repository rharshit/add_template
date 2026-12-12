# Behaviour specification

What a user of `<<FILL: PROJECT_NAME>>` can observe, one entry per screen or capability. Governed by
[`25-behaviour-spec.mdc`](../../.cursor/rules/25-behaviour-spec.mdc).

## Documents

| Document | What it holds |
|----------|---------------|
| [`registry.md`](registry.md) | Every entry id, its file, and its status |
| [`TEMPLATE-screen.md`](TEMPLATE-screen.md) | The template for a screen or view |
| [`TEMPLATE-capability.md`](TEMPLATE-capability.md) | The template for a capability or rule with no single screen |

## Versioning

The specification carries one contract version, `<<FILL: starting version, for example 1>>`. A
change that makes an existing conforming implementation wrong is breaking: bump the version, and
ship it expand, then migrate, then contract. An added entry or a clarified sentence is not.

## Verification

An entry is `implemented` when every row of its `## Bindings` table names a path that exists and a
test that passes. `<<FILL: the command or CI job that checks bindings, or "manual review" until one exists>>`
checks the tables.
