from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[1]
source=root/'Sources/Boop/AssistantNativeToolProtocol.swift'
assert source.exists(), 'Missing native provider protocol adapter'
checks=r'''
func data(_ x: Any) throws -> Data { try JSONSerialization.data(withJSONObject:x) }
let outcome = ToolOutcome.partial("Only previews",coverage:.init(total:2,returned:1,bodiesRead:0,previewFallbackIDs:["1"]))
for provider in AssistantNativeToolProtocol.Provider.allCases {
 let call: [String:Any]
 switch provider {
 case .openAI: call = ["status":"completed","output":[["type":"function_call","call_id":"a","name":"read_message","arguments":"{\"id\":\"1\"}"]]]
 case .anthropic: call = ["stop_reason":"tool_use","content":[["type":"tool_use","id":"a","name":"read_message","input":["id":"1"]]]]
 case .gemini: call = ["candidates":[["finishReason":"STOP","content":["role":"model","parts":[["functionCall":["id":"a","name":"read_message","args":["id":"1"]],"thoughtSignature":"keep-me"]]]]]]
 }
 let exchange = try AssistantNativeToolProtocol.decode(try data(call),provider:provider,validate:{ name,args in name=="read_message" && args["id"] as? String=="1" })
 assert(exchange.calls.count==1)
 let history = try exchange.history(results:[outcome])
 assert(JSONSerialization.isValidJSONObject(history))
 let text=String(decoding:try data(history),as:UTF8.self)
 assert(text.contains("partial") && text.contains("previewFallbackIDs"))
 if provider == .gemini { assert(text.contains("keep-me")) }
 do { _ = try exchange.history(results:[]); assertionFailure("Missing results accepted") } catch {}
 do { _ = try AssistantNativeToolProtocol.decode(try data(call),provider:provider,validate:{_,_ in false}); assertionFailure("Unvalidated call accepted") } catch {}
 let two = AssistantNativeToolProtocol.Exchange(provider:provider,calls:[
  .init(id:"first",providerID:"first",name:"read_message",arguments:[:]),
  .init(id:"second",providerID:"second",name:"read_message",arguments:[:])],assistant:exchange.assistant)
 let stopped = try two.history(results:[.refused("Cancelled"),.failed("Tool error")])
 let stoppedText = String(decoding:try data(stopped),as:UTF8.self)
 assert(stoppedText.contains("first") && stoppedText.contains("second"), "cancel/error result IDs missing")
 do { _ = try two.history(results:[.refused("Cancelled")]); assertionFailure("Partial batch results accepted") } catch {}
}
let duplicate: [String:Any] = ["status":"completed","output":Array(repeating:["type":"function_call","call_id":"a","name":"read_message","arguments":"{}"],count:2)]
do { _ = try AssistantNativeToolProtocol.decode(try data(duplicate),provider:.openAI,validate:{_,_ in true}); assertionFailure("Duplicate call IDs accepted") } catch {}
let malformed: [String:Any] = ["status":"completed","output":[["type":"function_call","call_id":"a","name":"read_message","arguments":"{broken}"]]]
do { _ = try AssistantNativeToolProtocol.decode(try data(malformed),provider:.openAI,validate:{_,_ in true}); assertionFailure("Malformed arguments accepted") } catch {}
let truncated: [String:Any] = ["status":"incomplete","output":[["type":"function_call","call_id":"a","name":"read_message","arguments":"{}"]]]
do { _ = try AssistantNativeToolProtocol.decode(try data(truncated),provider:.openAI,validate:{_,_ in true}); assertionFailure("Incomplete provider turn accepted") } catch {}
let capped: [String:Any] = ["stop_reason":"max_tokens","content":[["type":"tool_use","id":"a","name":"read_message","input":[:]]]]
do { _ = try AssistantNativeToolProtocol.decode(try data(capped),provider:.anthropic,validate:{_,_ in true}); assertionFailure("Truncated Anthropic turn accepted") } catch {}
let noArgs: [String:Any] = ["candidates":[["finishReason":"STOP","content":["role":"model","parts":[["functionCall":["name":"list_labels"]]]]]]]
let emptyCall = try AssistantNativeToolProtocol.decode(try data(noArgs),provider:.gemini,validate:{ name,args in name == "list_labels" && args.isEmpty })
assert(emptyCall.calls.count==1)
print("Native provider adapters: correlated typed outcomes, missing results, unknown tools, malformed arguments and preserved Gemini signatures passed")
'''
with tempfile.TemporaryDirectory() as directory:
 p=Path(directory)/'main.swift';p.write_text(source.read_text()+'\n'+(root/'Sources/Boop/ToolOutcome.swift').read_text()+'\n'+checks)
 executable=Path(directory)/'test'
 subprocess.run(['swiftc',str(p),'-o',str(executable)],check=True)
 subprocess.run([str(executable)],check=True)
