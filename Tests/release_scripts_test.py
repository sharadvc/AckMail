"""Release scripts refuse unsafe paths and preserve existing local artifacts."""
from pathlib import Path
import os
import subprocess
import tempfile
with tempfile.TemporaryDirectory(prefix='ackmail-release-guards-') as directory:
    root = Path(directory)
    environment = dict(os.environ, ACKMAIL_APP_PATH='relative.app')
    result = subprocess.run(['bash', 'build.sh'], env=environment, capture_output=True, timeout=20)
    assert result.returncode == 2
    app = root/'AckMail.app'
    environment.update(ACKMAIL_APP_PATH=str(app), ACKMAIL_SIGN_IDENTITY='invalid-certificate')
    result = subprocess.run(['bash', 'build.sh'], env=environment, capture_output=True, timeout=20)
    assert result.returncode == 2 and not app.exists()
    app.mkdir()
    sentinel = app/'keep.txt'; sentinel.write_text('existing bundle')
    environment['ACKMAIL_SIGN_IDENTITY'] = '-'
    result = subprocess.run(['bash', 'build.sh'], env=environment, capture_output=True, timeout=20)
    assert result.returncode == 2 and sentinel.read_text() == 'existing bundle'
    archive = root/'AckMail.zip'
    archive.write_bytes(b'existing artifact')
    result = subprocess.run(['bash', 'release.sh', str(archive)], capture_output=True, timeout=20)
    assert result.returncode == 2 and archive.read_bytes() == b'existing artifact'
    assert sentinel.read_text() == 'existing bundle'
print('Release unsafe-path, identity and overwrite refusal gates passed')
