import Foundation

/// Wire-only adapter. Decoding a proposal never authorizes or executes a tool.
/// Full assistant blocks are retained to preserve provider reasoning/signatures.
enum AssistantNativeToolProtocol {
    enum Provider: String, CaseIterable { case openAI, anthropic, gemini }
    enum ProtocolError: Error { case malformed, oversized, invalidCall, missingResults }
    struct Call {
        let id: String
        let providerID: String?
        let name: String
        let arguments: [String:Any]
    }
    struct Exchange {
        let provider: Provider
        let calls: [Call]
        let assistant: [String:Any]
        func history(results: [ToolOutcome]) throws -> [[String:Any]] {
            guard results.count == calls.count else { throw ProtocolError.missingResults }
            switch provider {
            case .openAI:
                let original = assistant["output"] as? [[String:Any]] ?? []
                return original + zip(calls,results).map { call,result in
                    ["type":"function_call_output","call_id":call.id,"output":result.modelText]
                }
            case .anthropic:
                let blocks = zip(calls,results).map { call,result -> [String:Any] in
                    ["type":"tool_result","tool_use_id":call.id,"content":result.modelText,
                     "is_error":result.status == .failed || result.status == .refused]
                }
                return [["role":"assistant","content":assistant["content"] ?? []],
                        ["role":"user","content":blocks]]
            case .gemini:
                let parts = try zip(calls,results).map { call,result -> [String:Any] in
                    let response = try JSONSerialization.jsonObject(with:JSONEncoder().encode(result))
                    var value: [String:Any] = ["name":call.name,"response":response]
                    if let id = call.providerID { value["id"] = id }
                    return ["functionResponse":value]
                }
                return [assistant,["role":"user","parts":parts]]
            }
        }
    }
    static func decode(_ data: Data, provider: Provider,
                       validate: (String,[String:Any]) -> Bool) throws -> Exchange {
        guard data.count <= 1024 * 1024 else { throw ProtocolError.oversized }
        guard let root = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw ProtocolError.malformed }
        var proposals: [[String:Any]] = []
        var assistant = root
        switch provider {
        case .openAI:
            guard root["status"] as? String == "completed" else { throw ProtocolError.malformed }
            guard let output = root["output"] as? [[String:Any]] else { throw ProtocolError.malformed }
            proposals = output.filter { $0["type"] as? String == "function_call" }
        case .anthropic:
            guard let reason = root["stop_reason"] as? String, ["tool_use","end_turn"].contains(reason) else { throw ProtocolError.malformed }
            guard let content = root["content"] as? [[String:Any]] else { throw ProtocolError.malformed }
            proposals = content.filter { $0["type"] as? String == "tool_use" }
        case .gemini:
            guard let candidates = root["candidates"] as? [[String:Any]],
                  candidates.first?["finishReason"] as? String == "STOP",
                  let content = candidates.first?["content"] as? [String:Any],
                  let parts = content["parts"] as? [[String:Any]] else { throw ProtocolError.malformed }
            assistant = content
            for part in parts where part["functionCall"] != nil {
                guard let call = part["functionCall"] as? [String:Any] else { throw ProtocolError.malformed }
                proposals.append(call)
            }
        }
        guard proposals.count <= 24 else { throw ProtocolError.oversized }
        var ids = Set<String>()
        var calls: [Call] = []
        for (index,item) in proposals.enumerated() {
            guard let name = item["name"] as? String, !name.isEmpty, name.utf8.count <= 128 else { throw ProtocolError.invalidCall }
            let providerID = item[provider == .openAI ? "call_id" : "id"] as? String
            let id: String
            if provider == .gemini, providerID == nil { id = "gemini-local-\(index)" }
            else {
                guard let value = providerID, !value.isEmpty, value.utf8.count <= 256 else { throw ProtocolError.invalidCall }
                id = value
            }
            guard ids.insert(id).inserted else { throw ProtocolError.invalidCall }
            let args: [String:Any]
            if provider == .openAI {
                guard let text = item["arguments"] as? String,
                      let object = try JSONSerialization.jsonObject(with:Data(text.utf8)) as? [String:Any] else { throw ProtocolError.invalidCall }
                args = object
            } else {
                if let object = item[provider == .anthropic ? "input" : "args"] as? [String:Any] { args = object }
                else if provider == .gemini, item["args"] == nil { args = [:] }
                else { throw ProtocolError.invalidCall }
            }
            guard validate(name,args) else { throw ProtocolError.invalidCall }
            calls.append(Call(id:id,providerID:providerID,name:name,arguments:args))
        }
        return Exchange(provider:provider,calls:calls,assistant:assistant)
    }
}
