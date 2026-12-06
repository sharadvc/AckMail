#!/usr/bin/env python3
"""Offline CLI fixture for cancellation; no provider or credentials used."""
import os
import signal
import sys
import time

if os.environ.get('ACKMAIL_CLI_TEST_CLOSE_STDIN') == '1':
    os.close(0)
    print('fixture response', flush=True)
    sys.exit(0)

prompt = sys.stdin.read()
if prompt in sys.argv or prompt not in ('normal', 'slow', 'oversize'):
    sys.exit('prompt was missing from stdin or exposed in process arguments')

if prompt == 'slow':
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    with open(os.environ['ACKMAIL_CLI_TEST_READY'], 'w', encoding='utf-8') as marker:
        marker.write(str(os.getpid()))
    time.sleep(20)
if '--output-last-message' in sys.argv:
    for required in ('--ignore-user-config', '--ignore-rules', 'shell_tool', 'apps', 'plugins', 'hooks', 'goals', 'web_search=disabled'):
        if required not in sys.argv:
            sys.exit('Codex isolation argument missing: ' + required)
    if sys.argv[-1] != '-':
        sys.exit('Codex stdin marker missing')
    output_path = sys.argv[sys.argv.index('--output-last-message') + 1]
    with open(output_path, 'w', encoding='utf-8') as output:
        output.write('x' * (2 * 1024 * 1024 + 1) if prompt == 'oversize' else 'fixture response')
else:
    if '--safe-mode' not in sys.argv or '--settings' not in sys.argv:
        sys.exit('Claude hook isolation missing')
    if sys.argv[-1] != '-p':
        sys.exit('Claude input must use -p without a prompt argument')
    print('x' * (2 * 1024 * 1024 + 1) if prompt == 'oversize' else 'fixture response', flush=True)
