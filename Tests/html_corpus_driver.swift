import Foundation
import AppKit
import WebKit

enum MIME { static func stripTags(_ text: String) -> String { text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression) } }

@main @MainActor final class HTMLCorpusDriver: NSObject, WKNavigationDelegate {
    var loaded = false
    var view: WKWebView?
    static func main() throws {
        _ = NSApplication.shared
        let delegate = HTMLCorpusDriver()
        let source = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        delegate.view = view
        view.navigationDelegate = delegate
        let html = HTMLView.document(sanitizedHTML: MailLinkPrivacy.removingTrackingPixels(from: source), allowImages: CommandLine.arguments[2] == "enabled")
        view.loadHTMLString(html, baseURL: nil)
        let deadline = Date().addingTimeInterval(10)
        while !delegate.loaded && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        precondition(delegate.loaded, "HTML fixture did not finish rendering")
        let settle = Date().addingTimeInterval(0.3)
        while Date() < settle { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        view.stopLoading()
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded = true }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
    }
}
