"""IDLE retry, per-account polling, wake/network coalescing and silent-death gates."""
import subprocess
import tempfile
from pathlib import Path
with tempfile.TemporaryDirectory(prefix='ackmail-idle-policy-') as directory:
    binary = str(Path(directory)/'policy')
    subprocess.run(['swiftc', 'Sources/Boop/IdleRetryPolicy.swift', 'Tests/idle_retry_driver.swift', '-o', binary], check=True, timeout=60)
    subprocess.run([binary], check=True, timeout=10)
subprocess.run(['python3', '-B', 'Tests/phase0b_model_test.py',
    'ModelTests.test_idle_retry_increases_with_jitter',
    'ModelTests.test_healthy_idle_suppresses_only_its_own_polling',
    'ModelTests.test_wake_burst_catches_up_once',
    'ModelTests.test_fallback_timer_keeps_fast_accounts_independent',
    'ModelTests.test_network_flaps_remain_offline_and_coalesce_reconnect',
    'ModelTests.test_silent_idle_is_reconnected_within_two_minutes'], check=True, timeout=150)
