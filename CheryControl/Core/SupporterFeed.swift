import Foundation

struct PublicSupporter: Decodable, Identifiable {
    let id: UUID
    let nickname: String
    let amountCents: Int?
    let donatedOn: String
    let message: String
    let isAnonymous: Bool
    enum CodingKeys: String, CodingKey {
        case id, nickname, message
        case amountCents = "amount_cents", donatedOn = "donated_on", isAnonymous = "is_anonymous"
    }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        nickname = try values.decode(String.self, forKey: .nickname)
        amountCents = try values.decodeIfPresent(Int.self, forKey: .amountCents)
        let rawDate = try values.decode(String.self, forKey: .donatedOn)
        let parts = rawDate.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4,
              (1...2).contains(parts[1].count), (1...2).contains(parts[2].count),
              parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else {
            throw SupporterFeedError.invalidResponse
        }
        donatedOn = String(format: "%04d-%02d-%02d", year, month, day)
        message = try values.decodeIfPresent(String.self, forKey: .message) ?? ""
        isAnonymous = try values.decodeIfPresent(Bool.self, forKey: .isAnonymous) ?? false
    }
    var publicName: String { isAnonymous ? "匿名支持者" : nickname }
    var amountText: String {
        guard let amountCents else { return "金额未公开" }
        return String(format: "¥%d.%02d", amountCents / 100, amountCents % 100)
    }
}

struct SupporterFeed: Decodable {
    let schemaVersion: Int
    let entries: [PublicSupporter]
    /// Sum integer cents first to avoid floating-point rounding. Legacy total_amount is ignored.
    var totalAmount: Decimal? { Decimal(entries.reduce(Int64(0)) { $0 + Int64($1.amountCents ?? 0) }) / 100 }
    var hasHiddenAmounts: Bool { entries.contains { $0.amountCents == nil } }
    let goal: Decimal?
    let notes: String?
    var totalAmountText: String? { totalAmount.map(Self.currency) }
    var goalText: String? { goal.map(Self.currency) }
    var progress: Double? {
        guard let totalAmount, let goal, goal > 0 else { return nil }
        return min(1, max(0, NSDecimalNumber(decimal: totalAmount / goal).doubleValue))
    }
    var goalReached: Bool {
        guard let totalAmount, let goal, goal > 0 else { return false }
        return totalAmount >= goal
    }
    private static func currency(_ amount: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.usesGroupingSeparator = false
        return "¥" + (formatter.string(from: NSDecimalNumber(decimal: amount)) ?? "0.00")
    }
    private static func validAmount(_ value: Decimal?) -> Bool {
        guard var value else { return true }
        guard !value.isNaN, value >= 0, value <= 1_000_000_000 else { return false }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        return rounded == value
    }
    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version", entries
        case goal, notes
    }
    static func decode(_ data: Data) throws -> SupporterFeed {
        guard data.count <= 524_288 else { throw SupporterFeedError.invalidResponse }
        let feed = try JSONDecoder().decode(Self.self, from: data)
        guard feed.schemaVersion == 1, feed.entries.count <= 2000,
              Set(feed.entries.map(\.id)).count == feed.entries.count,
              validAmount(feed.goal),
              feed.notes.map({ $0.utf16.count <= 2000 }) ?? true else {
            throw SupporterFeedError.invalidResponse
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        for record in feed.entries {
            guard !record.nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  record.nickname.utf16.count <= 30, record.message.utf16.count <= 300,
                  record.amountCents.map({ (1...100_000_000).contains($0) }) ?? true,
                  record.donatedOn.count == 10,
                  let date = formatter.date(from: record.donatedOn),
                  formatter.string(from: date) == record.donatedOn else { throw SupporterFeedError.invalidResponse }
        }
        return SupporterFeed(schemaVersion: feed.schemaVersion, entries: feed.entries.enumerated().sorted {
            let left = $0.element, right = $1.element
            if left.amountCents != right.amountCents { return (left.amountCents ?? -1) > (right.amountCents ?? -1) }
            if left.donatedOn != right.donatedOn { return left.donatedOn > right.donatedOn }
            return $0.offset < $1.offset
        }.map(\.element), goal: feed.goal, notes: feed.notes?.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

enum SupporterFeedError: LocalizedError {
    case invalidURL, invalidResponse, http(Int)
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "赞助公示地址尚未配置或无效。"
        case .invalidResponse: return "公示数据格式无效，请稍后重试。"
        case .http(let code): return "暂时无法获取公示记录（HTTP \(code)）。"
        }
    }
}

/// This anonymous feed never uses vehicle sessions, cookies, or diagnostic transport.
private final class SupporterNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
struct SupporterFeedClient {
    let url: URL
    static func configuredURL() -> URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "SupporterFeedURL") as? String,
              let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)), validURL(url) else { return nil }
        return url
    }
    static func validURL(_ url: URL) -> Bool {
        guard let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.fragment == nil, url.query == nil else { return false }
        if url.scheme?.lowercased() == "https" { return true }
        #if DEBUG
        return url.scheme == "http" && ["localhost", "127.0.0.1", "[::1]"].contains(host)
        #else
        return false
        #endif
    }
    func fetch() async throws -> SupporterFeed {
        guard Self.validURL(url) else { throw SupporterFeedError.invalidURL }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: config, delegate: SupporterNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (stream, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse else { throw SupporterFeedError.invalidResponse }
        guard response.statusCode == 200 else { throw SupporterFeedError.http(response.statusCode) }
        guard response.expectedContentLength <= 524_288 else { throw SupporterFeedError.invalidResponse }
        var data = Data()
        for try await byte in stream {
            guard data.count < 524_288 else { throw SupporterFeedError.invalidResponse }
            data.append(byte)
        }
        return try SupporterFeed.decode(data)
    }
}
