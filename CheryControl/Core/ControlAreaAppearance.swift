import Foundation

public struct ControlAreaAppearance: Codable, Equatable, Sendable {
    public var spacing: Double = 12
    public var rowHeight: Double = 26
    public var cornerRadius: Double = 20
    public var padding: Double = 12
    public var fontSize: Double = 17
    public var showIcons = true
    public var showHints = true
    public var centered = false
    public init() {}
    public var clamped: Self {
        var result = self
        func bounded(_ value: Double, _ lower: Double, _ upper: Double, _ fallback: Double) -> Double {
            value.isFinite ? min(upper, max(lower, value)) : fallback
        }
        result.spacing = bounded(spacing, 4, 24, 12)
        result.rowHeight = bounded(rowHeight, 20, 50, 26)
        result.cornerRadius = bounded(cornerRadius, 0, 36, 20)
        result.padding = bounded(padding, 4, 24, 12)
        result.fontSize = bounded(fontSize, 12, 24, 17)
        return result
    }
    public static func decode(_ data: Data) -> Self { ((try? JSONDecoder().decode(Self.self, from: data)) ?? Self()).clamped }
}

public enum ControlCategory: String, CaseIterable, Identifiable, Sendable {
    case body, comfort, energy, security, plans, system
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .body: return "车门与车窗"
        case .comfort: return "空调与舒适"
        case .energy: return "动力与充电"
        case .security: return "寻车与安防"
        case .plans: return "预约与出行"
        case .system: return "车辆维护与其他"
        }
    }
    public var icon: String {
        switch self {
        case .body: return "car.side"
        case .comfort: return "fan.fill"
        case .energy: return "bolt.car"
        case .security: return "shield.lefthalf.filled"
        case .plans: return "calendar"
        case .system: return "gearshape"
        }
    }
    public static func category(for action: String) -> Self {
        if let feature = STSPFeatureOptions.feature(action) {
            if ["charging_flap", "charging_port_lock", "charge_limit", "battery_preheat", "vehicle_power", "phev_power"].contains(feature) { return .energy }
            if ["sentinel_mode", "defense_mode", "welcome_light", "low_beam"].contains(feature) { return .security }
            return feature == "vehicle_inspection" ? .system : .comfort
        }
        if action == ConfiguredControl.qqChargingPageAction { return .plans }
        if action.contains("appointment") || action.contains("appoint") || action.contains("reservation") || action.contains("booking") || action == "ota_upgrade_plan" { return .plans }
        if action.contains("basic:") {
            let key = String(action.dropFirst(6))
            if ["engineStart", "engineStop"].contains(key) { return .energy }
            if ["airOn", "airOff"].contains(key) { return .comfort }
            if key == "findCar" { return .security }
            return .body
        }
        if action.hasPrefix("zhiyun:") { return .body }
        if ["lock", "back_lock_control", "tailgate", "sunroof", "sun_shade_control", "window", "front_trunk_control", "frunk_control", "glove_box_control"].contains(action) { return .body }
        if ["air", "seat", "heating_control", "cooling_control", "front_windshield", "rear_window_defrosting", "steering_wheel_control", "refrigerator_control", "fridge_door", "pet_mode", "warm_power"].contains(action) { return .comfort }
        if action.contains("charge") || action.contains("charging") || action.contains("battery") || ["engine", "voltage", "supply_power_supply", "vehicle_start_control", "vehicle_temp_start"].contains(action) { return .energy }
        if action.contains("sentinel") || action.contains("theft") || action.contains("eagle_eye") || ["find_car", "low_beam_control", "welcome_light_control"].contains(action) { return .security }
        if ["appointment_travel", "vehicle_standby", "quick_go_home", "receive_visitors"].contains(action) { return .plans }
        return .system
    }
}
