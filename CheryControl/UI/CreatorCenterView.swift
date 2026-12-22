import Combine
import SwiftUI
import WebKit

enum CreatorCenterPhase: Equatable {
    case loading
    case ready
    case failed(String)
}

/// 持有 WKWebView 引用，供页面返回与重试按钮使用。
final class CreatorWebSession: ObservableObject {
    weak var webView: WKWebView?
}

/// 创作者中心：内嵌奇瑞汽车 App 官方 H5 页面（hybrid-sapp.chery.cn）。
/// 页面自行请求官方接口；原生侧只通过桥提供当前账号的 access_token，
/// 并拦截分享、选图、跳转原生页等奇控未实现的能力，避免页面一直等待。
struct CreatorCenterView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var session = CreatorWebSession()
    @State private var phase: CreatorCenterPhase = .loading
    @State private var notice: String?
    @State private var noticeTask: Task<Void, Never>?

    private static let entryURL = URL(string: "https://hybrid-sapp.chery.cn/package-mine/pages/creator-center/index")!

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        ZStack {
            Color(.systemBackground).ignoresSafeArea()

            CreatorWebView(
                session: session,
                entryURL: Self.entryURL,
                tokenProvider: { try await model.creatorCenterAccessToken() },
                onPhase: { next in
                    if Thread.isMainThread { phase = next } else { DispatchQueue.main.async { phase = next } }
                },
                onNotice: { text in
                    if Thread.isMainThread { showNotice(text) } else { DispatchQueue.main.async { showNotice(text) } }
                },
                onBack: {
                    if Thread.isMainThread { goBack() } else { DispatchQueue.main.async { goBack() } }
                }
            )
            .ignoresSafeArea(.container, edges: .bottom)

            switch phase {
            case .loading:
                loadingOverlay(theme: theme)
            case .failed(let message):
                failedOverlay(message, theme: theme)
            case .ready:
                EmptyView()
            }
        }
        .overlay(alignment: .topLeading) {
            backButton
        }
        .overlay(alignment: .bottom) {
            if let notice {
                Text(notice)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.78), in: Capsule())
                    .padding(.horizontal, 24)
                    .padding(.bottom, 26)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onDisappear {
            noticeTask?.cancel()
            session.webView?.stopLoading()
        }
    }

    private var backButton: some View {
        Button {
            goBack()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.primary)
                .frame(width: 36, height: 36)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6))
                .shadow(color: Color.black.opacity(0.10), radius: 6, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .padding(.leading, 12)
        .padding(.top, 4)
        .accessibilityLabel("返回")
    }

    private func loadingOverlay(theme: StudioTheme) -> some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
                .tint(theme.accent)
            Text("正在打开创作者中心…")
                .font(.footnote.weight(.medium))
                .foregroundStyle(theme.secondaryText)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .glassCard(theme, radius: 24)
    }

    private func failedOverlay(_ message: String, theme: StudioTheme) -> some View {
        VStack(spacing: 12) {
            GlassIconTile(icon: "wifi.exclamationmark", tint: theme.statusWarn, theme: theme, size: 48)
            Text("创作者中心暂时打不开")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.primaryText)
            Text(message)
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("重新加载") {
                    phase = .loading
                    session.webView?.load(URLRequest(url: Self.entryURL))
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accent)
                Button("返回") {
                    dismiss()
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 24)
        .frame(maxWidth: 330)
        .glassCard(theme, radius: 26)
    }

    private func goBack() {
        if let webView = session.webView, webView.canGoBack {
            webView.goBack()
        } else {
            dismiss()
        }
    }

    private func showNotice(_ text: String) {
        noticeTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { notice = text }
        noticeTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.2)) { notice = nil }
        }
    }
}

private struct CreatorWebView: UIViewRepresentable {
    let session: CreatorWebSession
    let entryURL: URL
    let tokenProvider: @MainActor () async throws -> String
    let onPhase: (CreatorCenterPhase) -> Void
    let onNotice: (String) -> Void
    let onBack: () -> Void

    /// 注入到页面最前面的原生桥：官方 H5 的 $flutter 桥在没有 flutter_inappwebview 时
    /// 会退回调用 window.spBridge.postMessage(JSON字符串)，这里转发给 WKWebView。
    static let bridgeScript = """
    (function () {
      if (window.spBridge && window.spBridge.__cheryNative) { return; }
      var forward = function (raw) {
        try {
          var payload = typeof raw === 'string' ? raw : JSON.stringify(raw);
          window.webkit.messageHandlers.cheryCreatorBridge.postMessage(payload);
        } catch (e) {}
      };
      window.spBridge = { __cheryNative: true, postMessage: forward };
    })();
    """

    func makeCoordinator() -> Coordinator {
        Coordinator(
            entryURL: entryURL,
            tokenProvider: tokenProvider,
            onPhase: onPhase,
            onNotice: onNotice,
            onBack: onBack
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // 不在磁盘保留网页数据与令牌缓存。
        config.websiteDataStore = .nonPersistent()
        // 官方 H5 依据 UA 是否匹配 /ios|android/ 决定向原生桥要 access_token，必须带 ios。
        config.applicationNameForUserAgent = "ios"
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(
            source: Self.bridgeScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))
        controller.add(context.coordinator, name: Coordinator.messageName)
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        session.webView = webView
        context.coordinator.webView = webView
        webView.load(URLRequest(url: entryURL))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.tokenProvider = tokenProvider
        context.coordinator.onPhase = onPhase
        context.coordinator.onNotice = onNotice
        context.coordinator.onBack = onBack
    }
}

private final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    static let messageName = "cheryCreatorBridge"

    weak var webView: WKWebView?
    var tokenProvider: @MainActor () async throws -> String
    var onPhase: (CreatorCenterPhase) -> Void
    var onNotice: (String) -> Void
    var onBack: () -> Void
    private let entryURL: URL

    init(
        entryURL: URL,
        tokenProvider: @escaping @MainActor () async throws -> String,
        onPhase: @escaping (CreatorCenterPhase) -> Void,
        onNotice: @escaping (String) -> Void,
        onBack: @escaping () -> Void
    ) {
        self.entryURL = entryURL
        self.tokenProvider = tokenProvider
        self.onPhase = onPhase
        self.onNotice = onNotice
        self.onBack = onBack
    }

    // MARK: - H5 原生桥

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.messageName else { return }
        let text: String
        if let raw = message.body as? String {
            text = raw
        } else if let data = try? JSONSerialization.data(withJSONObject: message.body),
                  let raw = String(data: data, encoding: .utf8) {
            text = raw
        } else {
            return
        }
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let method = object["method"] as? String ?? ""
        let payload = object["data"] as? [String: Any] ?? [:]
        let success = object["success"] as? String ?? ""
        let failure = object["error"] as? String ?? ""
        Task { @MainActor in
            await handle(method: method, payload: payload, success: success, failure: failure)
        }
    }

    @MainActor
    private func handle(method: String, payload: [String: Any], success: String, failure: String) async {
        switch method {
        case "getToken":
            do {
                let token = try await tokenProvider()
                if token.isEmpty {
                    let text = "未取得账号登录凭证，请返回后重试。"
                    reply(failure, ["message": text])
                    onPhase(.failed(text))
                } else {
                    reply(success, ["token": token])
                }
            } catch {
                let text = (error as? VehicleShortcutError)?.message
                    ?? (error as? LocalizedError)?.errorDescription
                    ?? error.localizedDescription
                reply(failure, ["message": text])
                onPhase(.failed(text))
            }
        case "router":
            let route = payload["routeName"] as? String ?? ""
            if route == "LoginPage" {
                onNotice("登录状态已过期，请返回后重新登录奇控账号。")
            } else if !route.isEmpty {
                onNotice("「\(Self.routeTitle(route))」暂未接入，请在奇瑞汽车 App 中查看。")
            }
        case "navigationBack", "navigationClose":
            if let webView, webView.canGoBack {
                webView.goBack()
            } else {
                onBack()
            }
        default:
            // 分享、保存图片、选图上传等依赖奇瑞汽车 App 原生能力的操作：
            // 通过失败回调明确拒绝，避免页面 Promise 一直挂起。
            if !failure.isEmpty {
                reply(failure, ["message": "该操作需在奇瑞汽车 App 中完成。"])
            }
        }
    }

    @MainActor
    private func reply(_ functionName: String, _ payload: [String: Any]) {
        guard let webView, !functionName.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        let name = Self.jsString(functionName)
        let script = "if (typeof window[\(name)] === 'function') { window[\(name)](\(json)); }"
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    private static func jsString(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let text = String(data: data, encoding: .utf8), text.count >= 2 else { return "\"\"" }
        return String(text.dropFirst().dropLast())
    }

    private static func routeTitle(_ route: String) -> String {
        switch route {
        case "PersonCenterPage": return "个人主页"
        case "PostDetailPage": return "内容详情"
        case "MaterialCenterListPage": return "素材中心"
        case "NewMyActivityPage": return "我的活动"
        case "AddressDetailPage": return "地址管理"
        case "LoginPage": return "登录"
        default: return route
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""
        if ["http", "https", "about", "data", "blob"].contains(scheme) {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        } else {
            if UIApplication.shared.canOpenURL(url) { UIApplication.shared.open(url) }
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onPhase(.ready)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleNavigationFailure(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleNavigationFailure(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    private func handleNavigationFailure(_ error: Error) {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        onPhase(.failed("无法打开页面：\(error.localizedDescription)"))
    }

    // MARK: - WKUIDelegate

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        guard let host = Self.topViewController() else {
            completionHandler()
            return
        }
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
        host.present(alert, animated: true)
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        var top = windows.first(where: { $0.isKeyWindow })?.rootViewController ?? windows.first?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
