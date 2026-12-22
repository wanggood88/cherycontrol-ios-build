import SwiftUI

/// 开启面容 ID 登录时确认当前账号密码。密码只保存在本机钥匙串，
/// 用于账号被顶下线或退出后，在登录页经面容验证再执行密码登录。
struct BiometricSetupSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var password = ""

    private var biometryIcon: String {
        model.biometricName == "触控 ID" ? "touchid" : "faceid"
    }

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        ZStack {
            StudioBackdrop(theme: theme)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(theme.accent.opacity(0.16))
                                .frame(width: 50, height: 50)
                            Image(systemName: biometryIcon)
                                .font(.system(size: 23, weight: .semibold))
                                .foregroundStyle(theme.accent)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("开启\(model.biometricName)登录")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(theme.primaryText)
                            if let phone = model.biometricSetupPhone {
                                Text("当前账号 \(BiometricCredential.masked(phone))")
                                    .font(.caption)
                                    .foregroundStyle(theme.secondaryText)
                            }
                        }
                    }

                    Text("请输入当前账号密码以确认身份。密码会随面容登录凭据保存在本机钥匙串，仅用于账号在其他设备登录把本机顶下线或退出登录后，在登录页经\(model.biometricName)验证后自动重新登录。")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        Image(systemName: "lock")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                        SecureField("当前账号密码", text: $password)
                            .textContentType(.password)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(theme.primaryText)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .glassCard(theme, radius: 18)

                    if let error = model.biometricError, !error.isEmpty {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    StudioPrimaryButton(
                        title: model.biometricBusy ? "正在验证并保存…" : "验证并开启\(model.biometricName)登录",
                        icon: model.biometricBusy ? nil : biometryIcon,
                        theme: theme,
                        isLoading: model.biometricBusy,
                        enabled: !password.isEmpty && !model.biometricBusy && !model.isBusy
                    ) {
                        Task { await model.completeBiometricSetup(password: password) }
                    }
                    .accessibilityIdentifier("biometricSetupConfirm")

                    Button("取消") {
                        model.cancelBiometricSetup()
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .disabled(model.biometricBusy)
                }
                .padding(22)
            }
        }
        .interactiveDismissDisabled(model.biometricBusy)
    }
}
