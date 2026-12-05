"""Runtime capability diagnostics must reflect pre/post-auth server replies."""
import socketserver
import subprocess
import threading
import unittest


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        authenticated = False
        self.wfile.write(b'* OK fixture\r\n')
        for line in self.rfile:
            tag, _, command = line.decode().strip().partition(' ')
            upper = command.upper()
            if upper.startswith('LOGIN '):
                authenticated = True
                reply = f'{tag} OK login\r\n'
            elif upper == 'CAPABILITY':
                caps = self.server.post if authenticated else 'IMAP4rev1 AUTH=PLAIN'
                reply = f'* CAPABILITY {caps}\r\n{tag} OK capability\r\n'
            elif upper.startswith('ENABLE '):
                reply = f'* ENABLED {command[7:]}\r\n{tag} OK enabled\r\n'
            elif upper == 'LOGOUT':
                return
            else:
                reply = f'{tag} BAD unexpected\r\n'
            self.wfile.write(reply.encode())
            self.wfile.flush()


class Server(socketserver.ThreadingTCPServer):
    daemon_threads = True


class CapabilityTests(unittest.TestCase):
    def test_dynamic_capabilities(self):
        for caps in ('IMAP4rev1 IDLE', 'IMAP4rev1 ENABLE QRESYNC CONDSTORE MOVE UIDPLUS'):
            with self.subTest(capabilities=caps), Server(('127.0.0.1', 0), Handler) as server:
                server.post = caps
                thread = threading.Thread(target=server.serve_forever, daemon=True)
                thread.start()
                try:
                    result = subprocess.run(['.build/release/AckMail', '--phase0b-capability-test', str(server.server_address[1])], capture_output=True, text=True, timeout=30)
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertIn('pre-auth: AUTH=PLAIN IMAP4REV1', result.stdout)
                    self.assertIn('post-auth: ' + ' '.join(sorted(caps.upper().split())), result.stdout)
                    self.assertIn('ENABLE: OK * ENABLED QRESYNC CONDSTORE' if 'ENABLE' in caps else 'ENABLE: not advertised', result.stdout)
                finally:
                    server.shutdown()
                    thread.join()


if __name__ == '__main__':
    unittest.main(verbosity=2)
