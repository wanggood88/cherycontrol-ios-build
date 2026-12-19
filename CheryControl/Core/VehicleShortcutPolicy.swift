import Foundation

public struct VehicleShortcutError: LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public enum VehicleShortcutPolicy {
    public static func vehicle(id: String, from vehicles: [Vehicle]) throws -> Vehicle {
        guard let car = vehicles.first(where: { $0.controlID == id }) else {
            throw VehicleShortcutError("该车辆已不在当前账号下，请重新选择车辆。")
        }
        guard car.supportsRemoteControl else { throw VehicleShortcutError("当前车辆平台暂不支持此功能。") }
        return car
    }
    public static func validate(temperature: Int, minutes: Int) throws {
        guard (16...30).contains(temperature), (5...30).contains(minutes) else {
            throw VehicleShortcutError("空调温度需为 16～30℃，时长需为 5～30 分钟。")
        }
    }
    public static func summary(_ state: VehicleSnapshot, car: Vehicle) -> String {
        let lock = state.isLocked.map { $0 ? "已锁车" : "未锁车" } ?? "锁车状态未知"
        let engine = car.isPureElectric ? "纯电车型" : state.isEngineRunning.map { $0 ? "发动机运行中" : "发动机已停止" } ?? "发动机状态未知"
        let air = state.isAirOn.map { $0 ? "空调已开启" : "空调已关闭" } ?? "空调状态未知"
        let windows = state.windowState.map { "车窗" + $0 } ?? "车窗状态未知"
        let energy = state.hasElectricEnergy ? "动力电池 \(state.batteryPercent)%，纯电续航 \(state.electricRangeKm) 公里。" : ""
        if car.isPureElectric {
            return "\(car.name)，VIN 尾号 \(car.shortVIN)：\(lock)，\(air)，\(windows)。电量 \(state.batteryPercent)%，纯电续航 \(state.electricRangeKm) 公里，里程 \(state.odometerKm) 公里。云端上报时间：\(state.updatedAt)，请以车辆实际状态为准。"
        }
        return "\(car.name)，VIN 尾号 \(car.shortVIN)：\(lock)，\(engine)，\(air)，\(windows)。续航 \(state.rangeKm) 公里，油量 \(state.fuelPercent)%，里程 \(state.odometerKm) 公里。\(energy)云端上报时间：\(state.updatedAt)，请以车辆实际状态为准。"
    }
}
