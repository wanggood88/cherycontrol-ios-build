import SwiftUI

struct VehicleAliasEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let car: Vehicle
    @State private var alias: String
    init(car: Vehicle) {
        self.car = car
        _alias = State(initialValue: VehicleAliases().alias(vin: car.vin) ?? "")
    }
    var body: some View {
        Form {
            Section("车辆别名") {
                TextField("例如：我的艾瑞泽8", text: $alias)
                    .onChange(of: alias) { _, value in
                        if value.count > 30 { alias = String(value.prefix(30)) }
                    }
                Text("仅保存在本机，最多 30 个字；留空恢复原名称。首页和 Siri 会使用这个名称，车辆仍按 VIN 识别。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("原车辆信息") {
                LabeledContent("原名称", value: car.cloudName)
                LabeledContent("VIN 尾号", value: car.shortVIN)
            }
            Button("保存") { model.setVehicleAlias(alias, vin: car.vin); dismiss() }
        }.navigationTitle("车辆别名")
    }
}
