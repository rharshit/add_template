# Architecture Decision Records

The **why** behind this system. [`ARCHITECTURE.md`](../../ARCHITECTURE.md) describes what the
system is; these records describe why it is that way, what else was considered, and what each
choice costs.

## Why bother

The reasoning behind a decision is the first thing lost when the person who made it moves on.
Without it, the next engineer sees a constraint with no rationale, assumes it is accidental, and
either works around it or "fixes" it - reintroducing the problem it was there to prevent.

An ADR is cheap to write at the moment of deciding and impossible to reconstruct a year later.

## When to write one

Write an ADR when a decision:

- is **expensive to reverse** - a datastore, a protocol, a framework, a deployment model, a
  language;
- **constrains future work** - a layering rule, a compatibility policy, a threading model, a
  security boundary;
- **was contested**, or the obvious choice was deliberately rejected;
- introduces a **deliberate trade-off** someone will later be tempted to "fix" without the
  context.

Do **not** write one for a routine choice inside an agreed design, a reversible implementation
detail, or something already stated in `ARCHITECTURE.md`.

## How

1. Copy [`TEMPLATE.md`](TEMPLATE.md) to `NNNN-kebab-title.md`, where `NNNN` is the next number.
2. Fill in every section, including the alternatives and their rejection reasons - a record with
   no alternatives is a description, not a decision.
3. Be honest in `## Consequences`. Record the **negative** consequences too; a record that lists
   only upsides is marketing and will not be trusted.
4. Commit it with the change it describes, and reference it from `ARCHITECTURE.md`.

## Immutability

**An accepted ADR is never edited to reflect a new decision.** When a decision changes, write a
**new** ADR that supersedes the old one, and update the old one's `## Status` to
`Superseded by NNNN`. The superseded file stays. Rewriting it erases the reasoning, which is the
only thing the record exists to preserve.

Correcting a typo or a broken link is fine. Changing the decision is not.

## Index

| ADR | Title | Status |
|-----|-------|--------|
| [0001](0001-record-architecture-decisions.md) | Record architecture decisions | Accepted |
