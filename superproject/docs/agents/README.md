# Agent briefs

Harness-neutral role briefs for the steps in rule 07: plan, build, fix the gate, review, sync
docs, verify, integrate and explore. Each brief is a short, self-contained instruction set for one
role.

| Brief | Kind | Tools | Use for |
|-------|------|-------|---------|
| [planner](planner.md) | planner | read-only | Phases of vertical slices and the smallest tasks, before any code |
| [tdd-builder](tdd-builder.md) | builder | edit | One task: failing test first, then the minimum implementation |
| [gate-fixer](gate-fixer.md) | builder | edit | A format, lint, type or build failure the change caused |
| [code-reviewer](code-reviewer.md) | reviewer | read-only | Correctness, design, comment and type-design review of a range |
| [test-reviewer](test-reviewer.md) | reviewer | read-only | Whether the tests prove the behaviour and respect the scope rule |
| [error-handling-reviewer](error-handling-reviewer.md) | reviewer | read-only | Silent failures: swallowed errors, hiding fallbacks, unbounded retries |
| [security-reviewer](security-reviewer.md) | reviewer | read-only | Boundary flaws and privacy leaks (rules 14 and 32) |
| [doc-sync](doc-sync.md) | builder | edit | Docs a phase invalidated, in the same change set |
| [commit-reviewer](commit-reviewer.md) | reviewer | read-only | One task per commit, matching paths, clean messages |
| [verifier](verifier.md) | verifier | read-only | Running the merged sha and reporting the mode actually achieved |
| [integrator](integrator.md) (multi-session profile) | integrator | edit | Merge commits for a batch on a throwaway branch in its own worktree, proved green; never pushes |
| [explorer](explorer.md) | explorer | read-only | Optional read-only orientation in unfamiliar code |

## How briefs are used

- The briefs here are the source. They name no harness, vendor or model.
- `tools/gen-agents.sh` generates each harness's wrapper files from them; `--check` fails on
  drift between a brief and its generated wrapper. Edit the brief, never the wrapper.
- Tool scoping does the safety work: read-only roles (planner, reviewers, verifier, explorer)
  get read-only tools, so they cannot edit even if told to. Only `tdd-builder`, `gate-fixer`
  and `doc-sync` may edit, and none of them commits; the owning session does. The one exception
  is the `integrator`: it makes a batch's merge commits in its own worktree on the coordinator's
  instruction, edits a file only to resolve a merge conflict (a derived artefact is regenerated;
  a conflict in a unit's code goes back to its builder), and never pushes.
- There is one generic reviewer plus stack checklists in `packs/`, instead of one agent per
  language. A project names the packs it uses in `CODE_STYLE.md`.
- A reviewer takes a named range `<base>..<sha>`, never the working tree, reads every file at
  `<sha>`, and a builder never reviews its own work (rule 07). Each reviewer brief's "Allowed
  tools" section forbids edits, builds and test runs, so a review cannot read or run the wrong
  tree.

## Models

See [`models.md`](models.md) for which capability tier suits each role.

## Credit

Adapted from the ECC agent catalogue (MIT licence); every brief was rewritten to this
template's rules.
