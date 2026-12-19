import Foundation
import XCTest
@testable import CheryCore

final class ControlTileStateTests: XCTestCase {
    func control(_ action: VehicleAction, title: String? = nil, follows: Bool = true) -> ConfiguredControl {
        ConfiguredControl(title: title ?? action.title, action: "basic:" + action.rawValue, followsVehicleState: follows)
    }
    func testLockAirEnginePairsFollowReportedStateWithoutMutatingSavedControl() {
        var state = VehicleSnapshot.empty
        state.isLocked = true; state.isAirOn = true; state.isEngineRunning = true
        for (original, next) in [(VehicleAction.lock, VehicleAction.unlock), (.airOn, .airOff), (.engineStart, .engineStop)] {
            let saved = control(original)
            let result = ControlTileState(control: saved, snapshot: state)
            XCTAssertEqual(result.resolved.basicAction, next)
            XCTAssertTrue(result.active)
            XCTAssertEqual(saved.basicAction, original)
            XCTAssertEqual(result.resolved.title, next.title)
        }
        state.isLocked = false; state.isAirOn = false; state.isEngineRunning = false
        XCTAssertEqual(ControlTileState(control: control(.unlock), snapshot: state).resolved.basicAction, .lock)
        XCTAssertEqual(ControlTileState(control: control(.airOff), snapshot: state).resolved.basicAction, .airOn)
        XCTAssertEqual(ControlTileState(control: control(.engineStop), snapshot: state).resolved.basicAction, .engineStart)
    }
    func testUnknownStateAndDisabledFollowingKeepOriginalOperationAndCustomTitle() {
        let unknown = ControlTileState(control: control(.lock), snapshot: .empty)
        XCTAssertEqual(unknown.resolved.basicAction, .lock)
        XCTAssertEqual(unknown.icon, VehicleAction.lock.icon)
        XCTAssertTrue(unknown.hint.contains("状态未知"))
        var state = VehicleSnapshot.empty; state.isLocked = true
        let fixed = ControlTileState(control: control(.lock, follows: false), snapshot: state)
        XCTAssertEqual(fixed.resolved.basicAction, .lock)
        XCTAssertTrue(fixed.hint.contains("已锁车"))
        let named = ControlTileState(control: control(.lock, title: "我的车门"), snapshot: state)
        XCTAssertEqual(named.title, "我的车门")
        XCTAssertEqual(named.icon, VehicleAction.lock.icon)
        XCTAssertEqual(named.resolved.basicAction, .unlock)
        XCTAssertTrue(named.hint.contains("解锁"))
    }
    func testWindowsUseNotClosedWithoutGuessingFullyOpenOrVentilation() {
        var state = VehicleSnapshot.empty; state.windowState = "已关闭"
        XCTAssertEqual(ControlTileState(control: control(.windowClose), snapshot: state).resolved.basicAction, .windowOpen)
        for value in ["未关闭", "部分开启", "已打开", "通风中"] {
            state.windowState = value
            XCTAssertEqual(ControlTileState(control: control(.windowOpen), snapshot: state).resolved.basicAction, .windowClose)
            XCTAssertEqual(ControlTileState(control: control(.windowVent), snapshot: state).resolved.basicAction, .windowVent)
        }
        state.windowState = "部分状态未知"
        XCTAssertEqual(ControlTileState(control: control(.windowOpen), snapshot: state).resolved.basicAction, .windowOpen)
    }
    func testConfirmationDoesNotSilentlyReverseAfterTelemetryChanges() throws {
        var state = VehicleSnapshot.empty; state.isLocked = true
        let saved = control(.lock)
        let expected = ControlTileState(control: saved, snapshot: state).resolved.action
        XCTAssertEqual(try ControlTileState.confirmed(saved, snapshot: state, expectedAction: expected).basicAction, .unlock)
        state.isLocked = false
        XCTAssertThrowsError(try ControlTileState.confirmed(saved, snapshot: state, expectedAction: expected))
        let raw = ConfiguredControl(title: "自定义空调", action: "air", parameters: [:])
        XCTAssertEqual(ControlTileState(control: raw, snapshot: state).resolved, raw)
        XCTAssertEqual(ControlTileState(control: control(.tailgateOpen), snapshot: state).resolved.basicAction, .tailgateOpen)
    }
    func testLegacyMigrationAndExplicitFixedConfigurationRoundTrip() throws {
        let encoder = JSONEncoder()
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(control(.lock))) as? [String: Any])
        legacy.removeValue(forKey: "followsVehicleState")
        let migrated = try JSONDecoder().decode(ConfiguredControl.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertTrue(migrated.followsVehicleState)
        let fixed = control(.lock, follows: false)
        XCTAssertEqual(try JSONDecoder().decode(ConfiguredControl.self, from: encoder.encode(fixed)), fixed)
    }
}
