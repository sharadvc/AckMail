"""An MCP client cannot grant itself access through launch preferences."""
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import uuid

root = Path(__file__).resolve().parent.parent
with tempfile.TemporaryDirectory(prefix='ackmail-mcp-args-') as directory:
    # A uniquely named bare executable has its own preferences domain and does
    # not open the user's installed app or change its account settings.
    executable = Path(directory) / ('AckMailFixture' + uuid.uuid4().hex)
    shutil.copy2(root / '.build/release/AckMail', executable)
    request = {'jsonrpc': '2.0', 'id': 1, 'method': 'tools/call',
               'params': {'name': 'list_accounts', 'arguments': {}}}
    result = subprocess.run([str(executable), '--mcp', '-mcpEnabled', 'YES',
                             '-mcpAutonomousWriteConsentV1', 'YES'],
                            input=json.dumps(request) + '\n', capture_output=True,
                            text=True, timeout=20, check=True)
    reply = json.loads(result.stdout.strip())
    assert reply['result']['isError'] and 'turned off' in reply['result']['content'][0]['text'], reply
print('MCP helper rejects client-supplied enable preferences')
