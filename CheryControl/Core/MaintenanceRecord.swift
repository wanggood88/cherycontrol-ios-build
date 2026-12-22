import Foundation

/// 一条本地保养记录：日期、里程、项目、花费、门店与下次保养建议。
public struct MaintenanceRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var date: Date
    public var odometerKm: Int?
    public var items: [String]
    public var cost: String
    public var shop: String
    public var note: String
    public var nextDueDate: Date?
    public var nextDueKm: Int?
    /// 云端保养履历的稳定标识（结算单号）；本机手动添加的记录为 nil。
    public var remoteID: String?

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        odometerKm: Int? = nil,
        items: [String] = [],
        cost: String = "",
        shop: String = "",
        note: String = "",
        nextDueDate: Date? = nil,
        nextDueKm: Int? = nil,
        remoteID: String? = nil
    ) {
        self.id = id
        self.date = date
        self.odometerKm = odometerKm
        self.items = items
        self.cost = cost
        self.shop = shop
        self.note = note
        self.nextDueDate = nextDueDate
        self.nextDueKm = nextDueKm
        self.remoteID = remoteID
    }

    /// 是否来自云端保养履历同步。
    public var isFromCloud: Bool { remoteID != nil }

    public var itemsSummary: String {
        items.isEmpty ? "常规保养" : items.joined(separator: "、")
    }

    public var odometerText: String {
        odometerKm.map { "\($0) km" } ?? "里程未记录"
    }

    public var costValue: Double? {
        let cleaned = cost.filter { $0.isNumber || $0 == "." }
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite, value >= 0 else { return nil }
        return value
    }

    /// 未手动填写时按常规周期给出建议：6 个月 / 5000 km。
    public var suggestedNextDate: Date? {
        if let nextDueDate { return nextDueDate }
        return Calendar(identifier: .gregorian).date(byAdding: .month, value: 6, to: date)
    }

    public var suggestedNextKm: Int? {
        if let nextDueKm { return nextDueKm }
        return odometerKm.map { $0 + 5000 }
    }

    public static let presets: [String] = [
        "机油", "机油滤芯", "空气滤芯", "空调滤芯", "汽油滤芯",
        "刹车油", "变速箱油", "火花塞", "刹车片", "轮胎",
        "蓄电池", "雨刮片", "冷却液", "四轮定位"
    ]

    public static func parseKm(_ text: String) -> Int? {
        let digits = text.filter { $0.isNumber }
        guard !digits.isEmpty, let value = Int(digits), value > 0, value < 10_000_000 else { return nil }
        return value
    }
}

/// 按 VIN 分别保存在本机的保养记录（不上传云端，不包含账号凭证）。
public struct MaintenanceStore {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func key(_ vin: String) -> String {
        "chery.maintenance.v1." + vin
    }

    public func load(vin: String) -> [MaintenanceRecord] {
        guard let data = defaults.data(forKey: key(vin)),
              let decoded = try? JSONDecoder().decode([MaintenanceRecord].self, from: data) else { return [] }
        return decoded.sorted { $0.date > $1.date }
    }

    public func save(_ records: [MaintenanceRecord], vin: String) {
        let sorted = Array(records.sorted { $0.date > $1.date }.prefix(200))
        guard let data = try? JSONEncoder().encode(sorted) else { return }
        defaults.set(data, forKey: key(vin))
    }

    @discardableResult
    public func upsert(_ record: MaintenanceRecord, vin: String) -> [MaintenanceRecord] {
        var records = load(vin: vin)
        if let index = records.firstIndex(where: { $0.id == record.id }) {
            records[index] = record
        } else {
            records.append(record)
        }
        save(records, vin: vin)
        return load(vin: vin)
    }

    /// 合并云端保养履历：按 remoteID 去重并更新，保留本机手动记录与原有 UUID。
    @discardableResult
    public func mergeCloud(_ incoming: [MaintenanceRecord], vin: String) -> (records: [MaintenanceRecord], added: Int, updated: Int) {
        var records = load(vin: vin)
        var added = 0, updated = 0
        for item in incoming {
            guard let remoteID = item.remoteID, !remoteID.isEmpty else { continue }
            if let index = records.firstIndex(where: { $0.remoteID == remoteID }) {
                var merged = item
                merged.id = records[index].id
                if records[index] != merged {
                    records[index] = merged
                    updated += 1
                }
            } else {
                records.append(item)
                added += 1
            }
        }
        save(records, vin: vin)
        return (load(vin: vin), added, updated)
    }

    @discardableResult
    public func delete(id: UUID, vin: String) -> [MaintenanceRecord] {
        let remaining = load(vin: vin).filter { $0.id != id }
        save(remaining, vin: vin)
        return load(vin: vin)
    }

    public static func demoRecords(now: Date = Date()) -> [MaintenanceRecord] {
        let calendar = Calendar(identifier: .gregorian)
        let older = calendar.date(byAdding: .month, value: -7, to: now) ?? now
        let recent = calendar.date(byAdding: .month, value: -1, to: now) ?? now
        return [
            MaintenanceRecord(
                date: recent,
                odometerKm: 12860,
                items: ["机油", "机油滤芯", "空调滤芯"],
                cost: "486",
                shop: "奇瑞授权服务站",
                note: "常规保养，检查轮胎与刹车片",
                nextDueKm: 17860
            ),
            MaintenanceRecord(
                date: older,
                odometerKm: 7820,
                items: ["机油", "机油滤芯"],
                cost: "398",
                shop: "奇瑞授权服务站",
                note: "",
                nextDueKm: 12860
            ),
        ]
    }
}
