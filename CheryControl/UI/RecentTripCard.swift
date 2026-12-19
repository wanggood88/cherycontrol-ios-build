import SwiftUI
import MapKit
import CheryVehicleSDK

struct RecentTripCard: View {
    let value: JSON
    private var trip: RecentTrip { RecentTrip(value) }
    var body: some View {
        Section("最近行程") {
            LabeledContent("开始时间", value: trip.start)
            LabeledContent("结束时间", value: trip.end)
            LabeledContent("行程距离", value: trip.distance)
            LabeledContent("行程时长", value: trip.duration)
            Text("距离、时长按服务端原值展示，当前协议未确认单位；缺失数据不估算，未提供能耗时不推算。")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section("行程轨迹") {
            if !trip.points.isEmpty {
                Map {
                    if trip.points.count > 1 {
                        MapPolyline(coordinates: trip.points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) })
                            .stroke(.blue, lineWidth: 3)
                    }
                    if let start = trip.points.first { Marker("起点", coordinate: .init(latitude: start.latitude, longitude: start.longitude)) }
                    if let end = trip.points.last { Marker("终点", coordinate: .init(latitude: end.latitude, longitude: end.longitude)) }
                }.frame(height: 240)
                Text("仅展示有效轨迹，坐标系未确认，地图可能存在偏移。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Label("本次未返回完整有效轨迹", systemImage: "map")
                    .foregroundStyle(.secondary)
            }
        }
        Section {
            DisclosureGroup("查看原始数据") {
                Text((try? value.compact()) ?? "").font(.caption.monospaced()).textSelection(.enabled)
            }
        }
    }
}
