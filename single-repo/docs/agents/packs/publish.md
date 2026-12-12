# Publish pack

Pre-publish scan of a whole repository history before it, or a package from it, becomes public.

## When a project names this pack

A project names this pack in its `CODE_STYLE.md` when it may publish source: opening a repository,
pushing to a public mirror, or releasing a package whose source or history is visible. Rule 14,
item 13 requires the scan to cover the **whole history**, not the tip: a secret removed three
commits ago is still published. The scan is read-only and independent of whoever prepared the
release. It reports PASS, PASS WITH WARNINGS or FAIL; it never edits a file, rewrites history or
pushes. Treat every matched value as sensitive: report the pattern, the file, the commit and the
line, never the secret itself.

## Diagnostic commands

```bash
git log --oneline | wc -l
git rev-list --all | wc -l
git log -p --all --no-color > "$(mktemp)"        # history dump, kept outside the tree
git grep -nIE "AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----" $(git rev-list --all)
git ls-files | grep -E "\.(pem|key|p12|pfx|jks|map)$|^\.env|credentials|secrets/"
git grep -nIE "(/Users|/home)/[A-Za-z][A-Za-z0-9_-]*/" -- .
```

Use the project's own scanner or the secret-scanning tool named in `tools/gate.conf` when there is
one, and run it over all refs. Delete the history dump when done. Never paste a found secret into a
report, a ticket or a chat.

## Checklist

### CRITICAL

- Credential in any commit on any ref: API key, token, password, private key block, signed URL,
  database URL with a password, cloud access key (any match is FAIL even when the file is clean now).
- Tracked file that should never exist: environment files with values, key or certificate files,
  service-account files, source maps, session or cache directories, local agent settings.
- Internal hostname, internal URL, private IP range or internal registry address in code, config,
  docs, comments, fixtures or images.
- Personal data: personal email address, phone number, a real person's name in a fixture or log,
  customer or tenant data in a seed, test or screenshot (rule 32).
- Absolute path of a specific user's home directory, or a reference to a private secrets folder.
- A history rewrite or a fresh-history decision not taken yet when any of the above is in history:
  the finding is a blocker until the owner decides.

### HIGH

- Licence missing: no `LICENSE`, or source files whose headers disagree with it, or a vendored
  component whose licence is incompatible or unstated.
- Template environment file missing or incomplete: every variable the code reads is documented
  with a placeholder.
- Compose, deployment or CI files with hardcoded values instead of variable references.
- Binary or opaque files (spreadsheets, documents, embedded databases, archives) that a text scan
  cannot read: list them for a person to open, and count them; an unknown count is not zero.
- Commit author or committer emails that identify a private person or machine, where the project
  has chosen to publish history.
- Issue, ticket or discussion links to a private tracker.

### MEDIUM

- High-entropy strings in configuration needing a manual look.
- Comments naming people, customers, internal teams or machines.
- Large generated artefacts or build output committed to history.
- Dependency manifests pointing to a private registry or a local path.

## Common false positives

- Documentation placeholders (`example.com`, `user@example.invalid`, `0.0.0.0`, `192.0.2.x`).
- Test fixtures with obviously fake credentials the project marks as such, when a scanner allowlist
  entry says why.
- Public documentation URLs and the licence text's own contact lines.
- Hashes of public content (lockfile integrity values) that look high-entropy.
