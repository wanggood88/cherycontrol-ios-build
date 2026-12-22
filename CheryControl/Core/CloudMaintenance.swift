import CheryVehicleSDK
import Foundation

/// 云端保养履历（奇瑞汽车 App 维保结算记录）解析结果。
public struct CloudMaintenancePage: Sendable {
    public let records: [MaintenanceRecord]
    public let total: Int
    public let rawCount: Int

    public init(records: [MaintenanceRecord], total: Int, rawCount: Int) {
        self.records = records
        self.total = total
        self.rawCount = rawCount
    }
}

/// 把 `/2c/chery/car-service/reservation/read/paging-settlement-record` 的响应转成本机保养记录。
/// 字段：settlementId（工单号）、settlementTime（结算日期）、maintenanceMileage（行驶里程）、
/// facilitator（服务站）、amount/receivedAmount（金额）、nextMaintenanceTime/nextMaintenanceMileage（下次保养）。
public enum CloudMaintenanceParser {
    public static func parsePage(_ page: JSON, expectedVIN: String) -> CloudMaintenancePage {
        let list = page["data"].array ?? []
        let total = intValue(page["total"]) ?? list.count
        var records: [MaintenanceRecord] = []
        for item in list {
            guard item.object != nil else { continue }
            let itemVIN = item["vin"].text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !itemVIN.isEmpty, !expectedVIN.isEmpty, itemVIN.uppercased() != expectedVIN.uppercased() {
                continue
            }
            if let record = parseRecord(item, expectedVIN: expectedVIN) { records.append(record) }
        }
        return CloudMaintenancePage(records: records, total: max(total, list.count), rawCount: list.count)
    }

    private static func parseRecord(_ item: JSON, expectedVIN: String) -> MaintenanceRecord? {
        let settlementId = item["settlementId"].text.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawId = item["id"].text.trimmingCharacters(in: .whitespacesAndNewlines)
        let dateCandidates = [item["settlementTime"], item["arrivalTime"], item["syncTime"]]
        guard let date = dateCandidates.compactMap({ dateValue($0) }).first(where: { $0.timeIntervalSince1970 > 946_684_800 }) else {
            return nil
        }
        let odometer = intValue(item["maintenanceMileage"]).flatMap { $0 > 0 ? $0 : nil }
        let shop = firstNonEmpty(item["facilitator"].text, item["erp"].text)
        let remoteID: String
        if !settlementId.isEmpty {
            remoteID = "settlement:" + settlementId
        } else if !rawId.isEmpty, rawId != "0" {
            remoteID = "id:" + rawId
        } else {
            remoteID = "auto:\(Int(date.timeIntervalSince1970))-\(odometer ?? 0)-\(shop)"
        }

        let received = doubleValue(item["receivedAmount"])
        let amount = doubleValue(item["amount"])
        let money = (received ?? 0) > 0 ? received : amount

        let upkeep = item["upkeep"].text.trimmingCharacters(in: .whitespacesAndNewlines)
        var items = splitItems(upkeep)
        if items.isEmpty, !upkeep.isEmpty, Int(upkeep) == nil { items = [upkeep] }

        var notes: [String] = []
        if !settlementId.isEmpty { notes.append("工单号 \(settlementId)") }

        let nextDate = dateValue(item["nextMaintenanceTime"])
        let nextKm = intValue(item["nextMaintenanceMileage"]).flatMap { $0 > 0 ? $0 : nil }

        return MaintenanceRecord(
            date: date,
            odometerKm: odometer,
            items: Array(items.prefix(12)),
            cost: money.map(formatMoney) ?? "",
            shop: shop,
            note: notes.joined(separator: " · "),
            nextDueDate: nextDate,
            nextDueKm: nextKm,
            remoteID: remoteID
        )
    }

    private static func firstNonEmpty(_ values: String...) -> String {
        values.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static func splitItems(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if trimmed.hasPrefix("["), let data = trimmed.data(using: .utf8),
           let array = try? JSONDecoder().decode([String].self, from: data) {
            return array.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        let separators = CharacterSet(charactersIn: "、,，;；\n|+")
        return trimmed.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func formatMoney(_ value: Double) -> String {
        guard value.isFinite, value >= 0 else { return "" }
        if abs(value.rounded() - value) < 0.005 { return String(Int(value.rounded())) }
        return String(format: "%.2f", value)
    }

    private static func intValue(_ value: JSON) -> Int? {
        switch value {
        case .number(let n):
            guard n.isFinite else { return nil }
            return Int(n.rounded())
        case .string(let s):
            let text = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if let int = Int(text) { return int }
            if let double = Double(text), double.isFinite { return Int(double.rounded()) }
            return nil
        default:
            return nil
        }
    }

    private static func doubleValue(_ value: JSON) -> Double? {
        switch value {
        case .number(let n):
            return n.isFinite ? n : nil
        case .string(let s):
            let text = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let cleaned = text.filter { $0.isNumber || $0 == "." || $0 == "-" }
            guard let value = Double(cleaned), value.isFinite else { return nil }
            return value
        default:
            return nil
        }
    }

    private static func dateValue(_ value: JSON) -> Date? {
        switch value {
        case .number(let n):
            return epochDate(n)
        case .string(let s):
            return parseDate(s)
        default:
            return nil
        }
    }

    private static func epochDate(_ raw: Double) -> Date? {
        guard raw.isFinite, raw > 1_000_000_000 else { return nil }
        let seconds = raw > 100_000_000_000 ? raw / 1000 : raw
        return Date(timeIntervalSince1970: seconds)
    }

    private static func parseDate(_ raw: String) -> Date? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.allSatisfy({ $0.isNumber }) {
            if let number = Double(text), number > 1_000_000_000 { return epochDate(number) }
            if text.count == 14 || text.count == 8 {
                for format in ["yyyyMMddHHmmss", "yyyyMMdd"] {
                    if let date = formatter(format).date(from: text) { return date }
                }
            }
            return nil
        }
        let formats = [
            "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd",
            "yyyy/MM/dd HH:mm:ss", "yyyy/MM/dd HH:mm", "yyyy/MM/dd",
            "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.SSS"
        ]
        for format in formats {
            if let date = formatter(format).date(from: text) { return date }
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: text)
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        formatter.dateFormat = format
        return formatter
    }
}
