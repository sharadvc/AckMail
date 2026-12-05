"""Read-only notch preview, using synthetic mail and a loopback server only."""
import socketserver, subprocess, tempfile, threading, time, os
from pathlib import Path

class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        def send(text):
            self.wfile.write(text.encode()); self.wfile.flush()
        send('* OK preview fixture\r\n')
        for line in self.rfile:
            tag, _, command = line.decode().strip().partition(' ')
            self.server.commands.append(command)
            if command.startswith('EXAMINE '):
                generation = 8 if self.server.mode == 'generation' else 7
                send(f'* OK [UIDVALIDITY {generation}] valid\r\n{tag} OK examine\r\n')
            elif command.startswith('UID FETCH '):
                self.server.fetch_started.set()
                if self.server.mode in ('reset', 'cancel'):
                    (Path(self.server.directory)/'fetch-started').touch()
                    deadline=time.monotonic()+8
                    while not (Path(self.server.directory)/'release-fetch').exists() and time.monotonic()<deadline:
                        time.sleep(.01)
                if self.server.mode != 'missing':
                    identity = 'wrong' if self.server.mode == 'identity' else '1'
                    content = 'text/html' if self.server.mode == 'html' else 'text/plain'
                    body = '<p>Full original body</p><p>Second paragraph</p><img src="https://invalid.test/tracker">' if self.server.mode == 'html' else 'Full original body\r\nSecond paragraph'
                    raw = f'Message-ID: <{identity}@example.test>\r\nContent-Type: {content}; charset=utf-8\r\n\r\n{body}'.encode()
                    send(f'* 1 FETCH (UID 1 BODY[] {{{len(raw)}}}\r\n')
                    self.wfile.write(raw);send(')\r\n')
                send(f'{tag} OK fetch\r\n')
            elif command == 'CAPABILITY': send(f'* CAPABILITY IMAP4rev1\r\n{tag} OK capability\r\n')
            elif command == 'LOGOUT': return
            elif command.startswith('LOGIN '): send(f'{tag} OK login\r\n')
            else: send(f'{tag} BAD unexpected\r\n')

class Server(socketserver.ThreadingTCPServer):
    daemon_threads = True

for mode in ('plain', 'html', 'generation', 'identity', 'missing', 'reset', 'cancel', 'cached'):
    with Server(('127.0.0.1', 0), Handler) as server, tempfile.TemporaryDirectory(prefix='ackmail-model-phase0b-') as directory:
        server.mode = mode; server.directory=directory; server.commands=[];server.fetch_started=threading.Event();server.release=threading.Event()
        thread=threading.Thread(target=server.serve_forever, daemon=True);thread.start()
        port=str(server.server_address[1])
        try:
            result=subprocess.run([os.environ.get('ACKMAIL_PREVIEW_TEST_BINARY', '.build/release/AckMail'),'--phase0b-model-test','notch-preview-'+mode,port,port,directory],capture_output=True,text=True,timeout=25)
            assert result.returncode == 0, (mode,result.stdout,result.stderr)
            assert not any(command.startswith(('SELECT ', 'UID STORE ', 'UID COPY ', 'UID MOVE ', 'EXPUNGE')) for command in server.commands), (mode,server.commands)
            if mode in ('plain','html','identity','missing','reset','cancel'):
                assert 'EXAMINE "INBOX"' in server.commands and 'UID FETCH 1 (BODY.PEEK[])' in server.commands, (mode,server.commands)
            if mode == 'generation': assert not any(c.startswith('UID FETCH') for c in server.commands)
            if mode == 'cached': assert server.commands == [], server.commands
            print('Notch preview:',mode,'passed')
        finally:
            server.release.set();server.shutdown();thread.join()
print('Notch read-only preview and generation/identity/cancellation guards passed')
