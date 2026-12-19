#if BLUETOOTH_KEYS_ENABLED && !DIST_BUILD
import CheryBLEKeySDK
import SwiftUI

/// 车旁蓝牙握手（验证用）。
/// 复用 SDK 里的诊断控制器：扫描 → 连 FFF0/FFF1/FFF2 → 协议信息交换 → 钥匙会话认证。
/// 认证成功只代表会话密钥校验通过，不代表已经发过解锁指令。
struct DigitalKeyBLEView: View {
    @StateObject private var ble = BLEKeySessionController(
        identityNamespace: DigitalKeyConstants.identityNamespace,
        authorizedNamespace: DigitalKeyConstants.authorizedNamespace)
    @Environment(\.scenePhase) private var scenePhase
    @State private var showAll = false

    var body: some View {
        Form {
            Section {
                Text("走到车旁、把手机靠近车门，再点扫描。看到名字以 CHR 开头的设备就是这台车。")
                Text("这条是自研直连：会直接连 FFF0/FFF1，车端要求链路加密，iOS 就会弹「蓝牙配对请求」，要你输入车机屏幕上显示的 6 位码。人在车外看不到车机，这一步过不去。")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Text("日常使用请回上层用「自动连接」——官方 SDK 走应用层会话，不会触发系统配对。")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("操作") {
                Button {
                    ble.scan(showAll: showAll)
                } label: {
                    Label("扫描附近蓝牙设备", systemImage: "dot.radiowaves.left.and.right")
                }
                .disabled(ble.scanning || ble.connecting)

                Toggle("显示全部设备（找不到车时打开）", isOn: $showAll)

                Button {
                    ble.stop()
                } label: {
                    Label("停止并释放连接", systemImage: "stop.circle")
                }
                .disabled(!ble.scanning && !ble.connecting)
            }

            Section("候选设备") {
                if ble.candidates.isEmpty {
                    Text(ble.scanning ? "正在扫描…" : "还没有候选。点上面的扫描，或打开「显示全部设备」。")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(ble.candidates) { candidate in
                        Button {
                            ble.authenticate(candidate.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(candidate.name).font(.body)
                                    Text(candidate.matchesHint ? "匹配 CHR / FFF0" : "非典型名称")
                                        .font(.caption).foregroundStyle(candidate.matchesHint ? Color.green : Color.secondary)
                                }
                                Spacer()
                                Text("\(candidate.rssi) dBm").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .disabled(ble.connecting)
                    }
                }
            }

            Section("状态") {
                LabeledContent("阶段", value: ble.phase.title)
                Text(ble.status).font(.callout)
                if ble.authenticationVerified {
                    Label("会话密码校验通过", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                }
            }

            if !ble.information.isEmpty {
                Section("车辆协议信息") {
                    ForEach(ble.information) { field in
                        LabeledContent(field.id, value: field.value)
                    }
                }
            }

            if !ble.events.isEmpty {
                Section("进度记录") {
                    ForEach(Array(ble.events.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                ShareLink(item: ble.diagnosticReport) {
                    Label("导出本次报告", systemImage: "square.and.arrow.up")
                }
                Text("报告不含设备名称、VIN、账号凭证、密钥或原始报文。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("车旁蓝牙握手")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenePhase) { _, value in
            if value != .active { ble.reportBackgroundStop() }
        }
    }
}

#endif
