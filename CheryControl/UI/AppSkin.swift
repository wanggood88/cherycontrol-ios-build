import SwiftUI

/// 整套界面与座舱 HUD 的配色集合（按浅色 / 深色分别取值）。
struct SkinColors {
    // 通用主题
    let background: Color
    let aurora: Color
    let auroraSecondary: Color
    let accent: Color
    let accentGradientStart: Color
    let accentGradientEnd: Color
    let statusReady: Color
    let statusWarn: Color

    // 座舱 HUD
    let hudBgTop: Color
    let hudBgBottom: Color
    let hudGlowPrimary: Color
    let hudGlowSecondary: Color
    let hudGrid: Color
    let hudAccent: Color
    let hudAccent2: Color
    let hudGood: Color
    let hudWarn: Color
}

private func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
    Color(red: r, green: g, blue: b)
}

/// 配色皮肤：在「我的 → 外观主题 → 配色皮肤」中切换，整套页面与座舱同步换色。
enum AppSkin: String, CaseIterable, Identifiable {
    case classicBlue
    case neonCyan
    case auroraViolet
    case emerald
    case amberGold

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classicBlue: return "经典蓝紫"
        case .neonCyan: return "霓虹青"
        case .auroraViolet: return "星河紫"
        case .emerald: return "翡翠绿"
        case .amberGold: return "流光金"
        }
    }

    var subtitle: String {
        switch self {
        case .classicBlue: return "原版默认"
        case .neonCyan: return "暗黑科技"
        case .auroraViolet: return "梦幻极光"
        case .emerald: return "清新自然"
        case .amberGold: return "低调奢华"
        }
    }

    /// 设置页皮肤卡片预览用的三色渐变。
    var previewColors: [Color] {
        let c = colors(isDark: true)
        return [c.accentGradientStart, c.accentGradientEnd, c.auroraSecondary]
    }

    func colors(isDark: Bool) -> SkinColors {
        switch self {
        case .classicBlue:
            return isDark ? AppSkin.classicBlueDark : AppSkin.classicBlueLight
        case .neonCyan:
            return isDark ? AppSkin.neonCyanDark : AppSkin.neonCyanLight
        case .auroraViolet:
            return isDark ? AppSkin.auroraVioletDark : AppSkin.auroraVioletLight
        case .emerald:
            return isDark ? AppSkin.emeraldDark : AppSkin.emeraldLight
        case .amberGold:
            return isDark ? AppSkin.amberGoldDark : AppSkin.amberGoldLight
        }
    }

    // MARK: - 经典蓝紫（原版）

    private static let classicBlueDark = SkinColors(
        background: rgb(0.031, 0.035, 0.055),
        aurora: rgb(0.36, 0.44, 1.0),
        auroraSecondary: rgb(0.33, 0.86, 0.80),
        accent: rgb(0.36, 0.62, 1.0),
        accentGradientStart: rgb(0.30, 0.56, 1.0),
        accentGradientEnd: rgb(0.52, 0.44, 1.0),
        statusReady: rgb(0.19, 0.85, 0.55),
        statusWarn: rgb(1.0, 0.58, 0.0),
        hudBgTop: rgb(0.020, 0.031, 0.062),
        hudBgBottom: rgb(0.006, 0.009, 0.020),
        hudGlowPrimary: rgb(0.12, 0.74, 1.0),
        hudGlowSecondary: rgb(0.32, 0.30, 1.0),
        hudGrid: rgb(0.24, 0.74, 1.0),
        hudAccent: rgb(0.24, 0.86, 1.0),
        hudAccent2: rgb(0.36, 0.50, 1.0),
        hudGood: rgb(0.20, 0.92, 0.66),
        hudWarn: rgb(1.0, 0.64, 0.18)
    )

    private static let classicBlueLight = SkinColors(
        background: rgb(0.945, 0.953, 0.972),
        aurora: rgb(0.38, 0.50, 1.0),
        auroraSecondary: rgb(0.45, 0.84, 0.82),
        accent: rgb(0.02, 0.42, 0.96),
        accentGradientStart: rgb(0.0, 0.44, 0.98),
        accentGradientEnd: rgb(0.32, 0.36, 0.98),
        statusReady: rgb(0.0, 0.68, 0.42),
        statusWarn: rgb(0.93, 0.47, 0.02),
        hudBgTop: rgb(0.947, 0.965, 0.992),
        hudBgBottom: rgb(0.878, 0.910, 0.962),
        hudGlowPrimary: rgb(0.18, 0.56, 1.0),
        hudGlowSecondary: rgb(0.32, 0.42, 0.96),
        hudGrid: rgb(0.08, 0.30, 0.62),
        hudAccent: rgb(0.0, 0.42, 0.96),
        hudAccent2: rgb(0.18, 0.56, 1.0),
        hudGood: rgb(0.0, 0.62, 0.42),
        hudWarn: rgb(0.93, 0.47, 0.02)
    )

    // MARK: - 霓虹青

    private static let neonCyanDark = SkinColors(
        background: rgb(0.016, 0.024, 0.047),
        aurora: rgb(0.0, 0.74, 0.96),
        auroraSecondary: rgb(0.10, 0.40, 1.0),
        accent: rgb(0.10, 0.88, 1.0),
        accentGradientStart: rgb(0.06, 0.92, 1.0),
        accentGradientEnd: rgb(0.10, 0.52, 1.0),
        statusReady: rgb(0.18, 0.93, 0.70),
        statusWarn: rgb(1.0, 0.62, 0.16),
        hudBgTop: rgb(0.012, 0.024, 0.050),
        hudBgBottom: rgb(0.004, 0.008, 0.018),
        hudGlowPrimary: rgb(0.04, 0.78, 1.0),
        hudGlowSecondary: rgb(0.08, 0.42, 0.98),
        hudGrid: rgb(0.16, 0.78, 1.0),
        hudAccent: rgb(0.10, 0.90, 1.0),
        hudAccent2: rgb(0.10, 0.52, 1.0),
        hudGood: rgb(0.20, 0.94, 0.68),
        hudWarn: rgb(1.0, 0.64, 0.18)
    )

    private static let neonCyanLight = SkinColors(
        background: rgb(0.925, 0.945, 0.968),
        aurora: rgb(0.16, 0.66, 0.92),
        auroraSecondary: rgb(0.30, 0.52, 0.96),
        accent: rgb(0.0, 0.56, 0.90),
        accentGradientStart: rgb(0.0, 0.62, 0.98),
        accentGradientEnd: rgb(0.12, 0.40, 0.96),
        statusReady: rgb(0.0, 0.68, 0.42),
        statusWarn: rgb(0.93, 0.47, 0.02),
        hudBgTop: rgb(0.925, 0.960, 0.992),
        hudBgBottom: rgb(0.845, 0.915, 0.972),
        hudGlowPrimary: rgb(0.10, 0.72, 0.95),
        hudGlowSecondary: rgb(0.20, 0.52, 0.98),
        hudGrid: rgb(0.05, 0.42, 0.60),
        hudAccent: rgb(0.0, 0.56, 0.90),
        hudAccent2: rgb(0.10, 0.45, 0.95),
        hudGood: rgb(0.0, 0.62, 0.42),
        hudWarn: rgb(0.93, 0.47, 0.02)
    )

    // MARK: - 星河紫

    private static let auroraVioletDark = SkinColors(
        background: rgb(0.031, 0.024, 0.063),
        aurora: rgb(0.62, 0.40, 1.0),
        auroraSecondary: rgb(0.95, 0.42, 0.85),
        accent: rgb(0.72, 0.52, 1.0),
        accentGradientStart: rgb(0.56, 0.42, 1.0),
        accentGradientEnd: rgb(0.96, 0.44, 0.84),
        statusReady: rgb(0.20, 0.88, 0.66),
        statusWarn: rgb(1.0, 0.62, 0.22),
        hudBgTop: rgb(0.030, 0.018, 0.070),
        hudBgBottom: rgb(0.008, 0.004, 0.022),
        hudGlowPrimary: rgb(0.62, 0.36, 1.0),
        hudGlowSecondary: rgb(0.30, 0.32, 1.0),
        hudGrid: rgb(0.66, 0.48, 1.0),
        hudAccent: rgb(0.74, 0.56, 1.0),
        hudAccent2: rgb(0.98, 0.46, 0.86),
        hudGood: rgb(0.22, 0.92, 0.70),
        hudWarn: rgb(1.0, 0.66, 0.20)
    )

    private static let auroraVioletLight = SkinColors(
        background: rgb(0.955, 0.945, 0.985),
        aurora: rgb(0.58, 0.42, 1.0),
        auroraSecondary: rgb(0.94, 0.55, 0.86),
        accent: rgb(0.46, 0.26, 0.94),
        accentGradientStart: rgb(0.50, 0.28, 0.96),
        accentGradientEnd: rgb(0.92, 0.34, 0.72),
        statusReady: rgb(0.0, 0.62, 0.44),
        statusWarn: rgb(0.93, 0.47, 0.02),
        hudBgTop: rgb(0.960, 0.950, 0.995),
        hudBgBottom: rgb(0.900, 0.880, 0.970),
        hudGlowPrimary: rgb(0.55, 0.40, 1.0),
        hudGlowSecondary: rgb(0.92, 0.48, 0.80),
        hudGrid: rgb(0.30, 0.20, 0.62),
        hudAccent: rgb(0.46, 0.26, 0.94),
        hudAccent2: rgb(0.88, 0.34, 0.72),
        hudGood: rgb(0.0, 0.62, 0.44),
        hudWarn: rgb(0.93, 0.47, 0.02)
    )

    // MARK: - 翡翠绿

    private static let emeraldDark = SkinColors(
        background: rgb(0.016, 0.039, 0.035),
        aurora: rgb(0.14, 0.86, 0.62),
        auroraSecondary: rgb(0.12, 0.62, 0.90),
        accent: rgb(0.22, 0.90, 0.66),
        accentGradientStart: rgb(0.16, 0.90, 0.68),
        accentGradientEnd: rgb(0.10, 0.62, 0.86),
        statusReady: rgb(0.24, 0.92, 0.58),
        statusWarn: rgb(1.0, 0.66, 0.20),
        hudBgTop: rgb(0.010, 0.040, 0.036),
        hudBgBottom: rgb(0.003, 0.012, 0.012),
        hudGlowPrimary: rgb(0.10, 0.86, 0.62),
        hudGlowSecondary: rgb(0.08, 0.60, 0.88),
        hudGrid: rgb(0.16, 0.82, 0.62),
        hudAccent: rgb(0.20, 0.92, 0.68),
        hudAccent2: rgb(0.10, 0.62, 0.90),
        hudGood: rgb(0.24, 0.94, 0.60),
        hudWarn: rgb(1.0, 0.66, 0.20)
    )

    private static let emeraldLight = SkinColors(
        background: rgb(0.937, 0.975, 0.961),
        aurora: rgb(0.16, 0.76, 0.58),
        auroraSecondary: rgb(0.20, 0.62, 0.88),
        accent: rgb(0.0, 0.56, 0.40),
        accentGradientStart: rgb(0.0, 0.62, 0.44),
        accentGradientEnd: rgb(0.08, 0.50, 0.78),
        statusReady: rgb(0.0, 0.64, 0.42),
        statusWarn: rgb(0.93, 0.47, 0.02),
        hudBgTop: rgb(0.945, 0.990, 0.975),
        hudBgBottom: rgb(0.860, 0.940, 0.920),
        hudGlowPrimary: rgb(0.15, 0.78, 0.60),
        hudGlowSecondary: rgb(0.18, 0.62, 0.90),
        hudGrid: rgb(0.05, 0.36, 0.30),
        hudAccent: rgb(0.0, 0.56, 0.40),
        hudAccent2: rgb(0.06, 0.48, 0.78),
        hudGood: rgb(0.0, 0.64, 0.42),
        hudWarn: rgb(0.93, 0.47, 0.02)
    )

    // MARK: - 流光金

    private static let amberGoldDark = SkinColors(
        background: rgb(0.035, 0.027, 0.016),
        aurora: rgb(1.0, 0.68, 0.26),
        auroraSecondary: rgb(1.0, 0.42, 0.34),
        accent: rgb(1.0, 0.74, 0.34),
        accentGradientStart: rgb(1.0, 0.78, 0.38),
        accentGradientEnd: rgb(1.0, 0.50, 0.24),
        statusReady: rgb(0.30, 0.90, 0.58),
        statusWarn: rgb(1.0, 0.58, 0.18),
        hudBgTop: rgb(0.040, 0.028, 0.014),
        hudBgBottom: rgb(0.012, 0.008, 0.004),
        hudGlowPrimary: rgb(1.0, 0.70, 0.28),
        hudGlowSecondary: rgb(1.0, 0.42, 0.30),
        hudGrid: rgb(1.0, 0.72, 0.34),
        hudAccent: rgb(1.0, 0.76, 0.36),
        hudAccent2: rgb(1.0, 0.50, 0.26),
        hudGood: rgb(0.28, 0.92, 0.62),
        hudWarn: rgb(1.0, 0.58, 0.20)
    )

    private static let amberGoldLight = SkinColors(
        background: rgb(0.980, 0.961, 0.929),
        aurora: rgb(1.0, 0.66, 0.26),
        auroraSecondary: rgb(0.98, 0.48, 0.36),
        accent: rgb(0.76, 0.44, 0.02),
        accentGradientStart: rgb(0.86, 0.52, 0.04),
        accentGradientEnd: rgb(0.90, 0.36, 0.14),
        statusReady: rgb(0.0, 0.62, 0.42),
        statusWarn: rgb(0.93, 0.47, 0.02),
        hudBgTop: rgb(1.0, 0.985, 0.957),
        hudBgBottom: rgb(0.945, 0.902, 0.827),
        hudGlowPrimary: rgb(1.0, 0.72, 0.32),
        hudGlowSecondary: rgb(0.98, 0.50, 0.34),
        hudGrid: rgb(0.42, 0.26, 0.04),
        hudAccent: rgb(0.78, 0.46, 0.04),
        hudAccent2: rgb(0.92, 0.38, 0.14),
        hudGood: rgb(0.0, 0.62, 0.42),
        hudWarn: rgb(0.93, 0.47, 0.02)
    )
}

/// 当前皮肤（UserDefaults 持久化）。切换后整套页面与座舱重新取色。
final class SkinStore: ObservableObject {
    static let shared = SkinStore()
    static let key = "chery.appSkin"

    @Published var current: AppSkin {
        didSet { UserDefaults.standard.set(current.rawValue, forKey: Self.key) }
    }

    private init() {
        let raw = UserDefaults.standard.string(forKey: Self.key) ?? ""
        current = AppSkin(rawValue: raw) ?? .classicBlue
    }
}
