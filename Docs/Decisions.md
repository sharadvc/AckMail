# Release decisions

## Distribution

AckMail 1.0.0-rc1 build 2 is distributed directly using the local Apple Development signing identity, with ad-hoc fallback when unavailable. The release is intentionally un-notarized. Packaging performs signature integrity checks only.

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
