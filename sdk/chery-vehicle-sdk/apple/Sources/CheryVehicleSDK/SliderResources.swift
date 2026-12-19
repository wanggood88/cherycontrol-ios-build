import Foundation

/// Static-resource hints only: no remote page, script execution, bridge, phone or proof.
enum SliderResourcePolicy {
    struct Resource: Equatable {
        let url: URL
        let kind: String
    }
    static func accepts(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, url.query == nil, url.fragment == nil else { return false }
        let path = url.path
        switch url.host?.lowercased() {
        case "hybrid-sapp.chery.cn": return path.hasPrefix("/assets/") && (path.hasSuffix(".js") || path.hasSuffix(".css"))
        case "img.chery.cn": return path.hasPrefix("/fe-hybrid-h5/sdk/") && (path.hasSuffix(".js") || path.hasSuffix(".css"))
        case "turing.captcha.qcloud.com": return path == "/TJCaptcha.js"
        case "cdnjs.cloudflare.com": return path.hasPrefix("/ajax/libs/crypto-js/") && path.hasSuffix(".js")
        case "gosspublic.alicdn.com": return path.hasPrefix("/aliyun-oss-sdk-") && path.hasSuffix(".min.js")
        case "res.wx.qq.com": return path.hasPrefix("/open/js/jweixin-") && path.hasSuffix(".js")
        default: return false
        }
    }
    static func resources(in html: String) -> [Resource] {
        guard html.utf8.count <= 131_072 else { return [] }
        let tags = try! NSRegularExpression(pattern: #"<(script|link)\b[^>]{0,4096}>"#, options: [.caseInsensitive])
        let attributes = try! NSRegularExpression(pattern: #"\b(src|href|rel|type)\s*=\s*["']([^"']*)["']"#, options: [.caseInsensitive])
        var result: [Resource] = [], seen = Set<URL>()
        let source = html as NSString
        for match in tags.matches(in: html, range: NSRange(location: 0, length: source.length)) {
            let tag = source.substring(with: match.range), text = tag as NSString
            if tag.lowercased().contains("nomodule") { continue }
            var fields: [String: String] = [:]
            for item in attributes.matches(in: tag, range: NSRange(location: 0, length: text.length)) {
                fields[text.substring(with: item.range(at: 1)).lowercased()] = text.substring(with: item.range(at: 2))
            }
            let isScript = source.substring(with: match.range(at: 1)).lowercased() == "script"
            guard isScript || fields["rel"]?.lowercased() == "stylesheet",
                  let raw = fields[isScript ? "src" : "href"],
                  let url = URL(string: raw, relativeTo: URL(string: SliderSession.pageURL))?.absoluteURL,
                  accepts(url), seen.insert(url).inserted else { continue }
            result.append(Resource(url: url, kind: isScript ? (fields["type"]?.lowercased() == "module" ? "module" : "script") : "style"))
            if result.count == 16 { break }
        }
        return result
    }
    static func preloadHTML(_ resources: [Resource]) -> String {
        func escaped(_ value: String) -> String { value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
        let links = resources.filter { accepts($0.url) && ["script", "module", "style"].contains($0.kind) }.prefix(16).map { resource in
            let kind = resource.kind
            return kind == "module"
                ? "<link rel=\"modulepreload\" href=\"\(escaped(resource.url.absoluteString))\">"
                : "<link rel=\"preload\" as=\"\(kind)\" href=\"\(escaped(resource.url.absoluteString))\">"
        }.joined()
        return "<!doctype html><html><head><link rel=\"preconnect\" href=\"https://hybrid-sapp.chery.cn\"><link rel=\"preconnect\" href=\"https://turing.captcha.qcloud.com\">" + links + "</head><body></body></html>"
    }
}

/// A recycled WebView must commit a fresh document before its messages are accepted.
struct SliderBridgeEpoch {
    let token = UUID().uuidString
    private(set) var isCommitted = false
    mutating func commit() { isCommitted = true }
    mutating func invalidate() { isCommitted = false }
    func accepts(_ token: String) -> Bool { isCommitted && token == self.token }
}

#if canImport(UIKit) && canImport(WebKit)
import UIKit
import WebKit

/// Dedicated to this verifier, shared only for this process; nothing is saved to disk.
@MainActor final class SliderWebResources {
    static let shared = SliderWebResources()
    let dataStore = WKWebsiteDataStore.nonPersistent()
    private var task: Task<Void, Never>?
    private var warmWeb: WKWebView?
    private var lastPrepared: Date?
    private var activeViews = 0
    private var poolInUse = false
    private var cleanupTask: Task<Void, Never>?
    private var releaseTask: Task<Void, Never>?

    func takeWebView() async -> WKWebView? {
        guard !Task.isCancelled else { return nil }
        releaseTask?.cancel(); releaseTask = nil
        activeViews += 1
        if poolInUse || cleanupTask != nil {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
            return WKWebView(frame: .zero, configuration: configuration)
        }
        poolInUse = true
        let web: WKWebView
        if let cached = warmWeb { web = cached; warmWeb = nil }
        else {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = dataStore
            configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
            web = WKWebView(frame: .zero, configuration: configuration)
        }
        web.stopLoading()
        web.navigationDelegate = nil
        web.configuration.userContentController.removeAllUserScripts()
        web.configuration.userContentController.removeScriptMessageHandler(forName: "cherySlider")
        return web
    }
    func recycle(_ web: WKWebView) {
        activeViews = max(0, activeViews - 1)
        web.navigationDelegate = nil
        web.configuration.userContentController.removeAllUserScripts()
        web.configuration.userContentController.removeScriptMessageHandler(forName: "cherySlider")
        web.stopLoading(); web.removeFromSuperview()
        guard web.configuration.websiteDataStore === dataStore else { return }
        poolInUse = false
        // Drop the previous challenge's JavaScript context; only ordinary HTTP resources
        // may survive. Every foreground controller also checks its fresh bridge epoch.
        web.loadHTMLString("<!doctype html><html><body></body></html>", baseURL: URL(string: "https://hybrid-sapp.chery.cn/"))
        warmWeb?.stopLoading(); warmWeb = web
        do {
            cleanupTask = Task { [weak self] in
                guard let self else { return }
                let state = WKWebsiteDataStore.allWebsiteDataTypes().subtracting([WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache])
                await withCheckedContinuation { continuation in
                    dataStore.removeData(ofTypes: state, modifiedSince: .distantPast) { continuation.resume() }
                }
                cleanupTask = nil
            }
        }
        scheduleRelease(web, after: 120)
    }
    private func scheduleRelease(_ web: WKWebView, after seconds: UInt64) {
        releaseTask?.cancel()
        releaseTask = Task { [weak self, weak web] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled, let self, self.warmWeb === web else { return }
            web?.stopLoading(); self.warmWeb = nil
        }
    }
    func prepare() {
        guard UIApplication.shared.applicationState == .active, task == nil, cleanupTask == nil, activeViews == 0,
              lastPrepared.map({ Date().timeIntervalSince($0) >= 600 }) ?? true else { return }
        task = Task { [weak self] in
            guard let self else { return }
            defer { task = nil }
            // Fetch just the static entry document to discover current hashed assets.
            // This URL has no user/session parameters and creates no CAPTCHA ticket.
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpCookieStorage = nil
            configuration.urlCredentialStorage = nil
            configuration.timeoutIntervalForRequest = 12
            let client = URLSession(configuration: configuration)
            defer { client.invalidateAndCancel() }
            var request = URLRequest(url: URL(string: SliderSession.pageURL)!)
            request.timeoutInterval = 12
            guard let (bytes, response) = try? await client.data(for: request),
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url?.host == "hybrid-sapp.chery.cn", bytes.count <= 131_072,
                  let html = String(data: bytes, encoding: .utf8) else { return }
            let resources = SliderResourcePolicy.resources(in: html)
            guard !resources.isEmpty, !Task.isCancelled, activeViews == 0 else { return }
            let web: WKWebView
            if let cached = warmWeb { web = cached }
            else {
                let config = WKWebViewConfiguration()
                config.websiteDataStore = dataStore
                config.preferences.javaScriptCanOpenWindowsAutomatically = false
                web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
            }
            // Only link hints are generated. Vendor scripts are fetched, never executed;
            // no script-message handler is installed on this offscreen view.
            warmWeb?.stopLoading()
            warmWeb = web
            web.loadHTMLString(SliderResourcePolicy.preloadHTML(resources), baseURL: URL(string: "https://hybrid-sapp.chery.cn/"))
            lastPrepared = Date()
            scheduleRelease(web, after: 120)
        }
    }
}
#endif
