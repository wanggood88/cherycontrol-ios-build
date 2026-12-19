import Foundation

internal enum Routes {
  static let read: Set<String> = [
    "/asd/v1/baseData/vehicle/permissions", "/asd/v1/rt/data", "/asd/v1/vehicle/charge",
    "/asd/v1/vehicle/drive/record", "/asd/v1/vehicle/drive/record/day",
    "/asd/v1/vehicle/drive/record/last", "/asd/v1/vehicle/drive/record/last/detail",
    "/asd/v1/vehicle/drive/record/state", "/asd/v1/vehicle/inspection", "/asd/v1/vehicle/location",
    "/asd/v1/vehicle/theft", "/asd/v1/vehicle/travel",
  ]
  static var controls: [String:String] { ControlCatalog.paths }
  static func validate(_ action: String, _ p: [String: JSON]) throws {
    guard !["vin", "seq", "clientType"].contains(where: { p[$0] != nil }) else {
      throw CheryError.invalidInput
    }
    if ["engine", "window", "tailgate"].contains(action) && !(action == "window" && p["controlType"] == nil) {
      guard case .string(let value) = p["controlType"],
        (action == "window" ? ["0", "1", "2"] : ["0", "1"]).contains(value)
      else { throw CheryError.invalidInput }
    }
    let timed =
      (action == "engine" && p["controlType"] == .string("1"))
      || (action == "air" && p["airControlType"] == .string("1"))
      || (action == "front_windshield" && p["frontWindshieldHeat"] == .string("1"))
      || (action == "seat" && p["times"] != nil)
    if timed {
      if action == "air" {
        guard case .string(let t) = p["times"],
          t.range(of: "^[0-9]+$", options: .regularExpression) != nil, let n = Int(t), n > 0
        else { throw CheryError.invalidInput }
      } else {
        guard case .number(let n) = p["times"], n > 0, n.rounded() == n else {
          throw CheryError.invalidInput
        }
      }
    }
    if action == "sunroof" {
      guard case .string = p["skylightType"], case .string = p["controlType"] else {
        throw CheryError.invalidInput
      }
    }
  }
}
