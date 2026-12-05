"""Guard diagnostic sinks against dynamic message/account/credential logging."""
from pathlib import Path
import re
root = Path(__file__).resolve().parent.parent
perf = (root / 'Sources/Boop/PerfTelemetry.swift').read_text()
assert 'privacy: .public' not in perf, 'Performance payload is public'
assert 'account=\\(account)' not in perf, 'Account identifier reaches performance log'
assert 'message: String)' not in perf, 'Arbitrary text reaches performance log'
for name in ('App.swift', 'SelfTest.swift', 'LabelDump.swift'):
    text = (root / 'Sources/Boop' / name).read_text()
    for line in text.splitlines():
        if 'print(' in line and 'PrivacySafeDiagnostic.error(' not in line:
            assert not re.search(r'error(?:\.localizedDescription)?[})]|m\.(?:subject|preview|sender|fromAddr)|b\.(?:text|html)', line[line.index('print('):]), (name, line)
print('Privacy-safe diagnostic sinks passed')

for line in (root/'Sources/Boop/PrivateFileStore.swift').read_text().splitlines():
    if 'logger.error(' in line:
        assert 'failure.area.rawValue' in line and 'failure.code' in line and 'privacy: .public' not in line
