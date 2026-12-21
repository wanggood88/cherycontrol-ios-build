import Foundation
import CheryVehicleSDK

/// 单条行程的轨迹点。
public struct TripHistoryPoint: Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// 历史行程条目：兼容 NTSP / DTSP / 智云互联 三种返回结构。
public struct TripHistoryEntry: Identifiable, Hashable, Sendable {
    public let id: String
    /// yyyy-MM-dd；无法识别时为空字符串。
    public let day: String
    public let startTime: String
    public let endTime: String
    /// 已格式化里程（例如 "3.2 km" / "—"）。
    public let mileage: String
    /// 已格式化时长（例如 "10 分钟" / "—"）。
    public let duration: String
    public let points: [TripHistoryPoint]
    public let startPlace: String
    public let endPlace: String

    public var hasRoute: Bool { points.count > 1 }

    public var mileageValue: Double? {
        let cleaned = mileage
            .replacingOccurrences(of: "km", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "公里", with: "")
            .trimmingCharacters(in: .whitespaces)
        return Double(cleaned)
    }

    /// 排序键：day + 开始时间。
    public var sortKey: String {
        let clock = TripHistoryEntry.clock(startTime)
        if day.isEmpty { return clock.isEmpty ? startTime : clock }
        return day + " " + (clock.isEmpty ? "00:00" : clock)
    }

    public var timeRange: String {
        let start = TripHistoryEntry.clock(startTime)
        let end = TripHistoryEntry.clock(endTime)
        if start.isEmpty && end.isEmpty { return "时间未上报" }
        if end.isEmpty { return start }
        if start.isEmpty { return end }
        return start + " – " + end
    }

    /// 把 "2026-12-20 08:10:00" / "08:10" / "8:10" 统一成 "08:10"。
    public static func clock(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        var value = trimmed
        if let space = value.lastIndex(of: " ") {
            value = String(value[value.index(after: space)...])
        } else if value.contains("-"), let t = value.lastIndex(of: "T") {
            value = String(value[value.index(after: t)...])
        }
        let parts = value.split(separator: ":")
        guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else {
            return trimmed
        }
        return String(format: "%02d:%02d", hour, minute)
    }
}

public enum TripHistoryParser {
    public static let shanghaiTimeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current

    private static let dayRegex = "^[0-9]{4}-[0-9]{2}-[0-9]{2}$"

    public static func isDay(_ text: String) -> Bool {
        text.range(of: dayRegex, options: .regularExpression) != nil
    }

    public static func dayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = shanghaiTimeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    public static func dayDate(_ day: String) -> Date? {
        guard isDay(day) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = shanghaiTimeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: day)
    }

    /// 从今天往前数 count 天（含今天），返回 yyyy-MM-dd。
    public static func recentDays(count: Int, endingAt date: Date = Date()) -> [String] {
        guard count > 0 else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = shanghaiTimeZone
        return (0..<count).map { offset in
            let value = calendar.date(byAdding: .day, value: -offset, to: date) ?? date
            return dayString(value)
        }
    }

    /// 将 yyyy-MM-dd 转成中文日期标题（今天/昨天会加前缀）。
    public static func dayTitle(_ day: String, now: Date = Date()) -> String {
        guard let date = dayDate(day) else { return day.isEmpty ? "未知日期" : day }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = shanghaiTimeZone
        formatter.dateFormat = "M月d日 EEEE"
        let label = formatter.string(from: date)
        let today = dayString(now)
        if day == today { return "今天 · " + label }
        let yesterday = dayString(now.addingTimeInterval(-86_400))
        if day == yesterday { return "昨天 · " + label }
        return label
    }

    // MARK: - 日期索引

    /// 解析行程日期索引：兼容 dataList / dateList / 裸数组。
    public static func dates(from json: JSON) -> [String] {
        var result: [String] = []
        func add(_ value: JSON) {
            let text = value.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if isDay(text), !result.contains(text) { result.append(text) }
        }
        func collect(_ rows: [JSON]) {
            for row in rows {
                let date = row["date"].text
                if !date.isEmpty { add(.string(date)) }
                let cur = row["curDate"].text
                if !cur.isEmpty { add(.string(cur)) }
            }
        }
        if let rows = json["dataList"].array { collect(rows) }
        if let rows = json["dateList"].array { collect(rows) }
        if let rows = json.array { collect(rows) }
        return result
    }

    // MARK: - 单日 / 智云行程解析

    /// 解析某一天或智云 dateList 返回的行程列表。
    public static func entries(from json: JSON, fallbackDay: String = "") -> [TripHistoryEntry] {
        var rows: [(JSON, String)] = []
        if let direct = json["dataList"].array {
            rows = direct.map { ($0, fallbackDay) }
        } else if let direct = json["list"].array {
            rows = direct.map { ($0, fallbackDay) }
        } else if let days = json["dateList"].array {
            for day in days {
                let dayText = dateText(day, fallback: fallbackDay)
                for trip in day["list"].array ?? [] {
                    rows.append((trip, dayText))
                }
            }
        } else if let array = json.array {
            rows = array.map { ($0, fallbackDay) }
        } else if json.object != nil {
            // 单条行程对象
            rows = [(json, fallbackDay)]
        }
        var result: [TripHistoryEntry] = []
        for (index, pair) in rows.enumerated() {
            guard pair.0.object != nil else { continue }
            result.append(makeEntry(row: pair.0, explicitDay: pair.1, index: index))
        }
        return result
    }

    /// 把「最近行程摘要 + 最近行程详情」合并为一条条目。
    public static func lastTripEntry(summary: JSON, detail: JSON) -> TripHistoryEntry? {
        var merged = detail.object ?? [:]
        let keys = ["startTime", "endTime", "mileage", "distance", "consumeTime", "runningTime", "points", "startPlace", "endPlace"]
        for key in keys {
            let currentText = merged[key]?.text ?? ""
            if !currentText.isEmpty { continue }
            let fallback = summary[key]
            if fallback != .null { merged[key] = fallback }
        }
        let row = JSON.object(merged)
        let hasAny = !row["startTime"].text.isEmpty || !row["endTime"].text.isEmpty
            || !row["mileage"].text.isEmpty || !row["distance"].text.isEmpty
            || !(row["points"].array ?? []).isEmpty
        guard hasAny else { return nil }
        return makeEntry(row: row, explicitDay: "", index: 0)
    }

    // MARK: - 内部

    private static func dateText(_ day: JSON, fallback: String) -> String {
        let date = day["date"].text
        if isDay(date) { return date }
        let cur = day["curDate"].text
        if isDay(cur) { return cur }
        return fallback
    }

    private static func makeEntry(row: JSON, explicitDay: String, index: Int) -> TripHistoryEntry {
        let startRaw = row["startTime"].text
        let endRaw = row["endTime"].text
        let day = resolveDay(explicitDay: explicitDay, startTime: startRaw)
        let mileage = formatMileage(row["mileage"].text)
        let duration = formatDuration(row: row)
        let startPlace = displayPlace(row["startPlace"].text)
        let endPlace = displayPlace(row["endPlace"].text)
        var points = parsePoints(row["points"])
        if points.isEmpty {
            if let start = parsePlace(row["startPlace"].text) { points.append(start) }
            if let end = parsePlace(row["endPlace"].text) { points.append(end) }
        }
        let rawID = row["id"].text
        let id = [day, TripHistoryEntry.clock(startRaw), rawID.isEmpty ? String(index) : rawID].joined(separator: "|")
        return TripHistoryEntry(
            id: id,
            day: day,
            startTime: startRaw,
            endTime: endRaw,
            mileage: mileage,
            duration: duration,
            points: points,
            startPlace: startPlace,
            endPlace: endPlace
        )
    }

    private static func resolveDay(explicitDay: String, startTime: String) -> String {
        if isDay(explicitDay) { return explicitDay }
        let trimmed = startTime.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.utf8.count >= 10 {
            let prefix = String(trimmed.prefix(10))
            if isDay(prefix) { return prefix }
        }
        return ""
    }

    static func formatMileage(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "—" }
        if let value = Double(trimmed) {
            guard value.isFinite, value >= 0 else { return trimmed }
            if value == value.rounded() { return String(format: "%.0f km", value) }
            if value >= 1 { return String(format: "%.1f km", value) }
            return String(format: "%.2f km", value)
        }
        return trimmed
    }

    private static func formatDuration(row: JSON) -> String {
        for key in ["runningTime", "consumeTime"] {
            let raw = row[key].text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let value = Double(raw), value.isFinite {
                guard value > 0 else { continue }
                if value == value.rounded() { return String(format: "%.0f 分钟", value) }
                return String(format: "%.1f 分钟", value)
            }
        }
        // 智云等通道直接把时长放在 distance 字段，如 "10分钟"。
        for key in ["distance", "duration", "consumeTimeText"] {
            let raw = row[key].text.trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty { continue }
            if Double(raw) != nil { continue }
            if raw.contains("分") || raw.lowercased().contains("min") || raw.contains("秒") || raw.contains("时") {
                return raw
            }
        }
        let numericDistance = row["distance"].text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = Double(numericDistance), value > 0 {
            return String(format: "%.0f 分钟", value)
        }
        return "—"
    }

    private static func parsePoints(_ value: JSON) -> [TripHistoryPoint] {
        let rows = value.array ?? []
        guard rows.count <= 20_000 else { return [] }
        var result: [TripHistoryPoint] = []
        for row in rows {
            if let point = point(from: row) { result.append(point) }
        }
        return result
    }

    private static func point(from row: JSON) -> TripHistoryPoint? {
        let latText = firstText(row, ["lat", "latitude"])
        let lonText = firstText(row, ["lon", "lng", "longitude"])
        guard let lat = Double(latText), let lon = Double(lonText),
              lat.isFinite, lon.isFinite,
              (-90...90).contains(lat), (-180...180).contains(lon),
              lat != 0 || lon != 0 else { return nil }
        return TripHistoryPoint(latitude: lat, longitude: lon)
    }

    private static func firstText(_ row: JSON, _ keys: [String]) -> String {
        for key in keys {
            let value = row[key].text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        return ""
    }

    /// "lat,lon" 或 "lat lon" 形式的位置字符串。
    private static func parsePlace(_ raw: String) -> TripHistoryPoint? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let parts = text.split(whereSeparator: { ",， ".contains($0) })
        guard parts.count == 2,
              let lat = Double(parts[0]), let lon = Double(parts[1]),
              lat.isFinite, lon.isFinite,
              (-90...90).contains(lat), (-180...180).contains(lon),
              lat != 0 || lon != 0 else { return nil }
        return TripHistoryPoint(latitude: lat, longitude: lon)
    }

    /// 非坐标文本才作为地址展示。
    private static func displayPlace(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, parsePlace(text) == nil else { return "" }
        return text
    }

    // MARK: - 演示数据

    public static func demoEntries(now: Date = Date()) -> [TripHistoryEntry] {
        let today = dayString(now)
        let yesterday = dayString(now.addingTimeInterval(-86_400))
        return [
            TripHistoryEntry(
                id: "demo-1",
                day: today,
                startTime: today + " 08:12:00",
                endTime: today + " 08:41:00",
                mileage: "18.6 km",
                duration: "29 分钟",
                points: demoRoute(lat: 31.2304, lon: 121.4737),
                startPlace: "",
                endPlace: ""
            ),
            TripHistoryEntry(
                id: "demo-2",
                day: today,
                startTime: today + " 18:05:00",
                endTime: today + " 18:22:00",
                mileage: "7.4 km",
                duration: "17 分钟",
                points: demoRoute(lat: 31.2204, lon: 121.4587),
                startPlace: "",
                endPlace: ""
            ),
            TripHistoryEntry(
                id: "demo-3",
                day: yesterday,
                startTime: yesterday + " 09:30:00",
                endTime: yesterday + " 10:02:00",
                mileage: "21.3 km",
                duration: "32 分钟",
                points: demoRoute(lat: 31.2104, lon: 121.4837),
                startPlace: "",
                endPlace: ""
            ),
        ]
    }

    private static func demoRoute(lat: Double, lon: Double) -> [TripHistoryPoint] {
        (0..<12).map { index in
            let step = Double(index) * 0.0016
            return TripHistoryPoint(
                latitude: lat + step * 0.82 + sin(step * 9) * 0.0006,
                longitude: lon + step
            )
        }
    }
}
