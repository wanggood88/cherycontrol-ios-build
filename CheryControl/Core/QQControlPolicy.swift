import Foundation
import CheryVehicleSDK

public enum QQControlPolicy {
    public static let actions: Set<VehicleAction> = [.lock, .unlock, .windowOpen, .windowClose, .windowVent, .airOn, .airOff]
    public static func action(_ action: VehicleAction, temperature: Int, minutes: Int) throws -> String {
        guard actions.contains(action) else { throw CheryError.unsupported }
        if action == .airOn && (temperature != 25 || minutes != 5) {
            throw VehicleShortcutError("QQ 当前开启空调固定为 25℃、5 分钟，暂不支持自定义温度和时长。")
        }
        switch action {
        case .lock: return "lock"
        case .unlock: return "unlock"
        case .windowOpen: return "window_open"
        case .windowClose: return "window_close"
        case .windowVent: return "window_vent"
        case .airOn: return "air_on"
        case .airOff: return "air_off"
        default: throw CheryError.unsupported
        }
    }
}
public struct QQChargePlan {
    public let start: String, end: String
    public let weekdays: [Int]
    public let enabled: Bool, planEnabled: Bool
    public init(parameters: [String: JSON]) throws {
        guard Set(parameters.keys) == Set(["start", "end", "weekdays", "enabled", "planEnabled"]),
              case .string(let start) = parameters["start"], case .string(let end) = parameters["end"],
              case .bool(let enabled) = parameters["enabled"], case .bool(let planEnabled) = parameters["planEnabled"],
              let days = parameters["weekdays"]?.array else { throw CheryError.invalidInput }
        let numbers = try days.map { value -> Int in
            guard case .number(let number) = value, number.isFinite, (1...7).contains(number), number.rounded() == number else { throw CheryError.invalidInput }
            return Int(number)
        }
        guard !numbers.isEmpty, Set(numbers).count == numbers.count, start.utf8.count == 5, end.utf8.count == 5,
              start.range(of: "^(?:[01][0-9]|2[0-3]):[0-5][0-9]$", options: .regularExpression) != nil,
              end.range(of: "^(?:[01][0-9]|2[0-3]):[0-5][0-9]$", options: .regularExpression) != nil,
              start != end else { throw CheryError.invalidInput }
        self.start = start; self.end = end; weekdays = numbers; self.enabled = enabled; self.planEnabled = planEnabled
    }
}
