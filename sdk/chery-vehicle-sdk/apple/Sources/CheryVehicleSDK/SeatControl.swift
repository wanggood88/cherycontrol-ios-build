import Foundation

/// SeatControl grades differ from AirControl's linked seat fields.
enum SeatControl {
  static let heating = [("mSeatHeating","LEFTHEAT"),("pSeatHeating","RIGHTHEAT"),("blSeatHeating","BACKLEFTHEAT"),("bmSeatHeating","BACKMIDDLEHEAT"),("brSeatHeating","BACKRIGHTHEAT")]
  static let ventilation = [("mSeatAiry","LEFTBLOW"),("pSeatAiry","RIGHTBLOW")]
  static let dtspNames = ["mSeatHeating":"dSeatHeatingState","pSeatHeating":"pSeatHeatingState","blSeatHeating":"lSeatHeatingState2","bmSeatHeating":"mSeatHeatingState2","brSeatHeating":"rSeatHeatingState2","mSeatAiry":"dSeatVentilateState","pSeatAiry":"pSeatVentilateState","blSeatAiry":"lSeatVentilateState2","bmSeatAiry":"mSeatVentilateState2","brSeatAiry":"rSeatVentilateState2"]
  static func validate(_ params:[String:JSON]) throws {
    guard params.keys.contains(where: { $0 != "times" }) else { throw CheryError.invalidInput }
    for (key,value) in params where key != "times" {
      guard ControlCatalog.definitions["seat"]?.fields[key] != nil,
        case .string(let text) = value, let grade=Int(text), String(grade)==text,
        (0...(key.hasPrefix("thr") ? 4:3)).contains(grade) else { throw CheryError.invalidInput }
    }
    if let time=params["times"] { guard case .number(let n)=time, n.isFinite, n.rounded()==n, n>0 else {throw CheryError.invalidInput} }
  }
  static func dtsp(_ params:[String:JSON]) throws -> (String,[String:JSON]) {
    guard Set(params.keys).isSubset(of:Set(dtspNames.keys).union(["times"])) else {throw CheryError.unsupported}
    try validate(params)
    return ("/cheryAppControl/vehicleRemoteControl/vehicleCommand/airState",Dictionary(uniqueKeysWithValues:params.map { (dtspNames[$0.key] ?? "airTime", $0.key == "times" ? .string($0.value.text) : $0.value) }))
  }
  static func stsp(_ params:[String:JSON]) throws -> JSON {
    let heat=Set(heating.map{$0.0}), vent=Set(ventilation.map{$0.0})
    guard Set(params.keys).isSubset(of:heat.union(vent).union(["times"])), !(params.keys.contains(where:heat.contains) && params.keys.contains(where:vent.contains)) else {throw CheryError.unsupported}
    try validate(params)
    let isHeat=params.keys.contains(where:heat.contains)
    var command:[String:JSON] = ["code":.string(isHeat ? "SEAT_HEATING":"SEAT_VEN"),"value":.number(1)]
    if isHeat && heating.allSatisfy({params[$0.0] == .string("0")}) {command["value"] = .number(2)}
    else {command["extCmd"] = .array((isHeat ? heating:ventilation).compactMap { key,code in
      guard let text=params[key]?.text, let grade=Double(text) else {return nil}
      return .object(["code":.string(code),"value":.number(grade == 0 ? 8:grade)])
    })}
    return .object(command)
  }
}
