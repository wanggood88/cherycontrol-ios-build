import Foundation
import XCTest
@testable import CheryCore

final class ControlFreeLayoutTests: XCTestCase {
    func testFirstPinPreservesCurrentPackedLayout() {
        let input = [ConfiguredControl(title: "A", action: "basic:lock", customSize: .init(width: 5, height: 3)), ConfiguredControl(title: "B", action: "basic:findCar", customSize: .init(width: 7, height: 5))]
        let packed = ControlTileLayout.finePlacements(dimensions: input.map { $0.layoutSize() })
        let pinned = ControlFreeLayout.initialized(input)
        XCTAssertEqual(ControlFreeLayout.placements(dimensions: pinned.map { $0.layoutSize() }, positions: pinned.map(\.position)), packed)
        XCTAssertEqual(pinned.map(\.id), input.map(\.id))
    }
    func testHolesSurviveRemovalReorderingAndNewCard() {
        let a = ConfiguredControl(title: "A", action: "basic:lock", customSize: .init(width: 3, height: 2), position: .init(column: 1, row: 3))
        let b = ConfiguredControl(title: "B", action: "basic:findCar", customSize: .init(width: 4, height: 3), position: .init(column: 7, row: 12))
        let c = ConfiguredControl(title: "C", action: "basic:unlock")
        let reordered = ControlFreeLayout.initialized([b, a, c])
        XCTAssertEqual(reordered[0].position, b.position)
        XCTAssertEqual(reordered[1].position, a.position)
        XCTAssertGreaterThanOrEqual(reordered[2].position!.row, 15)
        XCTAssertEqual(ControlFreeLayout.initialized([b])[0].position, b.position)
        XCTAssertTrue(ControlFreeLayout.valid(reordered))
    }
    func testCollisionAndResizeAreRejectedWithoutMovingNeighbors() {
        let a = ConfiguredControl(title: "A", action: "basic:lock", customSize: .init(width: 4, height: 3), position: .init(column: 0, row: 0))
        let b = ConfiguredControl(title: "B", action: "basic:findCar", customSize: .init(width: 4, height: 3), position: .init(column: 5, row: 0))
        XCTAssertTrue(ControlFreeLayout.valid([a, b]))
        var enlarged = a; enlarged.customSize = .init(width: 6, height: 3)
        XCTAssertFalse(ControlFreeLayout.valid([enlarged, b]))
        var moved = a; moved.position = .init(column: 5, row: 1)
        XCTAssertFalse(ControlFreeLayout.valid([moved, b]))
        XCTAssertEqual(b.position, .init(column: 5, row: 0))
    }
    func testLocalYieldCascadesButKeepsUnrelatedPositionsAndHoles() throws {
        let a = ConfiguredControl(title: "A", action: "basic:lock", customSize: .init(width: 4, height: 4), position: .init(column: 0, row: 20))
        let b = ConfiguredControl(title: "B", action: "basic:unlock", customSize: .init(width: 4, height: 4), position: .init(column: 0, row: 0))
        let c = ConfiguredControl(title: "C", action: "basic:findCar", customSize: .init(width: 4, height: 4), position: .init(column: 0, row: 4))
        let untouched = ConfiguredControl(title: "D", action: "basic:windowClose", customSize: .init(width: 3, height: 3), position: .init(column: 8, row: 30))
        let original = [a, b, c, untouched]
        let preview = try XCTUnwrap(ControlFreeLayout.yielding(original, source: a.id, position: .init(column: 0, row: 0)))
        XCTAssertEqual(preview[0].position, .init(column: 0, row: 0))
        XCTAssertEqual(preview[1].position, .init(column: 0, row: 4))
        XCTAssertEqual(preview[2].position, .init(column: 0, row: 8))
        XCTAssertEqual(preview[3], untouched)
        XCTAssertEqual(original[0].position, .init(column: 0, row: 20))
        XCTAssertFalse(preview.contains { $0.position?.row == 20 })
        XCTAssertTrue(ControlFreeLayout.valid(preview))
    }
    func testBlankDropDoesNotMoveAnyOtherCardAndResizeCanYield() throws {
        let a = ConfiguredControl(title: "A", action: "basic:lock", customSize: .init(width: 4, height: 4), position: .init(column: 0, row: 0))
        let b = ConfiguredControl(title: "B", action: "basic:unlock", customSize: .init(width: 4, height: 4), position: .init(column: 5, row: 0))
        let blank = try XCTUnwrap(ControlFreeLayout.yielding([a, b], source: a.id, position: .init(column: 2, row: 12)))
        XCTAssertEqual(blank[1], b)
        var enlarged = a; enlarged.customSize = .init(width: 8, height: 4)
        let resized = try XCTUnwrap(ControlFreeLayout.yielding([enlarged, b], source: a.id, position: enlarged.position!))
        XCTAssertEqual(resized[0].position, a.position)
        XCTAssertEqual(resized[1].position, .init(column: 5, row: 4))
        XCTAssertTrue(ControlFreeLayout.valid(resized))
    }
    func testManualCoordinatesPersistAndOverlappingSaveKeepsOldData() throws {
        let suite = "free-layout-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite)); defer { defaults.removePersistentDomain(forName: suite) }
        let car = try Vehicle(vin: "LAAAAAAAAAAAAAAAA", name: "测试", platform: "0")
        defaults.set(false, forKey: "chery.controlArea.autoFill.0." + car.controlID)
        let store = ControlAreaStore(defaults: defaults)
        let a = ConfiguredControl(title: "A", action: "basic:lock", position: .init(column: 0, row: 4))
        let b = ConfiguredControl(title: "B", action: "basic:findCar", position: .init(column: 6, row: 12))
        try store.save([a, b], for: car)
        XCTAssertEqual(store.load(for: car), [a, b])
        var bad = b; bad.position = a.position
        XCTAssertThrowsError(try store.save([a, bad], for: car))
        XCTAssertEqual(store.load(for: car), [a, b])
        defaults.set(true, forKey: "chery.controlArea.autoFill.0." + car.controlID)
        XCTAssertEqual(store.load(for: car), [a, b])
    }
}
