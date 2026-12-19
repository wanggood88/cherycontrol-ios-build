#if canImport(ObjectiveC)
import Foundation
import ObjectiveC
import XCTest
@testable import CheryBLEKeySDK

@objc(IngeekDigitalKeyKit)
private class PairingFakeDigitalKit: NSObject {
    private weak var storedDelegate: AnyObject?
    var setterCalls = 0
    var acceptsDelegate = true
    @objc dynamic var delegate: AnyObject? {
        get { storedDelegate }
        set {
            setterCalls += 1
            if acceptsDelegate { storedDelegate = newValue }
        }
    }
}

private final class PairingRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [IngeekVendorPairingObserver.Event] = []
    func receive(_ event: IngeekVendorPairingObserver.Event) { lock.withLock { storage.append(event) } }
    var events: [IngeekVendorPairingObserver.Event] { lock.withLock { storage } }
}

private final class PriorPairingDelegate: NSObject {
    var calls: [(String, [AnyObject?])] = []
    @objc(didReceivePairCode:vin:pairCode:)
    func code(_ sender: AnyObject?, vin: AnyObject?, pairCode: AnyObject?) {
        calls.append(("code", [sender, vin, pairCode]))
    }
    @objc(didConnectToVehicle:vin:)
    func connected(_ sender: AnyObject?, vin: AnyObject?) { calls.append(("connected", [sender, vin])) }
    @objc(didFailToConnectToVehicleWithError:vin:error:)
    func failed(_ sender: AnyObject?, vin: AnyObject?, error: AnyObject?) { calls.append(("failed", [sender, vin, error])) }
    @objc(didDisconnectVehicleWithError:vin:error:)
    func disconnected(_ sender: AnyObject?, vin: AnyObject?, error: AnyObject?) { calls.append(("disconnected", [sender, vin, error])) }
    @objc(didFinishPairing:)
    func paired(_ vin: AnyObject?) { calls.append(("paired", [vin])) }
    @objc(optionalSDKCallback:)
    func optionalSDKCallback(_ value: AnyObject?) { calls.append(("optional", [value])) }
}

final class IngeekVendorPairingObserverTests: XCTestCase {
    private let vin = "LVVTEST0000000001"

    private func method(_ selector: String) throws -> Method {
        try XCTUnwrap(class_getInstanceMethod(IngeekPairingDelegateProxy.self, NSSelectorFromString(selector)))
    }
    private func send3(_ selector: String, proxy: NSObject, _ a: AnyObject?, _ b: AnyObject?, _ c: AnyObject?) throws {
        typealias Function = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?, AnyObject?) -> Void
        let implementation = unsafeBitCast(method_getImplementation(try method(selector)), to: Function.self)
        implementation(proxy, NSSelectorFromString(selector), a, b, c)
    }

    func testPublicSelectorsUseTheObservedObjectABI() throws {
        for (selector, encoding, count): (String, String, UInt32) in [
            ("didReceivePairCode:vin:pairCode:", "v40@0:8@16@24@32", 5),
            ("didConnectToVehicle:vin:", "v32@0:8@16@24", 4),
            ("didFailToConnectToVehicleWithError:vin:error:", "v40@0:8@16@24@32", 5),
            ("didDisconnectVehicleWithError:vin:error:", "v40@0:8@16@24@32", 5),
            ("didFinishPairing:", "v24@0:8@16", 3)
        ] {
            let method = try method(selector)
            XCTAssertEqual(String(cString: try XCTUnwrap(method_getTypeEncoding(method))), encoding)
            XCTAssertEqual(method_getNumberOfArguments(method), count)
        }
    }

    func testIMPEventsCopyTextAndForwardTheOriginalArguments() throws {
        let recorder = PairingRecorder()
        let previous = PriorPairingDelegate()
        let proxy = IngeekPairingDelegateProxy(previous: previous) { recorder.receive($0) }
        let sender = NSObject()
        let vin = NSMutableString(string: self.vin)
        let code = NSMutableString(string: "001234")
        try send3("didReceivePairCode:vin:pairCode:", proxy: proxy, sender, vin, code)
        code.setString("654321")
        vin.setString("LVVTEST0000000002")
        XCTAssertEqual(recorder.events, [.code(vin: self.vin, value: "001234")])
        XCTAssertTrue(previous.calls[0].1[0] === sender)
        XCTAssertTrue(previous.calls[0].1[1] === vin)
        XCTAssertTrue(previous.calls[0].1[2] === code)
        try send3("didReceivePairCode:vin:pairCode:", proxy: proxy, sender, self.vin as NSString, NSNumber(value: 123456))
        XCTAssertEqual(recorder.events.last, .code(vin: self.vin, value: "123456"))
        // Unknown object classes are not converted through potentially sensitive descriptions.
        try send3("didReceivePairCode:vin:pairCode:", proxy: proxy, sender, self.vin as NSString, NSObject())
        XCTAssertEqual(recorder.events.count, 2)
        XCTAssertEqual(previous.calls.count, 3)
    }

    func testConnectionAndPairingEventsKeepVINAndForwardOriginalObjects() throws {
        let recorder = PairingRecorder()
        let previous = PriorPairingDelegate()
        let proxy = IngeekPairingDelegateProxy(previous: previous) { recorder.receive($0) }
        let sender = NSObject(), vin = self.vin as NSString
        let error = NSError(domain: "PairingFixture", code: 1032)
        typealias Function2 = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?) -> Void
        let connected = unsafeBitCast(method_getImplementation(try method("didConnectToVehicle:vin:")), to: Function2.self)
        connected(proxy, NSSelectorFromString("didConnectToVehicle:vin:"), sender, vin)
        try send3("didFailToConnectToVehicleWithError:vin:error:", proxy: proxy, sender, vin, error)
        try send3("didDisconnectVehicleWithError:vin:error:", proxy: proxy, sender, vin, error)
        typealias Function1 = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
        let paired = unsafeBitCast(method_getImplementation(try method("didFinishPairing:")), to: Function1.self)
        paired(proxy, NSSelectorFromString("didFinishPairing:"), vin)
        XCTAssertEqual(recorder.events, [.connected(vin: self.vin), .failed(vin: self.vin), .disconnected(vin: self.vin), .paired(vin: self.vin)])
        XCTAssertEqual(previous.calls.map(\.0), ["connected", "failed", "disconnected", "paired"])
        XCTAssertTrue(previous.calls[1].1[2] === error)
        XCTAssertTrue(previous.calls[3].1[0] === vin)
    }

    func testUnknownOptionalSelectorsKeepTheOriginalForwardingTarget() {
        let original = PriorPairingDelegate()
        let proxy = IngeekPairingDelegateProxy(previous: original) { _ in }
        let selector = NSSelectorFromString("optionalSDKCallback:")
        XCTAssertTrue(proxy.responds(to: selector))
        XCTAssertTrue((proxy.forwardingTarget(for: selector) as AnyObject?) === original)
        XCTAssertFalse(proxy.responds(to: NSSelectorFromString("missingSDKCallback:")))
    }

    @MainActor func testObserverOwnsWeakSDKDelegateAndDetachRestoresNil() async throws {
        let kit = PairingFakeDigitalKit()
        let observer = IngeekVendorPairingObserver { _ in }
        weak var heldProxy: NSObject?
        try observer.attach(to: kit)
        heldProxy = kit.delegate as? NSObject
        XCTAssertNotNil(heldProxy)
        XCTAssertTrue(observer.isAttached)
        observer.detach()
        XCTAssertNil(kit.delegate)
        XCTAssertFalse(observer.isAttached)
        observer.detach() // Repeated detach is harmless.
    }

    @MainActor func testAttachIsIdempotentAndPriorDelegateIsWeaklyHeld() async throws {
        let kit = PairingFakeDigitalKit()
        var original: PriorPairingDelegate? = PriorPairingDelegate()
        weak var weakOriginal = original
        kit.delegate = original
        let observer = IngeekVendorPairingObserver { _ in }
        try observer.attach(to: kit)
        let calls = kit.setterCalls
        try observer.attach(to: kit)
        XCTAssertEqual(kit.setterCalls, calls)
        original = nil
        XCTAssertNil(weakOriginal)
        observer.detach()
        XCTAssertNil(kit.delegate)
    }

    @MainActor func testMultipleOwnersDetachInAnyOrderWithoutRevivingInactiveDelegates() async throws {
        let orders = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
        for order in orders {
            let kit = PairingFakeDigitalKit(), original = PriorPairingDelegate()
            kit.delegate = original
            let recorders = (0..<3).map { _ in PairingRecorder() }
            let observers = recorders.map { recorder in IngeekVendorPairingObserver { recorder.receive($0) } }
            for observer in observers { try observer.attach(to: kit) }
            // A lower active observer is already attached, even beneath newer observers.
            let setterCalls = kit.setterCalls
            try observers[0].attach(to: kit)
            XCTAssertEqual(kit.setterCalls, setterCalls)
            var active = Set(0..<3)
            for index in order {
                observers[index].detach()
                active.remove(index)
                let oldCounts = recorders.map { $0.events.count }
                if let installed = kit.delegate as? IngeekPairingDelegateProxy {
                    installed.didFinishPairing(vin as NSString)
                    for i in 0..<3 { XCTAssertEqual(recorders[i].events.count - oldCounts[i], active.contains(i) ? 1 : 0) }
                }
            }
            XCTAssertTrue(kit.delegate === original, "detach order \(order)")
        }
    }

    @MainActor func testExternalDelegateReplacementIsNeverOverwritten() async throws {
        let kit = PairingFakeDigitalKit(), original = PriorPairingDelegate(), replacement = PriorPairingDelegate()
        kit.delegate = original
        let observer = IngeekVendorPairingObserver { _ in }
        try observer.attach(to: kit)
        kit.delegate = replacement
        XCTAssertFalse(observer.isAttached)
        XCTAssertThrowsError(try observer.attach(to: kit)) { XCTAssertEqual($0 as? IngeekVendorPairingObserver.Failure, .delegateReplaced) }
        observer.detach()
        XCTAssertTrue(kit.delegate === replacement)
        try observer.attach(to: kit)
        observer.detach()
        XCTAssertTrue(kit.delegate === replacement)
    }

    @MainActor func testChangingKitsRestoresTheOldKit() async throws {
        let first = PairingFakeDigitalKit(), second = PairingFakeDigitalKit(), original = PriorPairingDelegate()
        first.delegate = original
        let observer = IngeekVendorPairingObserver { _ in }
        try observer.attach(to: first)
        try observer.attach(to: second)
        XCTAssertTrue(first.delegate === original)
        XCTAssertNotNil(second.delegate)
        observer.detach()
        XCTAssertNil(second.delegate)
    }

    @MainActor func testMissingSDKOrWrongRuntimeTargetDoesNotLoadAnything() async throws {
        let observer = IngeekVendorPairingObserver { _ in }
        XCTAssertThrowsError(try observer.attach(to: NSObject())) { XCTAssertEqual($0 as? IngeekVendorPairingObserver.Failure, .unsupportedTarget) }
        XCTAssertFalse(observer.isAttached)
        let kit = PairingFakeDigitalKit()
        kit.acceptsDelegate = false
        XCTAssertThrowsError(try observer.attach(to: kit)) { XCTAssertEqual($0 as? IngeekVendorPairingObserver.Failure, .delegateRegistrationFailed) }
        XCTAssertFalse(observer.isAttached)
        XCTAssertNil(kit.delegate)
    }

    @MainActor func testGetterABIIsCheckedBeforeCallingIt() async throws {
        let badName = "PairingSDKWithInvalidGetterABI"
        let subclass: AnyClass
        if let existing = NSClassFromString(badName) { subclass = existing }
        else {
            subclass = try XCTUnwrap(objc_allocateClassPair(PairingFakeDigitalKit.self, badName, 0))
            let block: @convention(block) (AnyObject) -> Int64 = { _ in 0 }
            class_addMethod(subclass, NSSelectorFromString("delegate"), imp_implementationWithBlock(block), "q16@0:8")
            objc_registerClassPair(subclass)
        }
        let kit = PairingFakeDigitalKit()
        let priorClass: AnyClass = try XCTUnwrap(object_getClass(kit))
        object_setClass(kit, subclass)
        defer { object_setClass(kit, priorClass) }
        let observer = IngeekVendorPairingObserver { _ in }
        XCTAssertThrowsError(try observer.attach(to: kit)) { XCTAssertEqual($0 as? IngeekVendorPairingObserver.Failure, .incompatibleDelegateAPI) }
        XCTAssertEqual(kit.setterCalls, 0)
    }

    @MainActor func testNonNSObjectPreviousDelegateIsRejectedWithoutChangingIt() async throws {
        let kit = PairingFakeDigitalKit()
        let foreign = try XCTUnwrap(class_createInstance(NSProxy.self, 0)) as AnyObject
        kit.delegate = foreign
        let calls = kit.setterCalls
        let observer = IngeekVendorPairingObserver { _ in }
        XCTAssertThrowsError(try observer.attach(to: kit)) {
            XCTAssertEqual($0 as? IngeekVendorPairingObserver.Failure, .unsupportedPreviousDelegate)
        }
        XCTAssertEqual(kit.setterCalls, calls)
        XCTAssertTrue(kit.delegate === foreign)
        XCTAssertFalse(observer.isAttached)
        kit.delegate = nil
    }

    @MainActor func testOwnerDeinitCannotBeRestoredByALaterOwner() async throws {
        let kit = PairingFakeDigitalKit(), original = PriorPairingDelegate()
        kit.delegate = original
        var first: IngeekVendorPairingObserver? = IngeekVendorPairingObserver { _ in XCTFail("Inactive observer received an event") }
        let second = IngeekVendorPairingObserver { _ in }
        try first?.attach(to: kit)
        try second.attach(to: kit)
        first = nil
        await Task.yield()
        (kit.delegate as? IngeekPairingDelegateProxy)?.didFinishPairing(vin as NSString)
        second.detach()
        XCTAssertTrue(kit.delegate === original)
    }

    @MainActor func testCallbackQueueIsNotAssumedToBeMain() async throws {
        let kit = PairingFakeDigitalKit(), recorder = PairingRecorder()
        let observer = IngeekVendorPairingObserver { recorder.receive($0) }
        try observer.attach(to: kit)
        let installed = try XCTUnwrap(kit.delegate as? IngeekPairingDelegateProxy)
        await Task.detached { installed.didFinishPairing("LVVTEST0000000001" as NSString) }.value
        XCTAssertEqual(recorder.events, [.paired(vin: vin)])
        observer.detach()
    }

    func testDefaultEventDescriptionsDoNotExposeVINOrPasskey() {
        let event = IngeekVendorPairingObserver.Event.code(vin: vin, value: "001234")
        XCTAssertFalse(String(describing: event).contains(vin))
        XCTAssertFalse(String(reflecting: event).contains("001234"))
        XCTAssertTrue(String(describing: event).contains("code"))
    }
}
#endif
