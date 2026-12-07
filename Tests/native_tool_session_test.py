from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[1]
p=root/'Sources/Boop/AssistantNativeToolSession.swift'
assert p.exists(), 'Native tool session is not implemented'
checks=r'''
func bytes(_ x: Any) throws -> Data { try JSONSerialization.data(withJSONObject:x) }
let session=AssistantNativeToolSession(provider:.openAI)
let first=try session.payload(prompt:"Read only this email",system:"Trusted",model:"fixture")
assert(first["tools"] as? [[String:Any]] != nil && first["store"] as? Bool == false)
let response:[String:Any] = ["status":"completed","output":[["type":"function_call","call_id":"x","name":"read_message","arguments":"{\"id\":\"a\"}"]]]
_ = try session.accept(try bytes(response))
assert(session.calls.count==1)
do { _ = try session.payload(prompt:"changed",system:"Trusted",model:"fixture"); assertionFailure("Unresolved calls accepted") } catch {}
try session.finish(results:[.refused("Body permission denied")])
let second=try session.payload(prompt:"changed",system:"Trusted",model:"fixture")
let raw=String(decoding:try bytes(second),as:UTF8.self)
assert(raw.contains("function_call_output") && raw.contains("refused") && !raw.contains("changed"))
assert(session.calls.isEmpty)
let unknown:[String:Any] = ["status":"completed","output":[["type":"function_call","call_id":"z","name":"upload_everything","arguments":"{}"]]]
do { _ = try session.accept(try bytes(unknown)); assertionFailure("Unknown tool accepted") } catch {}
assert(session.calls.isEmpty && session.takeProposalAudit().contains("upload_everything"))
assert(session.takeProposalAudit().isEmpty)
print("Native session: retained request constraints, result correlation, unresolved-call guard and rejected-proposal auditing passed")
'''
with tempfile.TemporaryDirectory() as directory:
 main=Path(directory)/'main.swift'
 files=['AssistantNativeToolSession.swift','AssistantNativeToolProtocol.swift','AssistantToolRegistry.swift','ToolOutcome.swift']
 main.write_text('\n'.join((root/'Sources/Boop'/name).read_text() for name in files)+'\n'+checks)
 exe=Path(directory)/'test'
 subprocess.run(['swiftc',str(main),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
