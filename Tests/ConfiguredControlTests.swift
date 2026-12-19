import XCTest
import CheryVehicleSDK
@testable import CheryCore

final class ConfiguredControlTests: XCTestCase {
    func car(_ platform: String, vin: String = "LAAAAAAAAAAAAAAAA") throws -> Vehicle { try Vehicle(vin: vin, name: "测试", platform: platform) }
    func testPlatformsDoNotLeakCatalogActions() throws {
        XCTAssertEqual(ControlLibrary.definitions(for: try car("0")).count, 53)
        XCTAssertEqual(Set(ControlLibrary.definitions(for: try car("1")).map { $0.0 }), ControlLibrary.dtspActions)
        XCTAssertTrue(ControlLibrary.definitions(for: try car("zhiyun")).isEmpty)
        for platform in ["1", "zhiyun", "2", ""] {
            XCTAssertThrowsError(try ControlLibrary.validate(.init(title: "预约充电", action: "charge_appoint_control", parameters: [:]), vehicle: car(platform)))
        }
    }
    func testSchemaPreventsInvalidSavedParametersAndOverrides() throws {
        let v = try car("0")
        for p: [String: JSON] in [["controlType": .number(1)], ["controlType": .string("1"), "times": .number(0)], ["controlType": .string("1"), "times": .number(15), "vin": .string(v.vin)], ["controlType": .string("1"), "times": .number(15), "unexpected": .string("1")]] {
            XCTAssertThrowsError(try ControlLibrary.validate(.init(title: "启动", action: "engine", parameters: p), vehicle: v))
        }
        XCTAssertNoThrow(try ControlLibrary.validate(.init(title: "启动 15 分钟", action: "engine", parameters: ["controlType": .string("1"), "times": .number(15)]), vehicle: v))
        XCTAssertThrowsError(try ControlLibrary.validate(.init(title: "分窗", action: "window", parameters: ["lfType": .number(1)]), vehicle: car("1")))
        XCTAssertThrowsError(try ControlLibrary.validate(.init(title: "座椅", action: "seat"), vehicle: v))
    }
    func testPersistenceOrderEmptyAreaAndVehicleIsolation() throws {
        let suite = "chery-controls-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite)); defer { defaults.removePersistentDomain(forName: suite) }
        let store = ControlAreaStore(defaults: defaults), a = try car("0"), b = try car("0", vin: "LBBBBBBBBBBBBBBBB")
        let items = [ConfiguredControl(title: "15 分钟启动", action: "engine", parameters: ["controlType": .string("1"), "times": .number(15)]), ConfiguredControl(title: "寻车", action: "basic:findCar")]
        try store.save(items, for: a)
        XCTAssertEqual(store.load(for: a), items)
        XCTAssertNotEqual(store.load(for: b), items)
        try store.save([], for: a); XCTAssertTrue(store.load(for: a).isEmpty)
        store.reset(for: a); XCTAssertFalse(store.load(for: a).isEmpty)
    }
    func testCredentialsAndDuplicateIdentifiersCannotBeSaved() throws {
        let suite = "chery-controls-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite)); defer { defaults.removePersistentDomain(forName: suite) }
        let store = ControlAreaStore(defaults: defaults), v = try car("0")
        XCTAssertThrowsError(try store.save([.init(title: "手套箱", action: "glove_box_control", parameters: ["password": .string("synthetic")])], for: v))
        let item = ConfiguredControl(title: "锁车", action: "basic:lock")
        XCTAssertThrowsError(try store.save([item, item], for: v))
    }
}
