import XCTest
import CheryVehicleSDK
@testable import CheryCore

private let stspVIN = "LAAAAAAAAAAAAAAAA"
private final class STSPCredentials: VehicleCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var session: Session?
    private var ticket: CommandTicket?
    init() {
        var value = Session()
        value.app = ["accessToken": .string("fixture-app")]
        value.sdk = ["sdk_token": .string("fixture-sdk"), "userId": .string("fixture-user"), "stspUserId": .string("fixture-stsp-user")]
        session = value
    }
    func loadSession() throws -> Session? { lock.withLock { session } }
    func saveSession(_ value: Session) throws { lock.withLock { session = value } }
    func clearSession() throws { lock.withLock { session = nil } }
    func loadTicket() throws -> CommandTicket? { lock.withLock { ticket } }
    func saveTicket(_ value: CommandTicket) throws { lock.withLock { ticket = value } }
    func clearTicket() throws { lock.withLock { ticket = nil } }
}
private actor STSPDeniedHTTP: HTTPTransport {
    var paths: [String] = []
    func requests() -> [String] { paths }
    func request(method: String, url: URL, headers: [String: String], body: String?, timeout: TimeInterval) async throws -> HTTPResponse {
        paths.append(url.path)
        if url.path.contains("car-manage/list") {
            return HTTPResponse(status: 200, body: "{\"status\":200,\"data\":[{\"vin\":\"LAAAAAAAAAAAAAAAA\",\"platform\":2,\"powerType\":2}]}")
        }
        if url.path == "/app-vehicle/v1/appKey/sdkAuth" {
            return HTTPResponse(status: 200, body: "{\"status\":\"FAILED\",\"errorCode\":\"FIXTURE_DENIED\",\"errorMessage\":\"fixture refusal\"}")
        }
        XCTFail("Unexpected fallback: \(url.path)")
        throw CheryError.unsupported
    }
}
final class STSPIntegrationTests: XCTestCase {
    func car() throws -> Vehicle {
        try Vehicle(.object(["vin": .string(stspVIN), "platform": .number(2), "powerType": .number(2), "vehicleName": .string("STSP 测试")]))
    }
    func testPlatformTwoLibraryAndShortcutPolicy() throws {
        let vehicle = try car()
        XCTAssertTrue(vehicle.isSTSP)
        XCTAssertTrue(vehicle.supportsRemoteControl)
        XCTAssertEqual(vehicle.platformLabel, "STSP 云端")
        XCTAssertEqual(vehicle.powertrain, "hybrid")
        XCTAssertEqual(try VehicleShortcutPolicy.vehicle(id: vehicle.id, from: [vehicle]), vehicle)
        XCTAssertEqual(Set(ControlLibrary.definitions(for: vehicle).map { $0.0 }), ControlLibrary.stspActions.union(STSPFeatureOptions.definitions.keys))
        XCTAssertEqual(VehicleDataLibrary.keys(for: vehicle), ["state", "permissions"])
        for action in VehicleAction.allCases {
            XCTAssertEqual(ControlLibrary.allows("basic:" + action.rawValue, vehicle: vehicle), true)
        }
        var ev = vehicle; ev.powertrain = "electric"
        XCTAssertFalse(ControlLibrary.allows("basic:engineStart", vehicle: ev))
        XCTAssertFalse(ControlLibrary.allows("engine", vehicle: ev))
        XCTAssertTrue(ControlLibrary.allows("basic:airOff", vehicle: ev))
        XCTAssertTrue(HomeQuickActionStore.recommended(vehicle: vehicle, provider: .chery).contains { $0.action == .findCar })
        XCTAssertFalse(VehicleAction.engineStart.confirmHint(for: vehicle).contains("15 分钟"))
    }
    func testSTSPConfigurationUsesItsOwnParameterRulesAndPersists() throws {
        let vehicle = try car()
        let controls: [ConfiguredControl] = [
            .init(title: "解锁", action: "lock", parameters: ["lockType": .string("1")]),
            .init(title: "启动", action: "engine", parameters: ["controlType": .string("1")]),
            .init(title: "空调", action: "air", parameters: ["airControlType": .string("1"), "temperature": .string("24")]),
            .init(title: "关窗", action: "window", parameters: ["controlType": .string("0")]),
            .init(title: "尾门", action: "tailgate", parameters: ["controlType": .string("1")])
        ]
        let suite = "stsp-layout-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ControlAreaStore(defaults: defaults)
        try store.save(controls, for: vehicle)
        XCTAssertEqual(store.load(for: vehicle), controls)
        for control: ConfiguredControl in [
            .init(title: "定时", action: "engine", parameters: ["controlType": .string("1"), "times": .number(15)]),
            .init(title: "座椅", action: "air", parameters: ["mSeatHeating": .string("1")]),
            .init(title: "温度缺失", action: "air", parameters: ["airControlType": .string("1")]),
            .init(title: "分窗", action: "window", parameters: ["lfType": .number(1)]),
            .init(title: "充电", action: "charge_appoint_control"),
            .init(title: "覆盖VIN", action: "lock", parameters: ["lockType": .string("0"), "vin": .string(stspVIN)])
        ] { XCTAssertThrowsError(try ControlLibrary.validate(control, vehicle: vehicle), control.title) }
    }
    func testNormalizedSTSPStateKeepsEnergyAndDoesNotGuessOtherEnums() throws {
        let raw: JSON = .object(["doorLock": .string("0"), "trunkDoor": .string("1"),
            "soc": .number(0), "electricitySurplus": .number(0), "electricitymileage": .number(135),
            "mileageSurplus": .number(397), "odometer": .number(12345),
            "airState": .string("0"), "engineState": .string("1"), "frontLeftWindowState": .string("0"),
            "acquisitionTime": .number(1796083200000)])
        let state = VehicleSnapshot(stsp: raw)
        XCTAssertEqual(state.batteryPercent, "0")
        XCTAssertEqual(state.electricRangeKm, "135")
        XCTAssertEqual(state.rangeKm, "397")
        XCTAssertEqual(state.odometerKm, "12345")
        XCTAssertEqual(state.isLocked, true)
        XCTAssertNil(state.isAirOn)
        XCTAssertNil(state.isEngineRunning)
        XCTAssertNil(state.windowState)
        XCTAssertTrue(state.windowReadings.isEmpty)
        XCTAssertTrue(state.updatedAt.hasPrefix("2026-12-01") || state.updatedAt.hasPrefix("2026-11-30"))
        XCTAssertEqual(state.updatedAt, VehicleSnapshot(stsp: .object(["uploadTime": .number(1796083200)])).updatedAt)
        XCTAssertEqual(VehicleSnapshot(stsp: .object(["acquisitionTime": .string("0xFF")])).updatedAt, "未知")
        let closure = VehicleClosureStatus(snapshot: state)
        XCTAssertTrue(closure.hasUnclosed)
        XCTAssertTrue(closure.hasUnknown)
        XCTAssertEqual(closure.readings.first { $0.kind == .trunk }?.state, .notClosed)
    }
    func testReadAndSubmitAuthFailureStayOnSTSPWithoutLosingLogin() async throws {
        for operation in 0..<6 {
            let store = STSPCredentials(), http = STSPDeniedHTTP()
            let service = try VehicleService(config: .bundled(), transport: http, store: store)
            let restored = try await service.restore(); XCTAssertTrue(restored)
            do {
                switch operation {
                case 0: _ = try await service.state(vin: stspVIN)
                case 1: _ = try await service.location(vin: stspVIN)
                case 2: _ = try await service.permissions(vin: stspVIN)
                case 3: _ = try await service.submit(.lock, vin: stspVIN)
                case 4: _ = try await service.submit(.findCar, vin: stspVIN)
                default: _ = try await service.submitConfigured(.init(title: "快速降温", action: "stspFeature:rapid_cool", parameters: ["enabled": .number(1)]), vin: stspVIN)
                }
                XCTFail("Fixture must reject")
            } catch let error as STSPError {
                XCTAssertEqual(error.code, "FIXTURE_DENIED")
                XCTAssertTrue(ErrorFormatter.message(for: error).contains("fixture refusal"))
            }
            XCTAssertNotNil(try store.loadSession())
            XCTAssertNil(try store.loadTicket())
            let paths = await http.requests()
            XCTAssertEqual(paths.last, "/app-vehicle/v1/appKey/sdkAuth")
            XCTAssertFalse(paths.contains { $0.contains("/asd/") || $0.contains("/asc/") || $0.contains("/cheryApp") })
        }
    }
    func testUnsupportedSTSPActionsRejectedBeforeAnyControlRequest() async throws {
        let store = STSPCredentials(), http = STSPDeniedHTTP()
        let service = try VehicleService(config: .bundled(), transport: http, store: store)
        _ = try await service.restore()
        do { _ = try await service.readData("charge", parameters: [:], vin: stspVIN); XCTFail() } catch CheryError.unsupported {}
        let paths = await http.requests()
        XCTAssertTrue(paths.allSatisfy { $0.contains("car-manage/list") })
        XCTAssertNil(try store.loadTicket())
    }
}
