import SwiftUI

struct VehicleWindowStatusView: View {
    let readings: [VehicleWindowReading]
    var body: some View {
        if !readings.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(readings) { reading in
                        HStack(spacing: 6) {
                            Text(reading.position.title).fontWeight(.medium)
                            Spacer(minLength: 4)
                            Text(reading.label).foregroundStyle(reading.state == .notClosed || reading.state == .open || reading.state == .vent ? Color.orange : Color.secondary)
                        }
                        .font(.caption).padding(10)
                        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityElement(children: .combine)
                    }
                }
                Text("车辆最近上报状态，控制结果以回执及刷新后的车况为准。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
