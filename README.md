# ClaudeMonitor

A native macOS menu bar app for Claude and Claude Code usage: what is left of your session and week, plus tokens and history.
It never sees your login: no login token, no browser cookies, no telemetry.

**[See what it does](https://omarcelocosta12.github.io/ClaudeMonitor/)**

<img src="docs/popover.png" width="372" alt="Popover with session and weekly limits, and a token chart. Demo data.">

*Image with demo data.*

> Independent project, not affiliated with Anthropic. "Claude" is a trademark of Anthropic.

## Install

Requires macOS 15 or later and the Xcode Command Line Tools (`xcode-select --install`). Xcode is not needed.

```bash
git clone https://github.com/omarcelocosta12/ClaudeMonitor.git
```

```bash
cd ClaudeMonitor && scripts/build-app.sh
```

The app is created at `dist/ClaudeMonitor.app`. Move it to Applications and open it. It only appears in the menu bar.

To see session and weekly limits, you need [Claude Code](https://code.claude.com/docs) signed in with your subscription:

```bash
claude auth login
```

Then click **Turn On** in the popover. Everything else works without this.

## Where the numbers come from

| Data | Covers | Source | What it needs |
|---|---|---|---|
| Claude Code tokens and responses | This Mac only | `~/.claude/projects` | Nothing |
| Session and week, percent used | Your whole account | `claude -p /usage` from the installed Claude Code | Turning it on in the app and being signed in to Claude Code |
| Anthropic usage and billed cost | Your API organization | Usage and Cost API | An admin key |

The menu bar shows what is left of the tightest limit, session or week. Limits for a single model appear only in the popover and analytics.

**New tokens** are input, output and cache writes. Every response also reads the whole conversation again from the cache, which adds up to far
more tokens at a much lower price. The app shows those cache reads separately, and includes them in the estimated cost.

There is no context percentage, because the transcripts do not include the window size.

Anthropic does not offer token totals for a personal subscription, so the app does not guess them: tokens from claude.ai or another computer
are not included, while the percentages do count them.

**Estimated and billed are different things.** The estimate multiplies Claude Code tokens by the API list price. On a subscription, it is
not what you pay, so it appears only in analytics. The billed cost is the amount the Anthropic API reports. The app never adds them together.

## Privacy

- The database holds counts, models, costs and limits. It never holds the text of your conversations.
- The app does not read or store your Claude credentials. Claude Code itself requests the limits, with the account you are signed in to there.
- The admin key is optional and stays in the macOS Keychain. The app contacts `api.anthropic.com` only if you add one.
- The app is not sandboxed: it needs to read `~/.claude` and run `claude`.
- There is no telemetry.
- Data is stored in `~/Library/Application Support/ClaudeMonitor`. You can delete it in Settings > Data.

## Development

```bash
swift test
```

```bash
swift run UIPreview previews
```

The second command renders every screen and state with fixture data. `swift run UIPreview --live` imports your real history into a temporary
database and prints the totals.

- `Sources/MonitorCore`: models, storage and one adapter per source (`UsageAdapter`).
- `Sources/MonitorUI`: theme, components, popover, analytics and settings.
- `Sources/ClaudeMonitor`: the app.

### Maintenance

- **Prices:** the table is in `ClaudePricing.swift`, with source and date. When you change a price, change `version` too: stored estimates are then recalculated.
- **Local formats:** Claude Code transcripts are not a stable API. If they change, the adapter needs a review.
- **`usage_report`:** Anthropic marks it as experimental.

### Website

The page is static, in `docs/`, and GitHub Pages serves it from `main`. Its screenshots come from
`PREVIEW_SCALE=4 swift run UIPreview previews`. The typeface is Rethink Sans (SIL Open Font License, included in `docs/assets`).

## Releasing

See [docs/distribution.md](docs/distribution.md).

## Security

To report a vulnerability, see [SECURITY.md](SECURITY.md).

## License

MIT, see [LICENSE](LICENSE). GRDB.swift is also MIT. The icons are SF Symbols, which Apple allows in apps for its platforms. The app icon was
designed for this project.
