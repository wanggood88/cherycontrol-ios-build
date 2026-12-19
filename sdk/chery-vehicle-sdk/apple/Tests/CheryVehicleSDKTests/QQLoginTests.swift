import Foundation
import XCTest
@testable import CheryVehicleSDK

final class QQLoginTests: XCTestCase {
  let phone = "00000000000", code = "001234", vin = "LAAAAAAAAAAAAAAAA"
  func vectors() throws -> JSON {
    let url = Bundle.module.url(forResource: "qq_login_vectors", withExtension: "json")!
    return try JSONDecoder().decode(JSON.self, from: Data(contentsOf: url))
  }
  func client(_ h: FakeHTTP) async throws -> CheryClient {
    let c = try CheryClient(config: .bundled(), transport: h)
    var s = Session()
    s.app = ["accessToken": .string("old-app"), "refreshToken": .string("old-refresh")]
    s.sdk = ["sdk_token": .string("old-sdk"), "userId": .string("old-user")]
    try await c.importSession(s)
    try await c.setControlCredential("opaque-test")
    return c
  }
  func testQQChargingScheduleAndExperimentalStartStop() async throws {
    for enabled in [true, false] {
      let h = FakeHTTP([.init(status: 200, body: "{\"code\":\"A00079\"}")]), c = try await client(h)
      _ = try await c.setQQChargeSchedule(vin: vin, start: "23:55", end: "09:00", weekdays: [1,2,3,4,5,6,7], enabled: enabled)
      let raw = await h.body(0), path = await h.path(0)
      let body = try JSON.parse(raw!)
      XCTAssertTrue(path.hasSuffix("chargeAppointControl"))
      XCTAssertEqual(body["mainSwitch"], .number(enabled ? 1 : 0))
      let plan = body["chargeAppointPlans"].array![0]
      XCTAssertEqual(plan["startTime"], .number(1435)); XCTAssertEqual(plan["timeConsuming"], .number(545))
      do { _ = try await c.controlQQCharging(vin: vin, enabled: true); XCTFail() } catch {}
      do { _ = try await c.setQQChargeSchedule(vin: vin, start: "24:00", end: "09:00", weekdays: [1]); XCTFail() } catch {}
      do { _ = try await c.setQQChargeSchedule(vin: vin, start: "23:55", end: "09:00", weekdays: []); XCTFail() } catch {}
      let count = await h.count(); XCTAssertEqual(count, 1)
      let h2 = FakeHTTP([.init(status: 200, body: "{\"code\":\"A00079\"}")]), c2 = try await client(h2)
      _ = try await c2.controlQQCharging(vin: vin, enabled: enabled, allowUnverified: true)
      let raw2 = await h2.body(0), path2 = await h2.path(0)
      XCTAssertTrue(path2.hasSuffix("chargeStartStopControl"))
      XCTAssertEqual(try JSON.parse(raw2!)["controlType"], .string(enabled ? "1" : "0"))
    }
  }
  func testQQVehicleDiscoveryGETAndEmptyList() async throws {
    for rows in ["[{\"vinCode\":\"LAAAAAAAAAAAAAAAA\"}]", "[]"] {
      let h = FakeHTTP([.init(status: 200, body: "{\"code\":0,\"data\":" + rows + "}")]), c = try await client(h)
      let cars = try await c.qqVehicles()
      XCTAssertEqual(cars.count, rows == "[]" ? 0 : 1)
      let path = await h.path(0), headers = await h.header(0), body = await h.body(0), count = await h.count()
      XCTAssertTrue(path.hasSuffix("/iapp/appUserCar/v2/myCarList")); XCTAssertNil(body); XCTAssertEqual(count,1)
      XCTAssertEqual(headers["Authorization2"],"old-app");XCTAssertNil(headers["Authorization"]);XCTAssertNil(headers["x-Rc-Pwd"])
    }
    for rows in ["null", "{}", "[{}]"] {
      let h = FakeHTTP([.init(status: 200, body: "{\"code\":0,\"data\":" + rows + "}")]), c = try await client(h)
      do { _ = try await c.qqVehicles(); XCTFail() } catch {}
    }
  }
  func testSharedVectors() throws {
    let v = try vectors()
    for row in v["encrypt_cases"].array! {
      XCTAssertEqual(try QQLoginProtocol.encrypt(row["plain"].text), row["encrypted"].text)
    }
    for row in v["requests"].array! {
      let h = try QQLoginProtocol.headers(row["path"].text, row["body"].object!, deviceID: v["device_id"].text,
        timestamp: v["timestamp"].text, nonce: v["nonce"].text)
      XCTAssertEqual(h["sign"], row["sign"].text)
    }
  }
  func testQQControlSkipsCatalogAndGuardsInputs() async throws {
    for action in ["lock", "unlock", "window_open", "window_close", "window_vent", "air_on", "air_off"] {
      let h = FakeHTTP([.init(status: 200, body: "{\"code\":\"A00079\"}")])
      let c = try await client(h)
      let ticket = try await c.qqControl(vin: vin, action: action)
      XCTAssertTrue(ticket.accepted)
      XCTAssertEqual(ticket.action, action)
      let count = await h.count(), path = await h.path(0), raw = await h.body(0)
      XCTAssertEqual(count, 1)
      XCTAssertTrue(path.contains("/asc/v1/vc/"))
      let body = try JSON.parse(raw!)
      XCTAssertEqual(body["vin"].text, vin)
      if action == "air_on" {
        XCTAssertEqual(body["temperature"], .string("25"))
        XCTAssertEqual(body["times"], .string("5"))
      }
      do { _ = try await c.qqControl(vin: vin, action: "find_car"); XCTFail() } catch {}
      do { _ = try await c.qqControl(vin: vin + "\n", action: "lock"); XCTFail() } catch {}
      let finalCount = await h.count()
      XCTAssertEqual(finalCount, 1)
    }
  }
  func testLoginThenAutomaticSDKExchange() async throws {
    let h = FakeHTTP([
      .init(status: 200, body: "{\"code\":0,\"data\":{\"imageBase64\":\"aW1hZ2U=\"}}"),
      .init(status: 200, body: "{\"code\":0,\"data\":null}"),
      .init(status: 200, body: "{\"code\":0,\"data\":{\"token\":\"synthetic-qq-app\",\"tokenExpireTime\":4102444800000,\"refreshToken\":\"do-not-use-refresh\"}}"),
      .init(status: 200, body: "{\"status\":200,\"data\":{\"sdk_token\":\"qq-swapped-sdk\",\"userId\":\"test-user\"}}"),
      .init(status: 200, body: "{\"code\":\"000000\",\"body\":{\"vin\":\"LAAAAAAAAAAAAAAAA\"}}"),
    ])
    let c = try await client(h), before = await c.exportSession()
    let image = try await c.qqImageChallenge(phone: phone)
    XCTAssertEqual(image, "aW1hZ2U=")
    try await c.sendQQSMS(phone: phone, imageCode: "a0a0")
    try await c.loginQQSMS(phone: phone, code: code)
    let after = await c.exportSession()
    XCTAssertEqual(after.device_id, before.device_id)
    XCTAssertEqual(after.phone, phone)
    XCTAssertTrue(after.sdk.isEmpty)
    XCTAssertNil(after.app["refreshToken"])
    XCTAssertFalse(String(data: try JSONEncoder().encode(after), encoding: .utf8)!.contains(code))
    let v = try vectors()
    for i in 0..<3 {
      let headers = await h.header(i)
      XCTAssertNil(headers["Authorization"]); XCTAssertNil(headers["Authorization2"]); XCTAssertNil(headers["x-Rc-Pwd"])
      let body = await h.body(i)
      XCTAssertEqual(try JSON.parse(body!), v["requests"].array![i]["body"])
    }
    _ = try await c.readNtspState(vin: vin)
    let count = await h.count(), path = await h.path(3), headers = await h.header(4)
    XCTAssertEqual(count, 5)
    XCTAssertTrue(path.hasSuffix("getTspSdkToken"))
    XCTAssertEqual(headers["Authorization"], "qq-swapped-sdk")
    XCTAssertNil(headers["x-Rc-Pwd"])
  }
  func testDenialKeepsSessionAndDoesNotRetry() async throws {
    let h = FakeHTTP([.init(status: 200, body: "{\"code\":1007003007,\"msg\":\"image expired\"}")])
    let c = try await client(h), before = await c.exportSession()
    do { try await c.loginQQSMS(phone: phone, code: code); XCTFail() }
    catch let error as QQLoginError {
      XCTAssertEqual(error.code, "1007003007"); XCTAssertEqual(error.message, "image expired")
    }
    let after = await c.exportSession(), count = await h.count()
    XCTAssertEqual(after.app, before.app); XCTAssertEqual(after.sdk, before.sdk)
    XCTAssertEqual(count, 1)
  }
  func testInvalidInputsDoNotSend() async throws {
    let h = FakeHTTP([]), c = try await client(h)
    for bad in ["", "0000000000", phone + "\n"] {
      do { _ = try await c.qqImageChallenge(phone: bad); XCTFail() } catch CheryError.invalidInput {}
    }
    for bad in ["", "123", "1234\n", "１２３４", "123456789"] {
      do { try await c.loginQQSMS(phone: phone, code: bad); XCTFail() } catch CheryError.invalidInput {}
    }
    for bad in ["", " ", "x\n", String(repeating: "x", count: 33)] {
      do { try await c.sendQQSMS(phone: phone, imageCode: bad); XCTFail() } catch CheryError.invalidInput {}
    }
    let count = await h.count(); XCTAssertEqual(count, 0)
  }
}
