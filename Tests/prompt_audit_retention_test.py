from pathlib import Path
import subprocess,tempfile
s=Path('Sources/Boop/SecurityHardening.swift').read_text();s=s[s.index('struct PromptAuditEntry:'):s.index('\nenum SecurityHardeningTests')]
with tempfile.TemporaryDirectory() as d:
 p=Path(d);(p/'main.swift').write_text('import Foundation\n'+s+'''
let log = PromptAuditLog()
log.clear()
log.record(PromptAuditEntry(timestamp:Date(),engine:"fixture",model:"fixture",systemPrefix:"SECRET",userPayload:"BODY",responsePreview:"RESPONSE",redactedSecretsCount:0))
precondition(log.recent().first?.userPayload == "")
precondition(log.recent().first?.systemPrefix == "")
precondition(log.recent().first?.responsePreview == "")
log.enableDebugCapture()
log.record(PromptAuditEntry(timestamp:Date(),engine:"fixture",model:"fixture",systemPrefix:"DEBUG",userPayload:"EXPLICIT",responsePreview:"CAPTURE",redactedSecretsCount:0))
precondition(log.recent().first?.userPayload == "EXPLICIT")
log.disableDebugCapture()
precondition(log.recent().allSatisfy { $0.userPayload.isEmpty })
log.enableDebugCapture(until: Date().addingTimeInterval(-1))
precondition(!log.debugCaptureEnabled)
log.record(PromptAuditEntry(timestamp:Date().addingTimeInterval(-901),engine:"fixture",model:"fixture",systemPrefix:"OLD",userPayload:"OLD",responsePreview:"OLD",redactedSecretsCount:0))
precondition(!log.recent().contains { $0.userPayload == "OLD" })
log.enableDebugCapture(until: Date().addingTimeInterval(0.03))
log.record(PromptAuditEntry(timestamp:Date(),engine:"fixture",model:"fixture",systemPrefix:"EXPIRING",userPayload:"EXPIRING",responsePreview:"EXPIRING",redactedSecretsCount:0))
func retainedContents() -> Int {
    let latch = Mirror(reflecting:log).children.first { $0.label == "lock" }!.value as! NSLock
    latch.lock(); defer { latch.unlock() }
    let buffer = Mirror(reflecting:log).children.first { $0.label == "entries" }!.value as! [PromptAuditEntry]
    return buffer.filter { !$0.userPayload.isEmpty }.count
}
let deadline = Date().addingTimeInterval(2)
while retainedContents() > 0 && Date() < deadline { Thread.sleep(forTimeInterval:0.01) }
precondition(retainedContents() == 0)
print("Prompt audit default privacy, explicit capture and revoke purge passed")
''');subprocess.run(['swiftc',str(p/'main.swift'),'-o',str(p/'test')],check=True);subprocess.run([str(p/'test')],check=True)
