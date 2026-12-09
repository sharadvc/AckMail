"""Regression checks for AckAI speed/agentic upgrades and Tier-2 launch features."""
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]

# 1. Verify registry accepts optional cc/bcc/reply_all and rejects bad types.
checks = r'''
assert(AssistantToolRegistry.validate("draft_reply", ["id": "m1", "body": "ok", "reply_all": true]))
assert(!AssistantToolRegistry.validate("draft_reply", ["id": "m1", "body": "ok", "reply_all": "yes"]))
assert(AssistantToolRegistry.validate("send_reply", ["id": "m1", "body": "ok", "reply_all": false]))
assert(AssistantToolRegistry.validate("compose_draft", ["account": "a@b.com", "to": "c@d.com", "cc": "e@f.com", "bcc": "g@h.com", "subject": "Hi", "body": "Hello"]))
assert(AssistantToolRegistry.validate("send_email", ["account": "a@b.com", "to": "c@d.com", "cc": "e@f.com", "bcc": "g@h.com", "subject": "Hi", "body": "Hello"]))
assert(AssistantToolRegistry.validate("schedule_send", ["account": "a@b.com", "to": "c@d.com", "cc": "e@f.com", "bcc": "g@h.com", "subject": "Hi", "body": "Hello", "minutes_from_now": 15]))
assert(AssistantToolRegistry.validate("prepare_schedule", ["to": "c@d.com", "cc": "e@f.com", "bcc": "g@h.com"]))
assert(!AssistantToolRegistry.validate("send_email", ["account": "a@b.com", "to": "c@d.com", "cc": 123, "subject": "Hi", "body": "Hello"]))
print("AckAI extended tool schema checks passed")
'''
with tempfile.TemporaryDirectory() as directory:
    src = Path(directory) / 'main.swift'
    src.write_text(
        (root / 'Sources/Boop/AssistantToolRegistry.swift').read_text()
        + '\n'
        + (root / 'Sources/Boop/AssistantNativeToolProtocol.swift').read_text()
        + '\n'
        + (root / 'Sources/Boop/ToolOutcome.swift').read_text()
        + '\n'
        + checks
    )
    binary = Path(directory) / 'test'
    subprocess.run(['swiftc', str(src), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)

# 2. Verify batch-approvable tools never include external sends.
agent = (root / 'Sources/Boop/Agent.swift').read_text()
match = re.search(r'private static let batchApprovableTools: Set<String> = \[(.*?)\]', agent, re.S)
assert match, 'Missing batchApprovableTools set'
batch_tools = set(re.findall(r'"([^"]+)"', match.group(1)))
forbidden_batch = {'send_email', 'send_reply', 'schedule_send', 'prepare_schedule', 'respond_to_invitation', 'unsubscribe_subscriptions', 'execute_move_plan'}
assert batch_tools.isdisjoint(forbidden_batch), f'External send tool in batchApprovableTools: {batch_tools & forbidden_batch}'
assert 'Approve all \\(batchEntries.count) actions:' in agent, 'Missing consolidated batch approval prompt'
assert 'readPrefixCount > 1' in agent, 'Missing mixed-batch parallel read splitting'
assert 'by: 8' in agent, 'Missing 8-way parallel read concurrency'

# 3. Verify Notification Center bundle guard, recipient autocomplete, and empty/error/offline states.
app = (root / 'Sources/Boop/App.swift').read_text()
assert 'Bundle.main.bundleURL.pathExtension == "app"' in app, 'Missing .app bundle guard in MailNotificationCenter'
assert 'UNUserNotificationCenterDelegate' in app, 'Missing UNUserNotificationCenterDelegate'
assert 'minimumWindowSize = NSSize(width: 900, height: 560)' in app, 'Missing minimum window size'
assert 'titlebarZoomMonitor' in app, 'Missing upper-strip double-click maximize monitor'

views = (root / 'Sources/Boop/Views.swift').read_text()
assert 'recipientSuggestions(matching:' in views, 'Missing recipient autocomplete in ComposeView'
assert 'applyRecipientSuggestion' in views, 'Missing recipient insertion helper in ComposeView'

main_ui = (root / 'Sources/Boop/MainUI.swift').read_text()
assert 'Syncing your mailbox' in main_ui, 'Missing descriptive loading state'
assert 'You’re offline' in main_ui, 'Missing offline empty state'
assert 'Retry Sync' in main_ui, 'Missing error retry action in empty state'

settings = (root / 'Sources/Boop/Settings.swift').read_text()
assert 'Deliver alerts to macOS Notification Center' in settings, 'Missing OS notification setting'

print('AckAI agentic + Tier 2 regression checks passed')
