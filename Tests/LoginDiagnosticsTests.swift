import CheryVehicleSDK
import XCTest
@testable import CheryCore

private struct LoginResponse: HTTPTransport {
    let status: Int
    let body: String
    func request(method: String, url: URL, headers: [String: String], body: String?, timeout: TimeInterval) async throws -> HTTPResponse {
        HTTPResponse(status: status, body: self.body)
    }
}
final class LoginDiagnosticsTests: XCTestCase {
    func testBusiness5001PreservesStageAndReason() async throws {
        let transport = PasswordLoginDiagnosticsTransport(base: LoginResponse(status: 200, body: #"{"status":5001,"message":"账号或密码错误"}"#))
        do {
            _ = try await transport.request(method: "POST", url: URL(string: "https://example.invalid/api/v1/uaa/mobile/token/secret/app")!, headers: [:], body: nil, timeout: 20)
            XCTFail()
        } catch let failure as PasswordLoginFailure {
            XCTAssertEqual(failure.stage, .password)
            XCTAssertEqual(failure.businessCode, "5001")
            XCTAssertEqual(failure.serverMessage, "账号或密码错误")
            XCTAssertTrue(failure.localizedDescription.contains("HTTP 200"))
        }
    }
    func testHTTP400DistinguishesEncryptionStage() async throws {
        let transport = PasswordLoginDiagnosticsTransport(base: LoginResponse(status: 400, body: #"{"status":400,"msg":"请求参数校验失败"}"#))
        do {
            _ = try await transport.request(method: "POST", url: URL(string: "https://example.invalid/api/v1/common/secret")!, headers: [:], body: nil, timeout: 20)
            XCTFail()
        } catch let failure as PasswordLoginFailure {
            XCTAssertEqual(failure.stage, .encryption)
            XCTAssertEqual(failure.httpStatus, 400)
            XCTAssertEqual(failure.serverMessage, "请求参数校验失败")
        }
    }
    func testCredentialRedactionAndNonLoginResponsesAreUnchanged() async throws {
        let failure = PasswordLoginFailure(stage: .password, httpStatus: 200, businessCode: "5001", serverMessage: "phone 13800000000 password=secret token=synthetic-value invalid my-secret")
            .redacting(phone: "13800000000", password: "my-secret")
        XCTAssertFalse(failure.serverMessage.contains("13800000000"))
        XCTAssertFalse(failure.serverMessage.contains("my-secret"))
        XCTAssertFalse(failure.serverMessage.contains("password=secret"))
        XCTAssertFalse(failure.serverMessage.contains("synthetic-value"))
        let transport = PasswordLoginDiagnosticsTransport(base: LoginResponse(status: 200, body: #"{"code":"A00079"}"#))
        let response = try await transport.request(method: "POST", url: URL(string: "https://example.invalid/asc/v1/vc/lockControl")!, headers: [:], body: nil, timeout: 20)
        XCTAssertEqual(response.body, #"{"code":"A00079"}"#)
    }
}
