"""Native and UIDPLUS move fixtures with real copy identity/flag state."""
import copy
import re
import shlex
import socketserver
import subprocess
import threading


def exercise(native, fail=False, missing=False, precap=False, validity=7, changed=False, unknown=False):
    commands = []
    source = {uid: {'id': f'<fixture-{uid}@example.test>', 'flags': set()} for uid in (1, 2, 3) if not (missing and uid == 1)}
    destination = {}

    class Handler(socketserver.StreamRequestHandler):
        def handle(self):
            def send(value):
                self.wfile.write(value.encode())
                self.wfile.flush()
            selected = 'INBOX'
            send('* OK local move fixture\r\n')
            try:
                for line in self.rfile:
                    tag, _, command = line.decode().strip().partition(' ')
                    with server.lock:
                        commands.append('LOGIN <redacted>' if command.startswith('LOGIN ') else command)
                        box = source if selected == 'INBOX' else destination
                        reply = 'OK done'
                        if command.startswith(('SELECT ', 'EXAMINE ')):
                            selected = shlex.split(command)[1]
                            box = source if selected == 'INBOX' else destination
                            generation = validity if selected == 'INBOX' else 9
                            send(f'* {len(box)} EXISTS\r\n')
                            if generation is not None:
                                send(f'* OK [UIDVALIDITY {generation}] generation\r\n')
                            send(f'* OK [UIDNEXT {server.next_uid if selected == "Archive" else 4}] next\r\n')
                        elif command.startswith('UID SEARCH UID '):
                            requested = set(map(int, command.split()[3].split(',')))
                            send('* SEARCH' + ''.join(f' {uid}' for uid in sorted(requested & box.keys())) + '\r\n')
                        elif command.startswith('UID FETCH '):
                            requested = set(map(int, command.split()[2].split(',')))
                            for sequence, uid in enumerate(sorted(box), 1):
                                if uid not in requested:
                                    continue
                                raw = f'Message-ID: {box[uid]["id"]}\r\n\r\n'.encode()
                                flags = ' '.join(sorted(box[uid]['flags']))
                                send(f'* {sequence} FETCH (UID {uid} FLAGS ({flags}) BODY[HEADER.FIELDS (MESSAGE-ID)] {{{len(raw)}}}\r\n')
                                self.wfile.write(raw)
                                send(')\r\n')
                        elif command == 'CAPABILITY':
                            send('* CAPABILITY IMAP4rev1 UIDPLUS' + (' MOVE' if native else '') + '\r\n')
                        elif command.startswith(('UID MOVE ', 'UID COPY ')):
                            requested = sorted(set(map(int, command.split()[2].split(','))) & box.keys())
                            if fail and requested == [2, 3]:
                                reply = 'NO fixture rejected batch'
                            else:
                                targets = []
                                for uid in requested:
                                    target = server.next_uid
                                    server.next_uid += 1
                                    destination[target] = copy.deepcopy(box[uid])
                                    targets.append(target)
                                    if command.startswith('UID MOVE '):
                                        del box[uid]
                                if requested:
                                    reply = f'OK [COPYUID 9 {",".join(map(str, requested))} {",".join(map(str, targets))}] copied'
                        elif command.startswith('UID STORE '):
                            for uid in set(map(int, command.split()[2].split(','))) & box.keys():
                                box[uid]['flags'].add('\\Deleted')
                        elif command.startswith('UID EXPUNGE '):
                            for uid in set(map(int, command.split()[2].split(','))) & box.keys():
                                if '\\Deleted' in box[uid]['flags']:
                                    del box[uid]
                        elif precap and command.startswith('LOGIN '):
                            reply = 'OK [CAPABILITY IMAP4rev1 UIDPLUS' + (' MOVE' if native else '') + '] authenticated'
                        elif command == 'LOGOUT':
                            return
                        send(f'{tag} {reply}\r\n')
            except (BrokenPipeError, ConnectionResetError):
                pass

    class Server(socketserver.ThreadingTCPServer):
        daemon_threads = True

    with Server(('127.0.0.1', 0), Handler) as server:
        server.lock = threading.Lock()
        server.next_uid = 42
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            args = ['.build/release/AckMail', '--selftest', '--movetest', str(server.server_address[1])]
            args += ['--movefail'] if fail else []
            args += ['--movemissing'] if missing else []
            args += ['--movevaliditytest'] if changed else []
            args += ['--unknown-generation'] if unknown else []
            result = subprocess.run(args, capture_output=True, text=True, timeout=30)
            assert result.returncode == 0, result.stdout + result.stderr
        finally:
            server.shutdown()
            thread.join()
    if changed:
        assert sum(command.startswith('SELECT ') for command in commands) == 3
        assert not any(command.startswith(('UID MOVE ', 'UID COPY ', 'UID STORE ', 'UID EXPUNGE ')) for command in commands)
        print(f'UIDVALIDITY {validity!r} blocked all mutations')
        return
    if missing:
        assert not any(command.startswith(('UID MOVE ', 'UID COPY ')) for command in commands)
        print('missing message rejected')
        return
    if precap:
        assert 'CAPABILITY' not in commands
    assert sum(command.startswith('UID MOVE ') for command in commands) == (2 if native else 0)
    assert sum(command.startswith('UID COPY ') for command in commands) == (0 if native else 2)
    assert sum(command.startswith('UID EXPUNGE ') for command in commands) == (0 if native else (1 if fail else 2))
    print(('native MOVE' if native else 'UIDPLUS fallback') + (' failure' if fail else '') + ' passed')


exercise(True, changed=True, unknown=True)
exercise(True, validity=8, changed=True)
exercise(False, validity=None, changed=True)
exercise(True)
exercise(False)
exercise(True, True)
exercise(False, True)
exercise(True, missing=True)
exercise(True, precap=True)
exercise(False, precap=True)
