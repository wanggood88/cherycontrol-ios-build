import SwiftUI
import CheryVehicleSDK

struct QQImageChallengeView: View {
    let base64: String?
    @Binding var code: String
    let loading: Bool
    let canRequest: Bool
    let request: () -> Void
    private var image: UIImage? {
        guard let base64, let data = Data(base64Encoded: base64.components(separatedBy: ",").last ?? base64), data.count <= 2_000_000 else { return nil }
        return UIImage(data: data)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit().frame(width: 150, height: 56)
                        .background(.white, in: RoundedRectangle(cornerRadius: 6)).accessibilityLabel("QQ 图片验证码")
                } else { Text(base64 == nil ? "先获取图片验证码" : "图片无法显示，请重新获取").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button(base64 == nil ? "获取图片" : "换一张", action: request).disabled(loading || !canRequest)
            }
            TextField("图片验证码", text: $code).textInputAutocapitalization(.never).autocorrectionDisabled().disabled(loading || image == nil)
            Text("输入图片中的字符后，再点击获取短信验证码。")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}
struct QQVehicleSetupView: View {
    @EnvironmentObject var model: AppModel
    @State private var vin = ""
    var body: some View {
        Form {
            Section {
                Text("车主车辆会从 QQ 账号列表自动读取。授权账号列表可能为空，可填写已获授权的完整 VIN，查询验证成功后保存。此操作不会发送车控指令。")
                    .font(.subheadline)
                TextField("17 位 VIN", text: $vin).textInputAutocapitalization(.characters).autocorrectionDisabled()
                Button("验证并添加车辆") {
                    let value = vin.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    Task { await model.addQQVehicle(vin: value) }
                }.disabled(model.isBusy || model.pendingTicket != nil || vin.trimmingCharacters(in: .whitespacesAndNewlines).count != 17)
            }
            Section("当前 QQ 车辆") {
                ForEach(model.vehicles.filter(\.isQQ)) { car in
                    LabeledContent(car.name, value: "VIN 尾号 " + car.shortVIN)
                }
            }
        }.navigationTitle("QQ 车辆管理")
    }
}
struct QQChargingView: View {
    let car: Vehicle
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var start = "23:00"
    @State private var end = "09:00"
    @State private var enabled = true
    @State private var planEnabled = true
    @State private var output = "点击查询查看当前预约。"
    @State private var confirmation = false
    private var control: ConfiguredControl {
        ConfiguredControl(title: "设置 QQ 预约充电", action: "qq:chargeSchedule", parameters: [
            "start": .string(start), "end": .string(end), "weekdays": .array((1...7).map { .number(Double($0)) }),
            "enabled": .bool(enabled), "planEnabled": .bool(planEnabled)
        ])
    }
    var body: some View {
        Form {
            Section("当前预约") {
                Button("查询预约（只读）") {
                    Task {
                        do { output = try await model.readVehicleData("charge", parameters: [:], expectedVehicleID: car.controlID).compact() }
                        catch { output = ErrorFormatter.message(for: error) }
                    }
                }.disabled(model.isBusy)
                Text(output).font(.caption.monospaced()).textSelection(.enabled)
            }
            Section("替换为每日单条预约") {
                TextField("开始时间 HH:mm", text: $start).keyboardType(.numbersAndPunctuation)
                TextField("结束时间 HH:mm", text: $end).keyboardType(.numbersAndPunctuation)
                LabeledContent("重复", value: "每天")
                Toggle("预约总开关", isOn: $enabled)
                Toggle("启用本条计划", isOn: $planEnabled)
                Text("提交会用这一条每日计划替换原预约，不合并其他计划或保留额外目标电量。结束时间早于开始时间表示次日；关闭预约不等于停止当前充电。请先查询核对。")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("确认替换预约…", role: .destructive) { confirmation = true }
                    .disabled(model.isBusy || model.pendingTicket != nil || (try? QQChargePlan(parameters: control.parameters)) == nil)
            }
        }.navigationTitle("QQ 预约充电")
        .confirmationDialog("替换这辆车的充电预约？", isPresented: $confirmation, titleVisibility: .visible) {
            Button("替换预约", role: .destructive) {
                let item = control
                dismiss()
                Task { await model.performConfigured(item, expectedVehicleID: car.controlID) }
            }
        } message: { Text("VIN 尾号 \(car.shortVIN)，每天 \(start) 至 \(end)。原预约将被替换，提交后返回首页查询回执。") }
    }
}
