import AppKit
import Foundation

/// Native approval is displayed by the helper, not supplied by its MCP client.
@MainActor enum MCPApprovalPresenter {
    static func present(_ action: MCPActionDescription) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "An agent wants to change mail"
        alert.informativeText = "Review the account, message and complete action below. The agent cannot approve this for you."
        alert.addButton(withTitle: "Approve Once")
        alert.addButton(withTitle: "Cancel")
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 560, height: 260))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 540, height: 260))
        text.isEditable = false
        text.isSelectable = true
        text.isVerticallyResizable = true
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.textContainer?.containerSize = NSSize(width: 540, height: CGFloat.greatestFiniteMagnitude)
        text.textContainer?.widthTracksTextView = true
        text.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        text.string = visible("Action: \(action.kind)\nAccount ID: \(action.accountID)\nMessage: \(action.messageID)\n\n\(action.detail)")
        scroll.documentView = text
        alert.accessoryView = scroll

        // Fail closed if the user is away or the helper has no visible session.
        let timer = Timer(timeInterval: 120, repeats: false) { _ in
            if NSApp.modalWindow == alert.window { NSApp.abortModal() }
        }
        RunLoop.main.add(timer, forMode: .common)
        defer { timer.invalidate() }
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Make directional and other hidden controls visible in untrusted content.
    private static func visible(_ text: String) -> String {
        text.unicodeScalars.map { scalar in
            let value = scalar.value
            if (value < 0x20 && value != 0x0A && value != 0x09) || value == 0x7F ||
                (0x202A...0x202E).contains(value) || (0x2066...0x2069).contains(value) || value == 0x200E || value == 0x200F {
                return String(format: "<U+%04X>", value)
            }
            return String(scalar)
        }.joined()
    }
}
