import Foundation
import XCTest
@testable import CheryCore

final class HomeQuickActionTests: XCTestCase {
    func make(_ action: VehicleAction = .lock, provider: VehicleProvider = .chery) throws -> HomeQuickAction {
        let car = try Vehicle(vin: "LAAAAAAAAAAAAAAAA", name: "测试车辆", platform: provider == .zhiyun ? "zhiyun" : "0")
        return HomeQuickAction(title: action.title, vehicle: car, provider: provider, action: action)
    }
    func testVehicleNameVisibilityPersistsAndKeepsVehicleIdentity() throws {
        let suite = "home-action-display-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = HomeQuickActionStore(defaults: defaults), entry = try make()
        XCTAssertTrue(store.showsVehicleName)
        XCTAssertTrue(store.subtitle(for: entry, currentName: "新别名").contains("新别名"))
        store.setShowsVehicleName(false)
        XCTAssertFalse(HomeQuickActionStore(defaults: defaults).showsVehicleName)
        let hidden = store.subtitle(for: entry, currentName: "新别名")
        XCTAssertFalse(hidden.contains("新别名"))
        XCTAssertTrue(hidden.contains(String(entry.vehicleID.suffix(4))))
        XCTAssertTrue(hidden.contains(try XCTUnwrap(entry.provider).title))
        XCTAssertEqual(entry.vehicleName, "测试车辆")
    }
    func testSaveOrderingLimitEmptyAndDisable() throws {
        let suite = "home-actions-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite)); defer { defaults.removePersistentDomain(forName: suite) }
        let store = HomeQuickActionStore(defaults: defaults)
        let a = try make(), b = try make(.findCar)
        XCTAssertFalse(store.hasConfiguration)
        try store.save([b, a])
        XCTAssertEqual(store.load(), [b, a])
        XCTAssertEqual(store.resolve(type: b.shortcutType), b)
        store.setEnabled(false); XCTAssertNil(store.resolve(type: b.shortcutType))
        XCTAssertEqual(store.load(), [b, a])
        store.setEnabled(true); XCTAssertEqual(store.resolve(type: a.shortcutType), a)
        XCTAssertThrowsError(try store.save([a, a]))
        XCTAssertThrowsError(try store.save(try (0..<5).map { _ in try make() }))
        XCTAssertEqual(store.load(), [b, a])
        try store.save([]); XCTAssertTrue(store.load().isEmpty); XCTAssertTrue(store.hasConfiguration)
    }
    func testIdentifierMustMatchKnownPrefixAndConfiguredUUID() throws {
        let a = try make()
        XCTAssertEqual(HomeQuickAction.identifier(from: a.shortcutType), a.id)
        XCTAssertNil(HomeQuickAction.identifier(from: "https://example.com/" + a.id.uuidString))
        XCTAssertNil(HomeQuickAction.identifier(from: HomeQuickAction.typePrefix + "lock"))
        XCTAssertNil(HomeQuickAction.identifier(from: HomeQuickAction.typePrefix + a.id.uuidString + "/unlock"))
    }
    func testProviderVINAndParameterValidation() throws {
        var item = try make(.airOn, provider: .zhiyun)
        XCTAssertNoThrow(try item.validate())
        item.minutes = 6; XCTAssertThrowsError(try item.validate())
        item.minutes = 15; item.temperature = 31; XCTAssertThrowsError(try item.validate())
        item.temperature = 24; item.vehicleID = "LAAAAAAAAAAAAAAAA"; XCTAssertThrowsError(try item.validate())
        item = try make(); item.providerRaw = "arbitrary-host"; XCTAssertThrowsError(try item.validate())
        item = try make(); item.actionRaw = "raw-command"; XCTAssertThrowsError(try item.validate())
    }
    func testRecommendedIncludesOnlyValidBoundActionsAndNoCredentials() throws {
        var car = try Vehicle(vin: "LAAAAAAAAAAAAAAAA", name: "纯电测试车", platform: "0"); car.powertrain = "electric"
        let items = HomeQuickActionStore.recommended(vehicle: car, provider: .chery)
        XCTAssertEqual(items.count, 4)
        XCTAssertTrue(items.allSatisfy { $0.vehicleID == car.controlID && $0.action != .engineStart && $0.action != .engineStop })
        let encoded = String(decoding: try JSONEncoder().encode(items), as: UTF8.self)
        XCTAssertFalse(encoded.contains("accessToken")); XCTAssertFalse(encoded.contains("refreshToken"))
    }
}
