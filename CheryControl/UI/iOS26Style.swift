import SwiftUI

// MARK: - iOS 26 风格视觉基础（Liquid Glass 兼容实现，部署目标 iOS 17+）

/// 三标签页标识，供自定义悬浮玻璃标签栏使用。
enum AppTab: String, CaseIterable, Identifiable {
    case garage
    case vehicle
    case profile

    var id: String { rawValue }
    var title: String {
        switch self {
        case .garage: return "爱车"
        case .vehicle: return "车辆"
        case .profile: return "我的"
        }
    }
    var icon: String {
        switch self {
        case .garage: return "car.fill"
        case .vehicle: return "square.grid.2x2.fill"
        case .profile: return "person.fill"
        }
    }
}

/// 全屏柔和极光背景：让前景玻璃材质有可折射的内容。
struct StudioBackdrop: View {
    let theme: StudioTheme

    var body: some View {
        ZStack {
            theme.background
            Circle()
                .fill(theme.accent.opacity(theme.isDark ? 0.24 : 0.16))
                .frame(width: 340, height: 340)
                .blur(radius: 90)
                .offset(x: -120, y: -280)
            Circle()
                .fill(theme.auroraSecondary.opacity(theme.isDark ? 0.14 : 0.22))
                .frame(width: 300, height: 300)
                .blur(radius: 95)
                .offset(x: 130, y: -90)
            Circle()
                .fill(theme.aurora.opacity(theme.isDark ? 0.12 : 0.10))
                .frame(width: 320, height: 320)
                .blur(radius: 100)
                .offset(x: 30, y: 300)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// 玻璃卡片背景：超薄材质 + 顶部高光 + 轻微色调。
struct GlassCardBackground: View {
    let theme: StudioTheme
    var radius: CGFloat = 26
    var tint: Color?

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay(tintOverlay)
            .overlay(highlightOverlay)
    }

    private var tintOverlay: some View {
        let color = tint ?? theme.accent
        return RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(color.opacity(tint == nil ? (theme.isDark ? 0.03 : 0.01) : (theme.isDark ? 0.16 : 0.09)))
    }

    private var highlightOverlay: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(theme.isDark ? 0.10 : 0.46),
                        Color.white.opacity(0.0),
                        Color.white.opacity(theme.isDark ? 0.02 : 0.10),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
    }
}

struct GlassCardModifier: ViewModifier {
    let theme: StudioTheme
    var radius: CGFloat = 26
    var tint: Color?

    func body(content: Content) -> some View {
        content
            .background(GlassCardBackground(theme: theme, radius: radius, tint: tint))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(theme.glassBorder, lineWidth: 1)
            )
            .shadow(color: theme.glassShadow, radius: 18, x: 0, y: 10)
    }
}

/// 胶囊形玻璃背景。
struct GlassPillBackground: View {
    let theme: StudioTheme

    var body: some View {
        Capsule(style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay(Capsule(style: .continuous).fill(Color.white.opacity(theme.isDark ? 0.05 : 0.26)))
            .overlay(
                Capsule(style: .continuous).fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(theme.isDark ? 0.13 : 0.52),
                            Color.white.opacity(0.0),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            )
    }
}

extension View {
    /// 统一玻璃卡片。
    func glassCard(_ theme: StudioTheme, radius: CGFloat = 26, tint: Color? = nil) -> some View {
        modifier(GlassCardModifier(theme: theme, radius: radius, tint: tint))
    }

    /// 统一玻璃胶囊（用于按钮、标签、胶囊容器）。
    func glassPill(_ theme: StudioTheme) -> some View {
        background(GlassPillBackground(theme: theme))
            .overlay(Capsule(style: .continuous).strokeBorder(theme.glassBorder, lineWidth: 1))
            .shadow(color: theme.glassShadow, radius: 10, x: 0, y: 5)
    }

    /// iOS 风格按压缩放。
    func pressScale() -> some View {
        buttonStyle(StudioPressStyle())
    }
}

struct StudioPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

/// 渐变圆角图标块（iOS 26 设置/控制卡片常见样式）。
struct GlassIconTile: View {
    let icon: String
    let tint: Color
    let theme: StudioTheme
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.96), tint.opacity(0.62)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
                    .strokeBorder(Color.white.opacity(theme.isDark ? 0.28 : 0.5), lineWidth: 0.8)
            )
            .shadow(color: tint.opacity(theme.isDark ? 0.38 : 0.26), radius: 7, x: 0, y: 4)
    }
}

/// 分组标题。
struct StudioSectionHeader: View {
    let title: String
    let theme: StudioTheme
    var subtitle: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(theme.primaryText)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
    }
}

/// 主操作渐变胶囊按钮。
struct StudioPrimaryButton: View {
    let title: String
    var icon: String?
    let theme: StudioTheme
    var isLoading: Bool = false
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView().tint(.white)
                } else if let icon {
                    Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
                Capsule(style: .continuous)
                    .fill(theme.accentGradient)
                    .opacity(enabled ? 1 : 0.45)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.white.opacity(0.3), lineWidth: 0.8)
            )
            .shadow(color: theme.accent.opacity(enabled ? 0.38 : 0), radius: 16, x: 0, y: 8)
        }
        .disabled(!enabled || isLoading)
        .buttonStyle(StudioPressStyle())
    }
}

/// 底部悬浮玻璃标签栏（模拟 iOS 26 Liquid Glass Tab Bar）。
struct StudioFloatingTabBar: View {
    @Binding var selection: AppTab
    let theme: StudioTheme

    var body: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases) { tab in
                tabButton(tab)
            }
        }
        .padding(5)
        .background(GlassPillBackground(theme: theme))
        .overlay(Capsule(style: .continuous).strokeBorder(theme.glassBorder, lineWidth: 1))
        .shadow(color: theme.glassShadow, radius: 22, x: 0, y: 10)
        .padding(.horizontal, 34)
        .padding(.bottom, 2)
    }

    private func tabButton(_ tab: AppTab) -> some View {
        let active = selection == tab
        return Button {
            if selection != tab {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                withAnimation(.snappy(duration: 0.28)) { selection = tab }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: tab.icon)
                    .font(.system(size: 15, weight: .semibold))
                if active {
                    Text(tab.title)
                        .font(.system(size: 13, weight: .semibold))
                        .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .leading)))
                }
            }
            .foregroundStyle(active ? Color.white : theme.secondaryText)
            .padding(.horizontal, active ? 15 : 13)
            .frame(height: 44)
            .background {
                if active {
                    Capsule(style: .continuous)
                        .fill(theme.accentGradient)
                        .shadow(color: theme.accent.opacity(0.42), radius: 10, x: 0, y: 4)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(active ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }
}
