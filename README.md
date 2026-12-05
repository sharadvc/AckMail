<div align="center">
  <img src="Assets/BoopLogo.png" alt="AckMail" width="88" />

# AckMail

**Your mail, in a native Mac app.**

A focused inbox for multiple accounts, with an assistant, thoughtful shortcuts, and privacy controls close at hand.

![Platform](https://img.shields.io/badge/platform-macOS%2014%2B-222222?style=flat-square&logo=apple)
![Built with Swift](https://img.shields.io/badge/built%20with-Swift%20%2B%20Rust-F05138?style=flat-square&logo=swift&logoColor=white)

</div>

---

## A calmer place for your inbox

AckMail brings your accounts into one native workspace. Read and reply in conversation, search across accounts, organize messages, and keep useful actions within reach—from the main window to the notch.

- **One inbox, multiple accounts.** Connect supported providers or a custom IMAP account, switch accounts, and browse provider folders.
- **An assistant that works with your mail.** Ask AckAI to search, summarize, and help draft replies. Assistant providers and account access are configured in Settings.
- **Organize the way you work.** Use Primary, Updates, and Promos views, local labels and category corrections, rules, snooze, follow-up reminders, and scheduled sends.
- **A native Mac experience.** SwiftUI and AppKit power the window, menu bar, keyboard shortcuts, and optional notch notifications, including verification-code copying.
- **Controls for your data.** Credentials are stored in macOS Keychain. Remote images are controlled in the reader, and connection history is available in Settings.

First-run setup guides account connection, detects installed AI CLIs without copying their credentials, and shows actual inbox/history sync status. Optional AI tests contain no email. See [setup and sorting behavior](Docs/SetupAndSorting.md).

Importance is independent of category: user corrections, account stars and direct conversation/request signals determine the Important view. Message menus explain the estimate and let you correct it. Uncertain messages are not automatically sent to Junk.

Automatic categories use local rules and can be corrected per message. AckMail labels and corrections are local to the Mac; they do not currently sync to the mail provider.

The composer saves a private local recovery draft. New mail uses IMAP IDLE with polling fallback, and catches up after sleep or a network change. Undo Send is configurable in Settings → General → Mail. Calendar invitations can be added to a system calendar with write-only permission.

See the [desktop feature comparison](Docs/ByteMailParity.md) for implemented capabilities and remaining gaps. Local regression checks can be run after a release build with `python3 Tests/local_regressions.py`.

## Get started

### Requirements

- macOS 14 or later
- Xcode command-line tools and Swift 5.9 or later
- Rust and Cargo
- Python 3 for local tests, diagnostics and packaging
- Mail account credentials or an available provider sign-in flow

### Build and run

```sh
git clone https://github.com/sharadvc/AckMail.git
cd AckMail
./build.sh
open -a "$HOME/Applications/AckMail.app"
```

The build script compiles the Rust core and Swift app, assembles an app bundle in `~/Applications`, and signs it with an available Apple Development identity. If no identity is available, it uses ad-hoc signing; Keychain access may need to be authorized again after rebuilding.

For this **1.0.0-rc1 (build 2)** local release, create a new output directory and run `bash release.sh /absolute/new/output/AckMail-1.0.0-rc1-build2.zip`. It produces a locally signed app, ZIP and SHA-256 file. No online distribution acceptance is performed. Use `ACKMAIL_SIGN_IDENTITY=-` for explicit ad-hoc signing, or a valid Apple Development identity hash to select a local certificate. Existing artifacts are preserved.

Read [installation and un-notarized-app instructions](Docs/Install.md), the [release gates](Docs/Release_Checklist.md), [support/recovery/diagnostics](Docs/Support.md), and [known limitations](Docs/KNOWN_LIMITATIONS.md). Real-provider certification, full Xcode/Instruments profiling and human VoiceOver acceptance remain unverified.

## Everyday workflows

| What you want to do | Where to start |
| --- | --- |
| Connect an account | **Settings → Accounts** or **Add account** in the sidebar |
| Search mail | Use the search field or the command palette |
| Correct a category or manage labels | Open a message’s more-actions menu, or right-click it in the list |
| Configure AckAI | **Settings → AI Assistant** |
| Configure notch notifications | **Settings → Notch** |
| See connection history | **Settings → Connections** |
| Back up settings and local data | **Settings → General → Backup and restore** |

## Backups and privacy

The in-app backup includes account configurations, settings, assistant history, snoozes, reminders, scheduled messages, and local labels. **It is unencrypted and contains private information**—store it in a protected location. Enable **FileVault** in macOS System Settings → Privacy & Security to protect local mail, drafts and backups when your Mac is powered off or its storage is accessed offline. FileVault does not protect an exported file after you share it or copy it to an unencrypted device. Passwords, tokens, cached email bodies, and provider-hosted mail are not included. Accounts may require sign-in after restoring on another Mac.

Restore is applied on the next app launch. Restored scheduled messages are paused for review before they can be sent. This Git repository is a backup of the **source code**, not a backup of your mailbox or Keychain.

AckMail connects to mail providers and other services you configure. Assistant providers, optional sender-photo services, and remote images have their own data flows; review the relevant settings before enabling them.

## Project layout

```text
Sources/Boop/          SwiftUI, AppKit, mail, assistant, and persistence code
Assets/                App icons, mascot, provider artwork, and localizations
Tests/                 Local IMAP fixtures and mock tests
rust/boop-core/        Rust core and Swift bridge support
build.sh               Release build, app assembly, and signing
```

## Local checks

```sh
cargo test --manifest-path rust/boop-core/Cargo.toml
swift build -c release
.build/release/AckMail --featuretest
.build/release/AckMail --backuptest
python3 Tests/move_mock_test.py
```

The IMAP fixtures in `Tests/` are local mock servers and do not require mail credentials. Some checks depend on a release build and the Rust library produced by `./build.sh`.

---

<div align="center"><sub>Built for a more considered way to handle email.</sub></div>

AckMail stores account passwords, OAuth access/refresh tokens, API keys and history-encryption keys in macOS Keychain. It does not read plaintext CLI credential files for quota display. External AI CLI tools manage their own sign-in and storage independently; Codex quota is unavailable when no supported Keychain source exists. Claude quota uses a non-interactive Keychain lookup only.
