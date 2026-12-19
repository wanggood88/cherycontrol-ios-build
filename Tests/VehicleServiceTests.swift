import CheryVehicleSDK
import Foundation
import XCTest
@testable import CheryCore

private let testVIN = "LVTDEMA1234567890"
private enum StorageFailure: Error { case simulated }
private final class MemoryCredentials: VehicleCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var session: Session?
    private var ticket: CommandTicket?
    private var failTicket = false
    private var failRead = false
    private var saves = 0
    init() {
        var s = Session(); s.phone = "10000000000"
        s.app = ["accessToken": .string("synthetic-app")]
        s.sdk = ["sdk_token": .string("synthetic-sdk"), "userId": .string("synthetic-user"), "dtspUserId": .string("synthetic-dtsp-user")]
        session = s
    }
    func failTicketReads() { lock.withLock { failRead = true } }
    func failTicketWrites() { lock.withLock { failTicket = true } }
    func loadSession() throws -> Session? { lock.withLock { session } }
    func saveSession(_ value: Session) throws { lock.withLock { session = value.sanitized(); saves += 1 } }
    func sessionSaveCount() -> Int { lock.withLock { saves } }
    func clearSession() throws { lock.withLock { session = nil } }
    func loadTicket() throws -> CommandTicket? { try lock.withLock { if failRead { throw StorageFailure.simulated }; return ticket } }
    func saveTicket(_ value: CommandTicket) throws {
        try lock.withLock { if failTicket { throw StorageFailure.simulated }; ticket = value }
    }
    func clearTicket() throws { lock.withLock { ticket = nil } }
}
private actor AppHTTP: HTTPTransport {
    enum Reply { case accepted, lost, rejected }
    enum Receipt { case success, failure, intermediate, networkError, unauthorized, wrongVIN, wrongSequence }
    private let storage: MemoryCredentials
    var reply: Reply
    let platform: Int
    var receipt: Receipt = .success
    var controls: [(String, JSON)] = []
    var savedBeforeSend = false
    var dtspParameterRejected = false
    var dtspHTTPUnauthorized = false
    var powerType: JSON = .null
    var position: JSON = .object(["lat": .number(31.2155), "lon": .number(121.551)])
    var requestPaths: [String] = []
    func configurePosition(_ value: JSON) { position = value }
    func paths() -> [String] { requestPaths }
    func configurePureElectric() { powerType = .number(1) }
    var dtspWakeupFailed = false
    func failWakeup() { dtspWakeupFailed = true }
    var lastControlTimeout: TimeInterval = 0
    func configureDTSP(parameterRejected: Bool = false, httpUnauthorized: Bool = false) {
        dtspParameterRejected = parameterRejected; dtspHTTPUnauthorized = httpUnauthorized
    }
    func controlTimeout() -> TimeInterval { lastControlTimeout }
    var failSMSSend = false
    var failSMSLogin = false
    var smsSendCount = 0
    var smsLoginCount = 0
    func configureSMS(sendFailure: Bool = false, loginFailure: Bool = false) { failSMSSend = sendFailure; failSMSLogin = loginFailure }
    func smsCounts() -> (Int, Int) { (smsSendCount, smsLoginCount) }
    init(storage: MemoryCredentials, reply: Reply = .accepted, platform: Int = 0) { self.storage = storage; self.reply = reply; self.platform = platform }
    func setReceipt(_ value: Receipt) { receipt = value }
    func commandCount() -> Int { controls.count }
    func lastCommand() -> (String, JSON)? { controls.last }
    func journaled() -> Bool { savedBeforeSend }
    func response(_ json: JSON) throws -> HTTPResponse { HTTPResponse(status: 200, body: try json.compact()) }
    func request(method: String, url: URL, headers: [String: String], body: String?, timeout: TimeInterval) async throws -> HTTPResponse {
        requestPaths.append(url.path)
        let payload = (try? JSON.parse(body ?? "null")) ?? .null
        if url.path.hasSuffix("common/mobile/sms") {
            smsSendCount += 1
            if failSMSSend { throw CheryError.transport }
            return try response(.object(["status": .number(200), "data": .null]))
        }
        if url.path.hasSuffix("mobile-code-login") {
            smsLoginCount += 1
            if failSMSLogin { return try response(.object(["status": .number(400), "message": .string("验证码 001234 已失效")])) }
            return try response(.object(["status": .number(200), "data": .object(["accessToken": .string("sms-new-app"), "refreshToken": .string("sms-refresh")])]))
        }
        if url.path.contains("car-manage/list") {
            return try response(.object(["status": .number(200), "data": .array([.object(["vin": .string(testVIN), "platform": .number(Double(platform)), "vehicleName": .string("测试车辆"), "powerType": powerType, "airType": .string("1"), "vehicleTypeId": .string("test"), "autMethod": .string("1,2")])])]))
        }
        if url.path == "/cheryAppData/vehicleRealtimeData/getVehicleConditionData" {
            var data = position.object ?? [:]; data["vin"] = .string(testVIN)
            return try response(.object(["resultCode": .string("200"), "data": .object(data)]))
        }
        if url.path.hasPrefix("/cheryAppControl/vehicleRemoteControl/vehicleCommand/") {
            let saved = try storage.loadTicket()
            savedBeforeSend = saved?.platform == 1 && saved?.seq == "" && saved?.accepted == false
            let data = try JSON.parse(payload["data"].text)
            controls.append((url.path, data))
            lastControlTimeout = timeout
            if dtspHTTPUnauthorized { return HTTPResponse(status: 401, body: "{}") }
            if dtspWakeupFailed { return try response(.object(["resultCode": .string("616"), "resultMessage": .string("车辆唤醒失败，请稍后重试"), "data": .string("")])) }
            if dtspParameterRejected { return try response(.object(["resultCode": .string("401"), "resultMessage": .string("请求参数格式不正确"), "data": .string("")])) }
            switch reply {
            case .accepted: return try response(.object(["resultCode": .string("200"), "data": .object(["seq": .string("dtsp-server-seq")])]))
            case .lost: throw CheryError.transport
            case .rejected: return try response(.object(["resultCode": .string("DENIED")]))
            }
        }
        if url.path == "/cheryAppControl/remoteResult/find" {
            if receipt == .intermediate {
                return try response(.object(["resultCode": .string("1008"), "resultMessage": .string("无数据"), "data": .string("")]))
            }
            if receipt == .failure {
                return try response(.object(["resultCode": .string("200"), "data": .object(["vin": .string(testVIN), "seq": .string("dtsp-server-seq"), "result": .number(1), "codeMsg": .string("车门未上锁，无法远控"), "codeList": .array([.object(["code": .string("11")])])])]))
            }
            return try response(.object(["resultCode": .string("200"), "data": .object(["vin": .string(testVIN), "seq": .string("dtsp-server-seq"), "result": .number(0)])]))
        }
        if url.path.contains("/asc/") {
            let ticket = try storage.loadTicket()
            savedBeforeSend = ticket?.seq == payload["seq"].text && ticket?.vin == testVIN && ticket?.accepted == false
            controls.append((url.path, payload))
            switch reply {
            case .accepted: return try response(.object(["code": .string("A00079")]))
            case .lost: throw CheryError.transport
            case .rejected: return try response(.object(["code": .string("DENIED")]))
            }
        }
        if url.path.hasSuffix("control/result") {
            if receipt == .networkError { throw CheryError.transport }
            if receipt == .unauthorized { return HTTPResponse(status: 401, body: "{}") }
            let vin = receipt == .wrongVIN ? "LVTDEMA1234567891" : payload["vin"].text
            let seq = receipt == .wrongSequence ? "old-sequence" : payload["seq"].text
            return try response(.object(["code": .string("000000"), "body": .object(["content": .object(["vin": .string(vin), "serviceType": .string("5A03"), "data": .object(["seq": .string(seq), "result": .string(receipt == .failure ? "4" : receipt == .intermediate ? "2" : "5"), "hasAsy": .string(receipt == .intermediate ? "1" : "0")])])])]))
        }
        if url.path.hasSuffix("rt/data") {
            return try response(.object(["code": .string("000000"), "body": .object(["vin": payload["vin"], "doorLock": .string("0"), "airState": .string("0")])]))
        }
        if url.path.hasSuffix("vehicle/location") {
            return try response(.object(["code": .string("000000"), "body": .object(["lat": .number(31.2155), "lon": .number(121.551)])]))
        }
        if url.path.hasSuffix("common/secret") {
            return try response(.object(["status": .number(200), "data": .object(["random": .string("0123456789abcdef"), "iv": .string("abcdefghijklmnop")])]))
        }
        if url.path.contains("token/secret/app") {
            return try response(.object(["status": .number(200), "data": .object(["accessToken": .string("synthetic-new-app"), "refreshToken": .string("synthetic-refresh")])]))
        }
        throw CheryError.unsupported
    }
}

private actor ExpiredRefreshHTTP: HTTPTransport {
    enum Reply { case expired, invalidRequest, serverError, networkError, renewed }
    let reply: Reply
    var paths: [String] = []
    init(_ reply: Reply) { self.reply = reply }
    func request(method: String, url: URL, headers: [String: String], body: String?, timeout: TimeInterval) async throws -> HTTPResponse {
        paths.append(url.path)
        if url.path.hasSuffix("car-manage/list") {
            if reply == .renewed && paths.count == 3 { return HTTPResponse(status: 200, body: "{\"status\":200,\"data\":[]}") }
            return HTTPResponse(status: 401, body: "{\"status\":401,\"message\":\"未认证\"}")
        }
        if url.path == "/api/v1/uaa/oauth/refresh-token" {
            switch reply {
            case .expired: return HTTPResponse(status: 200, body: "{\"status\":400,\"data\":null,\"message\":\"访问令牌查询失败\"}")
            case .invalidRequest: return HTTPResponse(status: 200, body: "{\"status\":400,\"message\":\"请求参数格式错误\"}")
            case .serverError: return HTTPResponse(status: 500, body: "{}")
            case .networkError: throw CheryError.transport
            case .renewed: return HTTPResponse(status: 200, body: "{\"status\":200,\"data\":{\"accessToken\":\"renewed-app\",\"refreshToken\":\"renewed-refresh\"}}")
            }
        }
        throw CheryError.unsupported
    }
}

final class VehicleServiceTests: XCTestCase {
    func testDTSPPositionReadsValidStateCoordinatesWithoutNTSPRouteOrControl() async throws {
        let store = MemoryCredentials(), http = AppHTTP(storage: MemoryCredentials(), platform: 1)
        let service = try VehicleService(config: .bundled(), transport: http, store: store)
        _ = try await service.restore()
        let coordinate = try await service.location(vin: testVIN)
        XCTAssertEqual(coordinate.latitude, 31.2155)
        let paths = await http.paths()
        XCTAssertTrue(paths.contains("/cheryAppData/vehicleRealtimeData/getVehicleConditionData"))
        XCTAssertFalse(paths.contains("/asd/v1/vehicle/location"))
        XCTAssertFalse(paths.contains { $0.contains("vehicleCommand") })
        await http.configurePosition(.object(["lat": .string("[REDACTED]"), "lon": .number(121)]))
        do { _ = try await service.location(vin: testVIN); XCTFail("invalid coordinates accepted") }
        catch { XCTAssertTrue(error is VehicleLocationError) }
        XCTAssertNil(try store.loadTicket())
    }

    private func make(reply: AppHTTP.Reply = .accepted) async throws -> (VehicleService, AppHTTP, MemoryCredentials) {
        let store = MemoryCredentials(), http: AppHTTP
        http = AppHTTP(storage: store, reply: reply)
        let service = try VehicleService(config: .bundled(), transport: http, store: store)
        let restored = try await service.restore(); XCTAssertTrue(restored)
        return (service, http, store)
    }
    func testRefreshBusiness400ExpiresSessionButKeepsPendingTicket() async throws {
        let store = MemoryCredentials()
        var session = try XCTUnwrap(store.loadSession())
        session.app["refreshToken"] = .string("synthetic-refresh")
        try store.saveSession(session)
        let ticket = CommandTicket(vin: testVIN, seq: "existing-receipt", action: "lock", platform: 1)
        try store.saveTicket(ticket)
        let http = ExpiredRefreshHTTP(.expired)
        let service = try VehicleService(config: .bundled(), transport: http, store: store)
        _ = try await service.restore()
        do { _ = try await service.vehicles(); XCTFail() }
        catch let expired as SessionExpiredError { XCTAssertTrue(expired.credentialsCleared) }
        XCTAssertNil(try store.loadSession()); XCTAssertEqual(try store.loadTicket(), ticket)
        let paths = await http.paths
        XCTAssertEqual(paths.count, 2)
        XCTAssertEqual(paths.last, "/api/v1/uaa/oauth/refresh-token")
        let restored = try VehicleService(config: .bundled(), transport: http, store: store)
        let loggedIn = try await restored.restore(); XCTAssertFalse(loggedIn)
    }

    func testAmbiguousRefreshFailuresDoNotDiscardSessionAndSuccessRetriesReadOnce() async throws {
        for reply in [ExpiredRefreshHTTP.Reply.invalidRequest, .serverError, .networkError, .renewed] {
            let store = MemoryCredentials()
            var session = try XCTUnwrap(store.loadSession()); session.app["refreshToken"] = .string("synthetic-refresh")
            try store.saveSession(session)
            let http = ExpiredRefreshHTTP(reply)
            let service = try VehicleService(config: .bundled(), transport: http, store: store)
            _ = try await service.restore()
            do {
                _ = try await service.vehicles()
                if reply != .renewed { XCTFail() }
            } catch {
                XCTAssertFalse(error is SessionExpiredError)
                if reply == .renewed { XCTFail() }
            }
            XCTAssertNotNil(try store.loadSession())
            let paths = await http.paths
            XCTAssertEqual(paths.count, reply == .renewed ? 3 : 2)
            if reply == .renewed { XCTAssertEqual(try store.loadSession()?.app["accessToken"], .string("renewed-app")) }
        }
    }

    func testDTSPServerTicketPersistenceAndLostSubmissionCannotReplay() async throws {
        let store = MemoryCredentials()
        let wire = AppHTTP(storage: store, platform: 1)
        let service = try VehicleService(config: .bundled(), transport: wire, store: store)
        _ = try await service.restore()
        let ticket = try await service.submit(.findCar, vin: testVIN)
        XCTAssertEqual(ticket.platform, 1); XCTAssertEqual(ticket.seq, "dtsp-server-seq")
        XCTAssertEqual(try store.loadTicket()?.seq, "dtsp-server-seq")
        let journaled = await wire.journaled(); XCTAssertTrue(journaled)
        let result = try await service.result(wait: false); XCTAssertEqual(result.status, "success")
        XCTAssertNil(try store.loadTicket())

        let lostWire = AppHTTP(storage: store, reply: .lost, platform: 1)
        let lost = try VehicleService(config: .bundled(), transport: lostWire, store: store)
        _ = try await lost.restore()
        do { _ = try await lost.submit(.windowClose, vin: testVIN); XCTFail() } catch CheryError.uncertain {}
        let pending = try XCTUnwrap(store.loadTicket())
        XCTAssertEqual(pending.platform, 1); XCTAssertTrue(pending.seq.isEmpty)
        do { _ = try await lost.result(wait: false); XCTFail() } catch is PendingReceiptUnavailable {}
        do { _ = try await lost.submit(.windowOpen, vin: testVIN); XCTFail() } catch CheryError.busy {}
        let count = await lostWire.commandCount(); XCTAssertEqual(count, 1)
    }

    func testPureElectricRejectsEngineFromServiceAndConfiguredEntryBeforeControl() async throws {
        let store = MemoryCredentials(), wire: AppHTTP
        wire = AppHTTP(storage: store, platform: 0)
        await wire.configurePureElectric()
        let service = try VehicleService(config: .bundled(), transport: wire, store: store)
        _ = try await service.restore()
        do { _ = try await service.submit(.engineStart, vin: testVIN); XCTFail() } catch is VehicleShortcutError {}
        do { _ = try await service.submitConfigured(.init(title: "启动", action: "engine", parameters: ["controlType": .string("1"), "times": .number(15)]), vin: testVIN); XCTFail() } catch CheryError.unsupported {}
        XCTAssertNil(try store.loadTicket())
        let count = await wire.commandCount(); XCTAssertEqual(count, 0)
        XCTAssertNotNil(try store.loadSession())
    }

    func testConfiguredDTSPUsesOriginalJournalAndNeverReplaysLostRequest() async throws {
        let store = MemoryCredentials()
        let wire = AppHTTP(storage: store, reply: .lost, platform: 1)
        let service = try VehicleService(config: .bundled(), transport: wire, store: store)
        _ = try await service.restore()
        let control = ConfiguredControl(title: "自定义启动", action: "engine", parameters: ["controlType": .string("1"), "times": .number(15)])
        do { _ = try await service.submitConfigured(control, vin: testVIN); XCTFail() } catch CheryError.uncertain {}
        XCTAssertNotNil(try store.loadTicket())
        XCTAssertEqual(try store.loadTicket()?.action, "engine")
        do { _ = try await service.submitConfigured(control, vin: testVIN); XCTFail() } catch CheryError.busy {}
        let count = await wire.commandCount(); XCTAssertEqual(count, 1)
    }

    func testDTSPWakeupFailureDoesNotRetryExpireOrLeavePendingReceipt() async throws {
        let store = MemoryCredentials()
        let wire = AppHTTP(storage: store, platform: 1)
        await wire.failWakeup()
        let service = try VehicleService(config: .bundled(), transport: wire, store: store)
        _ = try await service.restore()
        do { _ = try await service.submit(.engineStart, vin: testVIN); XCTFail("must reject") }
        catch let error as DTSPWakeupError {
            XCTAssertTrue(ErrorFormatter.message(for: error).contains("616"))
            XCTAssertTrue(ErrorFormatter.message(for: error).contains("车辆唤醒失败"))
            XCTAssertFalse(SessionExpiredError.matches(error))
        }
        XCTAssertNotNil(try store.loadSession())
        XCTAssertNil(try store.loadTicket())
        let count = await wire.commandCount(); XCTAssertEqual(count, 1)
        let command = await wire.lastCommand()
        XCTAssertEqual(command?.0, "/cheryAppControl/vehicleRemoteControl/vehicleCommand/engineState")
        XCTAssertEqual(command?.1["engineState"], .string("1"))
        XCTAssertEqual(command?.1["engineTime"], .number(15))
    }

    func testDTSPBusiness401DoesNotLogOutButHTTP401Does() async throws {
        for httpUnauthorized in [false, true] {
            let store = MemoryCredentials(), wire: AppHTTP
            wire = AppHTTP(storage: store, platform: 1)
            await wire.configureDTSP(parameterRejected: !httpUnauthorized, httpUnauthorized: httpUnauthorized)
            let service = try VehicleService(config: .bundled(), transport: wire, store: store)
            _ = try await service.restore()
            do { _ = try await service.submit(.airOn, vin: testVIN); XCTFail("must reject") }
            catch let error as DTSPParameterError {
                XCTAssertFalse(httpUnauthorized)
                XCTAssertTrue(ErrorFormatter.message(for: error).contains("请求参数格式不正确"))
            } catch is SessionExpiredError { XCTAssertTrue(httpUnauthorized) }
            XCTAssertEqual(try store.loadSession() == nil, httpUnauthorized)
            if httpUnauthorized { XCTAssertNotNil(try store.loadTicket()) }
            else { XCTAssertNil(try store.loadTicket()) }
            let count = await wire.commandCount(); XCTAssertEqual(count, 1)
            let timeout = await wire.controlTimeout(); XCTAssertGreaterThanOrEqual(timeout, 60)
        }
        XCTAssertFalse(SessionExpiredError.matches(CheryError.business("401")))
    }

    func testDTSPNoDataPreservesTicketAndFinalFailureClearsIt() async throws {
        let store = MemoryCredentials(), wire: AppHTTP
        wire = AppHTTP(storage: store, platform: 1)
        let service = try VehicleService(config: .bundled(), transport: wire, store: store)
        _ = try await service.restore()
        let ticket = try await service.submit(.engineStart, vin: testVIN)
        await wire.setReceipt(.intermediate)
        let pending = try await service.result(wait: false)
        XCTAssertEqual(pending.status, "pending")
        XCTAssertEqual(try store.loadTicket(), ticket)
        await wire.setReceipt(.failure)
        let failed = try await service.result(wait: false)
        XCTAssertEqual(failed.message, "车门未上锁，无法远控")
        XCTAssertEqual(failed.status, "failed")
        XCTAssertNil(try store.loadTicket())
        let count = await wire.commandCount(); XCTAssertEqual(count, 1)
    }

    func testDTSPAllExistingAppActionsUseDedicatedAdapter() async throws {
        for action in VehicleAction.allCases {
            let store = MemoryCredentials(), wire: AppHTTP
            wire = AppHTTP(storage: store, platform: 1)
            let service = try VehicleService(config: .bundled(), transport: wire, store: store)
            _ = try await service.restore()
            let ticket = try await service.submit(action, vin: testVIN, airTemp: 22, airMinutes: 20)
            XCTAssertEqual(ticket.platform, 1)
            let lastCommand = await wire.lastCommand()
            let sent = try XCTUnwrap(lastCommand)
            XCTAssertTrue(sent.0.hasPrefix("/cheryAppControl/vehicleRemoteControl/vehicleCommand/"))
            XCTAssertEqual(sent.1["vin"], .string(testVIN))
            XCTAssertNil(sent.1.object?["seq"])
            XCTAssertNil(sent.1.object?["clientType"])
            if action == .windowOpen { XCTAssertEqual(sent.1["windowState"], .string("3")) }
            if action == .windowVent { XCTAssertEqual(sent.1["windowState"], .string("1")) }
            if action == .airOn || action == .airOff { XCTAssertEqual(sent.1["airType"], .number(1)) }
            if action == .airOn { XCTAssertEqual(sent.1["airTemperature"], .string("22")); XCTAssertEqual(sent.1["airTime"], .string("20")) }
            let result = try await service.result(wait: false)
            XCTAssertEqual(result.status, "success")
        }
    }

    func testDTSPStorageFailurePreventsCommandTransmission() async throws {
        let store = MemoryCredentials()
        let wire = AppHTTP(storage: store, platform: 1)
        let service = try VehicleService(config: .bundled(), transport: wire, store: store)
        _ = try await service.restore(); store.failTicketWrites()
        do { _ = try await service.submit(.lock, vin: testVIN); XCTFail() } catch StorageFailure.simulated {}
        let count = await wire.commandCount(); XCTAssertEqual(count, 0)
    }

    func testEveryUIButtonSubmitsExpectedTypedPayloadAndOriginalReceipt() async throws {
        let expected: [VehicleAction: (String, String, JSON)] = [
            .lock: ("lockControl", "lockType", .string("0")), .unlock: ("lockControl", "lockType", .string("1")),
            .engineStart: ("engineControl", "controlType", .string("1")), .engineStop: ("engineControl", "controlType", .string("0")),
            .windowClose: ("windowControl", "controlType", .string("0")), .windowOpen: ("windowControl", "controlType", .string("1")), .windowVent: ("windowControl", "controlType", .string("2")),
            .tailgateOpen: ("tailgateControl", "controlType", .string("1")), .tailgateClose: ("tailgateControl", "controlType", .string("0")),
            .airOn: ("airControl", "airControlType", .string("1")), .airOff: ("airControl", "airControlType", .string("0"))
        ]
        for action in VehicleAction.allCases {
            let (service, http, store) = try await make()
            let ticket = try await service.submit(action, vin: testVIN, airTemp: 22, airMinutes: 20)
            let sent = await http.lastCommand()!
            XCTAssertEqual(sent.1["vin"], .string(testVIN))
            XCTAssertEqual(sent.1["seq"].text, ticket.seq)
            XCTAssertEqual(sent.1["clientType"], .number(1))
            if let expected = expected[action] {
                XCTAssertTrue(sent.0.hasSuffix(expected.0)); XCTAssertEqual(sent.1[expected.1], expected.2)
            } else { XCTAssertTrue(sent.0.hasSuffix("findCar")) }
            if action == .engineStart { XCTAssertEqual(sent.1["times"], .number(15)) }
            if action == .airOn { XCTAssertEqual(sent.1["times"], .string("20")); XCTAssertEqual(sent.1["temperature"], .string("22")) }
            let before = await http.journaled(); XCTAssertTrue(before)
            let result = try await service.result(wait: false); XCTAssertEqual(result.status, "success")
            XCTAssertNil(try store.loadTicket())
            let count = await http.commandCount(); XCTAssertEqual(count, 1)
        }
    }
    func testLostSubmissionIsRestoredAndNeverResent() async throws {
        let (service, http, store) = try await make(reply: .lost)
        do { _ = try await service.submit(.lock, vin: testVIN); XCTFail() } catch CheryError.uncertain {}
        let saved = try XCTUnwrap(store.loadTicket())
        do { _ = try await service.submit(.lock, vin: testVIN); XCTFail() } catch CheryError.busy {}
        let count = await http.commandCount(); XCTAssertEqual(count, 1)
        let restored = try VehicleService(config: .bundled(), transport: http, store: store)
        _ = try await restored.restore()
        let pending = await restored.pendingCommand(); XCTAssertEqual(pending?.seq, saved.seq)
        let result = try await restored.result(wait: false); XCTAssertEqual(result.status, "success")
        let after = await http.commandCount(); XCTAssertEqual(after, 1)
    }
    func testExpiredSessionClearsCredentialsButPreservesPendingCommand() async throws {
        let (service, http, store) = try await make()
        let ticket = try await service.submit(.windowVent, vin: testVIN)
        await http.setReceipt(.unauthorized)
        do { _ = try await service.result(wait: false); XCTFail("Expected session expiry") }
        catch let expired as SessionExpiredError { XCTAssertTrue(expired.credentialsCleared) }
        XCTAssertNil(try store.loadSession())
        XCTAssertEqual(try store.loadTicket()?.seq, ticket.seq)
        let restored = try VehicleService(config: .bundled(), transport: http, store: store)
        let loggedIn = try await restored.restore()
        XCTAssertFalse(loggedIn)
        let pending = await restored.pendingCommand()
        XCTAssertEqual(pending?.seq, ticket.seq)
        let count = await http.commandCount()
        XCTAssertEqual(count, 1)
    }

    func testNetworkFailureDoesNotExpireSession() async throws {
        let (service, http, store) = try await make()
        _ = try await service.submit(.windowVent, vin: testVIN)
        await http.setReceipt(.networkError)
        do { _ = try await service.result(wait: false); XCTFail() } catch CheryError.transport {}
        XCTAssertNotNil(try store.loadSession())
        XCTAssertNotNil(try store.loadTicket())
    }

    func testExplicitDismissalChecksSequenceAndDoesNotSendControl() async throws {
        let (service, http, store) = try await make()
        let ticket = try await service.submit(.windowVent, vin: testVIN)
        do {
            try await service.dismissPendingCommand(expectedSequence: "different-sequence")
            XCTFail("Must not clear a different ticket")
        } catch CheryError.invalidInput {}
        XCTAssertNotNil(try store.loadTicket())
        try await service.dismissPendingCommand(expectedSequence: ticket.seq)
        XCTAssertNil(try store.loadTicket())
        let pending = await service.pendingCommand()
        XCTAssertNil(pending)
        let count = await http.commandCount()
        XCTAssertEqual(count, 1)
        let restored = try VehicleService(config: .bundled(), transport: http, store: store)
        let saved = await restored.pendingCommand()
        XCTAssertNil(saved)
    }

    func testReceiptNetworkFailureAndLogoutKeepOriginalTicket() async throws {
        let (service, http, store) = try await make()
        let ticket = try await service.submit(.lock, vin: testVIN)
        await http.setReceipt(.networkError)
        do { _ = try await service.result(wait: true); XCTFail() } catch CheryError.transport {}
        let pending = await service.pendingCommand(); XCTAssertEqual(pending?.seq, ticket.seq)
        try await service.logout()
        XCTAssertNil(try store.loadSession()); XCTAssertEqual(try store.loadTicket()?.seq, ticket.seq)
        let restored = try VehicleService(config: .bundled(), transport: http, store: store)
        let hasSession = try await restored.restore(); XCTAssertFalse(hasSession)
        let saved = await restored.pendingCommand(); XCTAssertEqual(saved?.seq, ticket.seq)
    }
    func testTemporaryKeychainReadFailureDoesNotForgetPendingCommand() async throws {
        let (service, http, store) = try await make()
        let ticket = try await service.submit(.lock, vin: testVIN)
        store.failTicketReads()
        await http.setReceipt(.networkError)
        do { _ = try await service.result(wait: true); XCTFail() } catch CheryError.transport {}
        let pending = await service.pendingCommand(); XCTAssertEqual(pending?.seq, ticket.seq)
        do { _ = try await service.submit(.unlock, vin: testVIN); XCTFail() } catch CheryError.busy {}
        let count = await http.commandCount(); XCTAssertEqual(count, 1)
    }
    func testIntermediateAndMismatchedReceiptsDoNotClearPending() async throws {
        let (service, http, store) = try await make()
        _ = try await service.submit(.windowVent, vin: testVIN)
        for response in [AppHTTP.Receipt.intermediate, .wrongVIN, .wrongSequence] {
            await http.setReceipt(response)
            let result = try await service.result(wait: false)
            XCTAssertFalse(["success", "failed"].contains(result.status)); XCTAssertNotNil(try store.loadTicket())
        }
        await http.setReceipt(.failure)
        let result = try await service.result(wait: false); XCTAssertEqual(result.status, "failed")
        XCTAssertNil(try store.loadTicket())
    }
    func testJournalFailureAbortsBeforeControlAndDefinitiveRejectionClearsTicket() async throws {
        let (service, http, store) = try await make()
        store.failTicketWrites()
        do { _ = try await service.submit(.lock, vin: testVIN); XCTFail() } catch StorageFailure.simulated {}
        let count = await http.commandCount(); XCTAssertEqual(count, 0)
        let pending = await service.pendingCommand(); XCTAssertNil(pending)
        let (rejected, _, rejectedStore) = try await make(reply: .rejected)
        do { _ = try await rejected.submit(.lock, vin: testVIN); XCTFail() } catch CheryError.business {}
        XCTAssertNil(try rejectedStore.loadTicket())
    }
    func testLoginReadStateAndLocationDoNotIssueControls() async throws {
        let (service, http, store) = try await make()
        try await service.login(phone: "10000000000", password: "synthetic-password")
        XCTAssertEqual(try store.loadSession()?.app["accessToken"], .string("synthetic-new-app"))
        // Restore an SDK token in the fixture; normal live exchange is handled by the SDK.
        var session = try store.loadSession()!; session.sdk = ["sdk_token": .string("synthetic-sdk"), "userId": .string("synthetic-user")]
        try store.saveSession(session); _ = try await service.restore()
        let list = try await service.vehicles(); XCTAssertEqual(list.count, 1)
        let state = try await service.state(vin: testVIN); XCTAssertEqual(state.isAirOn, true)
        let location = try await service.location(vin: testVIN); XCTAssertEqual(location.latitude, 31.2155)
        let count = await http.commandCount(); XCTAssertEqual(count, 0)
        XCTAssertNil(try store.loadSession()?.app["password"])
    }
    func testSMSRequestPreservesOldSessionThenLoginReplacesItWithoutSavingCode() async throws {
        let (service, http, store) = try await make()
        let before = try store.loadSession()
        _ = try await service.sendSMSCode(phone: "10000000000")
        XCTAssertEqual(try store.loadSession()?.app, before?.app)
        XCTAssertEqual(try store.loadSession()?.sdk, before?.sdk)
        XCTAssertEqual(store.sessionSaveCount(), 0)
        try await service.loginSMS(phone: "10000000000", code: "001234")
        let saved = try XCTUnwrap(store.loadSession())
        XCTAssertEqual(saved.app["accessToken"], .string("sms-new-app"))
        XCTAssertTrue(saved.sdk.isEmpty)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(saved), as: UTF8.self).contains("001234"))
        let counts = await http.smsCounts(); XCTAssertEqual(counts.0, 1); XCTAssertEqual(counts.1, 1)
        let controls = await http.commandCount(); XCTAssertEqual(controls, 0)
    }
    func testSMSErrorsDoNotRetryOrReplaceSessionAndPreserveRedactedReason() async throws {
        let (service, http, store) = try await make()
        await http.configureSMS(sendFailure: true, loginFailure: true)
        do { _ = try await service.sendSMSCode(phone: "10000000000"); XCTFail() } catch CheryError.transport {}
        do { try await service.loginSMS(phone: "10000000000", code: "001234"); XCTFail() }
        catch let failure as PasswordLoginFailure {
            XCTAssertEqual(failure.stage, .smsLogin)
            XCTAssertEqual(failure.businessCode, "400")
            XCTAssertTrue(failure.serverMessage.contains("已失效"))
            XCTAssertFalse(failure.serverMessage.contains("001234"))
        }
        XCTAssertEqual(try store.loadSession()?.app["accessToken"], .string("synthetic-app"))
        let counts = await http.smsCounts(); XCTAssertEqual(counts.0, 1); XCTAssertEqual(counts.1, 1)
    }
    func testAirStateAndMalformedTelemetryStayUnknown() {
        XCTAssertEqual(VehicleSnapshot(from: .object(["airState": .string("0")])).isAirOn, true)
        XCTAssertEqual(VehicleSnapshot(from: .object(["airState": .string("1")])).isAirOn, false)
        XCTAssertNil(VehicleSnapshot(from: .object(["airCondition": .string("1")])).isAirOn)
        XCTAssertEqual(VehicleSnapshot(from: .object(["odometer": .number(1e99)])).odometerKm, "—")
        XCTAssertThrowsError(try VehicleCoordinate(json: .object(["vin": .string("other"), "lat": .number(31), "lon": .number(121)]), expectedVIN: testVIN))
        XCTAssertThrowsError(try VehicleCoordinate(json: .object(["lat": .number(200), "lon": .number(121)])))
        XCTAssertThrowsError(try VehicleCoordinate(json: .object(["lat": .string("bad"), "lon": .number(121)])))
    }
}
