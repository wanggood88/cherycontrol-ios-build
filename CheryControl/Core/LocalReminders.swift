import Foundation
import UserNotifications

/// 应用在前台时也展示本地通知（未锁车 / 车窗 / 胎压、保养提醒）。
final class LocalNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = LocalNotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}

/// 本机提醒：保养计划（到期前 3 天 / 当天 9:00 / 里程临近）与车况异常（未锁车、车窗未关、胎压偏低）。
/// 全部在本机用已保存的保养记录与车况快照计算，不上传云端。
@MainActor
final class LocalReminderCenter: ObservableObject {
    static let shared = LocalReminderCenter()

    @Published private(set) var masterEnabled: Bool
    @Published private(set) var maintenanceEnabled: Bool
    @Published private(set) var vehicleEnabled: Bool
    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var message: String?

    private let defaults = UserDefaults.standard
    private var lastCar: Vehicle?
    private var lastSnapshot: VehicleSnapshot?

    private enum Key {
        static let master = "chery.reminders.enabled"
        static let maintenance = "chery.reminders.maintenance"
        static let vehicle = "chery.reminders.vehicle"
        static let allPrefix = "chery.reminder."
        static let maintenancePrefix = "chery.reminder.maintenance."
        static let vehiclePrefix = "chery.reminder.vehicle."
    }

    private init() {
        masterEnabled = defaults.bool(forKey: Key.master)
        maintenanceEnabled = defaults.object(forKey: Key.maintenance) as? Bool ?? true
        vehicleEnabled = defaults.object(forKey: Key.vehicle) as? Bool ?? true
    }

    // MARK: - 状态文案

    var isSystemAuthorized: Bool {
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        default: return false
        }
    }

    var isDenied: Bool { authorizationStatus == .denied }

    var statusText: String {
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral: return "系统通知已允许"
        case .denied: return "系统通知已关闭，请到 iPhone「设置 → 通知 → 奇控」允许通知"
        case .notDetermined: return "开启时会请求系统通知权限"
        @unknown default: return ""
        }
    }

    // MARK: - 生命周期

    func configure() {
        UNUserNotificationCenter.current().delegate = LocalNotificationDelegate.shared
        Task { await refreshAuthorization() }
    }

    func refreshAuthorization() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    // MARK: - 开关

    func setMasterEnabled(_ enabled: Bool, car: Vehicle?, snapshot: VehicleSnapshot?) async {
        message = nil
        if !enabled {
            masterEnabled = false
            defaults.set(false, forKey: Key.master)
            await removePending(prefix: Key.allPrefix)
            return
        }
        if let car { lastCar = car }
        if let snapshot { lastSnapshot = snapshot }
        await refreshAuthorization()
        if !isSystemAuthorized {
            if authorizationStatus == .denied {
                message = "系统通知已关闭，请先到 iPhone「设置 → 通知 → 奇控」中允许通知。"
                return
            }
            let granted = (try? await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            await refreshAuthorization()
            guard granted || isSystemAuthorized else {
                message = "未获得通知权限，无法开启本机提醒。"
                return
            }
        }
        masterEnabled = true
        defaults.set(true, forKey: Key.master)
        if let car, let snapshot {
            lastCar = car
            lastSnapshot = snapshot
            await syncAll()
        }
    }

    func setMaintenanceEnabled(_ enabled: Bool) async {
        maintenanceEnabled = enabled
        defaults.set(enabled, forKey: Key.maintenance)
        if !enabled {
            await removePending(prefix: Key.maintenancePrefix)
        } else if masterEnabled, let car = lastCar {
            await refreshAuthorization()
            if isSystemAuthorized { await syncMaintenance(car: car, snapshot: lastSnapshot) }
        }
    }

    func setVehicleEnabled(_ enabled: Bool) async {
        vehicleEnabled = enabled
        defaults.set(enabled, forKey: Key.vehicle)
        if !enabled {
            await removePending(prefix: Key.vehiclePrefix)
        } else if masterEnabled, let car = lastCar, let snapshot = lastSnapshot {
            await refreshAuthorization()
            if isSystemAuthorized { await syncVehicleStatus(car: car, snapshot: snapshot) }
        }
    }

    // MARK: - 数据更新入口

    /// 每次车况刷新（登录、前台回来、手动刷新）后调用：同步保养与车况提醒。
    func handleSnapshotUpdate(car: Vehicle, snapshot: VehicleSnapshot) async {
        lastCar = car
        lastSnapshot = snapshot
        guard masterEnabled else { return }
        await refreshAuthorization()
        guard isSystemAuthorized else { return }
        await syncAll()
    }

    /// 保养记录新增 / 删除 / 云端同步后调用。
    func refreshMaintenance(car: Vehicle, snapshot: VehicleSnapshot?) async {
        lastCar = car
        if let snapshot { lastSnapshot = snapshot }
        guard masterEnabled, maintenanceEnabled else { return }
        await refreshAuthorization()
        guard isSystemAuthorized else { return }
        await syncMaintenance(car: car, snapshot: snapshot)
    }

    private func syncAll() async {
        guard let car = lastCar else { return }
        if maintenanceEnabled {
            await syncMaintenance(car: car, snapshot: lastSnapshot)
        }
        if vehicleEnabled, let snapshot = lastSnapshot {
            await syncVehicleStatus(car: car, snapshot: snapshot)
        }
    }

    // MARK: - 保养提醒

    private func syncMaintenance(car: Vehicle, snapshot: VehicleSnapshot?) async {
        let center = UNUserNotificationCenter.current()
        let datePrefix = Key.maintenancePrefix + "date.\(car.vin)."
        let oldIDs = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(datePrefix) }
        if !oldIDs.isEmpty { center.removePendingNotificationRequests(withIdentifiers: oldIDs) }

        let records = MaintenanceStore().load(vin: car.vin)
        guard let latest = records.first else { return }
        let now = Date()
        let name = car.name
        var urgentNotes: [String] = []
        var urgentKind = ""

        if let dueDate = latest.suggestedNextDate {
            let calendar = Calendar.current
            let dueDay = calendar.startOfDay(for: dueDate)
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: dueDay).day ?? 0
            let dueText = dueDate.formatted(date: .abbreviated, time: .omitted)
            if days < 0 {
                urgentNotes.append("已超过建议保养日期 \(abs(days)) 天（\(dueText)）")
                urgentKind += "date-over;"
            } else if days == 0 {
                urgentNotes.append("今天到期（\(dueText)）")
                urgentKind += "date-today;"
            } else if days <= 3 {
                urgentNotes.append("距建议保养日期还有 \(days) 天（\(dueText)）")
                urgentKind += "date-near;"
            }
            if let nine = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: dueDay), nine > now {
                await addCalendarReminder(
                    center: center,
                    id: datePrefix + "due",
                    title: "保养到期提醒",
                    body: "\(name) 建议今天完成保养（\(dueText)）。",
                    date: nine
                )
            }
            if let threeBefore = calendar.date(byAdding: .day, value: -3, to: dueDay),
               let nine = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: threeBefore), nine > now {
                await addCalendarReminder(
                    center: center,
                    id: datePrefix + "soon",
                    title: "保养提醒",
                    body: "\(name) 还有 3 天到建议保养日期（\(dueText)）。",
                    date: nine
                )
            }
        }

        if let nextKm = latest.suggestedNextKm,
           let currentKm = MaintenanceRecord.parseKm(snapshot?.odometerKm ?? "") {
            let remaining = nextKm - currentKm
            if remaining <= 0 {
                urgentNotes.append("已超过建议保养里程 \(abs(remaining)) km（建议 \(nextKm) km，当前 \(currentKm) km）")
                urgentKind += "km-over;"
            } else if remaining <= 500 {
                urgentNotes.append("距建议保养里程还剩 \(remaining) km（建议 \(nextKm) km）")
                urgentKind += "km-near;"
            }
        }

        guard !urgentNotes.isEmpty else { return }
        let signature = Self.dayKey(now) + "|" + urgentKind
        let storeKey = "chery.reminders.maintenance.urgent.\(car.vin)"
        guard defaults.string(forKey: storeKey) != signature else { return }
        defaults.set(signature, forKey: storeKey)
        await deliverNow(
            id: Key.maintenancePrefix + "urgent.\(car.vin)",
            title: "保养提醒",
            body: "\(name)：" + urgentNotes.joined(separator: "；")
        )
    }

    private func addCalendarReminder(center: UNUserNotificationCenter, id: String, title: String, body: String, date: Date) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    // MARK: - 车况提醒

    private func syncVehicleStatus(car: Vehicle, snapshot: VehicleSnapshot) async {
        var issues: [String] = []
        if snapshot.isLocked == false { issues.append("车辆未锁车") }
        if let window = snapshot.windowState, ["已打开", "未关闭", "部分开启"].contains(window) {
            issues.append("车窗未关闭（\(window)）")
        }
        let lowTyres = snapshot.tyres.filter { tyre in
            if tyre.warning == true { return true }
            if let kpa = tyre.pressureKPa, kpa > 0, kpa < 200 { return true }
            return false
        }
        if !lowTyres.isEmpty {
            issues.append("胎压偏低：" + lowTyres.map(\.title).joined(separator: "、"))
        }

        let signature = issues.joined(separator: "|")
        let sigKey = "chery.reminders.vehicle.signature.\(car.vin)"
        let timeKey = "chery.reminders.vehicle.time.\(car.vin)"
        guard !signature.isEmpty else {
            defaults.removeObject(forKey: sigKey)
            return
        }
        let lastSignature = defaults.string(forKey: sigKey) ?? ""
        let lastTime = defaults.object(forKey: timeKey) as? Date ?? .distantPast
        // 同一组异常 6 小时内只提醒一次，避免每次刷新都打扰；异常变化时立即提醒。
        guard signature != lastSignature || Date().timeIntervalSince(lastTime) > 6 * 3600 else { return }
        defaults.set(signature, forKey: sigKey)
        defaults.set(Date(), forKey: timeKey)
        await deliverNow(
            id: Key.vehiclePrefix + "status.\(car.vin)",
            title: "车况提醒",
            body: "\(car.name)：" + issues.joined(separator: "；")
        )
    }

    // MARK: - 通知中心操作

    private func deliverNow(id: String, title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        try? await UNUserNotificationCenter.current()
            .add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    private func removePending(prefix: String) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let pendingIDs = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
        if !pendingIDs.isEmpty { center.removePendingNotificationRequests(withIdentifiers: pendingIDs) }
        let delivered = await center.deliveredNotifications()
        let deliveredIDs = delivered.map(\.request.identifier).filter { $0.hasPrefix(prefix) }
        if !deliveredIDs.isEmpty { center.removeDeliveredNotifications(withIdentifiers: deliveredIDs) }
    }

    private static func dayKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
