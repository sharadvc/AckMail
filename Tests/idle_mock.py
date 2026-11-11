"""Local IMAP IDLE fixture; exercises continuation and fallback."""
import socketserver, threading
class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        def w(s): self.wfile.write(s.encode())
        w('* OK ready\r\n')
        for raw in self.rfile:
            tag, _, cmd = raw.decode().strip().partition(' ')
            cmd = cmd.upper()
            if cmd.startswith('LOGIN') or cmd.startswith('SELECT'):
                w(f'{tag} OK done\r\n')
            elif cmd == 'CAPABILITY':
                capability = 'IMAP4rev1 IDLE' if self.server.server_address[1] == 11442 else 'IMAP4rev1'
                w(f'* CAPABILITY {capability}\r\n{tag} OK done\r\n')
            elif cmd == 'IDLE':
                w('* 3 EXISTS\r\n+ idling\r\n')
                if self.rfile.readline().strip() != b'DONE': return
                w(f'{tag} OK idle ended\r\n')
            else: return
class Server(socketserver.ThreadingTCPServer): allow_reuse_address = True
servers = [Server(('127.0.0.1', port), Handler) for port in (11442, 11443)]
for server in servers: threading.Thread(target=server.serve_forever, daemon=True).start()
threading.Event().wait()
