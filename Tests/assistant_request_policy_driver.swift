import Foundation

@main struct RequestPolicyTests {
    static func main() {
        let readOnly = AssistantRequestPolicy(request: "Read this email only. Do not change anything.")
        precondition(readOnly.refusal(tool: "mark_read", isMutation: true) != nil)
        precondition(readOnly.refusal(tool: "read_message", isMutation: false) == nil)
        let draft = AssistantRequestPolicy(request: "Draft a reply, don't send it.")
        precondition(draft.refusal(tool: "send_email", isMutation: true) != nil)
        precondition(draft.refusal(tool: "compose_draft", isMutation: true) == nil)
        let explain = AssistantRequestPolicy(request: "Do not read my email. Explain how search works.")
        precondition(explain.refusal(tool: "review_mail", isMutation: false) != nil)
        precondition(explain.refusal(tool: "search_local", isMutation: false) != nil)
        let noDelete = AssistantRequestPolicy(request: "Archive these, but don't delete them.")
        precondition(noDelete.refusal(tool: "move_message", isMutation: true, destructive: true) != nil)
        precondition(noDelete.refusal(tool: "move_message", isMutation: true, destructive: false) == nil)
        let regenerated = AssistantRequestPolicy(request: "Send it", answerOnly: true)
        precondition(regenerated.refusal(tool: "send_reply", isMutation: true) != nil)
        precondition(regenerated.refusal(tool: "read_message", isMutation: false) == nil)
        precondition(!AssistantRequestPolicy(request: "What does action plan mean?").usesOpenMessage)
        precondition(AssistantRequestPolicy(request: "Summarize this email").usesOpenMessage)
        precondition(!AssistantRequestPolicy(request: "Don't read this email, explain templates").usesOpenMessage)
        precondition(AssistantRequestPolicy.effectiveRequest(["Read only, do not change anything", "Continue."]) == "Read only, do not change anything")
        precondition(AssistantRequestPolicy(request: "Only this email").restrictsToSelectedMessages)
        precondition(AssistantRequestPolicy(request: "Explain the tool syntax").refusal(tool: "read_message", isMutation: false) != nil)
        print("Request exclusions, regeneration and explicit message-context policy passed")
    }
}
