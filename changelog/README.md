# Changelog updates

Sift follows the factory
[changelog standard](https://github.com/michellzappa/factory/blob/main/standards/changelog.md).
One visible change is one file in `changelog/updates/`. Write it in the same
PR as the change. Never edit `CHANGELOG.md`: the release cut writes it.

Name the file `YYYY-MM-DD-slug.md` with today's date and a slug no other
session picks (the issue number helps):

```markdown
---
id: 2026-12-30-48-shared-with-you
date: 2026-12-30
kind: new
platforms: [mac, ios]
refs: [sift#48]
---

**See the links friends sent you.** Turn on Shared with You in Settings >
Inputs to list the reels and videos in your messages.
```

- `kind`: `new`, `improved`, `fixed` or `removed`.
- `platforms`: `mac`, `ios` (the iPhone app) or both. A change in `sift-mcp` or
  the Chrome extension is `mac`.
- `refs`: issues and PRs as `sift#12`, or `[]`.
- Never write `version`. The release cut stamps it.
- The body starts with a bold headline that says what a person sees. Then at
  most a few short sentences. Plain English, active voice, no em dashes, no
  issue numbers or internal paths in the text.

A change that nobody sees (a refactor, tests, CI, docs, scripts) needs no
file. Put the line `Changelog: none` in the PR body or a commit message.

Checks: `node vendor/factory/changelog.mjs --check` (format) and
`node vendor/factory/changelog.mjs --require origin/main` (a PR that changes
app code, see `appPaths` in `config.json`, adds an update). `scripts/verify`
runs both.
