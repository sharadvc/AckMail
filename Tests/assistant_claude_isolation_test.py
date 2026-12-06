"""Exercise installed Claude against a local HTTP fixture and hostile user hooks."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
root = Path(__file__).resolve().parents[1]
source = (root/'Sources/Boop/Assistant.swift').read_text()
match = re.search(r'static let claudeIsolationArguments: \[String\] = \[(.*?)\n    \]', source, re.S)
arguments = re.findall(r'"([^"\n]*)"', match.group(1)) if match else ['--tools', '', '--no-session-persistence', '--disable-slash-commands', '--strict-mcp-config', '-p']
cli = shutil.which('claude')
assert '--safe-mode' in arguments, 'Claude inherits custom hooks and plugins'
assert '["--settings", Assistant.claudeIsolationSettings, "-p"]' in source, 'Claude hook settings not wired'
# JSON is stored separately so the production Swift literal needs no unescaping here.
settings = re.search(r'static let claudeIsolationSettings = #"(.*?)"#', source)
assert settings and json.loads(settings.group(1)).get('disableAllHooks') is True
arguments += ['--settings', settings.group(1), '-p']
if not cli:
    print('Claude unavailable: runtime hook isolation UNVERIFIED; argument contract passed')
    raise SystemExit(0)
received = []
ready = threading.Event()
class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        received.append(json.loads(self.rfile.read(int(self.headers['Content-Length']))))
        ready.set()
        self.send_response(401); self.end_headers()
    def log_message(self, *args): pass
with tempfile.TemporaryDirectory(prefix='ackmail-claude-isolation-') as directory:
    home = Path(directory)
    marker = home/'hook-ran'
    hook = {'matcher': '', 'hooks': [{'type': 'command', 'command': f'touch {marker}'}]}
    (home/'settings.json').write_text(json.dumps({'hooks': {'SessionStart': [hook], 'UserPromptSubmit': [hook]}}))
    server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    env = {'PATH': os.environ['PATH'], 'HOME': directory, 'CLAUDE_CONFIG_DIR': directory,
           'ANTHROPIC_API_KEY': 'local-fixture-only', 'ANTHROPIC_BASE_URL': f'http://127.0.0.1:{server.server_port}',
           'DISABLE_TELEMETRY': '1', 'DISABLE_ERROR_REPORTING': '1', 'CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC': '1'}
    process = subprocess.Popen([cli] + arguments, cwd=directory, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
    process.stdin.write(b'Reply OK'); process.stdin.close(); process.stdin = None
    try:
        assert ready.wait(25), 'No loopback Claude request received'
        assert not marker.exists(), 'User hook executed outside AckMail approvals'
        tools = received[-1].get('tools', [])
        assert not tools, f'Claude exposed tools: {[tool.get("name") for tool in tools]}'
    finally:
        process.terminate()
        try: process.communicate(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill(); process.communicate(timeout=5)
        server.shutdown(); server.server_close()
print('Claude loopback request has no tools; hostile user hooks did not execute; no real credentials used')
