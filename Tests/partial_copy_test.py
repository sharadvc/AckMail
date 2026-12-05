"""Restarted COPY/STORE/UID EXPUNGE moves must preserve data without duplicate COPY."""
from pathlib import Path
import copy
import json
import os
import re
import shlex
import signal
import socketserver
import subprocess
import tempfile
import threading
import unittest


def uid_set(text, maximum):
    result = set()
    for item in text.split(','):
        bounds = item.split(':')
        start = maximum if bounds[0] == '*' else int(bounds[0])
        end = maximum if bounds[-1] == '*' else int(bounds[-1])
        result.update(range(min(start, end), max(start, end) + 1))
    return result


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        def send(text):
            self.wfile.write(text.encode())
            self.wfile.flush()
        def drop(point):
            with self.server.lock:
                if self.server.drop == point and not self.server.dropped:
                    self.server.dropped = True
                    return True
            return False
        selected = 'INBOX'
        selected_snapshot = None
        send('* OK disposable partial-copy fixture\r\n')
        try:
            for line in self.rfile:
                tag, _, command = line.decode().strip().partition(' ')
                upper = command.upper()
                with self.server.lock:
                    box = self.server.boxes[selected]
                    maximum = max(box, default=1)
                    if upper.startswith(('SELECT ', 'EXAMINE ')):
                        selected = shlex.split(command)[1]
                        box = self.server.boxes[selected]
                        selected_snapshot = copy.deepcopy(box)
                        next_uid = self.server.next_uid if selected == 'Archive' else max(box, default=0) + 1
                        send(f'* {len(box)} EXISTS\r\n* OK [UIDVALIDITY {self.server.generations[selected]}] generation\r\n* OK [UIDNEXT {next_uid}] next\r\n')
                    elif upper == 'CAPABILITY':
                        send('* CAPABILITY IMAP4rev1 UIDPLUS\r\n')
                    elif upper.startswith('UID SEARCH '):
                        wanted = set(box)
                        requested = re.search(r'\bUID\s+([0-9:*,]+)', command, re.I)
                        if requested:
                            wanted &= uid_set(requested[1], maximum)
                        if 'HEADER MESSAGE-ID' in upper:
                            tokens = shlex.split(command)
                            position = next(i for i, token in enumerate(tokens) if token.upper() == 'MESSAGE-ID')
                            expected = tokens[position + 1].lower()
                            wanted = {uid for uid in wanted if expected in box[uid]['id'].lower()}
                        send('* SEARCH' + ''.join(f' {uid}' for uid in sorted(wanted)) + '\r\n')
                    elif upper.startswith('UID FETCH '):
                        if selected == 'Archive' and self.server.stale_selected_view:
                            box = selected_snapshot
                        requested = uid_set(command.split()[2], maximum)
                        for sequence, uid in enumerate(sorted(box), 1):
                            if uid not in requested:
                                continue
                            flags = ' '.join(sorted(box[uid]['flags']))
                            header = f'Message-ID: {box[uid]["id"]}\r\n\r\n'.encode()
                            send(f'* {sequence} FETCH (UID {uid} FLAGS ({flags}) BODY[HEADER.FIELDS (MESSAGE-ID)] {{{len(header)}}}\r\n')
                            self.wfile.write(header)
                            send(')\r\n')
                    elif upper.startswith('UID COPY '):
                        if drop('before-copy'):
                            return
                        requested = sorted(uid_set(command.split()[2], maximum) & box.keys())
                        targets = []
                        for uid in requested:
                            target = self.server.next_uid
                            self.server.next_uid += 1
                            self.server.boxes['Archive'][target] = copy.deepcopy(box[uid])
                            targets.append(target)
                        self.server.copied += len(requested)
                        self.server.copy_commands += 1
                        if drop('copy-before-ack'):
                            return
                        response = 'OK copied'
                        if requested and self.server.copyuid:
                            response = f'OK [COPYUID {self.server.generations["Archive"]} {",".join(map(str, requested))} {",".join(map(str, targets))}] copied'
                        send(f'{tag} {response}\r\n')
                        if drop('copy-after-ack'):
                            return
                        continue
                    elif upper.startswith('UID STORE '):
                        requested = uid_set(command.split()[2], maximum) & box.keys()
                        for uid in requested:
                            box[uid]['flags'].add('\\Deleted')
                        self.server.store_commands += 1
                        if drop('store-before-ack'):
                            return
                        send(f'{tag} OK flags\r\n')
                        if drop('store-after-ack'):
                            return
                        continue
                    elif upper.startswith('UID EXPUNGE '):
                        requested = uid_set(command.split()[2], maximum) & box.keys()
                        for uid in sorted(requested):
                            if '\\Deleted' in box[uid]['flags']:
                                del box[uid]
                                send('* 1 EXPUNGE\r\n')
                        if drop('expunge-before-ack'):
                            return
                        send(f'{tag} OK expunged\r\n')
                        if drop('expunge-after-ack'):
                            return
                        continue
                    elif upper == 'EXPUNGE':
                        self.server.unsafe_expunge = True
                        send(f'{tag} BAD unscoped expunge refused\r\n')
                        continue
                    elif upper == 'LOGOUT':
                        return
                    elif not upper.startswith('LOGIN '):
                        send(f'{tag} BAD unsupported fixture command\r\n')
                        continue
                    send(f'{tag} OK fixture\r\n')
        except (BrokenPipeError, ConnectionResetError):
            pass


class Server(socketserver.ThreadingTCPServer):
    daemon_threads = True


class PartialCopyTests(unittest.TestCase):
    def exercise(self, point, bulk=False, split_retry=False, fault=None, mutation=None, copyuid=True, stale_selected_view=False):
        with Server(('127.0.0.1', 0), Handler) as server, tempfile.TemporaryDirectory(prefix='ackmail-partial-copy-') as directory:
            server.lock = threading.RLock()
            server.drop, server.dropped = point, False
            server.copyuid = copyuid
            server.stale_selected_view = stale_selected_view
            server.next_uid = 42
            server.generations = {'INBOX': 7, 'Archive': 9}
            server.boxes = {'INBOX': {1: {'id': '<fixture-1@example.test>', 'flags': set()},
                                      2: {'id': '<unrelated@example.test>', 'flags': {'\\Deleted'}}}, 'Archive': {}}
            if bulk:
                server.boxes['INBOX'][3] = {'id': '<fixture-3@example.test>', 'flags': set()}
            server.copied = server.copy_commands = server.store_commands = 0
            server.unsafe_expunge = False
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            def attempt(uids, crash=None):
                environment = {key: value for key, value in os.environ.items() if key != 'BOOP_FAULT'}
                if crash:
                    environment['BOOP_FAULT'] = crash
                result = subprocess.run(['.build/release/AckMail', '--selftest', '--partial-copy-test',
                    str(server.server_address[1]), directory, ','.join(map(str, uids))],
                    capture_output=True, text=True, env=environment, timeout=20)
                if crash:
                    self.assertEqual(result.returncode, -signal.SIGKILL, 'Receipt crash boundary was not reached')
                    return 'killed'
                self.assertEqual(result.returncode, 0, result.stderr)
                return json.loads(result.stdout.strip())['outcome']
            try:
                uids = [1, 3] if bulk else [1]
                first = attempt(uids, fault)
                if stale_selected_view:
                    self.assertEqual(first, "succeeded", "Destination view did not discover the newly copied message")
                if mutation:
                    with server.lock:
                        if mutation == 'destination-generation':
                            server.generations['Archive'] += 1
                        elif mutation == 'source-flags':
                            server.boxes['INBOX'][1]['flags'].add('\\Flagged')
                        elif mutation == 'missing-copy':
                            server.boxes['Archive'].clear()
                        elif mutation == 'ambiguous-copy':
                            server.boxes['Archive'][server.next_uid] = copy.deepcopy(server.boxes['Archive'][42])
                            server.next_uid += 1
                        elif mutation == 'substring-copy':
                            server.boxes['Archive'][42]['id'] += '.different'
                if split_retry:
                    final = [attempt([uid]) for uid in uids]
                else:
                    final = [attempt(uids)]
                if mutation:
                    self.assertEqual(final, ['refused'])
                    self.assertEqual(server.copied, len(uids), 'Unsafe retry issued another COPY')
                    self.assertEqual(server.store_commands, 0, 'Unverified destination allowed source removal')
                    self.assertEqual(set(server.boxes['INBOX']), {1, 2})
                elif point == 'before-copy':
                    self.assertEqual(final, ['refused'])
                    self.assertEqual(set(server.boxes['INBOX']), {1, 2})
                    self.assertFalse(server.boxes['Archive'])
                else:
                    self.assertEqual(server.copied, len(uids), 'Retry issued another COPY and duplicated mail')
                    self.assertEqual(len(server.boxes['Archive']), len(uids))
                    self.assertEqual(set(server.boxes['INBOX']), {2}, 'Requested move did not converge')
                    if first != 'succeeded':
                        self.assertTrue(all(value == 'succeeded' for value in final), 'Receipt did not reconcile a completed/partial transfer')
                self.assertFalse(server.unsafe_expunge)
                self.assertEqual(server.boxes['INBOX'][2]['flags'], {'\\Deleted'}, 'Unrelated deleted mail was touched')
            finally:
                server.shutdown()
                thread.join()

    def test_drop_before_copy_refuses_ambiguous_retry(self):
        self.exercise('before-copy')

    def test_drop_between_each_copy_store_expunge_boundary(self):
        for point in ('copy-before-ack', 'copy-after-ack', 'store-before-ack', 'store-after-ack', 'expunge-before-ack', 'expunge-after-ack'):
            with self.subTest(point=point):
                self.exercise(point)

    def test_bulk_copy_retry_can_be_split_without_duplicates(self):
        self.exercise('copy-before-ack', bulk=True, split_retry=True)

    def test_retry_refuses_changed_or_ambiguous_identity(self):
        for mutation in ('destination-generation', 'source-flags', 'missing-copy', 'ambiguous-copy', 'substring-copy'):
            with self.subTest(mutation=mutation):
                self.exercise('copy-before-ack', mutation=mutation)

    def test_destination_view_is_refreshed_after_copy(self):
        self.exercise(None, stale_selected_view=True)

    def test_missing_copyuid_uses_unique_exact_header(self):
        self.exercise(None, copyuid=False)

    def test_kill_after_confirmed_receipt_recovers_on_relaunch(self):
        self.exercise(None, fault='after-copy-receipt')


if __name__ == '__main__':
    unittest.main(verbosity=2)
