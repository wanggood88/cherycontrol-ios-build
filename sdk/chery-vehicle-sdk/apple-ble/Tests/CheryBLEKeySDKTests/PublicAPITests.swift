import XCTest
import CheryBLEKeySDK

final class PublicAPITests: XCTestCase {
    // Uses the public import rather than @testable so the extracted product stays callable by apps.
    func testOfflineQueryAndBackendMaterialArePublic() throws {
        let query = try IngeekInformationQuery(serial: 1, maximumWriteLength: 20)
        XCTAssertFalse(query.requestPackets.isEmpty)
        let material = IngeekSessionDerivation.Material(key: Data(repeating: 0, count: 16), initialCounterSeed: Data(repeating: 0, count: 16))
        let cipher = try IngeekSessionCipher(key: material.key, transmitCounter: material.initialCounterSeed)
        XCTAssertEqual(cipher.transmitCounter, material.initialCounterSeed)
        XCTAssertThrowsError(try IngeekAuthorizedKeyStore(namespace: ""))
    }
    @MainActor func testControllerInitializationIsIdle() async {
        let controller = BLEKeySessionController(identityNamespace: "test.ble.identity", authorizedNamespace: "test.ble.authorized")
        XCTAssertEqual(controller.phase, .idle)
        XCTAssertFalse(controller.scanning)
        XCTAssertFalse(controller.connecting)
        XCTAssertFalse(controller.authenticationAttempted)
        XCTAssertTrue(controller.events.isEmpty)
        XCTAssertTrue(controller.candidates.isEmpty)
    }

}
