import Foundation
import CheryVehicleSDK

/// Only features with confirmed, human-readable parameters enter the app library.
/// Raw scene arrays and power-door enums deliberately have no editable protocol fields.
public enum STSPFeatureOptions {
    public static let prefix = "stspFeature:"
    public static let switches: [String: String] = [
        "rapid_cool":"快速降温", "rapid_heat":"快速升温", "air_clean":"座舱清洁",
        "high_temperature_sterilize":"高温杀菌", "green_cabin":"健康座舱", "pet_mode":"宠物模式",
        "sentinel_mode":"哨兵模式", "defense_mode":"防御模式", "camping_mode":"露营模式",
        "vehicle_power":"整车电源", "phev_power":"混动电源", "air_purifier":"空气净化",
        "charging_flap":"充电口盖", "charging_port_lock":"充电枪锁", "nap_mode":"小憩模式",
        "battery_preheat":"电池预热", "low_beam":"近光灯"
    ]
    public static let names: [String: String] = switches.merging([
        "charge_limit":"充电上限", "welcome_light":"迎宾灯效", "vehicle_inspection":"车辆自检"
    ]) { first, _ in first }
    public static func feature(_ action: String) -> String? {
        guard action.hasPrefix(prefix) else { return nil }
        let name = String(action.dropFirst(prefix.count))
        return names[name] == nil ? nil : name
    }
    public static let definitions: [String: ControlDefinition] = {
        var result: [String: ControlDefinition] = [:]
        for (feature, title) in names {
            var fields: [String: Any] = [:]
            if switches[feature] != nil || feature == "welcome_light" {
                fields["enabled"] = ["type":"integer", "required":true]
            }
            if feature == "charge_limit" { fields["soc"] = ["type":"integer", "required":true] }
            if feature == "welcome_light" { fields["mode"] = ["type":"integer", "required":false] }
            let data = try! JSONSerialization.data(withJSONObject: ["name":feature,"label":title,"path":"", "notes":"", "fields":fields,"constants":[:]] as [String: Any])
            result[prefix + feature] = try! JSONDecoder().decode(ControlDefinition.self, from: data)
        }
        return result
    }()
    public static func choices(action: String, key: String) -> [(String, String)]? {
        guard let feature = feature(action) else { return nil }
        if key == "enabled" {
            if feature == "charging_flap" { return [("0","关闭口盖"),("1","打开口盖")] }
            if feature == "charging_port_lock" { return [("0","解锁充电枪"),("1","锁定充电枪")] }
            return [("0","关闭"),("1","开启")]
        }
        if key == "soc" { return (0...100).map { (String($0), "\($0)%") } }
        if key == "mode" { return (1...3).map { (String($0), "灯效方案\($0)") } }
        return nil
    }
    public static func normalized(_ parameters: [String: JSON], action: String) -> [String: JSON] {
        var result = parameters
        if feature(action) == "welcome_light", parameters["enabled"] == .number(0) { result.removeValue(forKey: "mode") }
        return result
    }
    public static func hint(_ action: String) -> String? {
        guard let feature = feature(action) else { return nil }
        if feature == "charge_limit" { return "设置充电上限可能立即启动充电，请确认车辆及充电连接状态。" }
        if feature == "high_temperature_sterilize" { return "高温杀菌前请确保车内无人、无宠物及不耐高温物品。" }
        return "仅适用于具备此功能的 STSP 车型。开启模式可能联动空调或整车电源；以车辆实际配置和厂商限制为准。"
    }
}
