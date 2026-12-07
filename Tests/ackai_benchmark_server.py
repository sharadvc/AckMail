"""Disposable loopback IMAP benchmark: 12 messages, fixed per-command latency."""
import re
import socketserver
import time
class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        def send(value):
            self.wfile.write(value.encode() if isinstance(value, str) else value)
            self.wfile.flush()
        send('* OK fixture\r\n')
        for raw in self.rfile:
            tag, _, cmd = raw.decode().strip().partition(' ')
            upper = cmd.upper()
            time.sleep(0.005)
            if upper.startswith('XFIXTURE CANARY '):
                token=cmd.split()[-1]
                if not token.isalnum() or len(token)>80: send(tag+' NO invalid fixture token\r\n');continue
                self.server.canary=token
            elif upper.startswith('CAPABILITY'):
                send('* CAPABILITY IMAP4rev1 UIDPLUS\r\n')
            elif upper.startswith(('SELECT', 'EXAMINE')):
                if any(name.upper() in upper for name in getattr(self.server, 'failed_mailboxes', set())):
                    send(tag+' NO folder unavailable\r\n');continue
                send(f'* {getattr(self.server, "message_count", 12)} EXISTS\r\n* OK [UIDVALIDITY 7] valid\r\n')
            elif upper.startswith('UID SEARCH'):
                if 'MESSAGE-ID' in upper:
                    match = re.search(r'<(\d+)@example.test>', cmd)
                    send('* SEARCH '+(match.group(1) if match else '')+'\r\n')
                else: send('* SEARCH '+' '.join(map(str,range(1,getattr(self.server,"message_count",12)+1)))+'\r\n')
            elif upper.startswith('UID FETCH'):
                spec = cmd.split()[2]
                uids = list(range(1,getattr(self.server,"message_count",12)+1)) if ':' in spec else [int(n) for n in spec.split(',')]
                for uid in uids:
                    headers = f'From: fixture@example.test\r\nTo: bench@example.test\r\nSubject: Fixture {getattr(self.server, 'canary', '')}\r\nMessage-ID: <{uid}@example.test>\r\nContent-Type: text/plain\r\n\r\n'
                    if 'RFC822.SIZE' in upper:
                        send(f'* {uid} FETCH (UID {uid} RFC822.SIZE 200)\r\n')
                    elif 'BODY.PEEK[]' in upper:
                        time.sleep(0.015)
                        if uid in getattr(self.server, 'failed_body_uids', set()):
                            send(tag+' NO body unavailable\r\n');break
                        body=(headers+('Fixture invoice details. '*500 if uid in getattr(self.server,'large_body_uids',set()) else 'Fixture invoice details.')).encode()
                        send(f'* {uid} FETCH (UID {uid} BODY[] {{{len(body)}}}\r\n');send(body);send(')\r\n')
                    else:
                        data=headers.encode()
                        send(f'* {uid} FETCH (UID {uid} FLAGS () BODY[HEADER.FIELDS (FROM TO SUBJECT DATE MESSAGE-ID)] {{{len(data)}}}\r\n');send(data);send(')\r\n')
            elif upper.startswith('LOGOUT'):
                send('* BYE done\r\n'+tag+' OK done\r\n');return
            send(tag+' OK done\r\n')
class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address=True
    daemon_threads=True
    def handle_error(self, request, client_address):
        import sys
        if isinstance(sys.exc_info()[1], (BrokenPipeError, ConnectionResetError)): return
        super().handle_error(request,client_address)
if __name__=='__main__':
    import sys
    Server(('127.0.0.1',int(sys.argv[1])),Handler).serve_forever()
