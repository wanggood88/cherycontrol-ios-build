import Foundation
import XCTest
import CheryVehicleSDK
@testable import CheryCore

private let qqVIN = "LAAAAAAAAAAAAAAAA"
private final class QQMemoryStore: VehicleCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var session: Session?
    private var ticket: CommandTicket?
    private var binding: QQManualBinding?
    init() {
        var s = Session(); s.phone = "00000000000"
        s.app = ["accessToken": .string("fixture-qq-token")]
        s.sdk = ["sdk_token": .string("fixture-sdk"), "userId": .string("fixture-user")]
        session = s
    }
    func loadSession() throws -> Session? { lock.withLock { session } }
    func saveSession(_ value: Session) throws { lock.withLock { session = value.sanitized() } }
    func clearSession() throws { lock.withLock { session = nil } }
    func loadTicket() throws -> CommandTicket? { lock.withLock { ticket } }
    func saveTicket(_ value: CommandTicket) throws { lock.withLock { ticket = value } }
    func clearTicket() throws { lock.withLock { ticket = nil } }
    func loadQQBinding() throws -> QQManualBinding? { lock.withLock { binding } }
    func saveQQBinding(_ value: QQManualBinding?) throws { lock.withLock { binding = value } }
}
private actor QQAppHTTP: HTTPTransport {
    let store: QQMemoryStore
    var empty = false
    var lost = false
    var invalidVIN = false
    var paths: [String] = []
    var controlBody: JSON?
    var journaled = false
    init(_ store: QQMemoryStore) { self.store = store }
    func configure(empty: Bool = false, lost: Bool = false, invalidVIN: Bool = false) { self.empty = empty; self.lost = lost; self.invalidVIN = invalidVIN }
    func snapshot() -> ([String], JSON?, Bool) { (paths, controlBody, journaled) }
    func request(method: String, url: URL, headers: [String: String], body: String?, timeout: TimeInterval) async throws -> HTTPResponse {
        paths.append(url.path)
        let value: JSON
        switch url.path {
        case "/iapp/appUserCar/v2/myCarList":
            guard method == "GET", headers["Authorization2"] == "fixture-qq-token" else { throw CheryError.authentication }
            value = .object(["code": .number(0), "data": .array(empty ? [] : [.object(["vinCode": .string(qqVIN), "carName": .string("QQ3")])])])
        case "/iapp/user/generateValidateCode":
            value = .object(["code": .number(0), "data": .object(["imageBase64": .string("fixture-image")])])
        case "/iapp/user/sms/send/withImage":
            value = .object(["code": .number(0), "data": .null])
        case "/iapp/user/loginWithBody2":
            value = .object(["code": .number(0), "data": .object(["token": .string("fixture-qq-token"), "tokenExpireTime": .number(4102444800000)])])
        case "/asd/v1/rt/data":
            value = .object(["code": .string("000000"), "body": .object(["vin": .string(invalidVIN ? "LBBBBBBBBBBBBBBBB" : qqVIN), "electricitySurplus": .number(80), "lat": .number(31.2), "lon": .number(121.5)])])
        case "/asc/v1/vc/lockControl", "/asc/v1/vc/airControl", "/asc/v1/vc/chargeAppointControl":
            let data = try JSON.parse(body ?? "{}")
            controlBody = data
            journaled = try store.loadTicket()?.seq == data["seq"].text
            if lost { throw URLError(.timedOut) }
            value = .object(["code": .string("A00079")])
        default: throw VehicleShortcutError("Unexpected fixture path: " + url.path)
        }
        return HTTPResponse(status: 200, body: try value.compact())
    }
}
final class QQIntegrationTests: XCTestCase {
    private func service(_ store: QQMemoryStore, _ http: QQAppHTTP) throws -> VehicleService {
        try VehicleService(config: .bundled(), transport: http, store: store, qqMode: true)
    }
    func testDiscoveryAndStateUseQQListAndExplicitNTSP() async throws {
        let store = QQMemoryStore(), http = QQAppHTTP(QQMemoryStore())
        let svc = try service(store, http); _ = try await svc.restore()
        let cars = try await svc.vehicles()
        XCTAssertEqual(cars.first?.controlID, "qq:" + qqVIN)
        XCTAssertTrue(cars.first?.isPureElectric == true)
        let state = try await svc.state(vin: qqVIN)
        XCTAssertEqual(state.batteryPercent, "80")
        let paths = await http.snapshot().0
        XCTAssertFalse(paths.contains { $0.contains("car-manage") })
    }
    func testManualAuthorizedVINPersistsAndWrongResponseVINIsRejected() async throws {
        let store = QQMemoryStore(), http = QQAppHTTP(QQMemoryStore())
        await http.configure(empty: true)
        let svc = try service(store, http); _ = try await svc.restore()
        try await svc.addManualVehicle(vin: qqVIN)
        XCTAssertEqual(try store.loadQQBinding()?.vin, qqVIN)
        let restored = try service(store, http); _ = try await restored.restore()
        let cars = try await restored.vehicles()
        XCTAssertEqual(cars.map(\.vin), [qqVIN])
        await http.configure(empty: true, invalidVIN: true)
        do { try await svc.addManualVehicle(vin: qqVIN); XCTFail("wrong VIN accepted") } catch {}
        XCTAssertEqual(try store.loadQQBinding()?.vin, qqVIN)
    }
    func testLostControlRetainsOriginalJournalAndUnsupportedActionsNeverSubmit() async throws {
        let store = QQMemoryStore(), http = QQAppHTTP(store)
        await http.configure(lost: true)
        let svc = try service(store, http); _ = try await svc.restore()
        do { _ = try await svc.submit(.engineStart, vin: qqVIN, airTemp: 25, airMinutes: 5); XCTFail() } catch {}
        XCTAssertNil(try store.loadTicket())
        do { _ = try await svc.submit(.lock, vin: qqVIN, airTemp: 25, airMinutes: 5); XCTFail() } catch {}
        let (paths, body, journaled) = await http.snapshot()
        XCTAssertTrue(journaled)
        XCTAssertEqual(paths.filter { $0.hasPrefix("/asc/") }.count, 1)
        XCTAssertEqual(try store.loadTicket()?.seq, body?["seq"].text)
        do { _ = try await svc.submit(.lock, vin: qqVIN, airTemp: 25, airMinutes: 5); XCTFail() } catch {}
        let count = await awaitControlCount(http)
        XCTAssertEqual(count, 1)
    }
    private func awaitControlCount(_ http: QQAppHTTP) async -> Int { await http.snapshot().0.filter { $0.hasPrefix("/asc/") }.count }
    func testFixedAirParametersAndChargeReplacementValidation() throws {
        XCTAssertEqual(try QQControlPolicy.action(.airOn, temperature: 25, minutes: 5), "air_on")
        XCTAssertThrowsError(try QQControlPolicy.action(.airOn, temperature: 24, minutes: 10))
        let car = try Vehicle(vin: qqVIN, name: "QQ3", platform: "qq")
        XCTAssertFalse(ControlLibrary.allows("basic:findCar", vehicle: car))
        XCTAssertFalse(ControlLibrary.allows("charge_start_stop_control", vehicle: car))
        let shortcut = HomeQuickAction(title: "空调", vehicle: car, provider: .qq, action: .airOn)
        XCTAssertEqual(shortcut.temperature, 25); XCTAssertEqual(shortcut.minutes, 5)
        XCTAssertNoThrow(try shortcut.validate())
        var p: [String: JSON] = ["start": .string("23:00"), "end": .string("09:00"), "weekdays": .array((1...7).map { .number(Double($0)) }), "enabled": .bool(true), "planEnabled": .bool(true)]
        XCTAssertNoThrow(try QQChargePlan(parameters: p))
        p["weekdays"] = .array([.number(1.5)])
        XCTAssertThrowsError(try QQChargePlan(parameters: p))
        p["weekdays"] = .array([.number(1)]); p["end"] = .string("23:00")
        XCTAssertThrowsError(try QQChargePlan(parameters: p))
    }
    func testImageOnlyDoesNotSendSMSOrControlAndRedactionCoversChallenge() async throws {
        let store = QQMemoryStore(), http = QQAppHTTP(store)
        let svc = try service(store, http); _ = try await svc.restore()
        let image = try await svc.imageChallenge(phone: "00000000000")
        XCTAssertEqual(image, "fixture-image")
        let paths = await http.snapshot().0
        XCTAssertEqual(paths, ["/iapp/user/generateValidateCode"])
        let clean = DiagnosticRedactor.clean(["imageCode": "fixture-secret", "imageBase64": "fixture-image"]) as? [String: String]
        XCTAssertNotEqual(clean?["imageCode"], "fixture-secret")
        XCTAssertNotEqual(clean?["imageBase64"], "fixture-image")
    }
    func testSMSAndLoginUseQQEndpointsAndDropOldAccountBinding() async throws {
        let store = QQMemoryStore(), http = QQAppHTTP(QQMemoryStore())
        try store.saveQQBinding(QQManualBinding(phone: "00000000000", vin: qqVIN))
        let svc = try service(store, http); _ = try await svc.restore()
        _ = try await svc.sendSMSCode(phone: "00000000000", slideVerifyParam: .object(["imageCode": .string("abcd")]))
        XCTAssertEqual(try store.loadSession()?.app["accessToken"], .string("fixture-qq-token"))
        try await svc.loginSMS(phone: "00000000000", code: "001234")
        XCTAssertNil(try store.loadQQBinding())
        XCTAssertTrue(try store.loadSession()?.sdk.isEmpty == true)
        let paths = await http.snapshot().0
        XCTAssertEqual(paths, ["/iapp/user/sms/send/withImage", "/iapp/user/loginWithBody2"])
    }
    func testChargePlanWirePayloadUsesSinglePlanAndDurableReceipt() async throws {
        let store = QQMemoryStore(), http = QQAppHTTP(store)
        let svc = try service(store, http); _ = try await svc.restore()
        let p: [String: JSON] = ["start": .string("23:55"), "end": .string("09:00"), "weekdays": .array((1...7).map { .number(Double($0)) }), "enabled": .bool(true), "planEnabled": .bool(true)]
        let ticket = try await svc.submitConfigured(ConfiguredControl(title: "预约充电", action: "qq:chargeSchedule", parameters: p), vin: qqVIN)
        let (paths, body, journaled) = await http.snapshot()
        XCTAssertEqual(paths.filter { $0.hasPrefix("/asc/") }, ["/asc/v1/vc/chargeAppointControl"])
        XCTAssertEqual(body?["chargeAppointPlans"].array?.count, 1)
        XCTAssertEqual(body?["chargeAppointPlans"].array?.first?["startTime"], .number(1435))
        XCTAssertEqual(body?["chargeAppointPlans"].array?.first?["timeConsuming"], .number(545))
        XCTAssertTrue(journaled)
        XCTAssertEqual(try store.loadTicket()?.seq, ticket.seq)
    }

    func testQQPositionUsesAuthorizedListAndExplicitStateRead() async throws {
        let store = QQMemoryStore(), http = QQAppHTTP(QQMemoryStore())
        let svc = try service(store, http); _ = try await svc.restore()
        let location = try await svc.location(vin: qqVIN)
        XCTAssertEqual(location.latitude, 31.2)
        let paths = await http.snapshot().0
        XCTAssertEqual(paths, ["/iapp/appUserCar/v2/myCarList", "/asd/v1/rt/data"])
        XCTAssertNil(try store.loadTicket())
    }

}
