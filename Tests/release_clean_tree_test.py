"""Release packaging refuses uncommitted source and untracked build inputs."""
from pathlib import Path
import subprocess
import tempfile

source = Path(__file__).resolve().parent.parent
with tempfile.TemporaryDirectory(prefix='ackmail-release-clean-') as tmp:
    root = Path(tmp) / 'repo'
    root.mkdir()
    (root / 'release.sh').write_bytes((source / 'release.sh').read_bytes())
    (root / 'build.sh').write_text('#!/bin/bash\nexit 73\n')
    (root / '.gitignore').write_text('ignored.swift\nbuild.rs\n')
    subprocess.run(['git', 'init', '-q'], cwd=root, check=True)
    subprocess.run(['git', 'config', 'user.email', 'fixture@example.test'], cwd=root, check=True)
    subprocess.run(['git', 'config', 'user.name', 'Fixture'], cwd=root, check=True)
    subprocess.run(['git', 'add', 'release.sh', 'build.sh', '.gitignore'], cwd=root, check=True)
    subprocess.run(['git', 'commit', '-qm', 'fixture'], cwd=root, check=True)
    output = Path(tmp) / 'output'
    output.mkdir()
    def run():
        return subprocess.run(['bash', str(root / 'release.sh'), str(output / 'AckMail.zip')],
                              capture_output=True, text=True, timeout=10)
    assert run().returncode == 73, 'Clean checkout should reach the build'
    (root / 'build.sh').write_text('#!/bin/bash\nexit 74\n')
    dirty = run()
    assert dirty.returncode == 2 and 'clean' in dirty.stderr.lower(), dirty.stderr
    subprocess.run(['git', 'checkout', '--', 'build.sh'], cwd=root, check=True)
    (root / 'untracked-source.swift').write_text('fixture')
    dirty = run()
    assert dirty.returncode == 2 and 'clean' in dirty.stderr.lower(), dirty.stderr
    (root / 'untracked-source.swift').unlink()
    (root / 'Sources' / 'Boop').mkdir(parents=True)
    (root / 'Sources' / 'Boop' / 'ignored.swift').write_text('fixture')
    dirty = run()
    assert dirty.returncode == 2 and 'ignored' in dirty.stderr.lower(), dirty.stderr
    (root / 'Sources' / 'Boop' / 'ignored.swift').unlink()
    (root / 'rust' / 'boop-core').mkdir(parents=True)
    (root / 'rust' / 'boop-core' / 'build.rs').write_text('fixture')
    dirty = run()
    assert dirty.returncode == 2 and 'ignored' in dirty.stderr.lower(), dirty.stderr
    assert not list(output.iterdir()), 'Refusal must not create release artifacts'
print('Release packaging refuses modified and untracked inputs before building')
