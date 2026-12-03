"""Local-only regression suite. Run after swift build -c release."""
import socket
import subprocess
import sys
import time

BINARY = '.build/release/AckMail'


def run(args):
    subprocess.run(args, check=True, timeout=90)


def with_fixture(script, ports, test):
    # Do not accidentally test against, or terminate, an unrelated listener.
    for port in ports:
        try:
            connection = socket.create_connection(('127.0.0.1', port), timeout=0.2)
        except OSError:
            pass
        else:
            connection.close()
            raise RuntimeError(f'Port {port} already has a listener; refusing to reuse it')
        with socket.socket() as probe:
            probe.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            probe.bind(('127.0.0.1', port))
    fixture = subprocess.Popen([sys.executable, script], stdout=subprocess.DEVNULL)
    try:
        deadline = time.monotonic() + 5
        for port in ports:
            while True:
                if fixture.poll() is not None:
                    raise RuntimeError(f'{script} exited during startup')
                try:
                    with socket.create_connection(('127.0.0.1', port), timeout=0.5) as connection:
                        connection.recv(4096)
                        connection.shutdown(socket.SHUT_WR)
                        while connection.recv(4096):
                            pass
                        break
                except OSError:
                    if time.monotonic() > deadline:
                        raise TimeoutError(f'{script} did not become ready')
                    time.sleep(0.025)
        for flag in ((test,) if isinstance(test, str) else test):
            run([BINARY, flag])
    finally:
        fixture.terminate()
        try:
            fixture.wait(timeout=5)
        except subprocess.TimeoutExpired:
            fixture.kill()
            fixture.wait(timeout=5)


for flag in ('--featuretest', '--modeltest', '--backuptest', '--summarytest'):
    run([BINARY, flag])
run([sys.executable, 'Tests/oauth_redirect_test.py'])
run([sys.executable, 'Tests/oauth_refresh_test.py'])
run([sys.executable, 'Tests/scheduled_mock_test.py'])
run([sys.executable, 'Tests/move_mock_test.py'])
with_fixture('Tests/idle_mock.py', (11442, 11443), '--idletest')
with_fixture('Tests/backfill_mock.py', (11441,), ('--backfilltest', '--reviewtest'))
run([sys.executable, 'Tests/localization_audit.py'])
print('All local regressions passed; no live provider delivery was tested.')

run([sys.executable, 'Tests/translation_protection_test.py'])
