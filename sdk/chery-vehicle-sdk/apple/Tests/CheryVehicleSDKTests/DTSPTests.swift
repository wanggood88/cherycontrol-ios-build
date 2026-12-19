import XCTest
@testable import CheryVehicleSDK

final class DTSPTests: XCTestCase {
  func testTripReadRoutes() async throws {
    for leaf in ["switchData", "lastTime", "lastTimeDetailed"] {
      let h = FakeHTTP([cars, fixture("{\"resultCode\":\"200\",\"data\":{\"points\":[]}}")])
      let c = try await client(h)
      let value: JSON
      if leaf == "switchData" { value = try await c.tripRecordState(vin: vin) }
      else if leaf == "lastTime" { value = try await c.lastTrip(vin: vin) }
      else { value = try await c.lastTripDetail(vin: vin) }
      XCTAssertEqual(value["points"], .array([]))
      let path = await h.path(1)
      XCTAssertEqual(path, "/cheryAppData/vehicleTripRecord/" + leaf)
      let envelope = try JSON.parse(await h.body(1)!)
      let body = try JSON.parse(envelope["data"].text)
      XCTAssertEqual(body["vin"], .string(vin))
      XCTAssertEqual(body["userId"], leaf == "switchData" ? .string("dtsp-user") : .null)
    }
  }
  let vin = "LAAAAAAAAAAAAAAAA"
  func fixture(_ text: String) -> HTTPResponse { .init(status: 200, body: text) }
  var cars: HTTPResponse { fixture("{\"status\":200,\"data\":[{\"vin\":\"\(vin)\",\"platform\":1,\"vehicleTypeId\":\"model\",\"autMethod\":\"0,2\"}]}") }
  func client(_ h: FakeHTTP) async throws -> CheryClient {
    let c = try CheryClient(config: .bundled(), transport: h)
    var s = Session()
    s.app = ["accessToken": .string("app-fixture")]
    s.sdk = ["sdk_token": .string("sdk-fixture"), "userId": .string("ntsp-user"), "dtspUserId": .string("dtsp-user")]
    try await c.importSession(s)
    try await c.setControlCredential("must-not-leak")
    return c
  }
  func testWakeupRejectionDoesNotRetryEngineOrForwardNTSPWakeup() async throws {
    let h = FakeHTTP([cars, fixture("{\"resultCode\":\"616\",\"resultMessage\":\"车辆唤醒失败，请稍后重试\",\"data\":\"\"}")])
    let c = try await client(h)
    do { _ = try await c.startEngine(minutes: 15); XCTFail() }
    catch is DTSPWakeupError {}
    let count = await h.count(); XCTAssertEqual(count, 2)
    let path = await h.path(1)
    XCTAssertEqual(path, "/cheryAppControl/vehicleRemoteControl/vehicleCommand/engineState")
    let unsupportedHTTP = FakeHTTP([cars]); let other = try await client(unsupportedHTTP)
    do { _ = try await other.controls.vehicleUdpAwaken(vin: vin, allowUnverified: true); XCTFail() }
    catch CheryError.unsupported {}
    let unsupportedCount = await unsupportedHTTP.count(); XCTAssertEqual(unsupportedCount, 1)
  }

  func testDTSPEnvelopeGolden() throws {
    let envelope = try DTSP.envelope(["vin": .string(vin)], requestID: "0123456789abcdef0123456789abcdef")
    XCTAssertEqual(envelope["version"], .string("0100"))
    XCTAssertEqual(envelope["data"], .string("{\"vin\":\"\(vin)\"}"))
    XCTAssertEqual(envelope["sign"], .string("YHZK+ODYC8QGGSHGNIUZCS+BYRWFLVLO+GBZCHA4MHM="))
  }
  func testDTSPStateAndPermissionsWire() async throws {
    let h = FakeHTTP([cars, fixture("{\"resultCode\":\"200\",\"data\":\"{\\\"vin\\\":\\\"\(vin)\\\",\\\"doorLock\\\":\\\"0\\\"}\"}"), cars, fixture("{\"resultCode\":\"200\",\"data\":\"{}\"}")])
    let c = try await client(h)
    let state = try await c.state()
    XCTAssertEqual(state["doorLock"], .string("0"))
    _ = try await c.permissions()
    let statePath = await h.path(1), permissionPath = await h.path(3)
    XCTAssertEqual(statePath, "/cheryAppData/vehicleRealtimeData/getVehicleConditionData")
    XCTAssertEqual(permissionPath, "/cheryAppData/baseData/vehicle/permissionList")
    let headers = await h.header(1)
    XCTAssertEqual(headers["userId"], "dtsp-user")
    XCTAssertEqual(headers["access_token"], "sdk-fixture")
    XCTAssertNil(headers["Authorization"]); XCTAssertNil(headers["x-Rc-Pwd"])
    XCTAssertEqual(headers["nonce"]?.count, 32)
    let envelope = try JSON.parse(await h.body(3)!)
    let body = try JSON.parse(envelope["data"].text)
    XCTAssertEqual(body["appRoleTypeList"], .array([.number(0), .number(2)]))
    XCTAssertEqual(body["vehicleTypeId"], .string("model"))
  }
  func testDTSPServerSequenceAndReceipt() async throws {
    let h = FakeHTTP([cars, fixture("{\"resultCode\":\"200\",\"data\":{\"seq\":\"server-seq\"}}"), fixture("{\"resultCode\":\"200\",\"data\":{\"vin\":\"\(vin)\",\"seq\":\"server-seq\",\"result\":0,\"asyncLater\":1}}")])
    let c = try await client(h)
    let ticket = try await c.startEngine(minutes: 15)
    XCTAssertEqual(ticket.seq, "server-seq"); XCTAssertEqual(ticket.platform, 1)
    let envelope = try JSON.parse(await h.body(1)!)
    let body = try JSON.parse(envelope["data"].text)
    XCTAssertEqual(body, .object(["vin": .string(vin), "userId": .string("dtsp-user"), "engineState": .string("1"), "engineTime": .number(15)]))
    let result = try await c.commandResult(ticket)
    XCTAssertEqual(result.status, "intermediate")
    let receiptEnvelope = try JSON.parse(await h.body(2)!)
    XCTAssertEqual(try JSON.parse(receiptEnvelope["data"].text), .object(["vin": .string(vin), "seq": .string("server-seq")]))
  }
  func testReceiptNoDataPollsOriginalTicketUntilFinalFailure() async throws {
    let noData = fixture("{\"resultCode\":\"1008\",\"resultMessage\":\"无数据\",\"data\":\"\"}")
    let failure = fixture("{\"resultCode\":\"200\",\"data\":{\"vin\":\"\(vin)\",\"seq\":\"server-seq\",\"result\":1,\"codeMsg\":\"车门未上锁，无法远控\",\"codeList\":[{\"code\":\"11\"}]}}")
    let h = FakeHTTP([noData, failure]); let c = try await client(h)
    let ticket = CommandTicket(vin: vin, seq: "server-seq", action: "engine_start", platform: 1)
    let result = try await c.waitForCommand(ticket, timeout: 1, interval: 0.001)
    XCTAssertEqual(result.status, "failed")
    XCTAssertEqual(result.message, "车门未上锁，无法远控")
    XCTAssertEqual(result.reasons, [.object(["code": .string("11")])])
    let count = await h.count(); XCTAssertEqual(count, 2)
    for index in 0..<count {
      let path = await h.path(index); XCTAssertEqual(path, "/cheryAppControl/remoteResult/find")
      let body = try JSON.parse(await h.body(index)!)
      XCTAssertEqual(try JSON.parse(body["data"].text)["seq"], .string("server-seq"))
    }
  }
  func testNoDataIsReceiptOnlyAndTimeoutStaysBounded() async throws {
    let noData = fixture("{\"resultCode\":\"1008\",\"data\":\"\"}")
    let stateHTTP = FakeHTTP([cars, noData]); let stateClient = try await client(stateHTTP)
    do { _ = try await stateClient.state(); XCTFail() } catch CheryError.business("1008") {}
    let h = FakeHTTP(Array(repeating: noData, count: 100)); let c = try await client(h)
    let ticket = CommandTicket(vin: vin, seq: "s", action: "lock", platform: 1)
    do { _ = try await c.waitForCommand(ticket, timeout: 0.02, interval: 0.01); XCTFail() }
    catch CheryError.timeout(let original) { XCTAssertEqual(original, ticket) }
    let count = await h.count(); XCTAssertGreaterThan(count, 0); XCTAssertLessThan(count, 10)
    let denied = FakeHTTP([fixture("{\"resultCode\":\"DENIED\"}")]); let other = try await client(denied)
    do { _ = try await other.commandResult(ticket); XCTFail() } catch CheryError.business("DENIED") {}
  }

  func testDTSPMappingsRejectLossyConversion() throws {
    XCTAssertEqual(try DTSP.command("window", ["controlType": .string("1")]).1, ["windowState": .string("3")])
    XCTAssertEqual(try DTSP.command("lock", ["lockType": .string("0")]).1, ["doorState": .string("0")])
    XCTAssertEqual(try DTSP.command("air", ["airType": .string("1"), "times": .string("15"), "mSeatHeating": .string("2")]).1,
      ["airType": .number(1), "airTime": .string("15"), "dSeatHeatingState": .string("2")])
    XCTAssertThrowsError(try DTSP.command("window", ["controlType": .string("1"), "lfType": .number(1)]))
    XCTAssertThrowsError(try DTSP.command("find_car", ["controlType": .number(1)]))
    XCTAssertThrowsError(try DTSP.command("air", ["airVent": .string("1")]))
    XCTAssertThrowsError(try DTSP.command("sunroof", ["controlType": .string("1")]))
  }
  func testDTSPUnsupportedCannotReachCommandHostAndNoRetry() async throws {
    let h = FakeHTTP([cars])
    let c = try await client(h)
    do { _ = try await c.controls.sunroof(["skylightType": .string("0"), "controlType": .string("1")], allowUnverified: true); XCTFail() } catch CheryError.unsupported {}
    let count = await h.count(); XCTAssertEqual(count, 1)
    let failed = FakeHTTP([cars])
    let c2 = try await client(failed)
    do { _ = try await c2.lock(); XCTFail() }
    catch CheryError.uncertain(let t) {
      XCTAssertEqual(t.platform, 1); XCTAssertFalse(t.accepted); XCTAssertTrue(t.seq.isEmpty)
      do { _ = try await c2.commandResult(t); XCTFail() } catch CheryError.invalidInput {}
    }
    let failedCount = await failed.count(); XCTAssertEqual(failedCount, 2)
  }
  func testDTSPReceiptAssociationAndLegacyTicketDecode() throws {
    let ticket = CommandTicket(vin: vin, seq: "s", action: "lock", platform: 1)
    func result(_ fields: [String: JSON]) -> String { DTSP.result(.object(fields), ticket: ticket).status }
    let good: [String: JSON] = ["vin": .string(vin), "seq": .string("s"), "result": .number(0)]
    XCTAssertEqual(result(good), "success")
    XCTAssertEqual(result(good.merging(["num": .number(0)]) { _, new in new }), "intermediate")
    XCTAssertEqual(result(good.merging(["seq": .string("other")]) { _, new in new }), "pending")
    XCTAssertEqual(result(good.merging(["vin": .string("other")]) { _, new in new }), "pending")
    XCTAssertEqual(result(good.merging(["result": .number(2)]) { _, new in new }), "failed")
    XCTAssertEqual(try JSONDecoder().decode(CommandTicket.self, from: Data("{\"vin\":\"\(vin)\",\"seq\":\"s\",\"action\":\"lock\",\"accepted\":true}".utf8)).platform, 0)
  }

  func testServiceMessageAndAssociation() {
    let t = CommandTicket(vin: vin, seq: "message-seq", action: "engine_start", platform: 1)
    for (value, expected): (JSON, String) in [(.string("车内有钥匙，无法远控"), "车内有钥匙，无法远控"), (.null, ""), (.number(12), "")] {
      var b: [String: JSON] = ["vin": .string(vin), "seq": .string(t.seq), "result": .number(1), "codeMsg": value, "codeList": .array([.object(["code": .string("12")])])]
      let result = DTSP.result(.object(b), ticket: t)
      XCTAssertEqual(result.message, expected)
      XCTAssertEqual(result.status, "failed")
      XCTAssertEqual(result.reasons.count, 1)
      b["vin"] = .string("other")
      XCTAssertEqual(DTSP.result(.object(b), ticket: t).message, "")
    }
    XCTAssertEqual(CommandResult("success").message, "")
  }
}
