# Known limitations for 1.0.4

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
| Unencrypted mail transport | Remote IMAP and SMTP connections require TLS or STARTTLS. Plaintext is limited to numeric loopback addresses (`127.0.0.1` or `::1`). | For a local bridge configured without TLS, use a numeric loopback address; otherwise enable TLS or STARTTLS. |
| Hosted push | Low. Live updates require the app to run. | Keep AckMail open. |
| App Sandbox / App Store | Medium. Direct app has ordinary user-process access. | Use the signed build from a trusted source and restrict integrations. |
| Notarization | Medium. macOS can warn on downloaded copies. | Follow Install.md and verify the published checksum/source. |
| Automatic updater | Low. Updates require manual installation. | Use Check for updates and replace the app manually. |
| Remappable shortcuts | Low. Built-in shortcuts are fixed. | Use the existing command palette and menu shortcuts. |
| Instruments-dependent performance work | Medium. Interactive performance targets are not certified. | Use current supported workflows; collect a sample for reproducible stalls. |
| Full localization polish | Low. Some language/catalog coverage is incomplete. | Select English or a supported completed language. |

## Additional limitations

- High — MCP's optional write requests are disabled by default, including for users of the older write setting. Provider drafts, sends, moves and read-status changes now have a native per-action approval implementation, but its on-screen behavior and accessibility still require human macOS acceptance. A client-supplied confirmation flag alone is not approval.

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

- Medium — No user-facing single-folder cache reset is implemented. Use Refresh first. For persistent cache problems, the quit-first full-cache quarantine in Support.md preserves all original files and requires a complete backup; it resyncs all accounts.
- Low — The locally produced artifact is arm64, targeting macOS 14+. Intel builds and graphical operation on macOS 14 have not been run here. Build on Intel for an Intel artifact; use the tested host for this release.
- Low — Hosted CI is configured but its remote execution is unverified until the workflow runs. Local release/local/Rust gates are the acceptance evidence for this artifact.

- Medium — Ad-hoc builds have no developer identity and use a library-validation exception for their bundled Rust library. Prefer the Apple Development-signed artifact; verify its source/checksum and retain normal certificate validation for mail.

## Tier 2 acceptance not included in 1.0.4

- Low — Recipient autocomplete improvements were not started. Enter and review recipient addresses manually.
- Medium — Notification Center delivery/permission/click-through acceptance was not started. Keep AckMail open and use its existing in-app/notch alerts; do not rely on OS notifications for urgent mail.
- Medium — A full accessibility-label and human VoiceOver pass is unverified. Use existing keyboard/menu actions and report unreachable controls with the Support.md procedure.
- Low — Additional sync empty/loading/error presentation polish was not started. Use the account connection status, visible errors and Refresh; cached mail remains available during outages.

## External acceptance requiring a human

Real-provider certification (including Outlook token refresh/revocation and SMTP delivery), full Xcode/Instruments measurements and a human VoiceOver pass remain **unverified**. Exact human steps and follow-up commands are in [Support.md](Support.md#external-acceptance-requiring-a-human). They do not block the release artifact. Current automated mutations are authorized only against disposable Dovecot; no personal mailbox is authorized.

## Native notch preview

The preview displays original plain text (including text extracted from HTML), not sender HTML layout. It shows at most 200,000 characters with an explicit notice for longer mail. Open attachments in AckMail. The separate NotchKit relay remains metadata-only. Pointer/focus behavior and VoiceOver acceptance of the new popup need a manual Mac check; preview read/identity/reset/cancellation behavior is covered by Tests/notch_preview_test.py.

## AckAI 1.0.4 audit disposition

- Medium: Native tool results still use text internally. Tool cards show a neutral response indicator rather than inferring verified success. Read the native result; check Scheduled or the destination folder before retrying an uncertain action. A typed outcome migration is unfinished.
- Low: Legacy relationship/style memory is excluded from prompts because it has no account provenance. Account-scoped memory is not implemented. Supply the relevant context explicitly in the selected account scope.
- Low: Automatic triage, pre-drafting and daily background briefs are unavailable. Their disconnected settings have been removed. Ask AckAI for a review when needed.
- Low: Saved rules are templates and do not automatically change mail. Apply the corresponding action explicitly and review native approval.
- Low: AckAI has no dedicated star/unstar, reply-all, CC/BCC, original-file attachment forwarding on new sends, or archive-undo tool. Use the native mail/composer controls for these tasks; inspect recipients and attachments there before sending.
- Medium: Reopened/restored conversations remain viewable, but a new request starts fresh context. Privacy reduction and mailbox-generation invalidation also invalidate active context. Re-select or search for the current message rather than relying on historical UID targets.
- Medium: CLI isolation was checked against installed Codex/Claude using loopback fixtures. Managed organization policy, older CLI versions and future CLI changes are unverified. Unsupported isolation switches cause a visible failure; update the CLI and rerun the isolation tests. Do not weaken the flags to get past an error.
- Medium: Live AI reasoning, real-provider sends and provider credential revocation are not certified by synthetic workflows. Confirm important actions in the provider mailbox and retain backups.
