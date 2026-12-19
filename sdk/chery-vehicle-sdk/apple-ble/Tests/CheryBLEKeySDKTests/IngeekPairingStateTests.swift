import XCTest
@testable import CheryBLEKeySDK

final class IngeekPairingStateTests: XCTestCase {
    private let vehicleA = "LVVTEST0000000001"
    private let vehicleB = "LVVTEST0000000002"

    func testDisconnectAfterSuccessClearsTheConnectedState() {
        var state = IngeekPairingState()
        state.begin(vin: vehicleA)
        XCTAssertTrue(state.connected(vin: vehicleA))
        XCTAssertFalse(state.disconnected(vin: vehicleB))
        XCTAssertEqual(state.phase, .connected)
        XCTAssertTrue(state.disconnected(vin: vehicleA))
        XCTAssertEqual(state.phase, .failed)
        XCTAssertNil(state.code)
        XCTAssertFalse(state.receive(code: "123456", vin: vehicleA))
        XCTAssertFalse(state.connected(vin: vehicleA))
    }

    func testOnlyCurrentVINMaySupplyASixDigitCodeAndLeadingZerosSurvive() {
        var state = IngeekPairingState()
        XCTAssertEqual(state.phase, .inactive)
        XCTAssertFalse(state.receive(code: "001234", vin: vehicleA))
        state.begin(vin: vehicleA)
        XCTAssertFalse(state.receive(code: "001234", vin: vehicleB))
        XCTAssertFalse(state.receive(code: "001234", vin: ""))
        XCTAssertFalse(state.receive(code: "001234", vin: vehicleA.lowercased()))
        XCTAssertTrue(state.receive(code: "001234", vin: vehicleA))
        XCTAssertEqual(state.code, "001234")
        XCTAssertEqual(state.phase, .waitingForPairing)
        XCTAssertFalse(state.receive(code: "001234", vin: vehicleA))
        XCTAssertTrue(state.receive(code: "000000", vin: vehicleA))
        XCTAssertEqual(state.code, "000000")
    }

    func testInvalidCodesNeverAlterTheDisplayedCode() {
        var state = IngeekPairingState()
        state.begin(vin: vehicleA)
        XCTAssertTrue(state.receive(code: "123456", vin: vehicleA))
        for invalid in ["", "12345", "1234567", " 123456", "123456\n", "１２３４５６", "١٢٣٤٥٦", "123a56", "-12345", "123\u{0000}56"] {
            XCTAssertFalse(state.receive(code: invalid, vin: vehicleA), invalid.debugDescription)
            XCTAssertEqual(state.code, "123456")
            XCTAssertEqual(state.phase, .waitingForPairing)
        }
    }

    func testSuccessClearsCodeAndRejectsLateOrUnrelatedCallbacks() {
        var state = IngeekPairingState()
        state.begin(vin: vehicleA)
        state.receive(code: "123456", vin: vehicleA)
        XCTAssertFalse(state.connected(vin: vehicleB))
        XCTAssertEqual(state.code, "123456")
        XCTAssertTrue(state.connected(vin: vehicleA))
        XCTAssertNil(state.code)
        XCTAssertEqual(state.phase, .connected)
        XCTAssertFalse(state.receive(code: "654321", vin: vehicleA))
        XCTAssertFalse(state.failed(vin: vehicleA))
        XCTAssertEqual(state.phase, .connected)
    }

    func testFailureIsTerminalUntilANewAttempt() {
        var state = IngeekPairingState()
        state.begin(vin: vehicleA)
        state.receive(code: "123456", vin: vehicleA)
        XCTAssertFalse(state.failed(vin: ""))
        XCTAssertTrue(state.failed(vin: vehicleA))
        XCTAssertNil(state.code)
        XCTAssertEqual(state.phase, .failed)
        XCTAssertFalse(state.receive(code: "654321", vin: vehicleA))
        XCTAssertFalse(state.connected(vin: vehicleA))
        state.begin(vin: vehicleA)
        XCTAssertEqual(state.phase, .connecting)
        XCTAssertTrue(state.receive(code: "654321", vin: vehicleA))
    }

    func testNewVehicleAndClearDiscardPreviousCodeAndVIN() {
        var state = IngeekPairingState()
        state.begin(vin: vehicleA)
        state.receive(code: "123456", vin: vehicleA)
        state.begin(vin: vehicleB)
        XCTAssertEqual(state.vin, vehicleB)
        XCTAssertNil(state.code)
        XCTAssertEqual(state.phase, .connecting)
        XCTAssertFalse(state.receive(code: "123456", vin: vehicleA))
        XCTAssertTrue(state.receive(code: "654321", vin: vehicleB))
        state.clear()
        XCTAssertEqual(state, IngeekPairingState())
        XCTAssertFalse(state.receive(code: "654321", vin: vehicleB))
        state.begin(vin: " \n")
        XCTAssertEqual(state, IngeekPairingState())
    }

    func testPairingCompletionClearsCodeButWaitsForConnectionResult() {
        var state = IngeekPairingState()
        state.begin(vin: vehicleA)
        state.receive(code: "001234", vin: vehicleA)
        XCTAssertFalse(state.paired(vin: vehicleB))
        XCTAssertEqual(state.code, "001234")
        XCTAssertTrue(state.paired(vin: vehicleA))
        XCTAssertEqual(state.phase, .paired)
        XCTAssertNil(state.code)
        XCTAssertFalse(state.receive(code: "654321", vin: vehicleA))
        XCTAssertFalse(state.paired(vin: vehicleA))
        XCTAssertFalse(state.connected(vin: vehicleB))
        XCTAssertTrue(state.connected(vin: vehicleA))
        XCTAssertEqual(state.phase, .connected)
        XCTAssertFalse(state.paired(vin: vehicleA))
    }

    func testPairingWithoutACodeCanStillFailOrBeReset() {
        var state = IngeekPairingState()
        state.begin(vin: vehicleA)
        XCTAssertTrue(state.paired(vin: vehicleA))
        XCTAssertTrue(state.failed(vin: vehicleA))
        XCTAssertEqual(state.phase, .failed)
        XCTAssertFalse(state.paired(vin: vehicleA))
        state.begin(vin: vehicleA)
        state.paired(vin: vehicleA)
        state.begin(vin: vehicleB)
        XCTAssertEqual(state.phase, .connecting)
        XCTAssertEqual(state.vin, vehicleB)
        XCTAssertTrue(state.receive(code: "000000", vin: vehicleB))
    }

    func testDescriptionsNeverExposeVINOrPasskey() {
        var state = IngeekPairingState()
        state.begin(vin: vehicleA)
        state.receive(code: "001234", vin: vehicleA)
        for text in [String(describing: state), String(reflecting: state)] {
            XCTAssertFalse(text.contains(vehicleA))
            XCTAssertFalse(text.contains("001234"))
            XCTAssertTrue(text.contains("waitingForPairing"))
            XCTAssertTrue(text.contains("redacted"))
        }
    }

}
