# Security

## Report a problem

Open a private report with GitHub's
[Report a vulnerability](https://github.com/michellzappa/sift/security/advisories/new)
form. Do not open a public issue for a security problem. You get an answer
within a week.

## In scope

- The Mac app, its Share extension and what they store: the library, the
  Keychain items (the Anthropic key, X and Instagram tokens, Bluesky and
  Mastodon sign-ins) and the files in iCloud Drive/Sift.
- `sift-mcp` and the Chrome helper, which ship inside the app: what an agent or
  a web page can read or change through them.
- How Sift reads untrusted input: web pages, feeds, export files from other
  apps, OPML and links from the Share sheet.
- The iPhone app and its Share extension.
- The diagnostics Worker (`telemetry/`): anything that lets a report carry
  personal data, or lets someone read or change stored reports.
- The release artifacts on GitHub Releases and the Sparkle update feed.

## Not in scope

- The sites and networks that Sift reads, Claude, iCloud and Starlings. Report
  those to their owners.
- An attacker who already controls the Mac or the iPhone.

## How the repo checks

`scripts/verify` runs gitleaks with `.gitleaks.toml` on every commit
(`.githooks/pre-commit`) and on every pull request in CI. GitHub secret
scanning covers this public repo.
