import XCTest
import Foundation
import CheryVehicleSDK
@testable import CheryCore

private final class MiniCredentials: VehicleCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: Session
    private var fails = true
    init() { var s = Session(); s.auth_channel = "mini_program"; s.phone = "00000000000"; s.app = ["accessToken": .string("previous")]; value = s }
    func allowWrites() { lock.lock(); defer { lock.unlock() }; fails = false }
    func loadSession() throws -> Session? { lock.lock(); defer { lock.unlock() }; return value }
    func saveSession(_ s: Session) throws { lock.lock(); defer { lock.unlock() }; if fails { throw CocoaError(.fileWriteUnknown) }; value = s }
    func clearSession() throws {}
    func loadTicket() throws -> CommandTicket? { nil }
    func saveTicket(_ ticket: CommandTicket) throws {}
    func clearTicket() throws {}
}
private actor MiniLoginHTTP: HTTPTransport {
    var tokens: [String] = []
    func request(method: String, url: URL, headers: [String:String], body: String?, timeout: TimeInterval) async throws -> HTTPResponse {
        if url.path.hasSuffix("mobile-code-login") { return .init(status: 200, body: "{\"status\":200,\"data\":{\"accessToken\":\"replacement\",\"refreshToken\":\"synthetic\",\"source\":21}}") }
        tokens.append(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "access_token" })?.value ?? "")
        return .init(status: 200, body: "{\"status\":200,\"data\":[]}")
    }
    func usedTokens() -> [String] { tokens }
}
final class MiniProgramLoginTests: XCTestCase {
    func testFailedDurableSaveRestoresPreviousAccountInMemoryAndStorage() async throws {
        let store = MiniCredentials(), http = MiniLoginHTTP()
        let service = try VehicleService(config: .bundled(), transport: http, store: store, loginChannel: .miniProgram)
        let restored = try await service.restore(); XCTAssertTrue(restored)
        do { try await service.loginSMS(phone: "00000000000", code: "001234"); XCTFail() } catch is CocoaError {}
        XCTAssertEqual(try store.loadSession()?.app["accessToken"]?.text, "previous")
        store.allowWrites(); _ = try await service.vehicles()
        let tokens = await http.usedTokens(); XCTAssertEqual(tokens, ["previous"])
    }
}
