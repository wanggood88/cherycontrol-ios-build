import Foundation

public enum HomeCanvasFields {
    public static let names: [String: String] = {
        var names = ["model": "车辆名称", "provider": "车辆平台", "powertrain": "动力类型", "lock": "车锁", "air": "空调", "engine": "发动机", "windows": "车窗", "range": "续航 km", "fuel": "油量 %", "battery": "动力电池电量 %", "electricRange": "纯电续航 km", "odometer": "总里程 km", "average": "平均油耗 L/100km", "time": "车况时间"]
        for (key, title) in [("frontLeft", "左前"), ("frontRight", "右前"), ("backLeft", "左后"), ("backRight", "右后")] {
            names[key + "Pressure"] = title + "胎压 bar"; names[key + "Temperature"] = title + "胎温 ℃"
            names[key + "Door"] = title + "车门"; names[key + "Window"] = title + "车窗"
        }
        names["trunk"] = "尾箱"
        return names
    }()
    public static func values(car: Vehicle, snapshot s: VehicleSnapshot) -> [String: String] {
        func state(_ value: Bool?, yes: String, no: String) -> String { value.map { $0 ? yes : no } ?? "未知" }
        var result = ["model": car.name, "provider": car.platformLabel, "powertrain": car.powertrainLabel ?? "未上报", "lock": state(s.isLocked, yes: "已锁车", no: "未锁车"), "air": state(s.isAirOn, yes: "已开启", no: "已关闭"), "engine": state(s.isEngineRunning, yes: "已启动", no: "已熄火"), "windows": s.windowState ?? "未知", "range": s.rangeKm, "fuel": s.fuelPercent, "battery": s.batteryPercent, "electricRange": s.electricRangeKm, "odometer": s.odometerKm, "average": s.averageFuelConsumption, "time": s.updatedAt]
        for reading in s.tyres {
            result[reading.id + "Pressure"] = reading.pressureText(unit: .bar)
            result[reading.id + "Temperature"] = reading.temperatureCelsius.map { String(format: "%.1f", $0) } ?? "—"
        }
        for reading in s.closureReadings {
            result[reading.kind == .trunk ? "trunk" : reading.id] = reading.state == .unknown ? "未知" : reading.label
        }
        for key in names.keys where result[key] == nil { result[key] = "—" }
        return result
    }
}
