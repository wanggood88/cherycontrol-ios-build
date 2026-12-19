import XCTest
import Foundation
import CheryVehicleSDK
@testable import CheryCore

private final class SliderEmptyStore: VehicleCredentialStore, @unchecked Sendable {
    func loadSession() throws -> Session? { nil }
    func saveSession(_ value: Session) throws { XCTFail("SMS must not persist a login session") }
    func clearSession() throws {}
    func loadTicket() throws -> CommandTicket? { nil }
    func saveTicket(_ value: CommandTicket) throws { XCTFail("SMS must not create vehicle commands") }
    func clearTicket() throws {}
}
private actor SliderSMSHTTP: HTTPTransport {
    let timesOut: Bool
    var records: [(URL, String?)] = []
    init(timesOut: Bool = false) { self.timesOut = timesOut }
    func request(method: String, url: URL, headers: [String:String], body: String?, timeout: TimeInterval) async throws -> HTTPResponse {
        records.append((url, body))
        if timesOut { throw URLError(.timedOut) }
        return HTTPResponse(status: 200, body: "{\"status\":200,\"data\":{\"accepted\":true}}")
    }
    func requests() -> [(URL, String?)] { records }
}
final class SliderLoginIntegrationTests: XCTestCase {
    let phone = "00000000000"
    func verified() throws -> SliderSession {
        let session = try SliderSession(phone: phone)
        try session.acceptMessage("{\"method\":\"sliderCaptcha\",\"data\":{\"platform\":4,\"ticket\":\"synthetic-ticket\",\"randstr\":\"synthetic-rand\",\"extra\":{\"keep\":true}}}", sourceURL: URL(string: SliderSession.pageURL)!)
        return session
    }
    func testChallengeBoundToPhoneProviderChannelAndPresentation() throws {
        let request = try CherySliderRequest(phone: phone, miniProgram: false)
        XCTAssertTrue(request.matches(id: request.id, phone: phone, miniProgram: false, provider: .chery))
        XCTAssertFalse(request.matches(id: UUID(), phone: phone, miniProgram: false, provider: .chery))
        XCTAssertFalse(request.matches(id: request.id, phone: "00000000001", miniProgram: false, provider: .chery))
        XCTAssertFalse(request.matches(id: request.id, phone: phone, miniProgram: true, provider: .chery))
        XCTAssertFalse(request.matches(id: request.id, phone: phone, miniProgram: false, provider: .qq))
        XCTAssertFalse(try request.session.descriptor().compact().contains(phone))
        request.session.cancel()
        XCTAssertEqual(request.session.status, "cancelled")
    }
    func testVerifiedProofSentOnceWithUnknownFieldsAndNoLoginPersistence() async throws {
        let http = SliderSMSHTTP(), session = try verified()
        let service = try VehicleService(config: .bundled(), transport: http, store: SliderEmptyStore(), loginChannel: .miniProgram)
        _ = try await service.sendSMSCode(phone: phone, slider: session)
        XCTAssertEqual(session.status, "consumed")
        do { _ = try await service.sendSMSCode(phone: phone, slider: session); XCTFail("Must not replay") } catch {}
        let records = await http.requests()
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records.first?.0.path, "/api/v1/common/mobile/sms")
        let body = try JSON.parse(try XCTUnwrap(records.first?.1))
        XCTAssertEqual(body["slideVerifyParam"]["platform"], .number(4))
        XCTAssertEqual(body["slideVerifyParam"]["scene"], .string("nc_register_h5"))
        XCTAssertEqual(body["slideVerifyParam"]["extra"]["keep"], .bool(true))
        XCTAssertEqual(body["template"], .string("ASYNC_VERIFICATION_CODE"))
    }
    func testCancelPendingAndWrongPhoneNeverSendSMS() async throws {
        let http = SliderSMSHTTP()
        let service = try VehicleService(config: .bundled(), transport: http, store: SliderEmptyStore(), loginChannel: .miniProgram)
        let pending = try SliderSession(phone: phone)
        do { _ = try await service.sendSMSCode(phone: phone, slider: pending); XCTFail() } catch {}
        pending.cancel()
        do { _ = try await service.sendSMSCode(phone: phone, slider: pending); XCTFail() } catch {}
        let valid = try verified()
        do { _ = try await service.sendSMSCode(phone: "00000000001", slider: valid); XCTFail() } catch {}
        XCTAssertEqual(valid.status, "verified")
        let records = await http.requests(); XCTAssertTrue(records.isEmpty)
    }
    func testTimeoutConsumesProofWithoutRetry() async throws {
        let http = SliderSMSHTTP(timesOut: true), session = try verified()
        let service = try VehicleService(config: .bundled(), transport: http, store: SliderEmptyStore(), loginChannel: .miniProgram)
        do { _ = try await service.sendSMSCode(phone: phone, slider: session); XCTFail() } catch {}
        XCTAssertEqual(session.status, "consumed")
        do { _ = try await service.sendSMSCode(phone: phone, slider: session); XCTFail() } catch {}
        let records = await http.requests(); XCTAssertEqual(records.count, 1)
    }
    func testQQServiceDoesNotConsumeCheryChallenge() async throws {
        let http = SliderSMSHTTP(), session = try verified()
        let service = try VehicleService(config: .bundled(), transport: http, store: SliderEmptyStore(), qqMode: true)
        do { _ = try await service.sendSMSCode(phone: phone, slider: session); XCTFail() } catch {}
        XCTAssertEqual(session.status, "verified")
        let records = await http.requests(); XCTAssertTrue(records.isEmpty)
    }
}
