"""Verify COPYUID undo receipts and same-connection fallback identity checks."""
import socketserver
import subprocess
import threading
import unittest


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        def send(value):
            self.wfile.write(value.encode())
            self.wfile.flush()
        selected = ''
        send('* OK fixture\r\n')
        for line in self.rfile:
            tag, _, command = line.decode().strip().partition(' ')
            with self.server.lock:
                self.server.commands.append(command)
            reply = 'OK done'
            if command.startswith('SELECT '):
                selected = command.split(' ', 1)[1].strip('"')
                if selected == 'Archive':
                    self.server.archive_selects += 1
                generation = 7 if selected == 'INBOX' else (10 if self.server.reset and self.server.archive_selects > (0 if self.server.copyuid else 1) else 9)
                send(f'* OK [UIDVALIDITY {generation}] valid\r\n')
            elif command == 'CAPABILITY':
                send('* CAPABILITY IMAP4rev1 UIDPLUS MOVE\r\n')
            elif command.startswith('UID SEARCH UID '):
                uid = command.split()[-1]
                send(f'* SEARCH {uid}\r\n')
            elif command.startswith('UID SEARCH HEADER '):
                send('* SEARCH 42\r\n')
            elif command.startswith('UID FETCH '):
                header = ('Message-ID: ' + self.server.header + '\r\n\r\n').encode()
                send(f'* 1 FETCH (UID 42 FLAGS () BODY[HEADER.FIELDS (MESSAGE-ID)] {{{len(header)}}}\r\n')
                self.wfile.write(header)
                send(')\r\n')
            elif command.startswith('UID MOVE 1 '):
                if self.server.copyuid:
                    reply = 'OK [COPYUID 9 1 42] moved'
            elif command.startswith('UID STORE 1 '):
                pass
            elif command.startswith('UID MOVE 42 '):
                pass
            elif command.startswith('LOGIN '):
                pass
            elif command == 'LOGOUT':
                return
            else:
                reply = 'BAD unexpected'
            send(f'{tag} {reply}\r\n')


class Server(socketserver.ThreadingTCPServer):
    daemon_threads = True


class IdentityTests(unittest.TestCase):
    def exercise(self, copyuid, reset, empty_id=False, header="<original@example.test>"):
        with Server(('127.0.0.1', 0), Handler) as server:
            server.copyuid, server.reset, server.header = copyuid, reset, header
            server.archive_selects = 0
            server.commands, server.lock = [], threading.Lock()
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                command = ['.build/release/AckMail', '--selftest', '--movetest', str(server.server_address[1]), '--undoidentitytest']
                if reset:
                    command.append('--undo-reset')
                if empty_id:
                    command.append('--copyuid-no-message-id')
                result = subprocess.run(command, capture_output=True, text=True, timeout=15)
                self.assertEqual(result.returncode, 0 if header == "<original@example.test>" else 1, result.stdout + result.stderr)
                self.assertEqual(sum(c.startswith('UID MOVE 42 ') for c in server.commands), 0 if reset or header != "<original@example.test>" else 1, server.commands)
                self.assertEqual(sum(c.startswith('UID SEARCH HEADER ') for c in server.commands), 0 if copyuid else 1)
            finally:
                server.shutdown()
                thread.join()

    def test_queued_actions_expire_after_local_reset(self):
        with Server(('127.0.0.1', 0), Handler) as server:
            server.copyuid, server.reset = True, False
            server.archive_selects = 0
            server.commands, server.lock = [], threading.Lock()
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                result = subprocess.run(['.build/release/AckMail', '--selftest', '--movetest',
                    str(server.server_address[1]), '--epochidentitytest'], capture_output=True, text=True, timeout=15)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertEqual(sum(c.startswith('UID STORE ') for c in server.commands), 1, server.commands)
                self.assertFalse(any(c.startswith(('UID MOVE ', 'UID COPY ', 'UID EXPUNGE ')) for c in server.commands))
            finally:
                server.shutdown()
                thread.join()

    def test_substring_search_is_not_an_exact_identity(self):
        self.exercise(False, False, header="<original@example.test>.different")

    def test_copyuid_receipt_without_message_id(self):
        self.exercise(True, False, True)

    def test_copyuid_reset_rejects_reused_uid(self):
        self.exercise(True, True)

    def test_message_id_fallback_captures_generation(self):
        self.exercise(False, False)

    def test_reset_between_fallback_and_undo_is_rejected(self):
        self.exercise(False, True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
