import XCTest
@testable import CheryCore

final class HomeCanvasTests: XCTestCase {
    func testDefaultCanvasDoesNotEmbedDuplicateLegacyControlArea() {
        let kinds = HomeCanvasConfiguration.defaults.blocks.map(\.kind)
        XCTAssertFalse(kinds.contains("custom"))
        XCTAssertEqual(kinds.filter { $0 == "lock" }.count, 1)
    }
    func testRoundTripKeepsIndependentDuplicateComponentsAndTags() throws {
        var config = HomeCanvasConfiguration.defaults
        var copy = config.blocks[0]; copy.id = UUID(); copy.title = "我的车况"
        var tag = HomeCanvasTag(); tag.x = 0.8; tag.prefix = "电量："
        copy.tags = [tag]; config.blocks.append(copy)
        XCTAssertEqual(try HomeCanvasConfiguration.decode(config.encoded()), config)
    }
    func testUnknownValuesNeverBecomeZeroAndFirstMatchingRuleWins() {
        var low = HomeCanvasRule(); low.paint.background = "#FF0000"
        var missing = HomeCanvasRule(); missing.operation = "missing"; missing.paint.background = "#123456"
        var style = HomeCanvasStyle(); style.rules = [low, missing]
        XCTAssertEqual(style.resolved(["battery": "未知"]).background, "#123456")
        XCTAssertEqual(style.resolved(["battery": "0"]).background, "#FF0000")
        XCTAssertEqual(style.resolved(["battery": "25"]).background, "")
        XCTAssertFalse(low.matches(["battery": "15%garbage"]))
    }
    func testInvalidAndOversizedConfigurationsCannotBeSaved() {
        var config = HomeCanvasConfiguration.defaults
        config.blocks.append(config.blocks[0]); XCTAssertThrowsError(try config.encoded())
        config = .defaults; config.blocks[0].span = 0; XCTAssertThrowsError(try config.encoded())
        config = .defaults; config.blocks[0].style.base.opacity = .nan; XCTAssertThrowsError(try config.encoded())
        config = .defaults; var tag = HomeCanvasTag(); tag.x = .infinity; config.blocks[0].tags = [tag]; XCTAssertThrowsError(try config.encoded())
        XCTAssertThrowsError(try HomeCanvasConfiguration.decode(Data(repeating: 0, count: 500_001)))
    }
    func testReorderKeepsIdentityAndOtherPositions() {
        let blocks = HomeCanvasConfiguration.defaults.blocks
        let moved = HomeCanvasConfiguration.moved(blocks, source: blocks[0].id, target: blocks[2].id)
        XCTAssertEqual(moved[2].id, blocks[0].id)
        XCTAssertEqual(moved[0].id, blocks[1].id)
        XCTAssertEqual(Set(moved.map(\.id)), Set(blocks.map(\.id)))
    }
    func testFieldsKeepActualZeroAndUnknownDistinct() throws {
        let car = try Vehicle(vin: "LVTDB21B7TDL12345", name: "示例", platform: "1")
        var s = VehicleSnapshot.empty; s.fuelPercent = "0"
        let values = HomeCanvasFields.values(car: car, snapshot: s)
        XCTAssertEqual(values["fuel"], "0"); XCTAssertEqual(values["lock"], "未知")
    }
    func testTyreUnitsAndUnknownClosureFields() throws {
        let car = try Vehicle(vin: "LVTDB21B7TDL12345", name: "示例", platform: "1")
        var s = VehicleSnapshot.empty
        s.tyres = [TyreReading(id: "frontLeft", title: "左前", pressureKPa: 294, temperatureCelsius: 17.6)]
        s.closureReadings = [VehicleClosureReading(id: "frontLeftDoor", title: "左前车门", kind: .door, state: .unknown)]
        let values = HomeCanvasFields.values(car: car, snapshot: s)
        XCTAssertEqual(values["frontLeftPressure"], "2.9")
        XCTAssertEqual(values["frontLeftTemperature"], "17.6")
        XCTAssertEqual(values["frontRightPressure"], "—")
        var rule = HomeCanvasRule(); rule.source = "frontLeftDoor"; rule.operation = "ne"; rule.expected = "已关闭"
        XCTAssertFalse(rule.matches(values))
    }

}
