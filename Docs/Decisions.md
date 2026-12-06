# Release decisions

## Distribution

AckMail 1.0.0 build 3 is distributed directly using the local Apple Development signing identity, with ad-hoc fallback when unavailable. The release is intentionally un-notarized. Packaging performs signature integrity checks only.

## Scope and safe failure

Tier 1 is the release scope. Deferred items are listed in KNOWN_LIMITATIONS.md and are not implementation work for this release. An uncertain mutation is refused with a visible error and preserved state. An unavailable external certification is recorded without blocking independent work.

## Existing approvals

Phase 0b is closed and Phase 1 is approved. Architectural changes requiring new dependencies or App Sandbox changes still require the user's decision. Routine implementation choices follow safe refusal, preservation and surfaced errors.

## Diagnostic privacy

Performance output accepts numeric metrics only, with private OSLog interpolation. Raw server/provider error descriptions and message fields are omitted from command-line diagnostics. New metrics use perf-metrics-v1.log. Historic logs are excluded from support bundles.

## Insecure TLS exception

Certificate validation remains on by default for every preset. An exception requires a critical, per-account consent dialog bound to its server endpoints. Imported/legacy exceptions without current consent refuse connections. A persistent warning and Settings control expose the exception and allow validation to be restored. The exception permits interception of credentials and mail; it is retained only for explicitly accepted local/custom server use. Test-only trust anchors are confined to SecTrust objects and never installed in Keychain. `Tests/tls_security_test.py` covers a trusted positive fixture, hostname/expiry rejection, untrusted loopback TLS rejection, default settings and endpoint-bound consent.

## Network turn bounds

OAuth listener startup and each accepted callback receive have 10-second deadlines; the overall sign-in retains its 240-second deadline. AI HTTP transfers use a per-turn resource deadline capped at 150 seconds, a 4 MiB wire limit, a 64 KiB event-line limit and a 1 MiB UTF-8 output limit. Completion events terminate the transfer, and redirects refuse credential forwarding. Quota requests use the same bounded reader with a 2 MiB cap and 15-second total deadline. Tests use loopback trickle, oversized and redirect fixtures; no provider keys are involved.

## HTML corpus exception

`Tests/html_corpus_test.py` reproduced a real WebKit request through `srcset` with remote images enabled. This activates the user-approved exception to the deferred allowlist work. Mail markup is now rebuilt through the platform HTML parser using a display-tag/attribute allowlist, with external entities disabled. Sender CSS, scripts, event handlers, forms, srcset and active/foreign containers are excluded. The native HTML4 parser can reparent foreign descendants, so SVG/MathML/template mail uses inert text instead of promoting hidden images. The app-owned CSP, JavaScript-off configuration and navigation guard remain independent controls. No dependency was added. Ordinary photo loading is tested as a positive control only after explicit remote-image permission.

## Credentials and portable backups

AckMail-owned account passwords, Microsoft access/refresh tokens, API keys and the assistant-history encryption key use Keychain (`Keychain.swift`, `OAuth.swift`, `Settings.swift`, `SecurityHardening.swift`). Optional quota display no longer reads external CLI plaintext token files; Claude can use a non-interactive Keychain lookup, and unsupported quota sources remain unavailable. External CLI sign-in/storage is managed by the CLI itself.

Export now warns that backups are unencrypted before choosing a destination. Credential-like preference keys are excluded. A regression found that copying encrypted history into a JSON-validated archive made that archive unrestorable. Portable backups contain validated history text, never its Keychain encryption key; restore encrypts history under the destination key before touching installed files. The private pending-restore archive is temporarily unencrypted and is removed after success. Legacy encrypted archives require their original Keychain key to normalize on import. README recommends FileVault; sharing an exported file still exposes its contents. PKCE S256 uses a checked RFC test vector, and redirect/state rejection remains in the local suite.

## Storage failures and recovery

Private atomic writes now fsync the parent directory after rename. A failure does not acknowledge sync watermarks or an unverified UID generation; the actual-model directory-sync fault and restart tests cover this. Sync journal removal is directory-synced too. Account/cache/send-queue/offline/index failures use typed, privacy-safe area/code diagnostics and visible storage state. Offline bodies enter the memory cache only after successful disk persistence.

SQLite setup, prepare/bind/step/reset, transaction and cleanup results are checked. Failed header/body transactions roll back; a failed disposable index falls back to cached-header search and can be rebuilt on a later derived snapshot. Existing schema upgrades receive an owner-only standalone `VACUUM INTO` backup before migration; the test reads a copied backup without original sidecars. No new schema version or UNIQUE migration was introduced. The intentionally broken historical snapshot writer now exists only in its archival test driver, outside the app.

Restore previously had only an in-memory rollback. A SIGKILL test demonstrated that newer local settings/drafts could be overwritten without a durable recovery copy. Before any replacement, restore now saves an owner-only `restore-recovery-<UUID>.json` before-image. It is retained for manual recovery after success or failure; this is backup protection, not a sync cross-store journal or an automatic mutation outbox. Exports exceeding the existing 100,000,000-byte import limit are refused instead of producing an unusable backup.

## UID mutation scope and expiry

Every existing UID write now requires a non-nil epoch ticket bound to the exact account/mailbox plus a verified server UIDVALIDITY. Body fetch is read-only by default; its explicit mark-read option uses the same guards. Account removal advances an account epoch as well as folder-reset epochs, including tickets created later from an older captured snapshot. Bulk/subscription/AI-plan validity snapshots use the canonical verification gate and exclude folders currently invalidating. The reset test pauses the actual invalidator at its body-write barrier and proves no UID STORE is sent.

Single archive/trash/spam, bulk/subscription/AI moves and MCP moves reach the guarded move primitives; reader/toggle/bulk/MCP read updates reach guarded setRead. Undo requires its recorded destination identity and scoped ticket. Server-star indicators are read-only: no application star-write path was found, so none was added. New-message SMTP and APPEND create messages rather than addressing existing UIDs.

Archive undo remains available for 20 seconds, then displays an expiry notice; an attempted expired undo has a visible error. Completion after a local reset reports that the action may have finished and asks the user to inspect/refresh before retrying, rather than silently discarding its result. No offline action replay or coordinator refactor was introduced.

## Interrupted legacy moves

A failing restart regression reproduced duplicate destination copies after a lost COPY acknowledgement, including a bulk batch retried as individual messages. Legacy UIDPLUS moves now persist private, directory-synced evidence before COPY and confirmed COPYUID identities before source removal. An explicit retry verifies the destination generation and exact Message-ID (or COPYUID when the header is absent), and reconciles a previously completed transfer instead of copying again. Without a unique destination identity, the action refuses and preserves the source. A nonblocking per-account/source-folder advisory lease prevents competing app/MCP processes from issuing simultaneous fallback copies; process death releases it. No automatic replay or offline outbox was introduced.

A server that completed COPY but lost its acknowledgement is resolved only above the destination UIDNEXT captured before that COPY, with one exact header match. Zero, multiple or changed matches, changed source flags, and destination generation resets refuse removal. Missing UIDPLUS refuses legacy moves entirely because broad EXPUNGE could delete unrelated messages. A lost final EXPUNGE acknowledgement is recognized on retry by the absent source and verified destination. Cleanup failures retain evidence and surface a storage warning instead of falsely reporting a completed move as a new failure.

## Capability fallback and undo identity

Real disposable Dovecot exposed a stale read-only destination view after COPY. Reopening EXAMINE after saving COPYUID both discovers new UIDs and reconfirms its generation before any source removal. A protocol regression reproduces the stale-view failure. Native MOVE without COPYUID may complete but offers undo only after one exact Message-ID header match; substring search is not sufficient. Zero/multiple matches refuse undo without pretending the original move failed. Servers lacking both MOVE and UIDPLUS refuse moves before any COPY; read/flag operations remain available. The capability-stripped matrix and proxy-omitted COPYUID evidence are in Phase0b.md.

## Full IMAP flag snapshots

Normal verified-generation refresh retains the entire case-normalized server flag set, including answered, deleted and custom keywords, with explicit empty sets for removals. Existing read/star projections remain available; local read changes update the stored Seen token too. Deleted is metadata, not permission to expunge: refresh never automatically deletes such messages. Concurrent local flag changes protect the newer cached snapshot from an older refresh result.

Binary cache v2 adds optional full flags; the reader continues to accept v1 and legacy JSON. Before the first v2 write, an exact private `cache-v1-backup-<UUID>.bin` before-image is directory-synced; failure aborts the cache save without acknowledging its watermark. This is a disposable cache format extension, not a SQLite migration. For downgrade, quit AckMail and retain a protected copy of the whole current data directory. Restore a complete pre-upgrade directory if available, or reset/refetch the disposable mailbox cache. The cache-only before-image must not be paired manually with newer UIDVALIDITY/watermark files. Never remove local drafts or pending move evidence.

## IMAP malformed-response boundaries

The actual-model parser corpus reproduced 25 baseline failures, including release-process crashes from overflowing UIDs. UID conversion is now bounded and exact, duplicate full-header responses are refused, missing header literals cannot become empty cached messages, and tagged success requires the exact OK token. Literal sizes must be unsigned decimal values within connection/response limits. Human-readable status text containing braces remains text. Full flags require bounded metadata (128 tokens, 256 UTF-8 bytes per token, 32 KiB raw). A failed FETCH leaves the previously committed model/cache/watermark intact; completed rows from an incomplete command are not applied. Unsolicited flag-only responses are not treated as message headers.

## Live connection recovery and polling

Wake/network catch-up already had a main-actor coalescer and removal of the extra unscoped pending refresh in baseline commit `0374750`; its ten-call regression is retained rather than rewritten. IDLE failures now back off from 2 seconds exponentially to a 60-second ceiling, with bounded jitter. Short-lived acknowledgements do not reset repeated-failure backoff; a completed acknowledged lease or a delivered change does. A lease that never receives an acknowledgement reconciles and backs off rather than claiming a healthy connection. Generation/owner checks discard late readiness and teardown from cancelled sessions.

Only accounts with an acknowledged current IDLE lease suppress timer polling. Fallback polls remain per-account and concurrent, so a slow account cannot block a fast account. Network path loss immediately removes healthy status, pauses timer sync attempts and shows cached/offline state. Resume/wake calls still use the coalesced catch-up path. Account Settings and the main sync indicator expose reconnecting/offline state instead of inferring a live connection solely from an empty errors dictionary.

The existing 45-second connection deadline remains the bounded silent-death detector. Lease expiry now removes live status and reconciles before reconnecting; it is never presented as still-connected IDLE. A persistent connection/NOOP/pool strategy remains deferred performance work. This prioritizes convergence and bounded failure over reducing the cost of periodic lease replacement.

## Local release and manual updates

Version/build come from VERSION (1.0.0) and BUILD_NUMBER (3). The app menu opens the repository releases page when the user chooses Check for updates; there is no updater dependency, background download or automatic replacement. CI pins the official checkout action to its verified v4.2.2 commit, uses read-only repository permissions and runs release/local/Rust checks. Hosted CI execution is not claimed by local testing.

Local packaging selects only Apple Development signing, with ad-hoc fallback when no such identity is available; explicit selection accepts a valid development hash or `-`. The native Rust install name is rewritten to `@rpath/libboop_core.dylib` before signing, removing an absolute build-machine path. Signature/metadata/headless tests and extracted-ZIP signature checks establish integrity. There are no online distribution acceptance steps. Output publication refuses pre-existing artifacts and creates a SHA-256 sidecar. App updates preserve the application-support directory and Keychain.

Support diagnostics are metadata-only and validate every free-form metadata string against a narrow format. No account/data/preferences/log directory is read. Canary tests verify omission, private permissions and refusal to overwrite an existing archive. No automatic crash-upload service or dependency was added. A single-folder reset UI is not present; Support.md documents a backed-up, quit-first quarantine of all disposable caches instead of inventing an unsafe folder-reset command.

### Ad-hoc native-library validation

The first real ad-hoc artifact passed signature integrity but failed `--coretest`: hardened library validation rejected its own Rust dylib because ad-hoc signatures have no Team ID. Ad-hoc fallback now retains hardened runtime with only `com.apple.security.cs.disable-library-validation` enabled on that app. Apple Development builds keep library validation and receive no such entitlement. The artifact test checks this distinction, actual Rust loading and that App Sandbox was not enabled. This exception reduces library-authentication protection for ad-hoc users; prefer the development-signed artifact from a trusted source. No arbitrary library/plugin search path was added, and the Rust loader still targets the bundled file only.

## Stable public download

At the owner's request, 1.0.0 build 3 is published as a stable GitHub Release, not a prerelease. The owner explicitly approved making sharadvc/AckMail public, including source and full Git history. Binaries, user documentation and Check for updates use that repository. A high-specificity credential-pattern scan of all 737 historical blobs returned no matches; this is a bounded scan, not proof that no sensitive information exists. Stable is a release channel, not a claim that unverified provider, accessibility or performance acceptance has occurred.

## Streaming patch release

1.0.1 build 4 replaces AsyncBytes consumption with serial URLSession data-delegate processing. The macOS 15 hosted early-completion regression failed before this patch. Keep 1.0.0 tags and assets intact; distribute the fix under a new immutable patch tag.

## AckAI request boundaries and local organization durability

AckAI no longer starts mail reviews from substring triggers. The model must propose tools for the actual request, and native mutation approval remains mandatory. Tool examples mixed with prose and partially malformed tool batches are rejected rather than partially executed. Account-unscoped legacy voice/contact memory is excluded from prompts until its provenance is represented explicitly.

Local labels, categories and importance now use `mail-organization.json` as their canonical durable snapshot. Legacy preference data is copied atomically on first use and retained for recovery. Successful writes also mirror the legacy preference on production installs. Failure rolls back the live value and surfaces a typed storage error; a corrupt canonical file is preserved and blocks replacement. Backup export includes and validates the canonical file; restoring an older backup without it removes the current file so its legacy preferences can be migrated on next launch. Test stores never write the production preference mirror.

Saved rules publish changes only after atomic persistence and directory synchronization. Failed writes keep the previous live rules. Corrupt rule files are preserved and block mutation instead of being silently overwritten. Persistence does not grant permission to execute rules; execution policy and account ownership remain separate work.

## AckAI snooze completion boundary

Snooze metadata uses a checked atomic write before publishing the changed reminder snapshot. Small metadata writes follow the existing synchronous reminder path so native tools cannot claim completion before persistence. Failures preserve live reminders and show a typed error. This does not introduce an offline mutation outbox or promise cross-store atomicity. Regression: `Tests/assistant_snooze_storage_test.py`; warning-free release build and full local suite passed.

## Codex subprocess authority

A read-only sandbox still offers shell reads and other native tools. AckAI disables those capabilities and inherited user config instead of relying on model instructions. Unsupported CLI flags fail closed. The loopback request inventory regression must pass after CLI upgrades. Authentication stays in the CLI's own store; the test uses disposable config and no real account. Validated with codex-cli 0.173.0, warning-free release build and the full local suite.

## 1.0.4 conservative context and capability boundaries

Keep old conversations for inspection, but require fresh context after history restore, privacy reduction or mailbox-generation reset. Historical UID strings cannot be assumed to identify the current message. Add conservative untrusted-output warnings to standard approval cards without adding raw body content to approval. Keep approval arguments unchanged.

Remove disconnected automation controls instead of enabling new background chores. Saved rules are templates, and tool output gets a neutral indicator until a typed native-result migration is implemented. Account-unscoped memory stays excluded rather than inventing account provenance for legacy data. Missing task tools remain manual native workflows and are documented limitations. No dependency, database migration, sandbox or notarization change is introduced.

Validation: `--agentworkflowtest`, `Tests/assistant_settings_contract_test.py`, clean warning-free release build, full local suite, 3 Rust tests and 26 disposable Dovecot scenarios.
