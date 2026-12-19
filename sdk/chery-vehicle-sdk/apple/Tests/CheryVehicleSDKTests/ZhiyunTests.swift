import XCTest
@testable import CheryVehicleSDK

final class ZhiyunTests: XCTestCase {
  let vin = "LAAAAAAAAAAAAAAAA"
  func response(_ value: String) -> HTTPResponse { .init(status: 200, body: value) }
  var cars: HTTPResponse { response("{\"resultCode\":\"0200\",\"data\":{\"vehicleList\":[{\"vin\":\"\(vin)\"}]}}") }
  var accepted: HTTPResponse { response("{\"resultCode\":\"0200\",\"data\":{\"result\":\"1\",\"seq\":\"fixture-sequence\"}}") }
  func state(result: String, sequence: String = "fixture-sequence", instruction: String = "", hasAsy: String = "0") -> HTTPResponse {
    response("{\"resultCode\":\"0200\",\"data\":{\"vin\":\"\(vin)\",\"seq\":\"\(sequence)\",\"result\":\"\(result)\",\"hasAsy\":\"\(hasAsy)\",\"msg\":\"fixture\"}}")
  }
  func client(_ h: FakeHTTP) -> ZhiyunClient { .init(session: .init(deviceID: "own-device", globalID: "fixture-session"), transport: h) }
  func testSharedVectors() throws {
    let url = Bundle.module.url(forResource: "zhiyun_vectors", withExtension: "json")!
    let rows = try JSONDecoder().decode(JSON.self, from: Data(contentsOf: url))["cases"].array!
    for row in rows {
      let p = row["params"]
      let minutes = Int(p["minutes"].text) ?? 5
      let temperature = Int(p["temperature"].text) ?? 24
      let command: ZhiyunCommand
      switch row["action"].text {
      case "find_car": command = .findCar
      case "trunk_unlock": command = .trunkUnlock
      case "unlock": command = .unlock
      case "lock": command = .lock
      case "engine_on": command = .engineStart(minutes: minutes)
      case "engine_off": command = .engineStop
      case "air_on", "air_temp": command = .airOn(temperature: temperature, minutes: minutes, airType: 1)
      case "air_off": command = .airOff(airType: 1)
      case "window_open": command = .windowOpen
      case "window_vent": command = .windowVent
      case "window_close": command = .windowClose
      case "sunroof_open": command = .sunroofOpen
      case "sunroof_vent": command = .sunroofVent
      case "sunroof_close": command = .sunroofClose
      case "electric_tailgate_open": command = .electricTailgateOpen
      default: command = .electricTailgateClose
      }
      let (code, wire) = try command.wire(sunroofType: Int(p["sunroof_type"].text))
      XCTAssertEqual(code, row["instruction"].text)
      XCTAssertEqual(JSON.object(wire), row["expected"])
    }
  }
  func testWireTypesAndInstructions() throws {
    let (code, data) = try ZhiyunCommand.airOn(temperature: 26, minutes: 5, airType: 1).wire(sunroofType: nil)
    XCTAssertEqual(code, "1105"); XCTAssertEqual(data["3001"], .number(260)); XCTAssertEqual(data["300D"], .number(5))
    XCTAssertEqual(try ZhiyunCommand.sunroofVent.wire(sunroofType: nil).0, "1109")
    XCTAssertNil(try ZhiyunCommand.sunroofOpen.wire(sunroofType: nil).1["3026"])
    XCTAssertEqual(try ZhiyunCommand.windowOpen.wire(sunroofType: nil).1["3011"], .number(3))
    XCTAssertThrowsError(try ZhiyunCommand.engineStart(minutes: 0).wire(sunroofType: nil))
  }
  func testAcceptedTicketBlocksResubmitAndMatchesSequence() async throws {
    let h = FakeHTTP([cars, accepted, state(result: "0", sequence: "old"), state(result: "0")])
    let c = client(h)
    let t = try await c.submit(.engineStart(minutes: 5), vin: vin, credential: .nativePasswordless)
    do { _ = try await c.submit(.engineStart(minutes: 5), vin: vin, credential: .nativePasswordless); XCTFail() }
    catch ZhiyunError.unresolved {}
    let old = try await c.receipt(t); XCTAssertEqual(old.status, .pending)
    let done = try await c.receipt(t); XCTAssertEqual(done.status, .succeeded)
    let pending = await c.outstandingTicket; XCTAssertNil(pending)
    let body = try JSON.parse(await h.body(1)!)
    XCTAssertEqual(body["version"].text, "0300")
    XCTAssertEqual(body["data"]["passwordType"].text, "2")
    XCTAssertNil(body["data"].object?["safePasswd"])
  }
  func testSpecialReceiptIsNotFalseSuccess() async throws {
    let h = FakeHTTP([cars, accepted, state(result: "5")]); let c = client(h)
    let t = try await c.submit(.windowVent, vin: vin, credential: .nativePasswordless)
    let receipt = try await c.receipt(t); XCTAssertEqual(receipt.status, .requiresVehicleConfirmation)
    let outstanding = await c.outstandingTicket; XCTAssertEqual(outstanding, t)
  }
  func testRejectionRetainsBusinessMessage() async throws {
    let h = FakeHTTP([cars, response("{\"resultCode\":\"0838\",\"resultMsg\":\"无操作权限\"}")])
    let c = client(h)
    do { _ = try await c.submit(.electricTailgateOpen, vin: vin, credential: .nativePasswordless); XCTFail() }
    catch ZhiyunError.service(let code, let message) { XCTAssertEqual(code,"0838"); XCTAssertEqual(message,"无操作权限") }
    let count = await h.count(); XCTAssertEqual(count, 2)
  }
  func testMalformedAcceptanceBlocksResubmit() async throws {
    let h = FakeHTTP([cars, response("{\"resultCode\":\"0200\",\"data\":{\"result\":\"1\"}}")]); let c = client(h)
    do { _ = try await c.submit(.lock, vin: vin, credential: .nativePasswordless); XCTFail() } catch ZhiyunError.uncertain {}
    do { _ = try await c.submit(.lock, vin: vin, credential: .nativePasswordless); XCTFail() } catch ZhiyunError.unresolved {}
    let count = await h.count(); XCTAssertEqual(count, 2)
  }
  func testDeviceChallengeDoesNotConsumeAnotherLoginCode() async throws {
    let h = FakeHTTP([response("{\"resultCode\":\"0200\"}"),response("{\"resultCode\":\"0843\",\"resultMsg\":\"设备验证\"}")]); let c = client(h)
    do { try await c.login(phone: "10000000000", code: "123456"); XCTFail() } catch ZhiyunError.service(let code, _) { XCTAssertEqual(code,"0843") }
    let count = await h.count(); XCTAssertEqual(count,2)
    let first = try JSON.parse(await h.body(0)!); XCTAssertEqual(first["globalId"].text, "")
    let s = await c.exportSession(); XCTAssertEqual(s.globalID, ""); XCTAssertEqual(s.deviceID,"own-device")
  }
  func testReceiptWaitBoundsEachRequestToRemainingBudget() async throws {
    let wire = ZhiyunDeadlineHTTP()
    let c = ZhiyunClient(session: .init(deviceID: "own-device", globalID: "fixture"), transport: wire)
    let ticket = ZhiyunTicket(vin: vin, sequence: "fixture-sequence", instruction: "1104")
    do { _ = try await c.waitForReceipt(ticket, deadline: 0.01, interval: 1); XCTFail() }
    catch ZhiyunError.deadline(let returned) { XCTAssertEqual(returned, ticket) }
    let timeouts = await wire.timeouts
    XCTAssertEqual(timeouts.count, 1)
    XCTAssertGreaterThan(timeouts[0], 0)
    XCTAssertLessThanOrEqual(timeouts[0], 0.01)
  }

}

private actor ZhiyunDeadlineHTTP: HTTPTransport {
  var timeouts: [TimeInterval] = []
  func request(method: String, url: URL, headers: [String: String], body: String?, timeout: TimeInterval) async throws -> HTTPResponse {
    timeouts.append(timeout)
    return HTTPResponse(status: 200, body: "{\"resultCode\":\"0200\",\"data\":{}}")
  }
}
