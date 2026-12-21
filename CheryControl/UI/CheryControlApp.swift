import SwiftUI
import AppIntents
import UIKit

@main struct CheryControlApp: App {
    @UIApplicationDelegateAdaptor(CheryApplicationDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared
    @StateObject private var updates = AppUpdateService()
    @StateObject private var theme = AppThemeStore()
    @AppStorage("chery.colorScheme") private var colorSchemeMode = "system"

    init() {
        Self.configureAppearance()
        #if !WIDGETS_DISABLED
        WidgetFeedback.shared.configure()
        #endif
        // 崩殂取证从启动第一秒就挂上。
        //
        // 以前是在「加载并初始化 SDK」里面才挂，结果崩溃发生在更早的路径上时
        // 什么都不留，只能靠猜。信号 + 异常两个钩子都写 ingeek-probe.log，
        // 界面「崩溃取证」里能直接看，导出蓝牙钥匙记录时也会附在末尾。
        #if BLUETOOTH_KEYS_ENABLED
        IngeekVendorBridge.installCrashGuard()
        #endif
        // 每个会话记一条启动记录：用户来反馈时，至少能知道日志是哪一版、什么时候的。
        DiagnosticLog.shared.record("app.launch", [
            "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown",
            "build": Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown",
        ])
    }

    /// iOS 26 风格玻璃导航栏：超薄材质背景 + 大号粗体标题。
    private static func configureAppearance() {
        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        nav.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterial)
        nav.backgroundColor = .clear
        nav.shadowColor = .clear
        nav.titleTextAttributes = [.foregroundColor: UIColor.label]
        nav.largeTitleTextAttributes = [
            .foregroundColor: UIColor.label,
            .font: UIFont.systemFont(ofSize: 34, weight: .heavy),
        ]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav

        let tab = UITabBarAppearance()
        tab.configureWithTransparentBackground()
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
    }

    private var preferredScheme: ColorScheme? {
        switch colorSchemeMode {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    private func applyWindowAppearance(_ mode: String) {
        let style: UIUserInterfaceStyle = mode == "light" ? .light : mode == "dark" ? .dark : .unspecified
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.overrideUserInterfaceStyle = style
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .environmentObject(updates)
                .environmentObject(theme)
                .environment(\.appAccent, theme.color)
                .preferredColorScheme(preferredScheme)
                .onAppear { applyWindowAppearance(colorSchemeMode) }
                .onChange(of: colorSchemeMode) { _, next in applyWindowAppearance(next) }
                .task {
                    WatchPhoneBridge.shared.publish(model: model)
                    CheryAppShortcuts.updateAppShortcutParameters()
                    // 只读审计一次，落盘到 Documents/keychain-audit.txt。
                    // 目的是不依赖界面：装好后直接开一次 App 就有结果可捞。
                    await Task.detached(priority: .utility) {
                        _ = KeychainAudit.writeToDisk()
                    }.value
                }
        }
    }
}
