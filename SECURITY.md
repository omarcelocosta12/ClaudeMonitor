# Security

Report vulnerabilities privately, through **Security > Report a vulnerability** in this repository. Do not open a public issue.

Do not include keys, credentials or Claude Code transcripts: they can contain text from your conversations.

## What the app does

- Reads `~/.claude/projects` and stores counts, models, dates and costs. It never stores the text of conversations.
- Runs `claude -p /usage` if you turn limits on. It never reads your Claude credentials.
- Keeps the admin key, if you add one, in the macOS Keychain and sends it only to `api.anthropic.com`.
