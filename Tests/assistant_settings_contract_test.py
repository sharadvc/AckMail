"""Do not advertise disconnected automatic execution as an active user setting."""
from pathlib import Path
root = Path(__file__).resolve().parents[1]
s = (root/'Sources/Boop/Settings.swift').read_text()
for stale in ('Autonomy mode', 'Background triage', 'Pre-draft reply suggestions', 'Daily mail brief on Home'):
    assert stale not in s, f'Disconnected setting still advertised: {stale}'
assert 'All mail changes require your approval' in s
print('Assistant settings advertise only implemented execution boundaries')
