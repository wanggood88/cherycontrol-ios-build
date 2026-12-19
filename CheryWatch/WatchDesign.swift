import SwiftUI

enum WatchDesign {
    static let mint = Color(red: 0.48, green: 0.84, blue: 0.98)       // Precision Ice-Blue (matches iOS Studio theme)
    static let ready = Color(red: 0.24, green: 0.85, blue: 0.58)      // Muted Emerald
    static let background = Color(red: 0.06, green: 0.07, blue: 0.08) // Deep Studio Obsidian
    static let surface = Color(red: 0.16, green: 0.17, blue: 0.19)    // Elevated Charcoal
    static let secondary = Color(white: 0.65)
    static let amber = Color(red: 0.96, green: 0.65, blue: 0.24)
    static let red = Color(red: 1, green: 0.48, blue: 0.45)
    static let border = LinearGradient(
        colors: [Color.white.opacity(0.18), Color.white.opacity(0.04)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

struct WatchPressStyle: ButtonStyle {
    var filled = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(filled ? Color.black : Color.white)
            .background(filled ? WatchDesign.mint : WatchDesign.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(filled ? AnyShapeStyle(Color.clear) : AnyShapeStyle(WatchDesign.border), lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.68 : 1)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
    }
}

struct WatchPrimaryButton: View {
    var title: String
    var icon: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }.font(.system(.body, design: .rounded).weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(WatchPressStyle(filled: true))
    }
}

enum WatchFeedbackKind: Equatable {
    case sending, pending, success, failure, offline, connected, setup
    var title: String {
        switch self {
        case .sending: return "正在发送"
        case .pending: return "结果待确认"
        case .success: return "操作成功"
        case .failure: return "操作未完成"
        case .offline: return "手机暂未连接"
        case .connected: return "手机已连接"
        case .setup: return "请先在手机登录"
        }
    }
    var icon: String {
        switch self {
        case .sending: return "arrow.up"
        case .pending: return "clock"
        case .success: return "checkmark"
        case .failure: return "exclamationmark"
        case .offline: return "iphone.slash"
        case .connected: return "checkmark"
        case .setup: return "iphone"
        }
    }
    var color: Color {
        switch self {
        case .sending, .success, .connected: return WatchDesign.mint
        case .pending: return WatchDesign.amber
        case .failure: return WatchDesign.red
        case .offline, .setup: return WatchDesign.secondary
        }
    }
}
struct WatchFeedback {
    var kind: WatchFeedbackKind
    var message: String
    var action: String
    var suffix: String
}

private struct WatchScaledFont: ViewModifier {
    @ScaledMetric(relativeTo: .body) var size: CGFloat = 13
    init(size: CGFloat, weight: Font.Weight, design: Font.Design) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
        self.weight = weight; self.design = design
    }
    var weight: Font.Weight
    var design: Font.Design
    func body(content: Content) -> some View { content.font(.system(size: size, weight: weight, design: design)) }
}
extension View {
    func watchFont(_ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> some View {
        modifier(WatchScaledFont(size: size, weight: weight, design: design))
    }
}

struct WatchPreviewTextSize: ViewModifier {
    func body(content: Content) -> some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--watch-preview"), ProcessInfo.processInfo.arguments.contains("--watch-preview-large-text") {
            content.dynamicTypeSize(.accessibility1)
        } else { content }
        #else
        content
        #endif
    }
}
