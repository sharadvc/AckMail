"""Local IMAP fixture for Boop --backfilltest. No external services or credentials."""
import socketserver
import re

class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        def write(data):
            self.wfile.write(data.encode() if isinstance(data, str) else data)
        write('* OK fixture\r\n')
        for raw in self.rfile:
            tag, _, cmd = raw.decode().rstrip('\r\n').partition(' ')
            upper = cmd.upper()
            if upper.startswith('LOGIN'):
                write(f'{tag} OK done\r\n')
            elif upper.startswith('EXAMINE') or upper.startswith('SELECT'):
                write(f'* OK [UIDVALIDITY 7] valid\r\n{tag} OK done\r\n')
            elif upper == 'UID SEARCH ALL':
                write('* SEARCH ' + ' '.join(str(i) for i in range(1, 236)) + f'\r\n{tag} OK done\r\n')
            elif upper == 'UID SEARCH UNSEEN':
                write(f'* SEARCH 42 99\r\n{tag} OK done\r\n')
            elif upper.startswith('UID SEARCH CHARSET UTF-8'):
                # Model iCloud's empty-result behavior: the command completes
                # but omits the normal `* SEARCH` response.
                if 'SINCE 11-NOV-2026' in upper:
                    write(f'{tag} OK SEARCH completed (took 3 ms)\r\n')
                elif 'TEXT "FALLBACK"' in upper:
                    write(f'{tag} OK done\r\n')
                elif 'TEXT "ALLQUERY"' in upper:
                    match = re.search(r'UID 1:(\d+)', upper)
                    last = int(match.group(1)) if match else 235
                    ids = ' '.join(str(i) for i in range(1, min(last, 235) + 1))
                    write(f'* SEARCH {ids}\r\n{tag} OK done\r\n')
                else:
                    write(f'* SEARCH 42 99\r\n{tag} OK done\r\n')
            elif upper.startswith('UID SEARCH '):
                if 'TEXT "FALLBACK"' in upper:
                    write(f'* SEARCH 42 99\r\n{tag} OK done\r\n')
                elif 'TEXT "ALLQUERY"' in upper:
                    match = re.search(r'UID 1:(\d+)', upper)
                    last = int(match.group(1)) if match else 235
                    ids = ' '.join(str(i) for i in range(1, min(last, 235) + 1))
                    write(f'* SEARCH {ids}\r\n{tag} OK done\r\n')
                else:
                    write(f'* SEARCH 42 99\r\n{tag} OK done\r\n')
            elif upper.startswith('UID FETCH') and 'RFC822.SIZE' in upper:
                uid = int(cmd.split()[2])
                size = 9 * 1024 * 1024 if uid == 99 else 200
                write(f'* {uid} FETCH (UID {uid} RFC822.SIZE {size})\r\n{tag} OK done\r\n')
            elif upper.startswith('UID FETCH') and 'BODY.PEEK[]' in upper:
                uid = int(cmd.split()[2])
                raw = f'From: sender@example.com\r\nSubject: Test\r\nMessage-ID: <{uid}@example.com>\r\nContent-Type: text/plain\r\n\r\nHello'.encode()
                write(f'* {uid} FETCH (UID {uid} BODY[] {{{len(raw)}}}\r\n')
                write(raw)
                write(f')\r\n{tag} OK done\r\n')
            elif upper.startswith('UID FETCH'):
                for uid in map(int, cmd.split()[2].split(',')):
                    if getattr(self.server, 'drop_mid_literal', False):
                        self.server.did_drop_mid_literal = True
                        write(f'* {uid} FETCH (UID {uid} BODY[TEXT]<0> {{100}}\r\npartial')
                        self.wfile.flush()
                        return
                    if uid == getattr(self.server, 'drop_fetch_uid', None):
                        self.server.did_drop_fetch_uid = True
                        if getattr(self.server, 'drop_fetch_once', False):
                            self.server.drop_fetch_uid = None
                        continue
                    headers = f'From: sender@example.com\r\nSubject: Message {uid}\r\nMessage-ID: <{uid}@example.com>\r\n\r\n'.encode()
                    if uid == 99:
                        headers = headers.replace(b'\r\n\r\n', b'\r\nAuto-Submitted: auto-generated\r\n\r\n')
                    flags = '\\Seen \\Flagged' if uid == 42 else '\\Seen'
                    body = f'body {uid}'.encode()
                    write(f'* {uid} FETCH (UID {uid} FLAGS ({flags}) BODY[HEADER.FIELDS (FROM SUBJECT DATE MESSAGE-ID CONTENT-TYPE CONTENT-TRANSFER-ENCODING)] {{{len(headers)}}}\r\n')
                    write(headers)
                    write(f' BODY[TEXT]<0> {{{len(body)}}}\r\n')
                    write(body)
                    write(')\r\n')
                write(f'{tag} OK done\r\n')
            elif upper == 'LOGOUT':
                write(f'* BYE\r\n{tag} OK bye\r\n')
                return
            else:
                write(f'{tag} BAD unknown command\r\n')

class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True

if __name__ == '__main__':
    Server(('127.0.0.1', 11441), Handler).serve_forever()
