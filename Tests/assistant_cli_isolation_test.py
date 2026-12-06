"""Capture actual Codex request tools against loopback only, with disposable config."""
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
# Read the exact static isolation arguments used by production.
match = re.search(r'static let codexIsolationArguments: \[String\] = \[(.*?)\n    \]', source, re.S)
if match:
    arguments = re.findall(r'"([^"\n]*)"', match.group(1))
else:
    arguments = ['exec', '--skip-git-repo-check', '--ephemeral', '-s', 'read-only']
assert '--ignore-user-config' in arguments, 'Codex inherits user MCP/plugins/hooks configuration'
assert '--ignore-rules' in arguments, 'Codex inherits local rules'
cli = shutil.which('codex')
if not cli:
    print('Codex executable unavailable: live request tool inventory UNVERIFIED; argument contract passed')
    raise SystemExit(0)
requests = []
ready = threading.Event()
class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        requests.append(json.loads(self.rfile.read(int(self.headers['Content-Length']))))
        ready.set()
        self.send_response(503)
        self.end_headers()
    def log_message(self, *args): pass
with tempfile.TemporaryDirectory(prefix='ackmail-cli-isolation-') as directory:
    home = Path(directory)
    # Ignoring this file must prevent both hostile settings and the hook/MCP setup.
    (home/'config.toml').write_text('this is deliberately invalid TOML = [')
    server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    env = {key: value for key, value in os.environ.items() if not any(word in key.upper() for word in ('TOKEN', 'SECRET', 'API_KEY', 'AUTH'))}
    env.update(HOME=directory, CODEX_HOME=directory)
    command = [cli] + arguments + ['-C', directory, '-m', 'gpt-5',
        '-c', 'model_provider="fixture"',
        '-c', 'model_providers.fixture.name="fixture"',
        '-c', f'model_providers.fixture.base_url="http://127.0.0.1:{server.server_port}/v1"',
        '-c', 'model_providers.fixture.wire_api="responses"',
        '-c', 'model_providers.fixture.requires_openai_auth=false', 'Reply with OK']
    process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
    try:
        assert ready.wait(20), 'No loopback model request received'
        tools = requests[0].get('tools', [])
        assert all(tool.get('name') == 'request_user_input' for tool in tools), f'CLI exposed tools outside AckMail approval: {[tool.get("name", tool.get("type")) for tool in tools]}'
    finally:
        process.terminate()
        try: process.communicate(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill(); process.communicate(timeout=5)
        server.shutdown(); server.server_close()
print('Actual Codex loopback request exposes only inert request_user_input; invalid user config ignored; no real credentials used')
