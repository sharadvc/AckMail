"""Offline receipt durability and isolation tests using a disposable encryption key."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[1]
stubs=r'''
import Foundation
import CryptoKit
struct MailError: Error { let message:String; init(_ message:String) { self.message=message } }
enum EncryptedHistoryStore {
 static func encrypt(_ plaintext:Data,overrideKeyData:Data? = nil) throws -> Data {
  let key=SymmetricKey(data:overrideKeyData!); return Data("ACKENC1:".utf8) + (try AES.GCM.seal(plaintext,using:key).combined!)
 }
 static func decrypt(_ data:Data,overrideKeyData:Data? = nil) throws -> (plaintext:Data,wasPlaintext:Bool) {
  guard data.starts(with:Data("ACKENC1:".utf8)) else { return (data,true) }
  return (try AES.GCM.open(AES.GCM.SealedBox(combined:data.dropFirst(8)),using:SymmetricKey(data:overrideKeyData!)),false)
 }
}
'''
checks=r'''
let root = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let key = Data(repeating: 7, count: 32), account = UUID(), other = UUID(), run = UUID()
let store = AssistantReceiptStore(directory:root,overrideKeyData:key)
let noStepAccount = UUID(), noStepRun = UUID(), noStepConversation = UUID()
try store.startRun(accountID:noStepAccount,runID:noStepRun,conversationID:noStepConversation,request:"Continue the prior request",scopeIDs:[noStepAccount])
let noStep = try store.runs(accountID:noStepAccount)
precondition(noStep.first?.endedAt == nil && noStep.first?.request == "Continue the prior request")
let equivalentA: [String:Any] = ["account":"A@EXAMPLE.TEST","to":"ONE@example.test; two@example.test","scheduled_at":"2030-01-01T01:00:00+01:00","body":"same"]
let equivalentB: [String:Any] = ["account":"a@example.test","to":"two@example.test,one@example.test","scheduled_at":"2030-01-01T00:00:00Z","body":"same"]
precondition(AssistantReceiptStore.idempotencyKey(tool:"schedule_send",arguments:equivalentA) == AssistantReceiptStore.idempotencyKey(tool:"schedule_send",arguments:equivalentB))
var changed = equivalentB; changed["body"] = "different"
precondition(AssistantReceiptStore.idempotencyKey(tool:"schedule_send",arguments:equivalentA) != AssistantReceiptStore.idempotencyKey(tool:"schedule_send",arguments:changed))
if CommandLine.arguments.count > 2 {
 let shared = UUID(uuidString:CommandLine.arguments[2])!
 do {
  _ = try store.prepare(accountID:shared,runID:UUID(),tool:"send_email",argumentsHash:"h",idempotencyKey:"same")
  if CommandLine.arguments.count > 3 { Darwin._exit(73) }
  print("prepared")
 }
 catch AssistantReceiptStore.Failure.duplicate { print("duplicate") }
 exit(0)
}
let first = try store.prepare(accountID:account,runID:run,tool:"send_email",argumentsHash:"abc",idempotencyKey:"stable")
let reopened = AssistantReceiptStore(directory:root,overrideKeyData:key)
let afterCrash = try reopened.receipts(accountID:account); precondition(afterCrash.first?.state == .prepared)
let interrupted = try reopened.runs(accountID:account); precondition(interrupted.first?.endedAt == nil)
do { _ = try reopened.prepare(accountID:account,runID:UUID(),tool:"send_email",argumentsHash:"abc",idempotencyKey:"stable"); fatalError("duplicate accepted") } catch AssistantReceiptStore.Failure.duplicate {} 
let otherReceipt = try reopened.prepare(accountID:other,runID:run,tool:"send_email",argumentsHash:"abc",idempotencyKey:"stable")
try reopened.finish(accountID:account,id:first.id,state:.queued,outcome:"queued",affectedIDs:["queue-id"])
try reopened.endRun(accountID:account,runID:run,interrupted:true)
let ended = try reopened.runs(accountID:account); precondition(ended.first?.interrupted == true && ended.first?.endedAt != nil)
try reopened.markReviewed(accountID:account,runID:run)
let reviewed = try reopened.runs(accountID:account); precondition(reviewed.first?.reviewed == true)
let queued = try reopened.receipts(accountID:account); precondition(queued.first?.state == .queued)
try reopened.prune(accountID:account,olderThan:Date().addingTimeInterval(1))
let preserved = try reopened.receipts(accountID:account); precondition(preserved.count == 1, "queued effect was pruned")
try reopened.finishQueued(accountID:account,affectedID:"wrong-id",state:.completed,outcome:"no match")
let unchanged = try reopened.receipts(accountID:account); precondition(unchanged.first?.state == .queued)
try reopened.finishQueued(accountID:account,affectedID:"queue-id",state:.completed,outcome:"accepted, delivery unconfirmed")
let accepted = try reopened.receipts(accountID:account); precondition(accepted.first?.state == .completed && accepted.first?.outcome == "accepted, delivery unconfirmed")
let bytes=try Data(contentsOf:reopened.fileURL(accountID:account))
precondition(!String(decoding:bytes,as:UTF8.self).contains("send_email"),"plaintext receipt")
let swapped = UUID()
try bytes.write(to:reopened.fileURL(accountID:swapped))
do { _ = try reopened.receipts(accountID:swapped); fatalError("cross-account ledger accepted") } catch AssistantReceiptStore.Failure.scopeMismatch {}
try reopened.delete(accountID:account)
let cleared = try reopened.receipts(accountID:account); let isolated = try reopened.receipts(accountID:other)
precondition(cleared.isEmpty && isolated.count == 1)
try reopened.finish(accountID:other,id:otherReceipt.id,state:.completed,outcome:"completed")
try reopened.endRun(accountID:other,runID:run,interrupted:false)
try reopened.prune(accountID:other,olderThan:Date().addingTimeInterval(1))
let pruned = try reopened.receipts(accountID:other); precondition(pruned.isEmpty)
let third = UUID(), thirdRun = UUID()
let unknown = try reopened.prepare(accountID:third,runID:thirdRun,tool:"schedule_send",argumentsHash:"h",idempotencyKey:"k")
try reopened.finish(accountID:third,id:unknown.id,state:.queued,outcome:"queued",affectedIDs:["missing"])
try reopened.endRun(accountID:third,runID:thirdRun,interrupted:false)
try reopened.markReviewed(accountID:third,runID:thirdRun)
try reopened.finishQueued(accountID:third,affectedID:"missing",state:.uncertain,outcome:"check delivery")
let rereview = try reopened.runs(accountID:third); precondition(rereview.first?.reviewed == false)
let unfinished = UUID(), unfinishedRun = UUID()
let completedStep = try reopened.prepare(accountID:unfinished,runID:unfinishedRun,tool:"read_message",argumentsHash:"h",idempotencyKey:"unique")
try reopened.finish(accountID:unfinished,id:completedStep.id,state:.completed,outcome:"success")
try reopened.endRun(accountID:unfinished,runID:unfinishedRun,interrupted:true)
try reopened.prune(accountID:unfinished,olderThan:Date().addingTimeInterval(1))
let keptStep = try reopened.receipts(accountID:unfinished); precondition(keptStep.count == 1, "unreviewed interrupted run was pruned")
let foreign = AssistantReceiptStore(directory:root,overrideKeyData:Data(repeating:8,count:32))
do { _ = try foreign.receipts(accountID:other); fatalError("wrong key accepted") } catch {}
let limited = AssistantReceiptStore(directory:root.appendingPathComponent("limited"),overrideKeyData:key,maxFileBytes:1400)
let limitedAccount=UUID(); var wrote=0; var rejected=false
for i in 0..<20 {
 do { _ = try limited.prepare(accountID:limitedAccount,runID:UUID(),tool:"read_message",argumentsHash:"h",idempotencyKey:"id-\(i)"); wrote += 1 }
 catch AssistantReceiptStore.Failure.invalid { rejected=true; break }
}
let stillReadable=try limited.receipts(accountID:limitedAccount)
precondition(wrote>0 && rejected && stillReadable.count==wrote,"oversized write damaged prior ledger")
let faultAccount = UUID()
setenv("BOOP_FAULT","fail-directory-fsync",1)
var failedWrite = false
do { _ = try reopened.prepare(accountID:faultAccount,runID:UUID(),tool:"send_email",argumentsHash:"h",idempotencyKey:"fault") }
catch { failedWrite = true }
unsetenv("BOOP_FAULT")
precondition(failedWrite,"directory sync failure was ignored")
do { _ = try reopened.prepare(accountID:faultAccount,runID:UUID(),tool:"send_email",argumentsHash:"h",idempotencyKey:"fault"); fatalError("uncertain write allowed retry") }
catch AssistantReceiptStore.Failure.duplicate {}
print("Encrypted receipts: interrupted preparation, duplicate refusal, account isolation, queue state and retention passed")
'''
with tempfile.TemporaryDirectory() as d:
 d=Path(d); src=d/'main.swift'; exe=d/'test'; data=d/'store'; data.mkdir()
 src.write_text(stubs+'\n'+(root/'Sources/Boop/PrivateFileStore.swift').read_text()+'\n'+(root/'Sources/Boop/AssistantReceiptStore.swift').read_text()+'\n'+checks)
 subprocess.run(['swiftc',str(src),'-o',str(exe)],check=True)
 subprocess.run([str(exe),str(data)],check=True)
 shared='11111111-1111-1111-1111-111111111111'
 workers=[subprocess.Popen([str(exe),str(data),shared],stdout=subprocess.PIPE,text=True) for _ in range(2)]
 outcomes=[p.communicate(timeout=15)[0].strip() for p in workers]
 assert sorted(outcomes)==['duplicate','prepared'] and all(p.returncode==0 for p in workers),outcomes
 print('Concurrent processes: exactly one duplicate action is prepared')
 crashed='22222222-2222-2222-2222-222222222222'
 assert subprocess.run([str(exe),str(data),crashed,'crash']).returncode==73
 resumed=subprocess.run([str(exe),str(data),crashed],capture_output=True,text=True,check=True)
 assert resumed.stdout.strip()=='duplicate'
 print('Abrupt process exit: prepared action remains blocked after restart')
