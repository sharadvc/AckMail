import Foundation

@main enum MCPActionApprovalDriver {
    @MainActor static func main() {
        let action = MCPActionDescription(kind: "move_message", accountID: "account-a", messageID: "message-a", detail: "trash")
        precondition(MCPActionApproval.request(action, now: 10, present: { _ in false }) == nil)
        let approved = MCPActionApproval.request(action, now: 10, present: { _ in true })!
        let changed = MCPActionDescription(kind: "move_message", accountID: "account-b", messageID: "message-a", detail: "trash")
        precondition(!approved.consume(changed, now: 11), "changed account was authorized")
        precondition(!approved.consume(action, now: 11), "mismatched approval remained usable")
        let once = MCPActionApproval.request(action, now: 10, present: { _ in true })!
        precondition(once.consume(action, now: 11), "approved action was refused")
        precondition(!once.consume(action, now: 12), "approval was replayed")
        let expired = MCPActionApproval.request(action, now: 10, present: { _ in true })!
        precondition(!expired.consume(action, now: 131), "expired approval was accepted")
        let reply = MCPActionDescription(kind: "send_reply", accountID: "account-a", messageID: "message-a", detail: "recipient: a@example.test\nbody: reviewed")
        let modified = MCPActionDescription(kind: "send_reply", accountID: "account-a", messageID: "message-a", detail: "recipient: a@example.test\nbody: changed")
        let replyApproval = MCPActionApproval.request(reply, now: 10, present: { $0 == reply })!
        precondition(!replyApproval.consume(modified, now: 11), "changed reply was authorized")
        print("MCP native action approvals reject denial, changed actions, replay and expiry")
    }
}
