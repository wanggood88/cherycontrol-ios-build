import Foundation

/// Permission exposure and equipment are separate: unknown hardware remains nil.
public enum VehicleCapabilities {
  static func integerCode(_ v: JSON) -> String? {
    switch v {
    case .string(let value):
      let s = value.trimmingCharacters(in: .whitespacesAndNewlines)
      return s.range(of: #"^[0-9]+$"#, options: .regularExpression) != nil ? s : nil
    case .number(let n) where n.isFinite && n >= 0 && n <= 9007199254740991 && n.rounded() == n:
      return n == 0 ? "0" : String(format: "%.0f", n)
    default: return nil
    }
  }
  public static func zhiyunPermission(_ body: JSON, path: [String]) throws -> Bool? {
    guard (1...8).contains(path.count), path.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw CheryError.invalidInput }
    var children = body["authoriy"]["children"].array
    for segment in path {
      guard let nodes = children else { return nil }
      let matches = nodes.filter { integerCode($0["id"]) == segment.trimmingCharacters(in: .whitespacesAndNewlines) }
      guard matches.count == 1 else { return nil }
      let node = matches[0]
      switch integerCode(node["state"]) {
      case "0": return false
      case "1": children = node["children"].array
      default: return nil
      }
    }
    return true
  }
  public static func cheryPermissionListed(_ body: JSON, id: String) throws -> Bool? {
    let target = id.trimmingCharacters(in: .whitespacesAndNewlines)
    guard integerCode(.string(target)) != nil else { throw CheryError.invalidInput }
    guard let nodes = body.array, !nodes.isEmpty else { return nil }
    let ids = nodes.map { integerCode($0["id"]) }
    let count = ids.filter { $0 == target }.count
    if count == 1 { return true }
    if count > 1 || ids.contains(nil) { return nil }
    return false
  }
  public static func profile(_ vehicle: JSON, protocolName: String, permissions: JSON = .null) throws -> JSON {
    guard vehicle.object != nil, ["chery", "zhiyun0300"].contains(protocolName) else { throw CheryError.invalidInput }
    let field = protocolName == "chery" ? "powerType" : "engineType"
    let code = integerCode(vehicle[field])
    var kinds = ["2": "hybrid", "3": "fuel"]
    if protocolName == "zhiyun0300" { kinds["1"] = "electric" }
    var trunk: Bool?, listed: Bool?, opened: Bool?, closed: Bool?
    var trip: Bool?, tripManagement: Bool?, tripSettings: Bool?
    if protocolName == "zhiyun0300" {
      trunk = try zhiyunPermission(permissions, path: ["2", "205", "20502"])
      listed = try zhiyunPermission(permissions, path: ["2", "207"])
      opened = try zhiyunPermission(permissions, path: ["2", "207", "20701"])
      closed = try zhiyunPermission(permissions, path: ["2", "207", "20702"])
    } else if integerCode(vehicle["platform"]) == "2" {
      if case .bool(let value)=stspControls(permissions)["controls"]["tailgate"]["service_listed"] {listed=value}
    } else {
      let a = try cheryPermissionListed(permissions, id: "207")
      let b = try cheryPermissionListed(permissions, id: "00717")
      listed = a == true || b == true ? true : a == false && b == false ? false : nil
      let legacy = integerCode(vehicle["platform"]) == "0" || a == true
      func action(_ id: String) throws -> Bool? {
        let value = try cheryPermissionListed(permissions, id: id)
        if value == true { return true }
        if value == false && legacy { return false }
        return nil
      }
      trunk = try action("20502"); opened = try action("20701"); closed = try action("20702")
      trip = try action("105"); tripManagement = try action("40301"); tripSettings = try action("40704")
    }
    let control: JSON
    if case .bool = vehicle["supportControl"] { control = vehicle["supportControl"] } else { control = .null }
    return .object(["schema_version": .number(1), "protocol": .string(protocolName),
      "powertrain": .string(code.flatMap { kinds[$0] } ?? "unknown"), "powertrain_field": .string(field),
      "powertrain_code": code.map(JSON.string) ?? .null, "supports_remote_control": control,
      "trunk_unlock_authorized": trunk.map(JSON.bool) ?? .null,
      "electric_tailgate_control_listed": listed.map(JSON.bool) ?? .null,
      "electric_tailgate_open_authorized": opened.map(JSON.bool) ?? .null,
      "electric_tailgate_close_authorized": closed.map(JSON.bool) ?? .null,
      "electric_tailgate_hardware": .null,
      "trip_view_authorized": trip.map(JSON.bool) ?? .null,
      "trip_management_authorized": tripManagement.map(JSON.bool) ?? .null,
      "trip_settings_authorized": tripSettings.map(JSON.bool) ?? .null])
  }
}

public extension VehicleCapabilities {
  /// Pure view of getVehFuns. A listed command does not grant permission or prove hardware.
  static func stspControls(_ permissions: JSON = .null) -> JSON {
    let mapping: [String:String] = ["rapid_cool":"","rapid_heat":"","air_clean":"","high_temperature_sterilize":"","green_cabin":"","pet_mode":"","sentinel_mode":"","defense_mode":"","camping_mode":"","vehicle_power":"","phev_power":"","air_purifier":"","charging_flap":"","charging_port_lock":"00764","nap_mode":"","battery_preheat":"","charge_limit":"00784","charge_schedule":"00720","travel_schedule":"00810","welcome_light":"","low_beam":"","vehicle_inspection":"","cab_overheat":"","remote_start":"00779","power_doors":"","scene_control":"","front_defrosting":"00657","lock":"00623","engine":"00779","air":"1010","window":"00715","tailgate":"00717","find_car":"00625","sunroof":"00714","charge_start_stop_control":"00749","steering_wheel_control":"00718","seat":"00719"]
    let rows=permissions["funs"].array
    var ids=Set<String>(); var valid = rows?.isEmpty == false
    for row in rows ?? [] {
      guard case .string(let code)=row["cmdCode"], code.range(of:"^[A-Za-z0-9]+$",options:.regularExpression) == code.startIndex..<code.endIndex, !ids.contains(code) else {valid=false;break}
      ids.insert(code)
    }
    var controls:[String:JSON]=[:]
    for (action,code) in mapping {
      controls[action] = .object(["sdk_supported":.bool(true),"service_listed":valid && !code.isEmpty ? .bool(ids.contains(code)):.null,
        "account_authorized":.null,"hardware":.null,"executable":.null,"permission_code":code.isEmpty ? .null:.string(code)])
    }
    return .object(["schema_version":.number(1),"platform":.string("2"),"controls":.object(controls)])
  }
}
