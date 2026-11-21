# AckMail desktop feature comparison

Reviewed 14 November 2026. This is a code-backed comparison, not a claim of complete feature parity or a live-provider certification.

## Sources

The requested `thebytemailapp.com` did not resolve in the research tool. The canonical product site is https://bytemailapp.com/.

- Product: https://bytemailapp.com/
- Features: https://bytemailapp.com/features
- Gmail transport: https://bytemailapp.com/features/gmail-mac
- MCP: https://bytemailapp.com/mcp
- Recent releases: https://bytemailapp.com/changelog

The public site documents IMAP and SMTP, IDLE push and wake/network catch-up. It does not expose source code, exact synchronization algorithms, internal performance measurements or complete implementation details. AckMail implements its own protocol stack; no proprietary code was copied.

## Mail fetching in AckMail

`AppModel.refresh` fetches accounts concurrently. `IMAPSession.sync` reconciles server UIDs and flags, and uses BODY.PEEK so previews do not mark messages read. `startIdle` listens for inbox changes, falling back to polling if IDLE is unavailable. `startBackfill` downloads headers from every selectable folder in bounded batches. Recent message bodies are prefetched and cached separately; complete bodies are downloaded when needed. Search includes provider-side queries. Passwords and OAuth tokens are read from Keychain.

This change adds wake and network-interface catch-up, scoped inbox refresh when IDLE detects a change, and a Dock unread badge. It does not turn the local app into a hosted mail relay.

## Desktop feature families

“Present” means there is an implementation in the repository. Provider behavior and macOS integrations still need live checks on the target machine.

| Feature | AckMail status | Code / limitation |
|---|---|---|
| Native SwiftUI/AppKit client | Present | `App.swift`, `MainUI.swift`; Rust helpers |
| Gmail, iCloud, Outlook/M365, Yahoo, generic IMAP | Present | `Models.swift`, `OAuth.swift`, `IMAP.swift`; provider authorization requirements apply |
| Fastmail | IMAP supported; JMAP absent | Generic account connection |
| Unified inbox and per-account views | Present | `AppModel.swift` |
| Account colors, pictures, unread totals | Present | Account settings, sidebar and sender views |
| Contacts sender photos | Present | `ContactPhotoStore.swift` |
| Brand photos from senders' own sites | Absent | Optional Gravatar is a different mechanism |
| Light, dark, system and additional themes | Present | `AppearanceTheme` |
| Designed HTML mail | Present | WebKit reader with privacy controls |
| IDLE push and polling fallback | Present | `IMAPSession.waitForInboxChange`, `startIdle` |
| Sleep/network catch-up | Added | AppDelegate wake notification and NWPathMonitor |
| Dock unread badge | Added | `AppDelegate.updateIcon` |
| Full folder header history | Present | Bounded background backfill |
| Offline message bodies | Partial | Downloaded/prefetched bodies; not guaranteed full offline mailbox |
| Local plus server search | Present | `SearchQuery.swift`, `CommandPalette.swift`, `AppModel.swift` |
| Notch mail, code copy, reply and drag attachments | Present | `Notch.swift`; visual behavior needs device review |
| Configurable Undo Send / keyboard undo | Added | Off, 5, 10, 15, 20, 30 seconds; Z shortcut avoids text editors |
| Scheduled send and failed-item visibility | Present and locally tested | App must remain running; no background helper |
| Delivery when app is quit | Absent | Requires a separately packaged and coordinated helper |
| Snooze | Local implementation | Does not sync snooze state between devices |
| No-reply reminders | Present | `FollowUpRemindersView.swift` |
| Waiting for external replies | Present | Recent, direct outgoing-message heuristic |
| Separate To Reply mailbox | Absent | Outgoing Waiting for Reply is a different workflow |
| Thread navigation and classic ordering | Present | Not the same as rendering every message bubble simultaneously |
| Tracking pixel removal / URL cleanup / remote images | Present | Mail renderer and safe-link handling |
| Impersonation and link mismatch warnings | Present | Sender verification and reader link handling |
| Spam and sender block | Present | Local blocklist plus provider move |
| Magic links and used-code archive | Present | Reader and notch actions |
| On-device summary and rewrite | Present where supported | `OnDeviceIntelligence.swift`; OS/model availability applies |
| AI chat, compose, reply, read and schedule tools | Present | Approval boundaries in `Agent.swift` |
| MCP with account permissions | Present | `MCPServer.swift` |
| Unsubscribe and mailing-list overview | Present | `SubscriptionsView.swift` |
| Arrival rules | Present, extended | Sender/subject/body/list matching; local execution performs provider mutations |
| Provider-hosted rules / Sieve | Absent | Local rules do not run while AckMail is quit |
| Calendar invitation discovery and RSVP | Present and locally tested | Incomplete discovery is reported; recurrence expansion remains limited |
| Add invitation to system Calendar | Added | Write-only EventKit permission; recurring entries add the selected occurrence |
| Smart category tabs | Present | Local categories; no custom shared condition editor |
| Per-account / alias signatures and Reply-To | Present | `MailSignature.swift`, account settings |
| Composer local crash/restart recovery | Added | Debounced private file, serial writes, termination flush; included in backups |
| General composer drafts mirrored to provider | Absent | MCP reply draft append exists; general autosave does not mirror drafts |
| Rich reply editor, snippets and attachments | Present | `RichReplyEditor.swift`, `Views.swift` |
| Editable forwarded HTML with original layout | Absent | Existing forward is not full layout-preserving editing |
| Attachment Quick Look / print-to-PDF | Needs implementation | Saving attachments is not Quick Look |
| Keyboard shortcut profiles and remapping | Absent | Only individual native shortcuts are implemented |
| Native desktop / Notification Center widgets | Absent | Needs WidgetKit extension, shared app-group storage and signed packaging |
| Receipts | Standard request only | No tracking backend, open-detection guarantee or proxy classification |
| Every network connection page | Present | `ConnectionAudit.swift` |
| Backup and restore | Present | Excludes Keychain secrets and body cache; restored sends require review |
| Device sync of labels, tabs, rules and settings | Absent | Current local labels and preferences do not sync |
| Homebrew distribution and automatic updates | Absent | No published release artifacts or cask |
| Pinning and custom tabs / sidebar conditions | Absent | Not confused with unread selection or labels |
| New-sender Screener and people relationship cards | Absent | Contacts photos do not provide this workflow |
| Overnight AI filing, ready replies and promises | Absent | Requires opt-in jobs, evidence, review history and explicit privacy controls |
| Voice inbox commands / external MCP connectors | Absent | Not supplied by the local mail-tool interface |
| Multiple restored message/composer windows | Absent | Main window plus current menu/notch panels |
| Separate SMTP credentials | Absent | Current SMTP identity reuses account authentication |
| Visual signature designer and inline-image resizing | Absent | Existing plain signatures and attachments are distinct |

## Validation boundaries

Protocol fixtures exercise local IMAP and SMTP without contacting real recipients. A local SMTP acceptance proves queue-to-server handoff, not arrival in a recipient's real inbox. EventKit permission, actual sleep/wake and network transitions, widget behavior and each provider's authentication need platform/live-account checks.

Mobile/iOS features remain out of scope per the user's earlier instruction. A complete desktop parity project still includes the absent and partial rows above. This file must not be read as a completed-all-features checklist.
