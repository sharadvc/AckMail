import Foundation
import ImageIO
import UniformTypeIdentifiers

enum AttachmentPolicy {
    // Gmail's documented combined attachment limit, in decimal megabytes.
    static let maxBytes = 25_000_000
    static let limitMessage = "Attachments can total at most 25 MB. Use a cloud link for larger files."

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
}
