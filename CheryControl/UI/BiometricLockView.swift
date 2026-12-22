import SwiftUI

/// 已开启面容登录时的启动 / 回前台锁屏。验证成功后进入主界面。
struct BiometricLockView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var hasPrompted = false

    private var biometryIcon: String {
        model.biometricName == "触控 ID" ? "touchid" : "faceid"
    }

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        ZStack {
            StudioBackdrop(theme: theme)
            VStack(spacing: 16) {
                Spacer()

                ZStack {
                    Circle()
                        .fill(theme.accent.opacity(0.16))
                        .frame(width: 104, height: 104)
                    Circle()
                        .strokeBorder(theme.accent.opacity(0.45), lineWidth: 1.2)
                        .frame(width: 104, height: 104)
                    Image(systemName: biometryIcon)
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(theme.accent)
                }

                VStack(spacing: 6) {
                    Text("\(model.biometricName)登录")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Text("验证身份后进入奇控")
                        .font(.subheadline)
                        .foregroundStyle(theme.secondaryText)
                    Text("已登录账号 · \(model.provider.title)")
                        .font(.caption)
                        .foregroundStyle(theme.tertiaryText)
                }

                if let message = model.biometricError {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                        .fixedSize(horizontal: false, vertical: true)
                }

                StudioPrimaryButton(
                    title: model.biometricBusy ? "正在验证…" : "使用\(model.biometricName)解锁",
                    icon: model.biometricBusy ? nil : biometryIcon,
                    theme: theme,
                    isLoading: model.biometricBusy,
                    enabled: !model.biometricBusy
                ) {
                    Task { await model.unlockWithBiometrics() }
                }
                .accessibilityIdentifier("biometricUnlockButton")

                Button("退出登录，改用密码 / 验证码登录") {
                    model.logout()
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(theme.secondaryText)
                .disabled(model.isBusy)

                Spacer()
            }
            .padding(.horizontal, 24)
        }
        .task {
            guard !hasPrompted else { return }
            hasPrompted = true
            await model.unlockWithBiometrics()
        }
    }
}
