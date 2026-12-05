# Known limitations for 1.0.0-rc1

This file records deferred scope and external verification. Tier 1 security or data-loss blockers must be fixed before release.

| Deferred item | Severity / visible consequence | Workaround |
| --- | --- | --- |
| Durable offline mutation outbox | Medium. Offline move/flag actions are not replayed automatically. | Reconnect, refresh and repeat a refused action after checking current state. |
| CONDSTORE/QRESYNC delta sync | Medium. Large mailboxes require more synchronization traffic. | Allow initial/background reconciliation to finish. |
| Per-folder coordinator refactor | Medium. Concurrency remains guarded by existing snapshots and epochs. | Refresh after a refused stale action. |
| SQLite as UI source of truth | Low. Header snapshots remain in memory. | Use supported mailbox sizes and current search. |
| UNIQUE constraint migration | Low. Identity relies on deterministic account/mailbox/UID IDs. | Refresh/rebuild the search index if results appear stale. |
| Cross-store atomic journal | Medium. Search/body caches are disposable and not one transaction with headers. | Refresh the mailbox after interrupted maintenance. |
| Full HTML5/CSS reader fidelity | Medium. A demonstrated srcset bypass activated the permitted display-markup allowlist. Sender CSS is removed; foreign/template mail renders as inert text. A broader HTML5/CSS parser remains deferred. | Use the text view or provider webmail for complex layouts; keep remote images disabled to limit tracking. |
| Gmail OAuth | Medium. Gmail connection uses an app password. | Enable provider two-factor authentication and create an app password. |
| Hosted push | Low. Live updates require the app to run. | Keep AckMail open. |
| App Sandbox / App Store | Medium. Direct app has ordinary user-process access. | Use the signed build from a trusted source and restrict integrations. |
| Notarization | Medium. macOS can warn on downloaded copies. | Follow Install.md and verify the published checksum/source. |
| Automatic updater | Low. Updates require manual installation. | Use Check for updates and replace the app manually. |
| Remappable shortcuts | Low. Built-in shortcuts are fixed. | Use the existing command palette and menu shortcuts. |
| Instruments-dependent performance work | Medium. Interactive performance targets are not certified. | Use current supported workflows; collect a sample for reproducible stalls. |
| Full localization polish | Low. Some language/catalog coverage is incomplete. | Select English or a supported completed language. |

## Additional rc1 limitations

- Low — Codex/file-only CLI quota display is unavailable under the Keychain-only credential policy. AI requests still work through the signed-in CLI; inspect quota in that tool/provider UI.
- Medium — Older backups that copied encrypted assistant history require the original history Keychain key during import. Import on the original Mac and create a new portable export before retiring that Mac. Never delete the original encrypted file/backup when import is refused.
- Medium — Exported and staged backup archives contain private text without encryption. Store them only on encrypted/protected storage, remove unneeded copies, and do not share them casually. Installed assistant history is encrypted with a local Keychain key.

- Low — Backup exports are limited to 100,000,000 bytes. Reduce local history/drafts or, with AckMail quit, retain a protected copy of the application data directory instead.
- Medium — Restore recovery archives retain newer local data and are not automatically deleted. They are private but unencrypted archives; verify the restored state before removing them, and keep them on protected storage.
- Low — Storage warnings remain visible after a recovered write. Resolve the storage issue and restart to clear the retained warning; a successful retry is independently checked before sync state advances.

- Medium — An interrupted legacy COPY-based move can refuse retry when the destination match is absent/ambiguous or changed. The source is preserved; inspect both folders in provider webmail and complete the move manually. Keep the original app data (including MoveReceipts) until resolved; evidence is local and is not exported as an offline action queue. Avoid concurrent external edits during non-atomic legacy moves.

- Medium — Servers advertising neither MOVE nor UIDPLUS cannot perform a safe targeted move. AckMail refuses archive/trash/spam/move operations on them; use provider webmail. If a completed native MOVE has no COPYUID and its Message-ID match is absent/ambiguous, undo is unavailable; move it back manually after checking the destination.

- Medium — Individual fetched message sections are limited to 64 MiB; IMAP command responses to 128 MiB, protocol lines to 1 MiB, and full flag sets to 128 tokens of at most 256 UTF-8 bytes. Oversized or malformed responses refuse without acknowledging a sync watermark. Open unusually large messages/attachments in provider webmail.

- Medium — IDLE uses a 45-second watchdog; blocking stream shutdown and catch-up made silent reconnection take 75.03 seconds in the local test. It reconciles before reconnecting. Timer polling is suppressed while a lease is acknowledged, but lease replacement still causes connection and flag-scan traffic. A message arriving in a reconnect gap may wait for catch-up; press Refresh when immediate confirmation is needed. Persistent connection pools/longer-lived health checks remain deferred performance work.

## External acceptance requiring a human

- Real-provider certification. Supply dedicated Gmail app-password, iCloud app-password, Outlook OAuth and Fastmail test accounts. Authorize synthetic send/move tests only on those accounts. The agent will first run a dedicated, explicitly scoped certification harness after its account configuration is reviewed. A safe real-provider mutation command is not yet implemented.
- Outlook refresh/revocation. Sign into a dedicated Outlook account, then revoke that account's app consent. The agent will run the scoped token-expiry/revocation regression harness once dedicated credentials exist. No command is currently available that safely selects only a supplied certification account.
- Real SMTP delivery. Supply a dedicated sender and a controlled recipient, then authorize a synthetic delivery. The agent will run a dedicated sender/recipient certification harness. The local command `python3 -B Tests/scheduled_mock_test.py` covers loopback submission only.
- Full Xcode/Instruments. Install Xcode, select it with `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`, and accept its license. The agent will run `xcrun xctrace list templates` before selecting the recorded performance workload.
- VoiceOver. Enable VoiceOver with Command-F5 and traverse accounts, list, reader, composer, Settings and AckAI using the keyboard. Report unlabeled or unreachable controls. The agent will run the local accessibility audit and reproduce reported controls when available.

External certification remains unverified. No personal account is authorized for mutation by this checklist.
