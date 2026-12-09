"""AppModel refresh tests using synthetic caches and isolated persistence."""
import contextlib
import email
import json
import re
import socketserver
import subprocess
import tempfile
import threading
import time
import unittest
from pathlib import Path


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        if getattr(self.server, 'smtp_mode', False):
            self.wfile.write(b'220 fixture SMTP\r\n'); self.wfile.flush()
            for line in self.rfile:
                command = line.upper()
                if command.startswith(b'EHLO '): response = b'250 fixture\r\n'
                elif command.startswith(b'AUTH '): response = b'235 authenticated\r\n'
                elif command.startswith((b'MAIL FROM:', b'RCPT TO:')): response = b'250 accepted\r\n'
                elif command.startswith(b'DATA'):
                    self.wfile.write(b'354 send data\r\n'); self.wfile.flush()
                    message = bytearray()
                    for chunk in self.rfile:
                        if chunk == b'.\r\n': break
                        message.extend(chunk)
                    self.server.sent.append(bytes(message))
                    response = b'250 queued\r\n'
                elif command.startswith(b'QUIT'): return
                else: response = b'500 unexpected\r\n'
                self.wfile.write(response); self.wfile.flush()
            return
        active = False
        def send(text):
            self.wfile.write(text.encode())
            self.wfile.flush()
        send('* OK fixture\r\n')
        try:
            for line in self.rfile:
                tag, _, command = line.decode().strip().partition(' ')
                upper = command.upper()
                if upper.startswith('LOGIN '):
                    send(f'{tag} OK login\r\n')
                elif upper == 'CAPABILITY':
                    send(f'* CAPABILITY IMAP4rev1 IDLE\r\n{tag} OK capability\r\n')
                elif upper == 'IDLE':
                    with self.server.lock:
                        self.server.idle_entries.append(time.monotonic())
                    if getattr(self.server, 'reject_idle', False):
                        send(f'{tag} NO disposable outage\r\n')
                    else:
                        send('+ idling\r\n')
                elif upper.startswith('EXAMINE '):
                    send(f'* OK [UIDVALIDITY 8] valid\r\n{tag} OK examine\r\n')
                elif upper in ('UID SEARCH ALL', 'UID SEARCH UNSEEN'):
                    ids = ' 1' if self.server.reuses_uid else ''
                    send(f'* SEARCH{ids}\r\n{tag} OK search\r\n')
                elif upper.startswith('UID SEARCH HEADER MESSAGE-ID ') and getattr(self.server, 'mcp_identity', False):
                    send(f'* SEARCH 1\r\n{tag} OK search\r\n')
                elif upper.startswith('STATUS '):
                    send(f'* STATUS INBOX (UNSEEN 0)\r\n{tag} OK status\r\n')
                elif upper.startswith('SELECT '):
                    with self.server.lock:
                        self.server.selects += 1
                        self.server.active += 1
                        active = True
                        self.server.maximum = max(self.server.maximum, self.server.active)
                    if self.server.release_file is not None:
                        deadline = time.monotonic() + 12
                        while not self.server.release_file.exists() and time.monotonic() < deadline:
                            time.sleep(0.01)
                    else:
                        time.sleep(self.server.delay)
                    if not self.server.omit_count:
                        send(f'* {self.server.count} EXISTS\r\n')
                    send(f'* OK [UIDVALIDITY 7] valid\r\n{tag} OK select\r\n')
                elif upper.startswith('FETCH '):
                    start, end = map(int, upper.split()[1].split(':'))
                    for sequence in range(start, end + 1):
                        uid = sequence + self.server.uid_offset
                        flags = (r'\Seen \Flagged \Answered \Deleted custom-keyword' if self.server.selects == 1 and uid in (1, 101) else '') if getattr(self.server, 'all_flags', False) else ''
                        send(f'* {sequence} FETCH (UID {uid} FLAGS ({flags}))\r\n')
                    with self.server.lock:
                        self.server.fetch_completed.append(time.monotonic())
                        self.server.active -= 1
                        active = False
                    send(f'{tag} OK fetch\r\n')
                elif upper.startswith('UID FETCH '):
                    if not self.server.omit_headers:
                        for uid in map(int, upper.split()[2].split(',')):
                            message_id = 'replacement' if self.server.reuses_uid else str(uid)
                            header = f'From: fixture@example.test\r\nSubject: Fixture\r\nMessage-ID: <{message_id}@example.test>\r\n\r\n'
                            flags = r'\seen \flagged \answered \deleted custom-keyword' if getattr(self.server, 'all_flags', False) and self.server.selects == 1 else ''
                            send(f'* {uid} FETCH (UID {uid} FLAGS ({flags}) BODY[HEADER.FIELDS ()] {{{len(header)}}}\r\n{header})\r\n')
                    send(f'{tag} OK fetch\r\n')
                elif upper.startswith('UID STORE '):
                    self.server.mutations += 1
                    send(f'{tag} OK flags\r\n')
                elif upper.startswith('APPEND ') and getattr(self.server, 'mcp_identity', False):
                    length = int(re.search(r'\{(\d+)\}$', command).group(1))
                    send('+ ready\r\n')
                    self.server.drafts.append(self.rfile.read(length))
                    assert self.rfile.read(2) == b'\r\n'
                    send(f'{tag} OK appended\r\n')
                elif upper == 'LOGOUT':
                    return
                else:
                    send(f'{tag} BAD unexpected\r\n')
        finally:
            if active:
                with self.server.lock:
                    self.server.active -= 1


class Server(socketserver.ThreadingTCPServer):
    daemon_threads = True


@contextlib.contextmanager
def fixture(count, delay):
    with Server(('127.0.0.1', 0), Handler) as server:
        server.count, server.delay = count, delay
        server.selects = server.active = server.maximum = server.mutations = 0
        server.idle_entries = []
        server.fetch_completed = []
        server.omit_headers = False
        server.omit_count = False
        server.reuses_uid = False
        server.uid_offset = 0
        server.release_file = None
        server.lock = threading.Lock()
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            yield server
        finally:
            server.shutdown()
            thread.join()


class ModelTests(unittest.TestCase):
    def test_single_cached_arrival_reaches_search_index(self):
        with fixture(100, 0) as slow, fixture(100, 0) as fast:
            self.run_scenario('index-single-arrival', slow, fast)

    def test_mcp_write_requires_native_approval(self):
        with fixture(100, 0) as slow, fixture(100, 0) as fast:
            slow.mcp_identity = True
            slow.drafts = []
            fast.smtp_mode = True
            fast.sent = []
            self.run_scenario('mcp-approval', slow, fast)
            self.assertEqual(slow.mutations, 1, 'Only the individually approved action may mutate')
            self.assertEqual(len(slow.drafts), 1, 'Only the individually approved draft may be saved')
            draft = email.message_from_bytes(slow.drafts[0])
            self.assertEqual(draft['To'], 'fixture@example.test')
            self.assertEqual(draft.get_payload(decode=True).decode(), 'Reviewed fixture draft')
            self.assertEqual(len(fast.sent), 1, 'Only the individually approved reply may be sent')
            reply = email.message_from_bytes(fast.sent[0])
            self.assertEqual(reply['To'], 'fixture@example.test')
            self.assertEqual(reply.get_payload(decode=True).decode(), 'Reviewed fixture reply\n\nFixture Signature')

    def test_prepared_reply_is_frozen(self):
        with fixture(100, 0) as slow, fixture(100, 0) as fast:
            self.run_scenario('prepared-reply', slow, fast)

    def test_final_batch_updates_category(self):
        with fixture(100, 0) as slow, fixture(100, 0) as fast:
            self.run_scenario('final-batch-category', slow, fast)

    def run_scenario(self, mode, slow, fast):
        with tempfile.TemporaryDirectory(prefix='ackmail-model-phase0b-') as directory:
            if mode == 'fast-during-all':
                slow.release_file = Path(directory) / 'release-slow'
            result = subprocess.run(['.build/release/AckMail', '--phase0b-model-test', mode,
                                     str(slow.server_address[1]), str(fast.server_address[1]), directory],
                                    capture_output=True, text=True, timeout=150)
            self.assertNotEqual(result.returncode, 2, result.stdout + result.stderr)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            return result.stdout

    def test_first_use_persists_generation_after_refetch(self):
        with fixture(100, 0) as slow, fixture(100, 0) as fast:
            self.run_scenario('tofu', slow, fast)

    def test_all_flags_reach_model_and_disk(self):
        with fixture(101, 0) as slow, fixture(100, 0) as fast:
            slow.all_flags = True
            self.run_scenario('all-flags', slow, fast)

    def test_empty_mailbox_removes_ghosts(self):
        with fixture(0, 0) as slow, fixture(100, 0) as fast:
            self.run_scenario('empty', slow, fast)

    def test_old_expunge_below_first_server_uid(self):
        with fixture(99, 0) as slow, fixture(100, 0) as fast:
            slow.uid_offset = 1
            self.run_scenario('old-expunge', slow, fast)

    def test_failed_snapshot_keeps_cursor_and_recovers_on_launch(self):
        with fixture(101, 0) as slow, fixture(100, 0) as fast:
            self.run_scenario('watermark', slow, fast)

    def test_directory_sync_failure_keeps_generation_unverified(self):
        with fixture(101, 0) as slow, fixture(100, 0) as fast:
            self.run_scenario('directory-sync-failure', slow, fast)

    def test_missing_fetch_does_not_advance_cursor(self):
        with fixture(101, 0) as slow, fixture(100, 0) as fast:
            slow.omit_headers = True
            self.run_scenario('missing-fetch', slow, fast)

    def test_missing_message_count_preserves_cache(self):
        with fixture(0, 0) as slow, fixture(100, 0) as fast:
            slow.omit_count = True
            self.run_scenario('missing-count', slow, fast)

    def test_fast_account_is_not_deferred(self):
        with fixture(100, 0.6) as slow, fixture(100, 0) as fast:
            self.run_scenario('fast', slow, fast)
            self.assertTrue(fast.fetch_completed and slow.fetch_completed)
            self.assertLess(fast.fetch_completed[0], slow.fetch_completed[0])

    def test_same_folder_refreshes_are_serial(self):
        with fixture(100, 0.3) as slow, fixture(100, 0) as fast:
            self.run_scenario('overlap', slow, fast)
            self.assertLessEqual(slow.maximum, 1)
            self.assertLessEqual(slow.selects, 2)

    def test_fast_account_can_refresh_again_during_all_account_refresh(self):
        with fixture(100, 1.5) as slow, fixture(100, 0) as fast:
            self.run_scenario('fast-during-all', slow, fast)
            self.assertEqual(len(fast.fetch_completed), 2)
            self.assertLess(fast.fetch_completed[-1], slow.fetch_completed[0])

    def test_bulk_refuses_uids_during_invalidation(self):
        with fixture(100, 0) as slow, fixture(100, 0) as fast:
            self.run_scenario('during-reset', slow, fast)
            self.assertEqual(slow.mutations, 0)

    def test_expired_undo_is_visible(self):
        with fixture(100, 0) as slow, fixture(100, 0) as fast:
            self.run_scenario('expired-undo', slow, fast)

    def test_account_removal_invalidates_queued_actions(self):
        with fixture(100, 0) as slow, fixture(100, 0) as fast:
            self.run_scenario('removed-account-epoch', slow, fast)

    def test_failed_account_removal_preserves_live_account(self):
        with fixture(100, 0) as slow, fixture(100, 0) as fast:
            self.run_scenario('remove-account-write-failure', slow, fast)

    def test_account_removal_refuses_unresolved_mail(self):
        with fixture(100, 0) as slow, fixture(100, 0) as fast:
            self.run_scenario('remove-account-with-queue', slow, fast)

    def test_idle_retry_increases_with_jitter(self):
        with fixture(100, 0) as slow, fixture(100, 0) as fast:
            slow.reject_idle = True
            self.run_scenario('idle-retry', slow, fast)
            self.assertGreaterEqual(len(slow.idle_entries), 2)
            first = slow.idle_entries[1] - slow.idle_entries[0]
            self.assertLess(first, 3.5, 'First retry still uses the fixed five-second delay')
            self.assertGreaterEqual(len(slow.idle_entries), 3)
            second = slow.idle_entries[2] - slow.idle_entries[1]
            self.assertGreater(second, first * 1.25, 'Retry remains a fixed delay')
            self.assertLess(first, 3.5)
            print(f'IDLE retry gaps: {first:.2f}s, {second:.2f}s')

    def test_healthy_idle_suppresses_only_its_own_polling(self):
        with fixture(100, 0) as slow, fixture(100, 0) as fast:
            self.run_scenario('idle-poll', slow, fast)
            self.assertEqual(len(slow.idle_entries), 1)
            self.assertEqual(slow.selects, 1, 'Healthy IDLE account was timer-polled')
            self.assertEqual(fast.selects, 1, 'Fallback account did not receive one poll')

    def test_fallback_timer_keeps_fast_accounts_independent(self):
        with fixture(100, 0.6) as slow, fixture(100, 0) as fast:
            self.run_scenario('poll-fast', slow, fast)
            self.assertLess(fast.fetch_completed[0], slow.fetch_completed[0])

    def test_network_flaps_remain_offline_and_coalesce_reconnect(self):
        with fixture(100, 0.3) as slow, fixture(100, 0) as fast:
            self.run_scenario('network-flaps', slow, fast)
            self.assertEqual(slow.selects, 1)
            self.assertEqual(fast.selects, 1)

    def test_wake_burst_catches_up_once(self):
        with fixture(100, 0.3) as slow, fixture(100, 0) as fast:
            self.run_scenario('wake', slow, fast)
            self.assertEqual(slow.selects, 1, 'wake burst scheduled more than one refresh')

    def test_uidvalidity_invalidates_all_stores(self):
        with fixture(0, 0) as slow, fixture(100, 0) as fast:
            output = self.run_scenario('reset', slow, fast)
            self.assert_reset_result(output)

    def test_uidvalidity_refetches_reused_uid(self):
        with fixture(1, 0) as slow, fixture(100, 0) as fast:
            slow.reuses_uid = True
            self.assert_reset_result(self.run_scenario('reset-reused', slow, fast))

    def assert_reset_result(self, output):
        lines = [line for line in output.splitlines() if line.startswith('RESET_PROBE ')]
        self.assertEqual(len(lines), 1, output)
        results = json.loads(lines[0].partition(' ')[2])
        self.assertTrue(results.pop('fixture_completed'), results)
        for store, correct in results.items():
            with self.subTest(store=store):
                self.assertTrue(correct, f'UIDVALIDITY reset violated {store}')

    def test_silent_idle_is_reconnected_within_two_minutes(self):
        with fixture(100, 0) as slow, fixture(100, 0) as fast:
            output = self.run_scenario('silent', slow, fast)
            self.assertGreaterEqual(len(slow.idle_entries), 2, output)
            elapsed = slow.idle_entries[1] - slow.idle_entries[0]
            print(f'\nSilent IDLE reconnect interval: {elapsed:.2f}s; {output.splitlines()[-1]}')
            self.assertLess(elapsed, 120)


if __name__ == '__main__':
    unittest.main(verbosity=2)
