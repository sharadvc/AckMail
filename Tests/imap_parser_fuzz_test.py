"""Malformed FETCH must not crash or commit a partial AppModel snapshot."""
import random
import socketserver
import subprocess
import tempfile
import unittest
from phase0b_model_test import fixture


class CorruptHandler(socketserver.StreamRequestHandler):
    def handle(self):
        def send(text):
            self.wfile.write(text.encode()); self.wfile.flush()
        send('* OK disposable parser fixture\r\n')
        try:
            for line in self.rfile:
                tag, _, command = line.decode().strip().partition(' ')
                if command.startswith('LOGIN '):
                    send(f'{tag} OK login\r\n')
                elif command.startswith('STATUS '):
                    send(f'* STATUS INBOX (UNSEEN 101)\r\n{tag} OK status\r\n')
                elif command.startswith('SELECT '):
                    send(f'* 101 EXISTS\r\n* OK [UIDVALIDITY 7] generation\r\n{tag} OK select\r\n')
                elif command.startswith('FETCH '):
                    for uid in range(1, 102):
                        send(f'* {uid} FETCH (UID {uid} FLAGS ())\r\n')
                    send(f'{tag} OK fetch\r\n')
                elif command.startswith('UID FETCH '):
                    self.server.reached = True
                    header = b'From: fixture@example.test\r\nSubject: Complete fixture\r\nMessage-ID: <101@example.test>\r\n\r\n'
                    kind, value = self.server.payload
                    uid = value if kind == 'uid' else '101'
                    flags = '' if kind == 'flags' else ' FLAGS ()'
                    if kind == 'literal':
                        send(f'* 101 FETCH (UID 101 FLAGS () BODY[HEADER.FIELDS ()] {value}\r\n')
                    elif kind == 'missing':
                        send('* 101 FETCH (UID 101 FLAGS () BODY[HEADER.FIELDS ()] NIL)\r\n')
                    else:
                        send(f'* 101 FETCH (UID {uid}{flags} BODY[HEADER.FIELDS ()] {{{len(header)}}}\r\n')
                        if kind == 'partial':
                            self.wfile.write(header[:17]); self.wfile.flush(); return
                        self.wfile.write(header)
                        send(')\r\n')
                        if kind == 'duplicate':
                            send(f'* 101 FETCH (UID 101 FLAGS () BODY[HEADER.FIELDS ()] {{{len(header)}}}\r\n')
                            self.wfile.write(header); send(')\r\n')
                    send(f'{tag} {value if kind == "status" else "OK fetch"}\r\n')
                    return
                elif command == 'LOGOUT':
                    return
                else:
                    send(f'{tag} BAD unsupported\r\n')
        except (BrokenPipeError, ConnectionResetError):
            pass


class ParserTests(unittest.TestCase):
    def run_payload(self, kind, value='', positive=False):
        with fixture(101, 0) as slow, fixture(100, 0) as fast, tempfile.TemporaryDirectory(prefix='ackmail-model-phase0b-') as directory:
            slow.RequestHandlerClass = CorruptHandler
            slow.payload, slow.reached = (kind, value), False
            result = subprocess.run(['.build/release/AckMail', '--phase0b-model-test',
                'watermark' if positive else 'missing-fetch', str(slow.server_address[1]), str(fast.server_address[1]), directory],
                capture_output=True, text=True, timeout=20)
            self.assertTrue(slow.reached, 'Malformed FETCH boundary was not reached')
            self.assertEqual(result.returncode, 0, f'{kind}/{value}: parser crashed or committed bad data (exit {result.returncode}); {result.stdout[-600:]}')

    def test_valid_response_positive_control(self):
        self.run_payload('valid', positive=True)
        self.run_payload('status', 'OK explanatory {text}', positive=True)

    def test_malformed_and_truncated_table(self):
        cases = [('partial', ''), ('missing', ''), ('duplicate', ''), ('flags', ''),
                 ('status', 'OKAY'), ('status', 'OK[bogus]'),
                 ('uid', '42949672960'), ('uid', '101x'), ('uid', '-101'), ('uid', '+101'),
                 ('uid', '0'), ('uid', '101 UID 102')]
        cases += [('literal', marker) for marker in ('{-1}', '{x}', '{0}', '{67108865}', '{999999999999999999999999999999}', '{10+}', '{10')]
        for kind, value in cases:
            with self.subTest(kind=kind, value=value):
                self.run_payload(kind, value)

    def test_seeded_overflow_uid_fuzz(self):
        rng = random.Random(8257)
        for _ in range(12):
            value = str(rng.randrange(2**32, 10**rng.randrange(12, 70)))
            with self.subTest(digits=len(value)):
                self.run_payload('uid', value)


if __name__ == '__main__':
    unittest.main(verbosity=2)
