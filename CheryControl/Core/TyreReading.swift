import Foundation
import CheryVehicleSDK

public enum TyrePressureUnit: String, CaseIterable, Sendable { case kPa, bar }
public struct TyreReading: Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let pressureKPa: Double?
    public let temperatureCelsius: Double?
    public var warning: Bool? = nil
    public var hasData: Bool { pressureKPa != nil || temperatureCelsius != nil }
    public func pressureText(unit: TyrePressureUnit) -> String {
        guard let pressureKPa else { return "—" }
        if unit == .bar { return String(format: "%.1f", pressureKPa / 100) }
        return String(format: "%.1f", pressureKPa)
    }
    public var temperatureText: String {
        guard let temperatureCelsius else { return "— ℃" }
        return String(format: "%.0f ℃", temperatureCelsius)
    }
    public static func from(_ json: JSON, protocolName: String) -> [Self] {
        guard let health = try? VehicleHealth.normalize(json, protocolName: protocolName), let rows = health["tyres"].array else { return from(json) }
        let names = ["front_left": ("frontLeft", "左前"), "front_right": ("frontRight", "右前"), "rear_left": ("backLeft", "左后"), "rear_right": ("backRight", "右后")]
        return rows.compactMap { row in
            guard let name = names[row["position"].text] else { return nil }
            func number(_ key: String) -> Double? { if case .number(let value) = row[key], value.isFinite { return value }; return nil }
            var reading = Self(id: name.0, title: name.1, pressureKPa: number("pressure_kpa"), temperatureCelsius: number("temperature_c"))
            if case .bool(let warning) = row["warning"] { reading.warning = warning }
            return reading
        }
    }
    public static func from(_ json: JSON) -> [Self] {
        let fields = [
            ("frontLeft", "左前", "leftFrontTyrekPa", "lFrontTyreTemp", "lFrontTyre"),
            ("frontRight", "右前", "rightFrontTyrekPa", "rFrontTyreTemp", "rFrontTyre"),
            ("backLeft", "左后", "leftRearTyrekPa", "lRearTyreTemp", "lRearTyre"),
            ("backRight", "右后", "rightRearTyrekPa", "rRearTyreTemp", "rRearTyre")
        ]
        func number(_ field: String, range: ClosedRange<Double>) -> Double? {
            let raw = json[field].text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.lowercased().hasPrefix("0x"), let value = Double(raw),
                  value.isFinite, range.contains(value) else { return nil }
            return value
        }
        return fields.map { id, title, pressure, temperature, legacyBar in
            // Legacy l/r Front/Rear Tyre fields use bar in the diagnostic sample.
            // Prefer the explicit kPa field, including when it reports an invalid value;
            // never replace that value with a possibly stale legacy reading.
            let kPa: Double?
            if json[pressure] != .null {
                kPa = number(pressure, range: 0...1000)
            } else {
                switch json["tyreUnit"].text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
                case "kpa": kPa = number(legacyBar, range: 0...1000)
                case "bar", "": kPa = number(legacyBar, range: 0...6).map { $0 * 100 }
                default: kPa = nil
                }
            }
            return Self(id: id, title: title, pressureKPa: kPa, temperatureCelsius: number(temperature, range: -60...150))
        }
    }
}
