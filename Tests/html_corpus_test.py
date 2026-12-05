"""Render hostile mail through the production sanitizer and CSP; loopback only."""
from pathlib import Path
import http.server
import subprocess
import tempfile
import threading

root = Path(__file__).resolve().parent.parent
source = (root/'Sources/Boop/Views.swift').read_text()
assert 'allowsContentJavaScript = false' in source
start = source.index('    static func document(sanitizedHTML:')
end = source.index('\n}\n\nenum MailLinkPrivacy', start)
document = 'enum HTMLView {\n'+source[start:end]+'\n}\n'
start = source.index('enum MailLinkPrivacy {')
end = source.index('\nprivate struct MailSnippet', start)
policy = document + source[start:end]

class Fixture(http.server.BaseHTTPRequestHandler):
    requests = []
    def do_GET(self):
        self.requests.append(self.path)
        self.send_response(200)
        self.send_header('Content-Type', 'image/gif')
        self.end_headers()
        self.wfile.write(bytes.fromhex('47494638396101000100800000000000ffffff21f90401000000002c00000000010001000002024401003b'))
    def log_message(self, *_): pass

server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Fixture)
threading.Thread(target=server.serve_forever, daemon=True).start()
try:
    with tempfile.TemporaryDirectory(prefix='ackmail-html-corpus-') as directory:
        base = Path(directory)
        (base/'policy.swift').write_text('import Foundation\n'+policy)
        driver = base/'html-corpus'
        subprocess.run(['swiftc', str(base/'policy.swift'), 'Sources/Boop/MailHTMLSanitizer.swift', 'Tests/html_corpus_driver.swift', '-o', str(driver)], cwd=root, check=True, timeout=60)
        host = f'http://127.0.0.1:{server.server_port}'
        corpus = {
            'tracker': f'<img width="1" height="1" src="{host}/tracker">',
            'script': f'<script src="{host}/script"></script><img onerror="fetch(\'{host}/event\')" src="bad:">',
            'refresh': f'<meta http-equiv="refresh" content="0;url={host}/refresh">',
            'srcset': f'<img srcset="{host}/srcset 2x" width="200" height="200">',
            'svg': f'<svg><image href="{host}/svg"/></svg>',
            'css': f'<div style="background-image:url({host}/css);width:100px;height:100px">Mail</div>',
            'input-image': f'<input type=\"image\" src=\"{host}/input\">',
            'poster': f'<video poster=\"{host}/poster\"></video>',
            'refresh-encoded': f'<meta http-equiv=\"&#x72;efresh\" content=\"0;url={host}/encoded-refresh\">',
            'svg-foreign': f'<svg><foreignObject><img src=\"{host}/foreign\"></foreignObject></svg>',
            'template': f'<template><img src=\"{host}/template\"></template>',
            'svg-unclosed': f'<svg><image href=\"{host}/svg-unclosed\">',
            'math': f'<math><mtext><img src=\"{host}/math\"></mtext></math>',
            'doctype': f'<!DOCTYPE html SYSTEM \"{host}/external-dtd\"><p>Mail</p>',
            'iframe': f'<iframe src="{host}/iframe"></iframe>',
            'css-escaped': f'<style>body {{ background-image: u\\72l({host}/escaped); }}</style>',
        }
        for enabled in ('disabled', 'enabled'):
            for name, html in corpus.items():
                Fixture.requests.clear()
                (base/'message.html').write_text(html + '<p>ACKMAIL_PRIVATE_CORPUS_CANARY</p>')
                result = subprocess.run([str(driver), str(base/'message.html'), enabled], check=True, timeout=15, capture_output=True, text=True)
                assert host not in result.stderr and 'ACKMAIL_PRIVATE_CORPUS_CANARY' not in result.stderr, ('Parser logged source', name, result.stderr)
                assert not Fixture.requests, (enabled, name, Fixture.requests)
        Fixture.requests.clear()
        (base/'message.html').write_text(f'<img src="{host}/user-allowed-photo" width="200" height="200">')
        subprocess.run([str(driver), str(base/'message.html'), 'enabled'], check=True, timeout=15)
        assert '/user-allowed-photo' in Fixture.requests, 'Remote-image positive control failed'
finally:
    server.shutdown()
    server.server_close()
print('WebKit hostile-mail corpus passed with remote images disabled and enabled')
