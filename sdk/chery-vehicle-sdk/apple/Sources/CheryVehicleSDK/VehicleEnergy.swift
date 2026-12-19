import Foundation

/// Traction battery SOC and electric range. Zero is valid; missing/invalid fields remain nil.
public struct VehicleEnergy: Codable, Equatable, Sendable {
  public let batteryPercent: Double?
  public let electricRange: Double?
  private enum CodingKeys: String, CodingKey {
    case batteryPercent = "battery_percent", electricRange = "electric_range"
  }
  public init(state: JSON) {
    batteryPercent = Self.number(state["electricitySurplus"], percent: true)
    electricRange = Self.number(state["electricitymileage"], percent: false)
      ?? Self.number(state["pureElectricRange"], percent: false)
  }
  static func number(_ value: JSON, percent: Bool) -> Double? {
    let number: Double
    switch value {
    case .number(let v): number = v
    case .string(let v):
      let s = v.trimmingCharacters(in: .whitespacesAndNewlines)
      guard s.range(of: #"^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)$"#, options: .regularExpression) != nil, let n = Double(s) else { return nil }
      number = n
    default: return nil
    }
    guard number.isFinite, number >= 0, !percent || number <= 100 else { return nil }
    if !percent && [65535.0, 4294967295.0, 281474976710655.0].contains(number) { return nil }
    return number
  }
  public var values: [String: JSON] {
    ["battery_percent": batteryPercent.map(JSON.number) ?? .null,
     "electric_range": electricRange.map(JSON.number) ?? .null]
  }
  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(batteryPercent, forKey: .batteryPercent)
    try c.encode(electricRange, forKey: .electricRange)
  }
}
public extension JSON {
  /// Available directly on CheryClient.state() raw JSON. Original raw fields are unchanged.
  var energy: VehicleEnergy { VehicleEnergy(state: self) }
}
