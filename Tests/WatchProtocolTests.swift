import XCTest
@testable import CheryWatchProtocol

final class WatchProtocolTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func request() -> WatchRequest {
        WatchRequest(id: UUID(), kind: "command", vehicleID: "vehicle-a", action: "lock", createdAt: now, configuration: "config-1")
    }
    private func permits(_ request: WatchRequest, vehicle: String = "vehicle-a", config: String = "config-1", actions: [String] = ["lock"]) -> Bool {
        request.permitsCommand(now: now, vehicleID: vehicle, configuration: config, actions: actions)
    }
    func testCommandBindsConfirmedVehicleConfigurationAndAllowedAction() {
        let command = request()
        XCTAssertTrue(permits(command))
        XCTAssertFalse(permits(command, vehicle: "vehicle-b"))
        XCTAssertFalse(permits(command, config: "new-temperature"))
        XCTAssertFalse(permits(command, actions: ["airOn"]))
    }
    func testExpiredAndFutureRequestsCannotExecute() {
        var command = request()
        command.createdAt = now.addingTimeInterval(-60)
        XCTAssertFalse(permits(command))
        command.createdAt = now.addingTimeInterval(60)
        XCTAssertFalse(permits(command))
    }
    func testReceiptCannotBeReinterpretedAsCommand() {
        var command = request()
        command.kind = "receipt"
        XCTAssertFalse(permits(command))
        command.kind = "command"; command.version = 2
        XCTAssertFalse(permits(command))
        command.version = 1; command.action = nil
        XCTAssertFalse(permits(command))
    }
    func testRoundTripPreservesRequestIdentityForRecovery() throws {
        let command = request()
        let reply = try XCTUnwrap(WatchWire.unpack(WatchRequest.self, WatchWire.pack(command)))
        XCTAssertEqual(reply.id, command.id)
        XCTAssertEqual(reply.vehicleID, command.vehicleID)
        XCTAssertEqual(reply.configuration, command.configuration)
        XCTAssertTrue(permits(reply))
        XCTAssertNil(WatchWire.unpack(WatchRequest.self, [WatchWire.key: Data(repeating: 0, count: 100_000)]))
        XCTAssertNil(WatchWire.unpack(WatchRequest.self, [WatchWire.key: "invalid"]))
    }
}

final class WatchCommandJournalTests: XCTestCase {
    private func withJournal(_ body: (WatchCommandJournal) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(WatchCommandJournal(url: directory.appendingPathComponent("requests.json")))
    }
    func testRecoveryRetainsOriginalIDAndSequenceAfterRestartAndCompletion() throws {
        try withJournal { journal in
            let request = WatchRequest(id: UUID(), kind: "command", vehicleID: "car-a", action: "lock", createdAt: Date(), configuration: "config")
            try journal.record(request, reply: WatchReply(status: "pending", message: "处理中", state: nil), provider: "chery")
            let restarted = WatchCommandJournal(url: journal.url)
            XCTAssertEqual(try restarted.load()[request.id.uuidString]?.reply.status, "pending")
            try restarted.record(request, reply: WatchReply(status: "pending", message: "已受理", state: nil), provider: "chery", sequence: "original-seq")
            try restarted.record(request, reply: WatchReply(status: "success", message: "成功", state: nil), provider: "qq")
            let record = try XCTUnwrap(restarted.load()[request.id.uuidString])
            XCTAssertEqual(record.sequence, "original-seq")
            XCTAssertEqual(record.provider, "chery")
            XCTAssertEqual(record.reply.status, "success")
        }
    }
    func testUnresolvedRequestsNeverExpireWhileTerminalRecordsOutliveValidityWindow() throws {
        try withJournal { journal in
            let now = Date()
            let pending = WatchRequest(id: UUID(), kind: "command", vehicleID: "car-a", action: "lock", createdAt: now.addingTimeInterval(-172800), configuration: "config")
            let completed = WatchRequest(id: UUID(), kind: "command", vehicleID: "car-b", action: "lock", createdAt: now.addingTimeInterval(-120), configuration: "config")
            try journal.record(pending, reply: WatchReply(status: "pending", message: "", state: nil), provider: "chery", now: now)
            try journal.record(completed, reply: WatchReply(status: "success", message: "", state: nil), provider: "chery", now: now)
            XCTAssertEqual(try journal.load().count, 2)
            XCTAssertFalse(completed.permitsCommand(now: now, vehicleID: "car-b", configuration: "config", actions: ["lock"]))
        }
    }
    func testCorruptJournalCannotBeSilentlyResetByNextWrite() throws {
        try withJournal { journal in
            try FileManager.default.createDirectory(at: journal.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("corrupt".utf8).write(to: journal.url)
            XCTAssertThrowsError(try journal.load())
            let request = WatchRequest(id: UUID(), kind: "command", vehicleID: "car-a", action: "lock", createdAt: Date(), configuration: "config")
            XCTAssertThrowsError(try journal.record(request, reply: WatchReply(status: "pending", message: "", state: nil), provider: "chery"))
            XCTAssertEqual(try String(contentsOf: journal.url, encoding: .utf8), "corrupt")
        }
    }
}

final class WatchDashboardCompatibilityTests: XCTestCase {
    func testOlderPhoneSnapshotDecodesWithoutInventingDashboardReadings() throws {
        let legacy = WatchVehicleState(vehicleID: "car", name: "奇瑞", suffix: "7890", reportTime: "未知", receivedAt: Date(), details: ["门锁未知"], buttons: [], notice: "")
        let data = try JSONEncoder().encode(legacy)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "dashboard")
        let decoded = try JSONDecoder().decode(WatchVehicleState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.dashboard)
        XCTAssertEqual(decoded.reportTime, "未知")
    }
    func testDashboardPreservesUnknownAndPureElectricReadings() throws {
        let dashboard = WatchDashboard(range: "—", electricRange: "420", fuel: "—", battery: "82", pureElectric: true, locked: nil, airOn: nil, windows: nil)
        var state = WatchVehicleState(vehicleID: "car", name: "奇瑞", suffix: "7890", reportTime: "未知", receivedAt: Date(), details: [], buttons: [], notice: "")
        state.dashboard = dashboard
        let decoded = try XCTUnwrap(WatchWire.unpack(WatchVehicleState.self, WatchWire.pack(state)))
        XCTAssertEqual(decoded.dashboard, dashboard)
        XCTAssertNil(decoded.dashboard?.locked)
        XCTAssertNil(decoded.dashboard?.airOn)
        XCTAssertTrue(decoded.dashboard?.pureElectric == true)
        XCTAssertEqual(decoded.dashboard?.electricRange, "420")
    }
}
