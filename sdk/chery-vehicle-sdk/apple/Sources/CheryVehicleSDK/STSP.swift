import Foundation
import CommonCrypto
import Security

public struct STSPError: Error, Sendable {
  public let code: String, serverMessage: String, extMessage: String
}
struct STSP {
  var binding: [String] = []
  var auth: JSON = .null
  static func settings() throws -> JSON {
    guard let url = Bundle.module.url(forResource: "stsp_defaults", withExtension: "json") else { throw CheryError.unsupported }
    return try JSON.parse(String(decoding: Data(contentsOf: url), as: UTF8.self))
  }
  static func base64(_ value: String) -> Data? {
    let scalars = value.unicodeScalars.filter { ![UInt32(9), 10, 13, 32].contains($0.value) }
    return Data(base64Encoded: String(String.UnicodeScalarView(scalars)))
  }
  static func publicKey(_ config: JSON) throws -> SecKey {
    guard let data = Data(base64Encoded: config["public_key_base64"].text),
      let key = SecKeyCreateWithData(data as CFData, [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary, nil), SecKeyGetBlockSize(key) == 256 else { throw CheryError.protocolError }
    return key
  }
  static func rsa(_ text: String, config: JSON) throws -> String {
    let key = try publicKey(config)
    guard let data = SecKeyCreateEncryptedData(key, .rsaEncryptionPKCS1, Data(text.utf8) as CFData, nil) else { throw CheryError.protocolError }
    return (data as Data).base64EncodedString()
  }
  static func recover(_ encoded: String, config: JSON) throws -> JSON {
    guard let raw = base64(encoded), !raw.isEmpty, raw.count % 256 == 0 else { throw CheryError.protocolError }
    let key = try publicKey(config)
    var out = Data()
    for i in stride(from: 0, to: raw.count, by: 256) {
      guard let transformed = SecKeyCreateEncryptedData(key, .rsaEncryptionRaw, raw.subdata(in: i..<i+256) as CFData, nil) else { throw CheryError.protocolError }
      let block = [UInt8](transformed as Data)
      guard block.count == 256, block[0] == 0, block[1] == 1,
        let end = block[2...].firstIndex(of: 0), end >= 10,
        block[2..<end].allSatisfy({ $0 == 255 }) else { throw CheryError.protocolError }
      out.append(contentsOf: block[(end+1)...])
    }
    guard let text = String(data: out, encoding: .utf8) else { throw CheryError.protocolError }
    return try JSON.parse(text)
  }
  static func aesKey(_ value: String) -> Data {
    var digest = [UInt8](repeating: 0, count: 16)
    let input = Data(value.utf8)
    _ = input.withUnsafeBytes { CC_MD5($0.baseAddress, CC_LONG(input.count), &digest) }
    return Data(digest.map { String(format: "%02x", $0) }.joined().dropFirst(8).prefix(16).utf8)
  }
  static func aes(_ input: Data, key: Data, encrypt: Bool) throws -> Data {
    guard key.count == 16 else { throw CheryError.protocolError }
    var output = Data(count: input.count + 16), count = 0
    let capacity = output.count
    let status = output.withUnsafeMutableBytes { o in input.withUnsafeBytes { i in key.withUnsafeBytes { k in
      CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding | kCCOptionECBMode), k.baseAddress, key.count, nil, i.baseAddress, input.count, o.baseAddress, capacity, &count)
    } } }
    guard status == kCCSuccess else { throw CheryError.protocolError }
    output.count = count
    return output
  }
  static func wire(path: String, body: JSON, config: JSON, key: Data?) throws -> JSON {
    let app = config["app_id"].text, plain = try body.compact()
    let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyyMMddHHmmss"
    let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
    var fields: [String: JSON] = ["apiCode": .string(path), "appId": .string(app), "body": .string(plain), "randomstr": .string(String((0..<32).map { _ in alphabet.randomElement()! })), "transationid": .string(app + formatter.string(from: Date()) + (0..<8).map { _ in String(Int.random(in: 0...9)) }.joined()), "timestamp": .string(String(Int64(Date().timeIntervalSince1970 * 1000)))]
    let canonical = fields.keys.sorted().map { $0 + "=" + fields[$0]!.text.trimmingCharacters(in: .whitespacesAndNewlines) + "&" }.joined() + "secretKey=" + config["app_secret"].text
    var digest = [UInt8](repeating: 0, count: 32)
    let data = Data(canonical.utf8)
    _ = data.withUnsafeBytes { CC_SHA256($0.baseAddress, CC_LONG(data.count), &digest) }
    fields["sign"] = .string(Data(digest).base64EncodedString().uppercased())
    fields["body"] = .string(try key.map { try aes(Data(plain.utf8), key: $0, encrypt: true).base64EncodedString() } ?? rsa(plain, config: config))
    return .object(fields)
  }
  static func decode(_ response: JSON, config: JSON, key: Data?) throws -> JSON {
    guard response["status"].text == "SUCCEED", response["errorCode"].text == "200" else { throw STSPError(code: response["errorCode"].text, serverMessage: response["errorMessage"].text, extMessage: response["extMessage"].text) }
    guard case .string(let encoded) = response["body"] else { throw CheryError.protocolError }
    guard let key else { return try recover(encoded, config: config) }
    guard let bytes = base64(encoded) else { throw CheryError.protocolError }
    let bytesOut = try aes(bytes, key: key, encrypt: false)
    guard let text = String(data: bytesOut, encoding: .utf8) else { throw CheryError.protocolError }
    return try JSON.parse(text)
  }
  /// Host persistence must succeed after authentication and before a single control request.
  /// A missing response preserves the original placeholder; never retry a physical action.
  static func controlRequest(ticket: CommandTicket,
    beforeSubmit: @Sendable (CommandTicket) throws -> Void,
    request: () async throws -> JSON) async throws -> JSON {
    try beforeSubmit(ticket)
    do { return try await request() }
    catch let error as STSPError { throw error }
    catch CheryError.authentication { throw CheryError.authentication }
    catch CheryError.http(let code) where code < 500 { throw CheryError.http(code) }
    catch { throw CheryError.uncertain(ticket) }
  }
  static func sendId(_ ack: JSON, ticket: CommandTicket) throws -> String {
    guard case .string(let id) = ack["sendId"], id != "0", !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !id.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else { throw CheryError.uncertain(ticket) }
    return id
  }
  static func rawBody(_ command: JSON, modelCode: String = "KX65EV", pcode: String = "") throws -> [String:JSON] {
    func validText(_ s: String, empty: Bool = false) -> Bool { (empty || !s.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) && s.utf8.count <= 128 && !s.unicodeScalars.contains(where:{$0.value < 32 || $0.value == 127}) }
    var count = 0
    func node(_ value: JSON, _ depth: Int) throws {
      count += 1
      guard depth <= 8, count <= 128, let object = value.object, object.keys.allSatisfy({!["userId","vin","path"].contains($0) && $0.range(of:"^[A-Za-z][A-Za-z0-9_]{0,63}$",options:.regularExpression) != nil && $0.utf8.count <= 64}), case .string(let code) = value["code"], validText(code) else {throw CheryError.invalidInput}
      for (key,scalar) in object where key != "extCmd" {switch scalar {case .object,.array:throw CheryError.invalidInput;case .number(let n):guard n.isFinite else {throw CheryError.invalidInput};default:break}}
      if let ext = object["extCmd"] {guard let list = ext.array, !list.isEmpty,list.count <= 32 else {throw CheryError.invalidInput};for item in list {try node(item,depth+1)}}
    }
    guard validText(modelCode),validText(pcode,empty:true),try command.compact().utf8.count <= 65536 else {throw CheryError.invalidInput}
    try node(command,0)
    return ["modelCode":.string(modelCode),"pcode":.string(pcode),"command":command]
  }
  static func control(_ action: String, params: [String:JSON]) throws -> [String:JSON] {
    if action == "air", let value=params["frontDefrosting"] {
      guard Set(params.keys)==["frontDefrosting"] else {throw CheryError.unsupported}
      guard value == .string("0") || value == .string("1") else {throw CheryError.invalidInput}
      return try rawBody(.object(["code":.string("DEFROSTING"),"value":.number(value == .string("0") ? 2:1)]))
    }
    var cmd:[String:JSON] = [:]
    func set(_ code:String,_ value:JSON) {cmd=["code":.string(code),"value":value]}
    switch action {
    case "find_car":
      guard Set(params.keys).isSubset(of: Set(["controlType"])) else {throw CheryError.unsupported}
      guard case .number(let n) = params["controlType"], n.rounded()==n else {throw CheryError.invalidInput}
      guard let mode=["1":0,"2":1,"3":2][params["controlType"]?.text ?? ""] else {throw CheryError.invalidInput}
      set("FindCar",.number(Double(mode)))
    case "sunroof":
      guard Set(params.keys).isSubset(of: Set(["controlType", "skylightType"])), params["skylightType"] == .string("0") else {throw CheryError.unsupported}
      guard case .string = params["controlType"] else {throw CheryError.invalidInput}
      guard let mode=["0":1,"1":0,"2":3][params["controlType"]?.text ?? ""] else {throw CheryError.invalidInput}
      set("SkyWindow",.number(Double(mode)))
    case "charge_start_stop_control":
      guard Set(params.keys).isSubset(of: Set(["controlType"])) else {throw CheryError.unsupported}
      guard case .string = params["controlType"] else {throw CheryError.invalidInput}
      guard let mode=["0":0,"1":2][params["controlType"]?.text ?? ""] else {throw CheryError.invalidInput}
      set("CHARGE_TYPE",.number(Double(mode)))
    case "steering_wheel_control":
      guard Set(params.keys).isSubset(of: Set(["controlType", "level"])) else {throw CheryError.unsupported}
      guard case .string = params["controlType"] else {throw CheryError.invalidInput}
      guard let mode=["0":2,"1":1][params["controlType"]?.text ?? ""] else {throw CheryError.invalidInput}
      set("STEERING_WHEEL_HEATING",.number(Double(mode)))
      let level=params["level"] ?? .number(0)
      guard case .number(let n)=level, n.isFinite, n.rounded()==n, (0...2147483647).contains(n) else {throw CheryError.invalidInput}
      cmd["extCmd"] = .array([.object(["code":.string("STEERING_WHEEL_HEATING_TEMPT"),"value":.number(0)]),.object(["code":.string("HEATING_GEAR_TEMPT"),"value":level])])
    case "seat": return try rawBody(SeatControl.stsp(params))
    case "lock","unlock":
      let mode = action == "unlock" ? "1" : (params["lockType"]?.text ?? "0")
      guard ["0", "1"].contains(mode) else { throw CheryError.invalidInput }
      set("Fortification",.string(mode))
    case "engine_start","engine_stop","engine":
      let mode = action == "engine_start" ? "1" : action == "engine_stop" ? "0" : params["controlType"]?.text ?? ""
      guard ["0","1"].contains(mode) else {throw CheryError.unsupported};set("StartVehicle",.number(mode == "1" ? 1:2))
    case "tailgate":guard let mode=params["controlType"]?.text,["0","1"].contains(mode) else {throw CheryError.unsupported};set("TRUNK_DOOR",.number(mode == "1" ? 1:2))
    case "window_close","window_vent":set("WINDOW_ALL",.number(action == "window_close" ? 2:1))
    case "window_open":cmd=["code":.string("WinSkylight"),"extCmd":.array(["leftBackWindow","rightBackWindow","leftFrontWindow","rightFrontWindow"].map{.object(["code":.string($0),"value":.number(2)])})]
    case "window":let mode=params["controlType"]?.text ?? "";guard let name=["0":"window_close","1":"window_open","2":"window_vent"][mode] else {throw CheryError.unsupported};return try control(name,params:params)
    case "air":
      guard params.keys.allSatisfy({["airType","airControlType","temperature","times"].contains($0)}),params["airType"] == nil || params["airType"] == .string("0") else {throw CheryError.unsupported}
      let on=params["airControlType"]?.text ?? "";guard ["0","1"].contains(on) else {throw CheryError.unsupported};set("AutoAirConditioner",.number(on == "1" ? 1:0))
      if on == "1" {guard let t=params["temperature"],let n=Double(t.text),n.isFinite,(16...32).contains(n) else {throw CheryError.invalidInput};cmd["extCmd"] = .array(["mainAcTemperature","viceAcTemperature"].map{.object(["code":.string($0),"value":.number(n)])})}
    default:throw CheryError.unsupported
    }
    return try rawBody(.object(cmd))
  }
  static func result(_ raw: JSON, ticket: CommandTicket) throws -> CommandResult {
    guard raw.object != nil, raw["sendId"] == .string(ticket.seq), raw["vin"] == .null || raw["vin"] == .string(ticket.vin) else {throw CheryError.protocolError}
    let status = raw["status"].text, reason = raw["failedReason"]
    return CommandResult(["CMD_SUCCEED","CMD_START_SUCCEED"].contains(status) ? "success" : status == "CMD_PROCESSING" ? "pending" : "failed",status,reasons: reason == .null ? [] : [reason],message:reason.text)
  }
  static func state(_ raw: JSON, vin: String) throws -> JSON {
    guard var value = raw.object, raw["vin"] == .string(vin) else { throw CheryError.protocolError }
    for (old, new) in [("latitude", "lat"), ("longitude", "lon"), ("soc", "electricitySurplus"), ("electricEnduranceMileage", "electricitymileage")] {
      if let v = value[old] { value[new] = v; if ["latitude", "longitude"].contains(old) { value.removeValue(forKey: old) } }
    }
    if value["doorLock"] != nil { value["stspRawDoorLock"] = value["doorLock"]; value["doorLock"] = .string(raw["doorLock"].text == "1" ? "0" : raw["doorLock"].text == "2" ? "1" : "0xFFFF") }
    if value["trunkDoor"] != nil { value["stspRawTrunkDoor"] = value["trunkDoor"]; value["trunkDoor"] = .string(raw["trunkDoor"].text == "2" ? "0" : raw["trunkDoor"].text == "1" ? "1" : "0xFFFF") }
    return .object(value)
  }
}
