# Historical Phase 0b baseline and current sync verification

Branch: `wip/pre-sync-overhaul`. The table records the Phase 0b baseline. The user subsequently approved Phase 1. See the verification notes below for later behavior.

## Historical Phase 1 verification before rc1 hardening

- Snapshot recovery replays the write-ahead journal before loading saved mail. Seven isolated tests cover crashes during commit and recovery, injected failures and corrupt journals. Power-loss durability is unverified.
- The AppModel test obstructs the real cache write, checks that the in-memory cursor stays at UID 100, and initializes a fresh model after removing the obstruction. The restored snapshot contains message 101 and cursor 101. A separate test confirms that a tagged OK with a missing UID FETCH result keeps the prior cursor.
- The targeted release build verified that explicitly empty folders clear stale cache rows, a missing message count preserves the cache, and overlapping wake notifications run one catch-up. The local regression suite passed.
- Different accounts now refresh independently. The fast fixture finished before the slow fixture and could refresh again while an all-account refresh was still waiting for the slow account. Overlapping same-account refreshes remained serialized. Background sync and user action overlap remain unverified.
- The combined Swift release build passed eight targeted AppModel scenarios and the existing local suite. Three Rust core tests passed.
- Normal refresh now reconciles read and starred flags across an already-synced mailbox in bounded batches. The old-flag fixture passed at 100, 5,000 and 50,000 messages. The model fixture also removed an old expunged UID below the first remaining mailbox UID.
- UIDVALIDITY reset tests passed for an empty replacement mailbox and a mailbox that reused the old UID. The fixture checked the in-memory and persisted headers, SQLite and FTS, offline bodies, and preservation of a separate folder and account. Cross-store crash recovery remains unverified. The old full-flag representation gap is superseded by `5e5c1c1` and the rc1 flag tests below.
- Headless refresh with reconciliation took about 228 ms and 8 commands at 50,000 messages, and 895 ms and 23 commands at 200,000. The earlier samples took 238 ms and 28 commands, and 915 ms and 103 commands, respectively. Increasing the flag fetch batch from 2,000 to 10,000 lowered command count. Server replies still totaled about 1.78 MB and 7.38 MB. These single localhost samples include process startup and do not establish a latency improvement. Provider delta synchronization and interactive performance remain unverified.
- The full 12-scenario AppModel test run passed, including a 75.02-second silent IDLE reconnect. The final build reran the changed concurrency fixture, both UIDVALIDITY cases, the old expunge case, the old flag fixture, and the existing local suite successfully. Seven journal tests passed against the same journal code.
- The staged app passed strict signature integrity, Info.plist validation, and the bundled Rust core smoke test. Gatekeeper rejected the Apple Development-signed bundle. The then-proposed notarized distribution was outstanding; that proposal is superseded by the approved local-only rc1 distribution model. Live delivery and physical power-loss recovery remain unverified.
- The archive script passed five simulated release runs covering success, failure at notarization and Gatekeeper, and file and directory collisions. Those historical simulations do not validate the current local-only archive script; actual rc1 artifact checks are recorded separately.
- The isolated TLS-independent OAuth fixture held one account's refresh open while another ran. It reproduced the old global lock failure and passed with the account-keyed refresh gate. A later call could retry after a failed refresh. Real Outlook token refresh remains unverified.
- The release build and full local suite passed after the OAuth change. The loopback fixture verified blocked redirects, a bounded token request, and a reconnect message for `invalid_grant`. The staged app passed strict signature verification, Info.plist validation, and its bundled Rust bridge diagnostic.

## Historical open checks (current scope is V1_Checklist.md)

- Normal incremental refresh still reads flags across the full mailbox. QRESYNC and CONDSTORE appear in capability diagnostics only. Durable per-folder mod-sequence checkpoints and the durable mutation outbox are pending.
- The index replay fixture passes because message IDs encode account, mailbox and UID, and metadata upserts conflict on that ID. A second database constraint and a migration test on a large database are pending.
- Fixture tests cover refresh coalescing and a silent IDLE reconnect. Production sleep/wake and network event delivery, user actions overlapping background refresh, and crash boundaries spanning the index and offline bodies remain unverified.
- The three mailbox identity gaps are covered by the first-use model regression, undo identity fixtures, and queued-action epoch fixture. Mutation requires a committed generation. Undo holds the actual destination mailbox, generation, and UID. Local reset expires queued mutation tickets.
- The historical nonempty-buffer unwrap justification is superseded by `c7a89b6`: explicit guards now cover those buffers; see Force_Unwrap_Audit.md.
- Interactive timing and energy measurements need a controlled desktop run. The selected Command Line Tools installation has no `xctrace`. The old online-distribution proposal is superseded: rc1 uses local Apple Development/ad-hoc signing, with no online-distribution prerequisite.

## Executed checks

- Clean Rust and Swift release build passed; no warnings emitted. Subsequent release builds passed.
- `python3 Tests/local_regressions.py` passed after the diagnostic additions.
- `python3 Tests/phase0b_capability_test.py` passed against changing pre/post-auth capability advertisements, with and without ENABLE.
- `.build/release/AckMail --ftstest` passed repeated UID batch replay through two independently opened SQLite writers; metadata and FTS each retained two rows for two identities.

## Historical scenario verdicts

These rows preserve the pre-fix baseline. Phase 0b is closed. Phase 1 is approved. Current release acceptance is tracked in V1_Checklist.md.

| Scenario | Verdict | Executed evidence / limits |
| --- | --- | --- |
| a: old flags | HISTORICAL FAIL — SUPERSEDED | `phase0b_old_flag_test.py`: normal IMAPSession.sync omits old UID 1's changed read flag at 100, 5k, 50k. Other flag types/directions and eventual AppModel reconciliation are unverified.  Current evidence: phase0b_old_flag_test.py; 0374750. |
| b: remote expunge/move | HISTORICAL FAIL — SUPERSEDED | `phase0b_model_test.py::test_empty_mailbox_removes_ghosts`: cached messages survive normal refresh after server mailbox becomes empty. Background backfill convergence and nonempty remote moves remain unverified.  Current evidence: test_empty_mailbox_removes_ghosts; 0374750. |
| c: UIDVALIDITY across stores | HISTORICAL FAIL — SUPERSEDED | `phase0b_model_test.py::test_uidvalidity_invalidates_all_stores`: after reset to an empty synthetic mailbox, affected inbox cache was cleared in memory and on disk, but its FTS/index row and offline body remained. The other synthetic account/folder survived. Refetch, duplicate prevention, and crash atomicity remain unverified.  Current evidence: test_uidvalidity_invalidates_all_stores; 0374750. |
| d: crash/write failure | HISTORICAL FAIL — SUPERSEDED | `phase0b_snapshot_fault_test.py`: actual snapshot writer leaves mixed generations after SIGKILL following cache or validity writes; injected cache/validity failure allows later watermark write. Normal-write control and kill after final write pass. App relaunch/index/offline body convergence unverified.  Current evidence: phase1_journal_test.py; 0374750. |
| e: partial literal | PASS, limited scope | `backfill_mid_literal_test.py`: truncated literal rejected; fresh backfill retrieves all 235 fixture messages. App persistence and automatic retry unverified. |
| f: overlapping refreshes/accounts | HISTORICAL FAIL / PASS — SUPERSEDED | `test_fast_account_is_not_deferred` fails: global loading gate defers fast account behind slow account. `test_same_folder_refreshes_are_serial` passes: ten overlapping requests produce at most two serialized rounds. Background sync/action overlap remains unverified.  Current evidence: test_fast_account_is_not_deferred; 0374750. |
| g: silent IDLE death | PASS, limited scope | `test_silent_idle_is_reconnected_within_two_minutes`: loopback server kept the IDLE connection open and silent; a new IDLE began after 75.06 seconds (threshold 120 seconds). The final model status was `Live updates`; status throughout the outage and actual NAT behavior remain unverified. |
| h: wake/network coalescing | HISTORICAL FAIL — SUPERSEDED | `test_wake_burst_catches_up_once`: ten calls to the actual model catch-up method produce two refresh rounds, rather than the specified one. NSWorkspace/NWPathMonitor event delivery itself is unverified.  Current evidence: test_wake_burst_catches_up_once; 0374750. |
| i: duplicate replay | PASS, limited scope | FTS self-test replays identical batches through two independently opened writer connections and checks row counts plus grouped identity uniqueness. Does not establish correctness across UIDVALIDITY resets or all writer schedules. |

The persistence seam preserves the existing write sequence/error handling in `SyncSnapshotPersistence.swift`; only its isolated test driver responds to BOOP_FAULT. It does not yet isolate index/offline body storage or provide whole-app fault injection.

The AppModel fixture uses benchmark isolation (no live index or background mail), temporary snapshot persistence, synthetic accounts and an injected password. Empty-folder deletion fails because `IMAPSession.sync` returns an empty flag map for zero EXISTS (`IMAP.swift:311`), while `AppModel.apply` only removes missing UIDs when that map has a min/max range (`AppModel.swift:1875`). The cross-account test fails at the global loading gate (`AppModel.swift:1514`). Wake bursts set pendingRefresh, causing an additional unscoped refresh at completion (`AppModel.swift:1610`). These are historical source references and descriptions, superseded by the tests above.

## Headless refresh samples

Command: `python3 Tests/phase0b_refresh_bench.py`. One sample per size, local loopback, known highest UID, normal refresh only; process startup is included. Samples are not comparable cold/warm UI measurements and do not measure AppModel backfill.

| Mailbox messages | Wall ms incl startup | Child CPU ms incl startup | Commands excluding LOGOUT | Response bytes | Request bytes incl LOGOUT |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 50,000 | 185.43 | 87.53 | 4 | 1,565 | 122 |
| 200,000 | 34.76 | 29.14 | 4 | 1,647 | 124 |

Only 40 UID/flag responses are fetched. The harness reaches its deliberately failing old-flag assertion after normal sync. These figures do not measure full-mailbox reconciliation, initial synchronization, warm-cache first frame, visible new-mail latency, scrolling, message rendering or idle energy. Those remain unverified. Instruments remains unavailable in the active Command Line Tools installation.

## Capability capture

Run `.build/release/AckMail --selftest --capabilities` from the repository. Output labels accounts by ordinal/provider, prints CAPABILITY after TLS before authentication and again after authentication, and reports ENABLE results for advertised QRESYNC/CONDSTORE extensions. It does not select or change a mailbox. Capability selection is runtime-based; no provider-specific capability table is used. Real-account results must be captured before claiming provider support.

Executed capture completed successfully for the three accounts in the current inventory:

| Post-auth capability | Gmail (2 accounts) | iCloud (1 account) |
| --- | --- | --- |
| CONDSTORE / ENABLE / IDLE / UIDPLUS | advertised | advertised |
| QRESYNC | not advertised | advertised |
| MOVE / SPECIAL-USE / COMPRESS=DEFLATE / X-GM-EXT-1 | advertised | not advertised |
| LITERAL+ / NOTIFY | not advertised | not advertised |
| ENABLE result | tagged OK plus ENABLED CONDSTORE | tagged OK; no ENABLED response, activated extensions unverified |

Gmail additionally advertised LITERAL-; iCloud advertised XAPPLELITERAL. Neither is a claim of LITERAL+ support. Outlook and other provider types were not present in this inventory and remain unverified. Pre-auth Gmail advertised IDLE/X-GM-EXT-1; iCloud did not advertise IDLE until after authentication. This validates that capability checks must be authentication-stage-specific.

First-use identity regression passed. A missing saved generation forces header refetch and discards unverified folder copies. Mutations reject missing generations and use a generation only after the cache journal commit. The model fixture verifies the committed generation on disk.

Undo identity fixtures passed for COPYUID without a Message-ID, Message-ID fallback, and a destination reset after either identity was captured. Undo verifies the recorded destination generation and UID on the connection that performs the restore.

## Requested identity follow-up verification

- First use passed in `ModelTests.test_first_use_persists_generation_after_refetch`. The model discards unverified cached UIDs, refetches current headers, and exposes a mutation generation only after its snapshot journal commits.
- Five `Tests/identity_mock_test.py` scenarios passed. They cover COPYUID without Message-ID, fallback lookup, destination resets after either identity capture, and three queued mutations dropped after a local reset while a fresh action succeeds.
- The reset model probes also assert that an earlier action ticket expires while unrelated account and folder data survive.
- The final Swift release build completed without warnings. The full local regression suite, all 13 model scenarios, seven journal recovery tests, three Rust core tests, old-flag and capability fixtures, and both incomplete-FETCH fixtures passed. Live provider mutation is unverified.
- Existing uncommitted audit work was checkpointed in `0374750` before the three identity commits so their changes could be reviewed independently.

## Live verification using a disposable Dovecot container

Executed on 5 December 2026 against Dovecot 2.4.5 (0cbb641), official image digest `sha256:6b9904b24238f93539a54e409a0b93afe19fe03775844102a17b45a79e2d4ff5`. All mail and authentication data were synthetic. The container published IMAP on loopback only and was removed after each run. Cleartext authentication was enabled only in that disposable fixture. No saved AckMail account or Keychain credential was loaded.

The headless driver calls the production single move, bulk move, mark-read and undo methods. Python independently checks message identities and flags through IMAP. A transparent loopback proxy counts COPYUID responses, Message-ID fallback searches and mutation commands without retaining login payloads or message content. The queued-action scenario invokes AppModel's mailbox reset seam and checks that queued operations cannot mutate the server.

| Provider | Scenario | Result | COPYUID responses | Message-ID fallback | Guard triggered |
| --- | --- | --- | ---: | --- | --- |
| Local Dovecot 2.4.5 | Single move | PASS | 1 | No | No |
| Local Dovecot 2.4.5 | Bulk move, 3 messages | PASS | 1 | No | No |
| Local Dovecot 2.4.5 | Mark read | PASS | 0, not applicable | No | No |
| Local Dovecot 2.4.5 | Archive and undo | PASS | 2, archive and restore | No | No |
| Local Dovecot 2.4.5 | Delete/recreate source mailbox with reused UIDs | PASS | 0 | No | Yes, all 3 attempted mutations rejected |
| Local Dovecot 2.4.5 | Local reset with queued read, single move and bulk move | PASS | 0 | No | Yes, zero mutation commands |

Post-auth capabilities included MOVE, UIDPLUS, CONDSTORE, QRESYNC, ENABLE, IDLE, SPECIAL-USE, COMPRESS=DEFLATE, LITERAL+ and NOTIFY. These were read from CAPABILITY. COPYUID was returned for both MOVE forms, so Message-ID fallback was unused in this live run. Its absence-of-COPYUID behavior remains covered by the separate scripted regression, not a live Dovecot result.

Other providers remain unverified for live mutations because no dedicated test credentials were supplied. Existing personal mailboxes were excluded from this verification. These results establish protocol and injected-reset behavior, with no interactive UI assertion.

Reproduce after `swift build -c release` with a dedicated Docker runtime:

```sh
colima start --profile ackmail-phase0b --vm-type vz --cpu 2 --memory 2 --disk 10 --activate=false
python3 Tests/dovecot_live_test.py \
  --docker-host "unix://$HOME/.colima/ackmail-phase0b/docker.sock" \
  --image dovecot/dovecot@sha256:6b9904b24238f93539a54e409a0b93afe19fe03775844102a17b45a79e2d4ff5 \
  --output /tmp/ackmail-dovecot-live.json
colima stop --profile ackmail-phase0b
```

The container setup follows Dovecot's [Docker instructions](https://doc.dovecot.org/main/installation/docker.html) and [authentication settings](https://doc.dovecot.org/2.4.5/core/summaries/settings.html).

The final run passed all six cases after using the AppModel reset seam. The release build completed without warnings. The full local regression suite and the first-use plus both UIDVALIDITY model regressions passed. No application failure was found during this live verification. Initial container setup rejected plaintext authentication until the fixture-only auth setting was enabled.

Docker, Colima and Lima command-line tools were installed for this verification. The dedicated Colima profile and all its container data were deleted afterward.

## rc1 storage verification (2026-12-05)

`Tests/storage_integrity_test.py` passed private-file post-rename fsync fault injection, typed offline-write failure without a false cache hit, SQLite read-only and mid-batch rollback/retry, and standalone existing-schema migration backup checks. `ModelTests.test_failed_snapshot_keeps_cursor_and_recovers_on_launch` and `ModelTests.test_directory_sync_failure_keeps_generation_unverified` passed against loopback IMAP fixtures. The latter preserves an unverified first-use generation and unset watermark until a successful durable retry. All seven journal crash/failure tests passed. `Tests/backup_recovery_test.py` SIGKILLs the production restore function after its first replacement and proves the retained owner-only before-image restores newer local settings and an unsent draft. These are local/mock results, not provider certification.

## rc1 UID mutation verification (2026-12-05)

`Tests/mutation_guard_test.py` originally observed seven accepted unguarded paths and seven wire STORE/MOVE commands. It now refuses missing/wrong-account/wrong-mailbox tickets and missing/changed body-write UIDVALIDITY, while its valid controls send exactly the intended two STORE commands. The captured-account-epoch test also passes. `ModelTests.test_expired_undo_is_visible`, `test_account_removal_invalidates_queued_actions`, and `test_bulk_refuses_uids_during_invalidation` each failed before their fixes and now pass. The last case uses the real invalidator paused at its body queue barrier and asserts zero server mutations. Existing native-MOVE/UIDPLUS, generation-refusal and undo-identity fixtures pass. These results are mock/local only; disposable Dovecot re-verification remains part of Tier 1 item 3d.

### rc1 interrupted COPY regression

`Tests/partial_copy_test.py` reproduced eight assertions failing before the fix: duplicate copies after lost acknowledgements, split-batch retry duplication and a missing crash receipt boundary. The six current tests cover six disconnect boundaries, before-COPY safe refusal, bulk-to-single retry, SIGKILL after durable COPYUID, missing COPYUID recovery, destination generation changes, source flag conflicts, missing/ambiguous/substring Message-ID matches and unrelated deleted-message preservation. These are loopback mock results, not real-provider certification.

### rc1 capability-stripped live Dovecot verification

Disposable Dovecot 2.4.5, pinned image `sha256:6b9904b24238f93539a54e409a0b93afe19fe03775844102a17b45a79e2d4ff5`; loopback only, no saved accounts or Keychain reads. `Tests/dovecot_live_test.py` changes server `imap_capability` using the captured default capability list, rather than assuming provider capabilities. Each run deletes its container. The no-copyuid variant strips only COPYUID response codes in the fixture proxy; other operations reach Dovecot. COPYUID counts below are upstream responses; hidden=yes means AckMail received none.

| Environment | Scenario | Result | COPYUID upstream / hidden | Fallback searches | Guard |
| --- | --- | --- | --- | --- | --- |
| default | single | PASS | 1 / no | 0 | no |
| default | bulk | PASS | 1 / no | 0 | no |
| default | read | PASS | 0 / no | 0 | no |
| default | undo | PASS | 2 / no | 0 | no |
| default | guard | PASS | 0 / no | 0 | yes |
| default | epoch | PASS | 0 / no | 0 | yes |
| no-move | single | PASS | 1 / no | 0 | no |
| no-move | bulk | PASS | 1 / no | 0 | no |
| no-move | read | PASS | 0 / no | 0 | no |
| no-move | undo | PASS | 2 / no | 0 | no |
| no-move | guard | PASS | 0 / no | 0 | yes |
| no-move | epoch | PASS | 0 / no | 0 | yes |
| neither | single | PASS | 0 / no | 0 | yes |
| neither | bulk | PASS | 0 / no | 0 | yes |
| neither | read | PASS | 0 / no | 0 | no |
| neither | undo | PASS | 0 / no | 0 | yes |
| neither | guard | PASS | 0 / no | 0 | yes |
| neither | epoch | PASS | 0 / no | 0 | yes |
| no-copyuid | single | PASS | 1 / yes | 1 | no |
| no-copyuid | bulk | PASS | 1 / yes | 3 | no |
| no-copyuid | read | PASS | 0 / yes | 0 | no |
| no-copyuid | undo | PASS | 2 / yes | 1 | no |
| no-copyuid | guard | PASS | 0 / yes | 0 | yes |
| no-copyuid | epoch | PASS | 0 / yes | 0 | yes |
| no-copyuid | undo-zero | PASS | 1 / yes | 1 | yes |
| no-copyuid | undo-multiple | PASS | 1 / yes | 1 | yes |

With neither MOVE nor UIDPLUS, single/bulk/archive requests refuse without any mutation; mark-read still works. With MOVE hidden and UIDPLUS retained, COPY + targeted STORE/UID EXPUNGE and undo complete. Missing/duplicate Message-ID fallback leaves the completed native move in the destination and refuses to create an undo identity. A substring-only search hit also refuses exact-header validation (`IdentityTests.test_substring_search_is_not_an_exact_identity`, failed before the fix). A stale selected destination view failed the first live legacy move; reopening EXAMINE after COPY fixes it, proved by `PartialCopyTests.test_destination_view_is_refreshed_after_copy` (failed before fix) and the no-move Dovecot run. Forced generation reset and queued local-reset guards make zero mutation commands in every variant. Real providers remain unverified.

Reproduce: run the default fixture with `--output /tmp/ackmail-rc1-dovecot-default.json`, then pass `--variant no-move` or `--variant neither --baseline /tmp/ackmail-rc1-dovecot-default.json` (both variants require the baseline argument). Use `--variant no-copyuid` for response-omission/undo ambiguity coverage. All require the explicit disposable `--docker-host`.

### rc1 complete flag reconciliation and empty expunge

`OldFlagTests.test_refresh_observes_old_read_flag` failed on all 100/5,000/50,000-message cases before full flag snapshots were retained. It now checks addition/removal of Seen, Flagged, Answered, Deleted and a custom keyword beyond the newest 40, plus v1 cache decoding, exact upgrade backup, v2/JSON flag round trips and every truncated v2 prefix. `ModelTests.test_all_flags_reach_model_and_disk` confirms new lowercase header flags, old-message flag changes, removal, asynchronous UI publication and persisted cache. `test_empty_mailbox_removes_ghosts` and `test_old_expunge_below_first_server_uid` confirm that no new headers are needed to remove expunged messages, with another account untouched. Release build and full local suite passed. These are mock-only assertions; real providers remain unverified.

### rc1 malformed IMAP / partial-commit verification

`Tests/imap_parser_fuzz_test.py` has three test groups and 33 actual-model scenarios: 19 malformed/truncated cases, 12 deterministically seeded overflowing UIDs, and two valid-response controls. The first baseline run had 25 failures, including release-process SIGTRAPs from unchecked UInt32 UID arithmetic. Follow-up cases caught missing FLAGS and preserved explanatory status text with braces. The corrected parser passes all 33: incomplete/invalid refreshes keep the previous 100 cached rows and committed watermark; valid controls fetch the new row and recover a faulted durable save. This is a loopback mock corpus, not exhaustive protocol proof or real-provider certification.

### rc1 wake / IDLE / network gates

`Tests/idle_resilience_test.py` checks the pure backoff extremes and six actual-model scenarios. Before the fix, the first retry measured 5.03 seconds and the healthy-IDLE timer test made two SELECTs instead of one. Afterward, retry gaps measured 1.93 and 4.19 seconds; healthy IDLE made one SELECT, the fallback account received its poll, and a slow polling account did not block a fast one. Ten wake calls and ten reconnect calls each produced one refresh round per account. Injected offline state started no polling and exposed offline/attention state. Silent IDLE reconnection measured 75.03 seconds with status restored to Live updates, below the test's 120-second limit. The configured watchdog is 45 seconds; blocking stream shutdown/catch-up time is included in the observed measurement.

The existing wake fix is preserved from `0374750` (the diff removes `if pendingRefresh { ... Task { await refresh() } }` and adds the interruption coalescer). No additional coordinator refactor was introduced. These are loopback measurements and injected path/wake events; real sleep/wake and provider outages remain external acceptance.
