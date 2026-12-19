import XCTest
import Foundation
@testable import CheryVehicleSDK
final class STSPTests: XCTestCase {
  func testBase64AcceptsIndividualASCIIWhitespaceScalars() {
    for separator in ["\n", "\r", "\r\n", "\t", " "] {
      XCTAssertEqual(STSP.base64("YQ" + separator + "=="), Data("a".utf8))
    }
    XCTAssertNil(STSP.base64("YQ!=="))
  }
  func testBundledSPKIPublicKey() throws { _ = try STSP.publicKey(STSP.settings()) }
  func testSyntheticRSAAndAESAndVIN() throws {
    let f = try JSON.parse(String(contentsOf: Bundle.module.url(forResource: "stsp_vectors", withExtension: "json")!))
    let config: JSON = .object(["public_key_base64": f["public_key_base64"]])
    let auth = try STSP.recover(f["auth"].text, config: config)
    XCTAssertEqual(auth["userId"].text, "synthetic-auth-user")
    let key = STSP.aesKey(auth["aesKey"].text)
    XCTAssertEqual(key.map { String(format: "%02x", $0) }.joined(), f["aes_key_hex"].text)
    let response: JSON = .object(["status": .string("SUCCEED"), "errorCode": .number(200), "body": .string(" \r\n" + f["state"].text + "\t")])
    let raw = try STSP.decode(response, config: config, key: key)
    let state = try STSP.state(raw, vin: "LAAAAAAAAAAAAAAAA")
    XCTAssertEqual(state["electricitySurplus"], .number(71)); XCTAssertEqual(state["electricitymileage"], .number(123));XCTAssertEqual(state["lat"], .number(31));XCTAssertEqual(state["latitude"], .null)
    XCTAssertThrowsError(try STSP.state(raw, vin: "LVVTEST0000000002"))
    XCTAssertThrowsError(try STSP.recover("AA==", config: config))
    XCTAssertThrowsError(try STSP.decode(.object(["status": .string("SUCCEED"), "errorCode": .number(200), "body": .string(f["state"].text + "!")]), config: config, key: key))
    for (source, lock, trunk) in [("1","0","1"),("2","1","0"),("9","0xFFFF","0xFFFF")] {
      let value = try STSP.state(.object(["vin":.string("LAAAAAAAAAAAAAAAA"),"doorLock":.string(source),"trunkDoor":.string(source)]),vin:"LAAAAAAAAAAAAAAAA")
      XCTAssertEqual(value["doorLock"].text,lock);XCTAssertEqual(value["trunkDoor"].text,trunk)
    }
    XCTAssertThrowsError(try STSP.decode(.object(["status": .string("FAILED"), "errorCode": .string("DENIED"), "errorMessage": .string("fixture denial"), "extMessage": .string("fixture detail")]), config: config, key: key)) { error in
      XCTAssertEqual((error as? STSPError)?.serverMessage, "fixture denial");XCTAssertEqual((error as? STSPError)?.extMessage,"fixture detail")
    }
  }
  func testControlMappingAndReceipt() throws {
    let lock = try STSP.control("lock",params:[:]);XCTAssertEqual(JSON.object(lock),try JSON.parse("""
    {"modelCode":"KX65EV","pcode":"","command":{"code":"Fortification","value":"0"}}
    """));XCTAssertEqual(lock["command"]?["code"],.string("Fortification"));XCTAssertEqual(lock["command"]?["value"],.string("0"))
    let air = try STSP.control("air",params:["airControlType":.string("1"),"temperature":.string("24")]);XCTAssertEqual(air["command"]?["value"],.number(1));XCTAssertEqual(air["command"]?["extCmd"].array?[0]["value"],.number(24))
    XCTAssertEqual(JSON.object(air),try JSON.parse("""
    {"modelCode":"KX65EV","pcode":"","command":{"code":"AutoAirConditioner","value":1,"extCmd":[{"code":"mainAcTemperature","value":24},{"code":"viceAcTemperature","value":24}]}}
    """))
    XCTAssertNil(try STSP.control("air",params:["airControlType":.string("0")])["command"]?["extCmd"].object)
    XCTAssertEqual(try STSP.control("engine_start",params:[:])["command"]?["value"],.number(1))
    XCTAssertThrowsError(try STSP.control("air",params:["airControlType":.string("1"),"temperature":.string("24"),"mSeatHeating":.string("1")]))
    XCTAssertThrowsError(try STSP.control("air",params:["airControlType":.string("1"),"airType":.string("1")]))
    let ticket = CommandTicket(vin:"LAAAAAAAAAAAAAAAA",seq:"fixture-command",action:"lock",platform:2)
    for bad in ["0", "", "\r\n"] { XCTAssertThrowsError(try STSP.sendId(.object(["sendId":.string(bad)]),ticket:ticket)) { if case CheryError.uncertain = $0 {} else { XCTFail() } } }
    for temperature in ["15", "33", "NaN", "Infinity"] { XCTAssertThrowsError(try STSP.control("air",params:["airControlType":.string("1"),"temperature":.string(temperature)])) }
    for temperature in ["16", "32"] { _ = try STSP.control("air",params:["airControlType":.string("1"),"temperature":.string(temperature)]) }
    for (status,expected) in [("CMD_SUCCEED","success"),("CMD_START_SUCCEED","success"),("CMD_PROCESSING","pending"),("CMD_FAILED","failed")] {
      let result = try STSP.result(.object(["sendId":.string(ticket.seq),"status":.string(status),"failedReason":.string("fixture reason")]),ticket:ticket);XCTAssertEqual(result.status,expected);XCTAssertEqual(result.message,"fixture reason")
    }
    XCTAssertThrowsError(try STSP.result(.object(["sendId":.string("other"),"status":.string("CMD_SUCCEED")]),ticket:ticket))
  }
  func testExpandedMappingsAndRawValidation() throws {
    for (action,code,value) in [("unlock","Fortification","1"),("engine_start","StartVehicle","1"),("engine_stop","StartVehicle","2"),("window_close","WINDOW_ALL","2"),("window_vent","WINDOW_ALL","1")] {
      let cmd=try STSP.control(action,params:[:])["command"]!;XCTAssertEqual(cmd["code"].text,code);XCTAssertEqual(cmd["value"].text,value)
    }
    let windows=try STSP.control("window_open",params:[:])["command"]!;XCTAssertEqual(windows["code"].text,"WinSkylight");XCTAssertEqual(windows["extCmd"].array?.count,4);XCTAssertEqual(windows["extCmd"].array?[0]["value"],.number(2))
    let raw:JSON = .object(["code":.string("BATTERY_BAG_HEAT"),"value":.number(1),"preOutTime":.string("08:30")]);XCTAssertEqual(try STSP.rawBody(raw)["command"],raw)
    for bad:JSON in [.object(["code":.string("")]),.object(["code":.string("x"),"value":.object([:])]),.object(["code":.string("x"),"bad-key":.number(1)]),.object(["code":.string("x"),"extCmd":.array([.number(1)])])] {XCTAssertThrowsError(try STSP.rawBody(bad))}
    var deep:JSON = .object(["code":.string("x")]);for _ in 0..<10 {deep = .object(["code":.string("x"),"extCmd":.array([deep])])};XCTAssertThrowsError(try STSP.rawBody(deep))
  }
  func testHostJournalRunsBeforeSingleRequestAndStorageFailureAborts() async throws {
    final class State: @unchecked Sendable {
      let lock = NSLock()
      var saved: CommandTicket?
      var requests = 0
      func save(_ value: CommandTicket) { lock.withLock { saved = value } }
      func send(_ ticket: CommandTicket) -> JSON {
        lock.withLock { XCTAssertEqual(saved, ticket); requests += 1 }
        return .object(["sendId": .string("fixture-send")])
      }
    }
    enum StorageError: Error { case unavailable }
    let ticket = CommandTicket(vin:"LAAAAAAAAAAAAAAAA",seq:"",action:"lock",accepted:false,platform:2)
    let state = State()
    let ack = try await STSP.controlRequest(ticket: ticket, beforeSubmit: { state.save($0) }) { state.send(ticket) }
    XCTAssertEqual(try STSP.sendId(ack, ticket: ticket), "fixture-send")
    XCTAssertEqual(state.requests, 1)
    do {
      _ = try await STSP.controlRequest(ticket: ticket, beforeSubmit: { _ in throw StorageError.unavailable }) { state.send(ticket) }
      XCTFail()
    } catch StorageError.unavailable {}
    XCTAssertEqual(state.requests, 1)
    do {
      _ = try await STSP.controlRequest(ticket: ticket, beforeSubmit: { state.save($0) }) { throw CheryError.transport }
      XCTFail()
    } catch CheryError.uncertain(let original) { XCTAssertEqual(original, ticket) }
    do {
      _ = try await STSP.controlRequest(ticket: ticket, beforeSubmit: { state.save($0) }) { throw STSPError(code:"DENIED",serverMessage:"fixture",extMessage:"") }
      XCTFail()
    } catch let error as STSPError { XCTAssertEqual(error.code, "DENIED") }
  }
  func testSTSPCatalogDoesNotRequireNTSPTimersAndLockParameterSelectsDirection() throws {
    for (type, expected) in [("0", "0"), ("1", "1")] {
      let params = try ControlCatalog.validatedParameters(action:"lock",parameters:["lockType":.string(type)],platform:"2")
      XCTAssertEqual(try STSP.control("lock",params:params)["command"]?["value"], .string(expected))
    }
    XCTAssertNoThrow(try ControlCatalog.validatedParameters(action:"engine",parameters:["controlType":.string("1")],platform:"2"))
    XCTAssertNoThrow(try ControlCatalog.validatedParameters(action:"air",parameters:["airControlType":.string("1"),"temperature":.string("24")],platform:"2"))
    XCTAssertThrowsError(try ControlCatalog.validatedParameters(action:"engine",parameters:["controlType":.string("1")],platform:"0"))
  }
  func testPlatformTwoControlNoFallback() async throws {
    let h = FakeHTTP([.init(status:200,body:"{\"status\":200,\"data\":[{\"vin\":\"LAAAAAAAAAAAAAAAA\",\"platform\":2}]}")])
    let c = try CheryClient(config:.bundled(),transport:h)
    var s = Session();s.app = ["accessToken":.string("fixture-app")];try await c.importSession(s)
    do { _ = try await c.controls.vehicleInspection(vin:"LAAAAAAAAAAAAAAAA",allowUnverified:true);XCTFail() } catch { if case CheryError.unsupported = error {} else { XCTFail() } }
    let count = await h.count();XCTAssertEqual(count,1)
  }
}
