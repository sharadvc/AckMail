# AckMail 1.0.0

Stable release, build 3. Apple Silicon, macOS 14 or later.

## Download

Download `AckMail-1.0.0-arm64.zip` and its `.sha256` file from the [public release](https://github.com/sharadvc/AckMail/releases/tag/v1.0.0). Unzip and move AckMail.app to Applications.

The app uses local Apple Development signing and is not notarized. macOS may block the first launch. Read the [installation instructions](Install.md) before opening it.

## Included

- Multiple IMAP/SMTP accounts, conversations, search, drafts and attachments.
- AckAI with account selection, model selection and copy controls.
- Local organization, scheduled sends, snooze and follow-up reminders.
- Sync generation and action guards, safer interrupted moves, full flag reconciliation and bounded IDLE recovery.
- HTML reader protections, explicit TLS exception consent, Keychain credential storage and privacy-safe diagnostics.

## Changes from 1.0.0-rc1

- Set the stable version to 1.0.0 and the build number to 3.
- Publish source and signed downloads in the public AckMail repository.
- Replace the README with download, setup, privacy and support instructions.

## Verification and limits

Release checks cover the release build, local regressions, Rust tests, signed bundle and bundled headless tests. The preceding code revision passed 26 disposable Dovecot scenarios; this release changes version metadata and documentation, not mail behavior.

Real-provider certification, full VoiceOver acceptance and Instruments performance measurements remain unverified. Offline mutation replay, delta sync, Intel binaries and automatic updates are not included. Read [known limitations](KNOWN_LIMITATIONS.md) for consequences and workarounds.

## Updating and reporting problems

Quit AckMail before replacing the app. Application data and Keychain entries are preserved; make a backup before upgrading. Exported backups are unencrypted and must be protected.

Report reproducible problems in [GitHub Issues](https://github.com/sharadvc/AckMail/issues). Do not attach private mail, credentials or backup files. See [Support.md](Support.md) for privacy-safe diagnostics and recovery.
