import Foundation
import CheryVehicleSDK

public struct RecentTrip: Sendable {
    public let start: String
    public let end: String
    public let distance: String
    public let duration: String
    public let points: [VehicleCoordinate]
    public init(_ json: JSON) {
        func value(_ key: String) -> String {
            let raw = json[key].text.trimmingCharacters(in: .whitespacesAndNewlines)
            return raw.isEmpty ? "未上报" : String(raw.prefix(80))
        }
        start = value("startTime"); end = value("endTime")
        distance = value("distance"); duration = value("consumeTime")
        // Keep received order; malformed points are not silently connected across a gap.
        let rows = json["points"].array ?? []
        let parsed = rows.map { try? VehicleCoordinate(json: $0) }
        points = rows.count <= 10000 && parsed.allSatisfy { $0 != nil } ? parsed.compactMap { $0 } : []
    }
}

public enum VehicleDataAge {
    public static func date(_ raw: String) -> Date? {
        let iso = ISO8601DateFormatter()
        if let value = iso.date(from: raw) { return value }
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyyMMddHHmmss"] {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(identifier: "Asia/Shanghai"); f.dateFormat = format; f.isLenient = false
            if let value = f.date(from: raw), f.string(from: value) == raw { return value }
        }
        return nil
    }
    public static func notice(collected: String, server: String, now: Date = Date()) -> String? {
        guard let collected = date(collected) else { return nil }
        let age = (date(server) ?? now).timeIntervalSince(collected)
        guard age >= 300 else { return nil }
        return "车况为约 \(Int(age / 60)) 分钟前的快照，请以实车为准"
    }
}
