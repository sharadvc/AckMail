import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum AttachmentPolicy {
    // Gmail's documented combined attachment limit, in decimal megabytes.
    static let maxBytes = 25_000_000
    static let limitMessage = "Attachments can total at most 25 MB. Use a cloud link for larger files."

    private static let executableExtensions: Set<String> = [
        "app", "command", "sh", "zsh", "bash", "csh", "ksh", "scpt", "scptd", "applescript",
        "pkg", "mpkg", "dmg", "terminal", "webloc", "inetloc", "workflow", "action",
        "jar", "jnlp", "exe", "bat", "cmd", "vbs", "vbe", "js", "jse", "msi", "msp",
        "scr", "pif", "cpl", "reg", "ps1", "psm1", "hta", "lnk", "iso", "img"
    ]

    static func validateSizes(_ sizes: [Int]) throws {
        var remaining = maxBytes
        for size in sizes {
            guard size >= 0, size <= remaining else { throw MailError(limitMessage) }
            remaining -= size
        }
    }
    static func validate(_ attachments: [OutgoingAttachment]) throws {
        try validateSizes(attachments.map { $0.data.count })
    }
    static func imageMIMEType(_ data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0, let identifier = CGImageSourceGetType(source),
              let type = UTType(identifier as String), type.conforms(to: .image) else { return nil }
        return type.preferredMIMEType
    }
    static func isImage(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0, let identifier = CGImageSourceGetType(source),
              let type = UTType(identifier as String) else { return false }
        return type.conforms(to: .image)
    }

    /// Strips path traversal, control characters, and Unicode bidirectional overrides (e.g. RTLO U+202E)
    /// so attachment filenames cannot spoof extensions in macOS Save dialogs.
    static func sanitizedFilename(_ raw: String) -> String {
        let base = URL(fileURLWithPath: raw.replacingOccurrences(of: "\\", with: "/")).lastPathComponent
        let cleaned = String(base.unicodeScalars.filter { scalar in
            let v = scalar.value
            if v < 0x20 || v == 0x7F { return false }
            if (0x202A...0x202E).contains(v) || (0x2066...0x2069).contains(v) || v == 0x200E || v == 0x200F || v == 0x061C { return false }
            if scalar == "/" || scalar == ":" { return false }
            return true
        }).trimmingCharacters(in: .whitespacesAndNewlines)
        let strippedLeadingDots = String(cleaned.drop(while: { $0 == "." }))
        return strippedLeadingDots.isEmpty ? "attachment" : String(strippedLeadingDots.prefix(200))
    }

    static func isPotentiallyExecutable(_ filename: String) -> Bool {
        let safe = sanitizedFilename(filename)
        let ext = URL(fileURLWithPath: safe).pathExtension.lowercased()
        return executableExtensions.contains(ext)
    }

    /// Marks a saved email attachment with macOS Gatekeeper quarantine metadata.
    static func applyQuarantine(to url: URL) {
        let timestamp = String(format: "%08x", UInt32(clamping: Int64(Date().timeIntervalSince1970)))
        let value = "0081;\(timestamp);AckMail;"
        value.withCString { ptr in
            _ = setxattr(url.path, "com.apple.quarantine", ptr, strlen(ptr), 0, 0)
        }
    }
}
