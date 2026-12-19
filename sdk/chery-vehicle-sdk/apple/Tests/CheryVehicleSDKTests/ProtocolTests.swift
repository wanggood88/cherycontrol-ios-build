import CommonCrypto
import XCTest

@testable import CheryVehicleSDK

actor FakeHTTP: HTTPTransport {
  var responses: [HTTPResponse]
  var paths: [String] = []
  var bodies: [String?] = []
  var requestHeaders: [[String:String]] = []
  init(_ responses: [HTTPResponse]) { self.responses = responses }
  func request(
    method: String, url: URL, headers: [String: String], body: String?, timeout: TimeInterval
  ) async throws -> HTTPResponse {
    requestHeaders.append(headers)
    paths.append(url.path)
    bodies.append(body)
    guard !responses.isEmpty else { throw CheryError.transport }
    return responses.removeFirst()
  }
  func count() -> Int { paths.count }
  func body(_ index: Int) -> String? { bodies[index] }
  func header(_ index: Int) -> [String:String] { requestHeaders[index] }
  func path(_ index: Int) -> String { paths[index] }
}
final class ProtocolTests: XCTestCase {
  let vin = "LAAAAAAAAAAAAAAAA"
  func fixture(_ body: String) -> HTTPResponse { HTTPResponse(status: 200, body: body) }
  func session() -> Session {
    var s = Session()
    s.phone = "00000000000"
    s.app = ["accessToken": .string("test-app")]
    s.sdk = ["sdk_token": .string("test-sdk"), "userId": .string("test-user")]
    return s
  }
  func client(_ h: FakeHTTP) async throws -> CheryClient {
    let c = try CheryClient(config: .bundled(), transport: h)
    try await c.importSession(session())
    return c
  }
  var cars: HTTPResponse {
    fixture("{\"status\":200,\"data\":[{\"vin\":\"\(vin)\",\"platform\":0}]}")
  }
  func testRefreshCredentialRejectionHasAuthenticationSemanticsOnlyAtRefreshEndpoint() async throws {
    for httpStatus in [200, 400] {
      let h = FakeHTTP([HTTPResponse(status: httpStatus, body: "{\"status\":400,\"message\":\"访问令牌查询失败\"}")])
      let c = try CheryClient(config: .bundled(), transport: h)
      var s = session(); s.app["refreshToken"] = .string("test-refresh")
      try await c.importSession(s)
      do { try await c.refreshAppToken(); XCTFail() } catch CheryError.authentication {}
      let count = await h.count(); XCTAssertEqual(count, 1)
    }
    let listHTTP = FakeHTTP([fixture("{\"status\":400,\"message\":\"访问令牌查询失败\"}")])
    let c = try await client(listHTTP)
    do { _ = try await c.vehicles(); XCTFail() } catch CheryError.business("400") {}
  }

  func testCryptoVectors() throws {
    let key = Data("0123456789abcdef".utf8)
    let iv = Data("abcdefghijklmnop".utf8)
    XCTAssertEqual(
      try ProtocolCrypto.appEncrypt("中文 & + /", key: key, iv: iv),
      "YWJjZGVmZ2hpamtsbW5vcPp7RnOjyneGgCzIqvS0E9U=")
    XCTAssertEqual(
      try ProtocolCrypto.password(
        "测试-password", random: "0123456789abcdef", iv: "abcdefghijklmnop"),
      "n7OoaWn7DVYWpYjBfGb5gHwtEAbAKvi/5BUClKTGaFjNvgL6nal3mI95WDdkhr75")
    let b = try JSON.parse(
      "{\"z\":true,\"a\":[1,2,{\"b\":\"车\",\"a\":false}],\"nested\":{\"x\":null}}")
    XCTAssertEqual(
      try ProtocolCrypto.sign(
        b.object!, secret: "synthetic-secret", nonce: "nonce", timestamp: "123"),
      "NWF31J0GY+56ZO+AGHFKOKZEVTX7BORVDB6+DJU8CO4=")
    XCTAssertEqual(
      try ProtocolCrypto.canonical(b.object!), "a=12a=false&b=车&nested=x=null&&z=true&")
  }
  func testNestedArrayRejected() throws {
    XCTAssertThrowsError(try ProtocolCrypto.canonical(["x": .array([.array([])])]))
  }
  func testStateVINMismatch() async throws {
    let h = FakeHTTP([cars, fixture("{\"code\":\"000000\",\"body\":{\"vin\":\"other\"}}")])
    let c = try await client(h)
    do {
      _ = try await c.state()
      XCTFail()
    } catch CheryError.protocolError {}
  }
  func testSubmissionAndReceipt() async throws {
    let h = FakeHTTP([cars, fixture("{\"code\":\"A00079\"}")])
    let c = try await client(h)
    let t = try await c.startEngine()
    XCTAssertTrue(t.accepted)
    let body = try JSON.parse(await h.body(1)!)
    XCTAssertEqual(body["times"], .number(15))
    XCTAssertEqual(body["controlType"], .string("1"))
    XCTAssertEqual(body["seq"].text, t.seq)
    let good = try JSON.parse(
      "{\"content\":{\"vin\":\"\(vin)\",\"data\":{\"seq\":\"\(t.seq)\",\"result\":2,\"hasAsy\":1}}}"
    )
    XCTAssertEqual(CommandResult.parse(good, ticket: t).status, "intermediate")
    XCTAssertEqual(
      CommandResult.parse(good, ticket: CommandTicket(vin: vin, seq: "different", action: "lock"))
        .status, "pending")
  }
  func testNoCommandReplayOnTransportFailure() async throws {
    let h = FakeHTTP([cars])
    let c = try await client(h)
    do {
      _ = try await c.lock()
      XCTFail()
    } catch CheryError.uncertain(let ticket) {
      XCTAssertFalse(ticket.accepted)
      XCTAssertTrue(ticket.seq.hasPrefix(vin))
    }
    let count = await h.count()
    XCTAssertEqual(count, 2)
  }
  func testDefinitiveRejection() async throws {
    let h = FakeHTTP([cars, fixture("{\"code\":\"DENIED\"}")])
    let c = try await client(h)
    do {
      _ = try await c.lock()
      XCTFail()
    } catch CheryError.business(let code) { XCTAssertEqual(code, "DENIED") }
    let count = await h.count()
    XCTAssertEqual(count, 2)
  }
  func testOptInAndParameterValidationBeforeNetwork() async throws {
    let h = FakeHTTP([])
    let c = try await client(h)
    do {
      _ = try await c.unlock()
      XCTFail()
    } catch CheryError.unsupported {}
    do {
      _ = try await c.startEngine(minutes: 0)
      XCTFail()
    } catch CheryError.invalidInput {}
    do {
      _ = try await c.submitUnverified(
        action: "engine", params: ["controlType": .string("1"), "times": .string("15")],
        allowUnverified: true)
      XCTFail()
    } catch CheryError.invalidInput {}
    let count = await h.count()
    XCTAssertEqual(count, 0)
  }
  func testReadRefreshOnce() async throws {
    let h = FakeHTTP([
      HTTPResponse(status: 401, body: ""),
      fixture("{\"status\":200,\"data\":{\"accessToken\":\"renewed\"}}"), cars,
    ])
    let c = try await client(h)
    var s = session()
    s.app["refreshToken"] = .string("refresh-test")
    try await c.importSession(s)
    let v = try await c.vehicles()
    XCTAssertEqual(v.count, 1)
    let count = await h.count()
    XCTAssertEqual(count, 3)
  }
  func testReceiptOutcomes() throws {
    let t = CommandTicket(vin: vin, seq: "test-seq", action: "lock")
    for r in ["1", "2", "3", "4", "5", "6"] {
      let b = try JSON.parse(
        "{\"content\":{\"vin\":\"\(vin)\",\"data\":{\"seq\":\"test-seq\",\"result\":\"\(r)\"}}}")
      XCTAssertEqual(
        CommandResult.parse(b, ticket: t).status, ["2", "5"].contains(r) ? "success" : "failed")
    }
  }
  func testFailedSDKRefreshKeepsPreviousSession() async throws {
    let h = FakeHTTP([fixture("{\"status\":500}")])
    let c = try await client(h)
    do {
      try await c.refreshSDKToken()
      XCTFail()
    } catch CheryError.business {}
    let saved = await c.exportSession()
    XCTAssertEqual(saved.sdk["sdk_token"], .string("test-sdk"))
  }
  func testSessionRedaction() {
    XCTAssertEqual(session().description, "Session(<redacted>)")
    var s = session()
    s.app["password"] = .string("never-store")
    XCTAssertNil(s.sanitized().app["password"])
  }
  func decodeSMS(_ text: String) throws -> JSON {
    let blob = Data(base64Encoded: text.replacingOccurrences(of: "-", with: "+"))!
    let key = Data(base64Encoded: try Config.bundled().app_body_key_base64)!
    let iv = Data(blob.prefix(16))
    let input = Data(blob.dropFirst(16))
    var output = Data(count: input.count + 16)
    var count = 0
    let capacity = output.count
    let status = output.withUnsafeMutableBytes { o in
      input.withUnsafeBytes { i in
        key.withUnsafeBytes { k in
          iv.withUnsafeBytes { v in
            CCCrypt(
              CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES),
              CCOptions(kCCOptionPKCS7Padding), k.baseAddress, key.count, v.baseAddress,
              i.baseAddress, input.count, o.baseAddress, capacity, &count)
          }
        }
      }
    }
    XCTAssertEqual(status, CCCryptorStatus(kCCSuccess))
    output.count = count
    return try JSON.parse(String(decoding: output, as: UTF8.self))
  }
  func testSMSWireAndSession() async throws {
    let h = FakeHTTP([
      fixture("{\"status\":200,\"data\":null}"),
      fixture("{\"status\":200,\"data\":{\"accessToken\":\"sms-new\"}}"),
    ])
    let c = try await client(h)
    let device = await c.exportSession().device_id
    _ = try await c.sendSMSCode(
      phone: "00000000000", slideVerifyParam: .object(["proof": .string("synthetic")]))
    let before = await c.exportSession()
    XCTAssertEqual(before.sdk["sdk_token"], .string("test-sdk"))
    try await c.loginSMS(phone: "00000000000", code: "001234")
    let send = try decodeSMS(await h.body(0)!)
    let login = try decodeSMS(await h.body(1)!)
    XCTAssertEqual(send["template"], .string("register_verification_code"))
    XCTAssertEqual(send["slideVerifyParam"]["proof"], .string("synthetic"))
    XCTAssertEqual(login.object?.count, 6)
    XCTAssertEqual(login["verificationCode"], .string("001234"))
    XCTAssertEqual(login["deviceModel"], .string("Google"))
    XCTAssertEqual(login["deviceId"], .string(device))
    let saved = await c.exportSession()
    XCTAssertEqual(saved.app["accessToken"], .string("sms-new"))
    XCTAssertTrue(saved.sdk.isEmpty)
    XCTAssertFalse(
      String(decoding: try JSONEncoder().encode(saved), as: UTF8.self).contains("001234"))
  }
  func testSMSFailureDoesNotRetry() async throws {
    let h = FakeHTTP([])
    let c = try await client(h)
    do {
      _ = try await c.sendSMSCode(phone: "00000000000")
      XCTFail()
    } catch CheryError.transport {}
    let before = await c.exportSession()
    XCTAssertEqual(before.app["accessToken"], .string("test-app"))
    do {
      try await c.loginSMS(phone: "00000000000", code: "123")
      XCTFail()
    } catch CheryError.invalidInput {}
    let count = await h.count()
    XCTAssertEqual(count, 1)
  }
  func testExpandedControlWireCases() async throws {
    let url = Bundle.module.url(forResource:"control_vectors",withExtension:"json")!
    let fixture = try JSONDecoder().decode(JSON.self,from:Data(contentsOf:url))
    for edge in fixture["canonical_cases"].array! { XCTAssertEqual(try ProtocolCrypto.canonical(edge["body"].object!),edge["expected"].text) }
    for row in fixture["cases"].array! {
      let h = FakeHTTP([cars, fixtureResponseAccepted()]), c = try await client(h)
      try await c.setControlCredential("opaque-test")
      let t = try await c.submitUnverified(action:row["action"].text,params:row["params"].object!,allowUnverified:true)
      let path = await h.path(1); XCTAssertEqual(path,row["path"].text); XCTAssertTrue(t.accepted)
      var body = try JSON.parse(await h.body(1)!).object!
      XCTAssertEqual(body.removeValue(forKey:"vin"),.string(vin)); XCTAssertEqual(body.removeValue(forKey:"seq"),.string(t.seq)); XCTAssertEqual(body.removeValue(forKey:"clientType"),.number(1))
      XCTAssertEqual(JSON.object(body),row["expected"])
      let headers = await h.header(1); XCTAssertEqual(headers["x-Rc-Pwd"],"opaque-test")
      let bff = await h.header(0); XCTAssertNil(bff["x-Rc-Pwd"])
    }
  }
  func fixtureResponseAccepted() -> HTTPResponse { fixture("{\"code\":\"A00079\"}") }
  func testExpandedControlGuards() async throws {
    let h = FakeHTTP([]), c = try await client(h)
    for (action,params) in [("heating_control",["mainSwitch":JSON.number(1),"airType":.number(0)]),("warm_power",["value":JSON.string("0")]),("warm_power",["value":.string("2"),"code":.string("other")]),("eagle_eye_find_car",["eagleEyeCtrlType":.number(2)]),("ota_upgrade_plan",["otaTaskId":.string("synthetic"),"planList":.array([.string("date")])])] {
      do { _ = try await c.submitUnverified(action:action,params:params,allowUnverified:true); XCTFail() } catch CheryError.invalidInput {}
    }
    do { _ = try await c.controls.warmPower(["value":.string("2")]); XCTFail() } catch CheryError.unsupported {}
    do { try await c.setControlCredential("bad\r\nvalue"); XCTFail() } catch CheryError.invalidInput {}
    XCTAssertEqual(ControlCatalog.definitions.count,53)
    let count = await h.count(); XCTAssertEqual(count,0)
  }
}
