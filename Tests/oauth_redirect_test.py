"""Verify OAuth POSTs reject redirects without forwarding fixture credentials."""
import http.server
import os
import subprocess
import threading
import time

class Handler(http.server.BaseHTTPRequestHandler):
    forwarded = False
    def do_POST(self):
        self.rfile.read(int(self.headers.get('Content-Length', '0')))
        if self.path == '/slow':
            time.sleep(1)
            return
        if self.path == '/revoked':
            self.send_response(400)
            self.end_headers()
            self.wfile.write(b'{"error":"invalid_grant"}')
            return
        if self.path == '/redirect':
            self.send_response(307)
            self.send_header('Location', f'http://127.0.0.1:{self.server.server_port}/destination')
            self.end_headers()
        else:
            Handler.forwarded = True
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b'{}')
    def log_message(self, *_):
        pass

server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
try:
    subprocess.run([os.environ.get('ACKMAIL_TEST_BINARY', '.build/release/AckMail'), '--oauthredirecttest',
                    f'http://127.0.0.1:{server.server_port}/redirect'], check=True, timeout=15)
    assert not Handler.forwarded, 'OAuth credentials were forwarded on redirect'
    subprocess.run([os.environ.get('ACKMAIL_TEST_BINARY', '.build/release/AckMail'), '--oauthtimeouttest',
                    f'http://127.0.0.1:{server.server_port}/slow'], check=True, timeout=5)
    subprocess.run([os.environ.get('ACKMAIL_TEST_BINARY', '.build/release/AckMail'), '--oauthrevokedtest',
                    f'http://127.0.0.1:{server.server_port}/revoked'], check=True, timeout=5)
finally:
    server.shutdown()
    server.server_close()
