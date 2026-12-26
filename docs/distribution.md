# Distribution and notarization

The app is distributed outside the Mac App Store: it needs to read other apps' folders and run `claude`, which the store's sandbox does not allow.

## Before the first ready-to-open release

1. An Apple Developer account (99 USD per year).
2. A "Developer ID Application" certificate installed in the Keychain.
3. Notarization credentials saved in the Keychain. The command asks for the app-specific password:

```bash
xcrun notarytool store-credentials claudemonitor --apple-id "YOUR_APPLE_ID" --team-id "YOUR_TEAM_ID"
```

4. A decision on the name. "Claude" is a trademark of Anthropic: get legal advice before selling an app called ClaudeMonitor.

## Each release

```bash
SIGN_IDENTITY="Developer ID Application: NAME (TEAMID)" VERSION=1.0.0 scripts/release.sh
```

The script runs the tests, builds, signs with the hardened runtime, notarizes, staples the ticket and creates `dist/ClaudeMonitor-1.0.0.zip`.
It does not publish anything.

## Making the repository public

1. Check that there are no secrets or personal data: `gitleaks git . --log-opts=main --redact`.
2. Make it public. From here on, anyone can see and copy the code:

```bash
gh repo edit omarcelocosta12/ClaudeMonitor --visibility public --accept-visibility-change-consequences
```

3. Turn on private vulnerability reporting, which `SECURITY.md` relies on and only public repositories have:

```bash
gh api -X PUT repos/omarcelocosta12/ClaudeMonitor/private-vulnerability-reporting
```
