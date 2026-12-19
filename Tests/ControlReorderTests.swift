import Foundation
import CoreGraphics
import XCTest
@testable import CheryCore

final class ControlReorderTests: XCTestCase {
    func testMoveBeforeAfterInBothDirectionsPreservesParametersAndSizes() {
        let a = ConfiguredControl(title: "A", action: "basic:lock", customSize: .init(width: 7, height: 5))
        let b = ConfiguredControl(title: "B", action: "basic:unlock")
        let c = ConfiguredControl(title: "C", action: "basic:findCar")
        let input = [a, b, c]
        XCTAssertEqual(ControlReorderPolicy.move(input, source: a.id, target: c.id, after: true), [b, c, a])
        XCTAssertEqual(ControlReorderPolicy.move(input, source: c.id, target: a.id, after: false), [c, a, b])
        XCTAssertEqual(ControlReorderPolicy.move(input, source: a.id, target: c.id, after: false), [b, a, c])
        XCTAssertEqual(ControlReorderPolicy.move(input, source: c.id, target: a.id, after: true), [a, c, b])
        XCTAssertEqual(ControlReorderPolicy.move(input, source: a.id, target: a.id, after: true), input)
        XCTAssertEqual(ControlReorderPolicy.move(input, source: UUID(), target: a.id, after: true), input)
    }
    func testHitTestingUsesCanvasCoordinatesAndRejectsCancelledDropOutside() throws {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 400)
        let frames = [CGRect(x: 0, y: 0, width: 145, height: 140), CGRect(x: 155, y: 0, width: 145, height: 140), CGRect(x: 0, y: 150, width: 300, height: 100)]
        let before = try XCTUnwrap(ControlReorderPolicy.target(at: CGPoint(x: 200, y: 20), frames: frames, sourceIndex: 0, bounds: bounds))
        XCTAssertEqual(before.index, 1); XCTAssertFalse(before.after)
        let after = try XCTUnwrap(ControlReorderPolicy.target(at: CGPoint(x: 200, y: 120), frames: frames, sourceIndex: 0, bounds: bounds))
        XCTAssertEqual(after.index, 1); XCTAssertTrue(after.after)
        XCTAssertNil(ControlReorderPolicy.target(at: CGPoint(x: 400, y: 500), frames: frames, sourceIndex: 0, bounds: bounds))
        XCTAssertNil(ControlReorderPolicy.target(at: CGPoint(x: 20, y: 20), frames: frames, sourceIndex: 0, bounds: bounds))
        XCTAssertNil(ControlReorderPolicy.target(at: CGPoint(x: 0, y: 0), frames: [], sourceIndex: 0, bounds: bounds))
    }
    func testDroppedOrderPersistsAcrossReload() throws {
        let suite = "reorder-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite)); defer { defaults.removePersistentDomain(forName: suite) }
        let car = try Vehicle(vin: "LAAAAAAAAAAAAAAAA", name: "演示", platform: "0")
        let store = ControlAreaStore(defaults: defaults)
        let input = store.load(for: car)
        let first = try XCTUnwrap(input.first), last = try XCTUnwrap(input.last)
        let moved = ControlReorderPolicy.move(input, source: first.id, target: last.id, after: true)
        try store.save(moved, for: car)
        XCTAssertEqual(store.load(for: car), moved)
        XCTAssertEqual(store.load(for: car).last?.id, first.id)
    }
}
