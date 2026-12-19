import XCTest
@testable import CheryBLEKeySDK
final class IngeekSessionCipherTests: XCTestCase {
    private func data(_ hex: String) -> Data {
        let bytes = Array(hex.utf8)
        return Data(stride(from: 0, to: bytes.count, by: 2).map { UInt8(String(bytes: bytes[$0...$0+1], encoding: .utf8)!, radix: 16)! })
    }
    func testNativeEncryptVectors() throws {
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data(""))
            XCTAssertEqual(packet, data("9e7a46419420f8968a11b8326747087a59aaaeebff28ece3aa625d84df3ab09b"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data("05"))
            XCTAssertEqual(packet, data("aea07f5d3376838e01e179309083e565d05a30bd0733c167a630c2fe82bb82f8"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data("050c131a21282f363d444b52596067"))
            XCTAssertEqual(packet, data("431f64c4029c7ded5aa1599abd8bae33b978e77886df58af0f47d648ac92c6a8"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e"))
            XCTAssertEqual(packet, data("cd9b0abb66ae1adaad862b9a13666b7a3a16927fe81a066a87517fe16a6caf276d290e7bf4b5957878c584015d0dbad7"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e75"))
            XCTAssertEqual(packet, data("cd9b0abb66ae1adaad862b9a13666b7af1c375d4da7a473fe437a20eee5fbf1a44dbd01b5103114ff78055748161e6b1"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7"))
            XCTAssertEqual(packet, data("cd9b0abb66ae1adaad862b9a13666b7abc61376678f6c3dbcb225c16b04217186dcc3cc4e9b279f2b9c0140a3700387e"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7de"))
            XCTAssertEqual(packet, data("cd9b0abb66ae1adaad862b9a13666b7a7cab9a6ce40732883e2f9081c38ee205edbc432523d605cd0c655ea3fe46ef08f94874027169c6f539f065f2d9444dd5"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7dee5ecf3fa01080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3dae1e8eff6fd040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f900070e151c232a31383f464d545b626970777e858c939aa1a8afb6bdc4cbd2d9e0e7eef5fc030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8ff060d141b222930373e454c535a61686f767d848b9299a0a7aeb5bcc3cad1d8dfe6edf4fb020910171e252c333a41484f565d646b72798087"))
            XCTAssertEqual(packet, data("cd9b0abb66ae1adaad862b9a13666b7a7cab9a6ce40732883e2f9081c38ee205745fe355f9b175ec32a01d608c5f200c2cb2b003d748056f32527e35f7352b13c67694ebc3268af9054dcd6ee0ca7914cf6c5ab7906b1762004e36be903f10a658f9af14ce6ab3a280cc633db501845aec75a25e0a782300f41cb09cf01c4c4fb7ddfe3a62fd6fad70b463575f829c1758bbe0039ebf2fa6865568af5b7ec4dfd25cfd381a880e9cda81eb14d9810fcd3f649d37531b3da24d8f5c07a7d236b47a1a927d044ad3ff876234c595373f9ede8de562376ea7d1acacd7120af7d81eda8e873a4bd936510499a390158a956abf687c94a4e38f4c042f106887bc1ace"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data(""))
            XCTAssertEqual(packet, data("27643501bcde708e708253d52cf32434e9ed74fe7a0b722cbedd5e41c061fb30"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data("05"))
            XCTAssertEqual(packet, data("61900bcbe293005283def60116120ebfe6c66021dfb5eec62fe0947f9ee048bb"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data("050c131a21282f363d444b52596067"))
            XCTAssertEqual(packet, data("81ecdfef6be9d43f6263d44e2cc279554f4eb34e0c81984b05bca9dce8458538"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e"))
            XCTAssertEqual(packet, data("5cfe3031a0f9460c36a9173fc91356d114bb72c4c9887da1a07c1bf135229cf030459c066a6c7be17bca841b479bafda"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e75"))
            XCTAssertEqual(packet, data("5cfe3031a0f9460c36a9173fc91356d159584d3b828ea5f0a9fa540d0583ea26ad3558264b3863cf4d7ee142fbb9f87b"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7"))
            XCTAssertEqual(packet, data("5cfe3031a0f9460c36a9173fc91356d19dc2e7982169cefff6fa4a9d722dc42e2bcdaf8bca445689ce6447a71176f8e9"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7de"))
            XCTAssertEqual(packet, data("5cfe3031a0f9460c36a9173fc91356d16ee25116954bf5e84120c178da0f40b21e4f92cd964de1eb26fab3767e0f9dbe6137f3ce4f11bd0ab770ff24270707d2"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7dee5ecf3fa01080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3dae1e8eff6fd040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f900070e151c232a31383f464d545b626970777e858c939aa1a8afb6bdc4cbd2d9e0e7eef5fc030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8ff060d141b222930373e454c535a61686f767d848b9299a0a7aeb5bcc3cad1d8dfe6edf4fb020910171e252c333a41484f565d646b72798087"))
            XCTAssertEqual(packet, data("5cfe3031a0f9460c36a9173fc91356d16ee25116954bf5e84120c178da0f40b27acb40569a5d651c5fad016f38efdcfd2674322c6b95fb36ca4a24d354b5f7c1e19a2e38f0fbc5372fa6abf07d9dfd4e3c2756c8a62f2b7d7b9a597bf6422162518a204393a1bf91f4609a8997eda0e8ba71d519d11213ffe00a2a1632f85ea3b053e99eecb73acd9725236a50e7a267bfb988ae40204094001fa163c26767ef1fdcffefc4e5ad2a87639bb8b5cae5f678617b6cb307a939a48f2ca2961458cf575706d7e3248dad3e54a8c817fcc7e5de0a1761f768a6dd1e830662b7e72aa075666b51bc44e6c7031e8c4a9c4cb2c6ca668537e8f3ff9a42801d1ecceece7c"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data(""))
            XCTAssertEqual(packet, data("c285c4ffd4b7937fa4a6fe7590583431c9237cb540430916d9936c18aad7feee"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data("05"))
            XCTAssertEqual(packet, data("a2d79c3e695782da1aca3eeff537adec0945a9ba3373ef6ed9d46fd89cfb2ce4"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data("050c131a21282f363d444b52596067"))
            XCTAssertEqual(packet, data("503b089dc121168c5764fcd6b3256e61ca2357bd971411dd8af50f0ad4eff871"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e"))
            XCTAssertEqual(packet, data("87ecfc87043e6069f3b05de9fe5d4c5eae33344d3bc53c948ea171110cc38e3bee2a615388579031649a9d335b11d50d"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e75"))
            XCTAssertEqual(packet, data("87ecfc87043e6069f3b05de9fe5d4c5e548e5babdd6ccd0c966a601a756fe7e1ae75e486e5d786c507f01d63d562f47f"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7"))
            XCTAssertEqual(packet, data("87ecfc87043e6069f3b05de9fe5d4c5ec2930b840dbe6cedc9135dcd3fc0f37bec044ae8d0a07794a3d640fdc72a1bda"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7de"))
            XCTAssertEqual(packet, data("87ecfc87043e6069f3b05de9fe5d4c5e703340ffba81e4d32b379c64cfa0f540f1a05e210b0dc2f8bee98317b98c9cc4cb243654525811bc9f38ddbb700c6bd2"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7dee5ecf3fa01080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3dae1e8eff6fd040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f900070e151c232a31383f464d545b626970777e858c939aa1a8afb6bdc4cbd2d9e0e7eef5fc030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8ff060d141b222930373e454c535a61686f767d848b9299a0a7aeb5bcc3cad1d8dfe6edf4fb020910171e252c333a41484f565d646b72798087"))
            XCTAssertEqual(packet, data("87ecfc87043e6069f3b05de9fe5d4c5e703340ffba81e4d32b379c64cfa0f5406aa936bb37a31020382d5ecc2b11f3a9c173b66f5f0c234489a3b846154be25dfc71fb009cdb465f63a7510dd7cc43f4dc067481328577218fe9aa380d707adc30f17d0b29da52664343da1c1320f2dc414a62ee4bb6ae1ebfcbc67bfe366dedb5954c4a46c9ed16264bd13e6354661b4c01c5c607bb36f8b178f6d2e1b5864d5d98cf4af4227debcc92da7898742f7b9be485d1174e376ffb231a153dcb727d8635a02f28331c9400486fc9e574d2411af18924d95d4c51f8362f16dab35b59afd64d31947e67c51da5bc35fb33a1b4616f76c086b6b6d477c8b3920abd1d46"))
            XCTAssertEqual(cipher.transmitCounter, data("2225282b2e313437070a0d101316191d"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data(""))
            XCTAssertEqual(packet, data("bfb3f0991d3e9f070790154a793f5415864e1a6917d4c9c586a454233f8f8aae"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data("05"))
            XCTAssertEqual(packet, data("7514c9da706f9ef2e3e59039d9237c8dbdc67f58030b2cd0e71c8ab91f8c7526"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data("050c131a21282f363d444b52596067"))
            XCTAssertEqual(packet, data("0d55565ec2c872e0138588652036bfe6025ec73164863c0771db3bbf3d7bf60e"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e"))
            XCTAssertEqual(packet, data("e375e8ecaf5ce0f5b718ba60f1b005d6058f57a1a0e8a9d77b867a4125159903e9b593afc4438c91fd50c093edc57d73"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e75"))
            XCTAssertEqual(packet, data("e375e8ecaf5ce0f5b718ba60f1b005d660dede32c66b5c6cc10940048031a9f7bd0f6f1f0162514d27da90137ecfc671"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7"))
            XCTAssertEqual(packet, data("e375e8ecaf5ce0f5b718ba60f1b005d69dac0888b3a00796108fa1122a8422701db05fe08c159c451c63b118dad33ef2"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7de"))
            XCTAssertEqual(packet, data("e375e8ecaf5ce0f5b718ba60f1b005d651d5cbf581509eaa041e2463563f4dff76154cea96af34c6a60dc68608790633e1ab1b9be03aa1e92b68832e2582b997"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("00112233445566778899aabbccddffff"))
            let packet = try cipher.seal(data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7dee5ecf3fa01080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3dae1e8eff6fd040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f900070e151c232a31383f464d545b626970777e858c939aa1a8afb6bdc4cbd2d9e0e7eef5fc030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8ff060d141b222930373e454c535a61686f767d848b9299a0a7aeb5bcc3cad1d8dfe6edf4fb020910171e252c333a41484f565d646b72798087"))
            XCTAssertEqual(packet, data("e375e8ecaf5ce0f5b718ba60f1b005d651d5cbf581509eaa041e2463563f4dff2173d744ce3903bcece3db71a2a1b6a3c9d530d4f3c15824f94197502961f983a8a7065bc01727d75142ade9d734f7838f4380702e6b5f2ddd142c019e857913f667524cf821c5ec6a83956e4916d71c87fe6da10252208612ef24a9eb5af1167b0bf6affac728b9611cfb8f8d01674b6dcc2b31e5e5c6d35705fee684b2241b00f391a81b3cf4613eade31b3bbf824c9ac92b3b9cb04ca419493f5e7b1aea61b6f0f0fe25caa96bca4c937106748135683dafd31652a9ad02e44a5e52b1e701917a127e7200c289d00e662bc1a69d8d0de16c1b78ca7e8a27ef9988de547019"))
            XCTAssertEqual(cipher.transmitCounter, data("00112233445566778899aabbccde0000"))
        }
    }
    func testOpenNativePacketsAndRejectTampering() throws {
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("9e7a46419420f8968a11b8326747087a59aaaeebff28ece3aa625d84df3ab09b")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data(""))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("aea07f5d3376838e01e179309083e565d05a30bd0733c167a630c2fe82bb82f8")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data("05"))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("431f64c4029c7ded5aa1599abd8bae33b978e77886df58af0f47d648ac92c6a8")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data("050c131a21282f363d444b52596067"))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("cd9b0abb66ae1adaad862b9a13666b7a3a16927fe81a066a87517fe16a6caf276d290e7bf4b5957878c584015d0dbad7")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data("050c131a21282f363d444b525960676e"))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("cd9b0abb66ae1adaad862b9a13666b7af1c375d4da7a473fe437a20eee5fbf1a44dbd01b5103114ff78055748161e6b1")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data("050c131a21282f363d444b525960676e75"))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("cd9b0abb66ae1adaad862b9a13666b7abc61376678f6c3dbcb225c16b04217186dcc3cc4e9b279f2b9c0140a3700387e")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7"))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("cd9b0abb66ae1adaad862b9a13666b7a7cab9a6ce40732883e2f9081c38ee205edbc432523d605cd0c655ea3fe46ef08f94874027169c6f539f065f2d9444dd5")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7de"))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("cd9b0abb66ae1adaad862b9a13666b7a7cab9a6ce40732883e2f9081c38ee205745fe355f9b175ec32a01d608c5f200c2cb2b003d748056f32527e35f7352b13c67694ebc3268af9054dcd6ee0ca7914cf6c5ab7906b1762004e36be903f10a658f9af14ce6ab3a280cc633db501845aec75a25e0a782300f41cb09cf01c4c4fb7ddfe3a62fd6fad70b463575f829c1758bbe0039ebf2fa6865568af5b7ec4dfd25cfd381a880e9cda81eb14d9810fcd3f649d37531b3da24d8f5c07a7d236b47a1a927d044ad3ff876234c595373f9ede8de562376ea7d1acacd7120af7d81eda8e873a4bd936510499a390158a956abf687c94a4e38f4c042f106887bc1ace")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7dee5ecf3fa01080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3dae1e8eff6fd040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f900070e151c232a31383f464d545b626970777e858c939aa1a8afb6bdc4cbd2d9e0e7eef5fc030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8ff060d141b222930373e454c535a61686f767d848b9299a0a7aeb5bcc3cad1d8dfe6edf4fb020910171e252c333a41484f565d646b72798087"))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("c285c4ffd4b7937fa4a6fe7590583431c9237cb540430916d9936c18aad7feee")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data(""))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("a2d79c3e695782da1aca3eeff537adec0945a9ba3373ef6ed9d46fd89cfb2ce4")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data("05"))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("503b089dc121168c5764fcd6b3256e61ca2357bd971411dd8af50f0ad4eff871")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data("050c131a21282f363d444b52596067"))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("87ecfc87043e6069f3b05de9fe5d4c5eae33344d3bc53c948ea171110cc38e3bee2a615388579031649a9d335b11d50d")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data("050c131a21282f363d444b525960676e"))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("87ecfc87043e6069f3b05de9fe5d4c5e548e5babdd6ccd0c966a601a756fe7e1ae75e486e5d786c507f01d63d562f47f")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data("050c131a21282f363d444b525960676e75"))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("87ecfc87043e6069f3b05de9fe5d4c5ec2930b840dbe6cedc9135dcd3fc0f37bec044ae8d0a07794a3d640fdc72a1bda")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7"))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("87ecfc87043e6069f3b05de9fe5d4c5e703340ffba81e4d32b379c64cfa0f540f1a05e210b0dc2f8bee98317b98c9cc4cb243654525811bc9f38ddbb700c6bd2")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7de"))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
        do {
            let cipher = try IngeekSessionCipher(key: data("9ff779c72322b2dd6304f5cb86fa8a80362adba4501f7d5f27f87233bdfa3877"), transmitCounter: data("2225282b2e313437070a0d101316191c"))
            let packet = data("87ecfc87043e6069f3b05de9fe5d4c5e703340ffba81e4d32b379c64cfa0f5406aa936bb37a31020382d5ecc2b11f3a9c173b66f5f0c234489a3b846154be25dfc71fb009cdb465f63a7510dd7cc43f4dc067481328577218fe9aa380d707adc30f17d0b29da52664343da1c1320f2dc414a62ee4bb6ae1ebfcbc67bfe366dedb5954c4a46c9ed16264bd13e6354661b4c01c5c607bb36f8b178f6d2e1b5864d5d98cf4af4227debcc92da7898742f7b9be485d1174e376ffb231a153dcb727d8635a02f28331c9400486fc9e574d2411af18924d95d4c51f8362f16dab35b59afd64d31947e67c51da5bc35fb33a1b4616f76c086b6b6d477c8b3920abd1d46")
            let counter = data("2225282b2e313437070a0d101316191d")
            XCTAssertEqual(try cipher.open(packet, counter: counter), data("050c131a21282f363d444b525960676e757c838a91989fa6adb4bbc2c9d0d7dee5ecf3fa01080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3dae1e8eff6fd040b121920272e353c434a51585f666d747b828990979ea5acb3bac1c8cfd6dde4ebf2f900070e151c232a31383f464d545b626970777e858c939aa1a8afb6bdc4cbd2d9e0e7eef5fc030a11181f262d343b424950575e656c737a81888f969da4abb2b9c0c7ced5dce3eaf1f8ff060d141b222930373e454c535a61686f767d848b9299a0a7aeb5bcc3cad1d8dfe6edf4fb020910171e252c333a41484f565d646b72798087"))
            for offset in [0, packet.count - 1] {
                var changed = packet; changed[offset] ^= 1
                XCTAssertThrowsError(try cipher.open(changed, counter: counter))
            }
            var wrongCounter = counter; wrongCounter[0] ^= 1
            XCTAssertThrowsError(try cipher.open(packet, counter: wrongCounter))
        }
    }
    func testCounterExhaustionAndBoundsLeaveStateUnchanged() throws {
        let key = Data(repeating: 0, count: 16), seed = Data(repeating: 0xff, count: 16)
        let exhausted = try IngeekSessionCipher(key: key, transmitCounter: seed)
        XCTAssertThrowsError(try exhausted.seal(Data()))
        XCTAssertEqual(exhausted.transmitCounter, seed)
        let cipher = try IngeekSessionCipher(key: key, transmitCounter: Data(repeating: 0, count: 16))
        XCTAssertThrowsError(try cipher.seal(Data(repeating: 0, count: 240)))
        XCTAssertEqual(cipher.transmitCounter, Data(repeating: 0, count: 16))
        XCTAssertThrowsError(try cipher.open(Data(repeating: 0, count: 31), counter: seed))
        XCTAssertThrowsError(try cipher.open(Data(repeating: 0, count: 272), counter: seed))
        XCTAssertThrowsError(try IngeekSessionCipher(key: Data(), transmitCounter: seed))
    }
    func testStrictPaddingRejectsAuthenticatedMalformedData() throws {
        let key = Data(repeating: 1, count: 16), counter = Data(repeating: 2, count: 16)
        let iv = try IngeekAES.crypt(key: key, input: counter, iv: Data(repeating: 0, count: 16))
        // Valid MAC but delimiter is followed by nonzero bytes: intentionally stricter than native.
        let malformed = Data([0x80, 1] + Array(repeating: UInt8(0), count: 14))
        let ciphertext = try IngeekAES.crypt(key: key, input: malformed, iv: iv)
        let tag = try IngeekSessionMAC.authenticate(key: key, counter: counter, ciphertext: ciphertext)
        let cipher = try IngeekSessionCipher(key: key, transmitCounter: counter)
        XCTAssertThrowsError(try cipher.open(ciphertext + tag, counter: counter))
    }
    func testConsecutiveSendsAdvanceCounter() throws {
        let key = Data(repeating: 0, count: 16), initial = Data(repeating: 0, count: 16)
        let cipher = try IngeekSessionCipher(key: key, transmitCounter: initial)
        let first = try cipher.seal(Data([1, 2]))
        let firstCounter = cipher.transmitCounter
        let second = try cipher.seal(Data([1, 2]))
        XCTAssertNotEqual(first, second)
        XCTAssertNotEqual(firstCounter, cipher.transmitCounter)
        XCTAssertEqual(try cipher.open(first, counter: firstCounter), Data([1, 2]))
        XCTAssertEqual(try cipher.open(second, counter: cipher.transmitCounter), Data([1, 2]))
    }
}
