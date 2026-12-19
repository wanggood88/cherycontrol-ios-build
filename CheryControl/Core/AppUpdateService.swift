import Foundation
import Combine
import CryptoKit

enum AppUpdateState: Equatable {
    case idle
    case checking
    case upToDate
    case available(AppUpdateOffer)
    case downloading(AppUpdateOffer, receivedBytes: Int64)
    case verifying(AppUpdateOffer)
    case verified(AppUpdateOffer, fileURL: URL)
    case cancelled(AppUpdateOffer?)
    case failed(String, AppUpdateOffer?)

    var offer: AppUpdateOffer? {
        switch self {
        case .available(let offer), .downloading(let offer, _), .verifying(let offer), .verified(let offer, _):
            return offer
        case .cancelled(let offer), .failed(_, let offer): return offer
        default: return nil
        }
    }

    var isBusy: Bool {
        switch self {
        case .checking, .downloading, .verifying: return true
        default: return false
        }
    }
}

/// Uses the public project update API without account credentials or publishing tokens.
@MainActor
final class AppUpdateService: ObservableObject {
    @Published private(set) var state: AppUpdateState = .idle
    let currentVersion: String
    let currentBuild: Int
    let isDemo: Bool

    private var didAutomaticallyCheck = false
    private var operationID: UUID?
    private var operationTask: Task<Void, Never>?
    private var verifiedDirectory: URL?
    private var sharingDirectory: URL?
    private var pageIsVisible = true

    init(currentVersion: String? = nil, currentBuild: Int? = nil,
         isDemo: Bool = ProcessInfo.processInfo.arguments.contains("--demo-update-available")) {
        self.currentVersion = currentVersion ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "未知"
        self.currentBuild = currentBuild ?? Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
        #if DEBUG
        self.isDemo = isDemo
        #else
        self.isDemo = false
        #endif
    }

    deinit {
        operationTask?.cancel()
        if let verifiedDirectory { try? FileManager.default.removeItem(at: verifiedDirectory) }
        if let sharingDirectory { try? FileManager.default.removeItem(at: sharingDirectory) }
    }

    /// One quiet metadata check per process; downloads always require an explicit button tap.
    func checkAutomatically() {
        guard !didAutomaticallyCheck, !state.isBusy else { return }
        didAutomaticallyCheck = true
        check()
    }

    func check() {
        guard !isDemo else { state = .available(Self.demoOffer); return }
        cancelOperation()
        discardVerifiedFile()
        guard currentBuild > 0 else { state = .failed("无法识别当前构建号，请使用正式安装包。", nil); return }
        let token = UUID()
        operationID = token
        state = .checking
        operationTask = Task { [weak self] in
            do {
                guard let self else { return }
                let data = try await AppUpdateTransfer.metadata(from: AppUpdateProtocol.checkURL(currentBuild: self.currentBuild))
                try Task.checkCancellation()
                let result = try AppUpdateProtocol.decode(data, currentBuild: self.currentBuild)
                guard self.operationID == token else { return }
                self.operationID = nil; self.operationTask = nil
                switch result {
                case .upToDate: self.state = .upToDate
                case .available(let offer): self.state = .available(offer)
                }
            } catch {
                guard let self, self.operationID == token else { return }
                self.operationID = nil; self.operationTask = nil
                self.state = error is CancellationError ? .cancelled(nil) : .failed(Self.message(for: error), nil)
            }
        }
    }

    func download() {
        guard !isDemo, !state.isBusy, let offer = state.offer else { return }
        cancelOperation()
        discardVerifiedFile()
        let token = UUID()
        operationID = token
        state = .downloading(offer, receivedBytes: 0)
        operationTask = Task { [weak self] in
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("CheryControlUpdates", isDirectory: true)
                .appendingPathComponent(token.uuidString, isDirectory: true)
            var retainFile = false
            defer { if !retainFile { try? FileManager.default.removeItem(at: directory) } }
            do {
                guard let self else { return }
                // Revalidate immediately before a request, even though the decoded offer already passed validation.
                let validated = try AppUpdateProtocol.validate(release: offer.release, artifact: offer.artifact,
                                                               currentBuild: self.currentBuild)
                let url = validated.validatedDownloadURL
                guard offer.artifact.size > 0, offer.artifact.size <= AppUpdateProtocol.maximumArtifactBytes else {
                    throw AppUpdateTransferError.archiveTooLarge
                }
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appendingPathComponent("CheryControl-\(offer.release.buildNumber).ipa")
                try await AppUpdateTransfer.archive(from: url, expectedBytes: offer.artifact.size, destination: file) { [weak self] received in
                    Task { @MainActor [weak self] in
                        guard let self, self.operationID == token,
                              case .downloading = self.state else { return }
                        self.state = .downloading(offer, receivedBytes: received)
                    }
                }
                try Task.checkCancellation()
                guard self.operationID == token else { return }
                self.state = .verifying(offer)
                let verifier = Task.detached(priority: .utility) {
                    try AppUpdateFileVerifier.verify(file: file, expectedBytes: offer.artifact.size,
                                                     expectedSHA256: offer.artifact.sha256)
                }
                try await withTaskCancellationHandler(operation: { try await verifier.value }, onCancel: { verifier.cancel() })
                try Task.checkCancellation()
                guard self.operationID == token else { return }
                self.verifiedDirectory = directory
                retainFile = true
                self.operationID = nil; self.operationTask = nil
                self.state = .verified(offer, fileURL: file)
            } catch {
                guard let self, self.operationID == token else { return }
                self.operationID = nil; self.operationTask = nil
                self.state = error is CancellationError ? .cancelled(offer) : .failed(Self.message(for: error), offer)
            }
        }
    }

    /// Cancels only active work. A verified package stays available while the system shares it.
    func cancel() {
        let offer = state.offer
        let wasBusy = state.isBusy
        cancelOperation()
        if wasBusy { state = .cancelled(offer) }
    }

    func appeared() { pageIsVisible = true }

    func disappeared() {
        pageIsVisible = false
        cancel()
        if sharingDirectory == nil { discardVerifiedFile() }
    }

    func beginSharing() -> URL? {
        guard case .verified(_, let file) = state,
              FileManager.default.fileExists(atPath: file.path), let directory = verifiedDirectory else { return nil }
        sharingDirectory = directory
        return file
    }

    func finishedSharing() {
        sharingDirectory = nil
        if !pageIsVisible { discardVerifiedFile() }
    }

    private func cancelOperation() {
        operationID = nil
        operationTask?.cancel()
        operationTask = nil
    }

    private func discardVerifiedFile() {
        if let directory = verifiedDirectory, directory != sharingDirectory {
            try? FileManager.default.removeItem(at: directory)
            verifiedDirectory = nil
            if case .verified(let offer, _) = state { state = .available(offer) }
        }
    }

    private static func message(for error: Error) -> String {
        if let error = error as? AppUpdateProtocolError { return error.localizedDescription }
        if let error = error as? AppUpdateTransferError { return error.localizedDescription }
        if let error = error as? URLError {
            switch error.code {
            case .timedOut: return "请求超时，请稍后手动重试。"
            case .notConnectedToInternet, .networkConnectionLost: return "网络连接中断，请联网后手动重试。"
            case .cancelled: return "操作已取消。"
            default: return "更新服务暂时无法连接，请稍后手动重试。"
            }
        }
        return "无法完成更新操作，请检查可用空间和网络后重试。"
    }

    private static var demoOffer: AppUpdateOffer {
        let artifact = AppUpdateArtifact(id: "999", filename: "CheryControl-demo.ipa", size: 1_048_576,
            sha256: String(repeating: "0123456789abcdef", count: 4), platform: "ios", arch: "arm64",
            packageType: "archive", downloadURL: "/api/download/999")
        let release = AppUpdateRelease(id: "999", version: "0.5.0", buildNumber: 999, channel: "stable",
            status: "published", notes: "固定演示样例，用于查看待签名 IPA 的更新界面。此版本和校验值不代表已发布更新，不能下载。", artifacts: [artifact])
        return AppUpdateOffer(release: release, artifact: artifact,
                              validatedDownloadURL: URL(string: "https://deploy.wfsever.cn/api/download/999")!)
    }
}

enum AppUpdateTransferError: LocalizedError {
    case invalidResponse, http(Int), redirected, authenticationRequired
    case metadataTooLarge, archiveTooLarge, sizeMismatch, hashMismatch, unreadableArchive

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "更新服务返回了无法验证的响应。"
        case .http(let status): return "更新服务返回 HTTP \(status)，请稍后手动重试。"
        case .redirected: return "更新请求发生重定向，已停止。请等待服务地址修复。"
        case .authenticationRequired: return "公开更新接口要求认证，已停止请求。"
        case .metadataTooLarge: return "更新信息超出允许大小，已停止请求。"
        case .archiveTooLarge: return "更新包超出 250 MiB 上限，已停止下载。"
        case .sizeMismatch: return "安装包大小与发布信息不一致，已删除，不能分享。"
        case .hashMismatch: return "安装包 SHA256 校验不一致，已删除，不能分享。"
        case .unreadableArchive: return "无法读取完整安装包，请重新下载。"
        }
    }
}

/// A short-lived session per explicit operation; delegate callbacks are serialized off the main thread.
final class AppUpdateTransfer: NSObject, URLSessionDataDelegate, URLSessionDownloadDelegate, @unchecked Sendable {
    enum Mode {
        case metadata
        case archive(expectedBytes: Int64, destination: URL, progress: @Sendable (Int64) -> Void)
    }
    enum Payload { case data(Data), file(URL) }

    private let diagnosticID = UUID().uuidString
    private let diagnosticStart = Date()
    private let mode: Mode
    private let configuration: URLSessionConfiguration
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Payload, Error>?
    private var session: URLSession?
    private var cancelled = false
    private var finished = false
    private var requestURL: URL?
    private var body = Data()
    private var lastProgressTime: TimeInterval = 0
    private static let maximumMetadataBytes = AppUpdateProtocol.maximumCheckResponseBytes

    init(mode: Mode, configuration: URLSessionConfiguration = .ephemeral) {
        self.mode = mode
        self.configuration = configuration
        super.init()
    }

    static func metadata(from url: URL) async throws -> Data {
        let transfer = AppUpdateTransfer(mode: .metadata)
        guard case .data(let data) = try await transfer.run(url: url) else { throw AppUpdateTransferError.invalidResponse }
        return data
    }

    static func archive(from url: URL, expectedBytes: Int64, destination: URL,
                        progress: @escaping @Sendable (Int64) -> Void) async throws {
        let transfer = AppUpdateTransfer(mode: .archive(expectedBytes: expectedBytes, destination: destination, progress: progress))
        guard case .file = try await transfer.run(url: url) else { throw AppUpdateTransferError.invalidResponse }
    }

    func run(url: URL) async throws -> Payload {
        try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                if cancelled {
                    lock.unlock(); continuation.resume(throwing: CancellationError()); return
                }
                let seconds: TimeInterval
                switch mode { case .metadata: seconds = 15; case .archive: seconds = 120 }
                configuration.timeoutIntervalForRequest = seconds
                configuration.timeoutIntervalForResource = seconds
                configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
                configuration.httpCookieStorage = nil
                configuration.httpShouldSetCookies = false
                configuration.urlCredentialStorage = nil
                configuration.urlCache = nil
                configuration.httpAdditionalHeaders = [:]
                let delegateQueue = OperationQueue()
                delegateQueue.maxConcurrentOperationCount = 1
                delegateQueue.qualityOfService = .utility
                let session = URLSession(configuration: configuration, delegate: self, delegateQueue: delegateQueue)
                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: seconds)
                request.httpMethod = "GET"
                request.httpShouldHandleCookies = false
                request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
                let task: URLSessionTask
                switch mode {
                case .metadata:
                    request.setValue("application/json", forHTTPHeaderField: "Accept")
                    task = session.dataTask(with: request)
                case .archive:
                    request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
                    task = session.downloadTask(with: request)
                }
                self.continuation = continuation
                self.session = session
                requestURL = url
                lock.unlock()
                DiagnosticLog.shared.record("update.request", ["id": diagnosticID, "method": "GET", "url": url.absoluteString, "headers": request.allHTTPHeaderFields ?? [:]])
                task.resume()
            }
        }, onCancel: { self.cancel() })
    }

    private func cancel() {
        lock.lock(); cancelled = true; let hasContinuation = continuation != nil; lock.unlock()
        if hasContinuation { _ = finish(.failure(CancellationError())) }
    }

    @discardableResult
    private func finish(_ result: Result<Payload, Error>) -> Bool {
        lock.lock()
        guard !finished, let continuation else { lock.unlock(); return false }
        finished = true
        self.continuation = nil
        let session = self.session
        self.session = nil
        lock.unlock()
        var fields: [String: Any] = ["id": diagnosticID, "duration_ms": Int(Date().timeIntervalSince(diagnosticStart) * 1000)]
        switch result {
        case .success(.data(let data)):
            fields["body"] = (try? JSONSerialization.jsonObject(with: data)) ?? ["bytes": data.count]
        case .success(.file(let url)):
            fields["binary_download"] = true
            fields["bytes"] = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber) ?? 0
        case .failure(let error):
            let e = error as NSError; fields["error_domain"] = e.domain; fields["error_code"] = e.code
        }
        DiagnosticLog.shared.record("update.result", fields)
        session?.invalidateAndCancel()
        continuation.resume(with: result)
        return true
    }

    private var isActive: Bool {
        lock.lock(); defer { lock.unlock() }
        return !finished && !cancelled
    }

    private func validateResponse(_ response: URLResponse?) throws {
        guard let response = response as? HTTPURLResponse, response.url == requestURL else {
            throw AppUpdateTransferError.invalidResponse
        }
        guard response.statusCode == 200 else { throw AppUpdateTransferError.http(response.statusCode) }
        switch mode {
        case .metadata:
            guard response.expectedContentLength <= Self.maximumMetadataBytes else { throw AppUpdateTransferError.metadataTooLarge }
        case .archive(let expected, _, _):
            guard expected > 0, expected <= AppUpdateProtocol.maximumArtifactBytes,
                  response.expectedContentLength <= AppUpdateProtocol.maximumArtifactBytes else { throw AppUpdateTransferError.archiveTooLarge }
            if response.expectedContentLength >= 0, response.expectedContentLength != expected { throw AppUpdateTransferError.sizeMismatch }
        }
    }

    private func logResponse(_ response: URLResponse?) {
        guard let response = response as? HTTPURLResponse else { return }
        DiagnosticLog.shared.record("update.response", ["id": diagnosticID, "status": response.statusCode,
            "headers": Dictionary(uniqueKeysWithValues: response.allHeaderFields.map { (String(describing: $0.key), String(describing: $0.value)) })])
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
        _ = finish(.failure(AppUpdateTransferError.redirected))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            completionHandler(.performDefaultHandling, nil)
        } else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            _ = finish(.failure(AppUpdateTransferError.authenticationRequired))
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        logResponse(response)
        do { try validateResponse(response); completionHandler(.allow) }
        catch { completionHandler(.cancel); _ = finish(.failure(error)) }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard isActive else { return }
        guard body.count + data.count <= Self.maximumMetadataBytes else {
            _ = finish(.failure(AppUpdateTransferError.metadataTooLarge)); return
        }
        body.append(data)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard isActive, case .archive(let expected, _, let progress) = mode else { return }
        do {
            try validateResponse(downloadTask.response)
            guard totalBytesWritten <= AppUpdateProtocol.maximumArtifactBytes else { throw AppUpdateTransferError.archiveTooLarge }
            guard totalBytesWritten <= expected else { throw AppUpdateTransferError.sizeMismatch }
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastProgressTime >= 0.1 || totalBytesWritten == expected {
                lastProgressTime = now; progress(totalBytesWritten)
            }
        } catch { _ = finish(.failure(error)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard isActive, case .archive(let expected, let destination, _) = mode else { return }
        logResponse(downloadTask.response)
        do {
            try validateResponse(downloadTask.response)
            let bytes = try FileManager.default.attributesOfItem(atPath: location.path)[.size] as? NSNumber
            guard bytes?.int64Value == expected else { throw AppUpdateTransferError.sizeMismatch }
            try FileManager.default.moveItem(at: location, to: destination)
            if !finish(.success(.file(destination))) { try? FileManager.default.removeItem(at: destination) }
        } catch { _ = finish(.failure(error)) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { _ = finish(.failure(error)); return }
        switch mode {
        case .metadata:
            do { try validateResponse(task.response); _ = finish(.success(.data(body))) }
            catch { _ = finish(.failure(error)) }
        case .archive: _ = finish(.failure(AppUpdateTransferError.invalidResponse))
        }
    }
}

enum AppUpdateFileVerifier {
    /// FileHandle chunks keep memory bounded; the detached caller checks cancellation between reads.
    static func verify(file: URL, expectedBytes: Int64, expectedSHA256: String) throws {
        try Task.checkCancellation()
        guard expectedBytes > 0, expectedBytes <= AppUpdateProtocol.maximumArtifactBytes else { throw AppUpdateTransferError.archiveTooLarge }
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              (attributes[.size] as? NSNumber)?.int64Value == expectedBytes else { throw AppUpdateTransferError.sizeMismatch }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        var total: Int64 = 0
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            try Task.checkCancellation()
            total += Int64(chunk.count)
            guard total <= expectedBytes else { throw AppUpdateTransferError.sizeMismatch }
            hash.update(data: chunk)
        }
        try Task.checkCancellation()
        guard total == expectedBytes else { throw AppUpdateTransferError.sizeMismatch }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest.caseInsensitiveCompare(expectedSHA256) == .orderedSame else { throw AppUpdateTransferError.hashMismatch }
    }
}
