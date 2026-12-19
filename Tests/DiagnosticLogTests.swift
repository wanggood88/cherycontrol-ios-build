import CheryVehicleSDK
import Foundation
import XCTest
@testable import CheryCore

private actor DiagnosticFixture: HTTPTransport {
    var count = 0
    let fails: Bool
    init(fails: Bool = false) { self.fails = fails }
    func request(method: String, url: URL, headers: [String: String], body: String?, timeout: TimeInterval) async throws -> HTTPResponse {
        count += 1
        if fails { throw CheryError.transport }
        return HTTPResponse(status: 400, body: "{\"status\":5001,\"data\":{\"refreshToken\":\"short-secret\"},\"message\":\"验证码 001234 已失效\"}")
    }
}
final class DiagnosticLogTests: XCTestCase {
    private func make(limit: Int = 2_000_000) -> (DiagnosticLog, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        return (DiagnosticLog(directory: dir, defaults: defaults, limit: limit), dir)
    }
    func testDisabledByDefaultAndRawHistoryCanBeRedactedOnExport() throws {
        let (log, dir) = make(); defer { try? FileManager.default.removeItem(at: dir) }
        log.record("disabled", ["token": "hidden"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
        XCTAssertTrue(log.redacts)
        log.configure(enabled: true, redacts: false)
        log.record("sample", ["accessToken": "short-secret", "phone": "13800138000", "vin": "LVTDEMA1234567890", "latitude": 31.2, "platform": 1])
        let raw = try log.export(redacted: false); defer { try? FileManager.default.removeItem(at: raw) }
        XCTAssertTrue(try String(contentsOf: raw).contains("short-secret"))
        let safe = try log.export(redacted: true); defer { try? FileManager.default.removeItem(at: safe) }
        let text = try String(contentsOf: safe)
        for secret in ["short-secret", "13800138000", "LVTDEMA1234567890", "31.2"] { XCTAssertFalse(text.contains(secret)) }
        XCTAssertTrue(text.contains("7890")); XCTAssertTrue(text.contains("platform"))
        log.configure(enabled: false, redacts: true)
        log.record("should_not_exist")
        let stopped = try log.export(redacted: false); defer { try? FileManager.default.removeItem(at: stopped) }
        XCTAssertFalse(try String(contentsOf: stopped).contains("should_not_exist"))
        try log.clear()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 0)
    }
    func testTransportDecodesEnvelopeRedactsSecretsAndDoesNotRetryFailure() async throws {
        let (log, dir) = make(); defer { try? FileManager.default.removeItem(at: dir) }
        log.configure(enabled: true, redacts: true)
        let key = Data(repeating: 7, count: 16)
        let body = try ProtocolCrypto.appEncrypt("{\"verificationCode\":\"001234\",\"mobile\":\"13800138000\",\"platform\":1}", key: key)
        let fixture = DiagnosticFixture()
        let transport = DiagnosticTransport(base: fixture, log: log, envelopeKey: key)
        let response = try await transport.request(method: "POST", url: URL(string: "https://example.com/test")!, headers: ["Authorization": "short-secret"], body: body, timeout: 3)
        XCTAssertEqual(response.status, 400)
        let file = try log.export(redacted: true); defer { try? FileManager.default.removeItem(at: file) }
        let text = try String(contentsOf: file)
        XCTAssertTrue(text.contains("5001")); XCTAssertTrue(text.contains("platform"))
        for secret in ["001234", "13800138000", "short-secret", body] { XCTAssertFalse(text.contains(secret)) }
        let failing = DiagnosticFixture(fails: true)
        do { _ = try await DiagnosticTransport(base: failing, log: log).request(method: "POST", url: URL(string: "https://example.com/control")!, headers: [:], body: "{}", timeout: 3); XCTFail() } catch CheryError.transport {}
        let count = await failing.count; XCTAssertEqual(count, 1)
    }
    func testRedactorPreservesRoutesAndCorrelationWithoutLeakingVehicleIdentity() throws {
        let uuid = "28C670B6-45DE-471F-8884-4DDF2E8D546C"
        let nonce = "AB1234567890ABCDEF1234567890ABCD"
        let route = "https://cloudrivechery.mychery.com:443/cheryAppControl/remoteResult/find"
        let value: [String: Any] = ["id": uuid, "requestId": nonce, "nonce": nonce, "appId": "356309228802482809", "seq": "server-receipt-sequence-0123456789", "url": route,
            "wire_url": route + "?access_token=short-secret&terminal=3", "hostName": "测试姓名", "lat": "27.123456", "lon": "112.123456", "iccid": "123456789012345678901", "bleMac": "AA:BB:CC:DD:EE:FF", "sn": "test-device-serial", "vin": "LVTDEMA1234567890"]
        let safe = try XCTUnwrap(DiagnosticRedactor.clean(value) as? [String: Any])
        for key in ["id", "requestId", "nonce", "appId", "seq", "url"] { XCTAssertEqual(safe[key] as? String, value[key] as? String) }
        let again = try XCTUnwrap(DiagnosticRedactor.clean(safe) as? [String: Any])
        XCTAssertEqual(again["id"] as? String, uuid); XCTAssertEqual(again["vin"] as? String, "[VIN…7890]")
        for key in ["hostName", "lat", "lon", "iccid", "bleMac", "sn"] { XCTAssertEqual(again[key] as? String, "[REDACTED]") }
        let url = try XCTUnwrap(URLComponents(string: safe["wire_url"] as! String))
        XCTAssertEqual(url.path, "/cheryAppControl/remoteResult/find")
        XCTAssertEqual(url.queryItems?.first?.value, "[REDACTED]")
        XCTAssertEqual(url.queryItems?.last?.value, "3")
    }

    func testRotationAndOversizedRecordStayBoundedAndValidJSON() throws {
        let (log, dir) = make(limit: 1200); defer { try? FileManager.default.removeItem(at: dir) }
        log.configure(enabled: true, redacts: false)
        for i in 0..<30 { log.record("record", ["i": i, "payload": String(repeating: "x", count: 400)]) }
        XCTAssertLessThanOrEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 3)
        log.record("large", ["body": String(repeating: "s", count: 150_000)])
        let file = try log.export(redacted: false); defer { try? FileManager.default.removeItem(at: file) }
        let data = try Data(contentsOf: file)
        XCTAssertLessThan(data.count, 5000)
        for line in data.split(separator: 10) { XCTAssertNoThrow(try JSONSerialization.jsonObject(with: Data(line))) }
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("128 KB"))
    }
}
