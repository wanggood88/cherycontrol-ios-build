import Foundation

// This wire format deliberately contains no account tokens or BLE key material.
struct WatchButton: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var icon: String
}
struct WatchDashboard: Codable, Equatable {
    var range: String
    var electricRange: String
    var fuel: String
    var battery: String
    var pureElectric: Bool
    var locked: Bool?
    var airOn: Bool?
    var windows: String?
}
struct WatchVehicleState: Codable, Equatable {
    var version = 1
    var vehicleID: String
    var name: String
    var suffix: String
    var reportTime: String
    var receivedAt: Date
    var details: [String]
    var buttons: [WatchButton]
    var notice: String
    var dashboard: WatchDashboard? = nil
}
struct WatchRequest: Codable {
    var version = 1
    var id: UUID
    var kind: String
    var vehicleID: String
    var action: String?
    var createdAt: Date
    var configuration: String
    func permitsCommand(now: Date, vehicleID: String, configuration: String, actions: [String]) -> Bool {
        version == 1 && kind == "command" && abs(now.timeIntervalSince(createdAt)) < 60
            && self.vehicleID == vehicleID && self.configuration == configuration
            && action.map(actions.contains) == true
    }
}
struct WatchReply: Codable {
    var status: String // ready, pending, success, failure
    var message: String
    var state: WatchVehicleState?
}
enum WatchWire {
    static let key = "chery.watch.v1"
    static func pack<T: Encodable>(_ value: T) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(value) else { return [:] }
        return [key: data]
    }
    static func unpack<T: Decodable>(_ type: T.Type, _ dictionary: [String: Any]) -> T? {
        guard let data = dictionary[key] as? Data, data.count < 100_000 else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
