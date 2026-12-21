import Foundation
import CryptoKit

/// Zhiyun 0300 uses its own globalId, never an NTSP or Chery App token.
public struct ZhiyunSession: Codable, Sendable, CustomStringConvertible {
  public var deviceID: String
  public var globalID: String
  public init(deviceID: String = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(), globalID: String = "") {
    self.deviceID = deviceID; self.globalID = globalID
  }
  public var description: String { "ZhiyunSession(redacted)" }
}
public struct ZhiyunTicket: Codable, Equatable, Sendable, CustomStringConvertible {
  public let vin: String
  public let sequence: String
  public let instruction: String
  public init(vin: String, sequence: String, instruction: String) {
    self.vin = vin; self.sequence = sequence; self.instruction = instruction
  }
  public var description: String { "ZhiyunTicket(redacted)" }
}
public enum ZhiyunError: Error {
  case service(code: String, message: String)
  case uncertain // Submission may have reached the vehicle; do not automatically resubmit.
  case unresolved
  case deadline(ZhiyunTicket)
}
public enum ZhiyunCredential: Sendable {
  /// Original App passwordType=2 with safePasswd omitted. Server decides eligibility.
  case nativePasswordless
  case numericPIN(String)
}
public enum ZhiyunReceiptStatus: String, Codable, Sendable {
  case pending, succeeded, failed, requiresVehicleConfirmation
}
public struct ZhiyunReceipt: Sendable {
  public let ticket: ZhiyunTicket
  public let status: ZhiyunReceiptStatus
  public let result: String
  public let message: String
  public let state: JSON
}
public enum ZhiyunCommand: Sendable {
  case findCar, lock, unlock, trunkUnlock
  case engineStart(minutes: Int), engineStop
  case airOn(temperature: Int, minutes: Int, airType: Int), airOff(airType: Int)
  case windowOpen, windowVent, windowClose
  case sunroofOpen, sunroofVent, sunroofClose
  /// Protocol available; requires equipment and server permission, not verified on mechanical trunks.
  case electricTailgateOpen, electricTailgateClose

  func wire(sunroofType: Int?) throws -> (String, [String: JSON]) {
    switch self {
    case .trunkUnlock: return ("1106", ["0002": .number(1)])
    case .findCar: return ("1101", [:])
    case .lock: return ("1104", ["0002": .number(0)])
    case .unlock: return ("1104", ["0002": .number(1)])
    case .engineStart(let minutes):
      guard [5,10,15].contains(minutes) else { throw CheryError.invalidInput }
      return ("1103", ["0002": .number(1), "300D": .number(Double(minutes))])
    case .engineStop: return ("1103", ["0002": .number(0)])
    case .airOn(let temperature, let minutes, let airType):
      guard (16...32).contains(temperature), [5,10,15].contains(minutes), airType == 1 else { throw CheryError.invalidInput }
      return ("1105", ["0002": .number(1), "3010": .number(Double(airType)), "3001": .number(Double(temperature * 10)), "300D": .number(Double(minutes))])
    case .airOff(let airType):
      guard airType == 1 else { throw CheryError.unsupported }
      return ("1105", ["0002": .number(0), "3010": .number(Double(airType)), "3001": .number(0)])
    case .windowOpen: return ("1107", ["3011": .number(3)])
    case .windowVent: return ("1107", ["3011": .number(1)])
    case .windowClose: return ("1107", ["3011": .number(0)])
    case .electricTailgateOpen: return ("1108", ["3023": .number(1)])
    case .electricTailgateClose: return ("1108", ["3023": .number(0)])
    case .sunroofOpen, .sunroofVent, .sunroofClose:
      let value: Double
      switch self { case .sunroofOpen: value = 1; case .sunroofVent: value = 2; default: value = 0 }
      var p: [String: JSON] = ["3017": .number(value), "3025": .number(11)]
      if let roof = sunroofType {
        guard [0,1].contains(roof) else { throw CheryError.invalidInput }
        p["3026"] = .number(Double(roof))
      }
      return ("1109", p)
    }
  }
}

/// No automatic control retry. Persist exported session and tickets in Keychain, not logs.
public actor ZhiyunClient {
  private let transport: any HTTPTransport
  private let endpoint = URL(string: "https://cloudrivechery.mychery.com/cheryT15/app/command.do")!
  private var session: ZhiyunSession
  private var active = false
  private var blocked = false
  public private(set) var outstandingTicket: ZhiyunTicket?
  public init(session: ZhiyunSession = .init(), transport: any HTTPTransport = URLSessionTransport()) {
    self.session = session; self.transport = transport
  }
  public func exportSession() -> ZhiyunSession { session }
  /// Restore a persisted accepted ticket after relaunch, without resubmitting its command.
  public func restoreTicket(_ ticket: ZhiyunTicket) throws {
    guard !active, outstandingTicket == nil, !blocked else { throw CheryError.busy }
    guard !ticket.vin.isEmpty, !ticket.sequence.isEmpty else { throw CheryError.invalidInput }
    outstandingTicket = ticket; blocked = true
  }
  /// Use only after physically confirming an unresolved command's outcome.
  public func acknowledgeVehicleChecked() throws {
    guard !active else { throw CheryError.busy }
    blocked = false; outstandingTicket = nil
  }
  private func begin() throws { guard !active else { throw CheryError.busy }; active = true }
  private func call(_ service: String, _ data: [String: JSON], auth: Bool = false, timeout: TimeInterval = 65) async throws -> JSON {
    if !auth && session.globalID.isEmpty { throw CheryError.authentication }
    let body: JSON = .object(["requestId": .string(UUID().uuidString.replacingOccurrences(of: "-", with: "")), "version": .string("0300"), "businessId": .string("100"), "globalId": .string(auth ? "" : session.globalID), "serviceType": .string(service), "data": .object(data)])
    let response = try await transport.request(method: "POST", url: endpoint, headers: ["Accept": "application/json", "Content-Type": "application/json", "User-Agent": "Android Device"], body: body.compact(), timeout: timeout)
    guard response.status == 200 else { throw CheryError.http(response.status) }
    let value = try JSON.parse(response.body)
    guard case .string(let code) = value["resultCode"], !code.isEmpty else { throw CheryError.protocolError }
    guard code == "0200" else {
      if value["resultCode"].text == "0406" { session.globalID = "" }
      throw ZhiyunError.service(code: value["resultCode"].text, message: value["resultMsg"].text)
    }
    return value
  }
  private func phone(_ value: String) throws {
    guard value.count == 11, value.allSatisfy({ $0.isASCII && $0.isNumber }) else { throw CheryError.invalidInput }
  }
  private func code(_ value: String) throws {
    guard (4...8).contains(value.count), value.allSatisfy({ $0.isASCII && $0.isNumber }) else { throw CheryError.invalidInput }
  }
  public func sendLoginCode(phone: String) async throws {
    try begin(); defer { active = false }; try self.phone(phone)
    _ = try await call("920", ["appName": .string("0"), "telephone": .string(phone), "type": .string("7")], auth: true)
  }
  public func sendDeviceCode(phone: String) async throws {
    try begin(); defer { active = false }; try self.phone(phone)
    _ = try await call("107", ["appName": .string("0"), "loginName": .string(phone), "loginMethod": .string("2")], auth: true)
  }
  public func verifyDevice(phone: String, code: String) async throws {
    try begin(); defer { active = false }; try self.phone(phone); try self.code(code)
    _ = try await call("108", ["appName": .string("0"), "deviceId": .string(session.deviceID), "loginName": .string(phone), "loginMethod": .string("2"), "validateCode": .string(code)], auth: true)
  }
  /// On 0843 verify the device, then request a NEW login code; consumed codes are not retried.
  public func login(phone: String, code: String) async throws {
    try begin(); defer { active = false }; try self.phone(phone); try self.code(code)
    guard !session.deviceID.isEmpty else { throw CheryError.invalidInput }
    session.globalID = ""
    _ = try await call("921", ["telephone": .string(phone), "type": .string("7"), "validateCode": .string(code)], auth: true)
    let value = try await call("105", ["telephone": .string(phone), "validateCode": .string(code), "appName": .string("0"), "appType": .string("0"), "deviceId": .string(session.deviceID), "token": .string(session.deviceID)], auth: true)
    guard !value["globalId"].text.isEmpty else { throw CheryError.protocolError }
    session.globalID = value["globalId"].text
  }
  public func vehicles() async throws -> [JSON] {
    try begin(); defer { active = false }
    let value = try await call("900", [:])
    guard let cars = value["data"]["vehicleList"].array else { throw CheryError.protocolError }
    return cars
  }
  /// Original App net969 actually sends serviceType 972. No legacy fallback/retry.
  public func permissions(vin: String) async throws -> JSON {
    try begin(); defer { active = false }
    guard !vin.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw CheryError.invalidInput }
    let value = try await call("900", [:])
    guard let cars = value["data"]["vehicleList"].array else { throw CheryError.protocolError }
    let matches = cars.filter { $0["vin"].text == vin }
    guard matches.count == 1 else { throw CheryError.invalidInput }
    var data: [String: JSON] = ["vin": .string(vin)]
    if let flag = VehicleCapabilities.integerCode(matches[0]["isBluetoothAuth"]), ["0", "1"].contains(flag) { data["isBluetoothAuth"] = .string(flag) }
    let body = try await call("972", data)["data"]
    guard body.object != nil else { throw CheryError.protocolError }
    return body
  }
  public func vehicleState(vin: String) async throws -> JSON {
    try begin(); defer { active = false }; guard !vin.isEmpty else { throw CheryError.invalidInput }
    return try await call("911", ["vin": .string(vin)])["data"]
  }
  /// 行程记录（service 973）：原样返回 data，不开启记录功能、不换算坐标或单位。
  public func tripRecords(vin: String, searchDateID: String = "") async throws -> JSON {
    try begin(); defer { active = false }
    guard vin.range(of: "^[A-HJ-NPR-Z0-9]{17}$", options: .regularExpression) != nil,
          searchDateID.utf8.count <= 128,
          searchDateID.unicodeScalars.allSatisfy({ (33...126).contains($0.value) }) else { throw CheryError.invalidInput }
    let cars = try await call("900", [:])["data"]["vehicleList"].array ?? []
    guard cars.filter({ $0["vin"].text == vin }).count == 1 else { throw CheryError.invalidInput }
    let data = try await call("973", ["vin": .string(vin), "searchDateId": .string(searchDateID)])["data"]
    guard let days = data["dateList"].array else { throw CheryError.protocolError }
    for day in days {
      guard day.object != nil else { throw CheryError.protocolError }
      let list = day["list"]
      if list != .null {
        guard let trips = list.array, trips.allSatisfy({ $0.object != nil }) else { throw CheryError.protocolError }
      }
    }
    return data
  }
  /// Only returns an accepted ticket. Successful submission does not mean successful execution.
  public func submit(_ command: ZhiyunCommand, vin: String, credential: ZhiyunCredential, sunroofType: Int? = nil) async throws -> ZhiyunTicket {
    try begin(); defer { active = false }
    guard !blocked else { throw ZhiyunError.unresolved }
    let (instruction, paras) = try command.wire(sunroofType: sunroofType)
    var data: [String: JSON] = ["vin": .string(vin), "instruction": .string(instruction), "paras": .object(paras)]
    switch credential {
    case .nativePasswordless: data["passwordType"] = .string("2")
    case .numericPIN(let pin):
      guard !pin.isEmpty, pin.allSatisfy({ $0.isASCII && $0.isNumber }) else { throw CheryError.invalidInput }
      let hex = SHA256.hash(data: Data(pin.utf8)).map { String(format: "%02x", $0) }.joined()
      data["passwordType"] = .string("0"); data["safePasswd"] = .string(Data(hex.utf8).base64EncodedString())
    }
    let cars = try await call("900", [:])["data"]["vehicleList"].array ?? []
    guard !vin.isEmpty, cars.contains(where: { $0["vin"].text == vin }) else { throw CheryError.invalidInput }
    blocked = true
    let value: JSON
    do { value = try await call("970", data) }
    catch let error as ZhiyunError {
      if case .service = error { blocked = false; throw error }
      throw ZhiyunError.uncertain
    } catch { throw ZhiyunError.uncertain }
    guard value["data"]["result"].text == "1", !value["data"]["seq"].text.isEmpty else { throw ZhiyunError.uncertain }
    let ticket = ZhiyunTicket(vin: vin, sequence: value["data"]["seq"].text, instruction: instruction)
    outstandingTicket = ticket
    return ticket
  }
  public func receipt(_ ticket: ZhiyunTicket, timeout: TimeInterval = 65) async throws -> ZhiyunReceipt {
    try begin(); defer { active = false }
    guard timeout.isFinite, timeout > 0 else { throw CheryError.invalidInput }
    let state = try await call("911", ["vin": .string(ticket.vin)], timeout: min(65, timeout))["data"]
    let match = state["vin"].text == ticket.vin && state["seq"].text == ticket.sequence
    let result = match ? state["result"].text : ""
    let status: ZhiyunReceiptStatus
    if result == "0" { status = .succeeded }
    else if result == "1" { status = .failed }
    else if result == "5" || (result == "4" && ticket.instruction == "1109" && state["hasAsy"].text == "0") { status = .requiresVehicleConfirmation }
    else { status = .pending }
    if outstandingTicket == ticket && [.succeeded, .failed].contains(status) { blocked = false; outstandingTicket = nil }
    return .init(ticket: ticket, status: status, result: result, message: match ? state["msg"].text : "", state: state)
  }
  /// Timeout retains the ticket; calling again only polls 911, never resends 970.
  public func waitForReceipt(_ ticket: ZhiyunTicket, deadline: TimeInterval = 65, interval: TimeInterval = 5) async throws -> ZhiyunReceipt {
    guard deadline.isFinite, interval.isFinite, deadline > 0, interval >= 1 else { throw CheryError.invalidInput }
    let end = ProcessInfo.processInfo.systemUptime + deadline
    while true {
      let budget = min(deadline, end - ProcessInfo.processInfo.systemUptime)
      guard budget > 0 else { throw ZhiyunError.deadline(ticket) }
      let value = try await receipt(ticket, timeout: budget)
      if value.status != .pending { return value }
      let remaining = end - ProcessInfo.processInfo.systemUptime
      guard remaining > 0 else { throw ZhiyunError.deadline(ticket) }
      try await Task.sleep(nanoseconds: UInt64(min(interval, remaining) * 1_000_000_000))
    }
  }
}
