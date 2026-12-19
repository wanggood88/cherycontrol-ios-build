import Foundation

struct AppUpdateArtifact: Equatable, Sendable {
    var id: String
    var filename: String
    var size: Int64
    var sha256: String
    var platform: String
    var arch: String
    var packageType: String
    var downloadURL: String
    var releaseID: String? = nil
    var component: String = "main"
    var assetKey: String = "main"
}

struct AppUpdateRelease: Equatable, Sendable {
    var id: String
    var version: String
    var buildNumber: Int
    var channel: String
    var status: String
    var notes: String
    var artifacts: [AppUpdateArtifact]
    var projectID: String? = nil
}

struct AppUpdateOffer: Equatable, Sendable {
    var release: AppUpdateRelease
    var artifact: AppUpdateArtifact
    var validatedDownloadURL: URL
}

enum AppUpdateCheckResult: Equatable, Sendable {
    case upToDate
    case available(AppUpdateOffer)
}

enum AppUpdateProtocolError: Error, LocalizedError, Equatable, Sendable {
    case invalidCurrentBuild
    case invalidResponse
    case unsuccessfulResponse
    case invalidRelease
    case incompatibleArtifact
    case invalidArtifact
    case invalidDownloadURL
    case notNewerBuild

    var errorDescription: String? {
        switch self {
        case .invalidCurrentBuild: return "无法确认当前版本的构建号，暂不能检查更新。"
        case .invalidResponse: return "更新信息不完整或格式不受支持，请稍后重试。"
        case .unsuccessfulResponse: return "更新服务未返回成功结果，请稍后重试。"
        case .invalidRelease: return "更新版本未通过已发布稳定版校验，已停止处理。"
        case .incompatibleArtifact: return "更新文件不适用于当前 iPhone，已停止处理。"
        case .invalidArtifact: return "更新文件信息未通过校验，已停止处理。"
        case .invalidDownloadURL: return "更新下载地址未通过同源校验，已停止处理。"
        case .notNewerBuild: return "该文件的构建号没有高于当前版本，不会下载。"
        }
    }
}

/// Pure wire decoding and policy for the public cherry-car project.
/// URL validation never authorizes following a redirect; the transfer service
/// must reject every redirect and verify the completed file's size and SHA-256.
enum AppUpdateProtocol {
    static let deploymentOrigin = URL(string: "https://deploy.wfsever.cn")!
    static let maximumArtifactBytes: Int64 = 262_144_000 // 250 MiB
    static let maximumCheckResponseBytes = 262_144

    static func checkURL(currentBuild: Int) -> URL {
        var components = URLComponents(url: deploymentOrigin, resolvingAgainstBaseURL: false)!
        components.path = "/api/update/cherry-car"
        components.queryItems = [
            URLQueryItem(name: "build", value: String(currentBuild)),
            URLQueryItem(name: "platform", value: "ios"),
            URLQueryItem(name: "arch", value: "arm64"),
            URLQueryItem(name: "package_type", value: "archive"),
            URLQueryItem(name: "channel", value: "stable"),
            URLQueryItem(name: "component", value: "main"),
            URLQueryItem(name: "asset_key", value: "main")
        ]
        return components.url!
    }

    static func decode(_ data: Data, currentBuild: Int) throws -> AppUpdateCheckResult {
        guard currentBuild >= 0 else { throw AppUpdateProtocolError.invalidCurrentBuild }
        guard !data.isEmpty, data.count <= maximumCheckResponseBytes else { throw AppUpdateProtocolError.invalidResponse }
        let envelope: WireEnvelope
        do { envelope = try JSONDecoder().decode(WireEnvelope.self, from: data) }
        catch { throw AppUpdateProtocolError.invalidResponse }
        guard envelope.code == 200 else { throw AppUpdateProtocolError.unsuccessfulResponse }
        guard let payload = envelope.data else { throw AppUpdateProtocolError.invalidResponse }
        if !payload.updateAvailable {
            guard payload.release == nil, payload.artifact == nil else { throw AppUpdateProtocolError.invalidResponse }
            return .upToDate
        }
        guard let rawRelease = payload.release, let rawArtifact = payload.artifact else {
            throw AppUpdateProtocolError.invalidResponse
        }

        let artifactID = String(rawArtifact.id)
        let artifact = AppUpdateArtifact(
            id: artifactID, filename: rawArtifact.filename, size: rawArtifact.size,
            sha256: rawArtifact.sha256, platform: rawArtifact.platform, arch: rawArtifact.arch,
            packageType: rawArtifact.packageType,
            // The public server explicitly supports its fixed ID download route.
            // Only an absent/null URL uses this fallback; an invalid supplied URL fails.
            downloadURL: rawArtifact.downloadURL ?? "/api/download/\(artifactID)",
            releaseID: String(rawArtifact.releaseID),
            component: rawArtifact.component ?? "main", assetKey: rawArtifact.assetKey ?? "main"
        )
        let release = AppUpdateRelease(
            id: String(rawRelease.id), version: rawRelease.version, buildNumber: rawRelease.buildNumber,
            channel: rawRelease.channel, status: rawRelease.status, notes: rawRelease.notes,
            artifacts: [artifact], projectID: String(rawRelease.projectID)
        )
        // Validate even a stale response before reporting it as up to date.
        // Missing compatibility fields must never be interpreted as compatibility.
        let offer = try validatedMetadata(release: release, artifact: artifact)
        guard offer.release.buildNumber > currentBuild else { return .upToDate }
        return .available(offer)
    }

    static func validate(release: AppUpdateRelease, artifact: AppUpdateArtifact,
                         currentBuild: Int) throws -> AppUpdateOffer {
        guard currentBuild >= 0 else { throw AppUpdateProtocolError.invalidCurrentBuild }
        let offer = try validatedMetadata(release: release, artifact: artifact)
        guard offer.release.buildNumber > currentBuild else { throw AppUpdateProtocolError.notNewerBuild }
        return offer
    }

    /// Accepts only the server's verified relative ID route or its HTTPS origin.
    /// Empty query/fragment/credentials are rejected just like nonempty ones.
    static func validatedDownloadURL(_ raw: String) throws -> URL {
        guard !raw.isEmpty, raw.utf8.count <= 1_024,
              raw.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let components = URLComponents(string: raw),
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil else {
            throw AppUpdateProtocolError.invalidDownloadURL
        }
        if components.scheme == nil {
            guard raw.hasPrefix("/"), !raw.hasPrefix("//"), components.host == nil, components.port == nil else {
                throw AppUpdateProtocolError.invalidDownloadURL
            }
        } else {
            guard components.scheme?.lowercased() == "https",
                  components.host?.lowercased() == "deploy.wfsever.cn",
                  components.port == nil || components.port == 443 else {
                throw AppUpdateProtocolError.invalidDownloadURL
            }
        }
        let prefix = "/api/download/"
        guard components.percentEncodedPath == components.path, components.path.hasPrefix(prefix) else {
            throw AppUpdateProtocolError.invalidDownloadURL
        }
        let id = String(components.path.dropFirst(prefix.count))
        guard validID(id), let url = URL(string: "https://deploy.wfsever.cn\(prefix)\(id)") else {
            throw AppUpdateProtocolError.invalidDownloadURL
        }
        return url
    }

    static func validatedDownloadURL(_ raw: String, artifactID: String) throws -> URL {
        let url = try validatedDownloadURL(raw)
        guard validID(artifactID), url.path == "/api/download/\(artifactID)" else {
            throw AppUpdateProtocolError.invalidDownloadURL
        }
        return url
    }

    private static func validatedMetadata(release: AppUpdateRelease,
                                          artifact: AppUpdateArtifact) throws -> AppUpdateOffer {
        guard validID(release.id), release.projectID == "10", release.buildNumber > 0,
              release.channel == "stable", release.status == "published",
              !release.version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              release.version.count <= 64,
              release.version.rangeOfCharacter(from: .controlCharacters) == nil,
              release.notes.count <= 20_000 else { throw AppUpdateProtocolError.invalidRelease }
        guard artifact.platform == "ios", artifact.arch == "arm64", artifact.packageType == "archive", artifact.component == "main", artifact.assetKey == "main" else {
            throw AppUpdateProtocolError.incompatibleArtifact
        }
        guard validID(artifact.id), artifact.releaseID == release.id,
              release.artifacts.contains(artifact),
              (1...maximumArtifactBytes).contains(artifact.size), validFilename(artifact.filename),
              artifact.sha256.utf8.count == 64,
              artifact.sha256.unicodeScalars.allSatisfy({
                  (48...57).contains($0.value) || (65...70).contains($0.value) || (97...102).contains($0.value)
              }) else { throw AppUpdateProtocolError.invalidArtifact }
        let url = try validatedDownloadURL(artifact.downloadURL, artifactID: artifact.id)
        var normalizedArtifact = artifact
        normalizedArtifact.sha256 = artifact.sha256.lowercased()
        normalizedArtifact.downloadURL = url.absoluteString
        var normalizedRelease = release
        normalizedRelease.artifacts = release.artifacts.map { $0.id == artifact.id ? normalizedArtifact : $0 }
        return AppUpdateOffer(release: normalizedRelease, artifact: normalizedArtifact, validatedDownloadURL: url)
    }

    private static func validID(_ value: String) -> Bool {
        guard let id = Int64(value), id > 0 else { return false }
        return String(id) == value
    }

    private static func validFilename(_ value: String) -> Bool {
        value.count > 4 && value.utf8.count <= 255 && value.lowercased().hasSuffix(".ipa")
            && value == value.trimmingCharacters(in: .whitespacesAndNewlines)
            && !value.contains("/") && !value.contains("\\")
            && value.rangeOfCharacter(from: .controlCharacters) == nil
    }

    // These numeric wire types reflect the authenticated release listing and
    // the real public published-update response. Numeric strings are not accepted.
    private struct WireEnvelope: Decodable {
        let code: Int
        let data: WireData?
    }

    private struct WireData: Decodable {
        let updateAvailable: Bool
        let release: WireRelease?
        let artifact: WireArtifact?

        enum CodingKeys: String, CodingKey { case updateAvailable = "update_available", release, artifact }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            guard values.contains(.release), values.contains(.artifact) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                       debugDescription: "Missing explicit release/artifact fields"))
            }
            updateAvailable = try values.decode(Bool.self, forKey: .updateAvailable)
            release = try values.decodeIfPresent(WireRelease.self, forKey: .release)
            artifact = try values.decodeIfPresent(WireArtifact.self, forKey: .artifact)
        }
    }

    private struct WireRelease: Decodable {
        let id: Int64
        let projectID: Int64
        let version: String
        let buildNumber: Int
        let channel: String
        let status: String
        let notes: String
        enum CodingKeys: String, CodingKey {
            case id, projectID = "project_id", version, buildNumber = "build_number", channel, status, notes
        }
    }

    private struct WireArtifact: Decodable {
        let id: Int64
        let releaseID: Int64
        let filename: String
        let platform: String
        let arch: String
        let packageType: String
        let sha256: String
        let size: Int64
        let downloadURL: String?
        let component: String?
        let assetKey: String?
        enum CodingKeys: String, CodingKey {
            case id, releaseID = "release_id", filename, platform, arch
            case packageType = "package_type", sha256, size, downloadURL = "download_url", component, assetKey = "asset_key"
        }
    }
}
