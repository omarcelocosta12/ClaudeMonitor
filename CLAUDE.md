# Infinity Monitor

Native macOS menu bar app that shows Claude, ChatGPT (Codex), Gemini (Antigravity), ElevenLabs and DeepL limits, the balance of OpenRouter, DeepSeek, Kimi and Runway, plus Claude Code usage.
Other services came back by decision on 27 December 2026, only through official sources: no cookies, no login tokens, no private endpoints.
Audience: Claude Code users, through a public GitHub repository.

## Stack
Swift 6 (strict concurrency), SwiftUI, Swift Charts, GRDB, Swift Testing. macOS 15+. SwiftPM, no Xcode project.

## Commands
- `swift build` / `swift test`
- `scripts/build-app.sh`: builds `dist/InfinityMonitor.app` (ad-hoc signed unless `SIGN_IDENTITY` is set)
- `swift run UIPreview previews`: renders every view and state to PNG

## Rules
- **The interface gets the same care as the functionality.** No placeholder components or generic charts in a finished
  phase. A UI phase closes only after reviewing renders in light and dark, including empty, loading and error states.
- Never show an invented number. Missing data says it is missing, and why.
- Estimated cost (tokens x list price) and billed cost (reported by the provider) never share a figure or a label.
- `UsageScope.device` and `.api` can describe the same calls: never add them together.
- UI text, docs, code and commits are in English (en_GB formats). Dates spell the month, never 05/12.

## Decisions
- Use `@ViewState`, not `@State`. In SDK 27 `@State` is a macro whose plugin ships only with full Xcode.
- Tests use Swift Testing because XCTest is not in the Command Line Tools.
- Claude plan limits come from the official `claude` binary (`/usage`, `usage_report`). Never read or send Claude
  OAuth credentials: Anthropic's terms do not allow third-party apps to handle them.
- Claude Code repeats a response over several transcript lines. Deduplicate by message id + request id.
- Not sandboxed: the app must read `~/.claude` and run `claude`.
- **Real values first.** The popover shows only reported or counted values: account limits (whole account, from Claude), Claude Code on this Mac
  (counted from transcripts, always labelled as this Mac) and the API bill if there is one. One estimate is allowed there by the user's decision (27 December 2026): the API value of Claude Code tokens, marked ≈, named as an estimate and as not a charge.
- Token figures lead with new tokens (`TokenCounts.new`). Cache reads are about 95% of the total and always shown apart.
- The menu bar shows what is left of the week for up to three services the user picks (first two connected by default), as one template image. Services without a week show their allowance or balance.
- The pace of the week is a projection, always worded "At this pace". On short screens only the middle of the popover scrolls.
- `swift run -c release UIPreview --bench <copy of the database>` times the repeated work.
- Prepaid services report no total, so they have a `Balance` and never a percentage or a bar. Only the latest balance is stored.
- Estimates are in dollars and shown in euros (ECB daily rate, with its date) or dollars. Bills keep their own currency.
- `fitsMenuBarWindow` makes the menu bar window follow its content. Check it with `swift run UIPreview --window`.
- **Least access, always** (user's rule, 27 December 2026): ask for the narrowest key, role and scope that works, off until the user turns it on.
- Keychain: ad-hoc builds have a new identity each time, so macOS asks for the Mac password again. Background reads are silent (`KeychainStore.read`) and each key is read once per launch. Only the **Allow…** button (`requestAccess`) may open the macOS dialog.
- Gemini API: daily requests per project and model from Cloud Monitoring, with a service account that has only Monitoring Viewer. One key covers several projects through the metrics scope of its project. Limits are per project, so there is no single percentage for the account. They never move the Gemini tab's plan figure or the menu bar. Metric and limit names are from Google's docs; not yet checked with a real project.
- Left out for lack of an official source an app can use: Gemini API costs, chats in the Gemini and ChatGPT apps. xAI needs a management key and a team id.
- Renamed from ClaudeMonitor on 27 December 2026. The bundle id, data folder and Keychain service keep the old name on purpose.
- The popover follows macOS menus: tabs, plain sections, separators, command rows, the user's accent colour for selection.
- A service's tab shows only that service. Claude Analytics is offered only on the Claude tab.
- Every service except Claude Code transcripts is off until the user turns it on. Turning one off deletes its data.
- The logo is an infinity loop, violet to blue. `swift scripts/make-icon.swift out.iconset` draws it, then `iconutil -c icns`. SF Symbols may not be used as a logo, so it is drawn in code. In the menu bar it is always whole and still: the user does not want it to follow a limit.
- No logos of the services, only SF Symbols. Screenshots in `docs/` use fixture data, never a real account.
- Website: static HTML in `docs/` (no build step), served by GitHub Pages. The page drains like a limit as it scrolls; section colours are the app's alert levels. Only real renders of the app.
- The popover names the model of the latest Claude Code response, and says "last used" after ten minutes. While the window is open it rereads transcripts every 10 s, and it stops when the window closes (`onOpen`/`onClose` in `WindowFit`, because SwiftUI keeps the closed view alive); that never counts as a refresh of the limits.
