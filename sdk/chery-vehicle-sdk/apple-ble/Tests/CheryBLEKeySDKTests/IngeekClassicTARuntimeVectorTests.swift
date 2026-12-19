import XCTest
@testable import CheryBLEKeySDK

final class IngeekClassicTARuntimeVectorTests: XCTestCase {
    private func bytes(_ hex: String) -> Data {
        var result = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            let end = hex.index(index,offsetBy:2)
            result.append(UInt8(hex[index..<end],radix:16)!)
            index = end
        }
        return result
    }
    /// Captured from original Android TA cipher with disposable, public synthetic keys.
    /// These prove transform interoperability, not server registration or vehicle acceptance.
    func testOriginalAndroidTACipherVectors() throws {
        let iv = Data((32..<48).map(UInt8.init))
        let plain = Data((0..<80).map(UInt8.init))
        let vectors: [(Int,String)] = [
            (16,"9e3c311788a3dae7a3a6018da2c98cc699ebb9321498be212e79bb8d76d76cb4053f2480e620dbdb30c0c333e93068b1091bba2da98d5d1098135dd31a27c4180cedd554b4b59427ae6fd6d05c8dc98d"),
            (32,"72d75c294159fac28a43f67c6e07ee4b9c6dcff1fb62d285ff59864ad9cf94119e175a14ca7d64d50979f9e08382257c6548205713ea4eaa5377a028b7c275370c60150abb67829d1b7041cd553e8ccb")
        ]
        for (width,hex) in vectors {
            let key = Data((0..<width).map(UInt8.init)), expected = bytes(hex)
            XCTAssertEqual(try IngeekAES.crypt(key:key,input:plain,iv:iv,decrypt:false),expected)
            XCTAssertEqual(try IngeekAES.crypt(key:key,input:expected,iv:iv,decrypt:true),plain)
        }
    }
}
