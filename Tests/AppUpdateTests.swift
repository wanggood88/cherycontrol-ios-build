import CryptoKit
import Foundation
import XCTest
@testable import CheryCore

private final class UpdateHTTPStub: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var payload = Data()
    private static var status = 200
    private static var requests: [URLRequest] = []
    static func prepare(_ data: Data, status: Int = 200) -> URLSessionConfiguration {
        lock.withLock { payload = data; self.status = status; requests = [] }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UpdateHTTPStub.self]
        configuration.httpAdditionalHeaders = ["Authorization": "test-only-publish-marker", "Cookie": "test=1"]
        return configuration
    }
    static var recorded: [URLRequest] { lock.withLock { requests } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let (data, status) = Self.lock.withLock { Self.requests.append(request); return (Self.payload, Self.status) }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Length": String(data.count), "Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class AppUpdateTests: XCTestCase {
    private let digest = String(repeating: "a", count: 64)
    private func fixture(_ change: (inout [String: Any], inout [String: Any]) -> Void = { _, _ in }) throws -> Data {
        var release: [String: Any] = ["id": 11, "project_id": 10, "version": "0.5.0", "build_number": 8, "channel": "stable", "status": "published", "notes": "更新说明"]
        var artifact: [String: Any] = ["id": 12, "release_id": 11, "filename": "CheryControl-0.5.0-unsigned.ipa", "platform": "ios", "arch": "arm64", "package_type": "archive", "sha256": digest, "size": 1234, "download_url": "/api/download/12", "component": "main", "asset_key": "main"]
        change(&release, &artifact)
        return try JSONSerialization.data(withJSONObject: ["code": 200, "data": ["update_available": true, "release": release, "artifact": artifact]])
    }
    func testQueryPinsProjectPlatformAndComponentWithoutCredentials() {
        let url = AppUpdateProtocol.checkURL(currentBuild: 7)
        XCTAssertEqual(url.host, "deploy.wfsever.cn")
        XCTAssertEqual(url.path, "/api/update/cherry-car")
        let query = Dictionary(uniqueKeysWithValues: URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value!) })
        XCTAssertEqual(query, ["build": "7", "platform": "ios", "arch": "arm64", "package_type": "archive", "channel": "stable", "component": "main", "asset_key": "main"])
        XCTAssertNil(url.user); XCTAssertNil(url.password)
    }
    func testNoUpdateAndNewBuildUseRealEnvelope() throws {
        let empty = Data(#"{"code":200,"data":{"update_available":false,"release":null,"artifact":null},"msg":""}"#.utf8)
        XCTAssertEqual(try AppUpdateProtocol.decode(empty, currentBuild: 7), .upToDate)
        guard case .available(let offer) = try AppUpdateProtocol.decode(fixture(), currentBuild: 7) else { return XCTFail() }
        XCTAssertEqual(offer.release.projectID, "10")
        XCTAssertEqual(offer.validatedDownloadURL.absoluteString, "https://deploy.wfsever.cn/api/download/12")
        XCTAssertEqual(try AppUpdateProtocol.decode(fixture(), currentBuild: 8), .upToDate)
        XCTAssertEqual(try AppUpdateProtocol.decode(fixture(), currentBuild: 9), .upToDate)
    }
    func testWrongProjectDraftChannelPlatformAndComponentAreRejected() throws {
        for (key, value) in [("project_id", 1 as Any), ("status", "draft"), ("channel", "beta")] {
            XCTAssertThrowsError(try AppUpdateProtocol.decode(fixture { release, _ in release[key] = value }, currentBuild: 7))
        }
        for (key, value) in [("platform", "windows"), ("arch", "x64"), ("package_type", "portable"), ("component", "backend"), ("asset_key", "other"), ("release_id", 999 as Any)] {
            XCTAssertThrowsError(try AppUpdateProtocol.decode(fixture { _, artifact in artifact[key] = value }, currentBuild: 7))
        }
    }
    func testIntegrityMetadataAndDownloadURLAreValidatedBeforeUse() throws {
        for (key, value) in [("sha256", "bad" as Any), ("size", 0), ("filename", "../tool.ipa"), ("filename", "tool.exe"), ("download_url", "https://example.invalid/api/download/12"), ("download_url", "/api/download/99"), ("download_url", "https://deploy.wfsever.cn/api/download/12?token=fixture")] {
            XCTAssertThrowsError(try AppUpdateProtocol.decode(fixture { _, artifact in artifact[key] = value }, currentBuild: 7))
        }
        guard case .available(let offer) = try AppUpdateProtocol.decode(fixture { _, a in a.removeValue(forKey: "download_url") }, currentBuild: 7) else { return XCTFail() }
        XCTAssertEqual(offer.validatedDownloadURL.path, "/api/download/12")
    }
    func testIncompleteResponsesNeverBecomeNoUpdate() {
        for body in [#"{"code":200,"data":{"update_available":false}}"#, #"{"code":200,"data":{"update_available":true,"release":null,"artifact":null}}"#, #"{"code":500,"data":null}"#] {
            XCTAssertThrowsError(try AppUpdateProtocol.decode(Data(body.utf8), currentBuild: 7))
        }
    }
    func testDownloadedFileSizeAndSHA256MustMatch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("test.ipa"), data = Data("synthetic ipa fixture".utf8)
        try data.write(to: file)
        let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        XCTAssertNoThrow(try AppUpdateFileVerifier.verify(file: file, expectedBytes: Int64(data.count), expectedSHA256: sha))
        XCTAssertThrowsError(try AppUpdateFileVerifier.verify(file: file, expectedBytes: Int64(data.count), expectedSHA256: digest))
        XCTAssertThrowsError(try AppUpdateFileVerifier.verify(file: file, expectedBytes: Int64(data.count + 1), expectedSHA256: sha))
    }
    func testMetadataTransportSendsNoAuthorizationOrCookies() async throws {
        let data = Data(#"{"code":200,"data":{"update_available":false,"release":null,"artifact":null}}"#.utf8)
        let configuration = UpdateHTTPStub.prepare(data)
        let transfer = AppUpdateTransfer(mode: .metadata, configuration: configuration)
        guard case .data(let returned) = try await transfer.run(url: AppUpdateProtocol.checkURL(currentBuild: 7)) else { return XCTFail() }
        XCTAssertEqual(returned, data)
        let request = try XCTUnwrap(UpdateHTTPStub.recorded.first)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
        XCTAssertNil(request.httpBody)
    }
    func testMetadataTransferRejectsHTTPFailure() async throws {
        let configuration = UpdateHTTPStub.prepare(Data("not authorized".utf8), status: 401)
        do {
            _ = try await AppUpdateTransfer(mode: .metadata, configuration: configuration).run(url: AppUpdateProtocol.checkURL(currentBuild: 7))
            XCTFail()
        } catch AppUpdateTransferError.http(let code) { XCTAssertEqual(code, 401) }
    }
}
