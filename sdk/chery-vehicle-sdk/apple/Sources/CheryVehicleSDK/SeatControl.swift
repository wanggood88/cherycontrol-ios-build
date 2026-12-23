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
    // DTSP 的 airState 接口把座椅当作空调子命令：官方客户端会同时带上
    // airType / airState / airTemperature / airTime，缺任何一个都会被云端 401 拒绝。
    let level = params.compactMap { key, value -> Int? in
      guard key != "times", dtspNames[key] != nil, case .string(let text) = value else { return nil }
      return Int(text)
    }.max() ?? 0
    var body: [String:JSON] = ["airType": .number(1), "airState": .number(level > 0 ? 1 : 0),
                               "airTemperature": .string("22.0"), "airTime": .string("15")]
    for (key, value) in params where key != "times" {
      guard let name = dtspNames[key] else { throw CheryError.unsupported }
      body[name] = value
    }
    return ("/cheryAppControl/vehicleRemoteControl/vehicleCommand/airState", body)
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
