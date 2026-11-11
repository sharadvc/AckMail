import SwiftUI
import AppKit

@MainActor final class RichReplyController: ObservableObject {
    weak var textView: NSTextView?
    @Published var selectionPoint: CGPoint?
    @Published var showFormatting = false
    @Published private(set) var contentHeight: CGFloat = 58
    var savedText: NSAttributedString?
    func save() { if let storage = textView?.textStorage { savedText = NSAttributedString(attributedString: storage) } }
    func focus(atStart: Bool = false) {
        if let view = textView {
            if atStart { view.setSelectedRange(NSRange(location: 0, length: 0)) }
            view.window?.makeFirstResponder(view)
        }
    }
    func insertEmoji(_ emoji: String) {
        guard let view = textView else { return }
        let selection = view.selectedRange()
        view.window?.makeFirstResponder(view)
        view.insertText(emoji, replacementRange: selection)
        view.didChangeText()
        save()
    }
    func format(_ action: String) {
        guard let view = textView else { return }
        focus()
        switch action {
        case "bold", "italic":
            let trait: NSFontTraitMask = action == "bold" ? .boldFontMask : .italicFontMask
            let manager = NSFontManager.shared
            let range = view.selectedRange()
            if range.length == 0 {
                var attrs = view.typingAttributes
                let font = (attrs[.font] as? NSFont) ?? .systemFont(ofSize: 13)
                attrs[.font] = manager.traits(of: font).contains(trait) ? manager.convert(font, toNotHaveTrait: trait) : manager.convert(font, toHaveTrait: trait)
                view.typingAttributes = attrs
            } else if let storage = view.textStorage {
                let current = (storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont) ?? .systemFont(ofSize: 13)
                let remove = manager.traits(of: current).contains(trait)
                var changes: [(NSRange, NSFont)] = []
                storage.enumerateAttribute(.font, in: range) { value, subrange, _ in
                    let font = (value as? NSFont) ?? .systemFont(ofSize: 13)
                    changes.append((subrange, remove ? manager.convert(font, toNotHaveTrait: trait) : manager.convert(font, toHaveTrait: trait)))
                }
                storage.beginEditing()
                for (subrange, font) in changes { storage.addAttribute(.font, value: font, range: subrange) }
                storage.endEditing()
                view.didChangeText()
            }
        case "underline": view.underline(nil)
        case "strike":
            let range = view.selectedRange()
            if range.length == 0 {
                var attrs = view.typingAttributes
                let active = (attrs[.strikethroughStyle] as? Int ?? 0) != 0
                attrs[.strikethroughStyle] = active ? 0 : NSUnderlineStyle.single.rawValue
                view.typingAttributes = attrs
            } else if let storage = view.textStorage {
                let active = (storage.attribute(.strikethroughStyle, at: range.location, effectiveRange: nil) as? Int ?? 0) != 0
                storage.addAttribute(.strikethroughStyle, value: active ? 0 : NSUnderlineStyle.single.rawValue, range: range)
                view.didChangeText()
            }
        default: break
        }
        save()
    }
    func updateContentHeight() {
        guard let view = textView, let layout = view.layoutManager, let container = view.textContainer,
              view.bounds.width > 40 else { return }
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container).height + view.textContainerInset.height * 2 + 4
        let height = min(200, max(58, ceil(used)))
        if abs(contentHeight - height) > 1 { contentHeight = height }
    }
    func updateSelection() {
        guard let view = textView, view.selectedRange().length > 0, let layout = view.layoutManager,
              let container = view.textContainer, let scroll = view.enclosingScrollView else {
            selectionPoint = nil
            return
        }
        let glyphs = layout.glyphRange(forCharacterRange: view.selectedRange(), actualCharacterRange: nil)
        var rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
        rect.origin.x += view.textContainerOrigin.x
        rect.origin.y += view.textContainerOrigin.y
        let converted = view.convert(rect, to: scroll)
        selectionPoint = CGPoint(x: converted.midX, y: scroll.isFlipped ? converted.maxY : scroll.bounds.height - converted.minY)
    }
    @discardableResult func appendText(_ text: String) -> String? {
        guard let view = textView else { return nil }
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        view.insertText(text, replacementRange: view.selectedRange())
        view.didChangeText()
        save()
        return view.string
    }
    func insertLink(_ value: String) throws {
        guard let url = URL(string: value), ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") else { throw MailError("Enter a valid https, http or mailto link.") }
        guard let view = textView, let storage = view.textStorage, view.selectedRange().length > 0 else { throw MailError("Select text to add a link.") }
        storage.addAttribute(.link, value: url, range: view.selectedRange())
        view.didChangeText(); save(); focus()
    }
    func html() throws -> String {
        guard let view = textView, let storage = view.textStorage else { throw MailError("The reply editor is unavailable. Please reopen it and try again.") }
        let data = try storage.data(from: NSRange(location: 0, length: storage.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue])
        guard let html = String(data: data, encoding: .utf8) else { throw MailError("Could not encode the formatted reply.") }
        return html
    }
}

final class ReplyTextView: NSTextView {
    var widthDidChange: (() -> Void)?
    override func setFrameSize(_ newSize: NSSize) {
        let changed = abs(frame.size.width - newSize.width) > 1
        super.setFrameSize(newSize)
        if changed { widthDidChange?() }
    }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty {
            let origin = NSPoint(x: textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 0), y: textContainerOrigin.y)
            ("Write a reply…" as NSString).draw(at: origin, withAttributes: [.font: font ?? NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.placeholderTextColor])
        }
    }
}

/// Keeps the native text container in step with its SwiftUI viewport, including while
/// the reply pill animates from a narrow frame into the full composer.
final class ReplyScrollView: NSScrollView {
    override func tile() {
        super.tile()
        synchronizeTextWidth()
    }

    func synchronizeTextWidth() {
        guard let view = documentView as? NSTextView else { return }
        let width = contentView.bounds.width
        guard width > 1 else { return }
        if abs(view.frame.width - width) > 0.5 {
            view.setFrameSize(NSSize(width: width, height: max(view.frame.height, contentView.bounds.height)))
        }
        if let container = view.textContainer {
            let usableWidth = max(1, width - 2 * view.textContainerInset.width)
            if abs(container.containerSize.width - usableWidth) > 0.5 {
                container.containerSize = NSSize(width: usableWidth, height: CGFloat.greatestFiniteMagnitude)
            }
        }
    }
}

private func replyTypingAttributes() -> [NSAttributedString.Key: Any] {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .natural
    paragraph.baseWritingDirection = .natural
    paragraph.lineBreakMode = .byWordWrapping
    return [.font: NSFont.systemFont(ofSize: 13, weight: .regular),
            .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
}

private func setReplyPlainText(_ text: String, in view: NSTextView) {
    let attributes = replyTypingAttributes()
    view.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attributes))
    view.typingAttributes = attributes
}

struct RichReplyEditor: NSViewRepresentable {
    @Binding var text: String
    @ObservedObject var controller: RichReplyController
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = ReplyScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        let view = ReplyTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        view.delegate = context.coordinator
        view.widthDidChange = { [weak controller] in DispatchQueue.main.async { controller?.updateContentHeight() } }
        view.isRichText = true
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = .systemFont(ofSize: 13, weight: .regular)
        view.textColor = .labelColor
        view.alignment = .natural
        view.baseWritingDirection = .natural
        view.defaultParagraphStyle = replyTypingAttributes()[.paragraphStyle] as? NSParagraphStyle
        view.textContainerInset = NSSize(width: 5, height: 8)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.minSize = NSSize(width: 0, height: 0)
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.autoresizingMask = [.width]
        if let saved = controller.savedText, saved.string == text {
            view.textStorage?.setAttributedString(saved)
        } else {
            setReplyPlainText(text, in: view)
        }
        scroll.documentView = view
        scroll.synchronizeTextWidth()
        controller.textView = view
        DispatchQueue.main.async { controller.updateContentHeight() }
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView else { return }
        if view.string != text {
            setReplyPlainText(text, in: view)
            DispatchQueue.main.async { controller.updateContentHeight() }
        }
        (scroll as? ReplyScrollView)?.synchronizeTextWidth()
        controller.textView = view
    }
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RichReplyEditor
        init(_ parent: RichReplyEditor) { self.parent = parent }
        func textViewDidChangeSelection(_ notification: Notification) {
            DispatchQueue.main.async { self.parent.controller.updateSelection() }
        }
        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            view.needsDisplay = true
            parent.controller.save()
            parent.text = view.string
            DispatchQueue.main.async { self.parent.controller.updateContentHeight() }
        }
    }
}

@MainActor enum RichReplyLayoutTest {
    static func run() throws {
        _ = NSApplication.shared
        let scroll = ReplyScrollView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        scroll.hasVerticalScroller = true
        let view = ReplyTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        view.isRichText = true
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = true
        view.textContainerInset = NSSize(width: 5, height: 8)
        view.textContainer?.widthTracksTextView = true
        view.autoresizingMask = [.width]
        scroll.documentView = view
        setReplyPlainText("Was this email useful?", in: view)
        scroll.tile()
        scroll.setFrameSize(NSSize(width: 340, height: 200))
        scroll.tile()
        scroll.synchronizeTextWidth()
        guard let container = view.textContainer, let layout = view.layoutManager else { throw MailError("Missing text layout") }
        layout.ensureLayout(for: container)
        let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: 0, length: (view.string as NSString).length), actualCharacterRange: nil)
        let used = layout.boundingRect(forGlyphRange: glyphs, in: container)
        let font = view.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        let paragraph = view.textStorage?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        guard view.frame.width >= 300, container.containerSize.width >= 280,
              used.minX < 20, used.width > 80, used.height < 35,
              font?.pointSize == 13, font.map({ !NSFontManager.shared.traits(of: $0).contains(.boldFontMask) }) == true,
              paragraph?.alignment == .natural, paragraph?.baseWritingDirection == .natural else {
            throw MailError("Reply layout failed: viewport=\(view.frame.width), text width=\(container.containerSize.width), glyphs=\(used), font=\(String(describing: font))")
        }
        let controller = RichReplyController()
        controller.textView = view
        view.setSelectedRange(NSRange(location: 0, length: 3))
        controller.format("bold")
        guard controller.appendText("\n\nThanks") == "Was this email useful?\n\nThanks",
              let formattedFont = view.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont,
              NSFontManager.shared.traits(of: formattedFont).contains(.boldFontMask) else {
            throw MailError("Signature insertion did not preserve formatted text")
        }
        setReplyPlainText("Hello world", in: view)
        view.setSelectedRange(NSRange(location: 6, length: 5))
        controller.insertEmoji("👩‍💻")
        guard view.string == "Hello 👩‍💻", controller.savedText?.string == view.string else {
            throw MailError("Emoji insertion did not replace the selected reply text")
        }
        let composed = EmojiInsertion.replacingSelection(in: "Hi world!", range: NSRange(location: 3, length: 5), with: "👩‍💻")
        guard composed.text == "Hi 👩‍💻!", composed.caret == 3 + ("👩‍💻" as NSString).length else {
            throw MailError("Emoji insertion did not preserve the compose selection")
        }
        print("Reply viewport, formatting, signature and emoji insertion OK")
    }
}
