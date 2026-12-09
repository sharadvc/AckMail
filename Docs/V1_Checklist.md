# AckMail 1.0.3 release checklist

Target build 6. Phase 0b is closed and Phase 1 is approved. Resume at the next unchecked Tier 1 item. Each implementation slice requires a failing regression, release build, local regressions and a commit. Acceptance means safe refusal and preserved data, honest limitations, green checks and a locally signed artifact. Distribution uses Apple Development or ad-hoc signing.

## Tier 1

- [x] 1 Documentation scope and historical evidence — v1_docs_test.py; release build and local regressions passed
- [x] 2a Privacy-safe logging and diagnostics — log_privacy_test.py; release build and local regressions passed
- [x] 2b Explicit insecure TLS consent, persistent indicator and certificate rejection tests — tls_security_test.py; release build and full local regressions passed
- [x] 2c OAuth and AI streaming deadlines and output bounds — network_deadlines_test.py; release build and full local regressions passed
- [x] 2d HTML attack corpus and fixes — html_corpus_test.py reproduces srcset request before fix and blocks hostile WebKit requests after; release build and full local regressions passed
- [x] 2e Credential audit, backup warning and FileVault guidance — credential_storage_test.py; encrypted-history backup regression failed before normalization/re-encryption, then release build and full local regressions passed
- [x] 3a Surfaced persistence/index errors and directory fsync — storage_integrity_test.py, phase1_journal_test.py, backup_recovery_test.py and actual-model write-failure/relaunch tests; release build and full local regressions passed
- [x] 3b Complete mutation guards and visible refusal — mutation_guard_test.py; missing/mismatched tickets, account removal, active reset and silent undo expiry failed before fixes; release build and full local regressions passed
- [x] 3c Partial COPY/STORE/EXPUNGE safe retry — partial_copy_test.py: six tests pass after eight baseline assertion failures; release build and full local suite passed
- [x] 3d Capability-stripped Dovecot and ambiguous undo refusal — dovecot_live_test.py: default/no-move/neither/no-copyuid (26 scenarios); substring/stale-view regressions failed before fixes; release build and full local suite passed
- [x] 3e Answered/deleted/keyword flag reconciliation and empty expunge — old_flag tests failed at 100/5k/50k before fix; model/disk/empty-expunge tests, release build and full local suite passed
- [x] 4a Force-unwrap review — Force_Unwrap_Audit.md and force_unwrap_test.py (red before guards); release build, full local suite and both actual-model UIDVALIDITY reset tests passed
- [x] 4b Malformed IMAP/literal table and fuzz tests — imap_parser_fuzz_test.py: 33 scenarios pass after 25 baseline failures (including UID overflow crashes); release build and full local suite passed
- [x] 5a Wake burst coalescing regression — existing 0374750 fix retained; ten-call wake/network gates pass in idle_resilience_test.py; release build and full local suite passed
- [x] 5b IDLE backoff, polling suppression and honest status — actual-model fixed-5s/healthy-poll tests failed before fix; six resilience tests and pure jitter bounds pass, silent recovery 75.03–75.07s; release build and full local suite passed
- [x] 6a Clean release compilation with zero warnings — swift package clean + release build: 196.38s, zero compiler warnings; final HEAD gates are rerun before handoff
- [x] 6b CI build, local regression and Rust workflow — pinned checkout/read-only CI configured; full local suite and three cargo tests pass; hosted CI remains unverified
- [x] 6c Signed bundle, plist, core and headless checks — release_artifact_test.py passes Development and ad-hoc bundles, actual Rust and headless feature tests; ad-hoc library-validation failure reproduced then fixed
- [x] 6d Signed ZIP and SHA-256 checksum — actual local release.sh archives, extracted signatures and shasum checks pass; existing outputs are refused
- [x] 6e Installation documentation — Install.md documents opening the intentionally un-notarized app, signature/checksum scope and security trade-offs; linked from README
- [x] 6f Release/support documentation and privacy-safe diagnostics — Release_Checklist.md/Support.md; diagnostic_privacy_test.py canaries, permissions and overwrite refusal pass
- [x] 6g Version 1.0.3 build 6 and releases menu link — artifact plist assertions and bundled core release-link assertion pass; no updater dependency

## Tier 2

Start only after all Tier 1 items are committed.

- [x] Recipient autocomplete — live background-indexed directory (`recipientSuggestions`) wired to ComposeView `To`, `Cc`, and `Bcc`; `Tests/ackai_agentic_and_tier2_test.py`
- [x] Notification Center delivery — `MailNotificationCenter` (`UNUserNotificationCenterDelegate`) with `.app` bundle guard, opt-in toggle in Settings → Notch & Alerts, and click-to-open exact message; `Tests/ackai_agentic_and_tier2_test.py`
- [x] Accessibility label pass — added missing `.accessibilityLabel(...)` across icon-only controls in `MainUI.swift`, `Views.swift`, `MenuPopover.swift`, `CalendarView.swift`, `Notch.swift`, `SubscriptionsView.swift`, and typed AckAI tool-card status indicators
- [x] Sync empty/loading/error states — descriptive loading status, offline view, and actionable error state with 1-click Retry Sync in `ListColumn.emptyState`; `Tests/ackai_agentic_and_tier2_test.py`

## Verification ledger

Each checked item must name its regression or commit below. Outstanding external certification is collected in KNOWN_LIMITATIONS.md and does not block independent implementation.
