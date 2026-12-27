import Foundation

public enum ZhiyunResponses {
  public static func state(_ raw: JSON) -> JSON {
    func flag(_ v: JSON) -> String {
      switch v {
      case .string(let s): return s.trimmingCharacters(in: .whitespacesAndNewlines)
      case .number(let n) where n == 0 || n == 1: return n == 0 ? "0" : "1"
      default: return ""
      }
    }
    func enumeration(_ key: String, _ values: [String: String]) -> JSON { .string(values[flag(raw[key])] ?? "unknown") }
    func metric(_ key: String, percent: Bool = false) -> JSON { VehicleEnergy.number(raw[key], percent: percent).map(JSON.number) ?? .null }
    let online: JSON = flag(raw["online"]) == "0" ? .bool(false) : flag(raw["online"]) == "1" ? .bool(true) : .null
    var time = JSON.null
    if case .string(let v) = raw["time"], !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { time = .string(v) }
    var avgFuel: JSON = .null
    for key in ["averageFuel", "avgFuelConsumption", "averageFuelConsumption"] {
      if let n = VehicleEnergy.number(raw[key], percent: false) { avgFuel = .number(n); break }
    }
    var values: [String: JSON] = ["schema_version": .number(1), "protocol": .string("zhiyun0300"), "data_time": time, "online": online,
      "door_lock": enumeration("doorLock", ["0": "locked", "1": "unlocked"]),
      "engine": enumeration("engineState", ["0": "off", "1": "on"]),
      "air": enumeration("airState", ["0": "off", "1": "on"]),
      "odometer": metric("odometer"), "fuel_percent": metric("oilSurplus", percent: true), "remaining_range": metric("mileageSurplus"),
      "average_fuel": avgFuel]
    values.merge(raw.energy.values) { _, new in new }
    return .object(values)
  }
}
public extension ZhiyunReceipt {
  var normalized: JSON {
    let canonical: String
    switch status {
    case .succeeded: canonical = "success"
    case .failed: canonical = "failed"
    case .pending: canonical = "pending"
    case .requiresVehicleConfirmation: canonical = "requires_vehicle_confirmation"
    }
    let vehicle = ZhiyunResponses.state(state)
    return .object(["schema_version": .number(1), "protocol": .string("zhiyun0300"), "status": .string(canonical),
      "result_code": .string(result), "message": .string(message), "data_time": vehicle["data_time"],
      "succeeded": .bool(status == .succeeded), "requires_vehicle_confirmation": .bool(status == .requiresVehicleConfirmation), "vehicle_state": vehicle])
  }
}
public extension ZhiyunError {
  var normalized: JSON {
    let kind: String, code: String, message: String
    switch self {
    case .service(let c, let m): kind = "service"; code = c; message = m
    case .uncertain: kind = "uncertain"; code = ""; message = ""
    case .unresolved: kind = "unresolved"; code = ""; message = ""
    case .deadline: kind = "deadline"; code = ""; message = ""
    }
    return .object(["schema_version": .number(1), "protocol": .string("zhiyun0300"), "status": .string("error"), "error_kind": .string(kind), "code": .string(code), "message": .string(message), "automatic_retry": .bool(false)])
  }
}
public extension ZhiyunClient {
  func normalizedVehicleState(vin: String) async throws -> JSON {
    let raw = try await vehicleState(vin: vin)
    guard raw["vin"].text == vin else { throw CheryError.protocolError }
    return ZhiyunResponses.state(raw)
  }
}
