"""Bounded OAuth callback and HTTP streaming regression; loopback only."""
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parent.parent
assert (root/'Sources/Boop/BoundedHTTPTransfer.swift').exists(), 'AI streaming lacks a total deadline and bounded line/response reader'
assert 'BoundedTextOutput' in (root/'Sources/Boop/BoundedHTTPTransfer.swift').read_text(), 'Output accumulation has no independently tested bound'
assert 'startupTimeout' in (root/'Sources/Boop/OAuth.swift').read_text(), 'OAuth listener startup has no deadline'
assert 'callbackTimeout' in (root/'Sources/Boop/OAuth.swift').read_text(), 'Accepted OAuth callback has no receive deadline'

import http.server
import threading
import time
import tempfile

class Fixture(http.server.BaseHTTPRequestHandler):
    forwarded = False
    def do_GET(self):
        if self.path == '/redirect':
            self.send_response(307)
            self.send_header('Location', f'http://127.0.0.1:{self.server.server_port}/destination')
            self.end_headers()
            return
        if self.path == '/destination': Fixture.forwarded = True
        self.send_response(200)
        if self.path in ('/deadline', '/done', '/cancel'):
            self.send_header('Transfer-Encoding', 'chunked')
            self.send_header('Content-Type', 'text/event-stream')
        self.end_headers()
        try:
            if self.path in ('/deadline', '/done', '/cancel'):
                for _ in range(250):
                    self.wfile.write(b'6\r\n:ping\n\r\n')
                    self.wfile.flush()
                    time.sleep(0.02)
            else:
                self.wfile.write({'/line': b'x'*512, '/response': b'x'*8192}.get(self.path, b'data: hello\n\n'))
        except (BrokenPipeError, ConnectionResetError): pass
    def log_message(self, *_): pass

server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Fixture)
threading.Thread(target=server.serve_forever, daemon=True).start()
try:
    with tempfile.TemporaryDirectory(prefix='ackmail-deadline-') as directory:
        driver = str(Path(directory)/'http-deadline')
        subprocess.run(['swiftc', 'Sources/Boop/BoundedHTTPTransfer.swift', 'Tests/http_deadline_driver.swift', '-o', driver], cwd=root, check=True, timeout=60)
        for mode in ('success', 'line', 'response', 'deadline', 'redirect', 'output', 'done', 'cancel'):
            subprocess.run([driver, mode, f'http://127.0.0.1:{server.server_port}/{mode}'], check=True, timeout=5)
        assert not Fixture.forwarded, 'Redirect leaked request to another endpoint'
finally:
    server.shutdown()
    server.server_close()
subprocess.run(['.build/release/AckMail', '--selftest', '--oauth-deadline-test'], cwd=root, check=True, timeout=10)
print('OAuth startup/callback and trickling HTTP deadlines, redirect and size caps passed')
