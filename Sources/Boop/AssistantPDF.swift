import Foundation
import PDFKit

/// Text extraction is local. Passwords are used only for unlocking and never enter chat history.
enum AssistantPDF {
    struct Content {
        let text: String
        let pageCount: Int
        let truncated: Bool
    }
    enum ExtractionError: LocalizedError {
        case invalid, locked, empty, tooLarge
        var errorDescription: String? {
            switch self {
            case .invalid: return "This file could not be opened as a PDF."
            case .locked: return "This PDF is locked. Enter its password."
            case .empty: return "No selectable text was found. Scanned PDFs need OCR."
            case .tooLarge: return "Choose a PDF smaller than 30 MB."
            }
        }
    }
    static func extract(_ data: Data, password: String? = nil) throws -> Content {
        guard data.count <= 30 * 1024 * 1024 else { throw ExtractionError.tooLarge }
        guard let document = PDFDocument(data: data) else { throw ExtractionError.invalid }
        if document.isLocked {
            guard let password, document.unlock(withPassword: password) else { throw ExtractionError.locked }
        }
        let maxCharacters = 24000
        var text = ""
        var processed = 0
        var hasText = false
        var clipped = false
        for index in 0..<min(document.pageCount, 100) {
            guard text.count < maxCharacters else { break }
            let page = document.page(at: index)?.string ?? ""
            if page.rangeOfCharacter(from: .alphanumerics) != nil { hasText = true }
            if page.count > maxCharacters - text.count { clipped = true }
            text += "\n[Page \(index + 1)]\n" + String(page.prefix(maxCharacters - text.count))
            processed += 1
        }
        guard hasText else { throw ExtractionError.empty }
        return Content(text: String(text.prefix(maxCharacters)), pageCount: document.pageCount,
                       truncated: clipped || processed < document.pageCount || text.count > maxCharacters)
    }
}
