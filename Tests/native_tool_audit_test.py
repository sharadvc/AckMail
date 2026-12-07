"""Offline audit of provider argument equivalence and single-use approval binding."""
from pathlib import Path
import subprocess, tempfile
root=Path(__file__).resolve().parents[1]
stubs='''\nstruct AssistantAccountScope: Equatable { let accountID: UUID? }\nenum AssistantToolRegistry { enum Safety { case readOnly, mutation, sideEffect }; struct Tool { let name: String; let safety: Safety }; static let tools: [Tool] = [] }\n'''
checks=r'''
func encode(_ value: Any) throws -> Data { try JSONSerialization.data(withJSONObject:value) }
try MainActor.assumeIsolated {
let payloads: [(AssistantNativeToolProtocol.Provider,[String:Any])] = [
 (.openAI,["status":"completed","output":[["type":"function_call","call_id":"a","name":"audit","arguments":#"{ "n": 1e0, "s": "x" }"#]]]),
 (.anthropic,["stop_reason":"tool_use","content":[["type":"tool_use","id":"a","name":"audit","input":["s":"x","n":1.0]]]]),
 (.gemini,["candidates":[["finishReason":"STOP","content":["role":"model","parts":[["functionCall":["id":"a","name":"audit","args":["n":1,"s":"x"]]]]]]]])
]
let scope = AssistantAccountScope(accountID: UUID())
var first: Data?
for (provider,payload) in payloads {
 let e = try AssistantNativeToolProtocol.decode(try encode(payload),provider:provider,validate:{_,_ in true})
 let args=e.calls[0].arguments
 guard let key=AssistantCapabilities.key("audit",args) else { fatalError("canonical encoding failed") }
 if let first { precondition(first == key,"provider argument encoding differs") } else { first=key }
 let token=AssistantActionApproval(name:"audit",arguments:args,scope:scope,context:"reviewed")
 precondition(token.consume(name:"audit",arguments:["s":"x","n":1],scope:scope,context:"reviewed"))
 precondition(!token.consume(name:"audit",arguments:args,scope:scope,context:"reviewed"),"approval replay accepted")
 let changed=AssistantActionApproval(name:"audit",arguments:args,scope:scope,context:"reviewed")
 precondition(!changed.consume(name:"audit",arguments:["s":"changed","n":1],scope:scope,context:"reviewed"),"changed argument accepted")
}
print("Native argument audit: equivalent provider shapes bind one canonical action; changes and replay refused")
}
'''
with tempfile.TemporaryDirectory() as d:
 path=Path(d)/'main.swift'; exe=Path(d)/'audit'
 path.write_text(stubs+(root/'Sources/Boop/AssistantCapabilities.swift').read_text()+'\n'+(root/'Sources/Boop/ToolOutcome.swift').read_text()+'\n'+(root/'Sources/Boop/AssistantNativeToolProtocol.swift').read_text()+'\n'+checks)
 subprocess.run(['swiftc',str(path),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
