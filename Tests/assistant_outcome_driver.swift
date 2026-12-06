import Foundation
@main struct Main {
    static func main() throws {
        precondition(ToolOutcome.success("Could not is quoted email text").status == .success)
        let denied = ToolOutcome.refused("No permission")
        precondition(denied.status == .refused && denied.affectedIDs.isEmpty)
        let result = ToolOutcome.partial("Read available bodies", evidence: [.init(id: "one", kind: .body), .init(id: "two", kind: .preview)], coverage: .init(total: 3, returned: 3, bodiesRead: 1, previewFallbackIDs: ["two"], failedIDs: ["three"]))
        let data = Data(result.modelText.utf8)
        let restored = try JSONDecoder().decode(ToolOutcome.self, from: data)
        precondition(restored == result && restored.coverage?.bodiesRead == 1)
        precondition(restored.bodyEvidenceIDs == ["one"])
        let completed = ToolOutcome.success("Queued, not delivered", affectedIDs: ["queue-one"])
        precondition(completed.status == .success && completed.affectedIDs == ["queue-one"])
        print("Typed refusal, partial coverage, preview evidence and completed action round trips passed")
    }
}
