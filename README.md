<div align="center">
  <img src="Assets/BoopLogo.png" alt="AckMail" width="88" />

# AckMail

Email for macOS, built with SwiftUI, AppKit and Rust.

[Download 1.0.4 (DMG)](https://github.com/sharadvc/AckMail/releases/download/v1.0.4/AckMail-1.0.4-arm64.dmg) · [Download 1.0.4 (ZIP)](https://github.com/sharadvc/AckMail/releases/download/v1.0.4/AckMail-1.0.4-arm64.zip) · [All releases](https://github.com/sharadvc/AckMail/releases)

</div>

## Download and install

**AckMail 1.0.4, build 7** is the stable release. The download requires **Apple Silicon and macOS 14 or later**. Intel users need to build from source on an Intel Mac. Intel builds and graphical testing on macOS 14 remain unverified.

1. Download the [DMG installer](https://github.com/sharadvc/AckMail/releases/download/v1.0.4/AckMail-1.0.4-arm64.dmg) or [ZIP archive](https://github.com/sharadvc/AckMail/releases/download/v1.0.4/AckMail-1.0.4-arm64.zip) and its matching `.sha256` file from [GitHub Releases](https://github.com/sharadvc/AckMail/releases/tag/v1.0.4).
2. In the download folder, verify the checksum:
   - DMG: `shasum -a 256 -c AckMail-1.0.4-arm64.dmg.sha256`
   - ZIP: `shasum -a 256 -c AckMail-1.0.4-arm64.zip.sha256`
3. Open the DMG (or unzip the ZIP) and drag `AckMail.app` to `/Applications`.
4. Open the app and add an account in **Settings → Accounts**.

The app is signed with a local Apple Development identity and is **not notarized**. macOS may block the first launch. Follow [Install.md](Docs/Install.md) for the opening steps and their security trade-off. A checksum checks download integrity; it does not replace trusting the publisher.

## Features

- Multiple email accounts, provider folders and threaded conversations.
- Compose with recipient autocomplete, reply/reply-all, forward, attachments, local drafts and scheduled sends.
- Local and server search, read/star flags, archive, move, spam and trash actions.
- Local labels, categories, rules, snooze and follow-up reminders.
- AckAI for parallel mail search, reading, summaries, Cc/Bcc & reply-all drafts, and batch-approved mail actions with selectable account scope and native approval.
- Keyboard shortcuts, a command palette, dark mode, optional notch alerts with read-only mail previews, and opt-in macOS Notification Center alerts.

All mail providers use IMAP and SMTP. Gmail, iCloud, Yahoo, AOL, Fastmail and Zoho use provider app passwords. Outlook uses OAuth2. Proton requires Bridge; custom IMAP/SMTP servers can be configured manually. Real-provider certification, including Outlook refresh/revocation and SMTP delivery, remains unverified for this release.

New-mail updates use IMAP IDLE with polling fallback and catch-up after sleep or network changes. Local labels and category corrections do not sync to the provider. Offline mutations are refused rather than queued for replay. Servers without both MOVE and UIDPLUS cannot safely move messages; use provider webmail for those actions.

Read the full [known limitations](Docs/KNOWN_LIMITATIONS.md) before relying on the app for important mail. Local automated tests and disposable Dovecot checks have passed; full VoiceOver and Instruments acceptance remain unverified. The 1.0.4 label does not imply provider certification.

## Privacy and backups

Passwords, OAuth tokens, API keys and assistant-history encryption keys are stored in macOS Keychain. External AI command-line tools manage their own sign-in. Review account access and provider settings before using AckAI with private mail.

Scripts are disabled in the HTML reader. Remote images are blocked by default; enabling them may expose reading activity to the sender. Keep TLS certificate validation enabled; unencrypted IMAP/SMTP is restricted to explicit loopback addresses. Saved attachments strip Unicode bidirectional spoofing characters, warn on executable extensions, and are marked with macOS Gatekeeper quarantine metadata. Meeting invite cards validate exact HTTPS meeting hosts, and links in HTML mail or AckAI responses strip unsafe URL schemes and require confirmation before opening. MCP write requests require explicit settings opt-in plus a separate native approval prompt per action. Cloud AI prompts redact API keys, bearer tokens, PEM private keys, JWTs, OTP codes, and temporary passwords before transmission. Removing an account clears its Keychain credentials, cached mail, offline bodies, search index rows, snoozes, follow-up reminders, drafts, and MCP/AckAI allowlist entries.

**Exported backups are unencrypted and contain private information.** Store them securely. Backups include settings and local workflow data, but exclude passwords, tokens, cached email bodies and provider-hosted mail. Restored scheduled messages are paused for review. Accounts may need sign-in on another Mac.

Enable **FileVault** in macOS System Settings → Privacy & Security to protect local mail, drafts and backups while the Mac is powered off. It does not protect exported files after you share them or copy them to unencrypted storage.

## Help and updates

- [Installation](Docs/Install.md)
- [Backup, restore and privacy-safe diagnostics](Docs/Support.md)
- [Known limitations](Docs/KNOWN_LIMITATIONS.md)
- [1.0.4 release notes](Docs/Release_1.0.4.md)

Choose **AckMail → Check for updates** to open the public releases page. Updates are installed manually. Quit AckMail before replacing the app; replacing the bundle preserves application data and Keychain items. Back up before upgrading.

Report bugs through [GitHub Issues](https://github.com/sharadvc/AckMail/issues). Include the app version, macOS version and steps to reproduce. Do not post emails, credentials or private backups.

## Build from a source checkout

The source is available under the MIT license. Clone it before running the build commands.

Requirements: macOS 14+, Xcode command-line tools with Swift 5.9+, Rust/Cargo and Python 3.

```sh
git clone https://github.com/sharadvc/AckMail.git
cd AckMail
bash build.sh
```

The script builds Swift and Rust, installs `~/Applications/AckMail.app` and signs it with an available Apple Development identity. It falls back to ad-hoc signing if none is available. Ad-hoc builds have no developer identity and use a library-validation exception for the bundled Rust library; Keychain access may need authorization after rebuilding.

```sh
swift build -c release
python3 -B Tests/local_regressions.py
cargo test --locked --manifest-path rust/boop-core/Cargo.toml
mkdir -p dist
ackmail_output=$(mktemp -d "$PWD/dist/1.0.4.XXXXXX")
bash release.sh "$ackmail_output/AckMail-1.0.4-arm64.zip"
```

See [release checks](Docs/Release_Checklist.md) and [engineering decisions](Docs/Decisions.md).

## Source layout

| Path | Contents |
| --- | --- |
| `Sources/Boop/` | App UI, mail protocols, sync, assistant and persistence |
| `rust/boop-core/` | Native helper library |
| `Assets/` | Icons, provider artwork and localizations |
| `Tests/` | Local protocol fixtures, regression tests and Dovecot scenarios |
| `Docs/` | User help, release checks and engineering notes |

## License

[MIT](LICENSE).
