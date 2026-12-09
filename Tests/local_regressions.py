"""Local-only regression suite. Run after swift build -c release."""
from pathlib import Path
import json
import socket
import subprocess
import sys
import time
import tempfile

BINARY = '.build/release/AckMail'
subprocess.run([sys.executable, '-B', 'Tests/phase_b_report_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/release_clean_tree_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/release_public_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/phase_b_validity_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/phase_b_study_queue_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/ackai_cost_estimator_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/phase_b_resume_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/native_tool_protocol_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/native_tool_audit_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/assistant_receipt_store_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/native_tool_registry_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/ackai_agentic_and_tier2_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/native_tool_session_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/native_tool_http_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/codex_benchmark_usage_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/fixture_preferences_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/phase_b_corpus_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/phase_b_live_guard_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/prompt_audit_retention_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/log_privacy_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/force_unwrap_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/release_contract_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/diagnostic_privacy_test.py'], check=True)
subprocess.run([sys.executable, '-B', 'Tests/release_scripts_test.py'], check=True)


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


with tempfile.TemporaryDirectory(prefix='ackmail-execution-test-') as directory:
    driver = str(Path(directory) / 'execution-test')
    run(['swiftc', 'Sources/Boop/AssistantExecution.swift', 'Tests/assistant_execution_driver.swift', '-o', driver])
    run([driver])
    consent = str(Path(directory) / "consent-test")
    run(["swiftc", "Sources/Boop/AIConsentCoordinator.swift", "Tests/assistant_consent_driver.swift", "-o", consent])
    run([consent])
    cache = str(Path(directory) / 'cache-routing-test')
    run(['swiftc', 'Sources/Boop/AssistantLRU.swift', 'Sources/Boop/AssistantRoundRouting.swift', 'Tests/assistant_cache_routing_driver.swift', '-o', cache])
    run([cache])
    outcome = str(Path(directory) / 'outcome-test')
    run(['swiftc', 'Sources/Boop/ToolOutcome.swift', 'Tests/assistant_outcome_driver.swift', '-o', outcome])
    run([outcome])
    policy = str(Path(directory) / 'request-policy-test')
    run(['swiftc', 'Sources/Boop/AssistantRequestPolicy.swift', 'Tests/assistant_request_policy_driver.swift', '-o', policy])
    run([policy])
    mcp_policy = str(Path(directory) / 'mcp-write-policy-test')
    run(['swiftc', 'Sources/Boop/MCPWriteAccessPolicy.swift', 'Tests/mcp_write_policy_driver.swift', '-o', mcp_policy])
    run([mcp_policy])
    run([mcp_policy, '--argument-probe', '-mcpEnabled', 'YES', '-mcpAutonomousWriteConsentV1', 'YES'])
    mcp_approval = str(Path(directory) / 'mcp-action-approval-test')
    run(['swiftc', 'Sources/Boop/MCPActionApproval.swift', 'Tests/mcp_action_approval_driver.swift', '-o', mcp_approval])
    run([mcp_approval])

for flag in ('--featuretest', '--ftstest', '--modeltest', '--backuptest', '--summarytest', '--historytest', '--phase2test', '--phase3test', '--phase4test', '--phase5test', '--phase6test', '--phase7test', '--chatcancellationtest', '--agentworkflowtest'):
    run([BINARY, flag])
run([sys.executable, '-B', 'Tests/assistant_outcomes_test.py', BINARY])
run([BINARY, '--acptest', str(Path('Tests/acp_mock.py').resolve())])
run([BINARY, '--clitest', str(Path('Tests/cli_mock.py').resolve())])
requests = [
    {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18"}},
    {"jsonrpc": "2.0", "id": 2, "method": "tools/list"},
    {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "list_accounts"}},
]
probe = subprocess.run(
    [BINARY, '--mcp', '-mcpEnabled', 'NO'],
    input=''.join(json.dumps(request) + '\n' for request in requests),
    capture_output=True, text=True, check=True, timeout=15,
)
replies = {reply['id']: reply['result'] for reply in map(json.loads, probe.stdout.splitlines())}
assert replies[1]['protocolVersion'] == '2025-06-18'
assert replies[2]['tools']
assert replies[3]['isError'] and 'turned off' in replies[3]['content'][0]['text']
print('Built-in MCP handshake and disabled-access gate OK')
run([sys.executable, '-B', 'Tests/mcp_launch_argument_test.py'])
run([BINARY, '--selftest', '--oauthtest'])
run([sys.executable, '-B', 'Tests/tls_security_test.py'])
run([sys.executable, '-B', 'Tests/transport_security_test.py'])
run([sys.executable, '-B', 'Tests/network_deadlines_test.py'])
run([sys.executable, '-B', 'Tests/html_corpus_test.py'])
run([sys.executable, '-B', 'Tests/credential_storage_test.py'])
run([sys.executable, '-B', 'Tests/assistant_tool_parser_test.py'])
run([sys.executable, '-B', 'Tests/assistant_ttft_test.py'])
run([sys.executable, '-B', 'Tests/assistant_cli_arguments_test.py'])
run([sys.executable, '-B', 'Tests/assistant_cli_isolation_test.py'])
run([sys.executable, '-B', 'Tests/assistant_claude_isolation_test.py'])
run([sys.executable, '-B', 'Tests/assistant_settings_contract_test.py'])
run([sys.executable, '-B', 'Tests/assistant_rule_storage_test.py'])
run([sys.executable, '-B', 'Tests/assistant_organization_storage_test.py'])
run([sys.executable, '-B', 'Tests/assistant_snooze_storage_test.py'])
run([sys.executable, '-B', 'Tests/storage_integrity_test.py'])
run([sys.executable, '-B', 'Tests/backup_recovery_test.py'])
run([sys.executable, 'Tests/oauth_redirect_test.py'])
run([sys.executable, 'Tests/oauth_refresh_test.py'])
run([sys.executable, 'Tests/scheduled_mock_test.py'])
run([sys.executable, 'Tests/move_mock_test.py'])
run([sys.executable, '-B', 'Tests/partial_copy_test.py'])
run([sys.executable, '-B', 'Tests/imap_parser_fuzz_test.py'])
run([sys.executable, '-B', 'Tests/phase0b_old_flag_test.py'])
run([sys.executable, '-B', 'Tests/phase0b_model_test.py', 'ModelTests.test_all_flags_reach_model_and_disk', 'ModelTests.test_empty_mailbox_removes_ghosts', 'ModelTests.test_old_expunge_below_first_server_uid', 'ModelTests.test_prepared_reply_is_frozen', 'ModelTests.test_mcp_write_requires_native_approval'])
run([sys.executable, 'Tests/identity_mock_test.py'])
run([sys.executable, '-B', 'Tests/mutation_guard_test.py'])
run([sys.executable, '-B', 'Tests/phase0b_model_test.py', 'ModelTests.test_failed_account_removal_preserves_live_account', 'ModelTests.test_account_removal_refuses_unresolved_mail'])
run([sys.executable, '-B', 'Tests/phase0b_model_test.py', 'ModelTests.test_single_cached_arrival_reaches_search_index'])
run([sys.executable, '-B', 'Tests/notch_preview_test.py'])
subprocess.run([sys.executable, '-B', 'Tests/idle_resilience_test.py'], check=True, timeout=180)
with_fixture('Tests/idle_mock.py', (11442, 11443), '--idletest')
with_fixture('Tests/backfill_mock.py', (11441,), ('--backfilltest', '--reviewtest'))
run([sys.executable, '-B', 'Tests/backfill_partial_test.py'])
run([sys.executable, '-B', 'Tests/backfill_mid_literal_test.py'])
run([sys.executable, '-B', 'Tests/backfill_model_recovery_test.py'])
run([sys.executable, 'Tests/localization_audit.py'])
run([sys.executable, 'Tests/translation_protection_test.py'])
print('All local regressions passed; no live provider delivery was tested.')
