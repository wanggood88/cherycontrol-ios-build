import Foundation

/// Local display names are keyed by full VIN and never change command routing.
public struct VehicleAliases {
    private let defaults: UserDefaults
    private let key = "chery.vehicleAliases"
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    public func alias(vin: String) -> String? { defaults.dictionary(forKey: key)?[vin] as? String }
    public func name(vin: String, fallback: String) -> String { alias(vin: vin) ?? fallback }
    public func set(_ value: String, vin: String) {
        var values = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        let trimmed = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
        values[vin] = trimmed.isEmpty ? nil : trimmed
        defaults.set(values, forKey: key)
    }
}
