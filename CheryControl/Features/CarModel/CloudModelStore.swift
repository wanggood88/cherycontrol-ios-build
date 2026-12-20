import Combine
import CryptoKit
import Foundation

// MARK: - Errors

enum CloudModelError: LocalizedError {
    case http(String)
    case integrity(String)
    case invalidData(String)

    var errorDescription: String? {
        switch self {
        case .http(let message): return message
        case .integrity(let message): return "模型包校验失败：\(message)"
        case .invalidData(let message): return "模型数据无效：\(message)"
        }
    }
}

// MARK: - Cloud index (https://chery-models.dalao.me/v1/index.json)

struct CloudPackLicense: Codable, Equatable, Hashable {
    let name: String?
    let author: String?
    let url: String?
    let redistributable: Bool?
}

struct CloudPack: Codable, Identifiable, Equatable, Hashable {
    let id: String
    let name: String
    let version: Int
    let minAppVersion: Int?
    let size: Int
    let sha256: String
    let url: String
    let thumbnailUrl: String?
    let vehicleHints: [String]?
    let license: CloudPackLicense?
}

struct CloudModelIndex: Codable, Equatable {
    let schemaVersion: Int?
    let updatedAt: String?
    let packs: [CloudPack]
}

extension CloudPack {
    var displayLicense: String {
        if let name = license?.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        return "许可未标注"
    }

    var displayAuthor: String? {
        guard let author = license?.author?.trimmingCharacters(in: .whitespacesAndNewlines), !author.isEmpty else {
            return nil
        }
        return author
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }

    /// 标注 NC / Sketchfab Standard / 未标注许可的模型，按「仅个人非商业、不可再分发」处理。
    var isUsageRestricted: Bool {
        if let flag = license?.redistributable { return !flag }
        let name = (license?.name ?? "").lowercased()
        if name.isEmpty { return true }
        if name.contains("-nc") || name.contains("noncommercial") || name.contains("non-commercial") { return true }
        if name.contains("standard") { return true }
        return false
    }

    var usageNote: String {
        isUsageRestricted
            ? "仅限个人非商业使用，不可再分发（\(displayLicense)）"
            : "可再分发，使用时需按许可署名（\(displayLicense)）"
    }

    var thumbnailURL: URL? {
        guard let thumbnailUrl, !thumbnailUrl.isEmpty else { return nil }
        return URL(string: thumbnailUrl)
    }
}

// MARK: - Installed pack

struct InstalledModelPack: Identifiable, Equatable {
    let id: String
    let version: Int
    let name: String
    let directory: URL
    let modelURL: URL
    let manifest: ModelPackManifest
    let licenseText: String?

    var attribution: String {
        var parts: [String] = ["模型：\(manifest.name ?? name)"]
        if let author = manifest.license?.author?.trimmingCharacters(in: .whitespacesAndNewlines), !author.isEmpty {
            parts.append("作者 \(author)")
        }
        let licenseName = (manifest.license?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        parts.append(licenseName.isEmpty ? "许可未标注" : "许可 \(licenseName)")
        if let url = manifest.license?.url, !url.isEmpty {
            parts.append(url)
        }
        if let length = manifest.fit?.lengthMeters {
            parts.append(String(format: "车长 %.1f m", length))
        }
        parts.append("云端模型包 v\(version) · 已校验 SHA-256")
        return parts.joined(separator: " · ")
    }
}

// MARK: - Install state

enum PackInstallState: Equatable {
    case notInstalled
    case downloading(Double)
    case installing
    case installed(InstalledModelPack)
    case failed(String)
}

// MARK: - Auto matching by vehicle model

struct CarModelMatch: Identifiable, Equatable {
    let pack: CloudPack
    let score: Int
    let matchedHint: String
    let matchedVehicleName: String
    var id: String { pack.id }
}

/// 按车型名 / 官方车名与模型包 vehicleHints 自动匹配模型与车漆预设。
enum CarModelMatcher {
    /// 归一化：忽略大小写、全半角、空格与标点符号。
    static func normalize(_ raw: String) -> String {
        let folded = raw.folding(
            options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "zh_CN")
        )
        let dropped = CharacterSet.whitespacesAndNewlines
            .union(.punctuationCharacters)
            .union(.symbols)
        return String(folded.unicodeScalars.filter { !dropped.contains($0) })
    }

    static func rank(packs: [CloudPack], vehicleNames: [String]) -> [CarModelMatch] {
        let names: [(raw: String, key: String)] = vehicleNames.compactMap { raw in
            let key = normalize(raw)
            guard key.count >= 2 else { return nil }
            return (raw, key)
        }
        guard !names.isEmpty else { return [] }

        var matches: [CarModelMatch] = []
        for pack in packs {
            var best: CarModelMatch?
            for hint in pack.vehicleHints ?? [] {
                let key = normalize(hint)
                guard key.count >= 2 else { continue }
                for name in names {
                    guard let score = score(hint: key, name: name.key) else { continue }
                    if best == nil || score > best!.score {
                        best = CarModelMatch(
                            pack: pack,
                            score: score,
                            matchedHint: hint,
                            matchedVehicleName: name.raw
                        )
                    }
                }
            }
            if let best {
                matches.append(best)
            }
        }
        return matches.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            let lhsOpen = !lhs.pack.isUsageRestricted
            let rhsOpen = !rhs.pack.isUsageRestricted
            if lhsOpen != rhsOpen { return lhsOpen }
            if lhs.pack.version != rhs.pack.version { return lhs.pack.version > rhs.pack.version }
            return lhs.pack.id < rhs.pack.id
        }
    }

    private static func score(hint: String, name: String) -> Int? {
        if name == hint { return 1000 + hint.count * 8 }
        if name.hasPrefix(hint) || name.hasSuffix(hint) { return 700 + hint.count * 8 }
        if name.contains(hint) { return 500 + hint.count * 8 }
        // 车名比 hint 更短（例如车名「风云A9」、hint「风云A9L」），要求车名至少 3 个字符避免短串乱配
        if hint.contains(name), name.count >= 3 { return 300 + name.count * 8 }
        return nil
    }
}

// MARK: - Cloud store

@MainActor
final class CarModelCloudStore: ObservableObject {
    static let defaultIndexURL = URL(string: "https://chery-models.dalao.me/v1/index.json")!

    static var modelPacksRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("CheryControl", isDirectory: true)
            .appendingPathComponent("ModelPacks", isDirectory: true)
    }

    @Published private(set) var index: CloudModelIndex?
    @Published private(set) var indexLoading = false
    @Published private(set) var indexError: String?
    @Published private(set) var installed: [String: InstalledModelPack] = [:]
    @Published private var transient: [String: PackInstallState] = [:]

    let indexURL: URL
    private var activeDownloads = Set<String>()
    private let fileManager = FileManager.default

    init(indexURL: URL? = nil) {
        self.indexURL = indexURL ?? CarModelCloudStore.defaultIndexURL
        installed = Self.scanInstalledPacks()
    }

    var packs: [CloudPack] { index?.packs ?? [] }

    var installedList: [InstalledModelPack] {
        installed.values.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    func state(for pack: CloudPack) -> PackInstallState {
        if let item = installed[pack.id], item.version == pack.version {
            return .installed(item)
        }
        return transient[pack.id] ?? .notInstalled
    }

    func state(forPackID packID: String) -> PackInstallState {
        if let pack = packs.first(where: { $0.id == packID }) {
            return state(for: pack)
        }
        if let item = installed[packID] { return .installed(item) }
        return transient[packID] ?? .notInstalled
    }

    // MARK: Index

    func refreshIndex() async {
        guard !indexLoading else { return }
        indexLoading = true
        indexError = nil
        defer { indexLoading = false }
        do {
            var request = URLRequest(url: indexURL)
            request.timeoutInterval = 30
            request.setValue("CheryControl-iOS", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw CloudModelError.http("模型索引响应无效")
            }
            guard (200..<300).contains(http.statusCode) else {
                throw CloudModelError.http("模型索引请求失败（HTTP \(http.statusCode)）")
            }
            index = try JSONDecoder().decode(CloudModelIndex.self, from: data)
        } catch {
            indexError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    // MARK: Download & install

    func download(_ pack: CloudPack) async {
        guard !activeDownloads.contains(pack.id) else { return }
        if let existing = installed[pack.id], existing.version == pack.version { return }
        guard let url = URL(string: pack.url) else {
            transient[pack.id] = .failed("下载地址无效")
            return
        }
        activeDownloads.insert(pack.id)
        transient[pack.id] = .downloading(0)
        let tempZip = fileManager.temporaryDirectory
            .appendingPathComponent("carmodel-\(pack.id)-\(UUID().uuidString).zip")
        defer {
            activeDownloads.remove(pack.id)
            try? fileManager.removeItem(at: tempZip)
        }

        do {
            let zipURL = try await PackDownloader().download(from: url, to: tempZip) { [weak self] progress in
                Task { @MainActor [weak self] in
                    self?.updateProgress(progress, for: pack.id)
                }
            }
            transient[pack.id] = .installing

            let attributes = try fileManager.attributesOfItem(atPath: zipURL.path)
            let byteSize = (attributes[.size] as? NSNumber)?.intValue ?? 0
            guard pack.size <= 0 || byteSize <= 80 * 1024 * 1024 else {
                throw ZipArchiveError.limitExceeded("压缩包超过 80 MB")
            }
            if pack.size > 0, byteSize != pack.size {
                throw CloudModelError.integrity("大小不符（期望 \(pack.size) 字节，实际 \(byteSize) 字节）")
            }

            let archiveData = try Data(contentsOf: zipURL, options: .mappedIfSafe)
            let digest = SHA256.hash(data: archiveData)
                .map { String(format: "%02x", $0) }
                .joined()
            guard digest.caseInsensitiveCompare(pack.sha256) == .orderedSame else {
                throw CloudModelError.integrity("SHA-256 不匹配")
            }

            let packRoot = Self.modelPacksRoot.appendingPathComponent(pack.id, isDirectory: true)
            let staging = packRoot.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
            do {
                try ZipArchive.extract(data: archiveData, to: staging)
            } catch {
                try? fileManager.removeItem(at: staging)
                throw error
            }

            let manifest: ModelPackManifest
            do {
                let manifestData = try Data(contentsOf: staging.appendingPathComponent("manifest.json"))
                manifest = try JSONDecoder().decode(ModelPackManifest.self, from: manifestData)
            } catch {
                try? fileManager.removeItem(at: staging)
                throw CloudModelError.integrity("模型包缺少有效的 manifest.json")
            }

            let modelName = manifest.model ?? "model.glb"
            guard fileManager.fileExists(atPath: staging.appendingPathComponent(modelName).path) else {
                try? fileManager.removeItem(at: staging)
                throw CloudModelError.integrity("模型包缺少 \(modelName)")
            }
            let licenseText = try? String(
                contentsOf: staging.appendingPathComponent("LICENSE.txt"),
                encoding: .utf8
            )

            let finalDir = packRoot.appendingPathComponent("\(pack.version)", isDirectory: true)
            try fileManager.createDirectory(at: packRoot, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: finalDir.path) {
                try fileManager.removeItem(at: finalDir)
            }
            try fileManager.moveItem(at: staging, to: finalDir)

            let item = InstalledModelPack(
                id: pack.id,
                version: pack.version,
                name: manifest.name ?? pack.name,
                directory: finalDir,
                modelURL: finalDir.appendingPathComponent(modelName),
                manifest: manifest,
                licenseText: licenseText
            )
            installed[pack.id] = item
            transient.removeValue(forKey: pack.id)
            cleanupOldVersions(packID: pack.id, keep: "\(pack.version)")
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            transient[pack.id] = .failed(message)
        }
    }

    private func updateProgress(_ progress: Double, for packID: String) {
        if case .downloading = transient[packID] ?? .notInstalled {
            transient[packID] = .downloading(min(max(progress, 0), 0.99))
        }
    }

    private func cleanupOldVersions(packID: String, keep: String) {
        let parent = Self.modelPacksRoot.appendingPathComponent(packID, isDirectory: true)
        guard let items = try? fileManager.contentsOfDirectory(
            at: parent,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }
        for item in items where item.lastPathComponent != keep && item.lastPathComponent.first?.isNumber == true {
            try? fileManager.removeItem(at: item)
        }
    }

    // MARK: Local scan

    /// 读取本机已下载缓存的模型包（供主页「爱车」阶段展示选中的 3D 模型）。
    static func installedPack(id: String) -> InstalledModelPack? {
        scanInstalledPacks()[id]
    }

    private static func scanInstalledPacks() -> [String: InstalledModelPack] {
        let fileManager = FileManager.default
        let root = modelPacksRoot
        guard let packDirs = try? fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [:] }

        var result: [String: InstalledModelPack] = [:]
        for packDir in packDirs {
            let packID = packDir.lastPathComponent
            guard let versionDirs = try? fileManager.contentsOfDirectory(
                at: packDir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }
            for dir in versionDirs where dir.lastPathComponent.first?.isNumber == true {
                guard let manifestData = try? Data(contentsOf: dir.appendingPathComponent("manifest.json")),
                      let manifest = try? JSONDecoder().decode(ModelPackManifest.self, from: manifestData) else {
                    continue
                }
                let modelName = manifest.model ?? "model.glb"
                let modelURL = dir.appendingPathComponent(modelName)
                guard fileManager.fileExists(atPath: modelURL.path) else { continue }
                let version = Int(dir.lastPathComponent) ?? manifest.version ?? 0
                let licenseText = try? String(
                    contentsOf: dir.appendingPathComponent("LICENSE.txt"),
                    encoding: .utf8
                )
                let item = InstalledModelPack(
                    id: packID,
                    version: version,
                    name: manifest.name ?? packID,
                    directory: dir,
                    modelURL: modelURL,
                    manifest: manifest,
                    licenseText: licenseText
                )
                if let existing = result[packID], existing.version >= version { continue }
                result[packID] = item
            }
        }
        return result
    }
}

// MARK: - Downloader

private final class PackDownloader: NSObject, URLSessionDownloadDelegate {
    private var progressHandler: ((Double) -> Void)?
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: URLSession?
    private var destination: URL?

    func download(
        from url: URL,
        to destination: URL,
        onProgress: @escaping (Double) -> Void
    ) async throws -> URL {
        self.destination = destination
        self.progressHandler = onProgress
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            self.continuation = continuation
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 60
            configuration.timeoutIntervalForResource = 600
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
            self.session = session
            var request = URLRequest(url: url)
            request.timeoutInterval = 60
            request.setValue("CheryControl-iOS", forHTTPHeaderField: "User-Agent")
            session.downloadTask(with: request).resume()
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let progress = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0), 1)
        let handler = progressHandler
        DispatchQueue.main.async {
            handler?(progress)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let destination else { return }
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200..<300).contains(http.statusCode) {
            finish(.failure(CloudModelError.http("模型包下载失败（HTTP \(http.statusCode)）")))
            return
        }
        do {
            let fileManager = FileManager.default
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.moveItem(at: location, to: destination)
            finish(.success(destination))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(.failure(error))
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        let pending = continuation
        continuation = nil
        session?.finishTasksAndInvalidate()
        session = nil
        guard let pending else { return }
        pending.resume(with: result)
    }
}
