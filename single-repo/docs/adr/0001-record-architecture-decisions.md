# 0001 - Record architecture decisions

We will record significant architectural decisions in this repository as Architecture Decision
Records, one file per decision, committed alongside the change they describe.

## Status

Accepted

Date: `<YYYY-MM-DD>`

Deciders: `<<FILL: who agreed to this>>`

## Context

`ARCHITECTURE.md` documents what the system is: its topology, module layout, and contracts. It
deliberately does not explain **why** each of those is the way it is, because a document that
mixes current-state description with historical reasoning becomes unreadable as both.

The reasoning is nevertheless the most perishable and most valuable knowledge the project holds.
It lives in chat logs, pull request threads, and people's memories - all of which are unsearchable
a year later, and all of which leave when a person does.

The recurring failure this causes is specific: an engineer encounters a constraint with no visible
rationale, concludes it is accidental, and removes it - reintroducing the problem it existed to
prevent. This is more expensive than the original decision was.

## Decision

We will keep Architecture Decision Records in `docs/adr/`, one Markdown file per decision, named
`NNNN-kebab-title.md` with a monotonically increasing number.

An ADR is required when a decision is expensive to reverse, constrains future work, was contested,
or introduces a deliberate trade-off that someone will later be tempted to "fix". It is not
required for routine choices inside an already-agreed design.

Each record uses [`TEMPLATE.md`](TEMPLATE.md): status, context, decision, consequences - including
the negative ones - and the alternatives considered with their rejection reasons.

**Accepted records are immutable.** When a decision changes, a new ADR supersedes the old one and
the old one's status is updated to point at it. The superseded file is never deleted or rewritten.

## Consequences

### Positive

- The reasoning behind constraints survives the people who established them.
- A newcomer can understand not just the shape of the system, but why alternatives were rejected,
  without asking anyone.
- Revisiting a decision starts from what was actually considered, rather than from scratch.
- Writing the record forces the alternatives to be articulated at decision time, which
  occasionally changes the decision.

### Negative

- Every significant decision costs additional time to document.
- Records go stale if superseding is not disciplined, and a stale record is worse than none
  because it is confidently wrong.
- There is a judgment call about what meets the bar, and it will sometimes be got wrong in both
  directions.

### Neutral

- `docs/adr/` becomes another directory to keep current, and its index another table to maintain.
- `ARCHITECTURE.md` gains a `## Decisions` section linking the records.

## Alternatives considered

### Explain reasoning inline in `ARCHITECTURE.md`

Keeps everything in one file. Rejected: it conflates current state with history, so the document
grows without bound and neither purpose is served well. It also has no mechanism for recording a
decision that was later reversed - the reasoning simply disappears in an edit.

### Rely on commit messages and pull request discussion

Zero additional process, and the reasoning is captured where the change happens. Rejected: it is
effectively unsearchable at the granularity that matters, it is scattered across a platform that
may not outlive the repository, and it mixes decision-level reasoning with line-level review
comments.

### An external wiki or documentation site

Richer formatting and easier browsing. Rejected: it is not version controlled with the code, so it
drifts silently and cannot be reviewed in the same change set as the decision it describes -
which is the discipline that keeps documentation honest here.

### Do nothing

The status quo: reasoning lives in memory and chat. Rejected for the reason given in the context -
it is the failure mode that already costs the most.

## Follow-up

- Add a `## Decisions` table to `ARCHITECTURE.md` linking every accepted record.
- Revisit if the record count grows large enough that the flat index becomes hard to navigate;
  grouping by area would then be worth its own ADR.

## References

- Michael Nygard, "Documenting Architecture Decisions" (2011).
