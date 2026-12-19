import XCTest
import CheryVehicleSDK
@testable import CheryCore
final class ZhiyunTelemetryTests: XCTestCase {
    func testReportedKPaUnitZeroClosuresAndOldSnapshot() {
        var raw: [String: JSON] = ["tyreUnit": .string("kPa"), "lFrontTyre": .number(253), "rFrontTyre": .number(249), "lRearTyre": .number(251), "rRearTyre": .number(250), "trunkDoor": .string("0"), "doorLock": .string("0"), "liftgateState": .string("ffff"), "time": .string("2026-12-01 08:30:40"), "systemDatetime": .string("2026-12-01 10:34:08")]
        for side in ["frontLeft", "frontRight", "backLeft", "backRight"] {
            raw[side + "Door"] = .string("0"); raw[side + "WindowState"] = .number(2)
        }
        let s = VehicleSnapshot(zhiyun: .object(raw))
        XCTAssertEqual(s.tyres.map(\.pressureKPa), [253,249,251,250])
        XCTAssertEqual(s.tyres.map { $0.pressureText(unit: .bar) }, ["2.5","2.5","2.5","2.5"])
        XCTAssertEqual(s.isLocked, true); XCTAssertEqual(s.windowState, "已关闭")
        XCTAssertEqual(VehicleClosureStatus(snapshot: s).title, "门窗已关")
        XCTAssertNotNil(s.freshnessNotice)
        raw["tyreUnit"] = .string("unknown")
        XCTAssertNil(TyreReading.from(.object(raw))[0].pressureKPa)
    }
}
