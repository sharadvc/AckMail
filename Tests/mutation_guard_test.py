"""UID mutations must reject missing/wrong epoch tickets before any wire write."""
import socketserver
import subprocess
import threading


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        def send(value):
            self.wfile.write(value.encode())
            self.wfile.flush()
        send('* OK local mutation guard fixture\r\n')
        selected = 'INBOX'
        for line in self.rfile:
            tag, _, command = line.decode().strip().partition(' ')
            verb = command.upper().split()
            if len(verb) > 1 and verb[0] == 'UID' and verb[1] in ('STORE', 'COPY', 'MOVE', 'EXPUNGE'):
                self.server.mutations.append((verb[1], verb[2]))
            completion = 'OK fixture'
            if command.startswith('SELECT '):
                selected = command.split(' ', 1)[1].strip('"')
                generation = 7 if selected == 'INBOX' else 9
                send(f'* 2 EXISTS\r\n* OK [UIDVALIDITY {generation}] generation\r\n')
            elif command == 'CAPABILITY':
                send('* CAPABILITY IMAP4rev1 UIDPLUS MOVE\r\n')
            elif command.startswith('UID SEARCH UID '):
                send('* SEARCH ' + command.split()[-1].replace(',', ' ') + '\r\n')
            elif command.startswith('UID FETCH '):
                uid = int(command.split()[2])
                raw = b'Message-ID: <fixture@example.test>\r\nContent-Type: text/plain\r\n\r\nFixture body\r\n'
                send(f'* 1 FETCH (UID {uid} BODY[] {{{len(raw)}}}\r\n')
                self.wfile.write(raw)
                send(')\r\n')
            elif command.startswith('UID MOVE '):
                uidset = command.split()[2]
                destination = '42:43' if ',' in uidset else ('3' if selected == 'Archive' else '42')
                generation = 7 if selected == 'Archive' else 9
                completion = f'OK [COPYUID {generation} {uidset} {destination}] moved'
            elif command == 'LOGOUT':
                return
            send(f'{tag} {completion}\r\n')


class Server(socketserver.ThreadingTCPServer):
    daemon_threads = True


with Server(('127.0.0.1', 0), Handler) as server:
    server.mutations = []
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        result = subprocess.run(['.build/release/AckMail', '--selftest', '--movetest',
                                 str(server.server_address[1]), '--mutation-guard-matrix'],
                                capture_output=True, text=True, timeout=20)
        assert result.returncode == 0 and server.mutations == [('STORE', '100'), ('STORE', '101')], (result.stdout, result.stderr, server.mutations)
    finally:
        server.shutdown()
        thread.join()
print('Missing, wrong-account and wrong-mailbox tickets refuse every UID mutation')

subprocess.run(['python3', '-B', 'Tests/phase0b_model_test.py',
                'ModelTests.test_expired_undo_is_visible',
                'ModelTests.test_account_removal_invalidates_queued_actions',
                'ModelTests.test_bulk_refuses_uids_during_invalidation'], check=True, timeout=45)
