import XCTest
@testable import CheryBLEKeySDK

final class IngeekSessionMACTests: XCTestCase {
    private func data(_ hex: String) -> Data {
        let bytes = Array(hex.utf8)
        return Data(stride(from: 0, to: bytes.count, by: 2).map { i in
            UInt8(String(bytes: bytes[i...i+1], encoding: .utf8)!, radix: 16)!
        })
    }
    // Synthetic keys only. Expected tags come from bounded ARM64 execution of
    // the restored native helper with modeled AES-CBC, independently checked by CMAC.
    func testNativeVectors() throws {
        XCTAssertEqual(try IngeekSessionMAC.authenticate(key: data("000102030405060708090a0b0c0d0e0f"), counter: data("101112131415161718191a1b1c1d1e1f"), ciphertext: data("030a11181f262d343b424950575e656c")), data("b2b0f98787fef3fa73004ac7a5630ba3"))
        XCTAssertEqual(try IngeekSessionMAC.authenticate(key: data("000102030405060708090a0b0c0d0e0f"), counter: data("101112131415161718191a1b1c1d1e1f"), ciphertext: data("030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dc")), data("d471b18104fc486db317e9df4d0c1197"))
        XCTAssertEqual(try IngeekSessionMAC.authenticate(key: data("000102030405060708090a0b0c0d0e0f"), counter: data("101112131415161718191a1b1c1d1e1f"), ciphertext: data("030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8ff060d141b222930373e454c")), data("845214e9087258fad7cf8af4fdb01f6a"))
        XCTAssertEqual(try IngeekSessionMAC.authenticate(key: data("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"), counter: data("101112131415161718191a1b1c1d1e1f"), ciphertext: data("030a11181f262d343b424950575e656c")), data("19327b98a7364d8f019647f951ce297e"))
        XCTAssertEqual(try IngeekSessionMAC.authenticate(key: data("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"), counter: data("101112131415161718191a1b1c1d1e1f"), ciphertext: data("030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dc")), data("16551b535e05b2d3cecfb83c1f65816f"))
        XCTAssertEqual(try IngeekSessionMAC.authenticate(key: data("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"), counter: data("101112131415161718191a1b1c1d1e1f"), ciphertext: data("030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8ff060d141b222930373e454c")), data("463bd504e7cf5668b72c1f22314c4f1f"))
    }
    func testBounds() {
        let key = Data(repeating: 0, count: 16), counter = Data(repeating: 0, count: 16)
        XCTAssertThrowsError(try IngeekSessionMAC.authenticate(key: Data(), counter: counter, ciphertext: counter))
        XCTAssertThrowsError(try IngeekSessionMAC.authenticate(key: key, counter: Data(), ciphertext: counter))
        for size in [0, 1, 15, 17, 288] {
            XCTAssertThrowsError(try IngeekSessionMAC.authenticate(key: key, counter: counter, ciphertext: Data(repeating: 0, count: size)))
        }
    }
}
