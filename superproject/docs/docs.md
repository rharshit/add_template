# Docs

Index of the workspace-root `docs/` folder: cross-product auxiliary documentation - a system vision,
workspace-wide good-to-knows, or a temporary note that spans products. Everything here is committed
and curated; a document is added or removed **only with the user's approval**, and a stale document
is removed. Each product keeps its own `docs/docs.md`. See
[`../.cursor/rules/03-doc-style.mdc`](../.cursor/rules/03-doc-style.mdc).

## Documents

| Document | Contains |
|----------|----------|
| [`adr/`](adr/) | Cross-product Architecture Decision Records (see its own `README.md` index) |
| [`decisions.md`](decisions.md) | The owner's decisions, verbatim and dated, in one `D-<n>` id space |
| [`release-readiness.md`](release-readiness.md) | What must be demonstrable for the next release, with owner and evidence per row |
| [`process-metrics.md`](process-metrics.md) | Lead time, change-failure rate, red-to-green time and test-run cost, measured from git and the ledger |
| [`agents/`](agents/README.md) | Harness-neutral agent briefs for each workflow step, the model table, and the stack packs |

Profile folders, present only when their profile was applied: [`spec/`](spec/README.md) (spec),
`work/` (multi-session). Add any other document only with the user's approval, and record it here.
