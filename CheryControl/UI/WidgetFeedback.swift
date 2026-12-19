#if !WIDGETS_DISABLED
import UserNotifications

/// Local results only: does not require push entitlement, App Groups or a server.
final class WidgetFeedback: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = WidgetFeedback()
    private let center = UNUserNotificationCenter.current()
    private override init() { super.init() }
    func configure() { center.delegate = self }
    func authorizationText() async -> String {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized: return settings.alertSetting == .enabled ? "已允许" : "已允许，横幅未开启"
        case .provisional, .ephemeral: return "静默通知，请在系统设置开启横幅"
        case .denied: return "未允许，请在系统设置开启"
        case .notDetermined: return "尚未开启"
        @unknown default: return "请检查系统通知设置"
        }
    }
    func requestAuthorization() async throws {
        _ = try await center.requestAuthorization(options: [.alert, .sound])
    }
    func send(title: String, message: String, vin: String) async {
        let settings = await center.notificationSettings()
        guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else {
            DiagnosticLog.shared.record("widget.feedback.unavailable", ["authorization": settings.authorizationStatus.rawValue])
            return
        }
        let content = UNMutableNotificationContent()
        content.title = String(title.prefix(60))
        content.subtitle = "车辆尾号 " + String(vin.suffix(4))
        content.body = String(message.prefix(500))
        content.sound = .default
        content.threadIdentifier = "widget-result-" + String(vin.suffix(4))
        // Each phase has its own identifier; accepted is never relabeled as success.
        let request = UNNotificationRequest(identifier: "widget-" + UUID().uuidString, content: content, trigger: nil)
        do {
            try await center.add(request)
            DiagnosticLog.shared.record("widget.feedback.scheduled", ["title": title, "vin": vin])
        } catch {
            DiagnosticLog.shared.record("widget.feedback.error", ["error": error.localizedDescription])
        }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}

#endif
