import XCTest
import Security
import CryptoKit
@testable import CheryBLEKeySDK
final class IngeekTargetDeviceIdentityTests: XCTestCase {
    final class MemoryStorage: IngeekTargetDeviceIdentity.Storage {
        var data: Data?
        var key: SecKey?
        var creations = 0
        var rejectInsert = false
        func recordData() throws -> Data? {data}
        func wrappingPrivateKey() throws -> SecKey? {key}
        func createWrappingPrivateKey() throws -> SecKey {
            creations += 1
            let attributes: [String:Any] = [kSecAttrKeyType as String:kSecAttrKeyTypeRSA,kSecAttrKeySizeInBits as String:2048,kSecAttrIsPermanent as String:false]
            var error: Unmanaged<CFError>?
            let result = try XCTUnwrap(SecKeyCreateRandomKey(attributes as CFDictionary,&error))
            key = result;return result
        }
        func insertRecord(_ value: Data) throws {if rejectInsert {throw IngeekTargetDeviceIdentity.Failure.storageUnavailable};data = value}
    }
    func testReloadKeepsIdentityAndSPKIBackedTeeUUID() throws {
        let store = MemoryStorage()
        let first = try IngeekTargetDeviceIdentity.loadOrCreate(backend:.recoveredAndroidSoftwareClassic,storage:store)
        let second = try IngeekTargetDeviceIdentity.loadOrCreate(backend:.recoveredAndroidSoftwareClassic,storage:store)
        XCTAssertEqual(first.record,second.record)
        XCTAssertEqual(try first.publicKeySPKI(),try second.publicKeySPKI())
        XCTAssertEqual(store.creations,1)
        let draft = try first.registrationIdentityDraft(system:"watchOS-synthetic",model:"synthetic-Watch",brand:"synthetic")
        XCTAssertEqual(Data(base64Encoded:draft.teeUUID),try first.publicKeySPKI())
        XCTAssertEqual(draft.deviceID,first.record.deviceID)
        XCTAssertNotNil(UUID(uuidString:draft.deviceID))
        XCTAssertNil(UUID(uuidString:draft.teeUUID))
        XCTAssertFalse(first.description.contains(first.record.deviceID))
    }
    func testReadOnlyLookupDoesNotCreateAndRestoresSavedFingerprint() throws {
        let store = MemoryStorage()
        XCTAssertNil(try IngeekTargetDeviceIdentity.loadExisting(backend:.recoveredAndroidSoftwareClassic,storage:store))
        XCTAssertEqual(store.creations,0)
        let created = try IngeekTargetDeviceIdentity.loadOrCreate(backend:.recoveredAndroidSoftwareClassic,storage:store)
        let restored = try XCTUnwrap(IngeekTargetDeviceIdentity.loadExisting(backend:.recoveredAndroidSoftwareClassic,storage:store))
        XCTAssertEqual(try created.publicKeyFingerprint(),try restored.publicKeyFingerprint())
        XCTAssertEqual(store.creations,1)
        store.data = nil
        XCTAssertThrowsError(try IngeekTargetDeviceIdentity.loadExisting(backend:.recoveredAndroidSoftwareClassic,storage:store))
        XCTAssertEqual(store.creations,1)
    }
    func testMissingPrivateKeyDoesNotSilentlyRotate() throws {
        let store = MemoryStorage()
        _ = try IngeekTargetDeviceIdentity.loadOrCreate(backend:.recoveredAndroidSoftwareClassic,storage:store)
        store.key = nil
        XCTAssertThrowsError(try IngeekTargetDeviceIdentity.loadOrCreate(backend:.recoveredAndroidSoftwareClassic,storage:store))
        XCTAssertEqual(store.creations,1)
    }
    func testPublicIdentityTransferPreservesOwnKeyAndRejectsMismatchedFingerprint() throws {
        let store = MemoryStorage()
        let identity = try IngeekTargetDeviceIdentity.loadOrCreate(backend:.recoveredAndroidSoftwareClassic,storage:store)
        let snapshot = try identity.publicIdentity()
        let data = try snapshot.encoded()
        let restored = try IngeekTargetPublicIdentity.decode(data)
        XCTAssertEqual(restored.fingerprint,try identity.publicKeyFingerprint())
        XCTAssertEqual(restored.deviceID,identity.record.deviceID)
        XCTAssertEqual(Data(base64Encoded:restored.teeUUID),try identity.publicKeySPKI())
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        XCTAssertEqual(Set(object.keys),Set(["version","deviceID","backend","createdAt","publicKeySPKI","fingerprint"]))
        var corrupted = object;corrupted["fingerprint"] = String(repeating:"0",count:64)
        XCTAssertThrowsError(try IngeekTargetPublicIdentity.decode(JSONSerialization.data(withJSONObject:corrupted)))
        corrupted = object;corrupted["version"] = 2
        XCTAssertThrowsError(try IngeekTargetPublicIdentity.decode(JSONSerialization.data(withJSONObject:corrupted)))
        XCTAssertEqual(store.creations,1)
        XCTAssertEqual(try IngeekTargetDeviceIdentity.loadExisting(backend:.recoveredAndroidSoftwareClassic,storage:store)?.publicKeyFingerprint(),restored.fingerprint)
    }
    func testPartialWriteCannotBeRetriedAsNewIdentity() throws {
        let store = MemoryStorage();store.rejectInsert = true
        XCTAssertThrowsError(try IngeekTargetDeviceIdentity.loadOrCreate(backend:.recoveredAndroidSoftwareClassic,storage:store))
        XCTAssertNotNil(store.key);XCTAssertNil(store.data)
        store.rejectInsert = false
        XCTAssertThrowsError(try IngeekTargetDeviceIdentity.loadOrCreate(backend:.recoveredAndroidSoftwareClassic,storage:store))
        XCTAssertEqual(store.creations,1)
    }
    func testConcurrentPreparationDoesNotCreateTwoIdentities() throws {
        let store = MemoryStorage()
        let lock = NSLock()
        var fingerprints: [String] = []
        var failures = 0
        DispatchQueue.concurrentPerform(iterations:4) {_ in
            do {
                let identity = try IngeekTargetDeviceIdentity.loadOrCreate(backend:.recoveredAndroidSoftwareClassic,storage:store)
                let fingerprint = try identity.publicKeyFingerprint()
                lock.lock();fingerprints.append(fingerprint);lock.unlock()
            } catch {lock.lock();failures += 1;lock.unlock()}
        }
        XCTAssertEqual(failures,0)
        XCTAssertEqual(store.creations,1)
        XCTAssertEqual(Set(fingerprints).count,1)
    }
    private func der(_ tag: UInt8, _ value: Data) -> Data {
        let n = value.count
        let length: [UInt8] = n < 128 ? [UInt8(n)] : n < 256 ? [0x81,UInt8(n)] : [0x82,UInt8(n >> 8),UInt8(n & 255)]
        return Data([tag]+length)+value
    }
    func testAuthorizedImportChecksActualPrivateKeyAndAccountBinding() throws {
        let store = MemoryStorage()
        let identity = try IngeekTargetDeviceIdentity.loadOrCreate(backend:.recoveredAndroidSoftwareClassic,storage:store)
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(XCTUnwrap(store.key)))
        let transport = Data(repeating:0x42,count:32),root = Data(repeating:0x17,count:16)
        var error: Unmanaged<CFError>?
        let wrapped = try XCTUnwrap(SecKeyCreateEncryptedData(publicKey,.rsaEncryptionOAEPSHA1,transport as CFData,&error)) as Data
        let metadata = Data([0x30,0x05,0x02,0x01,0x03,0x30,0x00]),nonce = Data(repeating:5,count:12)
        let box = try AES.GCM.seal(root,using:SymmetricKey(data:transport),nonce:AES.GCM.Nonce(data:nonce),authenticating:metadata)
        let carrier = der(0x30,Data([0x02,0x01,0])+der(0x04,wrapped)+der(0x04,nonce)+metadata+der(0x04,box.ciphertext)+der(0x04,box.tag))
        var header=Data(repeating:0,count:15);header[11]=128;header[12]=1;header[13]=UInt8(carrier.count>>8);header[14]=UInt8(carrier.count&255)
        var vck=Data(repeating:1,count:147);vck.replaceSubrange(119..<130,with:Data("10000000000".utf8))
        func hex(_ data: Data) -> String {data.map {String(format:"%02x",$0)}.joined()}
        var object: [String:Any] = ["version":1,"targetFingerprint":try identity.publicKeyFingerprint(),"targetDeviceID":identity.record.deviceID,"vin":"LAAAAAAAAAAAAAAAA","downloadedAt":"synthetic","accountPhone":"10000000000","payload":["vckInfo":hex(vck),"df":"01","encKey":hex(header+carrier)]]
        let credential=try IngeekAuthorizedKeyImport(data:JSONSerialization.data(withJSONObject:object))
        XCTAssertEqual(try credential.verify(using:identity).keyBits,128)
        let handshake=try credential.makeHandshake(using:identity,maximumWriteLength:64,firstSerial:7)
        XCTAssertEqual(handshake.state,.idle)
        let frames=try handshake.start(now:1)
        XCTAssertFalse(frames.isEmpty)
        XCTAssertTrue(frames.allSatisfy {$0.messageID==2 && $0.serial==7})
        XCTAssertEqual(handshake.state,.awaitingChallenge(7))
        XCTAssertNil(handshake.session)
        // Synthetic peer completes a real RSA unwrap -> CBC -> random challenge-response chain.
        // This verifies the factory wiring; it is not evidence of acceptance by a vehicle.
        let challenge=Data((0..<24).map {UInt8($0)})
        let iv=Data(repeating:0,count:16)
        let encryptedChallenge=try IngeekAES.crypt(key:root,input:challenge+Data([0x80])+Data(repeating:0,count:7),iv:iv,decrypt:false)
        func reply(serial:UInt16,id:UInt8,content:Data) throws -> Data {
            try IngeekBLEFrame.wholeMessage(messageID:0x90,unicode:0xa1,serial:99,
                payload:Data([UInt8(serial>>8),UInt8(serial&255),id,0,0,0])+content).encodeWholeMessage()
        }
        let confirmation=try XCTUnwrap(handshake.receive(reply(serial:7,id:2,content:encryptedChallenge),now:2))
        let encryptedRequest=confirmation.reduce(into:Data()) {$0.append($1.observedPayload)}
        let request=try IngeekAES.crypt(key:root,input:encryptedRequest,iv:iv,decrypt:true)
        XCTAssertEqual(request.prefix(24),challenge)
        let sessionNonce=Data(request[24..<32]),local=Data(request[32..<64]),peer=Data(repeating:0x61,count:32)
        let clearReply=challenge+sessionNonce+peer+Data([0x80])+Data(repeating:0,count:15)
        let expected=try IngeekSessionDerivation.deriveSession(decryptedReply:clearReply,challenge:challenge,
            localNonce:sessionNonce,localMaterial:local,keyBytes:16)
        let encryptedReply=try IngeekAES.crypt(key:root,input:clearReply,iv:iv,decrypt:false)
        XCTAssertNil(try handshake.receive(reply(serial:8,id:3,content:encryptedReply),now:3))
        XCTAssertEqual(handshake.state,.sessionVerified)
        XCTAssertEqual(handshake.session?.key,expected.key)
        XCTAssertEqual(handshake.session?.initialCounterSeed,expected.initialCounterSeed)
        handshake.cancel()
        XCTAssertEqual(handshake.state,.cancelled)
        XCTAssertThrowsError(try credential.makeHandshake(using:identity,maximumWriteLength:9,firstSerial:7))

        XCTAssertFalse(credential.description.contains(identity.record.deviceID))
        object["accountPhone"]="10000000001"
        XCTAssertThrowsError(try IngeekAuthorizedKeyImport(data:JSONSerialization.data(withJSONObject:object)))
        object["accountPhone"]="10000000000"
        let other=try IngeekTargetDeviceIdentity.loadOrCreate(backend:.recoveredAndroidSoftwareClassic,storage:MemoryStorage())
        XCTAssertThrowsError(try credential.makeHandshake(using:other,maximumWriteLength:64,firstSerial:7))
        object["targetFingerprint"]=try other.publicKeyFingerprint();object["targetDeviceID"]=other.record.deviceID
        let retargeted=try IngeekAuthorizedKeyImport(data:JSONSerialization.data(withJSONObject:object))
        XCTAssertThrowsError(try retargeted.makeHandshake(using:other,maximumWriteLength:64,firstSerial:7))
        XCTAssertThrowsError(try retargeted.verify(using:other)) // Metadata relabeling cannot move the encrypted root to another private key.
        XCTAssertEqual(store.creations,1)
    }
    func testOnlyTheSameRetainedWrappingKeyCanOpenSyntheticGrantMaterial() throws {
        let store = MemoryStorage()
        let own = try IngeekTargetDeviceIdentity.loadOrCreate(backend:.recoveredAndroidSoftwareClassic,storage:store)
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(XCTUnwrap(store.key)))
        let transport = Data(repeating:0x42,count:32)
        let rawKey = Data(repeating:0x17,count:16)
        var error: Unmanaged<CFError>?
        let encryptedTransport = try XCTUnwrap(SecKeyCreateEncryptedData(publicKey,.rsaEncryptionOAEPSHA1,transport as CFData,&error)) as Data
        let metadata = Data([0x30,0x05,0x02,0x01,0x03,0x30,0x00])
        let nonce = Data(repeating:5,count:12)
        let sealed = try AES.GCM.seal(rawKey,using:SymmetricKey(data:transport),nonce:AES.GCM.Nonce(data:nonce),authenticating:metadata)
        let carrier = der(0x30,Data([0x02,0x01,0])+der(0x04,encryptedTransport)+der(0x04,nonce)+metadata+der(0x04,sealed.ciphertext)+der(0x04,sealed.tag))
        let envelope = try IngeekWrappedKeyEnvelope(der:carrier)
        XCTAssertEqual(try own.unwrapTargetBoundMaterial(envelope,profile:.sha1MGF1SHA1),rawKey)
        let loaded = try IngeekTargetDeviceIdentity.loadOrCreate(backend:.recoveredAndroidSoftwareClassic,storage:store)
        XCTAssertEqual(try loaded.unwrapTargetBoundMaterial(envelope,profile:.sha1MGF1SHA1),rawKey)
        let other = try IngeekTargetDeviceIdentity.loadOrCreate(backend:.recoveredAndroidSoftwareClassic,storage:MemoryStorage())
        XCTAssertThrowsError(try other.unwrapTargetBoundMaterial(envelope,profile:.sha1MGF1SHA1))
    }
}
