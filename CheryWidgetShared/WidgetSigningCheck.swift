import Foundation

/// Checks embedded provisioning metadata, not cryptographic signature validity.
/// A matching profile does not guarantee that a signing tool used matching entitlements.
enum WidgetSigningCheck {
    enum Status: Equatable {
        case matches, mismatch, unavailable
        var title: String {
            switch self {
            case .matches: return "描述文件标识匹配"
            case .mismatch: return "描述文件与应用标识不匹配"
            case .unavailable: return "无法检查描述文件"
            }
        }
    }
    static func status(bundle: Bundle) -> Status {
        guard let id = bundle.bundleIdentifier,
              let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url), data.count <= 2 * 1024 * 1024,
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let applicationID = entitlements["application-identifier"] as? String,
              let prefixes = plist["ApplicationIdentifierPrefix"] as? [String], !prefixes.isEmpty else { return .unavailable }
        return status(bundleID: id, applicationID: applicationID, prefixes: prefixes)
    }
    static func status(bundleID: String, applicationID: String, prefixes: [String]) -> Status {
        guard !bundleID.isEmpty, !applicationID.isEmpty, !prefixes.isEmpty else { return .unavailable }
        for prefix in prefixes where !prefix.isEmpty {
            let fullID = prefix + "." + bundleID
            if applicationID == fullID { return .matches }
            if applicationID.hasSuffix(".*"), !applicationID.dropLast().contains("*"),
               fullID.hasPrefix(String(applicationID.dropLast())), fullID.count > applicationID.count - 1 { return .matches }
        }
        return .mismatch
    }
    static var embeddedWidgetBundle: Bundle? {
        guard let plugins = Bundle.main.builtInPlugInsURL,
              let urls = try? FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil) else { return nil }
        return urls.filter { $0.pathExtension == "appex" }.compactMap(Bundle.init(url:))
            .first { $0.object(forInfoDictionaryKey: "NSExtension") as? [String: Any] != nil &&
                ($0.object(forInfoDictionaryKey: "NSExtension") as? [String: Any])?["NSExtensionPointIdentifier"] as? String == "com.apple.widgetkit-extension" }
    }
}
