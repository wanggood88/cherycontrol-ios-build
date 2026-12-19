import Foundation
import ImageIO

/// Self-contained configuration; no network, shared container or credentials.
enum WidgetStickerCode {
    static let maxInputBytes = 512 * 1024
    static let maxInputDimension = 1024
    static let maxBytes = 12 * 1024
    static let maxDimension = 256
    static let prefix = "chery-png:"
    static func imageData(_ code: String) -> Data? {
        guard code.utf8.count <= prefix.utf8.count + (maxBytes + 2) / 3 * 4,
              code.hasPrefix(prefix),
              let data = Data(base64Encoded: String(code.dropFirst(prefix.count))), data.count <= maxBytes,
              validPNG(data, maxDimension: maxDimension) else { return nil }
        return data
    }
    static func validPNG(_ data: Data, maxDimension: Int) -> Bool {
        guard data.starts(with: [137,80,78,71,13,10,26,10]),
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= maxDimension, height <= maxDimension else { return false }
        return true
    }
}
