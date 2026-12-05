import Foundation

/// The corpus demonstrated that img-src permission also allowed srcset, SVG and
/// CSS image loads. Parse the mail as inert HTML, then rebuild only display markup.
/// No external entities, CSS, event attributes, forms or active/foreign elements
/// survive. The reader's CSP and JavaScript prohibition remain independent gates.
enum MailHTMLSanitizer {
    private static let displayTags: Set<String> = [
        "p", "div", "span", "b", "strong", "i", "em", "u", "s", "del", "strike", "small", "big",
        "br", "hr", "pre", "code", "blockquote", "ul", "ol", "li", "dl", "dt", "dd",
        "h1", "h2", "h3", "h4", "h5", "h6", "table", "thead", "tbody", "tfoot", "tr", "td", "th",
        "caption", "colgroup", "col", "a", "img", "font", "center", "sup", "sub", "address"
    ]
    private static let discardTags: Set<String> = [
        "head", "script", "style", "svg", "math", "iframe", "frame", "frameset", "object", "embed",
        "applet", "meta", "base", "link", "form", "input", "button", "select", "textarea",
        "template", "noscript", "audio", "video", "source", "track", "canvas", "portal", "foreignobject"
    ]
    private static let layoutAttributes: Set<String> = [
        "title", "dir", "lang", "align", "valign", "width", "height", "colspan", "rowspan",
        "border", "cellpadding", "cellspacing", "bgcolor", "color", "face", "size", "scope"
    ]

    static func sanitize(_ html: String) -> String {
        guard html.utf8.count <= 8 * 1024 * 1024,
              let document = try? XMLDocument(xmlString: html, options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever]),
              let root = document.rootElement() else {
            // Preserve the original as inert text when malformed/oversized HTML
            // cannot be safely interpreted. Never render the rejected source.
            return "<pre>" + escape(html) + "</pre>"
        }
        // The platform's HTML4 tidy parser can reparent children out of HTML5
        // foreign/template elements. Do not promote those hidden descendants to
        // visible images: preserve such messages as inert text instead.
        if html.range(of: #"<\s*(?:[a-z_][\w.-]*:)?(?:svg|math|template|portal|foreignobject)\b"#,
                      options: [.regularExpression, .caseInsensitive]) != nil {
            return "<pre>" + escape(root.stringValue ?? html) + "</pre>"
        }
        var budget = 100_000
        return render(root, depth: 0, budget: &budget)
    }

    private static func render(_ node: XMLNode, depth: Int, budget: inout Int) -> String {
        guard depth < 64, budget > 0 else { return escape(node.stringValue ?? "") }
        budget -= 1
        if node.kind == .text { return escape(node.stringValue ?? "") }
        guard let element = node as? XMLElement else { return "" }
        let name = (element.localName ?? element.name ?? "").lowercased()
        guard !discardTags.contains(name), element.uri == nil || element.uri == "http://www.w3.org/1999/xhtml" else { return "" }
        if name == "img" {
            for dimension in ["width", "height"] {
                if let value = element.attribute(forName: dimension)?.stringValue,
                   let pixels = Double(value.lowercased().replacingOccurrences(of: "px", with: "")), pixels <= 1 { return "" }
            }
            let style = element.attribute(forName: "style")?.stringValue?.lowercased().filter { !$0.isWhitespace } ?? ""
            if style.contains("display:none") || style.contains("visibility:hidden") { return "" }
        }
        let contents = (element.children ?? []).map { render($0, depth: depth + 1, budget: &budget) }.joined()
        guard displayTags.contains(name) else { return contents }
        var attributes = ""
        for attribute in element.attributes ?? [] {
            guard attribute.uri == nil, let key = attribute.name?.lowercased(), let value = attribute.stringValue else { continue }
            let link = name == "a" && key == "href" && safeURL(value, image: false)
            let image = name == "img" && key == "src" && safeURL(value, image: true)
            guard layoutAttributes.contains(key) || link || image || (name == "img" && key == "alt") else { continue }
            attributes += " \(key)=\"\(escape(value))\""
        }
        if ["img", "br", "hr", "col"].contains(name) { return "<\(name)\(attributes)>" }
        return "<\(name)\(attributes)>\(contents)</\(name)>"
    }

    private static func safeURL(_ value: String, image: Bool) -> Bool {
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased() else { return false }
        if ["http", "https"].contains(scheme) { return url.host?.isEmpty == false }
        if !image { return scheme == "mailto" }
        // SVG/data HTML cannot become a second document or resource loader.
        return ["data:image/png;base64,", "data:image/jpeg;base64,", "data:image/gif;base64,", "data:image/webp;base64,"].contains { value.lowercased().hasPrefix($0) }
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
