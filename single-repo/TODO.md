# Project Tasks & Context

## Contexts
- **[C1]**: `<The overarching goal or prompt this cluster of work serves.>`
  * Details: `<Requirements, caveats, constraints, and anything a later reader needs to act
    without re-asking. Prefer detail over brevity.>`

## Current
- [ ] `<A task actively in progress.>` *(Context: [C1])*
  * *Note: `<<FILL: caveat, blocker, or detail>>`*

## Later
- [ ] `<A deferred task, piece of debt, or cleanup.>` *(Context: [C1])*
- [ ] Guard parity for other agents: the prompt guard and the command guard are wired for Claude
  Code only (`.claude/settings.json`); no equivalent is built for Cursor or any other agent, so
  for them the rule files, backed only by the git hooks, are the enforcement. Not built because
  the hook events such a guard would need could not be confirmed from Cursor's own documentation.
  Revisit when they can.
