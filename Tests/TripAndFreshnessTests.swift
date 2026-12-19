import XCTest
import CheryVehicleSDK
@testable import CheryCore
final class TripAndFreshnessTests: XCTestCase {
    func testOldZeroStatesRemainKnownAndAgeIsSeparate() {
        for zero: JSON in [.string("0"), .number(0)] {
            var raw: [String: JSON] = ["doorLock": zero, "trunkDoor": zero,
                "time": .string("2026-12-01 10:22:03"), "systemDatetime": .string("2026-12-01 10:32:51")]
            for side in ["frontLeft", "frontRight", "backLeft", "backRight"] { raw[side + "Door"] = zero }
            let state = VehicleSnapshot(from: .object(raw))
            XCTAssertEqual(state.isLocked, true)
            XCTAssertNotNil(state.freshnessNotice)
            XCTAssertEqual(state.closureReadings.filter { $0.kind != .window }.map(\.state), Array(repeating: .closed, count: 5))
            XCTAssertEqual(VehicleClosureStatus(snapshot: state).title, "车窗状态待确认")
            for side in ["frontLeft", "frontRight", "backLeft", "backRight"] { raw[side + "WindowState"] = .number(2) }
            XCTAssertEqual(VehicleClosureStatus(snapshot: VehicleSnapshot(from: .object(raw))).title, "门窗已关")
        }
        XCTAssertNil(VehicleDataAge.notice(collected: "2026-12-01 10:32:03", server: "2026-12-01 10:32:51"))
        XCTAssertNil(VehicleDataAge.notice(collected: "未知", server: "2026-12-01 10:32:51"))
    }
    func testTripMissingFieldsAndInvalidTrackAreNotInvented() {
        let empty = RecentTrip(.null)
        XCTAssertEqual(empty.start, "未上报"); XCTAssertTrue(empty.points.isEmpty)
        let good: JSON = .object(["lat": .number(31), "lon": .number(121)])
        let value = RecentTrip(.object(["distance": .string("12.5"), "consumeTime": .number(300), "points": .array([good, good])]))
        XCTAssertEqual(value.distance, "12.5"); XCTAssertEqual(value.duration, "300"); XCTAssertEqual(value.points.count, 2)
        let invalid = RecentTrip(.object(["points": .array([good, .object(["lat": .number(0), "lon": .number(0)]), good])]))
        XCTAssertTrue(invalid.points.isEmpty)
    }
}
