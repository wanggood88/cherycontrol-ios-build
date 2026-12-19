import Foundation

struct WatchCommandRecord: Codable {
    var request: WatchRequest
    var reply: WatchReply
    var sequence: String?
    var provider: String
}

/// Atomic disk writes complete before a command is submitted. A damaged journal fails closed.
struct WatchCommandJournal {
    let url: URL
    func load() throws -> [String: WatchCommandRecord] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        return try JSONDecoder().decode([String: WatchCommandRecord].self, from: Data(contentsOf: url))
    }
    func record(_ request: WatchRequest, reply: WatchReply, provider: String, sequence: String? = nil, now: Date = Date()) throws {
        var records = try load()
        let old = records[request.id.uuidString]
        records = records.filter { $0.value.reply.status == "pending" || now.timeIntervalSince($0.value.request.createdAt) < 86400 }
        records[request.id.uuidString] = WatchCommandRecord(request: request, reply: reply, sequence: sequence ?? old?.sequence, provider: old?.provider ?? provider)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(records)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}
