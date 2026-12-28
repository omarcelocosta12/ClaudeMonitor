# Infinity Monitor

A native macOS menu bar app that shows what is left of your Claude, ChatGPT (Codex), Gemini and ElevenLabs limits, the balance of paid APIs such as OpenRouter and DeepSeek, plus Claude Code tokens and history.
It never sees your login: no login token, no browser cookies, no telemetry.

**[See what it does](https://omarcelocosta12.github.io/InfinityMonitor/)**

![Infinity Monitor open, showing 37% left this week, with the headline "Know what's left before your AI stops"](docs/images/overview.webp)

![The menu bar with three services: Claude 37%, Gemini 92% and ElevenLabs 61% left](docs/images/menu-bar.webp)

| Light or dark, like your Mac | Colours change as a limit gets close |
|---|---|
| <img src="docs/images/light.webp" width="400" alt="The Gemini tab in light mode: session 32% used, week 8%"> | <img src="docs/images/near-limit.webp" width="400" alt="The popover near the limits: session 97% in red, week 84% in amber"> |

- **In the menu bar:** what is left of the week for each service, up to three of your choice.
- **In the popover:** a tab per service with its limits and reset times. Claude adds the model in use and today's Claude Code activity on this Mac.
- **Alerts:** optional, at the levels you choose.

### Analytics

![The analytics window: limit history, new tokens per day for thirty days and a table by model](docs/images/analytics.webp)

*Real screens of the app, with demo data.*

> Independent project, not affiliated with Anthropic, OpenAI, Google, ElevenLabs or any other service named here. Their names are their trademarks.

## Status

*Updated on 27 December 2026.*

**Working.** Checked with real accounts on an Apple silicon Mac:

- Claude session and weekly limits, and the pace of the week
- Claude Code tokens, history and model in use on this Mac
- Estimated API value of those tokens, in euros or dollars
- Gemini limits through Google's Antigravity
- ElevenLabs plan credits

**Work in progress.** In the app, but tested only against simulated answers so far:

- ChatGPT limits through Codex
- What OpenAI and Anthropic billed for their paid APIs, and ElevenLabs costs beyond the plan
- Balances of OpenRouter, DeepSeek, Kimi and Runway, and DeepL characters
- Alerts: the rules are tested, their delivery by macOS is not
- Intel Macs: not tested yet

**Coming next.** Not in this version yet:

- Daily requests of the Gemini API in all your Google Cloud projects, with a read-only key

**Not possible for now:** message limits of the ChatGPT and Gemini chat apps, and Gemini API costs. We found no official way for an app to read them.

If you use a service in the second list, [tell us whether its numbers match](https://github.com/omarcelocosta12/InfinityMonitor/issues). Never post a key.

## Install

Requires macOS 15 or later and the Xcode Command Line Tools (`xcode-select --install`). Xcode is not needed.

```bash
git clone https://github.com/omarcelocosta12/InfinityMonitor.git
```

```bash
cd InfinityMonitor && scripts/build-app.sh
```

The app is created at `dist/InfinityMonitor.app`. Move it to Applications and open it. It only appears in the menu bar.

To see session and weekly limits, you need [Claude Code](https://code.claude.com/docs) signed in with your subscription:

```bash
claude auth login
```

Then click **Turn On** in the popover. Everything else works without this.

### Other services

All of them are off until you turn them on in **Settings > Services**.

| Service | What you need | What it covers |
|---|---|---|
| ChatGPT | [Codex](https://developers.openai.com/codex) installed and signed in with ChatGPT | Codex limits of your plan. OpenAI does not report limits for chats in ChatGPT |
| Gemini | Google's [Antigravity CLI](https://antigravity.google/docs/cli/commands/usage) (`agy`) installed and signed in | Antigravity quota of your Google account. Not chats in the Gemini app |
| ElevenLabs | An API key that can read the user | Credits of your plan, and any cost beyond them |
| OpenRouter | An API key. Organizations need a management key | Credits left |
| DeepSeek | An API key | API balance left |
| Kimi | An API key from platform.kimi.ai | API balance left |
| DeepL | An API key | Characters used of the API plan. Not the translator app |
| Runway | An API key | API credits left. Not the credits of the Runway app |
| OpenAI and Anthropic paid APIs | An admin key of your organization | What the provider billed this month |

ElevenLabs credits are checked against a real account. OpenAI billing, ElevenLabs costs beyond the plan and the services in the table after it follow each provider's documentation and are tested against simulated answers, not yet against real accounts.
The ChatGPT source follows OpenAI's published protocol and is tested against a simulated Codex, not yet against a real account.
If it fails for you, please [open an issue](https://github.com/omarcelocosta12/InfinityMonitor/issues).

### Gemini API

Google applies the daily limits of the Gemini API to each project, not to the account. Infinity Monitor shows every project you choose, with one read-only key:

1. In [Google Cloud](https://console.cloud.google.com/projectcreate), create an empty project for monitoring, or pick one you have. Turn on its [Cloud Monitoring API](https://console.cloud.google.com/apis/library/monitoring.googleapis.com).
2. In its [Monitoring settings](https://console.cloud.google.com/monitoring/settings), under **Google Cloud Projects**, choose **Add projects** and select the projects whose Gemini API you use. Add new projects here later.
3. In the same project, create a [service account](https://console.cloud.google.com/iam-admin/serviceaccounts) with a single role: **Monitoring Viewer**. It can read metrics of these projects. It cannot call Gemini, spend money or change anything.
4. Open the service account, then **Keys > Add key > Create new key > JSON**.
5. In **Settings > Services > Gemini**, choose that file. The app keeps the key in the Keychain. Then delete the file.

To disconnect, remove the key in the app and delete it in Google Cloud. The app reads every 15 minutes. Google includes [1 million time series a month](https://cloud.google.com/stackdriver/pricing) at no charge for each billing account, shared with anything else that reads your metrics.

Costs are not shown: Google has no official report of Gemini API costs that a key like this can read. This source is tested against simulated answers, not yet against a real project.

## Where the numbers come from

| Data | Covers | Source | What it needs |
|---|---|---|---|
| Claude Code tokens and responses | This Mac only | `~/.claude/projects` | Nothing |
| Session and week, percent used | Your whole account | `claude -p /usage` from the installed Claude Code | Turning it on in the app and being signed in to Claude Code |
| Codex limits | Your ChatGPT plan | `codex app-server`, `account/rateLimits/read` | Turning it on |
| Gemini quota | Your Google account | `agy -p /usage` | Turning it on |
| Gemini API requests | Your Google Cloud projects | Cloud Monitoring API, `timeSeries.list`, `monitoring.read` scope | Adding a key |
| ElevenLabs credits | Your ElevenLabs account | `GET /v1/user/subscription` | An API key |
| Balances | Your account in that service | OpenRouter `GET /credits`, DeepSeek `GET /user/balance`, Kimi `GET /users/me/balance`, Runway `GET /v1/organization` | An API key |
| DeepL characters | Your API plan | `GET /v2/usage` | An API key |
| OpenAI usage and billed cost | Your API organization | Usage and Costs API | An admin key |
| Anthropic usage and billed cost | Your API organization | Usage and Cost API | An admin key |

The menu bar shows what is left of the week for up to three services, chosen in **Settings > General**. Services without a weekly limit show what is left of their allowance or balance. Limits for a single model appear only in the popover and analytics.

**New tokens** are input, output and cache writes. Every response also reads the whole conversation again from the cache, which adds up to far
more tokens at a much lower price. The app shows those cache reads separately, and includes them in the estimated cost.

**The model in use** is the one that gave the latest Claude Code response on this Mac. After ten minutes without one, the app says when it was last used.

**The pace** under the week assumes you go on at the average rate since the week began. It says whether the limit lasts until the reset, or when it would run out.

There is no context percentage, because the transcripts do not include the window size.

Anthropic does not offer token totals for a personal subscription, so the app does not guess them: tokens from claude.ai or another computer
are not included, while the percentages do count them.

**Estimated and billed are different things.** The estimate multiplies Claude Code tokens by the API list price. On a subscription, it is
not what you pay, and the app says so next to it. It can be in euros, at the daily rate of the European Central Bank, or in US dollars. The billed cost is the amount the provider reports. The app never adds them together.

## Privacy

- The database holds counts, models, costs and limits. It never holds the text of your conversations.
- The app does not read or store your logins. Claude Code, Codex and Antigravity request the limits themselves, with the accounts you are signed in to there.
- API keys are optional and stay in the macOS Keychain. The app contacts a service only if you add a key for it, and each key goes only to its own service.
- A build without an Apple signature looks like a new app to macOS each time you update. If a tab says that macOS needs your permission, click **Allow…**, then **Always Allow** in the macOS dialog. The app never opens that dialog by itself, and never sees your Mac password. A key that was read stays in memory until you quit the app.
- With estimates in euros, the default where the Mac's region uses the euro, the app reads the public exchange rate from `www.ecb.europa.eu`. It sends nothing about you. Choose US dollars to avoid it.
- The app is not sandboxed: it needs to read `~/.claude` and run `claude`, `codex` and `agy`.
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
- `Sources/InfinityMonitor`: the app.

### Maintenance

- **Prices:** the table is in `ClaudePricing.swift`, with source and date. When you change a price, change `version` too: stored estimates are then recalculated.
- **Local formats:** Claude Code transcripts are not a stable API. If they change, the adapter needs a review.
- **`usage_report`:** Anthropic marks it as experimental. The Codex and Antigravity reports can change too.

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
