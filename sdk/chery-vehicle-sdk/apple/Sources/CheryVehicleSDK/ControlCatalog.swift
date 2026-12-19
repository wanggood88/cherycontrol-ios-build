import Foundation

public final class ControlField: Codable, @unchecked Sendable {
  public let type: String
  public let required: Bool
  public let items: ControlField?
  public let fields: [String: ControlField]?
  public let defaultValue: JSON?
  public let enumValues: [String]?
  enum CodingKeys: String, CodingKey { case type, required, items, fields; case defaultValue = "default"; case enumValues = "enum" }
}
public struct ControlDefinition: Codable, Sendable {
  public let name, label, path, notes: String
  public let fields: [String: ControlField]
  public let constants: [String: JSON]
  public let branches: [String:[String]]?
}
public enum ControlCatalog {
  private struct Manifest: Decodable { let controls: [String:ControlDefinition] }
  public static let definitions: [String:ControlDefinition] = {
    let url = Bundle.module.url(forResource:"control_catalog",withExtension:"json")!
    return try! JSONDecoder().decode(Manifest.self,from:Data(contentsOf:url)).controls
  }()
  /// Offline validation for configuration editors; never submits or fetches a vehicle.
  public static func validatedParameters(action: String, parameters: [String: JSON], platform: String) throws -> [String: JSON] {
    let prepared = try prepare(action, parameters)
    if platform == "2" { _ = try STSP.control(action, params: prepared); return prepared }
    try Routes.validate(action, prepared)
    if platform == "1" { _ = try DTSP.command(action, prepared) }
    else if platform != "0" { throw CheryError.unsupported }
    return prepared
  }
  static var paths: [String:String] { definitions.mapValues { $0.path } }
  static func prepare(_ action: String, _ params: [String:JSON]) throws -> [String:JSON] {
    guard let spec = definitions[action] else { throw CheryError.unsupported }
    var out = params
    for (k,v) in spec.constants {
      guard out[k] == nil || out[k] == v else { throw CheryError.invalidInput }
      out[k] = v
    }
    for (trigger,allowed) in spec.branches ?? [:] {
      if out[trigger] != nil && out[trigger] != .null && out.contains(where: { !allowed.contains($0.key) && $0.value != .null }) { throw CheryError.invalidInput }
    }
    let prepared = try object(out, fields:spec.fields)
    if action == "seat" { try SeatControl.validate(prepared) }
    return prepared
  }
  private static func object(_ input: [String:JSON], fields: [String:ControlField]) throws -> [String:JSON] {
    guard Set(input.keys).isSubset(of:Set(fields.keys)) else { throw CheryError.invalidInput }
    var out: [String:JSON] = [:]
    for (k,field) in fields {
      var v = input[k]
      if v == nil || v == .null { v = field.defaultValue }
      guard let v, v != .null else { if field.required { throw CheryError.invalidInput }; continue }
      out[k] = try value(v, field:field)
    }
    return out
  }
  private static func value(_ input: JSON, field: ControlField) throws -> JSON {
    if let enums = field.enumValues, !enums.contains(input.text) { throw CheryError.invalidInput }
    switch (field.type,input) {
    case ("string",.string): return input
    case ("integer",.number(let n)) where n.isFinite && n.rounded() == n: return input
    case ("object",.object(let d)): return .object(try object(d,fields:field.fields ?? [:]))
    case ("array",.array(let a)): if let item = field.items { return .array(try a.map { try value($0,field:item) }) }; return input
    default: throw CheryError.invalidInput
    }
  }
}
