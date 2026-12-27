# Security

Report vulnerabilities privately, through **Security > Report a vulnerability** in this repository. Do not open a public issue.

Do not include keys, credentials or Claude Code transcripts: they can contain text from your conversations.

## What the app does

- Reads `~/.claude/projects` and stores counts, models, dates and costs. It never stores the text of conversations.
- Runs `claude -p /usage` if you turn limits on. It never reads your Claude credentials.
- Runs `codex app-server` and `agy -p /usage` if you turn those services on. It never reads their credentials.
- Keeps API keys, if you add them, in the macOS Keychain. Each key goes only to its own service: `api.anthropic.com`, `api.openai.com`, `api.elevenlabs.io`, `openrouter.ai`, `api.deepseek.com`, `api.moonshot.ai`, `api.deepl.com` or `api-free.deepl.com`, `api.dev.runwayml.com`. Redirects are refused.
- Reads the public euro rate from `www.ecb.europa.eu` while estimates are shown in euros.
