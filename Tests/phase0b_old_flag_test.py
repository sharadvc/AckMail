"""Old flag additions/removals across 100, 5k and 50k mailboxes."""
import socketserver
import subprocess
import threading
import unittest


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        def send(value):
            if hasattr(self.server, 'bytes_sent'):
                self.server.bytes_sent += len(value.encode())
            self.wfile.write(value.encode())
            self.wfile.flush()

        send('* OK phase0b fixture\r\n')
        for line in self.rfile:
            if hasattr(self.server, 'commands'):
                self.server.commands.append(line.decode().strip().partition(' ')[2].split(' ')[0])
                self.server.bytes_received += len(line)
            tag, _, command = line.decode().strip().partition(' ')
            upper = command.upper()
            if upper.startswith('LOGIN '):
                send(f'{tag} OK login\r\n')
            elif upper.startswith('STATUS '):
                send(f'* STATUS INBOX (UNSEEN {self.server.count - 1})\r\n{tag} OK status\r\n')
            elif upper.startswith('SELECT '):
                self.server.round = getattr(self.server, 'round', 0) + 1
                send(f'* {self.server.count} EXISTS\r\n* OK [UIDVALIDITY 7] valid\r\n{tag} OK selected\r\n')
            elif upper.startswith('FETCH '):
                start, end = map(int, upper.split()[1].split(':'))
                for uid in range(start, end + 1):
                    flags = r'\Seen \Flagged' if uid == 1 else ''
                    if getattr(self.server, 'all_flags', False):
                        flagged_uid = 1 if self.server.round == 1 else 2
                        flags = r'\Seen \Flagged \Answered \Deleted custom-keyword' if uid == flagged_uid else ''
                    send(f'* {uid} FETCH (UID {uid} FLAGS ({flags}))\r\n')
                send(f'{tag} OK fetch\r\n')
            elif upper == 'LOGOUT':
                return
            else:
                send(f'{tag} BAD unexpected command\r\n')


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


class OldFlagTests(unittest.TestCase):
    def test_refresh_observes_old_read_flag(self):
        for count in (100, 5_000, 50_000):
            with self.subTest(messages=count), Server(('127.0.0.1', 0), Handler) as server:
                server.count = count
                server.all_flags = True
                thread = threading.Thread(target=server.serve_forever, daemon=True)
                thread.start()
                try:
                    result = subprocess.run(
                        ['./.build/release/AckMail', '--phase0b-old-flag', str(server.server_address[1]), str(count), '--all-flags'],
                        capture_output=True, text=True, timeout=30,
                    )
                    self.assertNotEqual(result.returncode, 2, result.stdout + result.stderr)
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                finally:
                    server.shutdown()
                    thread.join()


if __name__ == '__main__':
    unittest.main(verbosity=2)
