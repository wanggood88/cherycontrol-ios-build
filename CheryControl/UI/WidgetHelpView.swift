#if !WIDGETS_DISABLED
import SwiftUI
import UIKit

/// 桌面小组件说明页。当前组件不依赖 App Group / 共享容器，
/// 在组件配置里填写完整 VIN 即可在桌面控制车辆。
struct WidgetHelpView: View {
    @EnvironmentObject private var model: AppModel
    @State private var notificationStatus = "检查中…"
    @State private var requestingNotifications = false
    @State private var message = ""
    @State private var autoRequested = false
    @State private var diagnostics: WidgetExtensionDiagnostics?
    @Environment(\.scenePhase) private var scenePhase

    private var currentVIN: String {
        if let vin = model.selected?.vin, !vin.isEmpty { return vin }
        return model.vehicles.first(where: \.supportsRemoteControl)?.vin ?? ""
    }

    private var providerTitle: String {
        switch model.provider {
        case .chery: return "奇瑞汽车"
        case .zhiyun: return "智云互联"
        case .jetour: return "捷途"
        case .qq: return "奇瑞 QQ"
        }
    }

    private var supportsStandaloneProvider: Bool {
        model.provider == .chery || model.provider == .zhiyun
    }

    private func diagnosticRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.caption2.monospaced())
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
                .truncationMode(.middle)
        }
    }

    var body: some View {
        List {
            Section("添加与配置") {
                Text("在新版 iOS 上，长按桌面上的「奇控」图标 → 直接选择「奇瑞车控」的小号 / 中号 / 大号添加（长按桌面空白处可能没有添加入口）。若系统提供组件库，也可搜索「奇瑞车控」添加。")
                Text("添加后长按组件 → 编辑小组件：车辆服务选择「\(providerTitle)」，粘贴 17 位完整 VIN；可另填组件显示名称，并选择要显示的按钮。")
                    .font(.caption).foregroundStyle(.secondary)

                if !currentVIN.isEmpty {
                    LabeledContent("当前车辆 VIN") {
                        Text(currentVIN)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                    Button("复制当前车辆 VIN") {
                        UIPasteboard.general.string = currentVIN
                        message = "已复制完整 VIN，粘贴到桌面组件配置即可。"
                    }
                } else {
                    Text("请先在首页选择车辆并刷新车辆列表，再回来复制 VIN。")
                        .font(.caption).foregroundStyle(.orange)
                }
                if !supportsStandaloneProvider {
                    Text("当前通道「\(providerTitle)」暂不支持独立组件。请切换到奇瑞汽车或智云互联通道后使用。")
                        .font(.caption).foregroundStyle(.orange)
                }
                if !message.isEmpty {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("按钮、布局与贴纸") {
                Text("编辑小组件时可直接选择要显示的按钮。需要自定义顺序时，使用下方布局编辑器拖动排序，复制布局码后粘贴到组件的「按钮布局码」；布局码会覆盖按钮选择。")
                    .font(.caption).foregroundStyle(.secondary)
                Text("小号最多显示 4 项，中号 8 项，大号 14 项；超过容量会提示。也可以只保留车辆贴纸。")
                    .font(.caption).foregroundStyle(.secondary)
                NavigationLink("选择按钮并拖动排序") { WidgetLayoutEditorView() }
                NavigationLink("制作自定义 PNG 贴纸") { WidgetStickerImportView() }
            }

            Section("组件操作与结果通知") {
                LabeledContent("结果通知", value: notificationStatus)
                Button("开启组件结果通知") {
                    requestingNotifications = true
                    Task {
                        do { try await WidgetFeedback.shared.requestAuthorization() }
                        catch { message = error.localizedDescription }
                        notificationStatus = await WidgetFeedback.shared.authorizationText()
                        requestingNotifications = false
                    }
                }.disabled(requestingNotifications)
                Button("打开系统通知设置") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Text("点击组件按钮后会在后台触发主 App 校验登录账号并提交请求，结果通过本地通知反馈。锁车、刷新车况、查询回执等操作可能需要先在设备上验证身份。请允许通知，否则只能进入 App 查看结果。")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("签名自检") {
                if let d = diagnostics {
                    VStack(alignment: .leading, spacing: 6) {
                        diagnosticRow("主 App 签名", d.appSigned ? "存在" : "缺失")
                        diagnosticRow("扩展是否存在", d.appexPresent ? "是" : "否")
                        diagnosticRow("扩展签名", d.appexSigned ? "存在" : "缺失")
                        diagnosticRow("扩展描述文件", d.appexProfilePresent ? "已嵌入" : "缺失")
                        diagnosticRow("主 App 标识", d.appIdentifier ?? "无")
                        diagnosticRow("扩展标识", d.appexIdentifier ?? "无")
                        diagnosticRow("扩展 Bundle ID", d.appexBundleID ?? "无")
                        ForEach(d.issues, id: \.self) { issue in
                            Text("• \(issue)").font(.caption).foregroundStyle(.orange)
                        }
                        Text(d.verdict).font(.caption).foregroundStyle(d.isHealthy ? Color.secondary : Color.orange)
                    }
                    Button("复制自检结果") {
                        UIPasteboard.general.string = d.reportText
                        message = "已复制签名自检结果。"
                    }
                    Button("重新检测") {
                        diagnostics = WidgetExtensionDiagnostics.current()
                    }
                } else {
                    Text("正在检测组件签名…").font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("说明") {
                Text("当前版本组件无需 App Group，也不读取共享文件；组件配置里的 VIN、名称与按钮会随每个组件单独保存。")
                    .font(.caption).foregroundStyle(.secondary)
                Text("点击按钮会执行云端车控，请确认车辆支持对应功能。刷新与回执结果以通知显示，车辆实时状态以 App 内为准。")
                    .font(.caption).foregroundStyle(.secondary)
                Text("自行签名时需同时签名主 App 与 CheryWidgets.appex，并分别使用与 Bundle ID 匹配的描述文件；若桌面找不到组件或添加后空白，通常是扩展未正确签名。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("桌面小组件")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            diagnostics = WidgetExtensionDiagnostics.current()
            notificationStatus = await WidgetFeedback.shared.authorizationText()
            if !autoRequested, notificationStatus == "尚未开启" {
                autoRequested = true
                try? await WidgetFeedback.shared.requestAuthorization()
                notificationStatus = await WidgetFeedback.shared.authorizationText()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { notificationStatus = await WidgetFeedback.shared.authorizationText() }
            }
        }
    }
}

#endif
