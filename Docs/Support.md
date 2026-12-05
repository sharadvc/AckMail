# AckMail rc1 support and recovery

## Backup and restore

Settings → General → Backup & Restore → **Create backup…** exports accounts/settings, assistant history, local recovery drafts, schedules, snoozes and reminders. It excludes Keychain credentials and downloaded mail bodies. The export is unencrypted, limited to 100,000,000 bytes and contains private text. Use FileVault/encrypted storage; do not attach a backup to a bug report. Keep original attachment files and protect a complete data-directory copy when migrating Macs.

**Restore backup…** validates and stages the file; restart to apply it. Restored schedules are paused for review/rescheduling, never silently resent. Reconnect credentials in Settings on another Mac. Assistant history is re-encrypted under the destination Keychain key. Older encrypted-history backups require their original key: import on the original Mac, then create a portable export.

Before replacement, restore retains `restore-recovery-<UUID>.json` in `~/Library/Application Support/Boop`. This is an unencrypted before-image. If newer local drafts/settings were replaced, keep all copies and select that recovery file through Restore backup, then restart. Inspect the result before intentionally deleting recovery archives. A storage error leaves the recovery copy available; fix disk space/permissions and retry. Storage warnings can remain until restart even after a successful recovery.

For a full offline backup, quit AckMail and all AckMail MCP helpers, then copy `~/Library/Application Support/Boop` to encrypted storage. Keychain items are separate; never export credentials into the data directory. The directory includes cached mail and unfinished move evidence, so treat it as private.

## Refresh and mailbox cache recovery

Start with **Refresh** while online. A refused expired/generation-mismatched action must be repeated only after selecting a fresh message. If a legacy move was interrupted, inspect BOTH folders first; a copy may already exist. Keep `MoveReceipts` until resolved. If the app refuses an ambiguous recovery or undo, finish manually in provider webmail. Never delete the evidence just to retry COPY.

A user-facing single-folder cache-reset control is not implemented. The conservative maintenance workaround resets disposable caches for ALL accounts, preserving account settings, Keychain credentials, drafts, schedules, snoozes, reminders, history and move receipts. It requires quitting the app/helpers first and a complete private backup. It does not issue any mailbox mutation. Do not reset while a move/send is uncertain; resolve/check those in the provider first. Retained reminders/snoozes must be reviewed against newly synced messages before acting.

Run the following only after quitting AckMail and confirming no `AckMail` process remains. These commands move caches into a recovery directory; they do not delete them:

```sh
bash <<'SH'
set -euo pipefail
umask 077
if pgrep -x AckMail >/dev/null; then echo 'Quit AckMail and its helpers first.' >&2; exit 1; fi
ackmail_data="$HOME/Library/Application Support/Boop"
ackmail_recovery=$(mktemp -d "$HOME/AckMail-cache-recovery.XXXXXX")
ditto "$ackmail_data" "$ackmail_recovery/full-data-backup"
mkdir "$ackmail_recovery/quarantined-cache"
for ackmail_name in cache.bin cache.json uid-validity.json inbox-watermarks.json sync-snapshot.pending search-index.sqlite search-index.sqlite-wal search-index.sqlite-shm OfflineBodies; do
  if [[ -e "$ackmail_data/$ackmail_name" ]]; then
    mv "$ackmail_data/$ackmail_name" "$ackmail_recovery/quarantined-cache/"
  fi
done
echo "Recovery copy: $ackmail_recovery"
SH
```

Restart and let accounts refetch. Offline reading/search coverage will return gradually. Do not mix individual old cache/watermark/generation files back into the live directory. For rollback, quit again and restore the COMPLETE matching data-directory backup. Never remove `accounts.json`, `composer-draft.json`, `scheduled.json`, `MoveReceipts`, backup recovery files or Keychain entries as a cache repair.

## Privacy-safe diagnostics

From the source checkout:

```sh
python3 -B Scripts/diagnostics.py /absolute/new/AckMail-diagnostics.zip --app /Applications/AckMail.app
```

The ZIP contains validated app version/build/source revision, macOS version, architecture, collection time and signature-integrity success/failure. It intentionally excludes accounts, preferences, logs, message text/headers/addresses, hostname, user paths and credentials. It refuses an existing output path and uses owner-only permissions. `Tests/diagnostic_privacy_test.py` tests canary omission and overwrite refusal.

Include that ZIP, reproduction steps, the approximate time, and the visible numeric storage error code. Do not send exported backups, raw IMAP traces, history, Keychain exports, screenshots containing mail, or old performance logs. Additional samples/crash reports require a separate privacy review; no automatic crash upload is enabled by this release work. Diagnostics are metadata-only and cannot establish the cause of every problem.

## External acceptance requiring a human

Current automated mutations are restricted to disposable Dovecot. Real-provider acceptance is UNVERIFIED. No personal mailbox is authorized.

| Human step | Exact follow-up command / limit |
| --- | --- |
| Create a separate macOS test login containing ONLY dedicated Gmail/iCloud/Fastmail app-password accounts and a dedicated Outlook OAuth account; enter secrets through AckMail, not chat. Perform a synthetic single/bulk move, mark-read and archive/undo in each using the UI. | In that isolated login, after explicitly authorizing a read-only check: `/Applications/AckMail.app/Contents/MacOS/AckMail --selftest --capabilities`. This prints runtime pre/post-auth capabilities; it does not certify mutations. Record UI outcomes separately. |
| In the dedicated Outlook account, confirm refresh after expiry; then revoke the app consent and check that reconnect is requested. | In the isolated login run the same `--selftest --capabilities` command before/after revocation. Implementation baseline: `python3 -B Tests/oauth_refresh_test.py`. Actual provider token behavior still needs observation. |
| Send a synthetic `AckMail-rc1-SMTP-smoke` message from each dedicated provider through the app UI to a controlled IMAP/app-password recipient configured in the isolated test login. Confirm receipt and Sent; never repeat an uncertain send blindly. | `/Applications/AckMail.app/Contents/MacOS/AckMail --selftest --accountsearchtest "$ACKMAIL_DEDICATED_RECIPIENT" subject:AckMail-rc1-SMTP-smoke` (replace that variable with the configured dedicated recipient address). This read-only recipient search supports app-password accounts. Local-only submission baseline: `python3 -B Tests/scheduled_mock_test.py`. |
| Install full Xcode, select it with `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`, and accept its license. | `xcrun xctrace list templates`, then `xcrun xctrace record --template 'Time Profiler' --time-limit 10s --output /tmp/AckMail-headless.trace --launch -- .build/release/AckMail --bench`. This headless workload does not certify interactive scrolling/energy budgets. |
| Enable VoiceOver (Command-F5), then traverse account setup/picker, message list/reader, compose, Settings, AckAI model/account pickers, copy controls, collapse control and confirmation dialogs using keyboard navigation. Report unreachable/unlabeled controls. | `rg -n 'accessibility(Label|Hint|Value)|help\(' Sources/Boop/MainUI.swift Sources/Boop/Views.swift Sources/Boop/Agent.swift` locates relevant annotations for reported controls. There is no command that certifies a human VoiceOver pass. |

No credentials or full Xcode are required to build, run local regressions, sign locally, or package this rc.
