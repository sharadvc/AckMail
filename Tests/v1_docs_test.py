"""Release scope and historical evidence documentation contract."""
from pathlib import Path
root = Path(__file__).resolve().parent.parent
for name in ('V1_Checklist.md', 'Decisions.md', 'KNOWN_LIMITATIONS.md'):
    assert (root / 'Docs' / name).is_file(), name
phase = (root / 'Docs/Phase0b.md').read_text()
assert phase.startswith('# Historical Phase 0b baseline and current sync verification')
for line in phase.splitlines():
    if '| FAIL' in line:
        assert 'SUPERSEDED' in line, line
assert 'No performance fixes have been accepted yet' not in (root / 'PERF.md').read_text()
print('V1 scope and historical documentation passed')
