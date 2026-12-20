import Compression
import Foundation

enum ZipArchiveError: LocalizedError {
    case invalid(String)
    case unsupported(String)
    case limitExceeded(String)

    var errorDescription: String? {
        switch self {
        case .invalid(let reason): return "模型包解压失败：\(reason)"
        case .unsupported(let reason): return "模型包格式不支持：\(reason)"
        case .limitExceeded(let reason): return "模型包超出安全限制：\(reason)"
        }
    }
}

struct ZipArchiveLimits {
    let maxEntries: Int
    let maxEntrySize: Int
    let maxTotalSize: Int

    /// 与开源实现方案一致：zip ≤ 80MB、解压 ≤ 200MB、单文件 ≤ 125MB、文件数 ≤ 64。
    static let modelPack = ZipArchiveLimits(
        maxEntries: 64,
        maxEntrySize: 125 * 1024 * 1024,
        maxTotalSize: 200 * 1024 * 1024
    )
}

/// 轻量 ZIP 解压器：只读中央目录，支持 STORE(0) 与 DEFLATE(8)，用于解压云端模型包。
/// DEFLATE 由系统 Compression 框架的 COMPRESSION_ZLIB（原始 DEFLATE / RFC 1951）解码。
enum ZipArchive {
    private struct Entry {
        let name: String
        let flags: Int
        let method: Int
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    static func extract(data: Data, to directory: URL, limits: ZipArchiveLimits = .modelPack) throws {
        let entries = try readEntries(from: data)
        guard entries.count <= limits.maxEntries else {
            throw ZipArchiveError.limitExceeded("文件数量超过 \(limits.maxEntries) 个")
        }
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: directory.path) {
            try fileManager.removeItem(at: directory)
        }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        var total = 0
        for entry in entries {
            if entry.name.hasSuffix("/") { continue }
            let components = try safePathComponents(entry.name)
            guard entry.flags & 0x1 == 0 else {
                throw ZipArchiveError.unsupported("加密压缩包")
            }
            guard entry.uncompressedSize >= 0, entry.uncompressedSize <= limits.maxEntrySize else {
                throw ZipArchiveError.limitExceeded("单个文件过大（\(entry.name)）")
            }
            total += entry.uncompressedSize
            guard total <= limits.maxTotalSize else {
                throw ZipArchiveError.limitExceeded("解压后总大小超过限制")
            }
            let payload = try payload(for: entry, in: data)
            var destination = directory
            for component in components {
                destination.appendPathComponent(component)
            }
            try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try payload.write(to: destination, options: .atomic)
        }
    }

    // MARK: - Path safety

    private static func safePathComponents(_ name: String) throws -> [String] {
        guard !name.isEmpty, !name.hasPrefix("/"), !name.contains("\\"), !name.contains("\0") else {
            throw ZipArchiveError.invalid("非法文件路径")
        }
        let components = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !components.isEmpty,
              !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            throw ZipArchiveError.invalid("非法文件路径")
        }
        return components
    }

    // MARK: - Central directory

    private static func readEntries(from data: Data) throws -> [Entry] {
        guard data.count >= 22 else { throw ZipArchiveError.invalid("压缩包过小") }

        // End of central directory record（可能带 0~65535 字节注释，从尾部向前扫描签名）
        let scanStart = max(0, data.count - 22 - 65535)
        var eocd = -1
        var cursor = data.count - 22
        while cursor >= scanStart {
            if byte(data, cursor) == 0x50,
               byte(data, cursor + 1) == 0x4B,
               byte(data, cursor + 2) == 0x05,
               byte(data, cursor + 3) == 0x06 {
                eocd = cursor
                break
            }
            cursor -= 1
        }
        guard eocd >= 0 else { throw ZipArchiveError.invalid("不是有效的 ZIP 文件") }

        let diskNumber = try u16(data, eocd + 4)
        let directoryDisk = try u16(data, eocd + 6)
        guard diskNumber == 0, directoryDisk == 0 else {
            throw ZipArchiveError.unsupported("分卷压缩包")
        }
        let entryCount = try u16(data, eocd + 10)
        let directorySize = try u32(data, eocd + 12)
        let directoryOffset = try u32(data, eocd + 16)
        guard entryCount != 0xFFFF, directorySize != 0xFFFFFFFF, directoryOffset != 0xFFFFFFFF else {
            throw ZipArchiveError.unsupported("ZIP64 压缩包")
        }
        guard directoryOffset >= 0, directorySize >= 0,
              directoryOffset + directorySize <= data.count else {
            throw ZipArchiveError.invalid("中央目录越界")
        }

        var entries: [Entry] = []
        entries.reserveCapacity(entryCount)
        var pointer = directoryOffset
        for _ in 0..<entryCount {
            guard try u32(data, pointer) == 0x02014B50 else {
                throw ZipArchiveError.invalid("中央目录项签名错误")
            }
            let flags = try u16(data, pointer + 8)
            let method = try u16(data, pointer + 10)
            let compressedSize = try u32(data, pointer + 20)
            let uncompressedSize = try u32(data, pointer + 24)
            let nameLength = try u16(data, pointer + 28)
            let extraLength = try u16(data, pointer + 30)
            let commentLength = try u16(data, pointer + 32)
            let localOffset = try u32(data, pointer + 42)
            guard pointer + 46 + nameLength <= data.count else {
                throw ZipArchiveError.invalid("中央目录项越界")
            }
            let nameStart = data.startIndex + pointer + 46
            let nameData = data.subdata(in: nameStart..<(nameStart + nameLength))
            let name = String(data: nameData, encoding: .utf8) ?? String(decoding: nameData, as: UTF8.self)
            entries.append(Entry(
                name: name,
                flags: flags,
                method: method,
                compressedSize: compressedSize,
                uncompressedSize: uncompressedSize,
                localHeaderOffset: localOffset
            ))
            pointer += 46 + nameLength + extraLength + commentLength
        }
        return entries
    }

    // MARK: - Entry payload

    private static func payload(for entry: Entry, in data: Data) throws -> Data {
        let offset = entry.localHeaderOffset
        guard try u32(data, offset) == 0x04034B50 else {
            throw ZipArchiveError.invalid("本地文件头签名错误")
        }
        let nameLength = try u16(data, offset + 26)
        let extraLength = try u16(data, offset + 28)
        let start = offset + 30 + nameLength + extraLength
        guard start >= 0, entry.compressedSize >= 0,
              start + entry.compressedSize <= data.count else {
            throw ZipArchiveError.invalid("文件数据越界")
        }
        let payloadStart = data.startIndex + start
        let compressed = data.subdata(in: payloadStart..<(payloadStart + entry.compressedSize))
        switch entry.method {
        case 0:
            guard compressed.count == entry.uncompressedSize else {
                throw ZipArchiveError.invalid("存储文件大小不符")
            }
            return compressed
        case 8:
            return try inflateRaw(compressed, expectedSize: entry.uncompressedSize)
        default:
            throw ZipArchiveError.unsupported("压缩方式 \(entry.method)")
        }
    }

    private static func inflateRaw(_ source: Data, expectedSize: Int) throws -> Data {
        guard expectedSize > 0 else { return Data() }
        guard !source.isEmpty else { throw ZipArchiveError.invalid("压缩数据为空") }
        var output = Data(count: expectedSize)
        let written = output.withUnsafeMutableBytes { (destination: UnsafeMutableRawBufferPointer) -> Int in
            source.withUnsafeBytes { (input: UnsafeRawBufferPointer) -> Int in
                guard let dst = destination.bindMemory(to: UInt8.self).baseAddress,
                      let src = input.bindMemory(to: UInt8.self).baseAddress else {
                    return 0
                }
                return compression_decode_buffer(dst, expectedSize, src, source.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expectedSize else {
            throw ZipArchiveError.invalid("DEFLATE 解压失败")
        }
        return output
    }

    // MARK: - Little-endian readers

    private static func byte(_ data: Data, _ offset: Int) -> UInt8 {
        data[data.startIndex + offset]
    }

    private static func u16(_ data: Data, _ offset: Int) throws -> Int {
        guard offset >= 0, offset + 2 <= data.count else { throw ZipArchiveError.invalid("文件被截断") }
        let index = data.startIndex + offset
        return Int(data[index]) | (Int(data[index + 1]) << 8)
    }

    private static func u32(_ data: Data, _ offset: Int) throws -> Int {
        guard offset >= 0, offset + 4 <= data.count else { throw ZipArchiveError.invalid("文件被截断") }
        let index = data.startIndex + offset
        let value = UInt32(data[index])
            | (UInt32(data[index + 1]) << 8)
            | (UInt32(data[index + 2]) << 16)
            | (UInt32(data[index + 3]) << 24)
        return Int(value)
    }
}
