import AppKit

enum TLSExceptionConsent {
    @MainActor static func request(for account: Account) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Disable certificate validation for this account?"
        alert.informativeText = "For \(account.email), AckMail will trust IMAP \(account.imapHost):\(account.imapPort) and SMTP \(account.smtpHost):\(account.smtpPort) without verifying their certificates. An attacker could intercept your password and email. Enable this only for a server you control, such as a local mail bridge."
        alert.addButton(withTitle: "Enable for This Account")
        alert.addButton(withTitle: "Cancel")
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        return alert.runModal() == .alertFirstButtonReturn
    }
}
